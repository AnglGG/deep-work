# Opt-in visible latency diagnostic

The normal `swift-desktop` group remains hidden. This separate probe requires
explicit authorization for a temporary visible window. It uses an ad-hoc isolated
bundle, synthetic state, fake Calendar/audio services, a nonactivating panel,
local AppKit events and a 45-second process watchdog. It never opens the installed
app. Screen capture checks existing access and captures only its own window ID;
it never requests permission. Every exit closes its panel.

From the repository root, after authorization:

```sh
python3 verification/swift-modules/DesktopComposition/diagnostics/run.py \
  --allow-visible build/latency/new-unique-run
```

Use a new output path to preserve evidence. `--no-window-captures` records temporal
samples only. Build and measurements run sequentially; do not run builds/tests in
parallel with the measurement. `diagnostic.json` asserts no app activation, no key
window and zero visible windows at exit. JSON files include action intervals,
CADisplayLink callbacks and Core Animation presentation positions. They do not
count GPU frames presented. PNG capture occurs outside the timing interval.

The hidden regression remains part of the ordinary group. Its already-built
`DesktopCompositionChecks <output> --latency-only` entry exercises local button
tracking, real persistence/composition, 100/1000 records and lifecycle/Undo, with
separate action/layout/raster timings. The one-second watchdog catches the
reproduced multi-second freeze; it is not a 60 fps or usability claim.

`--calendar-workload` selects the real public Calendar adapter with an in-memory
backend, 1,000 synthetic sessions, 40 events and 20 plans. It measures mode buttons,
duration and a dial drag that must persist a changed value, then exercises History,
Calendar, Agenda and Music. The hidden equivalent runs in `swift-desktop` and
asserts input through layout below 250 ms. Neither path accesses EventKit stores.
The installed-instance sample and user video remain separate evidence; these
fixtures do not certify the installed user's final experience.
