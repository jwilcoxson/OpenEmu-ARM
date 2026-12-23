# Phase 0 macOS baseline

Use a dedicated checkout with the project's build dependencies and a logged-in desktop.
Quit OpenEmu first and leave focus on the test window. Run from the checkout root.

```sh
mkdir -p build
Scripts/build-arm64.sh
Scripts/test-arm64.sh
app=DerivedData/Build/Products/Release/OpenEmu.app
python3 Scripts/Phase0/inventory.py "$app" >build/inventory.json
XCODE_XCCONFIG_FILE="$PWD/Scripts/Phase0/Instrumentation.xcconfig" SKIP_CORES=1 Scripts/build-arm64.sh
/usr/bin/log stream --signpost --level debug --style ndjson --timeout 40 --predicate 'subsystem == "org.openemu.baseline"' >build/events.jsonl &
logger=$!
sleep 1
python3 Scripts/Phase0/window.py "$app"
wait "$logger"
python3 Scripts/Phase0/metrics.py build/events.jsonl
python3 Scripts/Phase0/profiles.py
bash Scripts/Phase0/extension-probe.sh
```

Set TEST_CONTROLLER and TEST_FIRMWARE when measuring hardware. Keep logs and Instruments traces local.
The second build reuses cores and exercises patch reapplication. Rebuild without the xcconfig
before packaging. The instrumented app intentionally fails outside its temporary library.

The runner creates a disposable home, imports a generated NES cartridge, launches Mesen
through the app and helper, quick-saves red, posts local foreground input, observes green,
quick-loads red and closes. It copies the library and states, removes the original home
and requires an existing game on the second pass. No personal library or BIOS is needed.
The filtered screenshot check samples the center and quadrants. Synthetic controls reject
a black frame and a blacked-out left band. A uniform backdrop cannot detect a zoom that
still fills every sample or a compositor failure after screenshot capture.

It runs a copy of the app with its own bundle identifier and XPC broker, both removed afterwards.
Preferences and brokers belong to the user rather than to the home folder, so without this the test
would replace the library path of an installed OpenEmu. It fails if those settings change.

## Reference run

Base ef9397443, clean app checkout with locally cached core products (SKIP_CORES=1).
Release smoke passed with 22 systems and 17 cores. Mac17,14, Apple M5 Max,
macOS 27.2.1 (26B131), Screen Sharing Virtual Display 1512 × 949 at 60 Hz
(3024 × 1898 pixels). No physical controller or firmware tested.

Bundle versions were Gambatte 0.5.1, GenesisPlus 1.7.5.1, SNES9x 1.62.3,
Stella 3.9.3.3, mGBA 0.10.3 and 1.0 for ARMSX2, BeetleSaturn, BeetleVB,
Dolphin, Flycast, Mesen, Mupen64PlusNext, PCSXReARMed, PPSSPP, PicoDrive, Xemu and melonDS.

One recorded run of both profiles, a short fixture and not a budget:

| Measure | Result |
| --- | --- |
| Input to green frame seen by the test (polled every 8 ms) | 86.0 and 66.9 ms |
| Presentation callbacks, 681 intervals | median 16.67 ms, p95 18.34 ms |
| Final GPU command buffer | median 0.088 ms, p95 0.090 ms |
| Audio short reads | 0 |
| Peak memory, app and helper | 165 MB and 153 MB |
| CPU time, app and helper, 7 seconds | 0.9 s and 1.0 s |

Energy was not measured.

## Remaining gates

- Test a disposable prior-release library with its media and saves isolated. This run
  covers a generated library copied from the same version. Repeat with physical controllers,
  BIOS-dependent titles, a physical display and a full source rebuild of the cores.
- In Instruments record Game Performance and Power Profiler on the app and helper
  separately. Use matched power settings, display, core and game. Warm up for 30 seconds,
  then take five 60-second runs. Correlate FixtureInput with the first changed presented
  frame on hardware and verify externally for physical latency. The automated fixture
  is short, so use a longer manual session for energy and sustained frame pacing.
- Proposed review limits pending agreement against matched reference runs are at most
  5% growth in p95 frame interval, CPU, GPU, peak RSS and energy per minute, at most
  one extra refresh interval for input, and no new steady-state audio short reads.
  Require both profile checks to pass. Keep future hardware paths switchable from
  Settings before launch.
- Local ad hoc WidgetKit packaging and signature verification passed. Three unexpired
  team profiles were found, two with iCloud identifiers and none with App Groups.
  No local team Developer ID Application identity was available. Repeat with PROBE_IDENTITY
  set to a Developer ID identity and verify a signed host plus embedded extension through
  the release team's export workflow. Confirm the exact app and extension identifiers,
  shared group, iCloud containers and matching profiles in the developer portal before
  scheduling dependent features. Local checks cannot establish cloud signing availability.
