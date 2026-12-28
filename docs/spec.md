# Statics v1 spec

Statics is a macOS menu bar app that shows CPU, GPU, memory, network, storage and battery. It has the information design of iStat Menus on real Liquid Glass. It is built for its owner first, then released as open source.

![The dropdown with a card open, in dark and light mode](images/panel.png)

Every picture shows the prototype with sample data. Where a picture and the text disagree, follow the text.

**Contents:** [Scope](#scope) · [Menu bar item](#menu-bar-item) · [Dropdown](#dropdown) · [The six metrics](#the-six-metrics) · [History](#history) · [Settings](#settings) · [First launch](#first-launch) · [Accessibility](#accessibility) · [Performance](#performance) · [Architecture](#architecture) · [Where readings come from](#where-readings-come-from) · [Release](#release) · [Build order](#build-order) · [Still open](#still-open)

Items marked **†** are defaults chosen while writing this spec. The owner has not reviewed them one by one.

## Scope

**Supported:** macOS 26 and newer, on Apple silicon.

**In v1:** one menu bar item, one dropdown with a hover card for each metric, 24 hours of history, and a small settings window.

**Not in v1**

- Separate menu bar items for each metric, and other panel layouts. Both are planned for v2.
- CPU, whole-Mac and battery wattage. GPU watts are included.
- The Wi-Fi name, the public IP address and accessory batteries.
- Weather, clock, fan control, a full sensor list and a theme editor.
- Intel Macs, macOS 15 or older, and the App Store.

**Privacy promise:** your readings never leave your Mac. Checking for updates is the only time Statics goes online, and it asks first. No reading needs admin rights or a permission prompt.

## Menu bar item

![Menu bar styles and battery states](images/menu-bar.png)

The top row is the default. The other rows show icons, no labels, one colour, other styles, and battery states.

One item holds several live readings. Clicking anywhere on it opens the dropdown.

| Metric | On by default | Styles, default first |
|---|---|---|
| CPU | Yes | Core bars, graph, percentage |
| Memory | Yes | Percentage, ring, bar |
| Network | Yes | Speeds, graph |
| Battery | Yes | Battery with number, battery without number |
| GPU | No | Percentage, graph, watts |
| Storage | No | Percentage, free space, bar |

- **Order:** CPU, memory, network, battery, GPU, storage. People can reorder them.
- **Labels:** text by default (CPU, MEM, NET, GPU, SSD), reading top to bottom. Icons or none are the alternatives. The battery never has a label.
- **Graphs:** each bar graph sits in one outlined box with a faint fill.
- **Core bars:** one bar per core, coloured by core type.
- **Network speeds:** upload above download, at a fixed width so the item doesn't jump.
- **Colour:** on by default. In one-colour mode, efficiency cores are fainter.
- **Battery:** drawn to match macOS 27. The number sits inside without a % sign, and a bolt appears beside it while plugged in, even when full. It is yellow in Low Power Mode, and otherwise red at 20% or less. Draw it ourselves and include no Apple artwork.
- **Notch:** the default item is about 235 points wide. When part of it is hidden, the Menu Bar settings tab says how much and suggests what to do.
- **Nothing selected:** if every metric is off, show the Statics icon so the app can still be opened. †

Draw the item as one image. Only one-colour mode can use a template image, so colour mode must redraw when the menu bar switches between light and dark. Don't set a tooltip, because they can get stuck on macOS 27.

## Dropdown

A tall column shows all six metrics at once. Hovering a section opens a larger card to its left.

### Card behaviour

- **Opening:** the card opens immediately, and moving to another section switches it immediately.
- **Moving towards the card:** the pointer may cross other sections on its way left without switching. If it stops on one, that section opens after 140 ms.
- **Closing:** the card closes 250 ms after the pointer leaves both the section and the card.
- **Clicking a section:** keeps its card open until another section is clicked or the dropdown closes.
- **Graphs:** only graphs in the card respond to hover. Column graphs are display only.
- **Position:** the card lines up with its section but stays within the column's height. If there is no room on the left, it opens on the right. †
- **Short screens:** the column scrolls.
- **Closing the dropdown:** click outside it, click the menu bar item again, or press Escape.

A gear at the bottom of the column opens a menu with Settings, About and Quit. †

### Glass

- Each surface is **one sheet** of regular Liquid Glass. Cards inside it are translucent fills, never more glass.
- A tint sits under the glass at 22%: near black (7% white) in dark mode, white in light mode.
- Light or dark follows the Mac.
- Nothing animates on each update. Animating the rings used about 25% of a core, against about 2% without.

### Sizes

| Part | Value in points |
|---|---|
| Column width | 272, plus 10 padding on each side |
| Card width | 380, plus 10 padding on each side |
| Outer corner radius | 30 |
| Section corner radius and fill | 20, primary colour at 5.5% |
| Space between sections, and between card and column | 8 |
| Section padding | 11 in the column, 16 in the card |
| Graph height | 64 for CPU and 46 for the others in the column, 92 in the card |
| Type | SF Pro. Large numbers use SF Rounded, medium weight, with fixed-width digits |

### Colours

![Duo on the left, Mono on the right](images/colours.png)

Spectrum is the default, shown at the top of this page. Duo and Mono are the alternatives. Values are light mode / dark mode.

| Spectrum | Colour |
|---|---|
| CPU, performance cores | `#257DE0` / `#338CED` |
| Efficiency cores | `#00B894` / `#00A888` |
| GPU | `#6A4CE2` / `#9887EF` |
| Memory | `#F47230` / `#E76624` |
| Network | `#00B894` / `#00A888` |
| Storage | `#EE7FAC` / `#E24D8B` |
| Battery | `#008A17` / `#0AAC23` |
| Second and third series | Primary colour at 42% and 24% |

| Set | First series | Second series | Third series | Efficiency cores |
|---|---|---|---|---|
| Duo | `#0A6CFF` / `#3D8BFF` | `#E0417F` / `#F0568F` | `#7A5CF0` / `#8F74F5` | Same as third series |
| Mono | Primary at 82% | `#0A6CFF` / `#3D8BFF` | Primary at 42% | Primary at 42% |

The menu bar uses the same colours as the dropdown. On chips with a third core type, give it the set's third-series colour. †

## The six metrics

![The six cards](images/cards.png)

| Metric | In the column | Added in the card |
|---|---|---|
| **CPU** | Total %, clock speed, user and system graph, a ring per core | Average for each core type, temperature, top apps |
| **GPU** | Rings for usage, watts, temperature and clock speed | Usage graph, GPU memory, top apps |
| **Memory** | Used %, split into app, wired, compressed and available | Usage graph, pressure, cached files, swap, top apps |
| **Network** | Download and upload speeds with graph, connection type | Wi-Fi signal, link speed, local IP, today's totals, top apps |
| **Storage** | Space free, read and write speeds with graph | Used space, purgeable space, drive health, other drives, your apps |
| **Battery** | Charge, time left, 24-hour charge graph | Time off charger, Mac uptime, health, cycles, temperature, your apps |

### Rules for every metric

- **App lists** show the five busiest apps, with helper processes grouped under their app. They update only while that card is open. Going back to a card shows its last list, if it is under a minute old, until a new one arrives.
- **"Your apps"** is the title for storage and battery, because macOS only lets us see the user's own apps there.
- **A temporary gap shows a dash.** Never show 0 for a missing reading.
- **A reading this Mac can never provide is hidden.**

### Details

- **CPU clock speed** and **GPU watts** are estimates, and their help text says so. Clock speed read up to 14% high with several performance cores busy.
- **GPU temperature** shows a dash while the GPU is idle, because the sensor stops reporting.
- **Memory "Available"** includes cached files that macOS can reclaim. Total = app + wired + compressed + available.
- **Storage "free"** includes purgeable space, and the card shows the purgeable amount separately.
- **Time left** shows "Calculating" when macOS has no estimate yet. While charging, it shows the time until full. The menu bar has no room for the word, so it shows a faint "–:––". †
- **Plugged in but not charging** is its own state. Don't assume a plugged-in Mac is charging.
- **Off charger for** counts from when the charger was last unplugged, including sleep. While plugged in, the row reads "Plugged in for". †
- **Mac uptime** is the time since the last restart.
- **Wi-Fi signal** is Strong at -60 dBm or better, Fair down to -70, and Weak below that. †
- **Battery app use** is High from 1 W, Medium from 0.25 W, and Low below that. These are starting values to adjust with real data. †

### Other hardware †

- **No battery:** hide the battery everywhere, and move Mac uptime to the CPU card.
- **Several drives:** the startup drive is the headline, and the card lists up to three others. Speeds cover all physical drives together, not disk images.
- **Several connections:** show only the primary one. With a VPN, measure the physical connection so traffic isn't counted twice.
- **No connection:** show "Not connected" and dashes for the speeds.

## History

![History at different ranges, with a gap and a new install](images/history.png)

- **Kept:** CPU, GPU and memory usage, network and storage speeds, and battery charge. Everything else is live only. App names are never saved.
- **Detail:** one average and one peak per minute, for 24 hours.
- **Saved:** on the Mac every 5 minutes and on quit. A crash loses 5 minutes at most.
- **Ranges:** 1, 6, 12 or 24 hours, chosen on any card, used by all of them and remembered. Starts at 1 hour.

| Range | Each bar covers | Bars |
|---|---|---|
| 1 hour | 1 minute | 60 |
| 6 hours | 5 minutes | 72 |
| 12 hours | 10 minutes | 72 |
| 24 hours | 20 minutes | 72 |

- **Bars:** solid colour is the average, and a faint extension (32% opacity) reaches the peak. Battery shows charge only.
- **Mirrored graphs:** download and read go up, upload and write go down. Scale them to the busiest moment in view.
- **Hover:** the time replaces the middle label under the graph, and the figures replace the legend.
- **Gaps:** time asleep or with Statics closed stays empty, and hovering it says "Nothing recorded". A bar with some unrecorded minutes averages only the recorded ones.
- **New install:** the empty part of the graph says "Recording since 14:05".
- **Column graphs:** the last 44 updates, about 90 seconds at the default speed. Battery shows 24 hours in 30-minute bars.

## Settings

One window with three tabs. Changes apply straight away.

| Tab | Setting | Default |
|---|---|---|
| **General** | Open at login | Off |
| | Update every 1, 2, 5 or 10 seconds | 2 seconds, for the menu bar and dropdown |
| | Colour set: Spectrum, Duo or Mono | Spectrum |
| | Temperature unit | Same as the Mac |
| | Check for updates automatically (public builds) | Asked on first launch |
| **Menu Bar** | Metrics shown, their order and styles | See [Menu bar item](#menu-bar-item) |
| | Labels: none, icons or text | Text |
| | Colour, or one colour | Colour |
| **Dropdown** | Metrics shown and their order | All six |

![The prototype's menu bar settings](images/customise.png)

The Menu Bar tab follows this prototype, including the live preview. It has no notch warning, as macOS 27 lets people expand the menu bar and move items around. In the real app, update speed moves to General and the charging switch goes away. The other two tabs use standard macOS settings controls and have no mock-up.

**Ways to open settings**

- The gear at the bottom of the dropdown.
- A right-click on the menu bar item, with the same Settings, About and Quit menu. Developers reported that right-clicks don't always arrive on macOS 27, so the gear is the main route.
- Opening Statics again from Finder or Spotlight. This matters because macOS can hide menu bar items. †

## First launch

†

1. The menu bar item appears and the dropdown opens under it.
2. A small welcome card offers **Open at login**, off until chosen. Public builds also ask whether to check for updates.
3. Readings start at once, and history graphs say "Recording since".

There are no macOS permission prompts.

## Accessibility

None of this has been tested. Check it during the build.

**Keyboard**

| Key | Action |
|---|---|
| Up, Down | Move between sections. The card follows |
| Right or Return | Move into the card |
| Left | Move back to the column, unless the graph or range picker is using it |
| Tab | In the card, move between the graph and the range picker |
| Left, Right in the graph or picker | Step through bars or ranges |
| Escape | Close the card, then the dropdown |
| Command-comma | Open settings |

The selected section has a clear focus outline. There is no global shortcut in v1. macOS's own menu bar keyboard navigation should reach the item.

**VoiceOver**

- Each section reads as one summary, such as "CPU, 87 percent, 3.4 gigahertz".
- Graphs read their average and peak, and their bars can be stepped through.
- The menu bar item reads its visible readings as one sentence. Live updates are not announced.

**Display settings**

- **Reduce Transparency:** solid backgrounds.
- **Increase Contrast:** stronger borders, text, graph colours and peaks.
- **Reduce Motion:** cards appear without sliding.
- **Differentiate Without Colour:** text labels name the core types. Stacked and mirrored graphs separate their series by position.

## Performance

**Limits with default settings, measured on an M2 Max** †

| State | CPU, share of one core | Power |
|---|---|---|
| Dropdown closed | 2.5% or less | 20 mW or less |
| Dropdown open | 4% or less | Not limited |
| Display asleep | 0.1% or less | Not limited |

For comparison, the prototype's menu bar drawing used 1.7–2.0% of a core and 13–17 mW in most runs at 2 seconds. Taking the default readings added 0.03% and 0.1 mW. One of four runs reached 4.6% with many extra wakeups, and the cause is unknown. Find it during the build.

**Rules**

- Skip redrawing the menu bar item when nothing visible changed.
- Draw the dropdown only while it's open.
- While the display is asleep, stop updating the menu bar and take one reading a minute for history.
- In Low Power Mode, update every 5 seconds, or 10 if that is the chosen speed.
- Use one timer with 10% tolerance for all regular readings.

## Architecture

†

Use Swift, with SwiftUI for content inside an AppKit shell. The app has no Dock icon, is not sandboxed, and uses the hardened runtime from the first build.

```
Readers  →  Sampler  →  Live values  →  Menu bar item
                     ↘  History      →  Dropdown and cards
```

| Part | Job |
|---|---|
| **Readers** | One per source. Each returns a value or "unavailable", never a made-up 0. Private Apple features stay behind this boundary |
| **Sampler** | Owns the timer. Decides what to read and when, off the main thread |
| **Live values** | The latest reading and the last 44 updates for each metric |
| **History** | Minute averages and peaks, saving, and grouping into bars |
| **Menu bar item** | Draws the image, skips unchanged ones |
| **Panel presenter** | The only part that knows how macOS 26 and 27 differ when opening and closing the dropdown |
| **Settings** | Stored in user defaults |

**Choices that are costly to change later**

- **Core types are a list**, not fixed efficiency and performance fields. M5 and newer chips name them differently, and some have three.
- **The dropdown is a borderless, non-activating `NSPanel`** that can receive keyboard input.
- **Opening it:** macOS 27 uses the status item's `expandedInterfaceDelegate`, and every close goes through the session's `cancel()`. macOS 26 uses the button's action. The macOS 27 route was not tried in the prototype.
- **Readers run through a protocol**, so tests and previews can use sample data.

**How often to read**

| Reading | When |
|---|---|
| CPU, GPU, memory, network, storage speeds | Every update, only if the item, the dropdown or history needs them |
| Battery charge | When macOS reports a change, and once a minute. With every update while macOS has no time estimate |
| Free space | Once a minute, off the main thread |
| App lists | Every update while that card is open |
| Temperatures, clock speeds, Wi-Fi details | Every update while the dropdown is open |
| Battery health, drive health | Once a day |

For history, GPU and memory need at least one reading a minute. CPU, network and storage come from running totals, so one a minute still gives a correct average.

## Where readings come from

All of these worked without admin rights on one M2 Max with macOS 27.3. The research reports hold the method, measurements and limits: [CPU, GPU and memory](research/cpu-gpu-memory-readings.md), and [network, storage and battery](research/network-storage-battery-readings.md).

| Reading | Source | Watch out for |
|---|---|---|
| CPU usage | `host_processor_info` | Counters are 32-bit, so subtract with wrapping |
| Core types | `hw.perflevelN`, registry `cluster-type` | Don't assume an order |
| CPU and GPU clock speed | IOReport and `voltage-states` tables | Units differ by chip. Show nothing if the tables don't match |
| CPU and GPU temperature | SMC keys | Keys differ by chip. Ignore values of 10 °C or less |
| GPU usage and memory | `IOAccelerator` statistics | Usage can wrongly read 0. Cross-check with IOReport `GPUPH` |
| GPU watts | IOReport `GPU Energy` | Can read low on rapid on/off work. Read the unit label |
| GPU per app | `AppUsage` on GPU clients | Clients come and go between readings |
| Memory | `host_statistics64`, `vm.swapusage` | Compare the app, wired and compressed figures with Activity Monitor |
| Memory pressure | 100 minus `kern.memorystatus_level` | Only the normal level was seen |
| CPU, memory, disk and energy per app | `proc_pid_rusage` | The user's own processes only. Use `top` for the rest of memory |
| CPU for other users' processes | `coalition_info_resource_usage` (private) | Counts whole groups. Use `ps` where a group has several processes, and for all of them if the call is missing. `kernel_task` is the kernel's group minus launchd, and is left out if the call is missing |
| Network speed | `IFMIB_IFDATA` | **Don't use `NET_RT_IFLIST2`**, which wraps at 4 GiB |
| Network today | Our own running total | System counters start when the connection comes up |
| Network per app | One `nettop` sample at a time | Text output with no format promise. Hide the list if it can't be read |
| Wi-Fi signal and link speed | CoreWLAN | The network name needs Location access, so leave it out |
| Free and purgeable space | `URLResourceValues` | Took 55 ms. Volumes in one container share free space |
| Read and write speed | `IOBlockStorageDriver` statistics | Per physical disk, and cached reads don't appear |
| Drive health | `IONVMeSMARTInterface` | Show "Not available", never "Healthy", without data |
| Battery charge and time | `IOPowerSources` | -1 means macOS is still calculating |
| Battery health | `system_profiler` | Matches System Information |
| Battery cycles and temperature | `AppleSmartBattery` registry | Keys moved on macOS 27, so try both places |
| Time off charger | Power change events | On first launch, read macOS's power log in `/var/log/powermanagement` directly, newest day first. That takes under a second, where `pmset -g log` grew to 20 s. The same log fills in the charge graph for times Statics wasn't running |
| Uptime | `kern.boottime` | – |

IOReport, SMC, `nettop` and the registry keys are private or undocumented. They can break in any macOS update, so test each one on every beta.

## Release

Details are in [the distribution report](research/distribution.md).

1. **Personal build first.** Built locally, with no cost and no security prompts.
2. **Later:** join Apple's developer programme at 99 USD a year. The owner's legal name will be visible in the app's signature.
3. **First public release:** a beta DMG on GitHub Releases, without an Apple certificate, so people click "Open Anyway" once. After joining, a signed and notarized DMG, plus a personal Homebrew tap using the same file: `brew install --cask rollokd/tap/statics`.
4. **Updates:** Sparkle, with the owner's signing key backed up. The feed and every download are signed, and Statics refuses anything else. Without an Apple certificate, losing the key means everyone must reinstall by hand. Downloads are on the releases page of this repository. A version found by an automatic check waits in the menu and colours the gear, rather than opening a window. The Homebrew entry declares `auto_updates true`.
5. **Publishing:** the Release workflow in `.github/workflows/release.yml` tests every pull request. When `main` has a version with no release yet, it builds, signs and publishes that release. So releasing means merging a pull request that raises `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` and adds `docs/releases/<version>.md`. The signing key is the `SPARKLE_PRIVATE_KEY` secret of the `release` environment, which only `main` can use. `scripts/release.sh --publish` does the same from the owner's Mac.
6. **Later:** apply to the official Homebrew repository at 225 stars, or 75 if someone else submits it.

**Licence:** MIT, with a `THIRD_PARTY_NOTICES` file for any copied code. Don't copy from GPL projects. For temperature sensors, don't copy the Stats project's `bridge.h`, because its origin is unclear.

**Name:** "Statics" for now. Check trademarks and other Mac apps before release.

## Build order

†

Each step ends with something usable.

1. **Shell:** the menu bar item, the dropdown opening and closing on macOS 26 and 27, the gear menu, and the glass checks under [Still open](#still-open).
2. **Core readings:** CPU, memory, network and battery, with the default menu bar item. Check the cost against the limits.
3. **Full dropdown:** GPU and storage, all six sections, and live graphs.
4. **Cards:** hover behaviour, details and app lists.
5. **History:** recording, saving, ranges, peaks and gaps.
6. **Settings and first launch.**
7. **Accessibility:** keyboard, VoiceOver and display settings.
8. **Public release:** icon, signing, updates, DMG and tap.

**v1 is done when**

- All six metrics match this spec on an M2 Max with macOS 27, and on at least one Mac with macOS 26.
- CPU, memory and battery figures agree with Activity Monitor and System Settings.
- The performance limits hold over a full day.
- History survives quitting, sleep and a restart, and never shows invented data.
- Every part can be used with only the keyboard, and with VoiceOver.

## Still open

| Item | Needed by |
|---|---|
| Does the glass keep updating when windows move behind it on macOS 26? It did on 27.3. If not, use `NSPopover` | Step 1 |
| What does the macOS 27 battery look like when low? The red version is a guess, and 20% is hard to read. Needs a real screenshot | Step 2 |
| Do readings work on chips other than M2 Max, especially M5 and newer? | Public release |
| Are peaks too crowded at 24 hours with real data? If so, make them fainter there | Step 5 |
| The app icon | Public release |
| Trademark and name check | Public release |

## Where this came from

The decisions, their reasons and the throwaway prototype are in the owner's own notes, not in this repository.
