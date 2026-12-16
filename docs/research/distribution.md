# Distributing statics: Homebrew, DMG, signing, updates, licences

Checked 16 December 2026 against primary sources, on macOS 27.3 with Homebrew 7.0.21.
Statements carry a source link. Anything marked **Inference** is my reasoning, and **Local check** is something I ran here.

## Answer

- **Just me:** build locally. Free, no Gatekeeper prompt.
- **A few technical friends:** a personal tap with a build-from-source formula. Free, but each person needs Apple's build tools.
- **Public:** pay 99 USD a year, then ship a Developer ID signed and notarized DMG. Use that same DMG in a personal tap cask.
- **`brew install --cask statics` from the official repo:** the same notarized DMG, plus a repo at least 30 days old and enough public interest (225 stars if the owner submits it).

There is no free way to get a notarized app as an individual. Using libIOReport and the SMC does not stop notarization: Stats does both and is notarized.

## Routes compared

Effort ratings are inference.

| Route | Cost | What the user sees | Effort |
| --- | --- | --- | --- |
| Build it yourself | Free | Opens normally | Lowest for you; needs Xcode |
| Tap formula, built from source | Free | One `brew install`, a compile, no Gatekeeper prompt expected | Medium; app is not placed in `/Applications` by default |
| Ad-hoc signed DMG, or tap cask of it | Free | Blocked; must use System Settings > Privacy & Security > Open Anyway | Low for you, high for users, and likely again on each update |
| Developer ID signed, not notarized | 99 USD/year | Blocked in the same way | Pointless: the fee already covers notarization |
| Notarized DMG | 99 USD/year | One "downloaded from the internet" confirmation, then Open | Medium once, then scripted |
| Tap cask of notarized DMG | 99 USD/year | As above, installed by one command | Small addition |
| Official cask | 99 USD/year | As above, shorter command | Small addition, but needs notability and review |

## What users see on macOS 26 and 27

| State of the app | First launch after download | Way past it |
| --- | --- | --- |
| No signature | Will not run on Apple silicon | Sign it, at least ad hoc |
| Ad-hoc signed | Blocked; offered Trash or Done | Open Anyway |
| Developer ID, not notarized | Blocked; not verified as free of malware | Open Anyway |
| Developer ID and notarized | Asked once to confirm opening | Click Open |

- Apple silicon does not run native arm64 code without a valid signature, though [an ad-hoc signature is enough](https://support.apple.com/guide/security/rosetta-2-on-a-mac-with-apple-silicon-secebb113be1/web).
- By default, software from outside the App Store must be [signed by an identified developer and notarized](https://support.apple.com/en-us/102445). Even then macOS asks for confirmation on first open.
- The bypass: try to open the app, go to System Settings > Privacy & Security > Open Anyway, enter the login password, confirm. The button lasts [about an hour after the attempt](https://support.apple.com/guide/mac-help/open-a-mac-app-from-an-unknown-developer-mh40616/mac). That page is the macOS 27 edition. The app is then saved as an exception.
- The old Control-click shortcut [was removed in macOS Sequoia](https://developer.apple.com/news/?id=saqachfa).
- Managed Macs may [block overrides](https://support.apple.com/guide/security/gatekeeper-and-runtime-protection-sec5599b66df/web).
- Independent tests on [macOS 26.6.1](https://eclecticlight.co/2026/08/11/how-can-you-run-code-that-hasnt-been-notarised/) (secondary source) found that a quarantined ad-hoc app was directed to the Trash, the same app without quarantine opened with no warning, and unsigned code was blocked in every case. They did not test Open Anyway.
- **Local check:** on macOS 27.3 `spctl` rejects an ad-hoc signed test app. I did not launch it or photograph the dialogs.
- The [macOS 26](https://developer.apple.com/documentation/macos-release-notes/macos-26-release-notes) and [macOS 27](https://developer.apple.com/documentation/macos-release-notes/macos-27-release-notes) release notes announce no new notarization rule. The only Gatekeeper entry I found, in the 27 notes, is an `spctl` cleanup command. Absence from release notes does not prove nothing changed.

Quarantine is the marker macOS puts on downloads, and it triggers these first-open checks. A locally compiled app has none, which is why building it yourself avoids the prompts.

## Homebrew

### Official homebrew/cask

- Apps must [pass Gatekeeper without any bypass](https://docs.brew.sh/Acceptable-Casks#platform-compatibility-and-macos-security-protections). Homebrew's audit says ["all casks to be signed and notarized by Apple"](https://github.com/Homebrew/brew/blob/main/Library/Homebrew/cask/audit.rb).
- [Notability](https://docs.brew.sh/Package-Acceptance-Policy#notability): 30 forks, 30 watchers or 75 stars. If the repo owner submits it: **90 forks, 90 watchers or 225 stars**. Any one is enough.
- A repo under 30 days old is normally ineligible. Meeting the numbers does not guarantee acceptance, and exceptions exist.
- It also needs a homepage, active maintenance, and a [working `livecheck`](https://docs.brew.sh/Package-Acceptance-Policy#public-presence-and-maintenance) (automatic new-version detection).
- It must work on the latest major macOS.

### Policy changes and dates

| Date | Change |
| --- | --- |
| 12 Nov 2025 | [Homebrew 5.0.0](https://brew.sh/2025/11/12/homebrew-5.0.0/) deprecated unsigned casks and the `--no-quarantine` flag |
| 11 Jun 2026 | [Homebrew 6.0.0](https://brew.sh/2026/06/11/homebrew-6.0.0/) made people explicitly trust third-party taps |
| 30 Jul 2026 | [Leftover code removed](https://github.com/Homebrew/brew/pull/23363) for the "no longer available" `--no-quarantine` |
| 1 Sep 2026 | Disable date for casks failing Gatekeeper, for example [xit](https://github.com/Homebrew/homebrew-cask/blob/HEAD/Casks/x/xit.rb). A code search finds 594 files with this reason |
| 13 Sep 2026 | [Homebrew 7.0.0](https://brew.sh/2026/09/13/homebrew-7.0.0/) fully supports macOS 27; Intel drops to Tier 3 |
| 11 Dec 2027 | Third-party taps lose the old [`postflight` hooks](https://brew.sh/2026/09/13/homebrew-7.0.0/); until then they get warnings |

**`--no-quarantine` is gone.** Local check: 7.0.21 does not list it in `brew install --help`, and no option definition remains in its source. Casks from personal taps are quarantined too. Maintainers acknowledge that users can [remove the marker themselves with `xattr`](https://github.com/Homebrew/brew/issues/20755), but Homebrew will not offer it. Do not put that in our cask: it silently removes a security check on users' behalf.

### Personal tap

- A tap is a Git repo, normally `homebrew-tap`. [No Homebrew review](https://docs.brew.sh/Package-Acceptance-Policy#scope-and-third-party-taps), notability threshold or support applies.
- Homebrew does not enforce notarization there, but macOS still blocks an unnotarized, quarantined app.
- `brew install --cask OWNER/tap/statics` taps the repo and [trusts only that item](https://docs.brew.sh/Tap-Trust#installing-from-a-tap). Using the short name needs `brew trust` first.

### Build-from-source formula

- The official repo [does not accept formulae whose main output is a native `.app`](https://docs.brew.sh/Acceptable-Formulae#native-macos-applications). This works only in a personal tap.
- Users need [Xcode or the Command Line Tools](https://docs.brew.sh/Installation#macos-requirements).
- **Inference:** Homebrew's quarantine code covers casks, not formulae, and a local build gets an ad-hoc signature, so no Gatekeeper prompt should appear. Not tested end to end.
- **Inference:** the app lands in Homebrew's own folder, so Finder, Spotlight and launch-at-login need care. Whether Command Line Tools alone suffice depends on how statics is built; asset catalogs may need full Xcode.
- Taps can also publish prebuilt ["bottles"](https://docs.brew.sh/How-to-Create-and-Maintain-a-Tap). These might avoid both compiling and the prompt, but I have not tested that, and it would give users none of the assurance notarization provides.

## Apple Developer Program

- [99 USD per membership year](https://developer.apple.com/programs/whats-included/), or local currency. Individuals can enrol.
- It provides Developer ID certificates and [notarization](https://developer.apple.com/support/compare-memberships/). Apple's comparison table shows no notarization for free accounts.
- The free Personal Team is for testing on your own devices.
- [Fee waivers](https://developer.apple.com/help/account/membership/fee-waivers/) are for nonprofits, accredited schools and government bodies. The applicant must "not be an individual, sole proprietor, or single-person business". Being open source does not qualify.
- If membership lapses, [existing Developer ID apps still download and run](https://developer.apple.com/support/developer-id/). Once the certificate expires, new signing needs an active membership.
- **Inference:** an individual's certificate carries their legal name, which is visible in the signature. The Stats build shows this.

## Private APIs, notarization and the hardened runtime

Apple's [notarization requirements](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution) are Developer ID signing, hardened runtime, a secure timestamp, no debug entitlement, a 10.9 or later SDK, and valid entitlements. Private APIs are not on that list or in the [common problems list](https://developer.apple.com/documentation/security/resolving-common-notarization-issues). Apple states that notarization "is not App Review"; it scans for malicious content and signing problems.

**Local check, no code run:** I downloaded the [Stats 3.1.4 DMG](https://github.com/exelban/stats/releases/tag/v3.1.4), matched its checksum to the Homebrew cask, and inspected it:

- Signed with Developer ID, hardened runtime on, notarization ticket stapled; `spctl` reports "Notarized Developer ID".
- A binary links `/usr/lib/libIOReport.dylib` and imports `IOReport` functions.
- Its source also [talks to the SMC through IOKit](https://github.com/exelban/stats/blob/master/SMC/smc.swift).
- Its only hardened runtime exception is disabled library validation.

Library validation allows [Apple-signed libraries and those from the same team](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.security.cs.disable-library-validation). **Inference:** statics can therefore use libIOReport with no exception, and should not copy Stats' one.

The real risk is compatibility: Apple can change private APIs in any macOS release, so readings need to fail gracefully. **Inference:** plan on no Mac App Store version, since App Review has different rules. I did not research that route.

## Updates

| Method | How it behaves | Needs |
| --- | --- | --- |
| Homebrew only | Updated by `brew upgrade` | A new version and checksum in the cask per release |
| Sparkle | Checks, downloads and installs in the app | Update feed, an EdDSA signing key, a release step |
| "New version" link | App checks, user downloads | Very little |

- Sparkle recommends Developer ID and notarization "if possible", and [signs updates with its own EdDSA key](https://sparkle-project.org/documentation/). Back that key up.
- Sparkle will not let scheduled alerts [steal focus for Dock-less apps](https://sparkle-project.org/documentation/gentle-reminders/); it offers "gentle reminders" instead. This matters for a menu bar app.
- Sparkle and Homebrew can coexist. Declare [`auto_updates true`](https://docs.brew.sh/Cask-Cookbook) in the cask. `brew upgrade` then [compares the installed app's version](https://docs.brew.sh/FAQ#how-does-brew-upgrade-handle-apps-that-update-themselves) and skips it if it is already current. A link that only opens a web page does not count as auto-updating.
- Keep the app's version identical to the cask version, so that comparison works.
- Formulae should not self-update ([official repo rule](https://docs.brew.sh/Acceptable-Formulae#self-updating-software)); turn Sparkle off in any formula build.
- Homebrew [carries your first-open approval forward](https://github.com/Homebrew/brew/blob/main/Library/Homebrew/cask/upgrade.rb) only if the new version has the same signing identity. **Inference, with a local check:** an ad-hoc signature identifies one exact build, so users of an ad-hoc cask would probably have to approve every update. Developer ID avoids this.

## Licences

| Project | Licence | Copy code into an MIT app? |
| --- | --- | --- |
| [exelban/stats](https://github.com/exelban/stats/blob/master/LICENSE) | MIT | Yes, keep its notice (see warning) |
| [vladkens/macmon](https://github.com/vladkens/macmon/blob/main/LICENSE) | MIT | Yes, keep its notice |
| [context-labs/mactop](https://github.com/context-labs/mactop/blob/main/LICENSE), [asitop](https://github.com/tlkh/asitop/blob/main/LICENSE), [SMCKit](https://github.com/beltex/SMCKit/blob/master/LICENSE), [Hot](https://github.com/macmade/Hot/blob/main/LICENSE) | MIT | Yes, keep notices |
| [freedomtan/sensors](https://github.com/freedomtan/sensors/blob/master/LICENSE) | BSD-3-Clause | Yes, keep its notice |
| [aristocratos/btop](https://github.com/aristocratos/btop/blob/main/LICENSE) | Apache-2.0 | Yes: include the licence, keep notices, [mark changed files](https://www.apache.org/licenses/LICENSE-2.0) |
| [Sparkle](https://github.com/sparkle-project/Sparkle/blob/2.x/LICENSE) | MIT-style, plus bundled third-party notices | Yes, ship its licence file |
| [iGlance](https://github.com/iglance/iGlance/blob/master/LICENSE), [iSMC](https://github.com/dkorunic/iSMC/blob/master/LICENSE), [Ice](https://github.com/jordanbaird/Ice/blob/main/LICENSE) | GPL-3.0 | Learn only, unless statics is GPL-compatible |
| [smcFanControl](https://github.com/hholtmann/smcFanControl/blob/master/LICENSE), [MenuMeters](https://github.com/yujitach/MenuMeters/blob/master/LICENSE) | GPL-2.0 | Learn only, unless statics is GPL-compatible |

**Warning about Stats:** its [`Modules/Sensors/bridge.h`](https://github.com/exelban/stats/blob/master/Modules/Sensors/bridge.h) says it is "Based on" a MenuMeters file. MenuMeters is GPL-2.0, though that file itself [traces back to freedomtan's BSD-3-Clause code](https://github.com/yujitach/MenuMeters/blob/master/hardware_reader/applesilicon_hardware_reader.m). The MIT label may not cover everything there. For temperature sensors, start from the freedomtan original or write our own.

Copyright [does not cover ideas, procedures or methods of operation](https://www.copyright.gov/title17/92chap1.html) (US law). Learning which channels and keys exist, then writing our own Swift, is different from translating someone's code line by line, which may be a derivative work. iStat Menus is proprietary: take inspiration, not its icons, artwork or name.

**Suggestion (inference, not legal advice):** use MIT for statics, matching its closest peers, with a `THIRD_PARTY_NOTICES` file for any copied code. Choose a licence before publishing: without one, others get no general right to reuse the code.

## Recommended path

1. **Now:** build locally. Turn the hardened runtime on early so problems show up before release. Pick MIT.
2. **First testers:** share the source, or a tap formula if that proves simple. Skip ad-hoc DMGs except for people happy to use Open Anyway.
3. **Going public:** join Apple's programme. Script build, sign, notarize, staple and DMG. Publish on GitHub Releases and in a personal tap cask.
4. **With the first public release or soon after:** add Sparkle and `auto_updates true`. DMG users otherwise get no updates.
5. **At 225 stars, or 75 if someone else submits it:** propose it to the official cask repo.

## Not verified

- Exact dialogs on macOS 27 for each signing state, and Open Anyway end to end.
- A tap formula or tap bottle installing a menu bar app without prompts.
- Which Homebrew release first dropped `--no-quarantine` (only that it is absent in 7.0.21).
- Apple's developer forum answers on private APIs: the site blocked automated reading, so this report relies on Apple's documentation and the Stats inspection.
- Whether the statics name is free to use, and the local price of membership.
