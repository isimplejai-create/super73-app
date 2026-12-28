# RX Ride: iPhone app for the SUPER73 RX

A native SwiftUI and Metal app for one bike: a SUPER73 RX with the COMODULE display on build 221122 (protocol v1) and a
controller running custom firmware r341, r345, r346 or r350. It connects over Bluetooth, signs in, shows the ride, changes assist
and lights, keeps a ride log, and runs the +4 wheelie assist of that firmware.

This is the branch `blade`, the redesign. Build 8, on `main`, is the version to fall back to. Both have the same app ID and read
the same saved rides and settings.

The app compiles, its tests pass, and its screens have been looked at in the simulator. **The redesign has not run on a phone
or talked to the bike yet.** See "What is verified" before riding.

## Features

- **One bike instead of tabs.** The bike is drawn on the whole screen. A finger turns it, two fingers pull it apart, and the
  names on the ruler at the right lead to its places: Rides, Wheelie, Battery, Controller, Power and Bike. Playing with the
  drawing never sends anything to the bike.
- **Connect**: device picker (displays are recognised by their COMODULE manufacturer data), remembers the display
  and reconnects by itself, signs in with SHA-1(challenge + key). The state of the connection is the top line of Bike. Tap it
  to disconnect or to change the display. Bluetooth keeps working with the screen locked (`bluetooth-central` background mode).
- **Bike**: GPS speed; from the display: assist level, lights, and (unverified decode, see below) speed and battery %; battery
  amps; the ride.
- **Power**: battery amps, watts or volts from record `0401`, with a chart of the last 60 seconds. A finger on it reads each
  point. "Share CSV" gives the last 90 seconds. Exactly 0 is shown as "under 0.3 A", and where nothing came for 3 s there is a
  gap. Under it energy use for the current level and a range estimate, learned from battery % drops over GPS distance with 1 %
  taken as 8.5 Wh. Both are estimates and say so on screen.
- **Controls**: a slide for the assist level, see the next section. Lights on and off with a tap. A packet changes only the field
  it is for; the other fields are 0xFF, which the display leaves alone.
- **Riding page**: speed, level, battery %, battery amps, Apple's map with the bike on it, and the amp limit, on one page that keeps
  all of it while moving. It comes by itself above 3 mph with a bike connected and goes 3 s after the bike has stopped. "Map" at
  the top of the ruler opens it by hand; then it stays until "Back to the bike". If a wrong speed keeps it there, hold a finger on
  the numbers for 1 s. It then stays away until the bike has stood for 3 s. It never covers the wheelie screen, and on the
  wheelie screen no map exists. The phone's screen stays on while the bike moves and for 5 minutes after it stopped, as long as the
  page is there; after that, and when it was opened without riding, the phone's own timer counts.
- **The map** turns with the bike: with the GPS course above 3 mph, with the compass below. A drag stops that until "Center", or for
  10 s while riding. The path of the running ride is drawn in five colours: blue for under 5 A, blue-green to 15, yellow to 25, orange
  to 40, red for more, and grey where no reading came. "Map" and "Satellite" can be changed while standing. A position older than 5 s is shown as old. Without
  a network the path and the position stand on a plain dark ground. Maps that were downloaded in Apple Maps cannot be used by
  other apps, so not by this one either. The map asks Apple for its tiles, as every map app does. The path is not sent.
- **Places**, only while standing: "Search" on the map, or a finger that stays on the map for half a second. A picked place offers "Go
  here", "Open in Apple Maps" and "Clear". When the bike moves, all of that closes and the riding page is there. One fast GPS reading
  alone is a jump and closes nothing; two in a row, a second apart, do.
- **Directions**, a small version: a route from Apple, its line on the map, and the next turn in a band. A bike route is asked for
  first, and if there is none, a car route. A route with a highway is refused, whichever it is. The page says which one it is, or "No
  route" while you ride without one. Until the bike has reached the route, the band says "Ride to the route". Off the route for 5 s, it
  asks again while you ride, at most every 20 s, and keeps the old route if no answer comes. If there was no signal, it asks once
  more when the network is back. Every question ends after 10 s. Nothing is asked behind the wheelie screen or a locked phone. No
  voice, no lanes, no traffic. The band shows the name of the road where Apple's sentence is one the app knows, and Apple's own
  sentence otherwise. A route is a suggestion: check the way yourself, bikes are not allowed on every road.
- **Amp limit**, with controller firmware r350: a slider for the most battery amps (10, 15, 20, 30, Full), with the amps really drawn
  beside it. See "Amp limit" below. With any other firmware it is grey, sends nothing, and says so.
- **Wheelie assist (+4 only, r341, r345, r346 or r350)**: its own section below. The screen is build 8's.
- **Rides**: start and end a ride; each ride stores time, GPS distance, top speed, battery at start and end, the assist level
  used most, and its battery readings, which can be shared as a CSV file. A tap on a ride in "All rides" opens its page: its path on
  the map with start, end and top speed, and the battery amps of the whole ride. A finger along the amps moves a dot along the path. To
  delete a ride, tap it and then "Delete". "Undo" stays below the list for 5 s, or until you leave the list. A ride without a path says
  so, and keeps everything else.
- **A forgotten ride** ends by itself 24 hours after the bike was last ridden, with the numbers and the end it had then. Rides says so
  once, and its page ends there too. Ridden is over 3 mph: by the bike's own speed while it is connected, and also by GPS until the
  bike's own speed has been over 3 mph once in this ride. If the connection is lost, GPS counts as long as the bike was last ridden less
  than 10 minutes ago, so a car later in the day does not count. A ride without the bike uses GPS.
- **The path of a ride** is recorded from the same GPS readings as the speed, also with the phone locked, and only while a ride
  runs. iOS shows its location sign meanwhile. Bad readings are left out, and where the signal was gone there is a gap. The path
  stays on the phone, in a file of its own that is kept out of backups, and goes when the ride is deleted.
- **What goes to Apple**: the part of the map you look at, the words you search for with the area around the bike, and the two ends of a
  route. Never the path of a ride. None of it is in the app's log or in a CSV.
- **Controller**: controller version, variant and display build, the sign-in key (40 hex digits, empty = factory key), the park
  lock and the 20 mph cap, wheelie settings, mph or km/h, forgetting the display, and diagnostics (every record the display
  sent, raw hex, write times, log).
- What the display said before a disconnect stays only where it says "from the last connection": the odometer, the display's
  build and the write times.
- **A warm phone draws less.** Normally up to 120 frames a second; 60 when the phone is a little warm or in Low Power Mode; 30
  without tilt when it is hot; 20 without tilt and moving light when it is too hot. It goes back up after 30 s in a better state.
  With nothing moving it draws 4 times a second. In the background it stops. Diagnostics says which. Readings,
  recording, the numbers of the riding page, the wheelie screen and Bluetooth are not affected. The map jumps from place to place
  instead of gliding while the phone is hot.

## Assist level, park lock and speed cap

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

While a code is sent, do not touch the display's buttons. The app keeps the level slide and the lights still, does not disconnect,
and does not let you forget or change the display or the key.

The assist level is a slide at the bottom of the screen. Its jaws stand on the level the bike reports. One slide moves one level,
up or down, and it is sent once, when the finger lifts. The step to +4 has to be held for 0.7 s. A slide does nothing while the
last level is still being sent and for 0.2 s after that. If the bike does not answer within 3 s, nothing is sent until the answer
comes or the connection ends, because the write may still arrive. The app says so and names the way out: Disconnect, then
Reconnect. There is no way to jump from 0 or +1 straight to +4, which with the throttle open would give full power at once.
The app also refuses the step to +4 within 5 seconds after the bike has left level 0, because going from 0 to +4 within
4 seconds at a standstill locks the bike. The slide stays off until the bike's level has been read, and while the wheelie assist
has the level.

## Amp limit

Firmware r350 holds the battery to about 10, 15, 20 or 30 amps at every level, for the throttle and the pedals. A hard twist can go
over for a second or two. It saves battery by going slower:
less push, and a lower top speed uphill. It is not a safety device. What the bike does with it is in the firmware; the app sends the
wish and shows what the bike says.

- **What the bike reports is what the slider shows.** r350 says the limit in force in its version number: 350 Full, 351 30 A, 352
  20 A, 353 15 A, 354 10 A. The app calls all five r350. The solid block stands at the reported step. A step that was asked for and is
  not reported yet is a hollow plate beside it.
- **How it is set.** When the finger lifts, the app writes five codes to the drive-mode byte: 1, X, 1, X + 4, 1, with X = 3 for Full up
  to 7 for 10 A. Each one is held for 0.45 s after the bike has confirmed it, so it takes about 2.5 s. The level and the lights are left
  alone. The next code goes out only after the bike has confirmed the one before it. If an answer is refused or takes too long, the app
  starts over, three times at most.
- **A lower limit counts at once. A higher one waits** in the bike until the throttle is closed, the pedals stand still and the motor has
  run down, about 0.4 s. The page says so for as long as it takes.
  Meanwhile the app reads the version about every 6 s, and after 10 s the same step can be sent once more.
- **No word from the bike** within 8 s: "Can't confirm. The bike may still be on Full." The app never says "On" without the report.
- **The riding page stays while the codes are sent**, also when the bike has stopped, for 10 s at most. "Back to the bike" works as ever.
- **After a lost link** the page shows at once what the bike reports. Only if a choice was on its way, or a higher step waited, it says "Can't
  confirm" until the app has read the version once more, 5.5 s after the link came back.
- **The bike keeps the limit** without the phone until it is switched off. After that it is Full, and the app shows Full.
- **The wheelie assist always wins.** ARM and STOP never wait for the limit: from ARM on the link takes no code of it. Arming sets Full,
  and it stays Full afterwards. A report from before ARM can arrive after STOP. So if there was a limit or a choice, the page says "Can't
  confirm" until the app has read the version itself, 5.5 s after the assist ended. If the app lost the bike while armed, the slider
  stays off until STOP was tapped.
- **Two codes of 2 to 11 in a row would arm the assist.** Then it locks, and +4 gives no drive until a 0 comes with the throttle closed.
  So there is always a confirmed 1 between them, and 2 is never sent. After a knock that was cut off (a lost link, a write without a yes,
  the app in the background, the page left) or that the bike never reported, the app writes 0 as soon as it can, and the next knock
  begins with 0. It does the same whenever the bike goes from a limit to Full, because a locked assist looks just like that, and the first
  knock after the app was started begins with 0. When ARM cuts it off, the app writes nothing: the byte is the assist's then.

The rules are in `Sources/Core/LimitKnock.swift`. **None of this has been tried on the bike.**

## Wheelie assist

The app does what the r341 page `wheelie-assist.html` does. `reference/page_trace.json` holds the answers of the
page's own code, and the Swift and Python versions are tested against it.

- **Level.** ARM, the running assist and STOP never change the assist level. Put the bike at +4 on its display. The
  assist limits +4 only.
- **Firmware.** Arming is refused unless the display reports controller version 341, 345, 346 or 350 to 354. If the version cannot be read,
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
- **ARM** needs: signed in, an accepted firmware, calibrated, app in front with the screen kept on, motion data at 50 Hz or
  more, median Bluetooth write time under 80 ms, no level change that the bike has yet to confirm, and the front down
  and still for 1 second.
- **After ARM** the controller starts limiting only once the throttle has been closed for 0.2 s with the pedals
  still. The app cannot see that. For the whole armed time it shows "ARMED: close the throttle for a moment. Until
  then +4 is not limited.", and it shows the limit as "limit N % after a closed throttle".
- **STOP** is always at the bottom of the wheelie screen and works whenever the bike is signed in, armed or not.
  Leaving the screen, switching apps or locking the phone sends STOP too.

| Event | App | r341 controller, if the limit had started |
| --- | --- | --- |
| STOP, "Back to the bike", app left, phone locked, phone on its side for 0.4 s | sends "off" (byte 0) until the bike confirms it, for at least 0.3 s and at most 4 s | locks if the throttle is open; plain +4 once it is closed |
| No motion data for 0.1 s | level 0 until data returns | fades to zero |
| No motion data for 0.3 s, or angle outside -20 to 60 degrees | level 0 until STOP and a new ARM | no power |
| A write pending over 0.25 s, 3 failed writes, Bluetooth lost | stops sending and says so | fades from 0.35 s, locks at 0.5 s |

If the throttle was never closed after ARM, the limit had not started and +4 is not limited in any of these cases.
The app's messages say so and tell you to close the throttle.

The rear brake is the backup on every lift. The assist log (angle, rate, level, code, write time) can be shared as a
CSV file from the wheelie screen.

## Build with GitHub Actions

1. Push to `main` or to `blade`. The repository is public: no real key, no place and no date of a real ride goes in.
2. Open the repository's **Actions** tab. **Build unsigned IPA** runs on every push to either branch, or start it with
   **Run workflow**. A newer run of the same branch cancels an older one that is still going.
3. A push to `blade` ends in a draft release, **Blade preview**, with the app and `screens.zip`. Only people who can write to
   the repository see it. There is one, and every run replaces it.
4. A push to `main` ends in a real release. When the run finishes, open the repository's **Releases** page. The newest release, **RX Ride build N**, has
   one file, `RX-Ride-build-N.ipa`. Download that. (The same file is also the artifact **Super73-unsigned-ipa** on
   the run page, inside a zip.) It appears after the Swift tests have passed. In the app, the last line of
   Controller > Settings shows which build is installed.

What the workflow does (`.github/workflows/build.yml`):

1. **Reference tests**, on Linux: that build 8's Bluetooth, wheelie and protocol files are unchanged (`ci/frozen.sh`), the Python
   tests, the tests of `Sources/Core` (`ci/linux_tests.sh`), and the sending of the lock codes and of the amp limit with a stand-in for the
   bike (`ci/lock_link.sh`, `ci/limit_link.sh`). If they fail, no Mac is started.
2. **Unsigned IPA**, on a `macos-15-intel` runner with Xcode 16: installs XcodeGen, makes the project from `project.yml`,
   builds Release for iPhone with `CODE_SIGNING_ALLOWED=NO` and the run number as build number, zips
   `Payload/Super73.app` and uploads it. A failed build prints only the compiler errors; the full log is the artifact
   **build-log**.
3. **Swift unit tests**, on a second Mac after the IPA is uploaded. If they fail there is no release on `main`. The artifact of
   that run is still there; do not install it.
4. **Screenshots**, on seven Macs: every state in `ci/demo_states.txt` on a large and a small iPhone simulator, with made-up
   readings. Three of them share each phone. The seventh has an Apple processor and takes the pictures with a map, because the
   simulator of iOS 18 paints the ground of a map red on Intel. A command of the simulator that hangs is given up after 90 s.
5. **Preview**, on Linux and only for `blade`: replaces the draft release. It also runs when a picture is missing, so look
   at the run before you install from it.
6. **Publish the IPA**, on Linux and only for `main`: makes the release **RX Ride build N** with the IPA attached. N is the run
   number.

The project targets iOS 18 and Swift 5 language mode, with no third-party packages. The Intel runner is used because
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
default ones. It uses the Bluetooth and location background modes, which a free personal team can sign.

## First use

1. Open the app, allow Bluetooth, Motion and Location.
2. Bike > **Choose display**, pick the display (bike on, official SUPER73 app fully closed). iOS may ask to pair; accept. The
   top line says "Connected" when signed in.
3. Check the app against the bike's own screen, especially battery % and speed (see below).
4. Before the first wheelie, do part 6 of `r341-ride-tests.txt` on the stand, with this app in place of the page.

## What is verified and what is not

Run on Linux, before every push:

- `python3 reference/test_protocol_ref.py`: 36 tests of the Python reference, which follows `Sources/Protocol` step by
  step, and of the app's message texts. Nine of them replay `reference/page_trace.json`: about 3,500 control-law steps,
  2,000 sending polls, 22 calibrations, every packet the page can write, and the page's own `wz_codes.json`.
- `ci/linux_tests.sh`: the tests of `Sources/Core`: the bike and its movement against the approved mockup, the chart, the ride
  log, the riding page and its map, the slide, the lock codes against a stand-in for the controller, the limits for a warm phone, and
  whether words and numbers fit on small and large iPhones.
- `ci/gps_same.sh`: GPS speed, distance, top speed and energy come out the same, to the last bit, as before the app recorded paths.
- `ci/limit_link.sh`: the amp limit through the real `BikeLink.swift` and the real wheelie controller, with a made-up display and the
  controller's rule for the codes: every step, a refused write, a lost link, and ARM and STOP at 16 moments of a knock.
- `ci/frozen.sh`: `Sources/Protocol`, `Sources/Motion`, `Sources/BLE` and the wheelie screen are build 8's, byte for byte, with two
  reviewed additions at the end of `BikeLink.swift`, for the lock codes and the amp limit, and r350 among the accepted versions.

Run by CI on a Mac:

- The app compiles for iPhone and packages as an unsigned IPA.
- The same Core tests and build 8's tests of `Sources/Protocol` pass on an iPhone simulator.
- Every screen is drawn on an iPhone 16 Pro and an iPhone SE simulator, and the pictures are looked at before a build is handed over.
- How evenly the wheelie loop's timer runs is measured in the simulator, on the wheelie screen, while the bike is drawn, and with the
  map open during a ride. That says little about a phone.

Never run:

- The redesign has not run on a phone. 120 frames a second, tilt, haptics, the motion sensor, real heat and Low Power Mode have
  only been reasoned about.
- The redesign has never talked to the bike. No lock code and no amp limit has been sent to one.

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
- **GPS with the screen locked.** During a ride the app asks iOS to keep GPS going in the background. How well that works in a
  pocket, and what it costs in battery, has not been tried on a phone. A ride that nobody ends keeps GPS on
  until 24 hours after the bike was last ridden. Then it ends by itself.

## Layout

```
project.yml                  XcodeGen spec; the only place for Info.plist keys (Config/Info.plist is generated)
Sources/App                  app entry, AppModel (rides, energy, settings, location), ride recorder, senders of the lock codes and the amp limit
Sources/Core                 plain Swift without Apple's frameworks: the bike and its movement, chart, rides, riding page, lock codes, amp limit
Sources/Scene                Metal: the renderer, the view that drives it, shaders, how warm the phone is, demo states for the pictures
Sources/Map                  Apple's map with the bike, its path and a route, and the compass
Sources/Design/Blade.swift   every colour, size, distance and spring
Sources/BLE/BikeLink.swift   CoreBluetooth: scan, connect, sign-in, telemetry, history reads, 00D1 writes
Sources/Protocol             pure logic: packets, SHA-1 auth, decoding, control law, code sender, calibration, assist steps, late answers, units, saved settings
Sources/Motion               wheelie controller: CoreMotion, calibration, write loop, faults, STOP
Sources/Views/Blade          SwiftUI screens
Sources/Views                build 8's wheelie screen and its parts, unchanged
Resources                    app icon, the font Saira Extra Condensed (OFL)
Tests                        XCTests: build 8's for the protocol, and Tests/Core for Sources/Core
docs/build8-features.md      where every control of build 8 went
reference                    Python reference, vectors, the page's recorded answers, tests, the approved mockup (blade)
ci                           small scripts used by the workflow
.github/workflows/build.yml  CI: Linux tests, unsigned IPA, unit tests, screenshots, preview or release
```
