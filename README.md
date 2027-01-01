# Cadence

A local-first logbook for structured strength training. Two apps sharing one
brain: native iOS (SwiftUI + SwiftData, iOS 17+) and a web PWA.
Single user, local-first. No backend, no accounts, no streaks, no badges,
no quotes.

- **Product site** — [madhakish.github.io/cadence](https://madhakish.github.io/cadence/)
- **Web app** — [madhakish.github.io/cadence/app/](https://madhakish.github.io/cadence/app/)
- **iOS** — TestFlight beta or build it yourself; see
  [the iOS page](https://madhakish.github.io/cadence/ios.html) and
  [docs/TESTFLIGHT.md](docs/TESTFLIGHT.md)

**User documentation** (tutorials, how-to guides, reference) lives in
[docs/](docs/README.md) — start with
[Build your first program](docs/tutorials/first-program.md) or
[pick a pre-programmed style](docs/how-to/start-from-a-style.md).

The opt-in [TFH method](docs/explanation/tfh-method.md) connects bounded
development, maintenance, and practice targets to live programming and coaching
on native and web. Set it up from your existing program's editor.

## What it does

- **Plate math calculator** — the killer feature, one tap from anywhere
  (floating button over every tab). Target in lb *or* kg → per-side loading
  from the gym's actual plate inventory, mixed kg/lb on the same side,
  achieved total shown in both units, warning when off target by > 2 lb.
  Reverse mode: tap in what's on the bar, get the total.
- **Program engine** — three completed progression rotations per mesocycle
  (Volume 5×5 → Load 5×3 → Peak 3×3), followed by a two-exposure Recovery
  bridge (one lower, one upper; main work 2×3), offset-based strength waves,
  double progression, and an explicit coaching switch to rep-first dumbbell
  work when load/peak rotations collapse to the same weight,
  optional primers/top singles, and rotation-first readiness. Each lift keys
  off completed performed work, never the calendar. Rack-aware targets keep
  the theoretical prescription, achieved load, and final performed load
  separate. Programs can constrain automatic selections to free weights and
  bodyweight, and days carry explicit heavy/volume/technique/explosive intent
  so quality days do not silently accumulate coaching volume. Mid-session
  "Dropping load" uses a pre-computed fallback and logs
  why (bar speed / wobble / joint / heat / fatigue / not there).
- **Session logging** — pre-filled warmup ramps (loaded steps for back squats/deadlifts; bar×10 +
  ~40/55/70/85%; two bridging steps for complementary lifts after the day's
  main; main dumbbell ~40/60/80% per hand), add/remove individual
  sets, propagate weight/reps edits across the remaining planned work,
  explicit planned/completed/skipped sets, optional exclusive quality
  (clean/grindy/wobble), independent stopped-early notes, kg or lb entry
  stored canonically in lb, rest timer (5:00 main / 1:30 accessory,
  per-exercise override) with local notification, end-of-session summary
  with volume, top sets, and auto-detected PRs.
- **Body signals** — optional shoulder / hip / knee flags per set, per-site
  timeline, and an optional next-morning knee check-in after running.
- **Body** — private on-device bodyweight chart with optional annotations and
  protein quick-log against a configurable target.
- **Gym tag** — store a photo of the membership keychain barcode per gym;
  shows full-screen at max brightness so the phone is the second tag the
  gym's software can't issue.
- **Settings & export** — units display, multiple gyms with per-gym plate
  inventories, per-lift increments, rest defaults, optional HealthKit (write
  workouts and body measurements, compare against Health, and read measured
  ruck steps, each opted in separately), full JSON + CSV export.

Fresh installs contain a searchable, categorized library of 141 generic
strength, accessory, bodyweight, Olympic, and conditioning exercises plus a
default gym. Existing installs receive missing generic definitions without
overwriting their edits. The exercise picker keeps search visible and matches
common conditioning terms like treadmill, rucking and StairMaster. See
[Add a timed warm-up](docs/how-to/run-a-training-day.md#add-a-timed-warm-up).

No workout history, body metrics, health signals, program state, or personal
starting weights ship in the repository. Program-style templates are optional
starting points and remain editable before the first session.

## Layout

```
.
├── project.yml              # XcodeGen spec → Cadence.xcodeproj
├── CadenceCore/             # Pure-Swift package: all testable logic
│   ├── Sources/CadenceCore/
│   │   ├── Units.swift          # lb↔kg, canonical-lb storage, formatting
│   │   ├── Plates.swift         # plate/bar/loadout types, standard sets
│   │   ├── PlateMath.swift      # mixed-unit solver + reverse mode
│   │   ├── ProgramEngine.swift  # cycle phases, suggestions, autoreg drop
│   │   ├── WarmupRamp.swift     # bar×10 + 40/55/70/85% ramp
│   │   └── PRDetection.swift    # heaviest set / volume PR / first scheme
│   └── Tests/CadenceCoreTests/  # Unit tests for training and load calculations
├── Cadence/                 # App target (SwiftUI + SwiftData)
│   ├── CadenceApp.swift
│   ├── Models/              # @Model classes (canonical lb everywhere)
│   ├── Seed/                # generic exercise seed + program style templates
│   ├── Services/            # notifications, rest timer, completion/PRs,
│   │                        # export, optional HealthKit (write + compare)
│   └── Views/               # dark, big targets, terse copy
├── web/                     # Everything GitHub Pages serves (no build step)
│   ├── index.html           # Product site: overview, guide, iOS/beta, privacy
│   ├── site/site.css        # Site styling (the app's Memento tokens)
│   ├── sw.js                # Retirement worker for the app's former root scope
│   ├── app/                 # The PWA itself, served at /cadence/app/
│   │   ├── js/core.js       # Mirrors CadenceCore 1:1
│   │   ├── js/db.js         # IndexedDB + backup contract
│   │   └── sw.js            # Offline app shell
│   ├── tests/               # Parity, migration, smoke, and site-structure suites
│   └── tools/               # Fixture generators
└── docs/                    # User documentation (Diátaxis) + TestFlight guide
```

## Build

Requires a Mac with Xcode 15+.

```bash
brew install xcodegen
xcodegen generate
open Cadence.xcodeproj
```

`make test-equipment` checks shared bar geometry, the plate fixture and the
native and web photograph inventories with Node alone. It runs in preflight.
See [test costs and coverage](docs/TEST-FEEDBACK.md) for the simulator checks.

`make test` runs everything CI runs before the app builds (repository and
signing contracts, CadenceCore, web); `make help` lists the native and signing
targets, and `make hooks` installs pre-commit and pre-push hooks.

Run tests (plate math, progression, PR detection, warmup ramp, units):

```bash
cd CadenceCore && swift test
# or run the CadenceCore test plan inside Xcode (⌘U)
```

Web tests (the parity + smoke suites that keep `web/app/js/core.js` in
lockstep with CadenceCore):

```bash
cd web && npm ci && npm test
```

Required browser acceptance (real IndexedDB and offline/update/restore flows):

```bash
cd web
npx --no-install playwright install chromium webkit
npm run test:browser
```

See [CI acceptance evidence](docs/CI-ACCEPTANCE.md) for required journeys,
failure artifacts, and the remaining feature coverage plan.

Notes:
- CI always runs core/web checks on GitHub-hosted macOS, runs parallel native builds only
  when needed, and reserves full shipped-store migration reconstruction for
  persistence changes. Semantic-release cuts versioned releases with
  installable artifacts; see the [engineering guide](docs/AGENT-GUIDE.md) for
  safety contracts and [TestFlight guide](docs/TESTFLIGHT.md) for distribution
  and recovery.
- HealthKit has three independent app opt-ins, all off by default: writing
  workouts, bodyweight and body fat; reading Health comparisons; and reading
  measured steps for timed ruck bank summaries. Reading never overwrites a
  log — it shows both numbers and you choose. No step writes or Health
  readings in backups.
- All weights are stored in lb (`Double`). kg exists only at entry/display.

In the [plate calculator](docs/how-to/plate-calculator.md) or an active
barbell set, open the loaded bar to inspect it. Switch between the assembled
bar and an exploded view that shows each plate’s weight and position on
the sleeve. See [renderer implementation and verification](docs/design-pass/BARBELL-INSPECTION.md).

## Contributing

Bug reports and feature ideas are welcome — see
[CONTRIBUTING.md](CONTRIBUTING.md) for what makes a useful one, and
[CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md). Security issues go through
[private reporting](https://github.com/madhakish/cadence/security/advisories/new),
not the public tracker.

Outside pull requests are not accepted; the license grants no right to publish
derivative works. A good report is worth more here than a patch.

Anyone working inside the repository — including coding agents — should start
with [AGENTS.md](AGENTS.md), the canonical guide to the migration protocol, the
native/web parity contract, and the definition of done.

## License

Copyright (c) 2026 madhakish. All rights reserved — see [LICENSE](LICENSE).
The source is published for reference and review; it is **not** open source.
You may read it and build it for your own personal use. You may not
redistribute it or publish a derivative work.

Cadence is a training logbook, not a medical device and not a coach.

## iPhone Developer Mode

In a Debug build, open **Settings → Developer Mode** to start an in-memory
trace. For a private Release build, add `CADENCE_DIAGNOSTICS` to the app
target’s Active Compilation Conditions in your build invocation. The default
Release and TestFlight configuration stays unchanged. See
[Record a problem](docs/how-to/record-diagnostics.md) for coverage and privacy.

Run `swift test --filter DiagnosticTraceTests` in `CadenceCore`. With Xcode,
generate the project and run
`VisualProofUITests/test28DeveloperModeCapturesCalculatorIssueAndClears`
in the `CadenceVisualProof` scheme against its synthetic store.

## Focused developer workflows

The repository includes two task-specific guides, loaded only when relevant:

- [Native visual proof](.agents/skills/cadence-native-proof/SKILL.md) separates
  exact load math, geometry and inspected simulator/device pixels. Its offline
  capture inventory hashes selected PNGs; it does not certify visual quality.
- [Native/web parity and Health outcomes](.agents/skills/cadence-parity-health/SKILL.md)
  distinguishes shared rules from iOS-only Health edges and local session saves
  from optional export results.

Run the capture-helper regression tests without Xcode or dependencies:

```sh
python3 -B -m unittest discover -s .agents/skills/cadence-native-proof/scripts -p 'test_*.py' -v
```

Use the [documentation index](docs/README.md) for product behavior and
[AGENTS.md](AGENTS.md) for the required checks. Historical mockups, browser
captures and prior-commit native captures do not establish acceptance of a new
native build. Keep generated evidence in temporary storage or CI artifacts.
