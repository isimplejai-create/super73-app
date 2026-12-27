#!/bin/bash
# Build 8's protocol, Bluetooth and wheelie code must not change on this branch. Prints what changed and fails.
# One exception: after the last byte of BikeLink.swift there is one more method, for the lock and cap codes. That file has
# to begin with build 8's, byte for byte, and after it only the marked extension with its one method may follow.
base=$(git rev-parse --verify -q ad892d7) || { echo "build 8's commit ad892d7 is not in this checkout (fetch-depth: 0 is needed)"; exit 1; }
link=Sources/BLE/BikeLink.swift
mark="// MARK: - Added after build 8: one level of a lock or cap code"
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
if ! tail -c "+$((size + 1))" "$link" | awk -v mark="$mark" '
  { lines++ }
  /^$/ { next }
  !begun { if ($0 != mark) { bad = "it does not begin with \"" mark "\""; exit }; begun = 1; next }
  over { bad = "something follows it: " $0; exit }
  /^\/\/\// { next }
  !inside { if ($0 != "extension BikeLink {") { bad = "only an extension of BikeLink may follow: " $0; exit }; inside = 1; next }
  /^}$/ { over = 1; next }
  !/^    / { bad = "this is not inside the extension: " $0; exit }
  /^    [^ \/}]/ { members++ }
  END {
    if (bad == "" && begun && (!over || members != 1)) bad = "it has to be one extension with one method, not " members + 0
    if (bad != "") { print "The addition to BikeLink.swift is not allowed: " bad; exit 1 }
    if (lines) print "Added to BikeLink.swift: " lines " lines, after all of build 8'"'"'s."
  }'; then exit 1; fi
echo "Build 8's protocol, Bluetooth and wheelie files are unchanged."
