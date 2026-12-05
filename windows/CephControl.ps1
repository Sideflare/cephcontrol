# CephControl.ps1 - Windows control window for a Hyper-V Ceph node and for CephFS drive letters.
# Left card ("Ceph node", optional): a Linux VM running Ceph daemons on this Windows host - VM state, each daemon as seen
#   inside the VM (over SSH), its OSDs as the cluster sees them, restart buttons.
# Right card ("Ceph drives"): every dataset with a drive letter, Map/Un-map and "On boot" (CephDrives.ps1).
# Settings: cephcontrol.json next to this file. Launched by CephControl.exe (CephControl.cs). Needs admin for the VM buttons.
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
[Windows.Forms.Application]::EnableVisualStyles()
$CCDir = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $CCDir 'CephDrives.ps1')                      # also loads $CCSettings
$N = $CCSettings.Node; $NodeOn = [bool]($N -and $N.Enabled)
$VmName = $N.VmName; $Ip = $N.VmHost; $Key = $N.SshKey
$Icon = Join-Path $CCDir 'ceph-control.ico'

# ---- theme (matches the icon: deep navy + Ceph red) ----
$C = @{ bg = [Drawing.Color]::FromArgb(18, 21, 38); card = [Drawing.Color]::FromArgb(28, 32, 56); edge = [Drawing.Color]::FromArgb(48, 54, 88)
        text = [Drawing.Color]::FromArgb(230, 233, 245); dim = [Drawing.Color]::FromArgb(140, 148, 180); red = [Drawing.Color]::FromArgb(236, 58, 62)
        ok = [Drawing.Color]::FromArgb(64, 196, 120); warn = [Drawing.Color]::FromArgb(240, 180, 60); bad = [Drawing.Color]::FromArgb(236, 72, 72)
        btn = [Drawing.Color]::FromArgb(40, 46, 78); btnHot = [Drawing.Color]::FromArgb(56, 63, 104) }
$F = @{ title = New-Object Drawing.Font('Segoe UI Semibold', 17); sub = New-Object Drawing.Font('Segoe UI', 9.5)
        head = New-Object Drawing.Font('Segoe UI Semibold', 11); body = New-Object Drawing.Font('Segoe UI', 10)
        small = New-Object Drawing.Font('Segoe UI', 8.5); pill = New-Object Drawing.Font('Segoe UI Semibold', 9) }

function Invoke-VM([string]$cmd, [int]$t = 6) {
  $b64 = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($cmd.Replace("`r", '')))
  # Start-Process with file redirects: "& ssh.exe" and pipe-redirected Process objects can hang on Windows OpenSSH.
  $o = Join-Path $env:TEMP 'cc-out.txt'; $e = Join-Path $env:TEMP 'cc-err.txt'
  $a = "-n -i `"$Key`" -o BatchMode=yes -o ConnectTimeout=$t root@$Ip `"echo $b64 | base64 -d | bash`""
  $p = Start-Process ssh.exe -ArgumentList $a -RedirectStandardOutput $o -RedirectStandardError $e -PassThru -WindowStyle Hidden
  if (-not $p.WaitForExit(($t + 40) * 1000)) { try { $p.Kill() } catch {}; return '' }
  return (Get-Content $o -Raw)
}
$Units = @($N.Mon, $N.Mgr, $N.Mds) + @($N.Osds | ForEach-Object { "ceph-osd@$_" }) + @('smbd') | Where-Object { $_ }
$osdRx = ($N.Osds -join '|')
$statusCmd = "for u in $($Units -join ' '); do echo `"`$u=`$(systemctl is-active `$u)`"; done`n" +
  "if ip -6 addr | grep '$($N.CephIPv6)' | grep -q dadfailed; then echo v6=DUPLICATE; elif ip -6 addr | grep -q '$($N.CephIPv6)'; then echo v6=ok; else echo v6=missing; fi`n" +
  "timeout 8 ceph osd dump 2>/dev/null | awk '/^osd\.($osdRx) /{print `$1`"=`"`$2}'`n" +
  "echo `"health=`$(timeout 8 ceph health 2>/dev/null | cut -c1-60)`""


# ---- helpers ----
function New-Lbl($text, $font, $color, $x, $y, $w, $h, $parent, $align = 'MiddleLeft') {
  $l = New-Object Windows.Forms.Label; $l.Text = $text; $l.Font = $font; $l.ForeColor = $color; $l.BackColor = [Drawing.Color]::Transparent
  $l.Location = New-Object Drawing.Point($x, $y); $l.Size = New-Object Drawing.Size($w, $h); $l.TextAlign = $align; $parent.Controls.Add($l); return $l
}
function New-Btn($text, $x, $y, $w, $parent, $danger = $false) {
  $b = New-Object Windows.Forms.Button; $b.Text = $text; $b.Font = $F.body; $b.FlatStyle = 'Flat'; $b.ForeColor = $C.text
  $b.BackColor = $(if ($danger) { [Drawing.Color]::FromArgb(110, 30, 40) } else { $C.btn }); $b.FlatAppearance.BorderColor = $(if ($danger) { $C.red } else { $C.edge })
  $b.FlatAppearance.MouseOverBackColor = $(if ($danger) { [Drawing.Color]::FromArgb(150, 40, 50) } else { $C.btnHot })
  $b.Location = New-Object Drawing.Point($x, $y); $b.Size = New-Object Drawing.Size($w, 34); $b.Cursor = 'Hand'; $parent.Controls.Add($b); return $b
}
function New-Card($title, $x, $y, $w, $h) {
  $p = New-Object Windows.Forms.Panel; $p.BackColor = $C.card; $p.Location = New-Object Drawing.Point($x, $y); $p.Size = New-Object Drawing.Size($w, $h)
  $p.Add_Paint({ param($s, $e) $pen = New-Object Drawing.Pen($C.edge); $e.Graphics.DrawRectangle($pen, 0, 0, $s.Width - 1, $s.Height - 1)
                 $e.Graphics.FillRectangle((New-Object Drawing.SolidBrush($C.red)), 0, 0, 4, 34) })
  $null = New-Lbl $title $F.head $C.text 16 6 ($w - 30) 24 $p; $form.Controls.Add($p); return $p
}
function Set-Pill($lbl, $text, $state) {
  $lbl.Text = " $text "; $lbl.ForeColor = $(switch ($state) { 'ok' { $C.ok } 'warn' { $C.warn } default { $C.bad } })
}
function State-Of($v) { if ($v -in 'active', 'up', 'ok', 'Running', 'reachable' -or $v -like 'HEALTH_OK*') { 'ok' } elseif ($v -like 'HEALTH_WARN*' -or $v -in 'Starting', 'activating') { 'warn' } else { 'bad' } }

# ---- window ----
$form = New-Object Windows.Forms.Form
$form.Text = 'CephControl'; $form.ClientSize = New-Object Drawing.Size(880, 560); $form.StartPosition = 'CenterScreen'
$form.FormBorderStyle = 'FixedSingle'; $form.MaximizeBox = $false; $form.BackColor = $C.bg; $form.ForeColor = $C.text
if (Test-Path $Icon) { $form.Icon = New-Object Drawing.Icon($Icon) }

# header
$logo = New-Object Windows.Forms.PictureBox; $logo.Location = New-Object Drawing.Point(20, 14); $logo.Size = New-Object Drawing.Size(48, 48); $logo.SizeMode = 'Zoom'
if (Test-Path $Icon) { $logo.Image = (New-Object Drawing.Icon($Icon, 64, 64)).ToBitmap() }
$form.Controls.Add($logo)
$null = New-Lbl $(if ($CCSettings.Title) { $CCSettings.Title } else { 'CephControl' }) $F.title $C.text 78 12 300 32 $form
$null = New-Lbl "$($CCSettings.Subtitle)" $F.sub $C.dim 80 42 460 20 $form
$healthPill = New-Lbl ' checking… ' $F.head $C.dim 560 20 300 30 $form 'MiddleRight'

# node card
$node = New-Card 'Ceph node' 20 76 400 430
$rows = [ordered]@{ vm = 'Ceph VM (Hyper-V)'; share = "Samba on the VM"; v6 = "Ceph address $($N.CephIPv6)" }
if ($N.Mon) { $rows[$N.Mon] = 'Monitor' }; if ($N.Mgr) { $rows[$N.Mgr] = 'Manager' }; if ($N.Mds) { $rows[$N.Mds] = 'Metadata server' }
foreach ($o in $N.Osds) { $rows["ceph-osd@$o"] = "osd.$o process"; $rows["osd.$o"] = "osd.$o in cluster" }
$rows['smbd'] = 'Samba server'
$vals = @{}; $y = 42
foreach ($k in $rows.Keys) {
  $null = New-Lbl $rows[$k] $F.body $C.dim 18 $y 190 24 $node
  $vals[$k] = New-Lbl ' … ' $F.pill $C.dim 210 $y 175 24 $node 'MiddleRight'; $y += 26
}
$b1 = New-Btn 'Restart Ceph daemons' 16 336 180 $node; $b2 = New-Btn 'Restart Samba' 204 336 180 $node
$b3 = New-Btn 'Hard-restart VM' 16 378 180 $node $true; $b4 = New-Btn 'Refresh' 204 378 180 $node

# drives card (takes the whole width when there's no local Ceph node)
$drv = New-Card 'Ceph drives' 440 76 420 430
if (-not $NodeOn) { $node.Visible = $false; $drv.Location = New-Object Drawing.Point(20, 76); $form.ClientSize = New-Object Drawing.Size(460, 560) }
foreach ($h in @(@('Dataset', 18, 110), @('Drive', 140, 70), @('Mapping', 222, 90), @('On boot', 330, 70))) { $null = New-Lbl $h[0] $F.small $C.dim $h[1] 38 $h[2] 18 $drv }
$list = New-Object Windows.Forms.Panel; $list.Location = New-Object Drawing.Point(8, 58); $list.Size = New-Object Drawing.Size(404, 362); $list.AutoScroll = $true; $list.BackColor = $C.card
$drv.Controls.Add($list)

# footer
$foot = New-Lbl '' $F.small $C.dim 20 520 840 24 $form

# ---- node status ----
function Refresh-Status {
  if (-not $NodeOn) { $healthPill.Text = ''; $foot.Text = "Last refresh $(Get-Date -Format 'HH:mm:ss')"; return }
  $form.Cursor = 'WaitCursor'
  $vm = Get-VM -Name $VmName -ErrorAction SilentlyContinue
  $v = if ($vm) { "$($vm.State)" } else { 'not found' }; Set-Pill $vals.vm $v (State-Of $v)
  $v = if (Test-NetConnection $Ip -Port 445 -InformationLevel Quiet -WarningAction SilentlyContinue) { 'reachable' } else { 'unreachable' }; Set-Pill $vals.share $v (State-Of $v)
  $kv = @{}; foreach ($line in ((Invoke-VM $statusCmd) -split "`n")) { if ($line -match '^([^=]+)=(.*)$') { $kv[$Matches[1]] = $Matches[2].Trim() } }
  foreach ($k in @($rows.Keys)) { if ($k -in 'vm', 'share') { continue }; $v = $kv[$k]; if (-not $v) { $v = 'no answer' }; Set-Pill $vals[$k] $v (State-Of $v) }
  $h = $kv['health']; if (-not $h) { $h = 'no answer' }
  $healthPill.Text = "cluster  $h"; $healthPill.ForeColor = $(switch (State-Of $h) { 'ok' { $C.ok } 'warn' { $C.warn } default { $C.bad } })
  $foot.Text = "Last refresh $(Get-Date -Format 'HH:mm:ss')  ·  node every 20 s, drives every 60 s"
  $form.Cursor = 'Default'
}
function On-Click($b, $action) { $b.Add_Click({ $form.Cursor = 'WaitCursor'; & $action; Start-Sleep 3; Refresh-Status }.GetNewClosure()) }
$restartCmd = "systemctl reset-failed 'ceph*'; systemctl restart $((@($Units) | Where-Object { $_ -ne 'smbd' }) -join ' ')"
On-Click $b1 { Invoke-VM $restartCmd 30 | Out-Null }
On-Click $b2 { Invoke-VM 'systemctl restart smbd' | Out-Null }
On-Click $b3 { if ([Windows.Forms.MessageBox]::Show('Power-cycle the Ceph VM now? (its Ceph daemons and Samba drop for about a minute)', 'CephControl', 'YesNo', 'Warning') -eq 'Yes') {
  Stop-VM -Name $VmName -TurnOff -Force -Confirm:$false -ErrorAction SilentlyContinue; Start-VM -Name $VmName -ErrorAction SilentlyContinue; Start-Sleep 40 } }
On-Click $b4 { }

# ---- Ceph drives ----
$ui = @{}; $script:shareList = @(); $script:syncing = $false
function Save-Choice($s) {
  $cfg = Get-CephDriveConfig; $st = Get-CephShareSetting $cfg $s
  $st.letter = "$($ui[$s].cb.SelectedItem)".TrimEnd(':'); $st.boot = $ui[$s].bx.Checked; Save-CephDriveConfig $cfg
}
function Build-Rows {
  $list.Controls.Clear(); $ui.Clear(); $script:shareList = Get-CephShareList
  $cfg = Get-CephDriveConfig; $dy = 4
  foreach ($s in $script:shareList) {
    $st = Get-CephShareSetting $cfg $s
    $n = New-Lbl $s $F.body $C.text 10 ($dy + 2) 120 26 $list
    $cb = New-Object Windows.Forms.ComboBox; $cb.DropDownStyle = 'DropDownList'; $cb.FlatStyle = 'Flat'; $cb.Font = $F.body; $cb.Tag = $s
    $cb.BackColor = $C.btn; $cb.ForeColor = $C.text; $cb.Location = New-Object Drawing.Point(132, ($dy + 2)); $cb.Size = New-Object Drawing.Size(64, 26)
    $bt = New-Btn 'Map' 214 $dy 92 $list; $bt.Font = $F.pill; $bt.Tag = $s; $bt.Height = 30
    $bx = New-Object Windows.Forms.CheckBox; $bx.Tag = $s; $bx.Checked = [bool]$st.boot; $bx.BackColor = $C.card
    $bx.Location = New-Object Drawing.Point(338, ($dy + 6)); $bx.Size = New-Object Drawing.Size(20, 20)
    $bt.Add_Click({ param($b)
      $s = $b.Tag; $form.Cursor = 'WaitCursor'
      if (Get-CephShareLetter $s) { Dismount-CephDrive $s }
      else { Save-Choice $s; $r = Mount-CephDrive $s "$($ui[$s].cb.SelectedItem)".TrimEnd(':')
             if ($r -notmatch '->') { [Windows.Forms.MessageBox]::Show($r, 'CephControl') | Out-Null } }
      Refresh-Drives; $form.Cursor = 'Default' })
    $cb.Add_SelectedIndexChanged({ param($c)
      if ($script:syncing) { return }
      $s = $c.Tag; Save-Choice $s; $cur = Get-CephShareLetter $s; $new = "$($c.SelectedItem)".TrimEnd(':')
      if ($cur -and $cur -ne $new) { $form.Cursor = 'WaitCursor'; $r = Mount-CephDrive $s $new
        if ($r -notmatch '->') { [Windows.Forms.MessageBox]::Show($r, 'CephControl') | Out-Null }; Refresh-Drives; $form.Cursor = 'Default' } })
    $bx.Add_CheckedChanged({ param($x) if (-not $script:syncing) { Save-Choice $x.Tag } })
    $list.Controls.AddRange(@($cb, $bx)); $ui[$s] = @{ cb = $cb; bt = $bt; bx = $bx }; $dy += 34
  }
  Save-CephDriveConfig $cfg; Refresh-Drives
}
function Refresh-Drives {
  $script:syncing = $true; $cfg = Get-CephDriveConfig
  foreach ($s in @($ui.Keys)) {
    $u = $ui[$s]; if ($u.cb.DroppedDown) { continue }
    $cur = Get-CephShareLetter $s; $want = if ($cur) { $cur } else { (Get-CephShareSetting $cfg $s).letter }
    $free = Get-FreeLetters $s; if ($want -notin $free) { $free = @($want) + $free }
    $u.cb.Items.Clear(); foreach ($l in $free) { [void]$u.cb.Items.Add("${l}:") }; $u.cb.SelectedItem = "${want}:"
    if ($cur) { $u.bt.Text = 'Un-map'; $u.bt.ForeColor = $C.ok; $u.bt.FlatAppearance.BorderColor = $C.ok }
    else { $u.bt.Text = 'Map'; $u.bt.ForeColor = $C.text; $u.bt.FlatAppearance.BorderColor = $C.edge }
  }
  $script:syncing = $false
}

$timer = New-Object Windows.Forms.Timer; $timer.Interval = 20000; $timer.Add_Tick({ Refresh-Status }); $timer.Start()
$timer2 = New-Object Windows.Forms.Timer; $timer2.Interval = 60000
$timer2.Add_Tick({ $now = Get-CephShareList; if (($now -join ',') -ne ($script:shareList -join ',')) { Build-Rows } else { Refresh-Drives } }); $timer2.Start()
$form.Add_Shown({ Build-Rows; Refresh-Status })
[void]$form.ShowDialog()
