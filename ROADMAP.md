# Roadmap

Paused until the week of 2026-12-07.

## Bugs seen 2026-12-05 (Windows, fix first)
- Header logo renders as noise: `Drawing.Icon(path,64,64).ToBitmap()` picks a bad ICO frame → load a PNG instead.
- "Â·" in subtitle/footer: PS 5.1 reads the UTF-8 script as ANSI → save scripts as UTF-8 **with BOM** (or use `[char]0x00B7`).
- Health badge says "cluster no answer" while the node rows work → check the generated `$statusCmd` health line.
- Window can't be resized or maximized (`FixedSingle`, `MaximizeBox=$false`) → resizable layout with anchors; drives list should grow.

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
