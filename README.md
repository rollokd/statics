<img src="assets/icon.svg" width="64" height="64" alt="">

# Statics

A macOS menu bar app that shows CPU, GPU, memory, network, storage and battery on Liquid Glass.

<img src="docs/images/app-column.png" width="310" alt="The dropdown, with a section for each of the six metrics">

- **One live menu bar item.** Choose what it shows, in which order and style.
- **One dropdown with all six metrics.** Point at a section for its card: temperatures, clock speeds, busiest apps and more.
- **24 hours of history**, kept only on your Mac.
- **Light on your Mac:** about 1% of one core with the dropdown closed, on an M2 Max.

It isn't released yet. The design is in [docs/spec.md](docs/spec.md), and [docs/worklog.md](docs/worklog.md) says what has been built, tested and tried.

## Build

Needs macOS 26 or newer on Apple silicon, and Xcode 27.

```
xcodebuild -project statics.xcodeproj -scheme statics -configuration Release -derivedDataPath build build
open build/Build/Products/Release/Statics.app
```

To run the tests, use `-configuration Debug` and replace the last `build` with `test`. `scripts/package.sh` makes a DMG for your own use. `scripts/release.sh` also makes the signed update feed, and needs the owner's signing key.

If Xcode asks for your GitHub password while fetching Sparkle, choose Deny. It isn't needed.

### Check it without clicking

Debug builds take arguments that drive the app and then quit. Run `build/Build/Products/Debug/Statics.app/Contents/MacOS/Statics` with one of these:

| Argument | What it does |
|---|---|
| `-check <folder>` | Opens, closes and steers the dropdown, prints PASS or FAIL and what VoiceOver would read, and saves pictures |
| `-cards <folder>` | Saves a picture of every card and settings tab. Add `-light YES`, `-solid YES` or `-strong YES` for other looks |
| `-switching <folder>` | Moves quickly between cards, and saves what each shows |
| `-sweep <seconds>` | Prints what moving between cards costs, at several speeds |
| `-others <seconds>` | Compares processor time of other users' processes with a full `ps` |
| `-styles <file>` | Draws every menu bar style |
| `-dump <seconds>` | Prints readings to compare with Apple's tools |
| `-hold column` | Opens the dropdown and leaves it open. Give a metric's name to open its card too |
| `-asleep <seconds>` | Acts as if the display were asleep |

Add `-data <folder>` to keep test runs out of your real history and settings, and `-height 620` to pretend the screen is short. `-pointer YES` makes `-check` move the real pointer, so leave the Mac alone while it runs.

To measure the cost, compile `scripts/meter.c` with `clang` and run it with a number of seconds and a process ID.

## Licence

[MIT](LICENSE). [Sparkle](https://sparkle-project.org), which installs updates, has [its own](THIRD_PARTY_NOTICES).
