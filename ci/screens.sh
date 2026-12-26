#!/bin/bash
# Takes one screenshot per line of ci/demo_states.txt on a large and a small iPhone simulator.
# Usage: ci/screens.sh <path to Super73.app> <output folder>
# A line is: <file name> <seconds to wait after launch> <launch arguments...>
app="$1"; out="$2"
mkdir -p "$out"
here=$(cd "$(dirname "$0")" && pwd)
sdk=$(xcrun --sdk iphonesimulator --show-sdk-version)
# The newest iOS that is not newer than the SDK the app was built with.
pick() { xcrun simctl list devices available -j | python3 -c '
import json, re, sys
sdk = tuple(int(x) for x in sys.argv[1].split(".")[:2])
want = sys.argv[2:]
found = {}
for runtime, items in json.load(sys.stdin)["devices"].items():
    m = re.search(r"iOS-(\d+)-(\d+)", runtime)
    if m and (int(m.group(1)), int(m.group(2))) <= sdk:
        for d in items:
            found.setdefault(d["name"], []).append(((int(m.group(1)), int(m.group(2))), d["udid"]))
for name in want:
    if name in found:
        print(name.replace(" ", "-") + " " + max(found[name])[1])
        break
' "$sdk" "$@"; }
status=0
for phone in "$(pick 'iPhone 16 Pro' 'iPhone 17 Pro' 'iPhone 17' 'iPhone 16')" "$(pick 'iPhone SE (3rd generation)' 'iPhone 16e' 'iPhone 17e' 'iPhone 13 mini')"; do
  [ -n "$phone" ] || continue
  name=${phone% *}; udid=${phone##* }
  echo "== $name"
  xcrun simctl boot "$udid" && xcrun simctl bootstatus "$udid" > /dev/null
  xcrun simctl status_bar "$udid" override --time 9:41 --batteryState charged --batteryLevel 100
  xcrun simctl install "$udid" "$app" || status=1
  for service in location bluetooth-peripheral; do xcrun simctl privacy "$udid" grant "$service" local.super73.rx 2>/dev/null; done
  while read -r file wait args <&3; do   # on its own channel: simctl reads the usual one
    case "$file" in ''|'#'*) continue ;; esac
    xcrun simctl terminate "$udid" local.super73.rx 2>/dev/null
    # shellcheck disable=SC2086
    xcrun simctl launch "$udid" local.super73.rx $args > /dev/null || { echo "$file did not launch"; status=1; continue; }
    sleep "$wait"
    xcrun simctl io "$udid" screenshot --type=png "$out/$name-$file.png" > /dev/null 2>&1 || status=1
    xcrun simctl spawn "$udid" launchctl list 2>/dev/null | grep -q local.super73.rx || { echo "$file: the app is no longer running"; status=1; }
  done 3< "$here/demo_states.txt"
  xcrun simctl shutdown "$udid"
done
ls "$out"
exit $status
