# Where everything from build 8 went

Every control, label, note and rule of the five screens that the redesign replaced. The old line numbers are those of
commit `ad892d7` (build 8), in `Sources/Views`. The new files are in `Sources/Views/Blade`, unless they are named `AppModel`
(`Sources/App`) or `RideWords` (`Sources/Core`). `WheelieView.swift` and `Components.swift` are not in the list, because they
are byte for byte the same (`ci/frozen.sh`).

## RootView: getting around

| Build 8 | Old line | Now | New line |
| --- | --- | --- | --- |
| Tab "Ride" | `RootView.swift:14` | Place "Bike" on the ruler | `Ruler.swift:19` |
| Tab "Wheelie" | `RootView.swift:17` | Place "Wheelie" on the ruler | `Ruler.swift:18`, `WheelieHost.swift:25` |
| Tab "Rides" | `RootView.swift:20` | Place "Rides" on the ruler | `Ruler.swift:18`, `RidesPlace.swift:5` |
| Tab "Settings" | `RootView.swift:23` | Place "Controller" on the ruler, and "Settings" in it | `Ruler.swift:18`, `ControllerPlace.swift:31` |
| Leaving the wheelie screen stops the assist | `RootView.swift:26-29` | The same call when you leave the wheelie screen | `BladeRoot.swift:85` |
| The app going to the back or coming to the front is passed on | `RootView.swift:30-32` | The same | `BladeRoot.swift:44` |

## RideView: connection

| Build 8 | Old line | Now | New line |
| --- | --- | --- | --- |
| Controls blocked on a display that is not 221122 | `RideView.swift:10-13` | The same test | `BladeRoot.swift:180` |
| Title "SUPER73 RX" | `RideView.swift:28` | Gone. The bike is the title | gone on purpose |
| State of the connection | `RideView.swift:37` | Top line of Bike, and in Diagnostics | `BikePlace.swift:203`, `SettingsPages.swift:212` |
| Colour of the state | `RideView.swift:37` | Gone. The words say it | gone on purpose |
| Name of the remembered display | `RideView.swift:39` | After the state while there is no connection, and in Settings | `BikePlace.swift:178`, `ControllerPlace.swift:94` |
| Note: display build is not 221122, controls are off | `RideView.swift:41-44` | Short after the state, in full above the level control, under the state when tapped, and in Controller | `BikePlace.swift:179`, `BladeRoot.swift:165`, `BikePlace.swift:188`, `ControllerPlace.swift:55` |
| "Choose display" / "Change display" | `RideView.swift:46` | Under the state of the connection. Connected: tap the state first | `BikePlace.swift:265`, `BikePlace.swift:251` |
| Off while the wheelie assist is active | `RideView.swift:48` | The same, with the reason above the level control | `BikePlace.swift:246`, `BladeRoot.swift:163` |
| "Disconnect", when connected | `RideView.swift:50-52` | Tap "Connected" | `BikePlace.swift:252` |
| Off while the wheelie assist is active | `RideView.swift:53` | The same | `BikePlace.swift:246` |
| "Reconnect", when not connected and a display is remembered | `RideView.swift:54-56` | The same, and on the key page after a refused sign-in | `BikePlace.swift:262`, `SettingsPages.swift:90` |

## RideView: readings

| Build 8 | Old line | Now | New line |
| --- | --- | --- | --- |
| GPS speed | `RideView.swift:64` | Beside the front wheel, and on the riding page | `BikePlace.swift:80` |
| Unit of the speed | `RideView.swift:66` | In the caption | `BikePlace.swift:79` |
| Label "GPS speed" | `RideView.swift:69` | The same | `BikePlace.swift:79` |
| Speed from the display, "decode not yet verified on this bike" | `RideView.swift:70-73` | "Display 2.8 mph", with "unverified" under it | `BikePlace.swift:285`, `BikePlace.swift:95` |
| Battery %, "from display (unverified decode)" | `RideView.swift:81-82` | Bike, Battery and the riding page, each time with "unverified" | `BikePlace.swift:57`, `BatteryPlace.swift:26` |
| "not reported yet" | `RideView.swift:82` | "no reading" | `BikePlace.swift:294` |
| Assist level | `RideView.swift:83` | The caliper | `LevelCaliper.swift:94` |
| Lights on or off | `RideView.swift:84` | Under the bike | `BikePlace.swift:62` |
| Ride distance, "GPS" | `RideView.swift:85-86` | Under "End ride", and in Rides while a ride is recorded | `BikePlace.swift:308`, `RidesPlace.swift:66` |
| Energy (estimate), Wh/mi or Wh/km | `RideView.swift:87` | Power | `PowerPlace.swift:57` |
| "needs 2 % drop and 0.5 mi" / "1 % = about 8.5 Wh" | `RideView.swift:88` | Under it | `PowerPlace.swift:154` |
| Range, this mode (estimate) | `RideView.swift:89` | Power | `PowerPlace.swift:146` |
| "from battery % over GPS distance" | `RideView.swift:90` | Under it | `PowerPlace.swift:154` |
| Display range, "the display's own estimate" | `RideView.swift:91-92` | Battery | `BatteryPlace.swift:74`, `BatteryPlace.swift:62` |
| Odometer | `RideView.swift:93-94` | Rides | `RidesPlace.swift:30` |

## RideView: controls

| Build 8 | Old line | Now | New line |
| --- | --- | --- | --- |
| Heading "Assist" | `RideView.swift:100` | The caliper. VoiceOver reads "Assist level" | `LevelCaliper.swift:133` |
| Minus and plus, one level per tap | `RideView.swift:102-106` | One slide, one level, sent on release. +4 has to be held | `LevelCaliper.swift:184`, `BladeRoot.swift:118` |
| The level between them | `RideView.swift:103` | The caliper | `LevelCaliper.swift:94` |
| "Each tap moves one level." | `RideView.swift:108` | Said by VoiceOver. A slide cannot go further than one level | `LevelCaliper.swift:136` |
| What the bike or the app answered to the last step | `RideView.swift:109-111` | Above the caliper until you put it away | `BladeRoot.swift:213` |
| "No drive after switching on? The bike starts locked." | `RideView.swift:112-113` | After "Connected" until the bike has moved, under it with very large text, and when you tap it. "Lock or unlock" opens the page for the lock and the cap | `BikePlace.swift:180`, `BikePlace.swift:187`, `BikePlace.swift:250` |
| Lights switch | `RideView.swift:114-116` | Tap "Lights" | `BikePlace.swift:301` |
| Lights off limits without a connection or on another display | `RideView.swift:117` | The same, and also until the lights have been read once | `BikePlace.swift:300` |
| Plus off at +4, minus off at 0 | `RideView.swift:123` | The caliper ends there | `LevelCaliper.swift:159` |
| Both off while the wheelie assist is active, or on another display | `RideView.swift:124` | The same, with the reason in words | `BladeRoot.swift:162` |
| Dimmed while off | `RideView.swift:136` | The caliper loses its colour | `LevelCaliper.swift:35` |
| Spoken names of the buttons | `RideView.swift:137` | VoiceOver steps the caliper up and down | `LevelCaliper.swift:142` |

## RideView: ride

| Build 8 | Old line | Now | New line |
| --- | --- | --- | --- |
| "Recording a ride" | `RideView.swift:143` | "End ride" on Bike, "Top speed, this ride" in Rides | `BikePlace.swift:307`, `RidesPlace.swift:64` |
| Distance and time so far | `RideView.swift:144-145` | Under "End ride", and in Rides | `BikePlace.swift:308`, `RidesPlace.swift:67` |
| "End ride" | `RideView.swift:146-150` | Bike, and Rides while a ride is recorded | `BikePlace.swift:314`, `RidesPlace.swift:44` |
| "Start ride" | `RideView.swift:151-154` | Bike, and Rides when there is no ride yet | `BikePlace.swift:314`, `RidesPlace.swift:35` |
| Note: location is off | `RideView.swift:155-158` | Where the speed would be and in Settings, both with the way to iOS Settings, and in Rides as long as there is no ride | `BikePlace.swift:289`, `RidesPlace.swift:60`, `ControllerPlace.swift:106` |
| Words for a length of time (`durationText`) | `RideView.swift:164-167` | Moved, unchanged | `RideWords.swift:5` |

## RideLogView

| Build 8 | Old line | Now | New line |
| --- | --- | --- | --- |
| Section "In progress" | `RideLogView.swift:12-14` | First in "All rides", and large on the place itself | `RidesPlace.swift:93`, `RidesPlace.swift:64` |
| Section "Rides", newest first | `RideLogView.swift:15` | "All rides" | `RidesPlace.swift:40` |
| "No rides yet. Start one on the Ride tab." | `RideLogView.swift:16-18` | "No rides yet", with "Start ride" under it | `RidesPlace.swift:59` |
| Swipe to delete | `RideLogView.swift:19-20` | Tap a ride, then "Delete". "Undo" stays for 5 s | `RidePage.swift:215`, `RidesPlace.swift:140` |
| Energy by assist level, 0 to +4, or "not enough data" | `RideLogView.swift:23-30` | "Energy by level" | `RidesPlace.swift:176`, `RidesPlace.swift:178` |
| "Reset energy estimate" | `RideLogView.swift:31` | The same | `RidesPlace.swift:194` |
| Heading "Energy by assist level (estimate)" | `RideLogView.swift:33` | The same | `RidesPlace.swift:174` |
| Note: how the energy is learned, unverified battery | `RideLogView.swift:35` | The same words | `RidesPlace.swift:180` |
| Title "Rides" | `RideLogView.swift:38` | The ruler, and the title over the list | `Ruler.swift:18` |
| "Reset the learned energy numbers?" with "Reset" and "Cancel" | `RideLogView.swift:39-41` | Asked in place, with "Reset" and "Keep" | `RidesPlace.swift:184` |
| Ride: date and time | `RideLogView.swift:58` | The same | `RidesPlace.swift:127` |
| Ride: distance | `RideLogView.swift:60` | The same | `RidesPlace.swift:148` |
| Ride: time | `RideLogView.swift:61` | The same | `RidesPlace.swift:148` |
| Ride: battery used | `RideLogView.swift:62` | The same | `RidesPlace.swift:150` |
| Ride: level used most | `RideLogView.swift:63` | The same | `RidesPlace.swift:150` |
| Ride: battery from and to, and top speed | `RideLogView.swift:66-69` | The same. The top speed also shows when no battery was read | `RidesPlace.swift:154` |

## SettingsView

| Build 8 | Old line | Now | New line |
| --- | --- | --- | --- |
| Speed and distance: mph or km/h | `SettingsView.swift:9-14` | Settings | `ControllerPlace.swift:85` |
| Key field, "Default key (20 bytes of FF)" | `SettingsView.swift:17-20` | Page "Sign-in key", one tap from Controller. The same field, saved the same way with every letter | `SettingsPages.swift:67`, `ControllerPlace.swift:28` |
| Note: 40 hex digits needed, default key used until then | `SettingsView.swift:21-24` | The same words | `SettingsPages.swift:82` |
| Heading "Sign-in key" | `SettingsView.swift:26` | Title of the page | `SettingsPages.swift:65` |
| Note: empty is the factory key, what a wrong key does | `SettingsView.swift:28` | The same words | `SettingsPages.swift:85` |
| Remembered display, or "none" | `SettingsView.swift:35` | Settings | `ControllerPlace.swift:94` |
| "Forget this display", when there is one | `SettingsView.swift:36-37` | Settings | `ControllerPlace.swift:96` |
| Off while the wheelie assist is active | `SettingsView.swift:38` | The same, with the reason | `ControllerPlace.swift:96` |
| "Diagnostics" | `SettingsView.swift:40` | Controller | `ControllerPlace.swift:32` |
| Location permission: allowed, denied, restricted, not asked yet | `SettingsView.swift:44` | Settings, the same words | `ControllerPlace.swift:129` |
| "Allow location", when it was never asked | `SettingsView.swift:45-47` | The same | `ControllerPlace.swift:107` |
| Build number, last line | `SettingsView.swift:50-53` | Last line of Settings | `ControllerPlace.swift:118` |
| Title "Settings" | `SettingsView.swift:55` | Title over the list | `ControllerPlace.swift:82` |
| Limit angle, 6 to 34 degrees in steps of 2 | `SettingsView.swift:72-74` | Page "Wheelie settings" | `SettingsPages.swift:113` |
| Max power: 50, 62, 75, 88 or 100 % | `SettingsView.swift:75-79` | The same | `SettingsPages.swift:123` |
| "First-ride settings (10°, 50 %)" | `SettingsView.swift:80` | The same | `SettingsPages.swift:129` |
| Switch: r341, r345 or r346 is flashed (now also r350) | `SettingsView.swift:81` | The same | `SettingsPages.swift:135` |
| Switch: allow ARM when the version cannot be read | `SettingsView.swift:82` | The same | `SettingsPages.swift:139` |
| Off without a connection | `SettingsView.swift:83` | The same, with the reason | `SettingsPages.swift:141` |
| Heading "Wheelie assist" | `SettingsView.swift:85` | Title "Wheelie settings" | `SettingsPages.swift:110` |
| Note about the last switch | `SettingsView.swift:87` | The same words | `SettingsPages.swift:147` |
| All of it off while the wheelie assist is active | `SettingsView.swift:89` | The same, with the reason | `SettingsPages.swift:145` |
| Park lock: starts locked | `SettingsView.swift:94` | Page "Lock and speed cap", under the buttons, the same words | `SettingsPages.swift:166` |
| Park lock: unlock code | `SettingsView.swift:95` | The same words | `SettingsPages.swift:167` |
| Park lock: how to lock | `SettingsView.swift:96` | The same words | `SettingsPages.swift:168` |
| Park lock: how to check | `SettingsView.swift:97` | The same words | `SettingsPages.swift:169` |
| Park lock: 20 mph cap | `SettingsView.swift:98` | The same words | `SettingsPages.swift:170` |
| Heading "Park lock" | `SettingsView.swift:100` | Title of the page | `SettingsPages.swift:176` |
| Park lock: the app never sends codes, not a brake, unexpected restart | `SettingsView.swift:102` | The same words, but for the first sentence: the app sends the codes only when a button is held | `SettingsPages.swift:172` |

## SettingsView: DiagnosticsView

| Build 8 | Old line | Now | New line |
| --- | --- | --- | --- |
| Heading "Link" | `SettingsView.swift:113` | Gone. The page begins with what was under it | gone on purpose |
| State of the link | `SettingsView.swift:114` | Page "Diagnostics" | `SettingsPages.swift:212` |
| Display build, or "not read" | `SettingsView.swift:115` | The same, and on Controller | `SettingsPages.swift:213`, `ControllerPlace.swift:50` |
| Write ack, median | `SettingsView.swift:116` | The same | `SettingsPages.swift:214` |
| Write ack, last | `SettingsView.swift:117` | The same | `SettingsPages.swift:216` |
| Controller version, raw | `SettingsView.swift:118` | The same. Controller shows it as a number | `SettingsPages.swift:218`, `ControllerPlace.swift:37` |
| Records seen: number, kind, time and bytes | `SettingsView.swift:121-131` | The same | `SettingsPages.swift:222` |
| Heading "Records seen" | `SettingsView.swift:133` | The same | `SettingsPages.swift:221` |
| Note: which records are documented, which still need checking | `SettingsView.swift:135` | The same words | `SettingsPages.swift:228` |
| Log, last 60 lines | `SettingsView.swift:137-141` | The same | `SettingsPages.swift:232` |
| Title "Diagnostics" | `SettingsView.swift:143` | Title of the page | `SettingsPages.swift:210` |

## DevicePickerView

| Build 8 | Old line | Now | New line |
| --- | --- | --- | --- |
| Only displays, unless you want all | `DevicePickerView.swift:8-10` | The same | `ConnectSheet.swift:16` |
| Switch "Show all named devices" | `DevicePickerView.swift:16` | The same | `ConnectSheet.swift:24` |
| Note: bike on, SUPER73 app closed, how displays are recognised | `DevicePickerView.swift:18` | The same words | `ConnectSheet.swift:22` |
| Heading "Nearby" | `DevicePickerView.swift:20` | The same | `ConnectSheet.swift:27` |
| "Searching..." with a turning wheel | `DevicePickerView.swift:21-26` | "Searching...", and after 20 s that nothing was found. No wheel | `ConnectSheet.swift:68` |
| Device: tap to choose it and close | `DevicePickerView.swift:28-30` | The same | `ConnectSheet.swift:32` |
| Device: name | `DevicePickerView.swift:34` | The same | `ConnectSheet.swift:37` |
| Device: "Display" and its serial number | `DevicePickerView.swift:35-37` | The same | `ConnectSheet.swift:41` |
| Device: signal strength in dBm | `DevicePickerView.swift:40` | The same | `ConnectSheet.swift:39` |
| Title "Choose display" | `DevicePickerView.swift:46` | The same | `ConnectSheet.swift:21` |
| "Close" | `DevicePickerView.swift:49` | "Back" | `SettingsPages.swift:14` |
| "Search again" | `DevicePickerView.swift:50` | The same | `ConnectSheet.swift:50` |
| Searches when it opens | `DevicePickerView.swift:52` | The same | `ConnectSheet.swift:56` |
| Stops searching when it closes | `DevicePickerView.swift:53` | The same | `ConnectSheet.swift:57` |

## What is gone on purpose

- The four tabs and the navigation titles: the ruler names the places, and each place names itself.
- The coloured dot before the state of the connection. The words said the same, and Blade has one colour, the level's.
- The heading "Link" in Diagnostics: its five lines are the first on the page, right under the title.
- The plus and minus buttons: the caliper does what they did, one level at a time, through the same `stepAssist`.
- The turning wheel beside "Searching...": the page says that it is searching, and after 20 s that it has stopped.
- "Choose display" and "Reconnect" while Bluetooth is off, not allowed or not there: neither could do anything. The line says what to do.
- The last battery percentage after the connection has ended. It was not a reading any more. The ride log still uses it.
