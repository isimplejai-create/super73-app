# Preparation for the first compile: report

2026-12-22. Reference page: `wheelie-assist.html`, sha256 cb50e82602db0d2a8e1f20be1685514c014dccd4d9a4c389752cb3443affc5e5.
"Page" below is that file. Nothing here has been compiled.

This is the record of the work against the r340 page. Since 2026-12-23 the app needs controller firmware r341 and follows
the r341 page. That page accepts version 341 only (row 25), and its fault and lost-link messages no longer state the
loss of power as fact (row 24 and point 3 of section 5). STATUS.md lists what changed.

## 1. Page versus app

| # | Block | Page | App before | Now |
| --- | --- | --- | --- | --- |
| 1 | Level in wheelie writes | 0xFF on every write | +4 on every write; ARM set +4 | Changed. `BikeLink.writeWheelie` takes no level |
| 2 | Light in wheelie writes | 0xFF unless Lights was tapped | current light state every time | Changed to the page's rule |
| 3 | Lights while not armed | level and mode left alone | wrote its own idea of level and mode | Changed. The old write could have moved the level |
| 4 | Max power steps | eighths, so 62 % is level 5 | percent; 62 % came out as level 4 | Changed to eighths |
| 5 | Limit | 6 to 34, step 2, default 10 | 14 to 34, default 16 | Changed |
| 6 | Fade band, look-ahead | fixed: 12 degrees, 0.30 s, 0.15 s | adjustable under Advanced | Changed: fixed, Advanced removed |
| 7 | Level rule | rise at +1.35; straight to the top with a full margin; timed rise after 0.5 s | rise at +1.35, own "top snap", no timed rise | Changed: port of the page |
| 8 | Latch at limit + 6 | power returns on the pass where 0.3 s is reached | one pass later | Changed: port |
| 9 | Code sender | a rise waits for the 150 ms hold; a failed write is forgotten | a rise could shorten the hold; failures not undone | Changed: port |
| 10 | Poll | every 10 ms, write at most every 50 ms | every 50 ms, so one slow answer cost a whole slot | Changed: 10 ms |
| 11 | Pitch filter | rejects a gap of 0.5 s or more | rejected more than 0.5 s | Changed: port |
| 12 | Restart after a gap in motion data | keeps the old angle | kept the old angle | App only: when not armed, starts again from gravity. The app stops the sensor on other screens, which the page never does |
| 13 | Calibration checks | gyro turn 6 degrees, axes within 20, gyro/tilt size 0.5 to 2, replay must read front-up | no size check, no replay, gyro 4 degrees | Changed: port |
| 14 | Calibration lifetime | per page load ("every ride") | saved for ever | Changed: not saved; dropped after 2 hours |
| 15 | Gravity for calibration and lean | raw acceleration | CoreMotion's gravity | Kept. It is the same direction with less shake, so the lean check is less likely to be reset by vibration. The angle filter uses raw acceleration, as the page does |
| 16 | Lean over 50 degrees for 0.4 s | STOP (byte 0) | held level 0 | Changed to STOP |
| 17 | Motion lost 0.3 s, angle out of range | level 0 until STOP | same, slightly different limits | Changed: port |
| 18 | Link lost | write pending over 250 ms, or 3 failures | same | Kept. The app also gives up after 500 ms if another Bluetooth operation blocks the first write. The controller locks at the same point |
| 19 | STOP | byte 0 once, gives up after 1 s | byte 0 for 0.3 s, never reported a failure | Changed: repeats until confirmed, at least 0.3 s, at most 4 s, and says when it failed. Same byte, more tries |
| 20 | STOP while not armed | enabled whenever signed in | hidden | Changed: always on the wheelie screen |
| 21 | Leaving the foreground | STOP when the page is hidden | STOP | Kept. Stricter: Control Center, another tab in the app and the lock button also send STOP |
| 22 | Level changed on the display while armed | keeps limiting | sent "off" | Changed to the page's rule. Going +4, +3, +4 would otherwise have ended in unlimited +4 without the rider noticing |
| 23 | Armed note and gauge | note stays while armed; "limit N % after a closed throttle" | "power allowed", small caption | Changed: same words as the page |
| 24 | Fault and lost-link messages | state "+4 gives no throttle power" as fact | short label | App words them as "if the limit had started, ... if it had not, +4 is not limited". The page still states it as fact |
| 25 | Version reading | FAFA bytes 2 to 5, big-endian, exactly 340 | five readings tried, any 340 accepted | Changed to the page's reading |
| 26 | Version not readable | asks once per connection | permanent switch | Changed: the switch works only while connected and goes off at a disconnect |
| 27 | Version found wrong while armed | not checked again | not checked again | App only: sends STOP |
| 28 | Arm: still | within 8 degrees, under 5 deg/s, 1 s, data under 100 ms old | data under 200 ms old | Changed: port |
| 29 | Arm: write time | not checked, only shown | median under 80 ms | Kept. It only refuses more. The app now measures after sign-in and again while the value is too high |
| 30 | Preview when not armed | same rules, keeps state | fresh law each time | Changed: port |

Settled points: 1 rows 1 to 3. 2 row 23. 3 below. 4 rows 19, 20. 5 row 5. 6 row 24. 7 below. 8 rows 25, 26. 9: no text
mentions a brake lever; the rear brake is named only as the rider's backup.

**Assist buttons (point 3): one level per tap,** with a minus and a plus instead of five level buttons. Stepping
through levels automatically from 0 to +4 would itself have been the lock gesture. The app also refuses the step to +4
within 5 s of level 0, so quick taps cannot lock the bike either. It needs the bike's reported level first, and it
never retries a tap. The rules are `AssistStepper` in `BikeProtocol.swift:223`.

**Park lock (point 7):** Settings > Park lock, and one line under the assist buttons. The app sends neither code.

## 2. Compile fixes

| Where | What |
| --- | --- |
| `Sources/App/AppModel.swift:138` | `UIApplication` is a main-actor class. The resign-active handler is now `@MainActor` |
| `Sources/App/AppModel.swift:142` | the delayed `endBackgroundTask` runs in a main-actor `Task` instead of a plain dispatch closure |
| `Sources/Motion/WheelieController.swift:597` | the snapshot was a `var` captured by a dispatch closure; now a `let` copy |
| `Sources/Motion/WheelieController.swift:224` | the CSV row was one format call with seven mixed arguments and `%d` on 64-bit integers; split up |
| `Sources/Views/WheelieView.swift:156` | a format call with a nested optional closure and `%@`, slow or ambiguous to type-check; split up |
| `Tests/VectorTests.swift:75` | JSON loading in one generic function with `XCTUnwrap`, for both files |
| `project.yml:48` | XcodeGen sets the icon name to AppIcon by default; there is no asset catalog, so it is now empty |
| `Config/Info.plist` | no longer committed; XcodeGen writes it from `project.yml` |
| `.github/workflows/build.yml` | the old simulator step took the newest runtime on the runner (iOS 26), which Xcode 16 may not be able to use; it now takes the newest one not above the SDK |

Bugs found on the way, not compile errors:

- `Sources/BLE/BikeLink.swift:343`: after a disconnect, a failed history read could queue a new operation. The
  characteristics are now cleared first.
- `Sources/App/AppModel.swift:117`: the link and the wheelie controller held each other for ever.
- `Sources/Views/WheelieView.swift:322`, `337` and `Sources/Views/RideView.swift:131`: the plain buttons reacted only
  on the letters. The whole area works now.
- The write time was never measured if the wheelie screen was opened before the bike connected, so ARM stayed refused.

Checked and found right as written: no API newer than iOS 16 is used without a check; imports; no type name twice;
switches cover every case; `Sources/Protocol` imports only Foundation and CryptoKit.

## 3. Facts confirmed, and where

- Apple documentation through Context7: `CMDeviceMotionHandler` and `startDeviceMotionUpdates(to:withHandler:)`; the
  `CBCentralManagerDelegate` methods for discovery, disconnect and restore; the `CBPeripheralDelegate` methods for
  characteristics, writes and notification state; `UIApplication` is `@MainActor`; `Stepper(value:in:step:label:)`;
  `safeAreaInset(edge:)`; `ShareLink(item:label:)` for a URL (iOS 16); `onChange(of:perform:)` with one parameter (iOS 14,
  deprecated from 17, still compiles).
- XcodeGen source (`FileWriter.swift`, `InfoPlistGenerator.swift`, setting presets) and its ProjectSpec: it writes the
  plist and creates the folder; the keys in `properties` win over its defaults.
- GitHub runner-images readme: `macos-15` has Xcode 16.0 to 16.4 (16.4 is the default), iOS 18.5 and 18.6 simulators, and
  no XcodeGen. `actions/checkout@v6` and `upload-artifact@v6` run on Node 24; v4 runs on the retired Node 20.
- The display's handling of 0xFF: `stock_display_relay.md` in the research notes, from its disassembly.
- From memory, not looked up: `LabeledContent` (iOS 16), `monospacedDigit`, `scenePhase`, and how AltStore signs.

AltStore: the bundle identifier is `local.super73.rx`, the IPA holds `Payload/Super73.app`, and the project declares no
entitlements. The Bluetooth background mode is an Info.plist key, not an entitlement. The packaging step prints the
keys and fails if one is missing. That AltStore accepts this IPA is expected, not tested.

## 4. Not checkable without a compiler, most likely to fail first

1. Main-actor isolation. `AppModel` is not a main-actor class but is used by views, timers and delegates. In Swift 5
   mode with minimal checking this should give warnings at most. If it errors, look at `AppModel.swift`.
2. SwiftUI type-checking in the larger views ("unable to type-check this expression in reasonable time"):
   `WheelieView.swift` (gauge, bottom bar), `RideView.swift` (tiles).
3. A small type mismatch somewhere in the rewritten files, most likely `WheelieController.swift`.
4. `project.yml` details, such as the scheme's test target or the two JSON resources. Read against the spec, never run.
5. The simulator tests: floating-point results within the tolerances I chose, and the simulator starting in time.

The Swift files were also run through the tree-sitter Swift grammar: no syntax errors. It does not check types.

## 5. Open for the controller

1. The app and the page both rely on the display ignoring 0xFF fields. The earlier note in STATE.md says only full
   packets are proven on the bike. Try Lights and one assist tap before anything else.
2. The app refuses ARM at a median write time of 80 ms or more (design section 4.3). The ride-test sheet passes up to
   about 100 ms. Keep 80 until a real figure is known.
3. The page's own fault and lost-link messages still state "no throttle power" as fact.
4. A push costs two Mac jobs. If minutes run short, make the unit tests run only by hand.
