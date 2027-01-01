# Record a problem on iPhone

Developer Mode is available in Debug and in internal builds compiled with
`CADENCE_DIAGNOSTICS`. Standard releases leave it out. Recording starts off.

1. Open **Settings → Developer Mode → Start recording** before reproducing the problem.
2. Use Cadence as usual. Tap the flag **Mark issue** on the active workout or
   plate calculator when something feels wrong. You can also mark the timeline
   from Developer Mode.
3. Return to **Settings → Developer Mode**. Look at the newest events first or
   filter to marked issues and warnings. If you're investigating an Apple Health
   export, wait for the result before stopping.
4. Choose **Stop recording → Review report**. Check the exact text before
   choosing **Share report**. The report includes the full retained timeline
   even if you filtered the list.
5. **Clear recording** and confirm to start fresh. Closing the app process also
   clears the recording. Backgrounding alone can leave it in memory.

## Reading the report

- The number is the order in which the phone recorded each event. The time
  after `+` is milliseconds from the start. Parentheses show a measured interval.
  The last 200 events remain available, plus the most recent marker and up to
  12 events before it. Gaps in the numbers mean older events rolled off.
- Tab taps, workout clock starts, set status changes, calculator mode changes,
  plate count edits, plate moves and bar inspection provide context. A marker
  identifies a moment to investigate. It cannot establish a cause.
- A foreground check runs about twice a second. A warning means the main actor
  resumed at least 250 ms after its deadline. The reported delay excludes the
  planned sleep. Debugger pauses and system scheduling can also cause delays.
- Watch timings cover processing an incoming batch on the phone through its
  local save. They exclude wireless transit. A batch can wait for the Watch
  session start to arrive.
- The phone's local session save and its optional Health export are separate.
  Export time measures the wait for the existing task after banking.
  An unconfirmed export may have succeeded. Check Apple Health before adding
  anything manually. See [Apple Health](../reference/apple-health.md).

The recorder uses fixed event names, relative times and sequence numbers.
The report adds the app version and build. It excludes names, weights, reps,
notes, health readings, motion samples, account or session identifiers, and raw
errors. Actions and timing can still reveal personal habits. Keep reports
private. Use synthetic reproductions for public issues and tests.

No report is automatically uploaded, sent to an AI provider or included in a
backup. A copy you share is controlled by its destination.
