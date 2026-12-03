#!/bin/bash
# Verify a packaged native widget. Registration uses a fresh, uniquely identified host copy.
#   scripts/tests/widget-smoke.sh dist/BoLearn.app [--package-only | --simulate]
set -euo pipefail
app="${1:?Usage: scripts/tests/widget-smoke.sh path/to/BoLearn.app [--package-only | --simulate]}"
appex_relative="Contents/PlugIns/BoLearnWidget.appex"
widget="$app/$appex_relative"
host_plist="$app/Contents/Info.plist"
widget_plist="$widget/Contents/Info.plist"
expected_id="$(plutil -extract CFBundleIdentifier raw "$host_plist").widget"
test "$(plutil -extract CFBundleIdentifier raw "$widget_plist")" = "$expected_id"
test "$(plutil -extract NSExtension.NSExtensionPointIdentifier raw "$widget_plist")" = "com.apple.widgetkit-extension"
test "$(plutil -extract CFBundlePackageType raw "$widget_plist")" = 'XPC!'
for key in CFBundleVersion CFBundleShortVersionString LSMinimumSystemVersion; do
    test "$(plutil -extract "$key" raw "$widget_plist")" = "$(plutil -extract "$key" raw "$host_plist")"
done
binary="$widget/Contents/MacOS/$(plutil -extract CFBundleExecutable raw "$widget_plist")"
test -x "$binary"
test "$(lipo -archs "$binary")" = "$(lipo -archs "$app/Contents/MacOS/BoLearn")"
for locale in en zh-Hans ja ko; do
    strings="$widget/Contents/Resources/$locale.lproj/Localizable.strings"
    test -n "$(plutil -extract 'widget\.name' raw "$strings")"
done
otool -L "$binary" | grep -qF 'WidgetKit.framework'
nm -u "$binary" | awk '$NF == "_NSExtensionMain" { found=1 } END { exit !found }'
codesign --verify --deep --strict "$app"
codesign -d --entitlements - --xml "$widget" 2>/dev/null |
    python3 -c 'import plistlib, sys; assert plistlib.loads(sys.stdin.buffer.read()) == {"com.apple.security.app-sandbox": True}'
echo "PASS: signed native WidgetKit bundle, host compatibility, sandbox and four localized resources"

mode=${2:---register}
case "$mode" in
    --package-only) exit 0 ;;
    --register|--simulate) ;;
    *) echo "Unknown test mode: $mode" >&2; exit 2 ;;
esac
registry='/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister'
temporary=$(mktemp -d "${TMPDIR:-/tmp}/BoLearn-widget-discovery.XXXXXXXX")
nonce=$(uuidgen | tr '[:upper:]' '[:lower:]')
display_name="BoLearn Widget QA $nonce"
fixture="$temporary/WidgetDiscovery.app"
if [[ "$mode" == "--simulate" ]]; then
    mkdir -p "$HOME/Applications"
    fixture="$HOME/Applications/$display_name.app"
fi
extension="$fixture/$appex_relative"
[[ ! -e "$fixture" ]] || { echo "Test fixture path is already in use" >&2; exit 2; }
cleanup() {
    pluginkit -r "$extension" >/dev/null 2>&1 || true
    "$registry" -u "$fixture" >/dev/null 2>&1 || true
    if [[ "$mode" == "--simulate" ]]; then rm -rf "$fixture"; fi
    rm -rf "$temporary"
}
trap cleanup EXIT
# Finish changing identifiers before the temporary copy ever appears as an app bundle.
staged="$temporary/staging"
ditto "$app" "$staged"
identifier="org.bolearn.discovery.$nonce"
plutil -replace CFBundleIdentifier -string "$identifier" "$staged/Contents/Info.plist"
plutil -remove CFBundleURLTypes "$staged/Contents/Info.plist" 2>/dev/null || true
plutil -replace CFBundleIdentifier -string "$identifier.widget" "$staged/$appex_relative/Contents/Info.plist"
if [[ "$mode" == "--simulate" ]]; then
    # Launch a content-free fixture once, as for a newly installed macOS widget host.
    # The real learning app and its library are never opened by this smoke.
    for plist in "$staged/Contents/Info.plist" "$staged/$appex_relative/Contents/Info.plist"; do
        plutil -replace CFBundleName -string "$display_name" "$plist"
        /usr/libexec/PlistBuddy -c "Set :CFBundleDisplayName $display_name" "$plist" 2>/dev/null ||
            /usr/libexec/PlistBuddy -c "Add :CFBundleDisplayName string $display_name" "$plist"
    done
    cat > "$temporary/fixture.swift" <<'SWIFT'
import AppKit
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
Timer.scheduledTimer(withTimeInterval: 3, repeats: false) { _ in NSApplication.shared.terminate(nil) }
app.run()
SWIFT
    swiftc "$temporary/fixture.swift" -o "$staged/Contents/MacOS/BoLearn"
fi
codesign --force --sign - --preserve-metadata=entitlements "$staged/$appex_relative"
mv "$staged" "$fixture"
codesign --force --sign - "$fixture"
codesign --verify --deep --strict "$fixture"
"$registry" -f "$fixture"
pluginkit -a "$extension"
matches=$(pluginkit -m -A -D -p com.apple.widgetkit-extension -i "$identifier.widget" -vv)
[[ "$matches" == *"$identifier.widget("* && "$matches" == *"SDK = com.apple.widgetkit-extension"* ]]
echo "PASS: macOS PlugInKit discovered the isolated desktop widget in its signed host app"

if [[ "$mode" == "--simulate" ]]; then
    open -g -n -W "$fixture"
    swiftc "$(dirname "$0")/widget-simulator-smoke.swift" -o "$temporary/simulator-smoke"
    "$temporary/simulator-smoke" "$display_name" "$extension/Contents/Resources"
fi
