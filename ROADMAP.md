# Roadmap

Paused until the week of 2026-12-07.

## Next
- **Settings tab** in both apps: edit `cephcontrol.json` / `settings.json` in the UI (gateway, credentials, native client paths, node card, default letters), test-connection buttons.
- **Windows native client on current Ceph (v20 Tentacle):** finish the MinGW cross-build (`win32_build.sh`), bundle `ceph-dokan` + DLLs, use aes256k keys, drop the legacy-AES exception.
- **macOS native client:** libcephfs + ceph-fuse v20 built on macOS, linked against fuse-t (no kernel extension), native-first like Windows.
- Native / Samba indicator per dataset; speed test per dataset.

## Later: full-featured "CephGUI" companion
- Cluster overview: nodes, mons, OSDs (up/in, latency, SMART), PG states, recovery progress.
- Pools and CephFS: usage, quotas, data pools per directory, snapshots.
- Alerts: tray / menu-bar notifications on health changes, disk faults, dropped mounts.
- Safe actions with guards (OSD restart with noout, MDS failback checks), log viewer.
- Setup wizard: client mode (install Ceph for Windows / fuse-t, fetch a scoped key) and node mode (Hyper-V VM + disk passthrough + join).
- Credentials in Windows Credential Manager / macOS Keychain only; update check.
