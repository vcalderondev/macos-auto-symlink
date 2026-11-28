#!/bin/bash
# Verifies that every localization key used in the code exists in every language, and that
# no language has keys the code doesn't use. Exits non-zero on any mismatch.
set -euo pipefail
cd "$(dirname "$0")/.."

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

grep -rhoE 'L\("[^"]+"' Sources | sed -E 's/^L\("//; s/"$//' | sort -u > "$tmp/code"
status=0
for file in Resources/Localization/*.lproj/Localizable.strings; do
  plutil -lint -s "$file" || status=1
  grep -oE '^"[^"]+"' "$file" | tr -d '"' | sort -u > "$tmp/lang"
  if ! diff -q "$tmp/code" "$tmp/lang" > /dev/null; then
    echo "✘ $file"
    diff "$tmp/code" "$tmp/lang" | sed -E 's/^< /  missing: /; s/^> /  unused:  /' | grep -E 'missing|unused'
    status=1
  fi
done
[[ $status -eq 0 ]] && echo "✔ $(wc -l < "$tmp/code" | tr -d ' ') keys present in all languages"
exit $status
