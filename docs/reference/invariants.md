# Behavioural invariants

Rules that must not silently change. Each was written because the opposite
behaviour shipped and cost something real — a fabricated milestone, a stranded
schedule, a workout that timed itself.

This file is the readable specification. Its source citations are
**machine-checked**: `.github/scripts/check-invariants.mjs` verifies that each
verifiable rule ID appears in the scanned test sources for its platforms and
that those sources cite no unknown rule. It runs in `npm test` and CI, but does
not prove that an assertion exists, executes, or checks the stated behavior.
Required executed-test evidence is described in [CI acceptance](../CI-ACCEPTANCE.md).

## How to use it

Tag an assertion with the rule ID in its message or an adjacent comment:

```js
ok(scheme === "1×5", "[INV-SCHEME-PERFORMED] a top set plus a fatigue set is one five");
```

```swift
// [INV-SCHEME-PERFORMED]
XCTAssertEqual(PRDetection.topScheme(fatigued)?.reps, 5)
```

Adding a rule means adding tests on every platform in its `platforms` list.
Deleting a rule is a deliberate act: say in the commit why the behaviour is no
longer required.

A pull request whose commits include a `fix:` without touching this file gets
one advisory comment from the `Invariant nudge` workflow, updated in place,
listing the fix commits with draft entries. Register the rule or reply why it
is not one (a one-off, a typo, a build fix); the comment never blocks a merge.

`platforms` values are `core` (CadenceCore + `web/app/js/core.js` parity),
`web` (JS runtime/UI), and `native` (SwiftUI). Rules marked `unverifiable` are
excluded from this source-citation check and still require explicit review or
execution evidence. Native UI execution belongs to the separate XCTest gates;
this scanner does not establish their coverage.

---

## Exercise discovery

### INV-FAVORITE-FAILED-SAVE
*platforms: native, web*

A favorite is a saved exercise preference. A failed write must leave both the
bound exercise and its visible star at the previous value, report the failure,
and permit another attempt. Rollback alone is not evidence that the held
SwiftData object was restored.

> The read-only native store regression left the bound exercise starred after
> a failed save and rollback. The athlete saw a shortcut that would disappear
> on reopen. Native restores the previous value explicitly; web commits before
> publishing the new preference.

## Prescription and loading

### INV-LOCK-SCREEN-SET-IDENTITY
*platforms: native*

A Lock Screen complete, skip, or undo command can only change the persisted
set its face referred to. Deleting and replacing sets or reordering identical
sets/exercise entries must invalidate the old face even when names and
warmup/work patterns match. Refusal writes nothing. An unchanged saved
session must still accept its command after the store is reopened.

### INV-WATCH-SYNC-IDENTITY
*platforms: native*

Every session entry and set carries a stable sync ID, minted when the row is
created and never derived from its position, so watch operations keep naming
the right set after sets or exercises are added, removed or reordered. Rows
from older stores get one from an idempotent post-open backfill that keeps
every valid ID and repairs duplicates. Sync IDs and sync state are
device-local: a restore mints fresh IDs and carries no sync state or watch
Health ownership, so sync never spans a restore.

The native `WorkoutCommandTests` exercise this boundary against SwiftData,
including a synthetic on-disk store, in the macOS CI suite.

### INV-LOAD-STORED-ACTUAL
*platforms: core*

Generated barbell sets store the physical mass returned by the rack solver in
`weightLb` and `plannedWeightLb`. Keep the theoretical program target separately
in `targetWeightLb`. Display rounding never changes stored mass. History, volume,
estimated maxima, and PR detection consume performed mass.

> A 45 lb bar plus 50 kg per side weighs 265.462262 lb. It never becomes
> 275 lb by replacing plate denominations with their approximate lb classes.

### INV-STATION-OWNS-ITS-PLATES
*platforms: core*

A lift's station preference (`Exercise.stationDenomination`, v8) filters the
gym's plate inventory to that denomination for **everything the lift solves**
— prescriptions, warmups, drop-load fallbacks, and the plate hint — falling
back to that denomination's full standard set when the gym stocks none of it
(a preference is a statement about the station, not the gym's shopping). No
preference is the gym inventory unchanged: exactly what every lift did before
stations existed, which is why the schema migration and a pre-v8 backup both
land as `nil`.

> The deadlift platform by the window carries only kg plates while the squat
> racks carry lb — a stable fact about the gym's stations, fixed by exercise.
> Configured once, the deadlift prescribes kg stacks natively (221.4 → 232.4 →
> 243.4…), the performed-based advance rides them without fraction drift, and
> the actual mass stays on the card.

### INV-PLATES-USE-MASS
*platforms: core*

Bar and plate masses retain their own units: convert each actual kg value to lb,
then add the bar, both sides, and configured collar mass. A 20 kg bar is not a
45 lb bar; a 20 kg plate is not a 45 lb plate; a 10 kg plate is not a 25 lb plate.
Grade performed work against the achievable prescription, using the existing
numeric tolerance, without denomination substitution. Completing all prescribed
sets at the suggested physical load must not create a false below-plan failure.

This deliberately replaces the former denomination-twin rule, which invented
performed pounds and inflated progression. Existing historical records cannot
be reconstructed from today's inventory; do not silently rewrite them.

### INV-PLATE-LABELS-PRESERVE-INPUT
*platforms: core*

Plate labels retain the stored denomination's precision and unit. A loadout
summary preserves the supplied collar-outward order, including reverse-mode
input; formatting never sorts an already resolved stack.

> A reverse-mode bar drawn as 45, 10, 25, 2.5 lb was described as 45, 25, 10,
> 2.5 lb on web. A custom 1.125 kg plate was printed as 1.13 kg. Both made the
> loading instructions disagree with the authoritative plate data.

### INV-CALCULATOR-KEEPS-TARGET-UNIT
*platforms: native · unverifiable*

The requested weight and unit stay selected while the lifter scrolls to the
load summary. The iPhone test `test14CalculatorTargetAtAccessibilityTextSize`
selects kg with 139 entered and checks the requested unit on the result.

> At maximum text size the picker reported kg immediately after the tap.
> After scrolling, the calculator showed a stack for 139 lb instead of 139 kg.

### INV-COMP-IS-VOLUME
*platforms: core*

A complementary lift on the automatic style is volume work: every rotation
prescribes **5 or more reps at or below the slot's base weight**. It never
mirrors the main lift's 5×5 → 5×3 → 3×3 wave.

### INV-COMP-WARMUP-BRIDGE
*platforms: web*

A complementary lift that **follows other work** bridges with the last two
ramp steps only. Main work is always ordered ahead of complementary work, so a
day containing both uses that bridge even if stale/authored order numbers put
the complementary slot first. A complementary-only day still ramps fully —
nothing has warmed the lifter yet. An explicit per-slot warmup policy always
wins over both.

### INV-WARMUP-RESYNC-KEEPS-POLICY
*platforms: native · unverifiable*

Re-syncing warmups after a bar, gym, or working-weight change refreshes their
**weights** without changing **how many** a programmed entry owns. An
equipment-changing swap is the exception: it rebuilds the ramp, because the old
one described a different implement. So is prior work: while every warmup on
the entry is still planned, steps at or below a working load already
**completed** earlier in the session on the same movement group with the same
implement are dropped (never below two), removing only surplus planned rows. A
completed or skipped warmup row is never rewritten or removed by a resync.

### INV-WARMUP-RESYNC-SPARES-PERFORMED
*platforms: native · unverifiable*

A warmup resync — after a gym switch, a bar pick, or a working-weight change —
rewrites only rows still **planned**. A completed or skipped warmup keeps the
weight and reps the lifter performed, and a performed row past the new ramp's
length survives the shrink; only surplus *planned* rows are dropped. Performed
history is never reinterpreted against new equipment. Mirrored by the web
logger's `synchronizeWarmups`.

> Stamping every barbell entry with its bar made the resync reachable on every
> gym switch, so a warmup the lifter had already logged was relabelled to the
> new rack's ramp — and a surplus performed row deleted — after the fact.

### INV-CARDIO-SOLVES-THE-THIRD
*platforms: core*

Distance, duration, and speed are one relationship — `distance = speed × time`
— so the logger accepts whichever **two** the lifter actually knows and derives
the third. Only distance and duration are persisted; a distance computed from a
speed must read back as that same speed.

> A treadmill or a rucking plan is set by pace and time; the belt does not tell
> you a distance until it stops. Requiring distance as an input meant doing the
> arithmetic mid-workout or leaving the field empty, and an empty distance is
> lost volume. Storing speed as a third column instead would create a value
> that can disagree with the two it came from.

### INV-STAIRS-COUNT-FLIGHTS
*platforms: core, native, web*

Conditioning measured in **climbed flights** logs a count and a duration, and
derives its pace in **flights per minute** — `flights = pace × time`, the same
solve-the-third rule distance keeps, against a yardstick that is not ground
covered. Which measure a movement uses is a named property of the movement, not
a guess from its name, and a set already holding the other measure keeps it: a
stair climb logged in miles before flights existed stays visible and editable,
and migration adds the column without inventing a count for it.

> A stair climber's belt goes nowhere, so a distance and a miles-per-hour
> describe it with a unit it does not have. The console counts floors and the
> training variable is how many and how fast, so a climb logged as "1.5 mi at
> 4 mph" recorded a number the machine never reported and could not be compared
> against the next one.

### INV-RUCK-CARRIES-ITS-LOAD
*platforms: core*

Loaded carries — a ruck, a sled — keep a logged load where unloaded cardio
zeroes it. A ruck defaults to a **20 lb** pack and moves in **10 lb** steps,
and its carried weight leads the set label.

> Conditioning zeroed every set's weight on the way out of the logger, so a
> 60 lb ruck and a stroll around the block recorded identically. The pack is
> the training variable — progressing it is the entire point of rucking — and
> barbell-sized 2.5 lb steps are the wrong instrument for loading one.

### INV-CARRY-LOGS-DISTANCE
*platforms: core, web*

A loaded carry — Farmer, Suitcase, Front-rack, Overhead — logs **sets of
distance** with a **per-hand** load. A new carry set starts at the previous
set's distance, or **40 yd** when it is the first, stored in the existing
`distanceMiles` (yards ÷ 1760) and entered and shown in yards. The load stays
per implement with the movement's implement count, and no duration branch
zeroes it. A distance carry adds **nothing to lifting tonnage** — like a ruck,
its distance keeps it out of the load × reps total, where 50 lb for 40 yd would
count like eight five-rep sets. Carries are compared only with each other, by
per-hand load × yards × implements × sides: a distance carry earns heaviest-load
and volume records and never a scheme or rep PR.
Which movements carry is a named registry, not the library row's type, and a
carry set already holding reps and no distance stays a rep set, visible and
editable.

> Carries were dumbbell sets × reps: a first farmer walk opened at 5 lb × 5
> reps, the hero printed "5 lb · 2.3 kg" with no "each", and the only distance
> field was the conditioning sheet's miles, where 40 yd reads "0.02 mi". The
> training variables — load in each hand and ground covered — had nowhere to go.

### INV-ANATOMY-EXPLICIT
*platforms: web*

Every seeded exercise carries an explicit primary/secondary muscle profile,
every muscle it cites is a named muscle, and every named muscle has a region on
the figure to highlight. The movement-group fallback is for user-created
exercises only.

> 84 of 141 seeded exercises inherited a coarse group default — vague for most
> and wrong for several. A leg curl inherited "hinge" and so claimed glutes;
> hip adduction inherited "squat" and claimed quads. Adductors and rear delts
> had no region at all, so that work could not be drawn truthfully.

---

## Health

### INV-HEALTH-WORKOUT-TIMING
*platforms: native*

A session exported to Apple Health uses its measured wall-clock start and
pause/resume history, never the stopwatch's shifted or reset display origin.
Banking while paused ends the export at that pause. Foreground and Lock Screen
controls update one durable timing record. Resetting the display does not
rewrite the workout's real history. Old records restore the stopwatch but do
not invent export timing; an unavailable export is stated in the bank summary.

The workout builder receives the measured pause/resume events and its elapsed
time is checked before saving. Saving the local session and saving its Health
mirror are distinct outcomes. An uncertain Health save is not retried blindly.

### INV-HEALTH-RUCK-STEPS-ARE-MEASURED
*platforms: native*

- **Rule:** Ruck steps require a separate device-local read opt-in and reliable
  captured timing. Only completed conditioning work named Ruck qualifies, with no mixed work. Health
  cumulative statistics provide the reading; no raw-source summation,
  distance conversion or step writes. Whole-window results are labeled as
  including pauses and overlapping boundary samples. Missing/zero data is not
  a measured zero or proof of denial. Readings are transient and never enter
  stored training data, backups, logs or progression.
- **Evidence:** `HealthRuckStepsTests` covers eligibility, invalid/no readings,
  and the pause-aware window. Native HealthKit permission, source merging,
  refresh, dismissal and visual behavior still require integration acceptance.

### INV-HEALTH-IS-A-SECOND-OPINION
*platforms: core*

Apple Health is compared against, never merged in. Reading it produces a
verdict naming **both** numbers; adopting one is an explicit act by the
lifter. A session with nothing in Health is not a discrepancy, and no
comparison ever rewrites a logged set on its own.

Cadence's own writes are never a second opinion, and that includes the
workout Cadence's watch app records. What that watch's sensors measured
(heart rate, energy) is a real reading and stays one; every other watch app
remains a foreign source.

> The log is the source of truth and the only copy that a backup can restore.
> A watch left on the charger would otherwise silently erase a ruck, and a GPS
> track through a parking garage would silently inflate one. Both instruments
> are honest and neither is authoritative, so the disagreement is reported and
> the person who did the work decides.

Matching is by majority overlap with the **session** window, because a set
carries no timestamp. Claiming a per-set match would be precision the data
cannot support.

**A read never counts Cadence's own writes. Comparing the log against a mirror
of itself is not a second opinion.**

> Cadence mirrors workouts, conditioning distance, bodyweight and body fat into
> Health. Every read must exclude that source, or the cross-check finds those
> writes and agrees perfectly every time — which reads as corroboration and is
> worse than showing nothing. A sample whose source cannot be identified counts
> as foreign: dropping one we cannot prove is ours would silently discard a real
> second opinion, where the opposite mistake is visible the first time the app
> offers the lifter their own number back.

---

## Milestones

### INV-SCHEME-PERFORMED
*platforms: core*

A session's top scheme is the largest group of top-weight sets sharing one rep
count, breaking ties toward the higher count. It never reports a scheme nobody
performed.

> Reporting the minimum reps across all top-weight sets described `225×5` plus
> a fatigue `225×2` as "2×2" — and that fabricated string was then banked as
> the baseline every later session was compared against.

### INV-NO-LOAD-WITHOUT-RESISTANCE
*platforms: core*

Bodyweight and assisted work earn scheme milestones but never a heaviest-set or
volume PR, and their milestone labels **omit the weight** rather than quoting a
meaningless `0 lb`.

---

## Schedule

### INV-SCHEDULE-WALKS-ORDERS
*platforms: core*

Banking a day steps to the next day by **order value**, and the highest-ordered
day is the last day. Day orders that are not a contiguous `0..n-1` — a gap or a
duplicate — still reach every day.

> Index-space arithmetic over the raw relationship array meant a gap made the
> last day unrecognisable: the week stopped advancing, the cycle never rolled
> over, stashed grades sat unapplied, and days past the gap became unreachable.

### INV-ROTATION-JUDGED-AS-RUN
*platforms: core*

Only the **current** rotation is measured against the program's live day set. A
rotation the schedule has already moved past is closed and is judged by the
days it actually ran.

> A program that gains days — adding a complementary lift, moving from a 2-day
> to a 4-day split — had today's day list read back over every earlier
> rotation, so finished work reported "1/4 days banked" forever. The shape a
> closed rotation ran under is not recoverable from a program that has since
> changed, and inventing one it was never held to is worse than reporting what
> it ran.

### INV-DAY-ORDERS-PRESERVED
*platforms: web*

Day orders are never renumbered on the user's behalf, including on import. A
day's order is the identity every banked session's `programTag.dayIndex` refers
to; renumbering would strand those sessions and misattribute their work.

### INV-NEXTDAY-IS-AN-ORDER
*platforms: web*

`nextDayIndex` names a day's **order**, so it is validated as a member of the
day orders — never range-checked against the day count.

### INV-UNBANKED-ROTATION-STARTS-FIRST
*platforms: core, native*

Editing the day list (a move or a delete) keeps `nextDayIndex` on the same day
only while the current cycle's rotation has banked a session. A rotation with
nothing banked points at its first remaining day afterwards.

> The pointer-follows-its-day rule is right mid-rotation, but on a program
> restructured before its first workout it carried the pointer past day 1,
> and Home then reported a day as done that was never trained.

### INV-SLOT-ID-IS-UNIQUE
*platforms: core*

A slot id is never live on two programs at once.

A **program-file** import that would adopt an id another program already holds
is refused, naming the id and the holder. A **backup** restore repairs instead:
the first occurrence keeps its id, later ones are re-issued, and the count is
reported. The difference is deliberate — a program file is additive and opt-in,
so refusing costs nothing, while a backup is the recovery path of last resort
and refusing one would strand data the app itself may have written.

> A slot id is what banked sessions point at through `programSlotID`. Two live
> slots sharing one makes that history permanently ambiguous, and nothing
> repairs it: the launch-time repair scopes its duplicate detection to a single
> program. Re-minting instead would be worse than refusing — identity
> preservation is opt-in, so the lifter asked for *those* ids, and a silent
> re-mint would hand back something that looks preserved but is not.

### INV-TIED-ORDER-IS-AUTHORED
*platforms: core*

A day whose slots all carry the same order was written in the sequence the
author programmed: the tie holds no information, and the array position is
stamped in its place — on import, on template instantiation, and when web
normalization meets a resident tied store. Distinct or *partially* tied
orders are the author's numbers and survive verbatim, and day orders are
never touched (they are session identity — INV-DAY-ORDERS-PRESERVED).

> Stored verbatim, an all-tied day falls to the alphabetical display
> fallback and the alphabet does the lifter's programming: pull-ups drift to
> the end of the day because P sorts after D, and the hardest accessory
> meets the lifter at their most tired.

### INV-DELOAD-IS-THE-SLOTS-KNOB
*platforms: core*

A wave-family rest week lifts at the slot's own deload multiplier — default
0.775 of the rotation-1 base — and zero means *unset*, never an empty bar.
The volume cut (2×3) is not adjustable through this knob, the three working
rotations never listen to it, and other styles keep a recovery-specific shape
(secondary 1×5 at 0.75; 5/3/1 one ramp at 0.50 plus 1×5 at 0.60).

### INV-RECOVERY-IS-A-BRIDGE
*platforms: core, web, native*

Phase 4 of a recognizable upper/lower program is a **two-exposure recovery
bridge**, not a fourth pass through every A/B day. Cadence selects the first
authored day whose main lift is squat/hinge and the first whose main lift is
press/pull, preserves their authored order, and rolls over after the second.
For this cycle-based wave, day names and calendar weeks never participate.
Programs that cannot be classified safely retain every authored day rather
than silently losing work.

Completion is the set of selected recovery exposures banked in the current
cycle, not the current pointer's position. Either representative may be banked
first. A non-bridge day cannot complete recovery by itself, but banking **as
many recovery sessions as the bridge is long** is a hard cap; a legacy or
manual pointer therefore cannot prescribe an extra reduced workout. That cap is
the bridge's own length with a floor of two — never a constant two — so a
program keeping its full authored pass is not truncated by the guard meant to
protect it. An in-flight program upgraded from the old four-day phase 4
recognizes bridge exposures it already banked instead of prescribing them again.
Before preview/start, an omitted or already-banked recovery pointer moves to
the remaining selected exposure. A valid manually chosen upper-first order is
preserved. Repairing this pointer never applies pending grades or rolls the cycle.
During an open bridge the manual "Next day" picker offers exactly the pointers
this repair keeps (selected, not yet banked this cycle), so a manual pick is
never silently overridden.
The visible recovery sequence retains the scheduler's configured order, including
TFH cohorts that recover upper-first. Native recovery notices are refreshed when
returning from a workout or program switch and cleared when reconciliation has no new result.

A recovery bridge expires seven elapsed days after the final completed Peak (or
the preceding completed hard rotation when an early-recovery decision skipped
Peak). Recovery exposures never restart that clock. Today and Start reconcile
the state before showing or creating another recovery prescription, visibly
mark Recovery complete, apply the normal rollover, and begin the next cycle at
Volume day 1. The bridge can therefore contain zero, one, or two reduced
workouts, but it cannot prescribe one beyond the fixed seven-day boundary.

This duration is an expiry guard only. It never turns a cycle-based program
into a week-based program and never advances Volume, Load, or Peak because a
date changed. Reconciliation still never runs while a session is open, so an
in-progress workout cannot be made stale underneath the lifter.

Recovery prescriptions cut working volume, reduce every accessory to one set,
and freeze accessory, rep-window, and per-exposure progression as well as e1RM
observations. The next mesocycle always restarts at the first full authored day.

Today and workout previews explicitly label recovery, including programs whose
slots use double progression. Their sequence shows only the selected recovery
days (the TFH policy's authored days when present). Accessory previews show the
same reduced set count that session creation uses, for timed and rep work alike.

### INV-PHASE-NAME-IS-PER-SLOT
*platforms: core, web*

A Volume / Load / Peak / Recovery name may be rendered **only** against a slot
whose style actually prescribes those phases — the ones that come out of the
shared phase-shaped table (`usesCyclePhases`, i.e. everything except
`buildsOwnSessionShape`). `linearFives`, the three Texas days,
`doubleProgression`, `fiveThreeOne`, `maxEffort` and `dynamicEffort` never
carry one, and the program-level rotation indicator reports position only.
The shared recovery rotation is explicitly identified on workout headings and
start actions: every style reduces work there, unlike the distinct build phases.

A slot's badge names the **resolved** style, so a slot left on `automatic`
advertises what the engine will actually run rather than the placeholder.

> The rotation counter is shared by slots whose prescriptions have nothing to
> do with each other. Printing one phase name across all of them asserted
> something about the engine that was false: a 5/3/1 slot prescribing an AMRAP
> single was labelled "Volume", and a novice linear slot that never grades at a
> peak was labelled "Peak". A wave glyph drawn above them claimed a weight wave
> that, for most styles, does not exist.

### INV-SESSION-STYLE-IS-FROZEN
*platforms: core, web*

A newly generated session stores the engine's **resolved** prescription style
alongside its planned work. Editing or deleting the originating program cannot
change that session's effort cue or reinterpret its sets. Explicit styles stay
explicit; the program slot itself may remain `automatic` for future sessions.
Legacy entries retaining `automatic` keep their existing focus lookup and stay
silent when no originating program is available. Never guess a historical
resolved style from today's program and write it back.

### INV-PREVIEW-RUNS-THE-REAL-ENGINE
*platforms: core, web*

A slot's forward preview is generated by the shipped engine — prescriptions
from `sessionPrescription`, steps between exposures from the same
`advanceAccessory` / `advanceLinearLift` / `advanceProgramLift` the banking
layer calls — never by a second implementation. It walks a clean success,
carries the slot's current stall state in, holds a graded style's new base
until the rollover so the recovery rotation still runs off the old one, and
persists nothing.

> A parallel implementation can disagree with the app, and a preview that
> disagrees with the session the lifter starts is worse than no preview. The
> defects this surface exists to expose — an increment taper that only ever
> returned zero or one plate step, a training-max ceiling that could never
> bind, a squat base whose +5 became +10 through rounding alone — were all
> found by sweeping parameter pairs, and were all visible at a glance here.

---

## Session lifecycle

### INV-RESUME-BY-COMPOSITION
*platforms: core*

Starting a program day resumes an open session for the same cycle, week, and
day when the plan it was **built from** still equals the day's current plan as
a **composition** — a sorted-name multiset — never as a sequence. A pure
reorder (role-first display ordering, or a snapshot written before it existed)
can never orphan an in-flight session behind a freshly built duplicate; only a
program edit that changes the composition builds fresh. Each client adds a
slot-identity gate on top: every entry tied to a slot must point at a slot the
day still has (`ProgramSession.createSession`, `createSessionFromProgramDay`),
so a same-named lift/accessory recategorization cannot slip past the name
comparison.

> Matching by sequence orphaned pre-upgrade in-flight sessions the moment
> display order became role-first: Start built a duplicate, and the logged
> sets sat in a session nothing would ever resume.

### INV-OPEN-IS-NOT-START
*platforms: web*

Opening the logger does not start the workout. The clock runs only after an
explicit start, and an accidental start can be reset back to not-started with
the plan and logged sets intact.

> Starting from `onAppear` meant reading the plan logged elapsed time nobody
> trained, and there was no way to take it back.

### INV-CLOCK-SURVIVES-RELAUNCH
*platforms: core, web*

A started workout's stopwatch survives an app relaunch. The clock origin is
mirrored into durable storage (localStorage on web, UserDefaults shared with
Live Activity controls on native) keyed by session, restored when the same
session reopens, ignored by any other session, and cleared on reset, discard,
banking, backup import, and wipe. Whether a record may be adopted is one
shared core rule (`StopwatchRecovery` / `stopwatchRecordUsable`): a RUNNING
record goes stale after a day and never resurrects an old stopwatch; a PAUSED
record is frozen evidence — its elapsed span is fixed — and stays adoptable;
future-dated fields never fabricate one.

> The origin lived only in memory — force-quitting the app mid-workout and
> resuming the session restarted the timer at 0:00, losing the real elapsed
> time of a workout still in progress.

### INV-CLOCK-TEARDOWN-IS-SCOPED
*platforms: native · unverifiable*

A destructive action on a session — discard, bank, or a backup restore —
tears down only what that session owns: its clock (when tracking), its
durable record, and any orphaned Live Activity it left behind. It never stops
another workout's clock or rest countdown, never erases another session's
record, and never dismisses an ad-hoc quick rest. A restore replaces the
world, so it ends whatever clock was running.

> Banking a leftover session called `end()` unguarded, which nils the clock
> and — via the durable record's remove-on-nil write — erased the RUNNING
> workout's relaunch recovery. A discard from Today cleared the record but
> left the session's orphaned Live Activity alive, and the snapshot outranks
> the record on adoption, so the discarded stopwatch came back anyway.

### INV-UNSTARTED-HAS-NO-DURATION
*platforms: native · unverifiable*

A session that was never started reports no start time, so completion writes no
Health workout rather than inventing a duration.

### INV-BACK-KEEPS-WORKOUT-RUNNING
*platforms: native · unverifiable*

Back is navigation, not workout state. It saves the open session and returns
to Today without pausing or ending the workout clock or rest timer. Today
continues to show the active elapsed clock; pause and end are explicit controls.

> Calling this action Later, then replacing the clock with a play icon and
> "Resume session," made a running workout look paused even though the timer
> owner had not changed state.

### INV-THEME-CHANGE-KEEPS-TIMERS
*platforms: native · unverifiable*

Changing the theme restyles the app and never changes workout state. The rest
countdown and the workout clock are owned above the view the theme rebuilds, so
a running rest keeps counting, the workout screen shows its remaining time when
it reopens, and the watch and the foreground reconcile update that same timer.
The iPhone interaction test `test27RestCountdownSurvivesThemeChange` checks it.

> `RootView` owned both timers as view state, and a theme change rebuilt
> `RootView`, so it replaced them. The clock recovered from its durable record.
> The rest timer came back idle: a lifter who changed the theme between sets
> saw "Rest 5:00" in place of the countdown, while the Live Activity and the
> "Rest over." notification kept counting without it.

### INV-SESSION-ALWAYS-ESCAPABLE
*platforms: web*

A session can always be discarded from inside itself, not only from Today, and
the confirmation names how many logged sets would be lost. Discarding never
touches banked history or the program schedule.

### INV-BANKED-SETS-CORRECTABLE
*platforms: core, web*

A banked session's performed record can be corrected afterward — set status,
weight, reps, and timed holds — from the session detail on both clients (the
native editor is the same contract, hand-verified). Corrections are DRAFTS:
nothing touches the stored record until an explicit commit (Done/Save, or
leaving the screen), so a half-typed number is never banked, and a field
still reading the stored value's display form is not an edit. A correction
applies only the fields it provides and only sane values (a blank, negative,
or non-numeric entry keeps the stored value), never touches flags, warm-up
state, load semantics, or the planned prescription, and only strength and
timed rows are correctable — keyed on set DATA when the library entry is
gone, so a restored cardio record cannot grow a weight×reps editor. The
status cycle is the shared `nextCorrectionStatus` order. The corrected
history is what charts, recalls, exports, and prior-best evidence read; the
grading stashed at bank time is not re-run, and milestones are neither
invented nor revoked by an edit.

> A set the lifter performed but never ticked, or a weight banked at the
> stale plan, was uncorrectable — and the wrong record then fed every
> downstream surface, including the next prescription's performed-base
> evidence.

### INV-PROPAGATION-IS-OPT-IN
*platforms: native · unverifiable*

Applying reps or weight to the remaining planned sets are two independent
opt-ins, both off by default. Opening a set to add a body flag rewrites nothing.

---

### INV-PROGRESSION-RIDES-PERFORMED
*platforms: core*

A clean cycle advances the base from what was **performed**, not the stale
programmed number. The grade fires at the Peak, whose top set is
base-multiplied by design, so the performed weight feeds the base as its
overshoot **ratio** over its own plan — only above plan, only past the same
half-step tolerance the grade uses, and never downward. A performance with no
recorded plan keeps the old advance exactly.

> A lifter in a kg-plate gym lands a stack above every lb prescription. They
> pulled 221.4 for the programmed 215 all cycle, graded clean — and the next
> cycle prescribed 225: the +10 increment applied to a number they had not
> lifted in a month, handing back +3.6 real. The base now rides what the bar
> actually carried.

### INV-NEEDLE-ALWAYS-MOVES
*platforms: core*

The needle moves every cycle: weight when a clean jump is earnable, **volume
when it is not**. A held wave cycle adds one set to the next volume rotation
(load and peak keep their shapes), derived from the persisted stall alone so
the Home card and the created session agree by construction; a clean grade
resets the stall and returns the volume with the weight jump. The stall→deload
ladder is intact underneath. `maximumAddedSetsPerRotation` is honored as the
**rotation-wide budget** it is: stalled slots rank in stable program order and
receive one set each until the budget is spent — four stalled lifts under a
budget of one add one set, not four — and zero turns the fallback off.
Increment size stages by headroom on two axes. Against the **logged** prior
best (rep-ceilinged samples logged **before** the graded session, so a long
back-off set cannot fake a ceiling and out-of-order banking cannot see the
future): a logged drawdown rebuilds in clean 10 lb-class jumps (change plates
are noise), a **standing** prior best being closed back in on earns half-step
increments at the program's own grid (`roundingLb / 2`), and a fresh log
rising through its own all-time best never reads as at-max — it stays
standard. And against the lifter's **own current estimated max**: a total-bar
base at or below 85% of it reads rebuild outright — a young log's prior best
rises with every cycle, so the drawdown test never fires for the rebuilding
lifter it exists for, but base-to-capability headroom is visible right now (a
226 base under a 278 estimate is a rebuild in progress, whatever the
bookkeeping says). The axis is barbell-only: rebuild jumps are +10 lb plate
classes, which dumbbell and machine steps never inherit, and it stands down
once the base crosses 85% of capability.

> The lifter's own rule, layered: "the goal is to move the needle with volume
> progression or weight progressions … if I can't make a 10# jump the change
> should be a volume increment … I'll get there fast and then need change
> plates to make smaller and smaller gains but we're not there right now."

### INV-WINDOW-BEFORE-LOAD
*platforms: core*

Double progression moves reps **or** load in an exposure, never both. For
every input, including a slot whose stored window is incoherent: the rep
target rises only at a held load, and the load rises only with the rep target
held or dropped. Both rest on one narrow foundation: `repWindow` returns
`low <= current <= high` (`high` only when capped), and every branch of the
advance reads that clamped window rather than the stored fields, so no stored
combination can put the target outside the range the branches assume. The
failure that prompted the rule came from reading the stored fields directly.
Weaken that clamp and the load-step branch's reset can raise reps again. Both
suites sweep every window/target/increment combination rather than trusting
the argument; the pre-fix engine violated the rule in 1365 of them.

The prescription and the advance must also agree on **`capped`**, not only on
the endpoints. A slot with no loadable increment climbs past its window top,
so prescribing it a capped target while grading it against an uncapped one
means it can never satisfy its own grade: it is prescribed at the top, graded
against a higher number, and stalls forever with a climbing stall count. The
slot's loadability therefore reaches `ProgramEngine.plan` through
`LiftPrescriptionConfiguration.loadableIncrement`, not just the banking layer.
Reachable today via the coach's promote-vertical-pull, which creates a
bodyweight double-progression Pull-ups slot.

"Has a load step to earn" is one fact with **two** halves — a numeric increment
AND an identity that can hold external load — and every reader asks the same
owner for it (`Exercise.supportsLoadableIncrement` / `hasLoadStep`, mirrored).
Checking only the increment let a bodyweight slot accrue weight nothing
measures while its rep window went capped, which stops it progressing at all.
Downstream, an unloadable window's top is advisory: a target above it is
correct progress, not a misconfiguration, and a slot climbing there still has a
way to move the needle — so neither the editor's rep-range warning nor the
overview's "needs progression" flag fires on one.

The reachable path that was found: the window's endpoints are two
independently edited numbers, so a lifter can cross them. Read literally, a
crossed window (minimum 8, maximum 5) puts the target at the top of its own
range while it sits at the bottom, and one clean exposure of a slot showing
3×5 @ 80 returned 3×8 @ 85 — a 60% volume jump stacked on a load step, neither
earned. So the endpoints are also read as an **unordered pair** and the target
is clamped inside the result, which makes the number that is prescribed and
the number that is graded the same number. Swapping the ends preserves the
runway that was configured; collapsing the maximum up to the minimum would
leave a window with no runway at all, where every clean exposure adds load.
Stored endpoints are not rewritten — the crossed pair is the lifter's to
correct, and the editor already warns about it — and a window whose ends are
deliberately equal stays what it is, a fixed-rep linear slot. A slot with no
loadable increment is floored at the window bottom but never capped at its
top: reps are the only way it progresses, so it keeps climbing past the top
rather than being pegged one rep above it forever.

> The lifter's own report: "db bent over row had me at 80# 3x5 last cycle,
> this cycle has me at 85# and 3x8 — too much of a weight jump plus volume
> jump."

### INV-ADVANCE-BUYS-PLATES
*platforms: core*

An earned load advance must put more plates on the bar, not just a bigger
number on the card. An advance computed in label space can fail to: in a kg
rack, 215 and 225 both solve to the identical 2×20 kg stack, so a "+10"
prescribes the very plates the lifter already lifted — for a third straight
cycle. Two mechanisms hold the line, both total-bar only (the reasoning treats
the number as a bar-and-plates stack, which machines and dumbbells never get):

- **Prescription-time repair** (`honestBase`, applied through `planningBase`
  by the session builder, the resume comparison, and every preview surface, so
  they agree by construction): when the log shows the last earned advance
  failed to clear the RAW performed volume weight past the half-step
  tolerance, the plan is rebuilt as the performed stack's canonical grid label
  (`performedLabel`) plus the earned increment. Evidence is CYCLE-SCOPED: the
  repair reads the volume exposure from **before** the cycle being planned —
  a cycle's own banked week-1 (performed at the plan the repair produced, or
  at an honestly advanced base) must never feed the repair again, or every
  clean lifter's load and peak rotations would inflate by an unearned
  increment. Evidence is labeled under **the bar its own session used**, is
  matched slot-and-movement (a rotated variation never inherits the old
  exercise's log), and is windowed to the prescribed sets (bonus rows stay
  history-only). The result is capped at one increment above the stored base,
  floored at the stored base, and the repair stands down entirely for
  evidence more than one increment above the base or for a hand-set base
  (manual base edits and coaching rotations clear `lastIncrementLb`; holds
  and deloads already carry zero).
- **Future targets round physical mass**: `performedLabel` rounds a measured
  load to the nearest program step only when planning the next exposure. It
  never substitutes denomination classes and never overwrites performed work.
  For example, 265.46 lb rounds to a 265 lb planning anchor, not 275 lb.
- **Advance-time resync**: the graded advance rides the graded cycle's own
  performed volume exposure (its canonical label, under its own bar) upward —
  on **every** grade, not only success. A hold or fail zeroes
  `lastIncrementLb`, which disarms the repair; without the resync that would
  strand the stale label and re-prescribe the same plates yet again. Lighter
  volume evidence never drags a base down, and deload math then operates on
  the real number.
- **Bonus work arms catch-up**: a heavier completed working set the lifter
  ADDED past the prescription never touches grading (bonus rows stay
  history-only — they can neither pass nor fail a cycle), but as planning
  evidence it is an explicit signal, as deliberate as a hand edit. It lifts
  the plan by one staged increment (the step the lift's regime currently
  earns) above the stored base — clamped per cycle, so the base chases
  demonstrated capability without teleporting to one good day, and a
  hand-set base still switches everything off.

> "My 5×5 deadlift today still has me at 225 — this should be 235, or 232
> with kg plates." The 215→225 advance moved the label and zero plates; the
> next target is rounded mass 220 + 10 = 230 lb, resolved against the available
> rack before its physical load is stored.

### INV-WATCH-SYNC-PERFORMED-WORK
*platforms: native*

Watch ⇄ phone sync never loses a set the owner performed. Completed work on
one device beats a concurrent removal of that set or its exercise on the other:
the set comes back, with its performed values, and is listed for review. Work
performed as an exercise the other device has since swapped keeps its own
movement in a separate entry; it is never recorded as the new exercise. Only a
removal made after seeing the latest status removes performed work, and edits
that carry no work stay rejected.

### INV-WATCH-SYNC-CONVERGES
*platforms: native*

The phone and the watch end with the same merged session whatever order the
transport delivers operations in. Each device's operations apply in its own
sequence order, redelivery is a no-op, edits to different fields of a set both
survive, and concurrent edits to one field pick the same winner on both
devices by Lamport version, never by wall clock.

### INV-CSV-NO-FORMULA
*platforms: core*

The sets CSV is opened in spreadsheets, so no field it writes can run as a
formula. A field starting with `=`, `+`, `-`, `@`, a tab or a carriage return
gets a leading apostrophe, and any field holding a comma, quote, line feed or
carriage return is quoted. Free text (notes, exercise names, values from an
imported backup) is shown as text, never evaluated.

## Grading

### INV-BELOW-PLAN-IS-BELOW-PLAN
*platforms: core*

Propagating an edit changes the work about to be done, not the target the
session is graded against. A lighter session is saved as performed work and
still grades as below plan — otherwise the base weight could climb on work that
was never done.

---

## History charts

### INV-CHART-SPLITS-BY-ROLE
*platforms: web*

The progression chart separates main from complementary occurrences of a lift.
Main shows by default; complementary is opt-in and visually recessive.

> The same lift can hold a main slot on one day and a complementary slot on
> another at a lighter base. One line across both is a sawtooth between two
> unrelated progressions.

### INV-CHART-ROLE-EXCLUDES-EXTRA
*platforms: web*

Only a lift's **main** slots feed the main series. Unprogrammed work inside a
program session — and accessory work — is extra volume, not a main effort. An
entry with no role in a session with no program at all IS that lift's record
and stays main.

> A few light squats added to an upper day were charted as main and pulled the
> squat progression down to a weight never worked as a main lift.

### INV-VOLUME-KEEPS-ITS-OWN-SCALE
*platforms: web*

In the combined chart, tonnage never stretches the load axis that working
weight and estimated 1RM share.

### INV-CHART-ROTATION-FROM-SESSION
*platforms: core*

The rotation a charted point belongs to is a fact about the session. A slot's
own phase names it where the slot carries one; otherwise the session's program
tag does. Only a session logged outside a program is "Untracked". Every
rotation label the split view can produce has a chart colour.

> Only main and complementary slots ever carried a per-entry phase — accessory
> slots never have, and neither did entries logged before phase capture. Read
> from the entry alone, a session History's Rotations tab counted under
> "Cycle 2 · R3" collapsed into the untracked series on Charts, so most of a
> real training history looked like it belonged to no cycle at all.

### INV-PROJECTION-IS-THE-PERFORMED-RATE
*platforms: core*

A chart projection is the least-squares rate of the **performed** history,
extended forward. It is not a plan, not a target, and not what the program
engine will prescribe — programmed work has its own forward view
(`INV-PREVIEW-RUNS-THE-REAL-ENGINE`) and the two are allowed to disagree. A
downward trend projects downward; no projected value falls below zero. The
copy says "at this rate" every time.

> A forward line on a training chart is read as a promise. Every property here
> exists to keep it a description of what the lifter has already done: fitted
> from performed sets, honest about decline, and worded so it can never be
> mistaken for the program's intent.

### INV-PROJECTION-REFUSES-THIN-HISTORY
*platforms: core*

A projection needs at least four exposures spanning at least 21 days, on a
lift trained within the last 35 days. Otherwise there is no projection at all
— not a shorter or fainter one.

> Four sessions inside one week extrapolate to anything you like. A confident
> line through three points is the most misleading thing a chart can draw.

### INV-PROJECTION-DECLARES-ITS-FIT
*platforms: core*

Every projection reports how well its line describes the history it was fitted
from, and the UI shows it. A flat history is a perfect fit, not a division by
zero.

> A line drawn through noise still has a slope. Reporting R² is what stops that
> slope from reading as a finding.

---

## Training intervals

### INV-INTERVAL-IS-NOT-A-GAP
*platforms: core*

A day inside a declared rest, away, or active-recovery interval is never a
missed day: it never breaks a streak, never fires the spacing advisory, and
never counts as a training-frequency observation (the shorter-spacing trial
drops any session gap an excusing interval overlaps). A gap the lifter chose
must never read as a lapse.

> Before intervals existed, a two-week vacation read as "14 days since your
> last session" nagging and skewed the observed-spacing median the frequency
> trial banded against.

### INV-INTERVAL-KINDS-STAY-DISTINCT
*platforms: core*

The four interval kinds — deload, rest, away, active recovery — stay distinct
in storage, display, and grading; nothing collapses them into a generic
"break". In particular, deload does NOT excuse absence (deload days still
expect sessions), and only away spans trigger the re-entry suggestion.

> The kinds differ in whether load was applied, whether the body was
> recovering, and what the engine should do afterwards. A merged "break" type
> would have to pick one of those answers for all four.

### INV-RECOVERY-WORK-IS-OFF-PROGRAM
*platforms: core*

Work logged inside an active-recovery interval is real, banked history — and
explicitly off-program: it never feeds PR baselines, standalone-track
advancement, program progression, or coaching rotations/readiness. That
exclusion holds FOREVER, not just at bank time — an off-program session
never joins the prior-history PR baseline of later sessions, and never
completes a rotation or seeds a readiness comparison. Only active recovery
is off-program time; a session logged inside a rest or away span is
deliberate, ordinary training and grades normally.

> Recovery work is prescribed to be easy. Letting it set PR baselines or
> advance the schedule punishes the lifter for following the prescription.

### INV-INTERVAL-PRESERVES-SCHEDULE
*platforms: core*

Declaring, editing, or deleting an interval mutates nothing: the program's
cycle, rotation, and day pointer, track state, and banked history are
untouched. An interval only changes how the calendar is *read*. For rest,
away, and deload spans, rotation assessments and readiness are identical
with and without the interval; only the advisory reads (spacing, re-entry,
frequency trial) differ. An active-recovery span additionally removes the
sessions it covers from program grading — a read consequence of
INV-RECOVERY-WORK-IS-OFF-PROGRAM, never a mutation, and deleting the span
restores the ordinary reading.

> An interval that rewrote the schedule could not be safely deleted, and a
> mis-tapped kind would corrupt state instead of being a one-tap fix.

---

## Program lifecycle

### INV-CORRECTION-REBUILDS-DERIVED-STATE
*platforms: native, web*

Correcting a banked session rebuilds every derived record that can be
regenerated deterministically from the corrected canonical sessions — today,
the PR milestones of the lifts the correction touched. They are REGENERATED by
replaying history in order, never appended to, so a second rebuild reproduces
the same set and records the projection does not own (program notes, other
lifts) are untouched.

Program progression state is deliberately excluded: the grade that fired at
bank time was computed against a cursor no store recorded, so replaying it
would be a guess dressed as history. The correction surface says so rather
than implying the cursor followed the edit.

### INV-HISTORY-OUTLIVES-PROGRAM
*platforms: native*

Activating, suspending, creating, or deleting a program never deletes or
rewrites a completed session. Banked work keeps the program context it was
performed under, so history stays whole and comparable across every block.

### INV-PROGRAM-IS-A-FILTER
*platforms: web*

There is ONE global training history. A program scopes a view of it and never
owns a separate store: filtering history by block or by methodology narrows
the same series, an untracked session still belongs to all-time, and which
program happens to drive Today can never change what history draws. The
rotations matrix follows an explicit program choice for the same reason.

Native mirrors this rule in `ProgressionChartsView`/`HistoryView`; it is
registered for web because the hostless macOS suite cannot compile view code,
so only the web suite can verify it.

### INV-SWITCH-PRESERVES-CURSOR
*platforms: native, web*

Suspending a program is a pause, not a reset, and resuming it mutates
activation and nothing else. Its cycle, rotation, next day, per-slot stall
counts, and pending peak results are exactly where the lifter left them, and
no weight is re-derived or re-prompted. Switching never deletes a session,
rewrites a historical program tag, or resets a PR.


### INV-PROGRAM-PRESCRIBES-HISTORY-PROVES
*platforms: core*

Global capability is derived only from completed, performed work. The
shared history fold takes completed set samples and nothing else: a
program's base weight, a template's estimate, or a seeded starting load is
never an input, so a program-local estimate can never become global truth.
With no performed work there is no capability — the fold is empty, not
guessed.

### INV-EXERCISE-ID-FIRST
*platforms: native, web*

A non-nil exercise id resolves by id only. The name is the legacy input from
which a missing id is derived once (`StableID.exerciseLegacyID`), after
which slots, tracks, milestones, and session entries carry the id and are
matched on it; a name lookup is the fallback for records that predate
identity, never the primary key for records that carry one.

### INV-NEW-BLOCK-USES-CURRENT-HISTORY
*platforms: native, web*

A new block seeds every slot from current global history through the training
anchor resolver — exact history first, then an explicit related-lift rule,
then the conservative catalog default — before it is ever activated. A lifter
who has already earned a weight is never asked to type it again.

---

## Coaching

### INV-BLOCKED-FLOOR-IS-SURFACED
*platforms: core*

A volume floor the coach cannot raise — no policy-compatible exercise fills the
pattern, or every candidate day is technique/explosive — is always reported as
a blocked `hold` recommendation naming the reason. It is never dropped from the
report, including when the rotation's added-set budget is already spent; only
fillable-but-unbudgeted floors wait silently. A budget of 0 remains the
athlete's full opt-out of capacity management.

> A `continue` past an unfillable pattern left the floor unmet forever with
> nothing on screen to say so — the athlete's weakest movement was the one the
> coach was quietest about.

### INV-COACH-PROPOSES-ONLY-APPLIABLE
*platforms: core*

The coach never proposes a change whose Apply is guaranteed to fail. Capacity
`addPattern` additions gate on the snapshot's `patternsWithAvailableExercise`,
and max-effort weekly rotations gate on the slot's `rotationCandidateAvailable`;
both are derived by the client from the same resolver Apply uses, under the
program's equipment policy. When the caller does not say (a legacy snapshot),
the engine proposes as before.

> A freeWeightsOnly program whose only vertical-pull candidates were machines
> was offered the same impossible plan every rotation, and Apply threw every
> time.

### INV-RECOMMENDATION-ID-IS-PORTABLE
*platforms: core*

A recommendation id is built from portable components only — the rule id, the
cycle/rotation evidence key, and the program slot id. It never embeds a session
id: that is an IndexedDB autoincrement on web and a UUID natively, and any
backup restore re-mints it. Identical training data yields the identical id on
both clients, so a dismissal or acceptance recorded in `coachingDecisions`
keeps matching after a restore. Staleness is guarded by the change payload
(`expectedBaseWeightLb`), not by the id.

> The max-effort rotation and linear-triples ids carried the newest session's
> id, so a dismissed prompt resurfaced after every backup restore and the two
> clients disagreed on the id for the same logbook.

---

## Ad-hoc activities (#166)

### INV-WOOD-WORK-USES-ONE-TIMELINE
*platforms: native, web*

An ad-hoc activity session — wood splitting is the first registered kind —
is a typed `WorkoutSession`: one completed, off-program session holding the
kind's canonical conditioning entry, one duration set, and the optional
`ActivityDetail` / `activity` record carrying the kind and its typed facts.
No parallel activity-history store exists; it may coexist with any number
of workouts on the same date and is never merged into or owned by a
program. A new kind is registered deliberately (`ActivityKind` /
`C.ACTIVITY_KINDS`, its seeded exercise, and a backup version bump
together), never inferred from an exercise name.

### INV-WOOD-WORK-IS-NOT-LIFTING-VOLUME
*platforms: core*

An activity contributes no barbell tonnage, e1RM, lifting PR, milestone,
or progression result. The seeded exercise's conditioning type is what
enforces this on both clients; the session-RPE workload
(`duration minutes × session RPE`, RPE 1.0–10.0) is a separate
arbitrary-unit value, never tonnage.

### INV-WOOD-WORK-DOES-NOT-GUESS
*platforms: core*

Every activity fact is user-entered only, never estimated from another
field, and a kind's typed facts attach only to that kind. The optional
typed facts — cords, rounds, pieces, strikes, RPE — live on the detail
record, where absence is preserved as nil through storage and backup.
Implement weight is the exception by storage, not by policy: its canonical
location is the session's conditioning `SetEntry.weightLb`, which is
non-optional, so an unrecorded weight banks 0 — the same "unloaded"
reading every other conditioning set carries — and is never inferred from
duration, cords, or anything else.

### INV-WOOD-WORK-ROUND-TRIPS
*platforms: native, web*

Every recorded activity field — the kind included — survives native/web
backup and restore without invention or loss, held by the v12 backup
contract (`activity` on a session) and the synthetic fixture. Duration and
implement load live only on the canonical conditioning set; the detail
record never duplicates them.

---

## Delivery

### INV-WEB-APP-SCOPE
*platforms: web*

The PWA is served from its own `app/` directory, addresses its assets
relatively, and keeps its manifest `start_url`/`scope` directory-relative so the
whole app can be remounted without editing it. Its offline shell precaches every
module under `app/js/`, and every path it precaches still exists — `addAll`
rejects atomically, so one stale entry stops the worker installing at all and
costs the app every bit of its offline support. The worker at the app's previous
root scope keeps
existing solely to retire itself: it unregisters, deletes only the legacy shells
it owns, serves nothing, and redirects nobody. Moving a stranded install to
`app/` is the job of the `display-mode: standalone` check in `web/index.html`,
which is the only thing that can tell a real install from a browser tab.

### INV-WEB-CACHE-OWNERSHIP
*platforms: web*

Every service worker deletes only the caches it owns, matched by name prefix.
`web/app/sw.js` owns `cadence-app-`; `web/sw.js` retires the legacy
`cadence-<build>` shells and explicitly excludes the app's prefix. Neither may
sweep `caches.keys()` unfiltered.

Reads follow the same rule: the app worker serves only from its own cache
(never a bare `caches.match`, which searches every cache on the origin), and it
caches only successful same-origin responses.

> Cache Storage is keyed by ORIGIN, not by scope, so `caches.keys()` returns
> every cache on the whole github.io account — including other projects
> published under it. The self-inflicted case is worse: `/cadence/app/` sits
> inside the retirement worker's `/cadence/` scope, so the first visit to the
> relocated app is itself a navigation that can activate the retiree *after* the
> app worker has populated its precache. An unfiltered delete wipes the new
> offline shell, and the installed worker will not re-run `install` to rebuild
> it — leaving the app with no guaranteed offline shell until the assets happen
> to be re-fetched online.

> The app was served from the Pages root before the product site existed. A
> home-screen install keeps that registration and its cache-first handler
> forever, so deleting the old worker would strand those installs on a stale
> shell, and replacing it with the site's own worker would hand them the
> marketing page as their app. An unlisted module is worse: the app deploys
> green and then fails in a gym with no signal.

### INV-TIMED-WARMUP-ACTIVITY
*platforms: native, web*

A completed timed cardio warm-up appears as completed activity in session
detail. Its duration and distance belong to that activity. Warm-ups alone
cannot advance a program or earn lifting volume. On iPhone, include completed
cardio when classifying an eligible Health export and totaling its distance.
Ignore planned and skipped rows, even if they have measurements.

> Treating a walk as a warm-up hid its completed count and dropped its miles
> from a mixed workout. Counting it as work instead could advance a lifting
> day without performing a lift.
