#!/bin/bash
# Takes one screenshot per line of ci/demo_states.txt on a large and a small iPhone simulator.
# Usage: ci/screens.sh <path to Super73.app> <output folder> [large|small|both] [1|2|3|road]
# With 1, 2 or 3 it takes every third line, so that three machines can share the work, but not the pictures with a map. Those are
# "road": the simulator of iOS 18 paints the ground of a map red in an app for Intel processors, so a Mac with an Apple processor
# takes them.
# A line is: <file name> <seconds to wait after launch> <launch arguments...>
# A demo says itself when its picture is finished, by writing a file. Then the seconds are the longest wait: how long
# an app takes to start on these machines varies from 3 seconds to 30.
# No command may take longer than 90 seconds: once, one hung for 33 minutes and cost every picture after it.
app="$1"; out="$2"; only="$3"; part="$4"; n=0
mkdir -p "$out"
longest="${LONGEST:-90}"
exec 4>&1   # for what has to be seen also where a command's own words are not wanted
# Runs a command for so many seconds at most. An alarm outlives `exec`, and ends the command with status 142.
within() { perl -e 'alarm shift; exec @ARGV or exit 127' "$@"; }
# One command of the simulator. If it does not come back, this says which, and what our app is doing at that moment: if its
# main thread waits in our own code, the app hangs, and if not, the simulator does.
sim() {
  within "$longest" xcrun simctl "$@"
  local end=$?
  [ "$end" = 142 ] || return "$end"
  touch "$stuck"
  echo "$(date +%T) STUCK: simctl $* did not come back in $longest s" >&4
  whereabouts >&4
  return 142
}
whereabouts() {
  local app_pid
  for app_pid in $(pgrep -x Super73); do
    echo "-- the app's main thread, process $app_pid"
    within 30 sample "$app_pid" 2 2>/dev/null | grep -A 45 '^Call graph'
  done
}
start_phone() {
  # The first start of a simulator takes minutes.
  within 600 xcrun simctl boot "$udid" && within 600 xcrun simctl bootstatus "$udid" > /dev/null
  sim status_bar "$udid" override --time 9:41 --batteryState charged --batteryLevel 100
}
# A simulator that hangs is started again. Pictures that were taken stay.
restart_phone() {
  echo "$(date +%T) the simulator is started again"
  within 60 xcrun simctl shutdown "$udid" || { pkill -9 -f "$udid"; sleep 5; within 60 xcrun simctl shutdown "$udid"; }
  start_phone
}
# One picture, or no picture and a word why.
take() {
  local file="$1" wait="$2" args="$3" ready pid
  ready="${TMPDIR:-/tmp}/ready-$file"; rm -f "$ready"
  sim terminate "$udid" local.super73.rx 2>/dev/null
  # Through a file: something that a command leaves behind can hold a pipe open for ever.
  # shellcheck disable=SC2086
  sim launch "$udid" local.super73.rx $args -ready "$ready" > "$ready.pid"
  pid=$(awk '{print $NF}' "$ready.pid")
  [ -n "$pid" ] || { echo "$file did not launch"; return 1; }
  case "$args" in
    *-demo*) for _ in $(seq "$((wait * 4))"); do [ -f "$ready" ] && break; sleep 0.25; done
             [ -f "$ready" ] || { echo "$file was not ready after $wait s"; whereabouts; return 1; } ;;
    *) sleep "$wait" ;;
  esac
  sim io "$udid" screenshot --type=png "$out/$name-$file.png" > /dev/null || { echo "$file: no picture"; return 1; }
  # The simulator's apps are programs of this Mac.
  kill -0 "$pid" 2>/dev/null || { echo "$file: the app is no longer running"; return 1; }
}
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
largeRoad roadMoving
roadGoing roadMoving
roadTouched roadMoving
roadSatellite roadParked
roadNoSignal roadParked
roadRoute roadParked
roadNoReading roadParked
spot roadParked
roadCentre roadMoving
roadJoin roadParked
roadNoRoute roadMoving
ridePathGap ridePath
ridePathDot ridePath
largeRidePath ridePathDot
largeRoadRoute roadRoute
roadLimit roadMoving
roadLimitSending roadLimit
roadLimitWaiting roadLimitSending
roadLimitThrottle roadLimitWaiting
roadLimitUnsure roadLimitWaiting
largeRoadLimit roadLimitUnsure
wheelieFull wheelieArmed
'
status=0
[ "$only" = small ] || large=$(pick 'iPhone 16 Pro' 'iPhone 17 Pro' 'iPhone 17' 'iPhone 16')
[ "$only" = large ] || small=$(pick 'iPhone SE (3rd generation)' 'iPhone 16e' 'iPhone 17e' 'iPhone 13 mini')
for phone in "$large" "$small"; do
  [ -n "$phone" ] || continue
  name=${phone% *}; udid=${phone##* }
  echo "== $name"; n=0
  stuck="${TMPDIR:-/tmp}/stuck"; rm -f "$stuck"
  start_phone
  longest=300 sim install "$udid" "$app" || status=1
  for service in location bluetooth-peripheral; do sim privacy "$udid" grant "$service" local.super73.rx 2>/dev/null; done
  # The first start of the app on a fresh simulator took more than a minute once, while the Mac was too busy even to look at
  # it. That start is not a picture, and nothing depends on it.
  warm="${TMPDIR:-/tmp}/ready-warm"; rm -f "$warm"
  sim launch "$udid" local.super73.rx -demo bike -ready "$warm" > /dev/null
  for _ in $(seq 180); do [ -f "$warm" ] && break; sleep 1; done
  [ -f "$warm" ] && echo "$(date +%T) the app starts" || echo "$(date +%T) the first start took more than 180 s"
  while read -r file wait args <&3; do   # on its own channel: simctl reads the usual one
    case "$file" in ''|'#'*) continue ;; esac
    n=$((n + 1))
    case "$part/$file" in
      /*|road/road*|road/largeRoad*|road/spot|road/ridePath|road/ridePathGap|road/ridePathDot|road/largeRidePath) ;;
      road/*|*/road*|*/largeRoad*|*/spot|*/ridePath|*/ridePathGap|*/ridePathDot|*/largeRidePath) continue ;;
      *) [ $((n % 3)) = $((part % 3)) ] || continue ;;
    esac
    rm -f "$stuck"
    if ! take "$file" "$wait" "$args"; then
      # Only what the simulator's own commands cost is tried again. An app that crashes or never gets ready is a failure.
      if [ -f "$stuck" ]; then
        restart_phone
        take "$file" "$wait" "$args" || status=1
      else
        status=1
      fi
    fi
    echo "$(date +%T) $file"
  done 3< "$here/demo_states.txt"
  # Not a picture: how evenly the wheelie loop's timer runs, once per phone. The numbers never fail the run, because this
  # is a shared, virtual Mac. Three times 20 s, the start of the app, and the ground of the map. The machine that takes the maps
  # measures too, because only there the map is as it is on a phone.
  if [ -z "$part" ] || [ "$part" = 1 ] || [ "$part" = road ]; then
    ready="${TMPDIR:-/tmp}/ready-timing"; rm -f "$ready"
    sim terminate "$udid" local.super73.rx 2>/dev/null
    sim launch "$udid" local.super73.rx -demo timing -ready "$ready" > /dev/null
    for _ in $(seq 240); do [ -s "$ready" ] && break; sleep 1; done
    if [ -s "$ready" ]; then cp "$ready" "$out/timing-$name${part:+-$part}.txt"; cat "$ready"; else echo "the loop timing was not measured"; status=1; fi
  fi
  # Not a picture either: what Apple answers to two real questions about ways, once. It says whether a bike route can be asked for by
  # its number, and how Apple's sentences look. Without an answer from Apple this is no failure.
  if [ "$part" = road ] && [ ! -f "$out/routes.txt" ]; then
    ready="${TMPDIR:-/tmp}/ready-routes"; rm -f "$ready"
    sim terminate "$udid" local.super73.rx 2>/dev/null
    sim launch "$udid" local.super73.rx -demo routeCheck -ready "$ready" > /dev/null
    for _ in $(seq 90); do [ -s "$ready" ] && break; sleep 1; done
    if [ -s "$ready" ]; then cp "$ready" "$out/routes.txt"; cat "$ready"; else echo "Apple's routes were not looked at"; fi
  fi
  within "$longest" xcrun simctl shutdown "$udid"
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
