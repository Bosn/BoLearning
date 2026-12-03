#!/bin/bash
# Embed the self-contained WidgetKit extension before the containing app is signed.
set -euo pipefail
app=$(cd "${1:?Usage: scripts/widget/build.sh path/to/BoLearn.app}" && pwd -P)
cd "$(dirname "$0")/../.."
source_dir="Widgets/BoLearnWidget"
widget="$app/Contents/PlugIns/BoLearnWidget.appex"
host_executable="$app/Contents/MacOS/BoLearn"
host_info="$app/Contents/Info.plist"
binary="$widget/Contents/MacOS/BoLearnWidget"
mkdir -p "$widget/Contents/MacOS" "$widget/Contents/Resources"
cp scripts/widget/Info.plist "$widget/Contents/Info.plist"
host_id=$(plutil -extract CFBundleIdentifier raw "$host_info")
plutil -replace CFBundleIdentifier -string "$host_id.widget" "$widget/Contents/Info.plist"
for key in CFBundleShortVersionString CFBundleVersion; do
    version=$(plutil -extract "$key" raw "$host_info")
    plutil -insert "$key" -string "$version" "$widget/Contents/Info.plist"
done

sdk=$(xcrun --sdk macosx --show-sdk-path)
minimum=$(plutil -extract LSMinimumSystemVersion raw "$host_info")
plutil -replace LSMinimumSystemVersion -string "$minimum" "$widget/Contents/Info.plist"
build_dir=$(mktemp -d "${TMPDIR:-/tmp}/BoLearn-widget-build.XXXXXXXX")
trap 'rm -rf "$build_dir"' EXIT
binaries=()
for arch in $(lipo -archs "$host_executable"); do
    slice="$build_dir/widget-$arch"
    # Match Xcode's macOS app-extension entry point. The system asks this process
    # for descriptors and timelines through Foundation's extension bootstrap.
    xcrun swiftc -sdk "$sdk" -target "$arch-apple-macosx$minimum" -O -parse-as-library \
        -application-extension -Xlinker -e -Xlinker _NSExtensionMain -module-name BoLearnWidget \
        Sources/BoLearn/Design/Theme.swift Sources/BoLearn/App/AppLanguage.swift Sources/BoLearn/App/StudyWidgetRoute.swift \
        "$source_dir"/*.swift -o "$slice"
    binaries+=("$slice")
done
lipo -create "${binaries[@]}" -output "$binary"
strip -S -x "$binary"
for catalog in "$source_dir"/Resources/*.xcstrings; do
    xcrun xcstringstool compile "$catalog" --output-directory "$widget/Contents/Resources" >/dev/null
done
codesign --force --sign - --entitlements scripts/widget/BoLearnWidget.entitlements "$widget"
codesign --verify --strict "$widget"
