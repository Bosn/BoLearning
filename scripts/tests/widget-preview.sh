#!/bin/bash
# Render the real native widget content in an isolated preview bundle, without launching the learning library.
set -euo pipefail
cd "$(dirname "$0")/../.."
output="${1:-.build/widget-snapshots}"
preview=$(mktemp -d "${TMPDIR:-/tmp}/BoLearn-widget-preview.XXXXXXXX")
trap 'rm -rf "$preview"' EXIT
contents="$preview/WidgetPreview.app/Contents"
mkdir -p "$contents/MacOS" "$contents/Resources"
plutil -create xml1 "$contents/Info.plist"
plutil -insert CFBundleIdentifier -string org.bolearn.preview.widget "$contents/Info.plist"
plutil -insert CFBundleExecutable -string WidgetPreview "$contents/Info.plist"
plutil -insert CFBundlePackageType -string APPL "$contents/Info.plist"
plutil -insert CFBundleDevelopmentRegion -string en "$contents/Info.plist"
xcrun xcstringstool compile Widgets/BoLearnWidget/Resources/Localizable.xcstrings --output-directory "$contents/Resources" >/dev/null
xcrun swiftc -parse-as-library -target "$(uname -m)-apple-macosx14.0" \
    Sources/BoLearn/App/AppLanguage.swift Sources/BoLearn/Design/Theme.swift Sources/BoLearn/App/StudyWidgetRoute.swift \
    Widgets/BoLearnWidget/DailyStudyTimeline.swift Widgets/BoLearnWidget/DailyStudyWidgetView.swift \
    scripts/tests/widget-preview.swift -o "$contents/MacOS/WidgetPreview"
"$contents/MacOS/WidgetPreview" "$output"
