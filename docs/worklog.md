# Work log

What was built, what was measured, and what didn't work. The commits hold the detail. Everything here ran on one M2 Max MacBook with macOS 27.3.

## Where it stands

| Step | State |
|---|---|
| 1. Shell | Done. Clicks tested by hand |
| 2. Core readings | Done |
| 3. Full dropdown | Done |
| 4. Cards | Done. Hover tested with the real pointer, moved by code |
| 5. History | Done. Not yet run for a full day |
| 6. Settings and first launch | Done. "Open at login" has never been switched on |
| 7. Accessibility | Built. VoiceOver text and looks checked from inside the app, never with the system settings on |
| 8. Public release | Draft icon, licence and a local DMG. No signing, updates or tap |

## Cost

Release build, updating every 2 seconds. CPU is a share of one core, and it shifts with the processor's clock speed, so runs vary.

| State | Limit | Measured |
|---|---|---|
| Closed | 2.5%, 20 mW | 0.6–1.1%, 2–6 mW |
| Column open | 4% | 1.5–2.7% |
| A card open | 4% | 2.3–3.4% |
| Display asleep | 0.1% | 0.04% |

Open figures leave out Apple's tools that the app lists run. `ps` adds about 1% on the CPU card. `nettop` adds about 10 ms per update on the network card, and `top` about half a second each minute on the memory card.

A two-hour run with the dropdown closed stayed at 1.1% and 1.9 mW, and memory stayed at 18 MB. History was saved every five minutes and read back without gaps.

The extra wakeups seen once in the prototype never came back.

## Readings checked

- CPU agreed with `top` to within a percent. Memory agreed with `vm_stat`.
- Battery cycles, battery health and drive health agreed with macOS's own figures.
- "Plugged in for" agreed with the power log.
- Not yet compared side by side with Activity Monitor.

## What we tried that didn't work

| Tried | What happened | Now |
|---|---|---|
| Opening from the button's action on macOS 27 | A second click didn't close it | Uses macOS 27's session, and closes when the second click is released |
| Closing on any release of the mouse button | Press and hold closed the dropdown as it opened | Only a press that began while it was open counts |
| Waiting for the save to finish on the main queue when quitting | The app hung, because that queue is blocked while quitting | The reply goes through the run loop |
| Reading the charger history at launch | 3.3% of a core and 160 mW for the first 30 seconds | Read when the battery card first opens, so it shows a dash for about 5 seconds |
| Listing every app with any activity | Idle apps at "0 KB/s", and our own tools as busy apps | There is a minimum, and our tools count as statics |
| Reading VoiceOver text from the view objects | Nothing came back | Asks through the accessibility system from another thread |
| Setting a high-contrast appearance to test that look | SwiftUI ignored it | A debug argument switches the look on |
| Moving the real pointer by code to test hover | No movement arrived. A control program showed that no app gets it | Jumps in from outside, which does arrive |
| Trusting macOS's wake message to skip sleep in history | The timer can fire first, and would fill the whole sleep with one average | Each update compares the clock with the time spent awake |
| Clearing the app list just after switching cards | The new card was already drawn with the old list, so GPU showed memory in bytes as "379217085600%" until its own list arrived | Each list is kept with its metric and cleared before the switch. `-switching` checks it |
| Checking each card only after a few seconds | It hid the fault above | Cards are also pictured 0.25 s after a switch |
| Lightening the menu bar's colours by 28% | They looked faint and didn't match the dropdown | Same colours in both |

## Differences from the spec

- **Charger history** is looked up when the battery card first opens, not on first launch.
- **Card transitions** slide 36 points unless Reduce Motion is on, then they only fade.
- **The readers have no shared protocol.** Views take plain values, so tests and pictures use sample data without one.
- **macOS 26** builds and has its own code path, but has never been run.
