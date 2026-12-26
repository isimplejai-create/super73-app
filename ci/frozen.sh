#!/bin/bash
# Build 8's protocol, Bluetooth and wheelie code must not change on this branch. Prints what changed and fails.
base=$(git rev-parse --verify -q ad892d7) || { echo "build 8's commit ad892d7 is not in this checkout (fetch-depth: 0 is needed)"; exit 1; }
changed=$(git diff --name-status "$base" -- Sources/Protocol Sources/Motion Sources/BLE Sources/Views/WheelieView.swift Sources/Views/Components.swift Tests/ProtocolTests.swift Tests/VectorTests.swift reference/vectors.json reference/page_trace.json
          git ls-files --others --exclude-standard -- Sources/Protocol Sources/Motion Sources/BLE)
if [ -n "$changed" ]; then
  echo "These files belong to build 8 and must stay as they were:"
  echo "$changed"
  exit 1
fi
echo "Build 8's protocol, Bluetooth and wheelie files are unchanged."
