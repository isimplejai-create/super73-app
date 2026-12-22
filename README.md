# RX Ride: iPhone app for the SUPER73 RX

A native SwiftUI app for one bike: a SUPER73 RX with the COMODULE display on build 221122 (protocol v1) and a
controller running custom firmware r340. It connects over Bluetooth, signs in, shows the ride, changes assist and
lights, keeps a ride log, and runs the r340 +4 wheelie assist.

Nothing here has been compiled or run on a phone yet. See "What is verified" before riding.

## Features

- **Connect**: device picker (displays are recognised by their COMODULE manufacturer data), remembers the display
  and reconnects by itself, signs in with SHA-1(challenge + key), shows the link state at the top of each screen.
  Bluetooth keeps working with the screen locked (`bluetooth-central` background mode).
- **Ride**: GPS speed and ride distance; from the display: assist, lights, odometer, the display's own range
  figure, and (unverified decode, see below) speed and battery %. Energy use in Wh/mi per assist level and a range
  estimate for the current level, learned from battery % drops over GPS distance with 1 % taken as 8.5 Wh. Both are
  estimates and say so on screen.
- **Controls**: assist 0 to +4, lights on and off. Every command is a full 10-byte `00D1` packet with all fields
  valid, written with response, the shape the proven control-test page uses.
- **Wheelie assist (+4 only, r340)**: see the next section.
- **Rides**: start and end a ride; each ride stores time, GPS distance, top speed, battery at start and end, and the
  assist level used most. Swipe to delete.
- **Settings**: mph or km/h, sign-in key override (40 hex digits, empty = factory key), wheelie settings,
  diagnostics (every record the display sent, raw hex, write times, log).

## Wheelie assist

Follows `wheelie_design.md` section 4 (r340), not the old r339 five-level encoding.

- **Gate.** The screen stays behind "+4 wheelie assist requires controller firmware r340" until you confirm it.
  If the display reports a controller version (record `FAFA`), arming is refused unless it reads 340. If it
  reports nothing readable, arming also needs the "allow unreadable version" switch in Settings.
- **Pitch.** CoreMotion gyro integrated about the calibrated pitch axis, plus an accelerometer trim limited to
  1.5 deg/s; pitch rate through a 50 ms low-pass.
- **Calibration** learns how the phone is mounted: bike level and still, then lift the front about a hand's
  height and hold. It checks that the gravity axis and the gyro axis agree within 20 degrees.
- **Control law**, every 50 ms: look-ahead 0.30 s rising / 0.15 s falling, power fades over a 12 degree band and
  is zero at the limit angle; at limit + 6 degrees it stays off until the front is below 8 degrees for 0.3 s.
  Nine levels (12.5 % each), down at once, up only past a 0.35 hysteresis.
- **Rider settings**: limit angle (14 to 34, default 16) and max power (50, 62, 75, 88, 100 %, default 50).
  Band and look-ahead are under Advanced.
- **Encoding**: level k goes out as drive-mode codes k+2 and k+3, alternating every 150 ms, lower code first on a
  change; written every 50 ms, never queued (a tick is skipped while a write is pending).
- **Arming** needs: signed in, version gate passed, calibrated, app in front with the screen kept awake, motion
  at 50 Hz or more, median write time under 80 ms (measured when the screen opens), and the bike level and still
  for 1 s. The controller itself then waits for the throttle to be closed for a moment.
- **There are no brake sensors on this bike**, so a brake lever does not switch the assist off. The STOP button
  is large and sits at the bottom of the screen. The assist also stops when the app leaves the foreground or the
  screen locks, when you leave the wheelie screen, when the assist level is changed on the bike, or when the link
  drops.

What each fault does:

| Event | App | r340 controller |
| --- | --- | --- |
| STOP, app backgrounded, screen locked, assist changed on the bike | sends "off" (byte 0) for 0.3 s | locks if the throttle is open; plain +4 only after the throttle is closed |
| Motion gap over 0.1 s | level 0 for that tick | ramps toward zero |
| Motion gap over 0.3 s, pitch outside -20..60, lean over 50 degrees for 0.4 s | holds level 0 until STOP or a new ARM | no power |
| Write pending over 250 ms, 3 failed writes, Bluetooth drop | stops sending, shows LINK | fades from 0.35 s, locked at 0.5 s |

The app never sends "off" to give power back while the front is up; "off" only ever leads to plain +4 after the
throttle has been closed.

Two small changes from the design's simulation (`Page340`), both toward less power: after the fade fully releases,
the level goes back to the top for the chosen max power (the plain hysteresis would leave 50 % stuck at 37.5 %), and
when the level falls the lower code is sent at once instead of waiting for the next 150 ms flip.

The assist log (pitch, rate, level, code, write time) can be exported as CSV from the wheelie screen.

## Build with GitHub Actions

1. Put this folder in a GitHub repository (private is fine) and push.
2. Open the repository's **Actions** tab. The workflow **Build unsigned IPA** runs on every push, or start it
   with **Run workflow**.
3. When it finishes, download the artifact **Super73-unsigned-ipa** from the run page and unzip it. Inside is
   `Super73-unsigned.ipa`.

What the workflow does (`.github/workflows/build.yml`): on a `macos-15` runner it selects the latest stable Xcode
(`maxim-lobanov/setup-xcode`, `latest-stable`; Xcode 16.x when this was written), installs XcodeGen with Homebrew,
runs `xcodegen generate` from `project.yml`, runs the Python reference tests, runs the XCTest unit tests on the
newest iPhone simulator, builds Release for a generic iOS device with `CODE_SIGNING_ALLOWED=NO`, zips
`Payload/Super73.app` into the IPA and uploads it. The project targets iOS 16 and Swift 5 language mode, with no
third-party packages. The workflow has not been run yet.

## Sideload with AltStore from Windows (free Apple ID)

1. On the PC install iTunes and iCloud from Apple's website (not the Microsoft Store versions), then AltServer
   for Windows from altstore.io. Start AltServer; it sits in the system tray.
2. Connect the iPhone by cable, trust the computer, and turn on Wi-Fi sync in iTunes for the phone.
3. From the tray icon choose **Install AltStore**, pick the phone and sign in with your Apple ID.
4. On the iPhone: Settings > General > VPN & Device Management, trust your Apple ID. On iOS 16 and later also
   turn on Settings > Privacy & Security > Developer Mode and restart.
5. Copy `Super73-unsigned.ipa` to the phone (iCloud Drive or the Files app), open AltStore > My Apps > **+** and
   pick the IPA. AltStore signs it with your free account.
6. Free accounts expire apps after 7 days. Keep AltServer running on the PC on the same Wi-Fi and AltStore
   refreshes the app in the background, or open AltStore and tap **Refresh All**. A free account allows 3 active
   sideloaded apps (AltStore is one of them) and 10 new app IDs per week.

The app needs no paid capabilities: no App Groups, no push notifications, no iCloud, no entitlements beyond the
default ones. It only uses the Bluetooth background mode, which a free personal team can sign.

## First use

1. Open the app, allow Bluetooth, Motion and Location.
2. Ride tab > **Choose display**, pick the display (bike on, official SUPER73 app fully closed). iOS may ask to
   pair; accept. The status pill turns green when signed in.
3. Check the dashboard against the bike's own screen, especially battery % and speed (see below).
4. Before the first wheelie, do the stand tests in `wheelie_design.md` section 5.3, skipping the brake steps.

## What is verified and what is not

Run here (Linux, no Swift toolchain):

- `python3 reference/test_protocol_ref.py`: 26 tests of the Python reference, which is a line-for-line port
  of `Sources/Protocol`. With `SIM_DIR` pointing at the design's simulation folder it also checks that the
  control law, code encoder and pitch filter give exactly the same levels and codes as `wheelie_sim.Page340` over
  thousands of random steps (with the two app changes switched off).
- `reference/vectors.json` is generated from that reference. The Swift tests read the same file.

Written but never compiled or run:

- All Swift code, the XCTests, `project.yml` and the workflow. Expect a first CI run to need small fixes.
- Nothing has talked to the bike from this app. The Bluetooth sequence follows the web pages that do work on the
  bike, but the app itself is untested.

## Open questions

- **Speed and battery % from the display.** `ble_protocol.md` documents only `0300` (assist, lights, drive-mode
  byte), `0202` (odometer) and `0203` (range) for protocol v1. The documented `0202` and `0203` samples match the
  controller's CAN frames `0x202` and `0x203` byte for byte (record offset 2+i = CAN data byte i). On that basis the
  app reads battery % from record `0200` byte 2 (CAN `0x200` data[0]) and speed from `0201` bytes 2-3 (CAN `0x201`
  data[0..1], 0.01 km/h). Both are labelled unverified until checked against the bike's screen; the Diagnostics
  screen shows the raw records. If `0200` never arrives, the energy and range estimate stays empty.
- **Controller version.** Whether the v1 display puts the CAN `0x266` version (r339 reports 339) into record
  `FAFA`, and in what byte order, is not established. The app accepts any of several plain readings of 340.
- **Real link timing.** The connection interval iOS grants and the write-acknowledge times in the mount are not
  known. The app measures and logs them.
- **GPS with the screen locked.** Only Bluetooth has a background mode, so GPS distance pauses while the app is in
  the background.

## Layout

```
project.yml                  XcodeGen spec
Config/Info.plist            permissions and background mode (regenerated by xcodegen from project.yml)
Sources/App                  app entry, AppModel (rides, energy, settings, location)
Sources/BLE/BikeLink.swift   CoreBluetooth: scan, connect, sign-in, telemetry, history reads, 00D1 writes
Sources/Protocol             pure logic: packets, SHA-1 auth, decoding, control law, encoder, calibration maths, units
Sources/Motion               wheelie controller: CoreMotion, calibration, 50 ms loop, faults, stop
Sources/Views                SwiftUI screens
Tests                        XCTests (protocol logic and the shared vectors)
reference              Python reference, vector generator, tests
.github/workflows/build.yml  CI: tests, unsigned IPA
```
