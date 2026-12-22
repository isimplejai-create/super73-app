# STATUS (resume here)

Started 2026-12-19. Native iPhone app for the SUPER73 RX (display build 221122, protocol v1), r340 wheelie assist.
Nothing pushed; no repo created (owner's OK needed first).

## Done
- [x] Read sources: ble_protocol.md, bike_protocol.dart, flutter_blue_bike_transport.dart, control-test.html,
      wheelie-assist.html, wheelie_design.md (r340 sections 4.x), r340 STATE.md
- [x] Telemetry finding: v1 records = controller CAN ID + its data bytes at packet offset 2+i (0202/0203 doc samples
      match the CAN builders in scratchpad r340map/v339.lst). Speed (0201) and battery (0200) are INFERRED, labelled
      unverified in the UI.
- [x] Python reference + vectors (reference): 26 tests pass. With SIM_DIR=<scratchpad>/wheelie340 the
      ControlLaw/CodeEncoder/PitchFilter match wheelie_sim.Page340 exactly (app deviations top_snap/fast_fall off).
- [x] Swift Protocol (Sources/Protocol) + XCTests (Tests/) reading the same vectors.json
- [x] BLE (Sources/BLE/BikeLink.swift), Motion (Sources/Motion/WheelieController.swift), AppModel, Views, App entry
- [x] project.yml (XcodeGen), Config/Info.plist, .github/workflows/build.yml, README.md
- [x] Compile-review pass by reading (no toolchain here)

## Left / next
- [ ] First CI run on GitHub (needs owner's OK to create a repo and push). Fix whatever the compiler reports.
- [ ] On the bike: check battery % and speed decode against the display; check FAFA reports 340 on r340.
- [ ] Stand tests from wheelie_design.md 5.3 (skip brake steps: no brake sensors).

## How to resume
Read README.md (verified vs not, open questions). Python: `python3 reference/test_protocol_ref.py`
(regenerate vectors with `python3 reference/gen_vectors.py` after changing protocol_ref.py; keep the Swift
twin in Sources/Protocol identical in operation order).
