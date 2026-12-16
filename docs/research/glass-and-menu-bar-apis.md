# Glass and menu bar APIs on macOS 27, 26 and older

Researched 2026-12-16 on macOS 27.3 (26C62) with Xcode 27.3 (27C47) and the macOS 27.3 SDK.

Each claim carries one of these labels:

- **[SDK]**: read in the 27.3 SDK headers or `.swiftinterface` files, or confirmed with a `swiftc -typecheck` probe. This proves an API exists and when, not how it looks or behaves.
- **[Apple]**: read in Apple documentation, guidelines or a session transcript.
- **[Forum]**: reported by a developer on Apple's forums. Not reproduced here.
- **[Inferred]**: my conclusion. Test it in the prototype.

No GUI app was launched, so **nothing about appearance, behaviour or speed was tested**.

## Recommendation

1. Support macOS 26 and 27 in v1. Both have the glass views. Only the code that opens and closes the panel differs.
2. Use an AppKit `NSStatusItem` that opens a borderless, non-activating `NSPanel`, with the content written in SwiftUI.
3. On macOS 27, open and close it through `expandedInterfaceDelegate`. On macOS 26, use the button's target and action.
4. Make the panel **one** sheet of regular glass. Draw cards as translucent fills, not as more glass.
5. Before building on this, check that the glass keeps updating when windows move behind it (see [Risks](#risks)). If it doesn't, use `NSPopover`.

## What each version allows

| | macOS 27 | macOS 26 | macOS 15 / 14 |
|---|---|---|---|
| SwiftUI `glassEffect`, `GlassEffectContainer`, `glassEffectID`, `glassEffectUnion` | Yes | Yes | No |
| AppKit `NSGlassEffectView`, `NSGlassEffectContainerView` | Yes | Yes | No |
| Click response on glass | SwiftUI `.interactive()`, AppKit `effectIsInteractive` | SwiftUI `.interactive()` only | No |
| `.glass` / `.glassProminent` button styles | Yes | Yes (`.glass(_:)` needs 26.1) | No |
| Corners that follow the container | `ConcentricRectangle`, AppKit `cornerConfiguration`, `GeometryProxy.concentricCornerRadii` | `ConcentricRectangle` only | No |
| Status item expanded-interface session | Yes | No | No |
| `MenuBarExtra` window style | Yes | Yes | Yes (macOS 13+) |
| `MenuBarExtra` hosted from an AppKit app (`NSHostingSceneRepresentation`) | Yes | Yes | No |
| `NSPanel`, `NSPopover`, `NSVisualEffectView`, SwiftUI `Material` | Yes | Yes | Yes |

All rows are **[SDK]**. Sources, relative to `MacOSX27.3.sdk/System/Library/Frameworks/`:

- `AppKit.framework/Headers/`: `NSGlassEffectView.h`, `NSStatusItem.h`, `NSStatusItemExpandedInterfaceSession.h`, `NSView.h`, `NSViewCornerConfiguration.h`, `NSVisualEffectView.h`
- `SwiftUICore.framework/Modules/SwiftUICore.swiftmodule/arm64e-apple-macos.swiftinterface`: glass, concentric shapes
- `SwiftUI.framework/Modules/SwiftUI.swiftmodule/arm64e-apple-macos.swiftinterface`: button styles, `MenuBarExtra`

Probe results:

- One file containing the panel, glass, the 27 delegate, the 26 button action and a material fallback type-checks with deployment targets 14.0, 26.0 and 27.0 in Swift 6 mode.
- Without availability checks, `glassEffect` fails at target 15, and `effectIsInteractive` and `expandedInterfaceSession` fail at target 26, as annotated.
- The delegate protocol is not marked main-actor. A main-actor class must conform as `@MainActor NSStatusItemExpandedInterfaceDelegate`, or Swift 6 rejects it.

### What macOS 27 adds to glass

- `effectIsInteractive` makes AppKit glass respond to clicks. It is off by default. **[SDK]** Apple says to keep it for controls, or for glass that contains interactive controls: "A little goes a long way." **[Apple]** ([WWDC26 289](https://developer.apple.com/videos/play/wwdc2026/289/))
- AppKit corners can follow the container's corners, with a minimum radius. **[SDK]** **[Apple]** (same session)
- I found no new SwiftUI glass type or modifier: the declarations are all marked 26.0, apart from the 26.1 button-style function. **[SDK]**

## Design guidance that constrains the prototype

### Glass on glass

- "Always avoid glass on glass." For things placed on glass, "use fills, transparency, and vibrancy for the top elements to make them feel like a thin overlay that is part of the material." **[Apple]** ([WWDC25 219](https://developer.apple.com/videos/play/wwdc2025/219/))
- Glass cannot sample other glass. Neighbouring glass shapes belong in one container so they share a sampling region. **[Apple]** ([WWDC25 310](https://developer.apple.com/videos/play/wwdc2025/310/), [WWDC25 323](https://developer.apple.com/videos/play/wwdc2025/323/))
- "Don't use Liquid Glass in the content layer." Use it sparingly, for controls and navigation. **[Apple]** ([HIG: Materials](https://developer.apple.com/design/human-interface-guidelines/materials))
- Don't add your own visual effect background inside a popover. **[Apple]** ([Adopting Liquid Glass](https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass))

Two layouts are therefore worth prototyping **[Inferred]**:

- **A (recommended): one glass panel, cards as fills.** This is what Apple's advice describes.
- **B: no glass panel, each card its own glass shape in one container.** The shapes are siblings, so this is not glass on glass. But it puts glass behind data, has less protection from a busy desktop, and costs more to draw. The guidelines argue against it.

Never combine them: glass cards on a glass panel is the case Apple rules out.

### Regular or clear

Use **regular**. The guidelines choose it when a component holds a lot of text, and name popovers as an example. Clear is for controls over photos or video, needs dimming behind it (35% dark over bright content), and must not be mixed with regular. **[Apple]** ([HIG: Materials](https://developer.apple.com/design/human-interface-guidelines/materials), [WWDC25 219](https://developer.apple.com/videos/play/wwdc2025/219/))

### Legibility and colour

- Put content in the glass view's `contentView`. Don't place glass behind it as a sibling, and don't rely on other subviews: their stacking order isn't guaranteed. **[SDK]** **[Apple]** ([WWDC25 310](https://developer.apple.com/videos/play/wwdc2025/310/))
- Large glass surfaces adapt to what is behind them but do not flip between light and dark. Small ones do. **[Apple]** ([WWDC25 219](https://developer.apple.com/videos/play/wwdc2025/219/))
- Tint only primary actions. Put colour in the content, which here means the graphs. **[Apple]** (same session)
- Use system colours, which have Increase Contrast variants, and check contrast in light and dark. **[Apple]** ([HIG: Accessibility](https://developer.apple.com/design/human-interface-guidelines/accessibility))

### Accessibility settings

| Setting | What the system does to glass | What we must do |
|---|---|---|
| Reduce Transparency | Makes it frostier and hides more of the background | Make card fills more solid |
| Increase Contrast | Makes it mostly black or white, with a contrasting border | Strengthen card borders, grid lines and graph colours |
| Reduce Motion | Tones down effects, removes elastic movement | Stop our own graph and panel animation |

The middle column is **[Apple]** ([WWDC25 219](https://developer.apple.com/videos/play/wwdc2025/219/)) and is automatic. The last column is **[Inferred]** from Apple's advice to test custom elements under these settings. SwiftUI exposes them as `accessibilityReduceTransparency`, `colorSchemeContrast` and `accessibilityReduceMotion`. **[SDK]**

People can also choose how clear or tinted glass looks system-wide. **[Apple]** ([HIG: Materials](https://developer.apple.com/design/human-interface-guidelines/materials)) In October 2025 an Apple engineer offered no way to detect that choice and advised against theme-specific code. ([thread 805589](https://developer.apple.com/forums/thread/805589)) Test the panel at both ends of the setting.

### Menu bar guidance

The guidelines say to show a menu, not a popover, unless the functionality is too complex for a menu. Live graphs meet that exception **[Inferred]**. They also say the system may hide menu bar items, so the app needs another way in, and that people should choose whether the item is shown. **[Apple]** ([HIG: The menu bar](https://developer.apple.com/design/human-interface-guidelines/the-menu-bar))

## Opening the panel

### How macOS 27 does it

Set `statusItem.expandedInterfaceDelegate`. AppKit then calls the app:

1. `statusItem(_:didBegin:)`: show the window.
2. `statusItemDidEndExpandedInterfaceSession(_:animated:)`: hide the window.
3. To close it yourself, call `statusItem.expandedInterfaceSession?.cancel()` and wait for the end call. Don't hide the window directly.

The header says to use this **instead of** toggling the window from the button's action, so the item takes part in keyboard navigation and menu tracking. Detecting clicks in other windows is still the app's job. Items with an `NSMenu` get no callbacks. **[SDK]** (`NSStatusItem.h`) The session may also be cancelled for you if focus moves. **[Apple]** ([WWDC26 289](https://developer.apple.com/videos/play/wwdc2026/289/), [delegate docs](https://developer.apple.com/documentation/appkit/nsstatusitem/expandedinterfacedelegate))

### Options

| | For | Against |
|---|---|---|
| **`NSPanel`** (recommended) | Full control of shape, size, position and animation. Uses the same content on 26 and 27. Suits several items in v2. | We write positioning, outside-click, Escape, full-screen and multi-display handling. Exposed to the stale-glass report. |
| **`NSPopover`** | Gets glass from the system. Handles outside clicks with transient behaviour. | System arrow and shape, so less like Control Center. Developers report toggle and animation problems on 27. |
| **`MenuBarExtra` with `.window`** | Least code. Apple says it does much of the session work for you. Works back to macOS 13. | Its initialisers offer only `isInserted`: no public way to open or close the window from code. Little control over the window. |

Availability and the missing open/close control are **[SDK]**. Popovers picking up glass is **[Apple]** ([Adopting Liquid Glass](https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass)), as is the `MenuBarExtra` statement ([WWDC26 289](https://developer.apple.com/videos/play/wwdc2026/289/)). The popover problems are **[Forum]** ([thread 832823](https://developer.apple.com/forums/thread/832823)). The rest is **[Inferred]**.

`MenuBarExtra` is the quickest way to try card designs, because the SwiftUI content can move to a panel later. It suits a prototype, not the final shell.

### Shape of the panel code

- Keep one small "panel presenter" with show, hide and dismiss. Only it knows whether the 27 session or the 26 button action is in use.
- Use a borderless, `.nonactivatingPanel` window with a clear background, and override `canBecomeKey` so keyboard input works. This compiles **[SDK]**; its behaviour on screen is untested.
- On 27, send every dismissal through `cancel()`. On 26, hide the panel directly.

## Known menu bar problems on macOS 27

All **[Forum]**. The 27.0, 27.2 and 27.3 release notes list no fix for any of them (the 27.1 notes URL returned 404).

| Problem | Last known state | Effect on us |
|---|---|---|
| Status item buttons got no hover events (FB23329983) | Reported fixed in 27 beta 5 | Low. Don't depend on hover. |
| `button.highlight(true)` does nothing (FB23330269) | The delegate restores the highlight for user clicks. Still no way to set it from code. | Opening by keyboard shortcut may show no highlight. |
| `occlusionState` no longer shows whether the menu bar is hidden (FB23349447) | Open in August | Can't use it to pause menu bar drawing. |
| No way to detect a touch outside a custom panel | Raised in August, no answer | A tap outside may not close it. Losing key status is an imperfect substitute. |
| Second left click doesn't close; right click and file drops don't arrive | June beta reports, Apple asked for samples, no fix stated | Put Quit and Settings inside the panel. Don't rely on right click. |
| Tooltip gets stuck on screen | Under investigation; still seen on late 27.3 builds, though rarer | Set no tooltip on the status item. |

Sources: [836113](https://developer.apple.com/forums/thread/836113) (first four, and tooltips), [832823](https://developer.apple.com/forums/thread/832823) (clicks and drops), [856187](https://developer.apple.com/forums/thread/856187) (tooltips).

On macOS 26, some items vanished because Control Center linked them to another, disallowed app. No supported fix is given. **[Forum]** ([thread 827337](https://developer.apple.com/forums/thread/827337))

## Cost of live graphs on glass

Apple gives direction but no numbers:

- The system does **extra work to update glass when the app updates regions around it**. Pay particular attention to views *under* glass. **[Apple]** ([Improving your app's rendering efficiency](https://developer.apple.com/documentation/xcode/improving-your-app-s-rendering-efficiency))
- A container joins distant shapes: a change between two grouped buttons updates both. **[Apple]** (same page)
- Too many containers, or too many effects outside containers, degrade performance. Limit how much glass is on screen. **[Apple]** ([Applying Liquid Glass to custom views](https://developer.apple.com/documentation/swiftui/applying-liquid-glass-to-custom-views))
- Grouped glass needs one sampling pass. **[Apple]** ([WWDC25 310](https://developer.apple.com/videos/play/wwdc2025/310/))
- Avoid translucency over content that changes often, and stop drawing when hidden. **[Apple]** ([Energy guide, 2016](https://developer.apple.com/library/archive/documentation/Performance/Conceptual/power_efficiency_guidelines_osx/UsingEfficientGraphics.html))
- `Canvas` may perform better for complex drawings with dynamic data, but gives no accessibility for individual elements. **[Apple]** ([Canvas](https://developer.apple.com/documentation/swiftui/canvas))

What follows for us **[Inferred]**:

- Layout A should be cheaper than B: one glass shape, with graphs drawn above it rather than beneath it. I found no Apple statement that drawing *above* glass is free.
- Redraw only when a new sample arrives, about once a second, not continuously. Redraw only the graph that changed.
- Stop all graph drawing while the panel is closed.
- Measure both our process and WindowServer, because window compositing happens there. Use Xcode's Flash Updated Regions to check what redraws.

## Supporting macOS 15 or 14

**What is lost [SDK]:** all Liquid Glass, glass buttons, concentric shapes and the 27 session. The menu bar item, panel, graphs and cards remain possible.

**What a fallback needs [Inferred]:**

- Replace the panel glass with `NSVisualEffectView` (`.popover` material, behind-window blending) or a SwiftUI `Material`. It gives a frosted blur without glass's light bending or edge highlights.
- Replace concentric corners with fixed radii, and glass buttons with bordered ones.
- Open the panel the macOS 26 way.

The code is small if it sits behind one "panel background" view and the panel presenter. The real cost is designing and testing a second look. Since the glass look is the point of the app, leave 15 and 14 out of v1 but keep those two seams. Whether the *metrics* work on 15 and 14 is outside this ticket.

## Risks

1. **Glass may stop updating behind a floating panel.** One developer reported that in macOS 26.2 a borderless, transparent window using `NSGlassEffectView` no longer updated as other windows moved behind it, though it worked in 26.0 and 26.1. The post has no replies. **[Forum]** ([thread 810314](https://developer.apple.com/forums/thread/810314)) This is almost our exact setup. **Test first**, on 26.x and 27.3. Fallback: `NSPopover`.
2. **Click to close on macOS 27.** Confirm that clicking the item again, clicking elsewhere, Escape, switching Space and full screen all close the panel once, without it reopening.
3. **Energy use is unmeasured.** A monitor that shows up in its own CPU graph would be embarrassing. Measure it in the prototype.
4. **Touch dismissal** has no known API for custom panels.
5. **Legibility** over bright, busy wallpapers needs checking with the three accessibility settings and both ends of the glass setting.
6. **macOS 26 is untested.** The research machine runs 27.3, so 26 needs a separate machine or virtual machine.
