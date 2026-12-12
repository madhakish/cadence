# Cadence detailed engineering guide

The root [AGENTS.md](../AGENTS.md) defines which sections must be read before
work. These procedures remain binding for their task areas. Paths in prose and
commands are repository-root relative. Maintain each detailed rule here once.

## Project in one minute

Cadence is a private, local-first strength-training logbook with two clients:

- A native iOS 17+ app built with SwiftUI, SwiftData, ActivityKit, WidgetKit,
  App Intents, notifications, and optional HealthKit integration.
- A static web PWA built with vanilla JavaScript and IndexedDB. It has no
  production build step and is deployed through GitHub Pages.

There is no backend or account system. User training data is irreplaceable and
must survive every update. The owner is the primary user, so optimize for a
fast, trustworthy training workflow rather than speculative abstraction.

`CadenceCore` is the pure, deterministic domain layer. Equivalent behavior is
mirrored in `web/app/js/core.js`; the Swift and JavaScript suites enforce parity.
Platform APIs and persistence remain at the edges.

## Non-negotiable rules

1. Never delete, reset, or silently replace a user's persistent store to make
   a launch or migration problem disappear.
2. Never edit a persistence schema that has shipped. Add a new version and an
   explicit, tested upgrade path.
3. A breaking persisted-schema change is a semantic-versioning breaking
   change, even when the forward migration is automatic. Mark it with `!` or a
   `BREAKING CHANGE:` footer so semantic-release produces a major version.
4. A schema-changing PR is incomplete without an on-disk old-to-new migration
   test using the production schema and migration plan.
5. Put deterministic training math in `CadenceCore`, add Swift tests, mirror it
   in `web/app/js/core.js`, and add equivalent JavaScript assertions.
6. Store weights canonically in pounds as `Double`. Convert kilograms only at
   input and display boundaries.
7. Never commit personal workouts, body metrics, health signals, gym barcodes,
   membership identifiers, backups, credentials, signing material, or tokens.
8. Generate `Cadence.xcodeproj` from `project.yml`; never edit or commit the
   generated project.

## Repository map

| Path | Responsibility |
| --- | --- |
| `CadenceCore/Sources/CadenceCore/` | Foundation-only domain logic: programs, progression, warmups, rest, units, plates, load semantics, PRs, set lifecycle, backup contract |
| `CadenceCore/Tests/CadenceCoreTests/` | Linux- and Darwin-compatible domain tests and compile-regression fixtures |
| `Cadence/Models/` | Live SwiftData models plus immutable historical schema snapshots |
| `Cadence/Services/` | Import/export, completion, clocks, notifications, HealthKit, and persistence error handling |
| `Cadence/Seed/` | Generic exercise/reference data and program templates; never personal state |
| `Cadence/Views/` | SwiftUI screens and reusable presentation components |
| `Cadence/LiveActivity/` | Shared ActivityKit attributes, controller, and intents compiled into app and widget targets |
| `CadenceWidgets/` | Live Activity and Control Center/widget extension surfaces |
| `CadenceMigrationTests/` | Hostless macOS tests that create and migrate real SwiftData SQLite stores |
| `web/app/js/` | PWA domain mirror, IndexedDB, application orchestration, and views |
| `web/*.html`, `web/site/` | Public product site served at the Pages root; marketing, onboarding, iOS/beta routes, privacy. Links the docs, never restates their rules |
| `web/sw.js` | Retirement worker holding the app's former root scope; must keep unregistering itself, never cache, never redirect, and evict only the legacy `cadence-<build>` shells it owns |
| `web/tests/` | Core parity, runtime smoke tests, site/app-mount structure, and cross-platform fixtures |
| `web/tools/` | Deterministic fixture generators |
| `docs/` | Diátaxis user documentation and data-contract references |
| `project.yml` | XcodeGen source of truth for targets, schemes, settings, entitlements, and Info.plist values |
| `.github/workflows/` | Required CI, Pages deployment, semantic release, and optional TestFlight automation |
| `fastlane/` | Headless signing and TestFlight upload flow |

## Working approach

Before editing:

1. Read the relevant models, service, domain function, tests, and user docs.
2. Check the worktree and preserve unrelated user changes.
3. Identify whether the change affects SwiftData, IndexedDB, the portable
   backup contract, Swift/JavaScript parity, the widget extension, or release
   semantics.
4. For behavior shared by both clients, define the behavior in deterministic
   terms and update both implementations in the same change.

While editing:

- Keep views thin. Compute prescriptions, progression, load semantics, timers,
  classification, and other testable decisions in `CadenceCore`.
- Prefer small, named functions and explicit domain types over view-local
  conditionals and stringly typed rules.
- Preserve stable exercise, program-slot, gym, and session identities. Display
  names are not reliable database keys unless the model explicitly defines
  them that way.
- Mutate exactly one side of a SwiftData inverse relationship. Assigning the
  child inverse and appending the same child to the parent collection can
  persist duplicate references that render as mirrored rows. Startup repair
  may deduplicate existing aliases, but new code must not create them.
- Surface persistence failures through the existing error/recovery paths. Do
  not use `try?` where failure would mean lost training changes.
- Update user documentation when behavior or a data contract changes.

## Persistence, migrations, and semantic versioning

Persistence is a public compatibility contract. Treat an existing user's store
and backup as inputs from a released API version, not as development data that
can be recreated.

### What counts as a schema change

For SwiftData, assume the schema changes when a persisted model changes in any
way, including:

- adding, removing, renaming, or changing the type/default of a property;
- changing optionality, uniqueness, external storage, or transformable data;
- adding or changing a relationship, inverse, ordering expectation, or delete
  rule; or
- changing the set of models registered in the schema.

For the web app, changes to object stores, key paths, indexes, persisted record
shape, required fields, or interpretation of stored values require an IndexedDB
upgrade review. Changes to exported JSON require a backup-schema review too.

### SwiftData release process

The current schema is declared in `Cadence/Models/PersistenceSchema.swift`.
Historical snapshots live in `PersistenceSchemaV*.swift`. V1 and the alternate
schema accidentally written by PR #72 are both supported histories; do not
remove either path.

Before modifying any live `@Model` declaration:

1. Determine the newest schema that has actually shipped from `main`.
2. Freeze its exact model shape and checksum in an immutable versioned schema
   file if it is not already frozen. Once committed in a release, that file is
   append-only history and must never be edited.
3. Introduce a new, monotonically increasing `Schema.Version`. Never reuse a
   version identifier for a different checksum.
4. Add a linear `SchemaMigrationPlan` from every supported shipped checksum to
   the new current schema. SwiftData plans cannot branch inside one plan, so
   retain separate production plans and the `AppBootstrap` fallback when
   historical checksums require separate paths.
5. Use a lightweight migration only when SwiftData can express the conversion
   safely. Use a custom stage when values, relationships, constraints, or
   identities require transformation.
6. Backfill migration-safe literal defaults after the container opens when
   necessary. Backfills must be idempotent, preserve valid existing values,
   repair invalid/duplicate identities, and save errors visibly.
7. Keep the recovery screen non-destructive. A temporary in-memory session is
   an escape hatch, not a replacement for the persistent store.

Never solve a checksum mismatch by mutating an old `VersionedSchema`, pointing
the same version at new models, deleting SQLite files, or instructing the user
to reinstall.

### Required SwiftData migration test

Every SwiftData schema change must extend `CadenceMigrationTests` and CI. The
test must:

1. Create a real on-disk store with each affected released schema/checksum.
2. Insert representative records, including relationships and user-edited
   values relevant to the change.
3. Close that container and open the same URL with the production current
   schema and migration plan used by the app.
4. Assert that records, relationships, adjusted weights/reps, identities,
   settings, and relevant defaults survived correctly.
5. Run any production post-open backfill and assert its invariants and
   idempotence.

An in-memory test, a fresh-store test, model compilation, or a successful app
build does not prove upgrade compatibility. The `CadenceMigrationTests` scheme
must remain in `project.yml` and the macOS CI job.

### IndexedDB upgrades

`web/app/js/db.js` owns `DB_VERSION` and `onupgradeneeded`.

- Bump `DB_VERSION` for an IndexedDB schema or persisted-shape upgrade.
- Migrate old records during the upgrade transaction; seeding fresh defaults
  is not a migration.
- Make transformations deterministic and safe to run once from every supported
  older version.
- Add fake-indexeddb coverage that creates the prior database version, opens it
  with current code, and verifies user data and indexes.
- Coordinate service-worker cache changes when deployed assets or startup
  assumptions change.

### Pages layout and app scope

`web/` is the whole Pages artifact: the public product site at the root and the
PWA mounted at `web/app/`, served at `/cadence/app/`.

- Keep the app self-relative. Its HTML, manifest `start_url`/`scope`, and worker
  registration are all directory-relative so the app can be remounted without
  edits. Never hard-code `/cadence/`.
- Add every new `web/app/js/` module to the `ASSETS` precache list in
  `web/app/sw.js`. An unlisted module deploys green and then fails offline.
- Each worker deletes only caches carrying its own name prefix. Cache Storage is
  per-ORIGIN, so an unfiltered `caches.keys()` sweep reaches every project
  published under the same github.io account. `web/app/sw.js` owns
  `cadence-app-`; `web/sw.js` retires legacy `cadence-<build>` shells and
  excludes the app prefix. See `INV-WEB-CACHE-OWNERSHIP`.
- `web/sw.js` retires the app's former root scope for installs that predate the
  move: it unregisters, deletes the legacy shells it owns, registers no `fetch`
  handler, and redirects nobody. Do not delete it while any install could still
  hold that registration, and do not let a site page register a worker that
  reclaims the scope.
- The hand-off to `app/` belongs to the `display-mode: standalone` check in
  `web/index.html`, not to a worker. `Client` exposes no display mode, so a
  worker cannot tell an installed launch from a browser tab and will drag site
  readers into the logbook. See `INV-WEB-APP-SCOPE`.
- The site links `docs/` rather than restating rules, so a behaviour change needs
  one docs edit, not two. Site copy that does state behaviour must be true of
  both clients.
- `web/tests/site.test.mjs` holds the above: link resolution, app-mount
  integrity, precache completeness, and the retirement worker's contract.

### Portable backup contract

The JSON backup is the cross-platform recovery and interchange format.

- Keep `CadenceCore/BackupContract.currentSchemaVersion` and
  `web/app/js/db.js` `BACKUP_SCHEMA_VERSION` equal.
- Importers must continue to accept every documented older version and reject
  unsupported newer versions before destructive writes.
- A backup-schema change requires native and web import/export updates,
  `BackupContractTests`, web validation/smoke tests, regenerated synthetic
  fixtures, and `docs/reference/backup-schema.md` updates.
- Restore must be transactional or validation-first. Never partially replace
  good data with an invalid bundle.

### Semantic-release contract

Commits on `main` drive releases:

| Commit | Release |
| --- | --- |
| `fix:` | patch |
| `feat:` | minor |
| `fix!:` / `feat!:` or `BREAKING CHANGE:` | major |
| `docs:`, `test:`, `ci:`, `chore:`, `refactor:`, `style:` | no release |

If persisted data written by the new release cannot be opened by the previous
release, or an old store cannot be opened without conversion, the change is
breaking and must use a major-release marker. The same PR must contain the
upgrade path, migration tests, compatibility/recovery notes, and any backup
contract updates. Do not defer migration work to a follow-up.

Do not manually create version tags/releases or hand-bump release versions.
semantic-release owns them. Avoid `#word` tokens in commit subjects because the
release-note generator can misread them as issue references.

## Cross-platform domain parity

The following pairs are lockstep contracts:

- `CadenceCore` domain math ↔ `web/app/js/core.js`
- `ProgramTemplateData.swift` ↔ `web/app/js/templates.js` ↔
  `web/tests/fixtures/program-templates.json`
- `AnatomyData.swift` ↔ `web/app/js/anatomy.js` ↔
  `web/tests/fixtures/anatomy.json`
- `BackupContract.currentSchemaVersion` ↔ `BACKUP_SCHEMA_VERSION`
- Native seed names ↔ template exercise names and web seed names

When one side changes, update the other implementation and equivalent tests in
the same PR. Regenerate fixtures only after reviewing the semantic diff; do not
update snapshots merely to silence a failure.

[`docs/reference/parity-map.json`](reference/parity-map.json) maps the public
surface of the mirrored modules (plate themes, barbell scene and inspector,
load semantics, cardio format, program policy, program progression, set
lifecycle): each Swift selector names its JS export, or is marked
`swiftOnly`/`webOnly` with a reason. A new public symbol in a mapped module
needs a twin or a reasoned one-sided entry; `npm test` runs
`.github/scripts/check-parity.mjs` to enforce it. A Swift label rename counts
as a new selector. Public initialisers and the unmarked members of a
`public extension` are part of that surface; stored fields and enum cases are
not, and an initialiser that only assigns stored fields is listed `swiftOnly`.
The `core.js` modules each own the `// ---- Section ----` headers named in
their `jsSections` (load semantics; cardio format; set lifecycle; program
progression owns the adaptive-progression and exercise-gate sections; program
policy owns none, its twins sit in sections other modules own): an export added
under an owned section needs an entry in the owner or a twin claim from any
module, a renamed header needs the map updated, and `core.js` sections no
mapped module owns are outside the check. A `webOnly` reason that names a
Swift counterpart in an unmapped file is the seed of that file's module. The
map checks names, not behaviour; fixtures still own that.

`CadenceCore` must remain Foundation-only and Linux-testable. Do not import
SwiftUI, SwiftData, UIKit, ActivityKit, HealthKit, or other Apple-only frameworks
into it. Guard genuinely Darwin-only tests with `#if canImport(Darwin)`.

## Training-data invariants

- Planned prescriptions and performed work are different. History, goals,
  progression, summaries, and PR detection must use the final performed set
  values, including in-session weight/repetition edits.
- Editing reps must not overwrite an adjusted weight, and editing weight must
  not silently reset other set state.
- Users can add and remove individual sets. Preserve deterministic ordering and
  do not conflate removing a set with removing an exercise.
- Program days, lifts, accessories, session exercises, and sets must contain
  each persistent model reference once. Two visible editor rows must always be
  two independently editable models with distinct stable slot identities.
- Set lifecycle is explicit: planned, completed, and skipped are not
  interchangeable. Warmups do not count as working sets unless a rule says so.
- Load semantics are explicit (`totalBar`, per implement/per hand, bodyweight,
  assisted, duration/distance). Do not infer historical meaning from a display
  label when persisted semantics exist.
- Main dumbbell work progresses in practical per-hand increments and receives
  warmups according to the production warmup policy.
- Program progression is pure and deterministic. It consumes completed
  performance summaries and preserves manual in-session adjustments.
- Exercise definitions are generic reference data. Keep canonical names,
  categories, movement groups, equipment/load basis, unilateral state, and
  aliases coherent across seed data, templates, search, and swap rules.

## Product and UI principles

- Gym arrival is a primary use case. The membership tag must be trivially and
  prominently accessible at launch, through its shortcut/control surfaces, and
  without navigating a settings hierarchy.
- Optimize for minimal interaction during training: prefill predictable values,
  preserve edits, use large targets, and keep primary actions reachable with
  one hand.
- Guide rather than interrogate. Ask only when an incorrect inference would
  corrupt the log.
- Make planned versus actual state visually clear without requiring the user to
  manage implementation details.
- Accessibility, Dynamic Type, safe areas, light/dark themes, reduced motion,
  VoiceOver labels, and destructive-action confirmation are part of done.
- Keep native and web information architecture conceptually aligned while using
  platform-appropriate controls.

## Privacy and security

- Seed only generic exercises, equipment defaults, and optional program-style
  templates. No real user values or exported backups belong in fixtures.
- Synthetic fixtures must be obviously artificial and deterministic.
- HealthKit is optional and split into two independently granted halves:
  writing workouts/bodyweight, and reading conditioning distance to compare
  against a logged session. Both default off. Reading never merges — it
  reports both numbers and the lifter adopts one explicitly
  ([INV-HEALTH-IS-A-SECOND-OPINION]). Widening either half requires updating
  permissions, privacy text, documentation, and tests in the same change.
- The Health read opt-in lives in `UserDefaults`, never in SwiftData or a
  backup: it mirrors a device-local OS grant, and restoring a backup on a new
  phone must not imply a permission that device never gave.
- Never log full backups, membership barcodes, body/health records, or secrets.
- Keep GitHub Actions permissions least-privilege and pin third-party actions to
  immutable commit SHAs.
- Signing keys, `.p8` files, match credentials, Apple IDs, PATs, and passwords
  belong only in the documented secret stores.

## Build and test commands

`make help` lists the local entry points; they run the scripts CI runs.
`make check` is the CI preflight (also the pre-commit hook), `make test` adds
the Core and web suites (also the pre-push hook), `make native` builds the
iPhone app and runs the watch UI tests, and `make signing` is the live signing
preflight. Install the hooks with `brew install pre-commit && make hooks`.

Core tests, from any supported Swift toolchain:

```bash
cd CadenceCore
swift test
```

Web parity and smoke tests:

```bash
cd web
npm ci
npm test
```

Native project and builds, on macOS with the required Xcode:

```bash
brew install xcodegen
xcodegen generate
xcodebuild test -project Cadence.xcodeproj -scheme CadenceMigrationTests -destination 'platform=macOS'
xcodebuild build -project Cadence.xcodeproj -scheme Cadence -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO
xcodebuild build -project Cadence.xcodeproj -scheme Cadence -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO
```

This Linux workspace cannot compile the app target; GitHub Actions is the
authoritative compiler for SwiftUI/SwiftData changes. Do not claim native
validation for a PR until the unsigned-device build (which carries the Darwin
unit tests) and, when persistence changed, the macOS migration test have
completed successfully; the simulator release artifact is built on `main`
before a release is published.

## CI and releases

The pipeline is a fail-fast ladder: Ubuntu preflight first, then macOS core
and web suites, with app builds behind both. CadenceCore also PARSES all app-target
Swift (`swiftc -parse`), so a bare syntax error dies in seconds instead of
minutes later in every macOS build at once.

Pull requests always run macOS CadenceCore tests (with the app-target parse
gate), web parity/runtime tests, and the stable `App build (macOS)` aggregate
check. The core check retains its historical `CadenceCore tests (Linux)` name
for branch-protection compatibility; its runner and Xcode toolchain are macOS.
Core/web validation, native builds, migration tests, visual captures, and Pages
artifact staging use explicit GitHub-hosted `macos-latest` runners. Metadata-only
jobs use GitHub-hosted Ubuntu. No job selects a self-hosted runner.
Native validation is change-aware behind that aggregate:

- repository hygiene, shell/JavaScript/Ruby/workflow syntax, CI topology and
  signing-coverage contracts (`.github/scripts/preflight.sh`, the same script
  as `make check`) must pass before either portable suite starts;
- the Signing preflight proves the certs token, every App ID's profile and
  registration, and the App Store Connect key before any release build, on
  main and manual runs (signing secrets never reach PR code; PRs run the
  offline signing contract); the signed build and the aggregate wait on it;
- `signing-health.yml` runs that preflight daily and on dispatch, read-only,
  with certificate and profile expiry (a notice within 30 days, an error once
  expired or when an App ID has no active App Store profile), and keeps one
  "Signing health: action needed" issue in step with the result;
- on pull requests, `Main release health` (`main-health-gate.mjs`) fails a
  release-producing title while main's newest completed push run concluded
  failure, through the aggregate; release-path changes (`.github/**`,
  `fastlane/**`, `Gemfile*`, `project.yml`) and the `release-fix` label are
  exempt;
- the app builds start only after core and web suites pass; the core job uses
  the runner's selected Xcode Swift toolchain and reports its version;
- a pull request's paths are diffed from its merge base with main, never
  main's tip, so work main gained after the fork cannot select a tier
  (`.github/scripts/changed-paths.sh`); a push is diffed from `before`;
- the unsigned-device build (Darwin unit tests + production-SDK Release
  compile) runs for native, shared-core, project, or CI-workflow changes;
  beside it, a separate job builds the watch scheme for watchOS Simulator and
  runs the watch UI smoke tests, keeping their result bundle;
- the same native paths require focused iPhone interaction tests for next-lift
  advancement, plank timing, set-layout stability, and accessible calculator
  input. All four must execute with zero skips; result bundles survive failures;
- production services compiled into the hostless test target must trigger that
  suite independently; classifier tests derive their path list from project.yml;
- the same pinned conventional-commit analyzer used by semantic-release plans
  release artifacts after the fast suites; a pending release builds the
  simulator download and one signed App Store IPA, while non-release and
  already-tagged commits build neither;
- the signed IPA is checksummed, version/bundle/signature verified, retained as
  an immutable workflow artifact, and promoted byte-for-byte to both the GitHub
  release and TestFlight; publisher jobs must never call a build lane;
- the stable aggregate directly requires both portable suites, so a skipped
  native tier can never hide a core or web failure;
- docs/web-only changes still run the macOS core/web suites but skip app builds; and
- the real shipped-store migration suite runs for persistence-affecting paths
  only. Its generic historical stores are cached by immutable shipped lineage,
  but a cache miss must regenerate them from the actually shipped apps.

New commits cancel the entire stale workflow for the same pull request. Main
and manually dispatched production runs remain serialized and are never
cancelled by a newer run. Every job has an explicit timeout so a hung toolchain
cannot consume the platform's six-hour default.
Do not remove the fast-test dependencies or restore both release artifact builds on pull
requests: recent failures proved they reported the same compiler error, while a
doomed build kept running minutes after CadenceCore had failed. If PRs compile
one target, keep the production device target; it is both faster and stricter.

Never broaden the migration skip list to make schema CI faster. If a model,
Seeder, migration test, project definition, or shipped-store generator can
affect compatibility, `.github/scripts/classify-ci-paths.sh` must classify it
as a migration change and its classifier tests must be updated.

Green pushes to `main` run semantic-release only after the signed artifact is
sealed. The release tag is the handoff to promotion, not permission to rebuild.
GitHub release uploads run independently with retries and must never suppress
TestFlight. `workflow_dispatch` with `force_testflight=true` re-downloads the
latest release's signed IPA and checksum and promotes those exact bytes. Web
deploys wait for the full aggregate and reuse the CI web-test result. Manual
Pages recovery is main-only, requires a successful validation aggregate for that exact commit,
and reruns the full web regression suite. See [CI acceptance](CI-ACCEPTANCE.md). `verify_signed_artifact=true` is the
non-publishing proof path for signing/Fastlane changes and builds only the
signed IPA. `pages.yml` is manual recovery only. See `docs/TESTFLIGHT.md`; do
not weaken
signing, migration, or secret controls to make CI convenient.

## Code and repository hygiene

- Follow existing Swift and JavaScript style. Do not reformat unrelated code.
- Add a regression test for every reproduced bug at the lowest deterministic
  layer that can express it.
- Capture recurring Swift compiler hazards in
  `CompileRegressionTests.swift` when CadenceCore can represent them.
- Preserve the user's dirty worktree and unrelated changes.
- Do not commit generated `Cadence.xcodeproj`, `.build/`, `DerivedData/`, test
  result bundles, packaged apps, secrets, or personal exports.
- Update `README.md` for developer-facing setup/feature changes and `docs/` for
  user-facing or data-contract behavior.
- Use Conventional Commits intentionally. PRs land as merge commits, so every
  commit subject on the branch must carry the correct semantic-release meaning.

## Definition of done

A change is done only when:

- behavior matches the training and product invariants above;
- native and web implementations remain in parity where applicable;
- regression tests cover the change and all relevant suites pass;
- every persisted-schema change has a version, upgrade path, real-store test,
  and correct major semantic-version marker;
- backup compatibility and documentation are updated when needed;
- no personal data or secret was introduced;
- generated artifacts are absent from the diff; and
- CI is green for the exact commit proposed for merge.

A publishing fix is not proven by pull-request CI. After merge, verify the
actual `main` run creates or reconciles the release tag and that the TestFlight
job runs to completion. Do not report publishing fixed while that job is
skipped, pending, or unobserved.
