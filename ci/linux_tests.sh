#!/bin/bash
# Runs Tests/Core against Sources/Core on Linux with any Swift 5.10 toolchain on PATH.
# The app's test bundle compiles the same files together, so this does too: one module, no import.
# Usage: ci/linux_tests.sh [--filter Name]
set -e
root=$(cd "$(dirname "$0")/.." && pwd)
pkg=${TMPDIR:-/tmp}/rxride-core
mkdir -p "$pkg/Tests"
rm -rf "$pkg/Tests/CoreTests"
mkdir "$pkg/Tests/CoreTests"
for f in $(cd "$root" && find Sources/Core Tests/Core -name '*.swift'); do
  ln -s "$root/$f" "$pkg/Tests/CoreTests/$(basename "$f")"
done
cat > "$pkg/Package.swift" <<'P'
// swift-tools-version:5.9
import PackageDescription
let package = Package(name: "CoreTests", targets: [.testTarget(name: "CoreTests", path: "Tests/CoreTests")])
P
export RX_VECTORS="$root/Tests/Core/vectors"
cd "$pkg"
swift test "$@" 2>&1 | grep -v "^\[\|^Building\|^Build complete" | grep -v "started at\|started$"
exit "${PIPESTATUS[0]}"
