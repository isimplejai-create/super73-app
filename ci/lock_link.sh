#!/bin/bash
# LockRunner and the addition to BikeLink.swift need iOS and a bike, so no unit test can hold them. This compiles both as
# they are, on Linux, with stand-ins for what they use, and checks what they do.
set -e
root=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cd "$root"
cp Sources/Core/{LockCode,LockVisit,LimitKnock,AmpLimit}.swift Sources/App/LockStep.swift ci/lock_link/*.swift "$work/"
sed 's/^import UIKit$/import Foundation/' Sources/App/LockRunner.swift > "$work/LockRunner.swift"
sed 's/^import CryptoKit$/enum Insecure { enum SHA1 { static func hash(data: Data) -> [UInt8] { [] } } }/' \
  Sources/Protocol/BikeProtocol.swift > "$work/BikeProtocol.swift"
{ echo "import Foundation"; sed -n '/^\/\/ MARK: - Added after build 8/,$p' Sources/BLE/BikeLink.swift; } > "$work/Addition.swift"
cd "$work"
swiftc ./*.swift -o check
./check
