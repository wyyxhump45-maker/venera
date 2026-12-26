#!/usr/bin/env bash
set -euo pipefail
work=$(mktemp -d)
device=$(xcrun simctl list devices available -j | python3 -c '
import sys,json
d=json.load(sys.stdin)["devices"]
phones=[p for k in sorted(d,reverse=True) if "iOS-26-" in k for p in d[k] if "iPhone" in p["name"]]
print(next((p for p in phones if p["name"]=="iPhone 17"),phones[0])["udid"])')
echo "Booting $device"
xcrun simctl boot "$device"
trap 'xcrun simctl shutdown "$device" || true' EXIT
app="$work/GlassProbe.app"
mkdir "$app"
sed '/^import Flutter$/d' ios/Runner/Glass.swift > "$work/Glass.swift"
xcrun --sdk iphonesimulator swiftc -swift-version 5 -parse-as-library -target "$(uname -m)-apple-ios26.0-simulator" \
  -sdk "$(xcrun --sdk iphonesimulator --show-sdk-path)" "$work/Glass.swift" test/ios/Probe.swift -o "$app/GlassProbe"
identifier=org.example.veneraglassprobe
cat > "$app/Info.plist" <<PLIST
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>$identifier</string>
<key>CFBundleExecutable</key><string>GlassProbe</string>
<key>CFBundleName</key><string>GlassProbe</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>UILaunchScreen</key><dict/>
</dict></plist>
PLIST
codesign -s - --force "$app"
xcrun simctl bootstatus "$device" -b
xcrun simctl install "$device" "$app"
xcrun simctl launch --stdout="$work/output" --stderr="$work/error" "$device" "$identifier"
data=$(xcrun simctl get_app_container "$device" "$identifier" data)
for i in {1..45}; do
  if test -s "$data/Documents/result.txt"; then
    cat "$data/Documents/result.txt"
    echo
    if grep -q 'Unable to simultaneously satisfy constraints' "$work/error"; then
      cat "$work/error"
      exit 1
    fi
    exit 0
  fi
  sleep 1
done
cat "$work/error" || true
exit 1
