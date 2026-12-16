<img src="assets/icon.svg" width="64" height="64" alt="">

# statics

A macOS menu bar app that shows CPU, GPU, memory, network, storage and battery on Liquid Glass.

It is early: the menu bar item and dropdown work, but readings are not in yet. The plan is in [docs/spec.md](docs/spec.md).

## Build

Needs macOS 26 or newer on Apple silicon, and Xcode 27.

```
xcodebuild -project statics.xcodeproj -scheme statics -derivedDataPath build build
open build/Build/Products/Debug/statics.app
```

Replace the last `build` in the first command with `test` to run the tests.
