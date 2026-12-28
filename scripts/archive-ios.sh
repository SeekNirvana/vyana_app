#!/usr/bin/env bash
# Archive Vyana for TestFlight, without the widget, and leave it in Xcode's
# Organizer signed for App Store Connect. Uploads nothing.
#
# Why not Product > Archive: that signs for development first, which needs a
# registered iPhone, and the widget needs an app group Apple has not released
# to the team. So this archives unsigned, removes the widget, lets the export
# sign for distribution, and puts the signed app back in the archive.
set -euo pipefail

cd "$(dirname "$0")/.."
export LANG=en_US.UTF-8
TEAM=VJ9JM65S89
PB=/usr/libexec/PlistBuddy

full="$(awk '/^version:/{print $2; exit}' pubspec.yaml)"
name="${full%%+*}"; build="${full##*+}"
archive="$HOME/Library/Developer/Xcode/Archives/$(date +%Y-%m-%d)/Vyana $name ($build).xcarchive"
[[ ! -e "$archive" ]] || { echo "error: already exists: $archive" >&2; exit 1; }

work="$(mktemp -d)"
log="build/archive-ios.log"
mkdir -p build "$(dirname "$archive")"
trap 'rm -rf "$work"' EXIT

echo "Vyana $name ($build). Log: $log"
flutter build ios --release --flavor googlePlay --config-only > "$log" 2>&1 \
  || { tail -30 "$log"; exit 1; }

echo "Archiving..."
xcodebuild -workspace ios/Runner.xcworkspace -scheme googlePlay \
  -configuration Release-googlePlay -destination 'generic/platform=iOS' \
  -archivePath "$archive" CODE_SIGNING_ALLOWED=NO archive >> "$log" 2>&1 \
  || { grep 'error:' "$log" | sort -u; exit 1; }

app="$archive/Products/Applications/Runner.app"

# Transcribe finds this by name while the app runs. See post_install in the
# Podfile: without it the archive still builds, and fails on the phone.
xcrun dyld_info -exports "$app/Runner" | grep '_request$' > /dev/null \
  || { echo "error: the speech model's code is missing from the app" >&2; exit 1; }
rm -rf "$app/PlugIns" "$archive/dSYMs/VyanaWidget.appex.dSYM"
cp ios/Runner/Runner.entitlements "$work/app.entitlements"
$PB -c 'Delete :com.apple.security.application-groups' "$work/app.entitlements"
for framework in "$app"/Frameworks/*; do
  codesign -f -s - "$framework" >> "$log" 2>&1
done
codesign -f -s - --entitlements "$work/app.entitlements" "$app" >> "$log" 2>&1

echo "Signing for App Store Connect..."
cat > "$work/export.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
  <key>method</key><string>app-store-connect</string>
  <key>destination</key><string>export</string>
  <key>signingStyle</key><string>automatic</string>
  <key>teamID</key><string>$TEAM</string>
  <key>manageAppVersionAndBuildNumber</key><false/>
</dict></plist>
PLIST
xcodebuild -exportArchive -archivePath "$archive" \
  -exportOptionsPlist "$work/export.plist" -exportPath "$work/export" \
  -allowProvisioningUpdates >> "$log" 2>&1 \
  || { grep -i 'error' "$log" | sort -u | tail -20; exit 1; }

ditto -x -k "$work"/export/*.ipa "$work/ipa"
rm -rf "$app"
ditto "$work"/ipa/Payload/Runner.app "$app"
identity="$(codesign -dvv "$app" 2>&1 | sed -n 's/^Authority=//p' | head -1)"
info="$archive/Info.plist"
for pair in "Team:$TEAM" "SigningIdentity:$identity"; do
  key="${pair%%:*}"; value="${pair#*:}"
  $PB -c "Delete :ApplicationProperties:$key" "$info" 2>/dev/null || true
  $PB -c "Add :ApplicationProperties:$key string $value" "$info"
done
codesign --verify --deep --strict "$app"

echo "Ready: $archive"
echo "Open it, then Distribute App > App Store Connect:"
echo "  open \"$archive\""
