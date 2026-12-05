# install.ps1 - installs CephControl for Windows. Run from an elevated PowerShell in this folder:
#   powershell -ExecutionPolicy Bypass -File install.ps1 [-InstallDir C:\CephControl]
param([string]$InstallDir = 'C:\CephControl')
$ErrorActionPreference = 'Stop'
New-Item -ItemType Directory -Force $InstallDir | Out-Null
foreach ($f in 'CephControl.ps1','CephDrives.ps1','Mount-CephDrives.ps1','CephControl.cs','ceph-control.ico') { Copy-Item (Join-Path $PSScriptRoot $f) $InstallDir -Force }
$cfg = Join-Path $InstallDir 'cephcontrol.json'
if (-not (Test-Path $cfg)) {
  Copy-Item (Join-Path $PSScriptRoot 'cephcontrol.example.json') $cfg
  Write-Host "Edit $cfg (NasHost, Native, Node) and run install.ps1 again." -ForegroundColor Yellow
  notepad $cfg; exit 0
}
$s = Get-Content $cfg -Raw | ConvertFrom-Json
# Samba credential, stored once in Windows Credential Manager (never in a file)
$c = Get-Credential -Message "Samba login for \\$($s.NasHost)"
$hosts = @($s.NasHost); if ($s.SmbPreferred) { $s.SmbPreferred.PSObject.Properties | ForEach-Object { $hosts += $_.Value } }
foreach ($h in ($hosts | Select-Object -Unique)) { cmdkey /add:$h /user:$($c.UserName) /pass:$($c.GetNetworkCredential().Password) | Out-Null }
# launcher exe with the icon
$csc = Get-ChildItem "$env:WINDIR\Microsoft.NET\Framework64\v4*\csc.exe" | Select-Object -Last 1
& $csc.FullName /nologo /target:winexe "/win32icon:$InstallDir\ceph-control.ico" "/out:$InstallDir\CephControl.exe" "$InstallDir\CephControl.cs"
$lnk = (New-Object -ComObject WScript.Shell).CreateShortcut("$env:PUBLIC\Desktop\CephControl.lnk")
$lnk.TargetPath = "$InstallDir\CephControl.exe"; $lnk.WorkingDirectory = $InstallDir; $lnk.IconLocation = "$InstallDir\CephControl.exe,0"; $lnk.Save()
# logon task: mount the "On boot" datasets
$a = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$InstallDir\Mount-CephDrives.ps1`""
$t = New-ScheduledTaskTrigger -AtLogOn -User $env:USERNAME
Register-ScheduledTask -TaskName 'CephControl-Mount' -Action $a -Trigger $t -RunLevel Highest -Force | Out-Null
Write-Host "Installed to $InstallDir. CephControl.exe is on the desktop." -ForegroundColor Green
