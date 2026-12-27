# RX Ride: iPhone app for the SUPER73 RX

A native SwiftUI app for one bike: a SUPER73 RX with the COMODULE display on build 221122 (protocol v1) and a
controller running custom firmware r341. It connects over Bluetooth, signs in, shows the ride, changes assist and
lights, keeps a ride log, and runs the +4 wheelie assist of r341 and r345.

The app compiles and its unit tests pass, but it has not run on a phone or talked to the bike yet. See "What is verified"
before riding.

## Features

- **Connect**: device picker (displays are recognised by their COMODULE manufacturer data), remembers the display
  and reconnects by itself, signs in with SHA-1(challenge + key), shows the link state at the top of each screen.
  Bluetooth keeps working with the screen locked (`bluetooth-central` background mode).
- **Ride**: GPS speed and ride distance; from the display: assist, lights, odometer, the display's own range
  figure, and (unverified decode, see below) speed and battery %. Energy use in Wh/mi per assist level and a range
  estimate for the current level, learned from battery % drops over GPS distance with 1 % taken as 8.5 Wh. Both are
  estimates and say so on screen.
- **Controls**: assist up or down one level per tap, lights on and off. A packet changes only the field it is for;
  the other fields are 0xFF, which the display leaves alone.
- **Wheelie assist (+4 only, r341, r345 or r346)**: see the next section.
- **Rides**: start and end a ride; each ride stores time, GPS distance, top speed, battery at start and end, and the
  assist level used most. Swipe to delete.
- **Settings**: mph or km/h, sign-in key override (40 hex digits, empty = factory key), wheelie settings, the
  park lock and the 20 mph cap, diagnostics (every record the display sent, raw hex, write times, log).

## Assist buttons and park lock

The bike starts locked every time it is switched on: no drive at any level. Unlock it on the display with +3, +2, +3,
+4, throttle closed and pedals still, or with a button of the app. The app sends the codes for the lock and the 20 mph
cap only when one of the three buttons on the page "Lock and speed cap" is held for 0.7 s and let go. The page is at
Controller > Lock and cap, and at Bike > Connected > Lock or unlock. It also explains the codes.

| Button | Levels it sends, one at a time |
|---|---|
| Unlock, no cap | to +2, then +3, +2, +3, +4, then down to 0. From level 0 it waits at +2 until 5 s are over, because 0 to +4 within 4 s locks |
| Unlock, 20 mph cap | all of that, then +1, +2, +1, 0 |
| Lock | down to 0, 1 s there, up to +4 within 3.5 s, then down to 0 |

A level comes every 0.5 s, and never before the last one is confirmed for 0.2 s. A code starts only while the display is
build 221122, the controller version is accepted, the wheelie assist is off, the bike has stood still for 3 s, and the
battery gives 1 A or less (the headlight may be on). It stops when one of these ends, when the battery gives 0.4 A more than
at the start, when the bike does not confirm a level or reports another one, on Cancel, and when the app leaves the front.
Then it goes down to 0 and says what was sent. On the way down it takes three refusals before it gives up.
After a level without an answer it sends nothing more. The bike does not report the lock or the cap, so the app never says
that the bike is locked or unlocked. If a code is stopped at +2 after +1, the way down is the code of the 20 mph cap: the
app says so. The rules are in `Sources/Core/LockCode.swift`. **None of this has been tried on the bike.**

The assist buttons on the Ride screen are a minus and a plus. Each tap moves one level from the level the bike
reports. A tap is ignored while the last one is still being sent and for 0.2 s after that. If the bike does not answer
within 3 s, taps are ignored until the answer comes or the connection ends, because the write may still arrive. The app
says so and names the way out: Disconnect, then Reconnect. There is no way to jump from 0 or +1 straight to +4, which
with the throttle open would give full power at once. The app also refuses the step to +4 within 5 seconds after the
bike has left level 0, because going from 0 to +4 within 4 seconds at a standstill locks the bike. The buttons stay off
until the bike's level has been read.

## Wheelie assist

The app does what the r341 page `wheelie-assist.html` does. `reference/page_trace.json` holds the answers of the
page's own code, and the Swift and Python versions are tested against it.

- **Level.** ARM, the running assist and STOP never change the assist level. Put the bike at +4 on its display. The
  assist limits +4 only.
- **Firmware.** Arming is refused unless the display reports controller version 341, 345 or 346. If the version cannot be read,
  a switch on the wheelie screen allows arming for this connection; it goes off when the bike disconnects.
- **Angle.** Gyro turned into an angle about the calibrated axis, with a slow correction from the accelerometer of at
  most 1.5 degrees per second.
- **Calibration**, every ride: hold still, then lift the front about a hand's height and hold it. The app refuses a
  lift that turns sideways, is too small, or on which the gyro and the tilt sensor disagree. It forgets the
  calibration when the app is closed, or after 2 hours.
- **Limit.** The assist allows no +4 power at the limit angle and above. The power it allows fades over the 12 degrees
  below it, looking 0.30 s ahead while the front rises and 0.15 s while it falls. From limit + 6 degrees it allows none
  until the front has been under 8 degrees for 0.3 s.
- **Settings**: limit angle 6 to 34 degrees in steps of 2 (first ride: 10), max power 50, 62, 75, 88 or 100 % (first
  ride: 50, which is 38 % on level ground). They cannot be changed while armed.
- **ARM** needs: signed in, firmware 341, 345 or 346, calibrated, app in front with the screen kept on, motion data at 50 Hz or
  more, median Bluetooth write time under 80 ms, no level change that the bike has yet to confirm, and the front down
  and still for 1 second.
- **After ARM** the controller starts limiting only once the throttle has been closed for 0.2 s with the pedals
  still. The app cannot see that. For the whole armed time it shows "ARMED: close the throttle for a moment. Until
  then +4 is not limited.", and it shows the limit as "limit N % after a closed throttle".
- **STOP** is always at the bottom of the wheelie screen and works whenever the bike is signed in, armed or not.
  Leaving the screen, switching apps or locking the phone sends STOP too.

| Event | App | r341 controller, if the limit had started |
| --- | --- | --- |
| STOP, another tab, app left, phone locked, phone on its side for 0.4 s | sends "off" (byte 0) until the bike confirms it, for at least 0.3 s and at most 4 s | locks if the throttle is open; plain +4 once it is closed |
| No motion data for 0.1 s | level 0 until data returns | fades to zero |
| No motion data for 0.3 s, or angle outside -20 to 60 degrees | level 0 until STOP and a new ARM | no power |
| A write pending over 0.25 s, 3 failed writes, Bluetooth lost | stops sending and says so | fades from 0.35 s, locks at 0.5 s |

If the throttle was never closed after ARM, the limit had not started and +4 is not limited in any of these cases.
The app's messages say so and tell you to close the throttle.

The rear brake is the backup on every lift. The assist log (angle, rate, level, code, write time) can be shared as a
CSV file from the wheelie screen.

## Build with GitHub Actions

1. Put this folder in a private GitHub repository and push to `main`.
2. Open the repository's **Actions** tab. **Build unsigned IPA** runs on every push to `main`, or start it with
   **Run workflow**. A newer run cancels an older one that is still going.
3. When the run finishes, open the repository's **Releases** page. The newest release, **RX Ride build N**, has
   one file, `RX-Ride-build-N.ipa`. Download that. (The same file is also the artifact **Super73-unsigned-ipa** on
   the run page, inside a zip.) It appears after the Swift tests have passed. In the app, the last line of the Settings
   tab shows which build is installed.

What the workflow does (`.github/workflows/build.yml`):

1. **Reference tests**, on Linux: the Python tests. If they fail, no Mac is started.
2. **Unsigned IPA**, on a `macos-15-intel` runner with Xcode 16: installs XcodeGen, makes the project from `project.yml`,
   builds Release for iPhone with `CODE_SIGNING_ALLOWED=NO` and the run number as build number, zips
   `Payload/Super73.app` and uploads it. A failed build prints only the compiler errors; the full log is the artifact
   **build-log**.
3. **Swift unit tests**, on a second Mac after the IPA is uploaded. If they fail there is no release. The artifact of
   that run is still there; do not install it.
4. **Publish the IPA**, on Linux: makes the release **RX Ride build N** with the IPA attached. N is the run number.

The project targets iOS 16 and Swift 5 language mode, with no third-party packages. The Intel runner is used because
the Apple-silicon runners did not pick the job up when this was set up; either kind builds the same iPhone app.

## Sideload with AltStore from Windows (free Apple ID)

1. On the PC install iTunes and iCloud from Apple's website (not the Microsoft Store versions), then AltServer
   for Windows from altstore.io. Start AltServer; it sits in the system tray.
2. Connect the iPhone by cable, trust the computer, and turn on Wi-Fi sync in iTunes for the phone.
3. From the tray icon choose **Install AltStore**, pick the phone and sign in with your Apple ID.
4. On the iPhone: Settings > General > VPN & Device Management, trust your Apple ID. On iOS 16 and later also
   turn on Settings > Privacy & Security > Developer Mode and restart.
5. Get `RX-Ride-build-N.ipa` onto the phone (download it from the Releases page in Safari while signed in to
   GitHub, or copy it over with iCloud Drive or the Files app), open AltStore > My Apps > **+** and pick the IPA. AltStore signs it with your free account.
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
4. Before the first wheelie, do part 6 of `r341-ride-tests.txt` on the stand, with this app in place of the page.

## What is verified and what is not

Run on Linux:

- `python3 reference/test_protocol_ref.py`: 36 tests of the Python reference, which follows `Sources/Protocol` step by
  step, and of the app's message texts. Nine of them replay `reference/page_trace.json`: about 3,500 control-law steps,
  2,000 sending polls, 22 calibrations, every packet the page can write, and the page's own `wz_codes.json`.

Run by CI on a Mac (first run 2026-12-22, Xcode 16.4, before the change to r341):

- The app compiles for iPhone with no errors and packages as an unsigned IPA.
- The 27 Swift unit tests pass on an iPhone simulator. They cover `Sources/Protocol` only: packets, the code
  encoder, the control law, the pitch filter and calibration, against the same vectors as the Python reference.

Never run:

- The screens, the Bluetooth link and the motion code have not run on a phone or a simulator.
- The app has never talked to the bike.

## Open questions

- **Speed and battery % from the display.** `ble_protocol.md` documents only `0300` (assist, lights, drive-mode
  byte), `0202` (odometer) and `0203` (range) for protocol v1. The documented `0202` and `0203` samples match the
  controller's CAN frames `0x202` and `0x203` byte for byte (record offset 2+i = CAN data byte i). On that basis the
  app reads battery % from record `0200` byte 2 (CAN `0x200` data[0]) and speed from `0201` bytes 2-3 (CAN `0x201`
  data[0..1], 0.01 km/h). Both are labelled unverified until checked against the bike's screen; the Diagnostics
  screen shows the raw records. If `0200` never arrives, the energy and range estimate stays empty.
- **0xFF fields.** That the display leaves a field alone when it gets 0xFF was read from the display's code. The r341
  page relies on it too. Nobody has tried it on the bike. If it were wrong, ARM would do nothing: step 6.2 of the ride
  tests shows that on the stand.
- **Controller version.** The app reads record `FAFA`, bytes 2 to 5, as the page does. That r341 shows up there as 341
  has not been seen on the bike.
- **Real link timing.** The connection interval iOS grants and the write-acknowledge times in the mount are not
  known. The app measures and logs them.
- **GPS with the screen locked.** Only Bluetooth has a background mode, so GPS distance pauses while the app is in
  the background.

## Layout

```
project.yml                  XcodeGen spec; the only place for Info.plist keys (Config/Info.plist is generated)
Sources/App                  app entry, AppModel (rides, energy, settings, location)
Sources/BLE/BikeLink.swift   CoreBluetooth: scan, connect, sign-in, telemetry, history reads, 00D1 writes
Sources/Protocol             pure logic: packets, SHA-1 auth, decoding, control law, code sender, calibration, assist steps, late answers, units, saved settings
Sources/Motion               wheelie controller: CoreMotion, calibration, write loop, faults, STOP
Sources/Views                SwiftUI screens
Tests                        XCTests (protocol logic and the shared vectors)
reference                    Python reference, vectors, the page's recorded answers, tests
ci                           small scripts used by the workflow
.github/workflows/build.yml  CI: reference tests, unsigned IPA, unit tests
```
