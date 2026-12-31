#!/bin/bash
# Quiet pictures of the Mac app with invented sample data: each page opens by itself (launch arguments),
# behind the other windows, and closes again. Needs no click and no fingerprint.
#   Tools/mac-pictures.sh <built .app> <out-folder>
# Build the copy under its own name and without the sandbox first (a copy with the real name shares the
# real app's folder):
#   xcodebuild build -project AMSFormCheck.xcodeproj -scheme AMSFormCheck -destination 'platform=macOS' \
#     -derivedDataPath <dd> PRODUCT_BUNDLE_IDENTIFIER=com.schabbauer.AMSFormCheck.lookcheck \
#     CODE_SIGN_IDENTITY=- CODE_SIGN_ENTITLEMENTS="" CODE_SIGNING_REQUIRED=NO
set -e
APP="$(cd "$1" && pwd -P)"; OUT="$2"; HERE="$(cd "$(dirname "$0")" && pwd)"
[ -d "$APP" ] && [ -n "$OUT" ] || { echo "usage: mac-pictures.sh <built .app> <out-folder>"; exit 1; }
mkdir -p "$OUT"
WINID="${TMPDIR:-/tmp}/AMSFormCheck-winid"
swiftc -O "$HERE/winid.swift" -o "$WINID"
[ -x "$WINID" ] || { echo "window finder not built"; exit 1; }
caffeinate -d -t 300 & CAF=$!
shot() {
  n=$1; shift
  # Joined arguments (-open:up): a bare word would be taken for a file to open, and no window would show.
  open -g -n "$APP" --args -ApplePersistenceIgnoreState YES -demo "$@"; sleep 7
  PID=$(pgrep -n -f "$APP/Contents/MacOS/" || true)
  [ -n "$PID" ] || { echo "not started: $n"; return; }
  # A sheet is its own window: take the biggest id last, so the page and its sheet both get a picture.
  i=0
  for WID in $("$WINID" "$PID" | cut -d' ' -f1); do i=$((i+1)); screencapture -x -o -l"$WID" "$OUT/$n-$i.png" || echo "no picture: $n"; done
  [ $i -gt 0 ] || echo "no window: $n"
  kill "$PID" 2>/dev/null || true; sleep 1
}
shot 41-home -look:light
shot 42-clip -look:dark -open:clip
shot 43-beside -look:light -open:beside
shot 44-info -look:light -open:clip -sheet:info
shot 45-settings -look:dark -open:settings
shot 46-stills -look:light -open:stills
shot 47-together -look:dark -open:togetheron
shot 48-guest -look:light -open:guest
kill $CAF 2>/dev/null || true
ls "$OUT" | wc -l
