#!/bin/zsh
# build.sh - builds ~/Applications/CephControl.app (menu-bar app) and a LaunchAgent that starts it at login with --login.
set -e
cd "$(dirname "$0")"
APP=~/Applications/CephControl.app
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
swiftc -O -parse-as-library -target x86_64-apple-macos14.0 CephControl.swift -o "$APP/Contents/MacOS/CephControl"
# icon: ceph-control.png -> .icns
rm -rf icon.iconset; mkdir icon.iconset
for s in 16 32 64 128 256 512; do
  sips -z $s $s ceph-control.png --out icon.iconset/icon_${s}x${s}.png >/dev/null
  d=$((s*2)); [ $d -le 1024 ] && sips -z $d $d ceph-control.png --out icon.iconset/icon_${s}x${s}@2x.png >/dev/null
done
iconutil -c icns icon.iconset -o "$APP/Contents/Resources/AppIcon.icns"
cat > "$APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>CephControl</string>
  <key>CFBundleIdentifier</key><string>io.github.cephcontrol</string>
  <key>CFBundleExecutable</key><string>CephControl</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
</dict></plist>
EOF
codesign --force --deep -s - "$APP"
# start at login (mounts the "On login" datasets)
cat > ~/Library/LaunchAgents/io.github.cephcontrol.plist <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>io.github.cephcontrol</string>
  <key>ProgramArguments</key><array><string>$APP/Contents/MacOS/CephControl</string><string>--login</string></array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><false/>
</dict></plist>
EOF
# first run: settings + Keychain password
SUP=~/Library/Application\ Support/CephControl; mkdir -p "$SUP"
[ -f "$SUP/settings.json" ] || { cp settings.example.json "$SUP/settings.json"; echo "edit $SUP/settings.json, then run build.sh again"; open -e "$SUP/settings.json"; exit 0; }
NAS=$(python3 -c "import json,sys;print(json.load(open(sys.argv[1]))['nasHost'])" "$SUP/settings.json")
USR=$(python3 -c "import json,sys;print(json.load(open(sys.argv[1]))['smbUser'])" "$SUP/settings.json")
security find-internet-password -a "$USR" -s "$NAS" >/dev/null 2>&1 || {
  read -s "PW?Samba password for $USR@$NAS: "; echo
  security add-internet-password -a "$USR" -s "$NAS" -r 'smb ' -l "$NAS (CephControl)" -w "$PW" -T /usr/bin/security -T /usr/bin/smbutil
}
launchctl bootout gui/$(id -u)/io.github.cephcontrol 2>/dev/null || true; launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/io.github.cephcontrol.plist
echo built "$APP"
