#!/bin/bash
# The path must not change what GPS already did. This takes the method that hears a location out of the app as it was before
# the path (build 35, b9c12f7) and out of the app as it is, compiles both on Linux, and gives both the same made-up fixes.
# Speed, distance, top speed and energy have to be the same to the last bit.
set -e
root=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cd "$root"
base=$(git rev-parse --verify -q b9c12f7) || { echo "b9c12f7 is not in this checkout (fetch-depth: 0 is needed)"; exit 1; }
for f in Spot PathFilter RidePath PowerLog RideSamples Trip RideWatch RidingGate; do cp "Sources/Core/$f.swift" "$work/"; done
cp Sources/Protocol/Units.swift Tests/Core/MadeUp.swift ci/gps_same/*.swift "$work/"

# One method, from its first line to the brace that ends it.
method() { sed -n "/^    \(private \)\{0,1\}func $1/,/^    }\$/p"; }
hears='locationManager(_ manager: CLLocationManager, didUpdateLocations'
{ echo "extension Before {"; git show "$base:Sources/App/AppModel.swift" | method "$hears"; echo "}"; } > "$work/Before.swift"
{ echo "extension After {"; method "$hears" < Sources/App/AppModel.swift; method 'follow(_ loc: CLLocation' < Sources/App/AppModel.swift; echo "}"; } > "$work/After.swift"
cd "$work"
swiftc ./*.swift -o check
./check
