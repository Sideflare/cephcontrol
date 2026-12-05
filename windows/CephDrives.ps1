# CephDrives.ps1 - map CephFS datasets to drive letters on Windows.
# Dot-sourced by CephControl.ps1 (the "Ceph drives" card) and Mount-CephDrives.ps1 (logon task).
#  * The dataset list is read live from the Samba gateway (`net view \\<NasHost>`): add or remove a share there
#    and the app follows.
#  * Native first: ceph-dokan mounts <CephRoot>/<dataset> straight from the cluster (needs Dokany + a Ceph for Windows
#    build and a cephx key in C:\ProgramData\ceph). Samba is the fallback if the native mount fails.
#  * No passwords here: the Samba credential is stored once with `cmdkey` (install.ps1 does it).
# Settings: cephcontrol.json next to this file (see cephcontrol.example.json). Choices: ceph-drives.json.
$CCDir = $PSScriptRoot; if (-not $CCDir) { $CCDir = Split-Path -Parent $MyInvocation.MyCommand.Path }
$CCSettings = Get-Content (Join-Path $CCDir 'cephcontrol.json') -Raw | ConvertFrom-Json
$CephNas = $CCSettings.NasHost
$CephDrivesCfg = Join-Path $CCDir 'ceph-drives.json'
$CephDefaultLetters = @{}; if ($CCSettings.DefaultLetters) { $CCSettings.DefaultLetters.PSObject.Properties | ForEach-Object { $CephDefaultLetters[$_.Name] = $_.Value } }
# per-dataset preferred Samba servers (e.g. a share that also exists on a closer host), else the NAS
$CephSmbOverride = @{}; if ($CCSettings.SmbPreferred) { $CCSettings.SmbPreferred.PSObject.Properties | ForEach-Object { $CephSmbOverride[$_.Name] = @($_.Value) } }
$CephDokan = $CCSettings.Native.CephDokan

function Get-CephShareList {
  $out = cmd /c "net view \\$CephNas 2>nul"
  $list = @($out | Where-Object { $_ -match '^(\S+)\s+Disk\b' } | ForEach-Object { ($_ -split '\s+')[0] } | Sort-Object)
  if (-not $list) { $list = @((Get-CephDriveConfig).Keys | Sort-Object) }      # gateway down: last known list
  return $list
}
function Get-CephDriveConfig {
  $cfg = [ordered]@{}
  if (Test-Path $CephDrivesCfg) {
    (Get-Content $CephDrivesCfg -Raw | ConvertFrom-Json).PSObject.Properties | ForEach-Object {
      if ($_.Value -is [bool]) { $cfg[$_.Name] = @{ letter = $CephDefaultLetters[$_.Name]; boot = $_.Value } }
      else { $cfg[$_.Name] = @{ letter = "$($_.Value.letter)"; boot = [bool]$_.Value.boot } }
    }
  }
  return $cfg
}
function Save-CephDriveConfig($cfg) { ($cfg | ConvertTo-Json) | Set-Content -Encoding UTF8 $CephDrivesCfg }
function Get-NetDrives { Get-CimInstance Win32_LogicalDisk -ErrorAction SilentlyContinue }
# settings entry for a dataset; new datasets get their default letter, their first letter, or the highest free one
function Get-CephShareSetting($cfg, $share) {
  if (-not $cfg.Contains($share)) {
    $taken = @($cfg.Values | ForEach-Object { $_.letter }) + @(Get-NetDrives | ForEach-Object { $_.DeviceID.TrimEnd(':') })
    $l = $CephDefaultLetters[$share]
    if (-not $l -or $l -in $taken) { $l = "$($share[0])".ToUpper() }
    if ($l -in $taken -or $l -lt 'D') { $l = ([char[]](90..68) | ForEach-Object { "$_" } | Where-Object { $_ -notin $taken } | Select-Object -First 1) }
    $cfg[$share] = @{ letter = $l; boot = $false }
  }
  return $cfg[$share]
}
function Test-IsCephDrive($d, $share) { ($d.DriveType -eq 4 -and $d.ProviderName -match "\\$share$") -or ($d.VolumeName -eq "Ceph $share") }
function Get-CephShareLetter($share) {
  $d = Get-NetDrives | Where-Object { Test-IsCephDrive $_ $share } | Select-Object -First 1
  if ($d) { return $d.DeviceID.TrimEnd(':') } else { return $null }
}
function Get-CephShareMode($share) {
  $d = Get-NetDrives | Where-Object { Test-IsCephDrive $_ $share } | Select-Object -First 1
  if (-not $d) { return $null }; if ($d.DriveType -eq 4) { 'smb' } else { 'native' }
}
function Get-FreeLetters($share) {
  $used = @(Get-NetDrives | ForEach-Object { $_.DeviceID.TrimEnd(':') })
  $own = Get-CephShareLetter $share
  return @([char[]](68..90) | ForEach-Object { "$_" } | Where-Object { $_ -notin $used -or $_ -eq $own })
}
function Mount-CephNative($share, $letter) {
  if (-not $CephDokan -or -not (Test-Path $CephDokan)) { return $false }
  $root = ($CCSettings.Native.CephRoot.TrimEnd('/') + '/' + $share.ToLower())
  $a = "-c `"$($CCSettings.Native.CephConf)`" --id $($CCSettings.Native.CephId) -l $letter --root-path $root --win-vol-name `"Ceph $share`""
  Start-Process $CephDokan -ArgumentList $a -WindowStyle Hidden | Out-Null
  for ($i = 0; $i -lt 20; $i++) { Start-Sleep -Milliseconds 500; if (Test-Path "${letter}:\") { return $true } }
  return $false
}
function Mount-CephDrive($share, $letter) {
  if (Get-CephShareLetter $share) { Dismount-CephDrive $share }                       # remap: release the old letter first
  if (Get-NetDrives | Where-Object { $_.DeviceID -eq "${letter}:" }) { return "${letter}: is used by something else" }
  if (Mount-CephNative $share $letter) { return "${letter}: -> ceph:$($share.ToLower()) (native)" }
  $servers = if ($CephSmbOverride.Contains($share)) { $CephSmbOverride[$share] + @($CephNas) } else { @($CephNas) }
  foreach ($h in $servers) {
    cmd /c "net use ${letter}: /delete /y >nul 2>&1"
    cmd /c "net use ${letter}: \\$h\$share /persistent:no >nul 2>&1"                  # credential from cmdkey
    if (Test-Path "${letter}:\") { return "${letter}: -> \\$h\$share" }
  }
  return "${letter}: could not be mapped"
}
function Dismount-CephDrive($share) {
  $cur = Get-CephShareLetter $share; if (-not $cur) { return }
  if ((Get-CephShareMode $share) -eq 'native') { & $CephDokan unmap -l $cur 2>&1 | Out-Null } else { cmd /c "net use ${cur}: /delete /y >nul 2>&1" }
}
