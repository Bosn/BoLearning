#!/usr/bin/env python3
"""Check every catalog entry, plural form, placeholder and literal UI key."""
import json
from pathlib import Path
import re
import sys

root = Path(__file__).resolve().parents[1]
locales = ("en", "zh-Hans", "ja", "ko")
keys, errors = set(), []
# A string literal that starts with one of these prefixes is a catalog key wherever it appears.
prefixes = ("app", "ai", "ex", "store", "event", "feedback", "history", "progress", "practice", "nav", "today", "courses",
            "course", "lesson", "review", "map", "insights", "settings", "creator", "schedule", "design", "method", "tutor")
files = (".json", ".jsonl", ".md", ".txt", ".log")
placeholder = re.compile(r"%(?:(\d+)\$)?(?:[-+0-9.]*)(ll|ld|lu|d|u|f|@|s)")
widget_dir = root / "Widgets/BoLearnWidget"
widget_keys = set()
app_catalogs = sorted((root / "Sources/BoLearn/Catalogs").glob("*.xcstrings"))
widget_catalogs = sorted((widget_dir / "Resources").glob("*.xcstrings"))
if not widget_catalogs:
    errors.append("Missing the desktop widget's String Catalog")
for catalog in app_catalogs + widget_catalogs:
    for key, entry in json.loads(catalog.read_text())["strings"].items():
        if key in keys:
            errors.append(f"Duplicate key {key}")
        keys.add(key)
        if catalog in widget_catalogs:
            widget_keys.add(key)
        expected = None
        for code in locales:
            translation = entry.get("localizations", {}).get(code, {})
            plural = translation.get("variations", {}).get("plural", {})
            units = list(plural.values()) if plural else [translation]
            if plural and ("other" not in plural or code == "en" and "one" not in plural):
                errors.append(f"{key} incomplete plural for {code}")
            for unit in units:
                text = unit.get("stringUnit", {}).get("value", "")
                if not text.strip():
                    errors.append(f"{key} missing {code}")
                tokens = placeholder.findall(text.replace("%%", ""))
                # Xcode's catalog compiler rejects a plural form that does not show the number it varies on.
                if plural and not tokens:
                    errors.append(f"{key} plural form for {code} must reference the number")
                signature = sorted((int(index or n + 1), spec) for n, (index, spec) in enumerate(tokens))
                if expected is None:
                    expected = signature
                if signature != expected:
                    errors.append(f"{key} mismatched placeholders for {code}")
app_keys = keys - widget_keys
for source in (root / "Sources/BoLearn").rglob("*.swift"):
    swift = source.read_text()
    catalog_keys = re.findall(r'\b(?:L|LC|LF)\("([^"\\]+)"', swift)
    # An accessibility identifier names a control for tests and is never shown, so it needs no catalog entry.
    shown = re.sub(r'accessibilityIdentifier\("[^"]*"\)', "", swift)
    catalog_keys += re.findall(r'"((?:' + "|".join(prefixes) + r')\.[A-Za-z0-9_.]+)"', shown)
    # LU("key", count) reads "key.one" or "key.other": a unit label beside a separately drawn number.
    units = set(re.findall(r'\bLU\("([^"\\]+)"', swift))
    for key in units:
        for form in (".one", ".other"):
            if key + form not in app_keys:
                errors.append(f"{source.name} missing catalog key {key}{form}")
    for key in set(catalog_keys) - units:
        if not key.endswith(".") and not key.endswith(files) and key not in app_keys:
            errors.append(f"{source.name} missing catalog key {key}")
    for label in re.findall(r'\b(?:Text|TextField|SecureField|Button|Label|Toggle|Picker|Section|alert|help|accessibilityLabel|navigationTitle|confirmationDialog)\(\s*"([^"]+)"', swift):
        errors.append(f"{source.name} user-visible literal must use a catalog key: {label}")
for source in widget_dir.glob("*.swift"):
    swift = source.read_text()
    for key in set(re.findall(r'"(widget\.[A-Za-z0-9_.]+)"', swift)):
        if key not in widget_keys:
            errors.append(f"{source.name} missing widget catalog key {key}")
    for label in re.findall(r'\b(?:Text|Label|Button|Link|accessibilityLabel|configurationDisplayName|description)\(\s*"([^"]+)"', swift):
        if label not in widget_keys:
            errors.append(f"{source.name} user-visible widget text must use its catalog: {label}")
if errors:
    sys.exit("\n".join(errors))
print(f"{len(keys)} keys validated in {len(locales)} languages")
