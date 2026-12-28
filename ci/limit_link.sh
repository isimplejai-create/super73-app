#!/bin/bash
# The amp limit on the way through the app: the real LimitRunner, the real BikeLink.swift and the real WheelieController.swift, all of
# them, compiled on Linux with stand-ins for Apple's frameworks, with a made-up display, and with the test's port of the controller.
# It takes about two minutes, because everything runs in real time.
set -e
root=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cd "$root"
cp Sources/Core/{AmpLimit,LimitKnock,LockCode}.swift Sources/App/{LimitRunner,LockStep}.swift Sources/Protocol/{WheelieCore,Units}.swift \
  Tests/Core/LimitController.swift ci/limit_link/*.swift "$work/"
sed 's/^import CryptoKit$/enum Insecure { enum SHA1 { static func hash(data: Data) -> [UInt8] { [UInt8](repeating: 0, count: 20) } } }/' \
  Sources/Protocol/BikeProtocol.swift > "$work/BikeProtocol.swift"
grep -v '^import CoreBluetooth$' Sources/BLE/BikeLink.swift > "$work/BikeLink.swift"
grep -v '^import CoreMotion$' Sources/Motion/WheelieController.swift > "$work/WheelieController.swift"
cd "$work"
swiftc ./*.swift -o check
./check
