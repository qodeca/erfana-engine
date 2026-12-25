#!/bin/bash
# Fetch single Chromium files at an exact version tag through the Gitiles API
# (no Chromium checkout). Usage: fetch-chromium.sh <chromium-version> <list-file>...
# Files land in .local/chromium-files/<version>/<path>; a cached file is not refetched.
# A list line starting with "?" is optional: a 404 is recorded in MISSING.txt.
set -u
here="$(cd "$(dirname "$0")/.." && pwd)"
ver="$1"; shift
out="$here/.local/chromium-files/$ver"
mkdir -p "$out"
fail=0
for list in "$@"; do
  while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in ''|'#'*) continue;; esac
    opt=0; path="$line"
    case "$line" in '?'*) opt=1; path="${line#?}";; esac
    dest="$out/$path"
    [ -s "$dest" ] && continue
    grep -qxF "$path" "$out/MISSING.txt" 2>/dev/null && continue
    mkdir -p "$(dirname "$dest")"
    url="https://chromium.googlesource.com/chromium/src/+/$ver/$path?format=TEXT"
    code=000
    for try in 1 2 3 4; do
      code=$(curl -sS -L --max-time 60 -o "$dest.b64" -w '%{http_code}' "$url" || echo 000)
      [ "$code" = 200 ] || [ "$code" = 404 ] && break
      sleep $((try * 5))
    done
    if [ "$code" = 200 ] && base64 -d < "$dest.b64" > "$dest" 2>/dev/null; then
      rm -f "$dest.b64"
    else
      rm -f "$dest.b64" "$dest"
      if [ "$code" = 404 ]; then
        echo "$path" >> "$out/MISSING.txt"
        [ $opt = 1 ] || { echo "MISSING (404) $ver $path" >&2; }
      else
        echo "FETCH FAILED ($code) $ver $path" >&2; fail=1
      fi
    fi
  done < "$list"
done
exit $fail
