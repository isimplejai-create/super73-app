#!/bin/bash
# Build 8's protocol, Bluetooth and wheelie code must not change on this branch. Prints what changed and fails.
# Two exceptions. After the last byte of BikeLink.swift there are two more methods, for the lock and cap codes and for the amp limit.
# That file has to begin with build 8's, byte for byte, and what follows has to be the addition that was reviewed, byte for byte too.
# And firmware r350 is accepted: its numbers in two lines of BikeProtocol.swift, and its name where WheelieView.swift names the
# versions. These two files have to be build 8's with exactly the replacements below.
base=$(git rev-parse --verify -q ad892d7) || { echo "build 8's commit ad892d7 is not in this checkout (fetch-depth: 0 is needed)"; exit 1; }
link=Sources/BLE/BikeLink.swift
protocol=Sources/Protocol/BikeProtocol.swift
screen=Sources/Views/WheelieView.swift
changed=$(git diff --name-status "$base" -- Sources/Protocol Sources/Motion Sources/BLE ":(exclude)$link" ":(exclude)$protocol" Sources/Views/Components.swift Tests/ProtocolTests.swift Tests/VectorTests.swift reference/vectors.json reference/page_trace.json
          git ls-files --others --exclude-standard -- Sources/Protocol Sources/Motion Sources/BLE)
if [ -n "$changed" ]; then
  echo "These files belong to build 8 and must stay as they were:"
  echo "$changed"
  exit 1
fi

for file in "$link" "$protocol" "$screen"; do
  [ -f "$file" ] && [ ! -L "$file" ] || { echo "$file is gone"; exit 1; }
done
# The five numbers of r350 are its five amp limits. To the rider they are all r350.
if ! git show "$base:$protocol" | sed \
  -e 's/^    static let acceptedVersions: Set<Int> = \[341, 345, 346\]$/    static let acceptedVersions: Set<Int> = [341, 345, 346, 350, 351, 352, 353, 354]/' \
  -e 's/^    static let acceptedNames = "r341, r345 or r346"$/    static let acceptedNames = "r341, r345, r346 or r350"/' | diff - "$protocol"; then
  echo "$protocol must be build 8's, with r350 in its two lines and no other change."
  exit 1
fi
if ! git show "$base:$screen" | sed \
  -e 's/r341, r345 or r346/r341, r345, r346 or r350/g' \
  -e 's/firmware 341, 345 or 346\./firmware 341, 345, 346 or 350./' \
  -e 's/StatusPill(text: "firmware r\\(n)", color/StatusPill(text: "firmware r\\(min(n, 350))", color/' | diff - "$screen"; then
  echo "$screen must be build 8's, with r350 in its texts and no other change."
  exit 1
fi

size=$(git cat-file -s "$base:$link") || exit 1
if ! git show "$base:$link" | cmp -s - <(head -c "$size" "$link"); then
  echo "$link must begin with build 8's file, byte for byte. The first difference:"
  git show "$base:$link" | cmp - <(head -c "$size" "$link")
  exit 1
fi
# What follows is held by its hash, so nothing can be hidden in it. After a review of a change to it, and only then, put the
# new one here: tail -c "+$((size + 1))" Sources/BLE/BikeLink.swift | sha256sum
reviewed=a9d1f6c07c631883377971b832fbb8392e02123eea63707fca8fa3425678c9f5
added=$(tail -c "+$((size + 1))" "$link" | sha256sum | cut -d' ' -f1)
if [ "$added" != "$reviewed" ]; then
  echo "The addition to $link is not the one that was reviewed. It is $added."
  exit 1
fi
echo "Added to BikeLink.swift: $(tail -c "+$((size + 1))" "$link" | wc -l) lines, after all of build 8's."
echo "Build 8's protocol, Bluetooth and wheelie files are unchanged, apart from the names of the accepted firmware."
