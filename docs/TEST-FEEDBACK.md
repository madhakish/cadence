# Which test should catch this failure?

A test earns its place in the edit cycle when its failure identifies a decision
the developer can fix. Put each rule in the cheapest test that exercises the
production decision. Reserve device tests for behavior that depends on Apple
frameworks, compiled resources, device geometry or a real interaction.

## Feedback order

1. Run `make test-equipment` for plate or artwork work. It uses Node alone,
   the JavaScript layout, its fixture shared with CadenceCore, and the iOS asset
   catalog. A 600 mm custom disc must clear the next exploded face. A missing
   steel face, mismatched native and web bytes, or a missing offline entry
   fails here. The Swift fixture test and image decoding still run separately.
2. Preflight runs that check, resolves the selected XCTest methods against
   source and checks workflow dependencies. A misspelled test cannot wait
   until after an Xcode build to report zero executions. Core parses the app
   and UI test sources before compiling the Swift tests.
3. Core and web run the domain, parity, image and browser tests. Verify plate
   arithmetic and timer transitions in deterministic tests first. A screenshot
   of 138.7 lb cannot establish that the solver chose the right combination.
4. Native validation covers production SDK compilation, the required phone
   and Watch interactions, and shipped-store migrations when relevant.
   The [required gates](CI-ACCEPTANCE.md) still determine merge eligibility.
5. For visual review add `visual-proof` once to a same-repository PR. CI reads
   the live label after `App build (macOS)` passes. A label added later checks
   that head's validation once. Manual dispatch remains available. Changing
   review status does not restart screenshots. Retry only a failed suite.
   The separate equipment comparison runs last for its three input paths.

## Cost and unique evidence

These are the 13 December 2026 [PR CI](https://github.com/madhakish/cadence/actions/runs/49162395318)
and [visual jobs](https://github.com/madhakish/cadence/actions/runs/49162395342)
for `f7a26cf6`. Times run from each job's start to finish. Parallel jobs
consume separate runner minutes. Queue delay is excluded.

| Check | Runner time | Failure that justifies this layer |
| --- | ---: | --- |
| Preflight | 0:28 | Invalid inputs, workflow or test selection. Equipment checks now run here too. |
| Core and web | 2:40 and 2:09 | Swift/JS disagreement, persistence and browser behavior. |
| Device build | 9:44 | Code builds in a simulator but fails against the production SDK. |
| [iPhone interactions](https://github.com/madhakish/cadence/actions/runs/49162395318/job/151236235524) | 18:44 | Tapping Done advances the wrong exercise, shifts the set, breaks a timed hold or makes the calculator inaccessible. |
| Watch smoke | 19:05 | A simulated phone update or Crown action fails through the Watch UI. |
| Studio | 13:44 | The composed plate loses tread, shadow or collar separation despite valid inputs. |
| Equipment and workout | 18:55 and 35:28 | A real sheet, keyboard, toolbar or pinned header obscures the controls. |
| 375 and 430 pt | 33:39 and 20:19 | A breakpoint hides a control or loses a unit. The 430 pt job was cancelled, so its time is partial. |
| 40 and 49 mm | 8:34 and 8:12 | Watch buttons overlap or leave the visible window at large text. |
| Historical baseline | 16:37 | Side-by-side review of the original UI. Low repeat value when baseline, harness and runtime are unchanged. |
| Web replay | 2:11 | The same synthetic session renders differently in the browser. It can retry from retained native artifacts. |

## Where to cut time next

The four required iPhone interactions took 321 seconds of 1,124 seconds.
The first test started 724 seconds after the job began. The remaining 79
seconds include result export and teardown. Measure
those phases separately before changing runner capacity or sharding again.

The eight optional Mac captures consumed 155 minutes 28 seconds combined,
including the partial run. At 100 simultaneous edits, runner capacity limits
feedback first. Only request this matrix when reviewing pixels. The most
expensive duplicate work to evaluate is the fixed historical build and the
three repeated UI journeys for plank, Done and accessible calculator input.
Reuse a result only after proving source, build, fixture, runtime, device,
text size, expected test IDs and screenshots match. An absent attachment,
skipped test or different configuration invalidates reuse.

For changes to this schedule, report time to first actionable failure, time to
the last required check and runner minutes separately. Compare like-for-like
heads and include cancellations. This single run establishes a baseline only.
