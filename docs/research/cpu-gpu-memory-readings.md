# CPU, GPU and memory readings without admin rights

Researched 2026-12-16. Question: which readings can a normal, unsandboxed app collect without admin rights, and how far can each be trusted? CPU power is out of scope for v1.

**How to read this.** "Measured" means a small probe confirmed it on one Mac: M2 Max (Mac14,6; 8P + 4E, 38 GPU cores), macOS 27.3 (26C62), as a normal user. Everything about other chips and macOS versions was read in source code or issues, or inferred, and is marked that way. No independent reference such as `powermetrics` was used, because it needs root.

## Summary

| Reading | Available? | Source | Apple documents it? | Trust |
|---|---|---|---|---|
| CPU total / user / system | Yes, measured | `host_statistics(HOST_CPU_LOAD_INFO)` tick deltas | Public SDK header | High |
| CPU per core | Yes, measured | `host_processor_info(PROCESSOR_CPU_LOAD_INFO)` | Public SDK header | High |
| Core types | Yes, measured for E/P | `hw.perflevelN.*`, IORegistry `cluster-type` | Not established for sysctl; registry key is undocumented | High on M1-M4, medium on M5/M6 |
| CPU clock speed | Yes, measured | IOReport `CPU Stats` + `voltage-states*-sram` | No | E good; P read up to 14% high under multi-core load |
| CPU temperature | Yes, measured | SMC `Tp??`, `Te??` | No | Medium; keys vary by chip, idle cores give false values |
| CPU per app | Yes, measured | `proc_pid_rusage` (own user), `/bin/ps` (everyone) | Header / man page | High |
| GPU usage | Yes, measured | `IOAccelerator` `Device Utilization %` | No | Medium; falsely read about 0% in 3 runs at full load |
| GPU memory | Yes, read only | `IOAccelerator` `In use system memory` | No | Medium; not validated |
| GPU watts | Yes, measured under load | IOReport `Energy Model` / `GPU Energy` | No | Good at sustained load; uncertain on bursty load |
| GPU temperature | Only while the GPU is active, measured | SMC `Tg??` | No | Medium |
| GPU clock speed | Yes, measured | IOReport `GPU Stats` / `GPUPH` + `voltage-states9` | No | Medium; no independent check |
| GPU per app | Yes, measured | `AppUsage.accumulatedGPUTime` on GPU user clients | No | Good here; medium overall |
| Memory pressure | Yes, measured | dispatch source, `kern.memorystatus_*` | Dispatch source yes; sysctls not established | High for level |
| App / wired / compressed / cached / free | Yes, measured | `host_statistics64(HOST_VM_INFO64)` | Public header; the Activity Monitor formula is not | High for counters; formula still to compare with Activity Monitor |
| Swap | Yes, but only seen at 0 here | `vm.swapusage` | Public struct in `sys/sysctl.h` | High (read) |
| Memory per app | Yes, measured | `ri_phys_footprint` (own user), `/usr/bin/top` (everyone) | Header / man page | High |

## CPU

### Usage

Both calls return counters. Keep the previous sample and use wrapping subtraction, since the counters are 32-bit. [Stats does the same](https://github.com/exelban/stats/blob/dade4d547ed59433cd486e638e407b572a0ab797/Modules/CPU/readers.swift). Count `nice` ticks as used.

Measured: 12 spinning threads gave 100% on all 12 cores. Four background threads filled cores 0-3, which the registry labels `E`.

### Core types

Read names and counts from `hw.nperflevels` and `hw.perflevelN.name`. Map individual cores through `cluster-type` on the `cpuN` registry nodes. **Do not assume an order.** Here cores 0-3 are E; an M6 report lists [E, then P, then M](https://github.com/exelban/stats/issues/3668).

The raw letters changed meaning with M5 (read, [Stats SystemKit](https://github.com/exelban/stats/blob/dade4d547ed59433cd486e638e407b572a0ab797/Kit/plugins/SystemKit.swift)):

| Chip | `E` | `M` | `P` |
|---|---|---|---|
| M1-M4 | Efficiency | - | Performance |
| M5 and later | Efficiency | Performance | Super |

Use a list of tiers in the data model, not fixed E and P fields. The base M6 has [three tiers](https://github.com/vladkens/macmon/pull/85).

### Clock speed

IOReport gives time spent in each speed state. The table of speeds comes from the `pmgr` registry node. The weighted average is the clock speed while active.

Measured against two independent methods, kernel cycle counters (`ri_cycles`, `ri_pcycles`) and a timed chain of dependent instructions:

| Load | IOReport | Cycle counters | Difference |
|---|---|---|---|
| 1 thread, P | about 3,660 MHz | 3,620 MHz | 1% high |
| 4 threads, P | 3,696 MHz | 3,358 MHz | 10% high |
| 8 threads, P | 3,696 MHz | 3,252 MHz | 14% high |
| 12 threads, P | 3,696 MHz | 3,258 MHz | 13% high |
| 12 threads, E | 2,421 MHz | 2,424 MHz | matches |
| Background, E | 990 MHz | 1,004 MHz | matches |

Inferred: IOReport shows the requested state, not the lower limit that applies when several P cores are busy. The cycle counters cannot replace it, as they only cover this user's processes.

Read, not tested: M1-M3 tables are in Hz and M4+ in kHz; M5 renumbered some tables; M6 moved them to `pmgr-child` ([macmon sources.rs](https://github.com/vladkens/macmon/blob/4ee3a768e6f4606e91644e9f8ad0e8bfe9e185ae/src/sources.rs)). If the state count does not fit the table, show nothing.

### Temperature

Read SMC `flt ` keys with selector 2. Apple publishes no key list.

Measured:

- `Te04`, `Te05` and `Te06` always gave plausible values (31-48 C).
- All 54 `Tp` keys read 0 to 8.4 C when the P cores were idle. Those are placeholders, not temperatures. Under load 27 or 54 keys became valid (33-62 C).
- Reading every `T` and `P` key took 61-135 ms. Choose keys once and read only those.
- The HID sensor route returned 64 sensors, but none named for CPU or GPU cores.

Discard values at or below 10 C. Others report the same [5-7 C readings on M2 Max](https://github.com/exelban/stats/issues/1294).

Keys differ by generation ([Stats list](https://github.com/exelban/stats/blob/dade4d547ed59433cd486e638e407b572a0ab797/Modules/Sensors/values.swift)). macmon instead [discovers keys by prefix](https://github.com/vladkens/macmon/blob/4ee3a768e6f4606e91644e9f8ad0e8bfe9e185ae/src/metrics.rs), but prefixes are not safe everywhere: on this Mac some `Tf` keys hold constants such as 83.7, while Stats uses `Tf` for M3 CPU cores. Base M1 is contested: the Stats author says it has [no usable SMC CPU sensors](https://github.com/exelban/stats/issues/3789), while macmon reports [testing SMC temperatures on an M1](https://github.com/vladkens/macmon/pull/142). Label the result "CPU", not a named core.

### Per app

`proc_pid_rusage` worked for all 728 processes of this user and for none of the 306 belonging to other users. All 1,034 took 5.5 ms.

`/bin/ps` is setuid root, so it shows everyone without a password. It took about 0.03 s. Its `%cpu` is [a decaying average over up to a minute](https://keith.github.io/xcode-man-pages/ps.1.html) (checked in the local man page). For a live figure, take differences of CPU time. Use libproc for this user's apps and `ps` less often for the rest, as [macmon does](https://github.com/vladkens/macmon/blob/4ee3a768e6f4606e91644e9f8ad0e8bfe9e185ae/src/app/procs.rs).

## GPU

### Usage

`Device Utilization %` was right in most runs: 97-99% at full load and about 44% at a 44% load. In three early runs with very short jobs (about 0.6 ms each) it averaged 0%, 0% and 2.8%, while `GPUPH` showed 100% active and watts read 26-28 W.

The same load later read mostly 80-88% (14 runs), at 200, 500 and 1,000 ms polling. So the polling rate is not the cause. In the three bad runs the load was the only process using the GPU; in the later ones the screen was also being drawn. That is a correlation, not a proven cause.

`GPUPH` is not a drop-in replacement: with light screen drawing it read about 30% while `Device Utilization %` averaged 3-9%. Suggested rule: show `Device Utilization %`, but fall back to `GPUPH` when the first is near 0 and `GPUPH` is high.

### Watts

`GPU Energy` works without admin rights under load on 27.3. Unlike `CPU Energy`, it is not frozen.

A second counter, AppleCLPC `GPU Energy`, was used as a cross-check. The third column is the sum of SMC `PC10`, `PC12`, `PC20` and `PC22`, which followed GPU load here. Their meaning is inferred.

| Load | Energy Model | CLPC | SMC rails |
|---|---|---|---|
| Idle | 0.00 W | 0.00 W | - |
| Full, 53 ms jobs | 37.4 W | 37.2 W | 32.2 W (one reading) |
| Full, 5 ms jobs | 36.2-36.3 W | 36.0-36.1 W | - |
| Full, 5 s inside an 8 s window | 22.5 W | 22.4 W | 19.2 W |
| Half, 55 ms jobs | 11.6 W | 11.9 W | 10.4 W |
| Half, 8 ms jobs | 3.4 W | 5.5-5.7 W | 4.0-4.1 W |
| Half, 2 ms jobs | 0.8 W | 1.9 W | 1.2 W |

The two counters agree within 2% at sustained load. On rapid on/off work, Energy Model reads up to 56% lower. After scaling, the SMC rails fall between them, so it is unknown which is right. Present GPU watts as an estimate.

Use Energy Model for v1. CLPC needs [a table of reverse-engineered IDs per chip and macOS version](https://github.com/vladkens/macmon/blob/4ee3a768e6f4606e91644e9f8ad0e8bfe9e185ae/src/clpc.rs). Also, `powermetrics` on 27.3 carries the private entitlement `com.apple.private.clpc.reporting`, which is absent from [an earlier macOS 27 listing](https://github.com/exelban/stats/issues/3621). Inferred: Apple may be preparing to restrict CLPC. It was still readable here.

Always read the unit label: `GPU Energy` is in nJ, others are in mJ.

### Temperature

All 16 `Tg` keys gave 0-6.6 C while the GPU was idle and 35-63 C under load. There is **no GPU temperature at idle** on this Mac. macmon users saw the same [drop to 5 C on an M2 Ultra](https://github.com/vladkens/macmon/issues/68).

### Clock speed

`GPUPH` has 15 states here but the table has 8 real speeds (444-1,398 MHz); the extra states stayed unused. Skip the leading 0 in the table. Full load read 1,164-1,398 MHz. No independent check was possible.

### Per app

Each GPU client in the registry names its process and its accumulated GPU time. Clients of other users, such as WindowServer, are visible too.

Measured: at full load the test process got 96-100% with no other GPU work running. Add up clients per process, and expect clients to appear and disappear between samples. macmon found that on an M5, [long GPU jobs are mostly credited to WindowServer](https://github.com/vladkens/macmon/pull/150). That did not happen here with 53 ms jobs.

## Memory

### Breakdown

From `vm_statistics64`, times the page size:

| Activity Monitor name | Formula | Measured |
|---|---|---|
| App Memory | internal - purgeable | 14.15 GB |
| Wired | `wire_count` | 3.05 GB |
| Compressed | `compressor_page_count` | 1.78 GB |
| Memory Used | the three above | 18.98 GB |
| Cached Files | external + purgeable | 11.42 GB |
| Free | `free_count` | 0.84 GB |

The raw counters matched `vm_stat`, and the Stats formula gives the same 18.98 GB. The parts add up to 31.24 of 32 GB; the rest is not covered by these counters. `free_count` already includes speculative pages, so do not add them again.

Apple [describes the Activity Monitor names](https://support.apple.com/guide/activity-monitor/view-memory-usage-actmntr1004/mac) but not the formulas. They are inferred from Stats and the counter names. **A side-by-side check with Activity Monitor was not done.** `top` said "30G used" because it counts cached files, so the two will never agree.

### Pressure

For the green/yellow/red level, use [`DISPATCH_SOURCE_TYPE_MEMORYPRESSURE`](https://developer.apple.com/documentation/dispatch/dispatch_source_type_memorypressure) for changes and `kern.memorystatus_vm_pressure_level` (1 normal, 2 warning, 4 critical) for the current value. For a percentage, use 100 - `kern.memorystatus_level`; macmon's source says [Activity Monitor does the same](https://github.com/vladkens/macmon/blob/4ee3a768e6f4606e91644e9f8ad0e8bfe9e185ae/src/sources.rs). Here it was 16%. Only the normal level was observed.

### Per app

`ri_phys_footprint` is available for this user's processes. One process read 323 MB in both `top` and Apple's `footprint` tool.

For other users, `ps` only gives resident size, which is a different measure: WindowServer showed 269 MB there against 567 MB in `top`. `/usr/bin/top` is setuid root and gives the right figure, but one call used about 0.5 s of CPU. Run it only while the memory panel is open.

To group helpers under their app, Stats uses the private `responsibility_get_pid_responsible_for_pid` ([source](https://github.com/exelban/stats/blob/dade4d547ed59433cd486e638e407b572a0ab797/Modules/RAM/readers.swift)). Not tested here.

## Not obtainable without admin rights

- GPU temperature while the GPU is idle (M2 Max).
- The true multi-core P-core speed across the whole machine.
- Exact memory or CPU of other users' processes through libproc; `ps` and `top` are the way round.
- GPU watts per app. Only an estimate by share of GPU time is possible.
- A trustworthy temperature for a named core.

## Versions and Intel

- macOS 27: measured on 27.3 only. The main change found is that Energy Model CPU, ANE and DRAM counters [freeze without Apple's entitlement](https://github.com/vladkens/macmon/issues/76).
- macOS 26 and older: the same sources are used by Stats, macmon and btop. Not tested here.
- Intel: Apple says [Macs with Apple silicon can upgrade to macOS 27](https://support.apple.com/en-us/127255) and its page names no Intel Mac, so Intel should matter only for 26 and older. CPU usage and memory use the same calls. Stats uses other SMC keys there (`TC0D`, `TC0P` and similar), and the clock speed and watts methods above are for Apple silicon.
- btop reads the GPU through the [same IOReport channels](https://github.com/aristocratos/btop/blob/d6bc536030fb0485a0cc944f47a18ee61c258aa3/src/osx/btop_collect.cpp).

## Design consequences

1. Every reading except basic CPU and memory must be able to say "not available". Never show 0 for a missing value.
2. Put IOReport, SMC and GPU registry code behind one interface, with a check at startup. All three are private and can change in any update. `libIOReport.tbd` is in the SDK, but there is no header.
3. Model core tiers as a list.
4. Label clock speed and GPU watts as estimates.
5. Test on M1, M3, M4, M5 and M6 before claiming support. A copy of the probe signed ad hoc with the hardened runtime still read IOReport, SMC and per-app GPU data. A Developer ID signed and notarised build was not tested.
