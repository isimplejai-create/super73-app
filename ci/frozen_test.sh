#!/bin/bash
# Tests ci/frozen.sh itself, in a copy: it must say yes to the branch as it is, and no to every change it is there for.
root=$(cd "$(dirname "$0")/.." && pwd)
copy=$(mktemp -d)
trap 'rm -rf "$copy"' EXIT
link=Sources/BLE/BikeLink.swift
status=0

fresh() {
  cd "$copy" && rm -rf r
  git clone -q --shared "$root" "$copy/r" && cp "$root/ci/frozen.sh" "$copy/r/ci/" && cp "$root/$link" "$copy/r/$link" && cd "$copy/r" || exit 1
}
check() {   # what, 0 or 1
  ci/frozen.sh > "$copy/out" 2>&1; got=$?
  [ "$got" != 0 ] && got=1
  if [ "$got" = "$2" ]; then echo "ok    $1"; else echo "WRONG $1 (exit $got)"; cat "$copy/out"; status=1; fi
}

fresh; check "the branch as it is" 0
grep -q "Added to BikeLink.swift: [0-9]* lines" "$copy/out" || { echo "WRONG it does not say how long the addition is"; status=1; }
fresh; python3 - "$link" <<'P'
import sys
data = bytearray(open(sys.argv[1], "rb").read())
i = data.index(b"minGap") if b"minGap" in data else data.index(b"asyncAfter(deadline: .now() + 3")
data[i] ^= 1
open(sys.argv[1], "wb").write(data)
P
check "one byte of the old part changed" 1
fresh; python3 - "$link" <<'P'
import sys
data = open(sys.argv[1], "rb").read()
open(sys.argv[1], "wb").write(b"\n" + data)
P
check "a line put in front of it" 1
fresh; git show ad892d7:$link > $link; check "build 8's file alone" 1
fresh; head -c 20000 $link > x && mv x $link; check "the end of the old part cut off" 1
fresh; { git show ad892d7:$link; echo; echo "extension BikeLink { func other() {} }"; } > $link; check "an addition without its mark" 1
fresh; printf '\nextension BikeLink {\n    func other() {}\n}\n' >> $link; check "a second extension" 1
fresh; printf '\nvar other = 1\n' >> $link; check "a second thing after the addition" 1
fresh; sed -i '$d' $link; printf '        func other() {}\n}\n' >> $link; check "a second method, further in than the first" 1
fresh; sed -i '$d' $link; printf '    /**/ func other() {}\n}\n' >> $link; check "a second method behind a comment" 1
fresh; sed -i '$d' $link; sed -i '$ s/$/ func other() {}/' $link; echo "}" >> $link; check "a second method behind the closing brace" 1
fresh; sed -i '$d' $link; echo "}; extension AssistStepper { mutating func other() {} }" >> $link; check "another type on the last line" 1
fresh; sed -i '/Added after build 8/,$ s/!wheelieActive/true/' $link; check "the guard for the wheelie assist gone" 1
fresh; rm $link; check "the file is gone" 1
fresh; echo "// more" >> Sources/BLE/Other.swift; check "a new file beside it" 1
fresh; echo "// more" >> Sources/Protocol/BikeProtocol.swift; check "another file of build 8" 1
fresh; echo "// more" >> Sources/Views/WheelieView.swift; check "the wheelie screen" 1
exit $status
