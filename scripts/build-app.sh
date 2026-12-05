#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
python3 scripts/check_localizations.py
python3 scripts/changelog.py
config="${1:-release}"
swift build -c "$config"
binary_dir="$(swift build -c "$config" --show-bin-path)"
app="dist/BoLearn.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources/Catalogs"
cp "$binary_dir/BoLearn" "$app/Contents/MacOS/BoLearn"
# Swift builds carry object and source locations in Mach-O debugging symbols.
strip -S -x "$app/Contents/MacOS/BoLearn"
cp Sources/BoLearn/Catalogs/*.xcstrings "$app/Contents/Resources/Catalogs/"
syntax_bundle="$binary_dir/BoLearn_BoLearn.bundle"
if [[ -d "$syntax_bundle/Contents/Resources" ]]; then
    syntax_bundle="$syntax_bundle/Contents/Resources"
fi
ditto "$syntax_bundle/Syntax" "$app/Contents/Resources/Syntax"
for catalog in Sources/BoLearn/Catalogs/*.xcstrings; do
    xcrun xcstringstool compile "$catalog" --output-directory "$app/Contents/Resources" >/dev/null
done
swift scripts/make-icon.swift .build/BoLearn.iconset
iconutil -c icns .build/BoLearn.iconset -o "$app/Contents/Resources/BoLearn.icns"
cp scripts/Info.plist "$app/Contents/Info.plist"
scripts/widget/build.sh "$app"
python3 - "$app/Contents/MacOS/BoLearn" "$app/Contents/PlugIns/BoLearnWidget.appex/Contents/MacOS/BoLearnWidget" <<'PYTHON'
import re
import sys
from pathlib import Path
for executable in sys.argv[1:]:
    binary = Path(executable).read_bytes()
    for path in (Path.cwd(), Path.home()):
        needle = str(path).encode()
        if len(path.parts) > 1 and needle in binary:
            found = sorted({m.group().decode(errors="replace") for m in re.finditer(re.escape(needle) + rb"[\x20-\x7e]*", binary)})
            sys.exit("The packaged executable contains a private build path:\n" + "\n".join(found[:12]))
PYTHON
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"
echo "$app"
