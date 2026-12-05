# CephControl

Small desktop companions for a home Ceph cluster: see cluster health, map CephFS datasets as drives, and (on Windows)
look after a Hyper-V VM that runs Ceph daemons on the same machine.

<img src="icon.png" width="96" align="right">

| | Windows | macOS |
|---|---|---|
| UI | WinForms window (PowerShell), dark theme | Menu-bar app (SwiftUI) |
| Datasets | Read live from the Samba gateway (`net view`) | Read live from the Samba gateway (`smbutil view`) |
| Mapping | **Native CephFS first** (ceph-dokan), Samba fallback | Samba (tuned) |
| At login | "On boot" per dataset (scheduled task) | "On login" per dataset (LaunchAgent) |
| Local Ceph node card | Hyper-V VM state, daemons, OSDs, restart buttons | – |
| Secrets | Windows Credential Manager (`cmdkey`) + `C:\ProgramData\ceph\keyring` | login Keychain |

## Windows
1. For native mounts: install [Dokany](https://github.com/dokan-dev/dokany/releases) and a Ceph for Windows build
   (e.g. [Cloudbase](https://cloudbase.it/ceph-for-windows/); `msiexec /a` extracts it if the RBD driver won't install).
   Put `ceph.conf` and a cephx keyring for your client in `C:\ProgramData\ceph`
   (`ceph fs authorize <fs> client.<name> / rw`). Note: Squid-era Windows builds can't read aes256k keys.
2. `cd windows; powershell -ExecutionPolicy Bypass -File install.ps1` → edit `cephcontrol.json` → run it again.
   It stores the Samba credential with `cmdkey`, builds `CephControl.exe` with the icon, puts it on the desktop and
   registers the `CephControl-Mount` logon task.
3. Without a local Ceph VM set `"Node": { "Enabled": false }` and only the drives card is shown.

## macOS
`cd mac; zsh build.sh` → edit `~/Library/Application Support/CephControl/settings.json` → `zsh build.sh` again.
It builds `~/Applications/CephControl.app`, asks once for the Samba password (stored in the Keychain) and starts
the app at login. Faster SMB on macOS: `/etc/nsmb.conf` with `protocol_vers_map=4`, `signing_required=no`, `mc_on=yes`.

## Samba gateway tips
`use sendfile = yes`, `min receivefile size = 16384`, `server multi channel support = yes`, and for Macs
`vfs objects = fruit streams_xattr` with `fruit:metadata = stream`, `fruit:posix_rename = yes`, `fruit:nfs_aces = no`.

MIT licensed.
