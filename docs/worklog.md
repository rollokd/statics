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
| 8. Public release | Draft icon, licence, DMG and updates. No Apple certificate or tap |

## Cost

Release build, updating every 2 seconds. CPU is a share of one core, and it shifts with the processor's clock speed, so runs vary.

| State | Limit | Measured |
|---|---|---|
| Closed | 2.5%, 20 mW | 0.6–1.1%, 2–6 mW |
| Column open | 4% | 1.5–2.7% |
| A card open | 4% | 2.3–3.4% |
| Display asleep | 0.1% | 0.04% |

Open figures leave out Apple's tools that the app lists run. `ps` adds about 0.4% on the CPU card. `nettop` adds about 10 ms per update on the network card, and `top` about half a second each minute on the memory card.

### Processor time of other users' processes

macOS counts processor time for each coalition, which is the group an app or background service runs in. Most services are alone in theirs, so `ps` is only asked about launchd and about shared groups that have done something, usually 15 to 30 processes out of about 340.

From `-others 40`, run three times: 21 ms of processor time an update, against 31 ms with a full `ps`. Both include reading our own processes. The tool itself went from 1.6% of a core to 0.4% with the CPU card open. The 20 busiest processes agreed with `ps` every time. Times vary between cores, so only compare figures from the same run.

`kernel_task` comes from the same counters: the kernel's coalition minus launchd, the only other process in it. `ps` never lists the kernel. Over two 36-second windows it agreed with `top`, which shows whole seconds.

The idea came from reading Mole's command-line tool, which reuses rows for idle coalitions. No code was copied, because Mole is GPL.

### Moving between cards

Shares of one core while switching four times a second, from `-sweep 12`. WindowServer draws the glass, and other apps use it too: it was at about 25% CPU and 4% GPU with only the column open.

| | Sliding between cards | Switching at once |
|---|---|---|
| Statics | 23% | 18% |
| WindowServer, CPU | 46% | 24% |
| WindowServer, GPU | 32% | 6% |
| Switches that showed an app list | 8 of 46 | 46 of 46 |

Drawing a new card takes about 40 ms of processor time, spread across SwiftUI's layout with no single slow part. At one switch a second, Statics uses 7% and Apple's tools 6%.

A two-hour run with the dropdown closed stayed at 1.1% and 1.9 mW, and memory stayed at 18 MB. History was saved every five minutes and read back without gaps.

The extra wakeups seen once in the prototype never came back.

## Readings checked

- CPU agreed with `top` to within a percent. Memory agreed with `vm_stat`.
- Battery cycles, battery health and drive health agreed with macOS's own figures.
- "Plugged in for" agreed with the power log.
- Not yet compared side by side with Activity Monitor.

## Updates checked

With a throwaway key, a separate bundle identifier and a local server:

- 0.9.0 updated itself to 0.9.1, both when quitting and from the Install button. History was saved first, and the new version opened by itself.
- A feed with one changed word was refused, and so was a download with one changed byte.
- Not yet tried from GitHub, or on a Mac that isn't this one.

## What we tried that didn't work

| Tried | What happened | Now |
|---|---|---|
| Opening from the button's action on macOS 27 | A second click didn't close it | Uses macOS 27's session, and closes when the second click is released |
| Closing on any release of the mouse button | Press and hold closed the dropdown as it opened | Only a press that began while it was open counts |
| Waiting for the save to finish on the main queue when quitting | The app hung, because that queue is blocked while quitting | The reply goes through the run loop |
| Reading the charger history at launch | 3.3% of a core and 160 mW for the first 30 seconds | Read when the battery card first opens, so it shows a dash for about 5 seconds |
| Listing every app with any activity | Idle apps at "0 KB/s", and our own tools as busy apps | There is a minimum, and our tools count as Statics |
| Reading VoiceOver text from the view objects | Nothing came back | Asks through the accessibility system from another thread |
| Setting a high-contrast appearance to test that look | SwiftUI ignored it | A debug argument switches the look on |
| Moving the real pointer by code to test hover | No movement arrived. A control program showed that no app gets it | Jumps in from outside, which does arrive |
| Trusting macOS's wake message to skip sleep in history | The timer can fire first, and would fill the whole sleep with one average | Each update compares the clock with the time spent awake |
| Clearing the app list just after switching cards | The new card was already drawn with the old list, so GPU showed memory in bytes as "379217085600%" until its own list arrived | Each list is kept with its metric. `-switching` checks it |
| Checking each card only after a few seconds | It hid the fault above | Cards are also pictured 0.05 s after a switch |
| Sliding from one card to the next | Two sheets of moving glass took six times the GPU time of switching at once | Only opening and closing a card slide |
| Starting the app list as soon as a card opens | Passing over the battery section started a six-second search of the power log | Lists wait 0.15 s and the search 0.3 s, and going back to a card shows its last list |
| Taking pictures of the dropdown with nothing behind it | The glass showed pale smears that are not on screen | Pictures are taken over a background |
| Asking macOS to make Statics active before showing a window | It refused, and Settings opened behind the app in use | The window is ordered to the front as well. `-check` tests it |
| Searching the power log with `grep` through a shell | `pmset` and `grep` appeared in "Your apps" on the battery card | Statics searches the log itself |
| Asking `pmset -g log` for the power log | The log grew to 362,000 lines in a week, mostly other apps' power assertions, and printing it took 20 s of processor time | Statics reads the last day's files itself and asks only for records that mention the charge: 0.8 s |
| Lightening the menu bar's colours by 28% | They looked faint and didn't match the dropdown | Same colours in both |

## Differences from the spec

- **Charger history** is looked up when the battery card first opens, not on first launch.
- **Card transitions** slide 36 points when a card opens or closes, unless Reduce Motion is on. Moving from card to card has no animation.
- **The readers have no shared protocol.** Views take plain values, so tests and pictures use sample data without one.
- **macOS 26** builds and has its own code path, but has never been run.
