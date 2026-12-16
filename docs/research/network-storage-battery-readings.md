# Network, storage and battery readings without admin rights

Researched 2026-12-16 for an unsandboxed Swift menu bar app, distributed outside the App Store, with no admin helper.

## How to read this

- **Measured**: a small probe ran on an M2 Max MacBook Pro, macOS 27.3 (26C62), Xcode 27.3 SDK, as the normal user.
- **Read**: taken from an SDK header, Apple's docs, Apple's published source, or another app's source.
- **Inferred**: our conclusion, not directly tested.

Limits that apply to everything below:

- Probes were ad-hoc signed command-line programs started from a terminal, not a signed `.app`. Privacy permissions can be credited to the parent app, so recheck the prompts in the real bundle.
- Nothing was run on macOS 26 or earlier. Version claims for those come from headers and source.
- The newest kernel source Apple had published was `xnu-12377.121.6` (macOS 26). No macOS 27 source was available; 27 behaviour is from measurement.
- No prompt was triggered or accepted. No public-IP service was contacted.

## Summary

| Reading | Available? | Use this | Apple documents it? | Prompt | Trust | Measured on 27.3 |
|---|---|---|---|---|---|---|
| Upload/download speed and totals | Yes | `sysctl` `IFMIB_IFDATA` | Header only | None seen | High | Yes |
| Connection type | Yes | `NWPathMonitor`, SystemConfiguration | Yes | None seen | High | Yes (Wi-Fi only) |
| Wi-Fi signal, link rate, channel | Yes | CoreWLAN | Yes | None seen | High | Yes |
| Wi-Fi name | With permission | `CWInterface.ssid()` | Yes | **Location** | High once granted | Only the refusal |
| Local IP | Yes | `getifaddrs` | Yes | None seen | High | Yes |
| Public IP | Only by asking another machine | Web lookup, opt-in | n/a | None for a web lookup | Medium | No, on purpose |
| Network per app | Yes, unofficially | `/usr/bin/nettop` | Man page; not an API | None seen | Medium | Yes |
| Disk used/free/purgeable | Yes | `URLResourceValues` | Yes | None seen | High; purgeable is an estimate | Yes |
| Disk read/write speed | Yes | `IOBlockStorageDriver` statistics | Header | None seen | High, per physical disk | Yes |
| Disk health (SMART) | Internal SSD yes | `IONVMeSMARTInterface` | Header | None seen | Medium/high | Yes (internal only) |
| Disk activity per app | Own apps only | `proc_pid_rusage` | Header only | None seen | High for your own processes | Yes |
| Charge, charging state | Yes | `IOPowerSources` | Yes | None seen | High | Yes (on battery only) |
| Time remaining | Yes | `IOPowerSources` | Yes | None seen | Low: an estimate | Yes (to empty only) |
| Battery health | Yes | Registry, or `system_profiler` | No | None seen | Medium | Yes |
| Cycle count | Yes | Registry `CycleCount` | No | None seen | High | Yes |
| Battery temperature | Yes, key moved | Registry, battery **pack** | No | None seen | Medium | Yes |
| Energy per app | Partly | `ri_energy_nj`, or `top` | Header only | None seen | Medium | Yes |
| Accessory charge (AirPods) | Yes, unofficially | `IOPSCopyPowerSourcesByType` | No (private) | None seen | Medium | Yes |
| Past charge history | **No usable source** | Record it ourselves | n/a | n/a | n/a | Yes |

## Network

### Speed and totals: the usual API wraps at 4 GiB

Both [Stats](https://github.com/exelban/stats/blob/dade4d547ed59433cd486e638e407b572a0ab797/Modules/Net/readers.swift) and [btop](https://github.com/aristocratos/btop/blob/d6bc536030fb0485a0cc944f47a18ee61c258aa3/src/osx/btop_collect.cpp) read `sysctl` `NET_RT_IFLIST2`. Its struct has 64-bit fields (`if_data64` in `net/if_var.h`), which makes it look safe. It is not.

Measured by sending exactly 5 GiB over loopback:

| Source | Before | After | Result |
|---|---:|---:|---|
| `NET_RT_IFLIST2` | 263,406,592 | 1,355,857,920 | Wrapped at 2^32; rounded to 1 KiB |
| `getifaddrs` (`if_data`) | 263,406,592 | 1,355,857,920 | Wrapped at 2^32; rounded to 1 KiB |
| `IFMIB_IFDATA` | 263,406,788 | 5,650,825,989 | Correct; exact bytes |

Cause (read): for any process that is not an Apple platform binary, the kernel applies `x = (uint32_t)P2ALIGN(x, 1024)` to the byte counts ([`rtsock.c`](https://github.com/apple-oss-distributions/xnu/blob/xnu-12377.121.6/bsd/net/rtsock.c)). The same line is in the published kernels checked from `xnu-8019` (macOS 12) to `xnu-12377` (macOS 26), so expect the wrap there too. [`if_mib.c`](https://github.com/apple-oss-distributions/xnu/blob/xnu-12377.121.6/bsd/net/if_mib.c) does not apply it.

Use:

```c
int mib[6] = { CTL_NET, PF_LINK, NETLINK_GENERIC, IFMIB_IFDATA,
               if_nametoindex("en0"), IFDATA_GENERAL };
struct ifmibdata d; size_t len = sizeof d;
sysctl(mib, 6, &d, &len, NULL, 0);   // d.ifmd_data.ifi_ibytes / ifi_obytes
```

- The struct is in the public SDK (`net/if_mib.h`), but Apple does not promise this route will stay unmasked. Keep wrap handling: if a counter falls, do not plot a spike.
- A fall can mean a wrap, a restart, or an interface that was re-created. With `IFMIB_IFDATA` treat it as a reset and start a new baseline.
- Totals count since the interface came up, not "today". For daily totals, save our own running sum.
- Counters include packet overhead and local network traffic. A 1,614,781-byte download moved the counter by 1,746,266 bytes, with other traffic running.
- Show one interface (the primary) rather than a sum. With a VPN, the tunnel and the physical interface both count the same traffic (read: Stats halves the figure in its VPN mode).
- Divide by measured elapsed time, not the timer interval, and drop the first sample after wake.

### Connection type

`NWPathMonitor` and `SCNetworkInterfaceGetInterfaceType` both identified Wi-Fi with no prompt. `State:/Network/Global/IPv4` → `PrimaryInterface` gives the interface name. If a VPN is primary it is a `utun` interface, so look up the physical one separately. Ethernet, hotspot and VPN were not tested.

### Wi-Fi name

The SDK header for `CWInterface.ssid` says it is "not available unless Location Services is enabled and the user has authorized the calling app to use location services" ([CoreWLAN docs](https://developer.apple.com/documentation/corewlan/cwinterface/ssid())).

Measured without permission: network name, router ID and country code are `nil`. Signal, noise, link rate, Wi-Fi generation, channel and security type still work.

Side routes measured on 27.3 are closed: `ipconfig getsummary` gives a redacted name, the dynamic store gives an empty one, `system_profiler` gives redacted entries, and `networksetup -getairportnetwork` says it is not associated even while connected. There is no point building on these.

Design: default to showing "Wi-Fi". Ask for location only when the user clicks something like "Show network name". This needs `NSLocationWhenInUseUsageDescription` and `CLLocationManager.requestWhenInUseAuthorization()`. Whether a grant survives updates with an unstable signature was not tested; use a stable Developer ID.

### Local IP

`getifaddrs` returned the IPv4 and IPv6 addresses with no prompt. It reads local state only, so it should not involve [Local Network privacy](https://developer.apple.com/documentation/technotes/tn3179-understanding-local-network-privacy) (inferred).

### Public IP

macOS cannot know this for IPv4 behind a router. Options:

| Option | Trade-off |
|---|---|
| Web lookup | Simple. The service learns the user's IP, the time, and that they run the app |
| Our own endpoint | Same exposure, but to us; needs hosting and a privacy statement |
| STUN | Same exposure to the STUN server; more code |
| Ask the router (UPnP/NAT-PMP) | Nothing leaves the network, but often disabled, can be wrong behind carrier NAT, and would be expected to raise the Local Network prompt on macOS 15+ (inferred) |
| Read the local IPv6 address | No request at all, but only covers IPv6 |

Stats looks it up at `ip.mac-stats.com` by default. Recommendation: off by default, name the service in settings, fetch on network change rather than on a timer, and cache. With a VPN on, the answer is the VPN's address.

### Usage per app

No public API. Apple's DTS engineers point people at `nettop` and say there is no supported alternative ([thread 757294](https://developer.apple.com/forums/thread/757294), [thread 798055](https://developer.apple.com/forums/thread/798055); read through search summaries because the forum refused direct fetches).

`nettop` holds the private entitlement `com.apple.private.network.statistics` (measured with `codesign`), so we run the tool rather than call its framework:

```
/usr/bin/nettop -P -L 1 -n -k time,interface,state,rx_dupe,rx_ooo,re-tx,rtt_avg,rcvsize,tx_win,tc_class,tc_mgt,cc_algo,P,C,R,W,arch
```

Measured: one sample took about 15 ms, listed 33 processes including 12 belonging to other users, and reported exactly 5,368,709,120 bytes each way for the 5 GiB test, so it does not wrap.

Caveats:

- It counts connections that still exist. Short transfers between samples can be missed (inferred).
- Loopback is included; consider `-t external`.
- The output is text with no format promise. Parse defensively and hide the list if parsing fails.
- A forum user reported about 95% CPU when running it continuously. Take single samples, only while the panel is open.
- Traffic is credited to the process, so helpers need grouping under their app.

## Storage

### Used, free, purgeable

Measured on `/`:

| Source | Value |
|---|---:|
| Total (`volumeTotalCapacity`) | 994.66 GB |
| Free now (`volumeAvailableCapacity`, same as `statfs`) | 240.46 GB |
| Free incl. purgeable (`volumeAvailableCapacityForImportantUsage`) | 364.95 GB |
| Opportunistic (`...ForOpportunisticUsage`) | 314.96 GB |
| `CSDiskSpaceGetRecoveryEstimate` | 124.49 GB |

- Purgeable = important minus free now = 124.49 GB, which equals the recovery estimate exactly. Use the [documented keys](https://developer.apple.com/documentation/foundation/urlresourcevalues/volumeavailablecapacityforimportantusage) (macOS 10.13+).
- Purgeable is macOS's estimate. 124 GB here means "free" differs by half depending on definition. Show both and label them.
- The call took 55 ms. Run it off the main thread, about once a minute.
- APFS volumes in one container share free space. Group by container or the same space is counted twice.
- List disks with `mountedVolumeURLs(options: .skipHiddenVolumes)`. External and network disks were not attached, so not tested. For volumes without purgeable data, the important-usage key may be 0; fall back to free now (read: Stats guards for this).

### Read/write speed

Read `Statistics` → `Bytes (Read)` / `Bytes (Write)` on `IOBlockStorageDriver` (documented in `IOKit/storage/IOBlockStorageDriver.h`).

Measured with a 1 GiB uncached write then read (1,073,741,824 bytes): the driver counted 1,084,436,480 written and 1,090,805,760 read. The 1 to 2% excess is other activity and file system overhead.

- Counters are per physical disk, not per volume.
- They count from when the driver loaded, so they reset on restart or reconnect.
- Cached reads do not appear; this is real disk traffic.
- Disk images can appear as extra drivers. This Mac showed two, one idle.

### Disk health

`IOCreatePlugInInterfaceForService` with `IONVMeSMARTInterface` → `SMARTReadData`, from the public header `NVMeSMARTLibExternal.h`. Find devices with the registry key `NVMe SMART Capable`.

Measured on the internal SSD as a normal user: worked, no prompt. It returned no critical warning, 302 K (29 °C), 100% spare, 6% of rated life used, 0 media errors, 373 power cycles, 2,774 power-on hours and about 103 TB written.

- "Life left" is `100 - percentage used`. It is the drive's own wear estimate, not a failure forecast.
- The spare threshold read 99, with spare at 100. Do not build our own alarm on it; use the critical-warning flag.
- Many USB enclosures do not pass SMART through, and SATA needs a separate interface (read/inferred; not tested). Show "Not available", never "Healthy", when there is no data.

### Activity per app

`proc_pid_rusage` → `ri_diskio_bytesread` / `ri_diskio_byteswritten` (`libproc.h`, macOS 10.9+).

Measured: our test process was credited with exactly 1,073,741,824 bytes written. Scanning 1,033 processes took 2.2 ms. All 726 of the user's own processes were readable and **none** of the 307 others. The kernel enforces a same-user check ([`proc_info.c`](https://github.com/apple-oss-distributions/xnu/blob/xnu-12377.121.6/bsd/kern/proc_info.c)).

So system work such as Spotlight indexing or Time Machine is missing from the list, and the per-app sum will not match the disk total. Label the list "Your apps".

## Battery

### Charge, state, time remaining

[`IOPowerSources`](https://developer.apple.com/documentation/iokit/iopowersources_h) is public and documented. Use `Current Capacity`, `Is Charging`, `Power Source State`, `Time to Empty` and `Time to Full Charge`, and subscribe with `IOPSNotificationCreateRunLoopSource` instead of polling.

Measured on battery: 71%, 550 minutes to empty, matching `pmset`. The registry's own `TimeRemaining` said 912 minutes at the same moment. Use the public value so we match macOS.

- -1 means "still calculating" and is normal for a while after unplugging or waking. Show "Calculating", not 0.
- "Plugged in but not charging" is a real state (charge limit or optimised charging). Do not infer charging from being plugged in.
- Charging, full and charge-limit states were not tested; the Mac was on battery.

### Health, cycles, temperature: registry keys moved

These come from undocumented `AppleSmartBattery` registry keys. On 27.3 several are not where older code looks:

| Value | Older location | On 27.3 (measured) |
|---|---|---|
| Design capacity | `AppleSmartBattery.DesignCapacity` | `AppleSmartBattery.BatteryData.DesignCapacity` |
| Full capacity | `AppleSmartBattery.AppleRawMaxCapacity` | `AppleSmartBattery.BatteryData.AppleRawMaxCapacity` |
| Temperature | `AppleSmartBattery.Temperature` | `AppleSmartBatteryPack.BatteryData.Temperature` |
| Cycle count | `AppleSmartBattery.CycleCount` | Unchanged |

The current [Stats battery reader](https://github.com/exelban/stats/blob/dade4d547ed59433cd486e638e407b572a0ab797/Modules/Battery/readers.swift) has fallbacks for both layouts. Which release moved them was not established, so try both.

**Health.** System Information said 83%, "Normal". Our readings a few minutes apart:

| Time | `FullChargeCapacity` / design | `NominalChargeCapacity` / design |
|---|---:|---:|
| First | 7217 / 8694 = 83.0% | 7461 / 8694 = 85.8% |
| Later | 7153 / 8694 = 82.3% | 7397 / 8694 = 85.1% |

The raw value drifts within minutes and the choice of key changes the answer by three points. To match what users see in macOS, read `system_profiler SPPowerDataType` ("Maximum Capacity", "Condition") in the background about once a day. Keep the registry calculation as a fallback.

**Cycles.** 376, the same as System Information. Apple lists the rated maximum per model ([support article](https://support.apple.com/en-us/102888)).

**Temperature.** 2469, read as hundredths of a degree: 24.7 °C. The unit is undocumented; it follows Stats and is plausible, but was not checked against a thermometer.

### Energy per app

| Option | Coverage | Unit | Measured |
|---|---|---|---|
| `proc_pid_rusage` v6 `ri_energy_nj` | User's own processes | Nanojoules, so real watts | Non-zero for all 726; a one-core busy loop read 3.19 W |
| `/usr/bin/top -o power -l 2 -stats pid,power` | All users | Undocumented score | Worked; about 1.6 s per call |

`top` sees everything because it is installed setuid root by Apple; we need no rights to run it. Stats uses it.

Recommendation: use `ri_energy_nj`, the same cheap scan as disk activity. It appears to cover processor energy only, so screen, radio and GPU cost are not attributed (inferred). Call it "CPU energy", and do not expect it to match Activity Monitor's "Energy Impact" or add up to battery drain.

### Accessories (AirPods)

Best source found: `IOPSCopyPowerSourcesByType(4)` in IOKit. It is exported but declared only in Apple's private header ([`IOPowerSourcesPrivate.h`](https://github.com/apple-oss-distributions/IOKitUser/blob/IOKitUser-100231.120.3/ps.subproj/IOPowerSourcesPrivate.h); 4 is `kIOPSSourceForAccessories`). Load it with `dlsym`.

Measured: it returned an AirPods-style headset (100%, charging) and its case (48%) over Bluetooth LE, with no permission and no prompt. `pmset -g accps -xml` returns the same data through an Apple tool, so it is a good fallback.

Others:

- `system_profiler SPBluetoothDataType` had left/right/case values for an accessory it listed as **not connected**, so it can show stale numbers. Do not use it as a live source.
- CoreBluetooth's battery service raises the Bluetooth prompt and needs [`NSBluetoothAlwaysUsageDescription`](https://developer.apple.com/documentation/bundleresources/information-property-list/nsbluetoothalwaysusagedescription) (listed for macOS 11+). Avoid for v1.
- The old `com.apple.Bluetooth` preference caches are gone on 27.3.

Not tested: accuracy against what the AirPods report elsewhere, left/right split (a `Combined Parts` field exists), Apple keyboards and mice, third-party headphones. An accessory can also appear while nearby but not connected to this Mac (inferred from the mismatch above).

### Past charge history

Not available in a usable form.

- The database behind the Settings battery graph appears to be `/private/var/db/powerlog` (inferred). Its top folder is readable but its contents are root-owned, and no public API to it was found.
- `pmset -g log` is readable without admin and covered just under 7 days: 4,393 lines with a charge level, 444 in the last 24 hours. But they are written around sleep and wake. The largest gaps in the last day were 412, 201 and 160 minutes. The man page calls the log "for admin & debugging purposes". It is also large (about 58,000 lines).

Design:

- Record our own samples: charge, charging state and time, once a minute and on every power change. 24 hours is 1,440 points.
- Save to disk so the graph survives a restart.
- The graph starts empty on first launch. Show "Collecting since 14:05" rather than a fake line.
- No samples exist while the app is closed or the Mac sleeps. Draw a gap or a dotted join.
- Optional later: use `pmset -g log` to fill sleep gaps, marked as approximate.

The same applies to every other graph: network and disk counters are running totals with no history.

## Not obtainable

- Charge history from before the app first ran, at graph quality.
- Wi-Fi name without Location permission.
- Public IPv4 without contacting another machine.
- Disk or energy figures (in joules) for other users' and system processes.
- A supported API for per-app network use or accessory charge.

## Risks for the design

1. **Private or undocumented sources** (`nettop`, accessory charge, registry battery keys) can change in any release. The 27.3 registry move shows this already happens. Put each behind its own reader that can report "unavailable", and test on every macOS beta.
2. **App Store is ruled out** by these choices, which fits the current plan.
3. **Per-app lists are partial** for disk and energy. The labels must say so.
4. **Polling cost.** Run `nettop` and `system_profiler` only when a panel is open or on slow timers. The other readings took milliseconds.

## Still to check

Signed `.app` behaviour for Location and the accessory call; macOS 26; plugged-in and charge-limit states; Ethernet and VPN; external, SATA and network disks; more accessories.
