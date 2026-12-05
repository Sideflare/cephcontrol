# Mount-CephDrives.ps1 - logon task: maps every dataset ticked "On boot" in CephControl.
# Retries for ~5 min because the network and the cluster may come up after Windows does.
. (Join-Path $PSScriptRoot 'CephDrives.ps1')
$cfg = Get-CephDriveConfig
$want = @($cfg.Keys | Where-Object { $cfg[$_].boot })
for ($i = 0; $i -lt 30 -and $want; $i++) {
  $want = @($want | Where-Object { (Get-CephShareLetter $_) -ne $cfg[$_].letter } | Where-Object { (Mount-CephDrive $_ $cfg[$_].letter) -notmatch '->' })
  if ($want) { Start-Sleep 10 }
}
if ($want) { "not mapped yet: $($want -join ', ')" } else { 'all Ceph drives mapped' }
