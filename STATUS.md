# STATUS (resume here)

Native iPhone app for the SUPER73 RX (display build 221122, protocol v1) with controller firmware r341, r345, r346 or r350.
Updated 2026-12-28.

## Now: the redesign, branch `blade`
- Stage 1 is written: the living bike, the opening, the exploded view, the live amps chart, all of build 8's
  controls in their new places (`docs/build8-features.md`), and the three buttons for the park lock and the 20 mph cap.
- Build 8 on `main` stays the version to fall back to. Its Bluetooth, wheelie and protocol files are unchanged here, but for two
  reviewed additions at the end of `BikeLink.swift` and r350 among the accepted versions (`ci/frozen.sh`). Saved rides and settings keep their format.
- README.md describes the app as it is on this branch. The dated sections at the end of this file are history: "tab", "Assist
  buttons" and "Settings > Park lock" there mean build 8's screens.
- Never tried on a phone: the drawing at 120 frames a second, tilt, haptics, real heat, Low Power Mode, GPS, the map and the hold that
  leaves the riding page. Never tried on the bike: everything, the lock codes and the amp limit above all.
- Map stage: the path of a ride is recorded, one riding page has the map, the numbers and the amp limit slider (grey
  without firmware r350), and there are past rides on a map, picked places and directions. A ride that nobody ends is over 24 hours after the
  bike was last ridden. The whole stage was reviewed, and what the review found is fixed (M4).
- Amp limit: the app half is written (README, "Amp limit"). It needs controller firmware r350, which is not in this repository.
- Next: the first try on the phone.

## On the bike, before riding
- [ ] The display leaves a field alone when it gets 0xFF (read from its code, never tried). The lights and the level slide show it
      first; ride-test step 6.2 shows it for the assist.
- [ ] The display reports controller version 341, 345, 346 or 350 to 354 (record FAFA).
- [ ] Battery % and speed match the bike's own screen.
- [ ] Battery amps go up when the bike pulls and are "under 0.3 A" when it stands with the light off (record 0401).
- [ ] Median write time in the mount. The app refuses ARM at 80 ms or more.
- [ ] Part 6 of `r341-ride-tests.txt` on the stand, with the app in place of the page.
- [ ] The lock codes, each one first on the stand.
- [ ] The amp limit, first on the stand: each step is reported by itself within 5 s after it was sent (Diagnostics shows when
      record FAFA came), a higher one only with the throttle closed,
      Full after ARM and STOP and after switching off, and the amps stay about there.

## How to resume
Read README.md. Before a push run `ci/linux_tests.sh`, `ci/frozen.sh`, `ci/frozen_test.sh`, `ci/lock_link.sh`,
`ci/limit_link.sh` and `python3 reference/test_protocol_ref.py`. PREP-REPORT.md has the page-versus-app comparison for the wheelie assist.
After changing `reference/protocol_ref.py` run `python3 reference/gen_vectors.py`. If the page changes, run
`node reference/page_trace.mjs <wheelie-assist.html> <wz_codes.json>` and update the hash in the test. Keep
`Sources/Protocol` and `reference/protocol_ref.py` the same, step by step.

# History

## Up to build 8
- [x] App written: Bluetooth, ride screen, ride log, settings, wheelie assist.
- [x] Wheelie assist brought in line with the shipped r340 page `wheelie-assist.html` (sha256 cb50e826...). The control
      law, level rule, code sender, filter and calibration are ports of the page's code. `reference/page_trace.json`
      holds what the page's own code answers, and the Python and Swift tests replay it.
- [x] ARM, the running assist and STOP never write the assist level. The assist buttons move one level per tap.
- [x] Park-lock help in Settings. Up to build 8 the app never sends the unlock or the 20 mph cap code. The redesign has
      buttons for them (README, "Assist level, park lock and speed cap").
- [x] `tests/reference` renamed to `reference` (macOS sees `Tests` and `tests` as one folder). Info.plist keys live only
      in `project.yml`.
- [x] Workflow: Linux checks first, then the unsigned IPA, then the unit tests in their own job.
- [x] `python3 reference/test_protocol_ref.py`: 27 tests pass.

## 2026-12-22: first CI run
- Repo isimplejai-create/super73-app (private) created by the owner; pushed. The arm64 macOS runner never picked the
  job up (15 min, no minutes used), so the Mac jobs run on `macos-15-intel`.
- Run 51153287962: reference tests pass, the app compiled with no errors on the first build (Xcode 16.4), unsigned IPA
  packaged (362 KB), 27 Swift unit tests pass on the simulator.
- Added the `release` job: each build is published as release "RX Ride build N" with `RX-Ride-build-N.ipa`
  (artifact downloads are blocked from the cloud workspace, and a release gives the owner a plain .ipa link).
- Next: the owner installs with AltStore and reports what the screens, the Bluetooth sign-in and the dashboard do.

## 2026-12-23: moved to controller version 341
- r341 replaces r340, which was never flashed. The wheelie codes and the timing are the same; the bike reports 341.
- The app arms only when the bike reports 341. 340 is refused like any other version.
- The confirmation that the firmware is flashed has to be given again. The other saved settings are kept.
- Assist buttons: no level write within 0.2 s after the last one was over (was 0.1 s from start to start), none while a
  write has no answer, and no +4 within 5 s after the bike has left level 0. The reasons are in the comments on
  `AssistStepper` and `UnansweredWrites`. ARM is refused while a level write has no answer.
- Messages about a lost link, a STOP without an answer and a sensor fault tell the rider to close the throttle. No text
  says as a fact that +4 has no power, or that a write did not arrive when only its answer is missing.
- `reference/page_trace.json` comes from the r341 page (sha256 bb350dca...). `python3 reference/test_protocol_ref.py`: 34
  tests pass.
- CI result for these changes: run 51494196040 (commit 30ee99b) built the IPA and passed all 36 Swift tests. Release
  build-4, `RX-Ride-build-4.ipa`, sha256 85535925ad7c09ace4c58062f80bc6238c3c2a415c8c7ce11d0ec93240c5141a.
- Install only a build whose Swift tests passed. One of them checks that the settings saved by the r340 build, with the
  sign-in key, still load.
- After build 4: Settings > Park lock now says to check the lock at level 0, opening the throttle slowly, and never at
  +4. Build 4 and older still say to open the throttle about half right after the lock gesture. That is at +4, so if the
  lock did not take, the bike has full power. Do not follow that text. `python3 reference/test_protocol_ref.py`: 35 tests
  pass; one of them checks this advice.
- Build 6 supersedes builds 4 and 5. New in it: the lock check is to be made on level ground, because on a hill an
  unlocked bike at level 0 can look locked; the unlock text says that the code ends at +4, with full power, and to go
  down before opening the throttle; the park-lock footer says that a restart nobody asked for is a fault, and to go back
  to r339 if it happens a second time; the last line of the Settings tab shows the build number, which CI takes from the
  run number and compares with the name of the release. `python3 reference/test_protocol_ref.py`: 36 tests pass.
- CI result for build 6: run 51501403395 (commit facea1a) built the IPA and passed all 37 Swift tests. Release build-6,
  `RX-Ride-build-6.ipa`, sha256 4ed7a40287343a3c9eb96939656ae29fe5e6851a28979670132d2c7c96a3c308. Do not install the
  releases build-3 and build-4: their Settings screen describes an unsafe way to check the park lock.
- For the next build: the calibration card on the Wheelie tab now says to keep the bike locked or at level 0 while
  calibrating, and to lift by the stem or the fork, not by the throttle grip. Build 6 does not say it; the r341 ride
  sheet does.

## 2026-12-24: accepts controller version 345 too
- r345 is r341 with a harder +4 (5 % more phase current, quicker throttle, power gone at once when the throttle closes). The wheelie
  codes, steps and timing are r341's, so the app arms on 341 or 345 and on nothing else. 344 (r342d, the diagnostic build) is refused.
- 100 % in the app means the full +4 power of the build on the bike, so on r345 it is about 5 % more than on r341.
- `reference/page_trace.json` comes from the page that ships with r345. `python3 reference/test_protocol_ref.py`: 36 tests pass.
- r345 has not run on a bike.

## 2026-12-25: accepts controller version 346 too
- r346 is r345 with 10 % more motor current than r341 at +4 (r345: 5 %), a sharper +4 throttle and a steadier battery limit. The wheelie
  codes, steps and timing are still r341's, so the app arms on 341, 345 or 346.
- `reference/page_trace.json` comes from the page that ships with r346. r346 has not run on a bike.
