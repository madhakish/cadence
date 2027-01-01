# Cadence documentation

Cadence is a local-first workout tracker with an opinionated adaptive
program engine. It runs as an iOS app and as a web app
([madhakish.github.io/cadence/app/](https://madhakish.github.io/cadence/app/))
that share one brain — everything documented here behaves identically in both
unless a page says otherwise.

The [product site](https://madhakish.github.io/cadence/) is the front door:
overview, a condensed getting-started guide, how to get the iOS build, and what
Cadence stores. These docs are the depth behind it.

The docs follow the [Diátaxis](https://diataxis.fr/) structure: pick the
section that matches what you're trying to do.

## Tutorials — learning by doing

- [Build your first program](tutorials/first-program.md) — create a 4-day
  upper/lower A/B program from scratch and run its first training day.

## How-to guides — get a task done

- [Start from a pre-programmed style](how-to/start-from-a-style.md)
- [Build a custom program](how-to/build-a-custom-program.md)
- [Run a training day](how-to/run-a-training-day.md)
- [Correct a banked workout](how-to/correct-a-banked-workout.md)
- [Swap an exercise](how-to/swap-an-exercise.md)
- [See what a lift works — muscles, history, programs](how-to/exercise-details.md)
- [Load a bar with the plate calculator](how-to/plate-calculator.md)
- [Edit a program mid-cycle](how-to/edit-a-program-mid-cycle.md)
- [Declare a training break](how-to/declare-a-training-break.md)
- [Log ad-hoc work like wood splitting](how-to/log-ad-hoc-work.md)
- [Record a problem in Developer Mode (iPhone debug builds)](how-to/record-diagnostics.md)
- [Back up and restore your data](how-to/back-up-and-restore.md)

## Reference — look something up

- [Program model](reference/program-model.md) — programs, days, lifts,
  accessories, and every field they carry
- [Progression rules](reference/progression-rules.md) — the 4-week wave,
  grading, increments, stalls, deloads
- [Deterministic coaching rules](reference/coaching-rules.md) — rotation
  boundaries, readiness lights, capacity budgets, and temporary reductions
- [Behavioural invariants](reference/invariants.md) — the rules that must
  not silently change, and the tests that hold each one
- [Release notes — August 2026](reference/release-notes-2026-08.md) — what
  arrived this cycle and why it matters.
- [History charts](reference/history-charts.md) — how the progression
  chart splits main from complementary, and what the combined view shows
- [Milestones](reference/milestones.md) — how heaviest-set, first-scheme,
  and volume PRs are detected
- [Conditioning](reference/conditioning.md) — distance/time/speed solving,
  loaded carries like rucking, and comparing against Apple Health
- [Apple Health](reference/apple-health.md) — what Cadence writes and reads,
  why recovery signals do not drive the program, and why a read never counts
  Cadence's own writes
- [Swap rules](reference/swap-rules.md) — which exercises can substitute
  for which, and what each swap scope does
- [Rest timers](reference/rest-timers.md) — how the rest countdown is
  chosen: per-exercise rest, program role, movement type
- [Program templates](reference/templates.md) — exactly what each
  pre-programmed style contains
- [Training methodologies](reference/training-methodologies.md) — the
  published programs Cadence automates (novice linear, Texas Method,
  5/3/1, conjugate) and how they initialize from your history
- [Programming defaults](reference/programming-defaults.md) — history-first
  template setup and conservative no-history loads
- [Conjugate method](reference/conjugate-method.md) — the reviewed four-day
  template, independent ME/DE loops, implementation boundaries, and source map
- [Olympic weightlifting foundation](reference/olympic-weightlifting.md) — the
  source-shaped three-day classic-lift, pull, squat, and jerk composition
- [Backup schema](reference/backup-schema.md) — versioning, session state,
  cross-platform program linkage, and compatibility rules
- [Program file](reference/program-file.md) — moving a single program in and
  out of the app on its own, separately from a backup

## Explanation — why it works this way

- [Design philosophy](explanation/design-philosophy.md) — the opinions
  the app holds about training
- [How progression decides](explanation/how-progression-decides.md) — the
  reasoning inside the adaptive engine

Developer docs live elsewhere: [TESTFLIGHT.md](TESTFLIGHT.md) covers the
release pipeline. [AGENTS.md](../AGENTS.md) is the contributor and agent entry
point; the [engineering guide](AGENT-GUIDE.md) covers architecture, persistence,
parity, and verification.

## Maintainer workflows

- [Repository agent guide](../AGENTS.md): task ownership, migration, privacy
  and verification boundaries.
- [Native visual proof](../.agents/skills/cadence-native-proof/SKILL.md): load
  math, geometry, native pixels and source-pinned capture inventories.
- [Parity and Health outcomes](../.agents/skills/cadence-parity-health/SKILL.md):
  shared domain contracts, device-local permissions and export-state evidence.

These developer guides supplement the product documentation above. Archived
proof folders record their original source SHA and acceptance limits; they
are not automatically evidence for the current build.
