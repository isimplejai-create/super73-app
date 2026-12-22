#!/usr/bin/env python3
"""Prints the ID of an iPhone simulator that the selected Xcode can use.

Usage: xcrun simctl list devices available -j | python3 ci/pick_simulator.py <simulator SDK version, e.g. 18.5>
The runner also carries runtimes for newer Xcodes, so take the newest one that is not newer than the SDK.
"""
import json
import re
import sys


def version(text):
    return tuple(int(x) for x in re.findall(r"\d+", text)[:2])


def pick(devices, sdk):
    best = None
    for runtime, items in devices.items():
        m = re.search(r"iOS-(\d+)-(\d+)", runtime)
        if not m:
            continue
        v = (int(m.group(1)), int(m.group(2)))
        phones = [d for d in items if d["name"].startswith("iPhone") and d.get("isAvailable", True)]
        if phones and v <= sdk and (best is None or v > best[0]):
            best = (v, phones[0]["udid"])
    return best[1] if best else None


if __name__ == "__main__":
    udid = pick(json.load(sys.stdin)["devices"], version(sys.argv[1]))
    if udid is None:
        sys.exit("No iPhone simulator for SDK " + sys.argv[1])
    print(udid)
