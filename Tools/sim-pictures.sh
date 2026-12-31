#!/bin/bash
# Pictures of the real screens with invented clips, on a simulator that is already running.
#   Tools/sim-pictures.sh <simulator id> <built .app> <out-folder> <day|night> name=arguments ...
set -e
SIM="$1"; APP="$2"; OUT="$3"; LOOK="$4"; shift 4
mkdir -p "$OUT"
xcrun simctl install "$SIM" "$APP"
xcrun simctl status_bar "$SIM" override --time 9:41 --batteryState charged --batteryLevel 100 >/dev/null 2>&1 || true
if [ "$LOOK" = night ]; then xcrun simctl ui "$SIM" appearance dark; else xcrun simctl ui "$SIM" appearance light; fi
for shot in "$@"; do
  xcrun simctl terminate "$SIM" com.schabbauer.AMSFormCheck >/dev/null 2>&1 || true
  # shellcheck disable=SC2086
  xcrun simctl launch "$SIM" com.schabbauer.AMSFormCheck -demo ${shot#*=} >/dev/null
  sleep "${WAIT:-5}"
  xcrun simctl io "$SIM" screenshot "$OUT/${shot%%=*}-$LOOK.png" >/dev/null 2>&1
done
