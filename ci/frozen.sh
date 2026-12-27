#!/bin/bash
# Build 8's protocol, Bluetooth and wheelie code must not change on this branch. Prints what changed and fails.
# One exception: after the last byte of BikeLink.swift there is one more method, for the lock and cap codes. That file has
# to begin with build 8's, byte for byte, and what follows has to be the addition that was reviewed, byte for byte too.
base=$(git rev-parse --verify -q ad892d7) || { echo "build 8's commit ad892d7 is not in this checkout (fetch-depth: 0 is needed)"; exit 1; }
link=Sources/BLE/BikeLink.swift
changed=$(git diff --name-status "$base" -- Sources/Protocol Sources/Motion Sources/BLE ":(exclude)$link" Sources/Views/WheelieView.swift Sources/Views/Components.swift Tests/ProtocolTests.swift Tests/VectorTests.swift reference/vectors.json reference/page_trace.json
          git ls-files --others --exclude-standard -- Sources/Protocol Sources/Motion Sources/BLE)
if [ -n "$changed" ]; then
  echo "These files belong to build 8 and must stay as they were:"
  echo "$changed"
  exit 1
fi

[ -f "$link" ] && [ ! -L "$link" ] || { echo "$link is gone"; exit 1; }
size=$(git cat-file -s "$base:$link") || exit 1
if ! git show "$base:$link" | cmp -s - <(head -c "$size" "$link"); then
  echo "$link must begin with build 8's file, byte for byte. The first difference:"
  git show "$base:$link" | cmp - <(head -c "$size" "$link")
  exit 1
fi
# What follows is held by its hash, so nothing can be hidden in it. After a review of a change to it, and only then, put the
# new one here: tail -c "+$((size + 1))" Sources/BLE/BikeLink.swift | sha256sum
reviewed=9c01884c71c7435c127056405c7f3799f09c3991348a7e58e01c8f1c6534a75f
added=$(tail -c "+$((size + 1))" "$link" | sha256sum | cut -d' ' -f1)
if [ "$added" != "$reviewed" ]; then
  echo "The addition to $link is not the one that was reviewed. It is $added."
  exit 1
fi
echo "Added to BikeLink.swift: $(tail -c "+$((size + 1))" "$link" | wc -l) lines, after all of build 8's."
echo "Build 8's protocol, Bluetooth and wheelie files are unchanged."
