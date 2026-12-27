#!/bin/bash
# Takes one screenshot per line of ci/demo_states.txt on a large and a small iPhone simulator.
# Usage: ci/screens.sh <path to Super73.app> <output folder> [large|small] [1|2|3]
# With 1, 2 or 3 it takes every third line, so that three machines can share the work.
# A line is: <file name> <seconds to wait after launch> <launch arguments...>
# A demo says itself when its picture is finished, by writing a file. Then the seconds are the longest wait: how long
# an app takes to start on these machines varies from 3 seconds to 30.
app="$1"; out="$2"; only="$3"; part="$4"; n=0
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
# The first picture of each line must not look like the second. An armed screen that looks unarmed means that the demo did
# not show what it says; a larger text size that looks like the usual one, that the words did not grow.
# In demo_states.txt the two are a multiple of 3 lines apart, so that one machine takes both.
different='
wheelieArmed wheelieMain
wheelieFaulted wheelieMain
largeArmed largeWheelie
largeFaulted largeWheelie
wideRides rides
wideController controller
'
status=0
[ "$only" = small ] || large=$(pick 'iPhone 16 Pro' 'iPhone 17 Pro' 'iPhone 17' 'iPhone 16')
[ "$only" = large ] || small=$(pick 'iPhone SE (3rd generation)' 'iPhone 16e' 'iPhone 17e' 'iPhone 13 mini')
for phone in "$large" "$small"; do
  [ -n "$phone" ] || continue
  name=${phone% *}; udid=${phone##* }
  echo "== $name"; n=0
  xcrun simctl boot "$udid" && xcrun simctl bootstatus "$udid" > /dev/null
  xcrun simctl status_bar "$udid" override --time 9:41 --batteryState charged --batteryLevel 100
  xcrun simctl install "$udid" "$app" || status=1
  for service in location bluetooth-peripheral; do xcrun simctl privacy "$udid" grant "$service" local.super73.rx 2>/dev/null; done
  while read -r file wait args <&3; do   # on its own channel: simctl reads the usual one
    case "$file" in ''|'#'*) continue ;; esac
    n=$((n + 1))
    [ -z "$part" ] || [ $((n % 3)) = $((part % 3)) ] || continue
    ready="${TMPDIR:-/tmp}/ready-$file"; rm -f "$ready"
    xcrun simctl terminate "$udid" local.super73.rx 2>/dev/null
    # shellcheck disable=SC2086
    pid=$(xcrun simctl launch "$udid" local.super73.rx $args -ready "$ready" | awk '{print $NF}')
    [ -n "$pid" ] || { echo "$file did not launch"; status=1; continue; }
    case "$args" in
      *-demo*) for _ in $(seq "$((wait * 4))"); do [ -f "$ready" ] && break; sleep 0.25; done
               [ -f "$ready" ] || { echo "$file was not ready after $wait s"; status=1; } ;;
      *) sleep "$wait" ;;
    esac
    xcrun simctl io "$udid" screenshot --type=png "$out/$name-$file.png" > /dev/null 2>&1 || status=1
    # The simulator's apps are programs of this Mac.
    kill -0 "$pid" 2>/dev/null || { echo "$file: the app is no longer running"; status=1; }
    echo "$(date +%T) $file"
  done 3< "$here/demo_states.txt"
  # Not a picture: how evenly the wheelie loop's timer runs, once per phone. The numbers never fail the run, because this
  # is a shared, virtual Mac. Two times 20 s, and the start of the app.
  if [ -z "$part" ] || [ "$part" = 1 ]; then
    ready="${TMPDIR:-/tmp}/ready-timing"; rm -f "$ready"
    xcrun simctl terminate "$udid" local.super73.rx 2>/dev/null
    xcrun simctl launch "$udid" local.super73.rx -demo timing -ready "$ready" > /dev/null
    for _ in $(seq 180); do [ -s "$ready" ] && break; sleep 1; done
    if [ -s "$ready" ]; then cp "$ready" "$out/timing-$name.txt"; cat "$ready"; else echo "the loop timing was not measured"; status=1; fi
  fi
  xcrun simctl shutdown "$udid"
  while read -r one other <&3; do
    a="$out/$name-$one.png"; b="$out/$name-$other.png"
    [ -f "$a" ] || [ -f "$b" ] || continue   # the other machine has them, or this line is empty
    if ! [ -f "$a" ] || ! [ -f "$b" ]; then echo "$one and $other were not both taken here, so nothing compares them"; status=1
    elif cmp -s "$a" "$b"; then echo "$one is the same picture as $other"; status=1; fi
  done 3<<< "$different"
done
# Who crashed, if anybody did: our app, or a part of the simulator (then every picture after it is black).
[ "$status" = 0 ] || find ~/Library/Logs/DiagnosticReports -name '*.ips' -mmin -60 2>/dev/null | while read -r report; do
  echo "== crash report $(basename "$report")"
  grep -m 4 -E '"(procName|type|signal|indicator|reason)" *:' "$report" | cut -c1-300
done
ls "$out"
exit $status
