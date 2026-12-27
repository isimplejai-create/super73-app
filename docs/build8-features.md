# Where everything from build 8 went

Every control, label, note and rule of the five screens that the redesign replaced. The old line numbers are those of
commit `ad892d7` (build 8), in `Sources/Views`. The new files are in `Sources/Views/Blade`, unless they are named `AppModel`
(`Sources/App`) or `RideWords` (`Sources/Core`). `WheelieView.swift` and `Components.swift` are not in the list, because they
are byte for byte the same (`ci/frozen.sh`).

Written before anything was deleted. The new line numbers follow when the screens are finished.

## RootView: getting around

| Build 8 | Old line | Now | New line |
| --- | --- | --- | --- |
| Tab "Ride" | `RootView.swift:14` | Place "Bike" on the ruler | `Ruler.swift` |
| Tab "Wheelie" | `RootView.swift:17` | Place "Wheelie" on the ruler | `Ruler.swift`, `WheelieHost.swift` |
| Tab "Rides" | `RootView.swift:20` | Place "Rides" on the ruler | `Ruler.swift`, `RidesPlace.swift` |
| Tab "Settings" | `RootView.swift:23` | Place "Controller" on the ruler, and "Settings" in it | `Ruler.swift`, `ControllerPlace.swift` |
| Leaving the wheelie screen stops the assist | `RootView.swift:26-29` | The same call when you leave the wheelie screen | `BladeRoot.swift` |
| The app going to the back or coming to the front is passed on | `RootView.swift:30-32` | The same | `BladeRoot.swift` |

## RideView: connection

| Build 8 | Old line | Now | New line |
| --- | --- | --- | --- |
| Controls blocked on a display that is not 221122 | `RideView.swift:10-13` | The same test | `BladeRoot.swift` |
| Title "SUPER73 RX" | `RideView.swift:28` | Gone. The bike is the title | gone on purpose |
| State of the connection | `RideView.swift:37` | Top line of Bike, and in Diagnostics | `BikePlace.swift`, `SettingsPages.swift` |
| Colour of the state | `RideView.swift:37` | Gone. The words say it | gone on purpose |
| Name of the remembered display | `RideView.swift:39` | After the state while there is no connection, and in Settings | `BikePlace.swift`, `ControllerPlace.swift` |
| Note: display build is not 221122, controls are off | `RideView.swift:41-44` | Short after the state, in full above the level control, under the state when tapped, and in Controller | `BikePlace.swift`, `BladeRoot.swift`, `ControllerPlace.swift` |
| "Choose display" / "Change display" | `RideView.swift:46` | Under the state of the connection. Connected: tap the state first | `BikePlace.swift` |
| Off while the wheelie assist is active | `RideView.swift:48` | The same, with the reason above the level control | `BikePlace.swift`, `BladeRoot.swift` |
| "Disconnect", when connected | `RideView.swift:50-52` | Tap "Connected" | `BikePlace.swift` |
| Off while the wheelie assist is active | `RideView.swift:53` | The same | `BikePlace.swift` |
| "Reconnect", when not connected and a display is remembered | `RideView.swift:54-56` | The same, and on the key page after a refused sign-in | `BikePlace.swift`, `SettingsPages.swift` |

## RideView: readings

| Build 8 | Old line | Now | New line |
| --- | --- | --- | --- |
| GPS speed | `RideView.swift:64` | Beside the front wheel, and on the riding screen | `BikePlace.swift` |
| Unit of the speed | `RideView.swift:66` | In the caption | `BikePlace.swift` |
| Label "GPS speed" | `RideView.swift:69` | The same | `BikePlace.swift` |
| Speed from the display, "decode not yet verified on this bike" | `RideView.swift:70-73` | "Display 2.8 mph", with "unverified" under it | `BikePlace.swift` |
| Battery %, "from display (unverified decode)" | `RideView.swift:81-82` | Bike, Battery and the riding screen, each time with "unverified" | `BikePlace.swift`, `BatteryPlace.swift` |
| "not reported yet" | `RideView.swift:82` | "no reading" | `BikePlace.swift` |
| Assist level | `RideView.swift:83` | The caliper | `LevelCaliper.swift` |
| Lights on or off | `RideView.swift:84` | Under the bike | `BikePlace.swift` |
| Ride distance, "GPS" | `RideView.swift:85-86` | Under "End ride", and in Rides while a ride is recorded | `BikePlace.swift`, `RidesPlace.swift` |
| Energy (estimate), Wh/mi or Wh/km | `RideView.swift:87` | Power | `PowerPlace.swift` |
| "needs 2 % drop and 0.5 mi" / "1 % = about 8.5 Wh" | `RideView.swift:88` | Under it | `PowerPlace.swift` |
| Range, this mode (estimate) | `RideView.swift:89` | Power | `PowerPlace.swift` |
| "from battery % over GPS distance" | `RideView.swift:90` | Under it | `PowerPlace.swift` |
| Display range, "the display's own estimate" | `RideView.swift:91-92` | Battery | `BatteryPlace.swift` |
| Odometer | `RideView.swift:93-94` | Rides | `RidesPlace.swift` |

## RideView: controls

| Build 8 | Old line | Now | New line |
| --- | --- | --- | --- |
| Heading "Assist" | `RideView.swift:100` | The caliper. VoiceOver reads "Assist level" | `LevelCaliper.swift` |
| Minus and plus, one level per tap | `RideView.swift:102-106` | One slide, one level, sent on release. +4 has to be held | `LevelCaliper.swift`, `BladeRoot.swift` |
| The level between them | `RideView.swift:103` | The caliper | `LevelCaliper.swift` |
| "Each tap moves one level." | `RideView.swift:108` | Said by VoiceOver. A slide cannot go further than one level | `LevelCaliper.swift` |
| What the bike or the app answered to the last step | `RideView.swift:109-111` | Above the caliper until you put it away | `BladeRoot.swift` |
| "No drive after switching on? The bike starts locked." | `RideView.swift:112-113` | After "Connected" until the bike has moved, and when you tap it. "How to unlock" opens the park lock page | `BikePlace.swift` |
| Lights switch | `RideView.swift:114-116` | Tap "Lights" | `BikePlace.swift` |
| Lights off limits without a connection or on another display | `RideView.swift:117` | The same, and also until the lights have been read once | `BikePlace.swift` |
| Plus off at +4, minus off at 0 | `RideView.swift:123` | The caliper ends there | `LevelCaliper.swift` |
| Both off while the wheelie assist is active, or on another display | `RideView.swift:124` | The same, with the reason in words | `BladeRoot.swift` |
| Dimmed while off | `RideView.swift:136` | The caliper loses its colour | `LevelCaliper.swift` |
| Spoken names of the buttons | `RideView.swift:137` | VoiceOver steps the caliper up and down | `LevelCaliper.swift` |

## RideView: ride

| Build 8 | Old line | Now | New line |
| --- | --- | --- | --- |
| "Recording a ride" | `RideView.swift:143` | "End ride" on Bike, "Top speed, this ride" in Rides | `BikePlace.swift`, `RidesPlace.swift` |
| Distance and time so far | `RideView.swift:144-145` | Under "End ride", and in Rides | `BikePlace.swift`, `RidesPlace.swift` |
| "End ride" | `RideView.swift:146-150` | Bike, and Rides while a ride is recorded | `BikePlace.swift`, `RidesPlace.swift` |
| "Start ride" | `RideView.swift:151-154` | Bike, and Rides when there is no ride yet | `BikePlace.swift`, `RidesPlace.swift` |
| Note: location is off | `RideView.swift:155-158` | Where the speed would be, and in Rides and Settings. A tap opens iOS Settings | `BikePlace.swift`, `RidesPlace.swift`, `ControllerPlace.swift` |
| Words for a length of time (`durationText`) | `RideView.swift:164-167` | Moved, unchanged | `RideWords.swift` |

## RideLogView

| Build 8 | Old line | Now | New line |
| --- | --- | --- | --- |
| Section "In progress" | `RideLogView.swift:12-14` | First in "All rides", and large on the place itself | `RidesPlace.swift` |
| Section "Rides", newest first | `RideLogView.swift:15` | "All rides" | `RidesPlace.swift` |
| "No rides yet. Start one on the Ride tab." | `RideLogView.swift:16-18` | "No rides yet", with "Start ride" under it | `RidesPlace.swift` |
| Swipe to delete | `RideLogView.swift:19-20` | Tap a ride, then "Delete". "Undo" stays for 5 s | `RidesPlace.swift` |
| Energy by assist level, 0 to +4, or "not enough data" | `RideLogView.swift:23-30` | "Energy by level" | `RidesPlace.swift` |
| "Reset energy estimate" | `RideLogView.swift:31` | The same | `RidesPlace.swift` |
| Heading "Energy by assist level (estimate)" | `RideLogView.swift:33` | The same | `RidesPlace.swift` |
| Note: how the energy is learned, unverified battery | `RideLogView.swift:35` | The same words | `RidesPlace.swift` |
| Title "Rides" | `RideLogView.swift:38` | The ruler, and the title over the list | `Ruler.swift` |
| "Reset the learned energy numbers?" with "Reset" and "Cancel" | `RideLogView.swift:39-41` | Asked in place, with "Reset" and "Keep" | `RidesPlace.swift` |
| Ride: date and time | `RideLogView.swift:58` | The same | `RidesPlace.swift` |
| Ride: distance | `RideLogView.swift:60` | The same | `RidesPlace.swift` |
| Ride: time | `RideLogView.swift:61` | The same | `RidesPlace.swift` |
| Ride: battery used | `RideLogView.swift:62` | The same | `RidesPlace.swift` |
| Ride: level used most | `RideLogView.swift:63` | The same | `RidesPlace.swift` |
| Ride: battery from and to, and top speed | `RideLogView.swift:66-69` | The same. The top speed also shows when no battery was read | `RidesPlace.swift` |

## SettingsView

| Build 8 | Old line | Now | New line |
| --- | --- | --- | --- |
| Speed and distance: mph or km/h | `SettingsView.swift:9-14` | Settings | `ControllerPlace.swift` |
| Key field, "Default key (20 bytes of FF)" | `SettingsView.swift:17-20` | Page "Sign-in key", one tap from Controller. The same field, saved the same way with every letter | `SettingsPages.swift`, `ControllerPlace.swift` |
| Note: 40 hex digits needed, default key used until then | `SettingsView.swift:21-24` | The same words | `SettingsPages.swift` |
| Heading "Sign-in key" | `SettingsView.swift:26` | Title of the page | `SettingsPages.swift` |
| Note: empty is the factory key, what a wrong key does | `SettingsView.swift:28` | The same words | `SettingsPages.swift` |
| Remembered display, or "none" | `SettingsView.swift:35` | Settings | `ControllerPlace.swift` |
| "Forget this display", when there is one | `SettingsView.swift:36-37` | Settings | `ControllerPlace.swift` |
| Off while the wheelie assist is active | `SettingsView.swift:38` | The same, with the reason | `ControllerPlace.swift` |
| "Diagnostics" | `SettingsView.swift:40` | Controller | `ControllerPlace.swift` |
| Location permission: allowed, denied, restricted, not asked yet | `SettingsView.swift:44` | Settings, the same words | `ControllerPlace.swift` |
| "Allow location", when it was never asked | `SettingsView.swift:45-47` | The same | `ControllerPlace.swift` |
| Build number, last line | `SettingsView.swift:50-53` | Last line of Settings | `ControllerPlace.swift` |
| Title "Settings" | `SettingsView.swift:55` | Title over the list | `ControllerPlace.swift` |
| Limit angle, 6 to 34 degrees in steps of 2 | `SettingsView.swift:72-74` | Page "Wheelie settings" | `SettingsPages.swift` |
| Max power: 50, 62, 75, 88 or 100 % | `SettingsView.swift:75-79` | The same | `SettingsPages.swift` |
| "First-ride settings (10°, 50 %)" | `SettingsView.swift:80` | The same | `SettingsPages.swift` |
| Switch: r341, r345 or r346 is flashed | `SettingsView.swift:81` | The same | `SettingsPages.swift` |
| Switch: allow ARM when the version cannot be read | `SettingsView.swift:82` | The same | `SettingsPages.swift` |
| Off without a connection | `SettingsView.swift:83` | The same, with the reason | `SettingsPages.swift` |
| Heading "Wheelie assist" | `SettingsView.swift:85` | Title "Wheelie settings" | `SettingsPages.swift` |
| Note about the last switch | `SettingsView.swift:87` | The same words | `SettingsPages.swift` |
| All of it off while the wheelie assist is active | `SettingsView.swift:89` | The same, with the reason | `SettingsPages.swift` |
| Park lock: starts locked | `SettingsView.swift:94` | Page "Park lock", the same words | `SettingsPages.swift` |
| Park lock: unlock code | `SettingsView.swift:95` | The same words | `SettingsPages.swift` |
| Park lock: how to lock | `SettingsView.swift:96` | The same words | `SettingsPages.swift` |
| Park lock: how to check | `SettingsView.swift:97` | The same words | `SettingsPages.swift` |
| Park lock: 20 mph cap | `SettingsView.swift:98` | The same words | `SettingsPages.swift` |
| Heading "Park lock" | `SettingsView.swift:100` | Title of the page | `SettingsPages.swift` |
| Park lock: the app never sends codes, not a brake, unexpected restart | `SettingsView.swift:102` | The same words | `SettingsPages.swift` |

## SettingsView: DiagnosticsView

| Build 8 | Old line | Now | New line |
| --- | --- | --- | --- |
| State of the link | `SettingsView.swift:114` | Page "Diagnostics" | `SettingsPages.swift` |
| Display build, or "not read" | `SettingsView.swift:115` | The same, and on Controller | `SettingsPages.swift`, `ControllerPlace.swift` |
| Write ack, median | `SettingsView.swift:116` | The same | `SettingsPages.swift` |
| Write ack, last | `SettingsView.swift:117` | The same | `SettingsPages.swift` |
| Controller version, raw | `SettingsView.swift:118` | The same. Controller shows it as a number | `SettingsPages.swift`, `ControllerPlace.swift` |
| Records seen: number, kind, time and bytes | `SettingsView.swift:121-131` | The same | `SettingsPages.swift` |
| Heading "Records seen" | `SettingsView.swift:133` | The same | `SettingsPages.swift` |
| Note: which records are documented, which still need checking | `SettingsView.swift:135` | The same words | `SettingsPages.swift` |
| Log, last 60 lines | `SettingsView.swift:137-141` | The same | `SettingsPages.swift` |
| Title "Diagnostics" | `SettingsView.swift:143` | Title of the page | `SettingsPages.swift` |

## DevicePickerView

| Build 8 | Old line | Now | New line |
| --- | --- | --- | --- |
| Only displays, unless you want all | `DevicePickerView.swift:8-10` | The same | `ConnectSheet.swift` |
| Switch "Show all named devices" | `DevicePickerView.swift:16` | The same | `ConnectSheet.swift` |
| Note: bike on, SUPER73 app closed, how displays are recognised | `DevicePickerView.swift:18` | The same words | `ConnectSheet.swift` |
| Heading "Nearby" | `DevicePickerView.swift:20` | The same | `ConnectSheet.swift` |
| "Searching..." with a turning wheel | `DevicePickerView.swift:21-26` | "Searching...", and after 20 s that nothing was found. No wheel | `ConnectSheet.swift` |
| Device: tap to choose it and close | `DevicePickerView.swift:28-30` | The same | `ConnectSheet.swift` |
| Device: name | `DevicePickerView.swift:34` | The same | `ConnectSheet.swift` |
| Device: "Display" and its serial number | `DevicePickerView.swift:35-37` | The same | `ConnectSheet.swift` |
| Device: signal strength in dBm | `DevicePickerView.swift:40` | The same | `ConnectSheet.swift` |
| Title "Choose display" | `DevicePickerView.swift:46` | The same | `ConnectSheet.swift` |
| "Close" | `DevicePickerView.swift:49` | "Back" | `SettingsPages.swift` |
| "Search again" | `DevicePickerView.swift:50` | The same | `ConnectSheet.swift` |
| Searches when it opens | `DevicePickerView.swift:52` | The same | `ConnectSheet.swift` |
| Stops searching when it closes | `DevicePickerView.swift:53` | The same | `ConnectSheet.swift` |

## What is gone on purpose

- The four tabs and the navigation titles: the ruler names the places, and each place names itself.
- The coloured dot before the state of the connection. The words said the same, and Blade has one colour, the level's.
- The plus and minus buttons: the caliper does what they did, one level at a time, through the same `stepAssist`.
- The turning wheel beside "Searching...": the page says that it is searching, and after 20 s that it has stopped.
- "Choose display" and "Reconnect" while Bluetooth is off, not allowed or not there: neither could do anything. The line says what to do.
- The last battery percentage after the connection has ended. It was not a reading any more. The ride log still uses it.
