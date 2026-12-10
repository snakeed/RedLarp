<p align="center">
  <img src="assets/banner.svg" alt="RedLarp: larp, tuned for AMD Radeon" width="100%">
</p>

<p align="center">
  <a href="https://github.com/snakeed/RedLarp/releases"><img alt="Latest test build" src="https://img.shields.io/github/v/release/snakeed/RedLarp?include_prereleases&label=test%20build&color=E8233F"></a>
  <img alt="AMD Radeon" src="https://img.shields.io/badge/GPU-AMD%20Radeon%20RDNA-E8233F">
  <a href="https://github.com/larpcity/larp"><img alt="Upstream: larpcity/larp" src="https://img.shields.io/badge/upstream-larpcity%2Flarp-120F12"></a>
  <a href="LICENSE"><img alt="License: GPL-3.0-or-later" src="https://img.shields.io/badge/license-GPL--3.0--or--later-A9A1A7"></a>
</p>

<p align="center">
  <a href="#download-and-install"><b>Download</b></a> ·
  <a href="#join-the-amd-testers"><b>Join the AMD testers</b></a> ·
  <a href="#status">Status</a> ·
  <a href="#the-changes">Changes</a> ·
  <a href="#how-redlarp-follows-larp">How it follows larp</a>
</p>

---

**RedLarp is the AMD Radeon test and development fork for
[larpcity/larp](https://github.com/larpcity/larp).** `larpcity/larp` (a
community fork of [VIctory](https://github.com/Marvisak/VIctory)) is the main
project and stays that way: RedLarp is where AMD fixes, optimizations, and new
features are built, tested on real Radeon cards, and **submitted as Pull
Requests to `larpcity/larp`**. Once a PR is merged upstream, it leaves
RedLarp's stack.

> [!NOTE]
> **This repository contains no game files, code or assets.** It is not
> affiliated with or endorsed by the game's developer or publisher, nor by the
> `larpcity/larp` project. Problems specific to a RedLarp test/RC build belong
> here (with `bin\larp.exe zip-logs` and the `redlarp.cmd` profile used), not in
> `larpcity/larp`'s tracker, unless they also reproduce on an official
> `larpcity/larp` release.

## Why AMD needs its own track

larp is developed and tested mostly on NVIDIA cards. On Radeon the same
translation meets a different driver and a different GPU:

- **The driver's shader compiler** (`amdxc64.dll`) can crash on some
  pipelines under parallel load, and not on the same ones every run.
- **The view heap:** larp's AMD branch still caps it at 1,000,000 slots, below
  what the title uses, so the title's slots past 606,782 read nothing.
- **Latency tools differ:** NVIDIA Reflex does not exist on Radeon; AMD has
  Anti-Lag 2, which needs its own hook at the start of the game tick.
- **Memory and compression** (RDNA4 color compression, ReBAR, what the driver
  allocates below 4 GiB) behave differently from NVIDIA's, so each change has
  to be measured on a Radeon, not assumed.

RedLarp's goal is that a Radeon owner gets the same experience as an NVIDIA
owner: the title reaches the world, holds its frame rate and does not crash.
Every change is tested on an RX 9070 XT (RDNA4) first.

## Join the AMD testers

The more Radeon cards run these builds, the faster AMD fixes reach larp.
**If you play larp on AMD, this is your place.**

- **Try the latest test build** ([Download and install](#download-and-install)).
- **Send a test report**, good or bad: open an issue with the *Test report*
  form ([GitHub](https://github.com/snakeed/RedLarp/issues/new/choose) or
  [Codeberg](https://codeberg.org/snaked/RedLarp/issues/new/choose)). A report that
  says "it works on my card" is as useful as a crash.
- **Report a problem** with the *Bug report* form and attach `logs\play.log`
  (`bin\larp.exe zip-logs` makes a zip of the logs).
- **Watch the repository** (Releases only is enough) to hear about new builds.

Cards tested so far:

| Card | Architecture | VRAM | Result |
|---|---|---|---|
| Radeon RX 9070 XT | RDNA4 | 16 GB | Reaches the world, Series S and X profiles |
| RDNA3 (RX 7000) | RDNA3 | | **Wanted** |
| RDNA2 (RX 6000) | RDNA2 | | **Wanted** (larp #199 reports crashes on an RX 6900 XT) |
| Laptops (Radeon dGPU + iGPU) | any | | **Wanted** (tests the adapter choice) |
| 8 to 12 GB cards | any | | **Wanted** |

---

## Download and install

Releases come in two channels on top of `larpcity/larp`'s AMD base:
- **Stable (`v1.3.0-amd-redlarp.N`):** validated on Radeon hardware before
  publishing.
- **Pre-release / RC (`v1.3.0-amd-redlarp.N-rcM`):** `[Test]` builds with new
  changes and upstream PRs for broader Radeon testing. Not yet widely tested.

The release is an **UPDATE** zip (`bin\larp.exe`, `bin\shader-replace\`, and
the `redlarp.cmd` launcher; plus `bin\larp-znver5.exe` when packaged for Zen 5).
It needs **`larp v1.3.0`** underneath it from
[larpcity/larp releases](https://github.com/larpcity/larp/releases).

**A. No larp yet (first install)**
1. Extract `larpcity/larp`'s **v1.3.0** Windows `FULL` zip anywhere (it makes a
   `Larp\` folder).
2. Run `Larp\configure.cmd` and point it at your game folder.
3. Start `Larp\series-x.cmd` or `series-s.cmd` once and check that it runs,
   then go to **B**.

**B. Updating an existing `Larp\` v1.3.0 folder**
1. Keep a copy of `Larp\bin\larp.exe` if you want to roll back.
2. Extract the RedLarp `UPDATE` zip into your `Larp\` folder (replacing
   `bin\larp.exe`, `bin\shader-replace\`, and adding `redlarp.cmd` /
   `bin\redlarp.ps1`; `options.ini`, `controls.ini`, `cache\`, `data\` and
   `game-dir.txt` stay untouched).
3. Start **`redlarp.cmd`** (recommended) to pick a `LARP_*` profile (`[1] Recommended`,
   `[2] Safe`, `[4] GPU crash capture`, etc.), **Series X / Series S**, Zen 5
   binary (if on Ryzen 9000 / Ryzen AI), and the **`F10` World Menu** toggle
   (`LARP_WORLD_MENU=1`). Pressing Enter repeats your last choices.
   `series-x.cmd` and `series-s.cmd` also continue to work as before.

Every release names the exact commit it was built from (tag
`v1.3.0-amd-redlarp.1`, `v1.3.0-amd-redlarp.2-rc1`, and so on); the source is
that tag in this repository.


## Known issues

Seen on the RX 9070 XT test machine; none of them is caused by a change listed
here as far as the runs show, but they have not been compared against larp's
official build on the same route yet.

- **GPU hang (`0x887A0006`, "the GPU did not respond")**, twice in about 30
  runs, with no warning before it. Add `$env:LARP_D3D12_DRED = '1'` to
  `bin\launch.ps1`, next to its other `$env:LARP_` lines (small CPU cost),
  so the log names the command the GPU stopped at, and open an issue with
  `logs\play.log`.
- **Single freezes of 0.5 to 1.6 s** while playing, about one a run, with or
  without Anti-Lag 2, with nothing logged next to them.
- **Changing the upscaler mode or TAA in the F10 menu** resets the title's
  frame: 1 to 3 s of freeze and `larp_gpu::regions` errors in the log, then it
  recovers. Change those settings before playing, or restart afterwards.

---

## Status

All of the changes below together (branch `amd-port-test`, the release
branch) reach the world on an RX 9070 XT with the wide view heap. All the
pull requests are still open.

| Change | Upstream | Branch | State |
|---|---|---|---|
| Low window below 4 GiB | `main` | `pr/low-window` | [#511](https://github.com/gamingwithhomie/larp/pull/511) open |
| Sampler record → null view | `main` | `pr/sampler-null-view` | [#665](https://github.com/gamingwithhomie/larp/pull/665) open |
| BCPack strip decoder | `main` | `pr/bcpack-strips` | [#666](https://github.com/gamingwithhomie/larp/pull/666) open |
| DirectStorage workers and I/O modes | `main` | `pr/dstorage-workers` | [#667](https://github.com/gamingwithhomie/larp/pull/667) open |
| View heap sync on `amd-test` | `amd-test` | `pr/amd-test-descriptor-sync` | [#668](https://github.com/gamingwithhomie/larp/pull/668) open |
| Compiler crash guard | `amd-test` | `pr/amd-compiler-guard` | [#669](https://github.com/gamingwithhomie/larp/pull/669) open |
| Adapter choice and process priority | `amd-test` | `pr/amd-adapter-priority` | [#670](https://github.com/gamingwithhomie/larp/pull/670) open |
| Anti-Lag 2 (with F10 menu row) | `amd-test` | `pr/amd-antilag2` | [#671](https://github.com/gamingwithhomie/larp/pull/671) open (menu version) |
| Castable sRGB formats | `amd-test` | `pr/amd-castable-formats` | [#672](https://github.com/gamingwithhomie/larp/pull/672) open; no effect measured in this title (off in the release) |

---

## The changes

Click a change to read what it does and where it comes from.

### Stability

<details>
<summary><b>Low window below 4 GiB</b> (<code>pr/low-window</code>, fixes larp #385)</summary>

At boot the title asks once for a placeholder of about 185 MB below 4 GiB, for
its 32-bit graphics heap. By then the title image, its DLLs and the graphics
driver may have taken the low addresses, so no stretch is big enough left and
the title stops (`0x80000003` at `+0x19f4f58`) with memory to spare. A run now
reserves 256 MB below 4 GiB before anything else and splits the title's heap
off its front. A refused 32-bit request logs what holds the low addresses.
*Port of ReVIctory 03d164e by staticman256.*

</details>

<details>
<summary><b>A sampler's record in a view heap becomes a null view</b> (<code>pr/sampler-null-view</code>)</summary>

The title's view heap lives in its frame allocator's memory, so a slot can
still hold a sampler record from an earlier use. The host used to call
`CreateSampler` on a slot of a view heap, which D3D12 only allows in a sampler
heap. On the AMD driver that wrote sampler state over the descriptor, and the
copy to the shader-visible heap later faulted inside `amdxc64.dll`. A sampler
is never read through a view slot, so such a slot now gets a null view.
*Port of ReVIctory c8e29fa (part A) by staticman256.*

</details>

<details>
<summary><b>View heap sync on <code>amd-test</code></b> (<code>pr/amd-test-descriptor-sync</code>, larp #193)</summary>

Merges of `main` into `amd-test` kept `amd-test`'s side of
`descriptor/host.rs` and `shader_replace.rs`, so two of `main`'s changes never
reached the AMD branch:
- **#227:** the wide view heap (2,097,152 slots) whenever every replacement
  shader has its wide variant. `amd-test` still caps AMD at 1,000,000 slots, so
  the title's slots past 606,782 read null. The stable build's log says so:
  `title slots past 606782 read a null slot`.
- **#240:** integer typed buffer views get their marks, so the d16 fix for
  integer views actually runs.

</details>

<details>
<summary><b>Compiler crash guard</b> (<code>pr/amd-compiler-guard</code>, larp #208)</summary>

AMD's shader compiler (`amdxc64.dll`) can crash under parallel load, and not
on the same pipelines every run. A vectored handler catches such a crash on a
pipeline worker. The worker is parked, the pipeline's key goes into
`warm-bad.txt`, and a new worker takes its place. Later runs skip the listed
pipelines until the translator, the build, the vendor or the driver version
changes. If no pipeline is made for 120 s after a crash, the run ends as a
host failure instead of freezing. On AMD the default worker count is capped
at 8.
*From RedHex, after eikkapine/jaxe amd 09023980.*

</details>

### Loading and streaming

<details>
<summary><b>BCPack strip decoder</b> (<code>pr/bcpack-strips</code>)</summary>

The decoder works through strips of 256 blocks that stay in L1 cache, rebuilds
blocks with SWAR arithmetic, and keeps the BC6H/BC7 history rings per thread
instead of allocating them on each call. The output is the same byte for byte:
an independent scalar oracle checks every format, BC7 mode, rotation and
subset, every BC6H mode, strip boundaries, errors and noise. Decoded stores
written by the old decoder are rebuilt once.
*From RedHex 6ed403af, after Darner 02c89696 and bfc8c50d by Andreww2009.*

</details>

<details>
<summary><b>DirectStorage workers and I/O modes</b> (<code>pr/dstorage-workers</code>)</summary>

- An enqueue that finds room takes only its own queue's lock, not the
  scheduler's.
- Each worker keeps up to three read buffers and reuses them without zeroing.
- The worker count (`auto`: a quarter of the processors, 2 to 8) and the
  workers' thread priority can be set.
- `LARP_DSTORAGE_IO` picks how archives are read:
  - `one` (default): through the title's single handle, as before;
  - `handles`: a reopened handle for each worker;
  - `overlapped`: one overlapped handle;
  - `direct`: uncached reads into sector-aligned buffers.

SandBar measured 990 MB/s against 185 MB/s with a handle per worker, for
random 48 KiB reads. In-game A/B runs here showed no gain beyond noise for any
mode, so the default stays `one`.
*From RedHex 6dd2a611 and da5e21e6, after SandBar 6e848a4d and fd3865fe by thatblend.*

</details>

### Latency and the host

<details>
<summary><b>AMD Radeon Anti-Lag 2</b> (<code>pr/amd-antilag2</code>, off by default)</summary>

The AMD driver starts each game tick as late as the card can take the frame,
so input shows on screen sooner. It is called on the title's update thread,
right before the tick reads input (where Reflex sleeps). There is a row in the
F10 menu next to Reflex that shows the driver's answer, translated into all
nine languages. It turns itself off while frame generation runs (and back on
when it stops, checked over nine on/off changes in a minute). Without the
driver extension it is logged once and does nothing. In-game runs (Series S
and X) showed no frame-time regression. Input latency has not been measured
yet.
*From RedHex 9ef8e0d3, after eikkapine/jaxe amd 09023980.*

</details>

<details>
<summary><b>Adapter choice and process priority</b> (<code>pr/amd-adapter-priority</code>)</summary>

- The device used to be made on DXGI's default adapter, which on a laptop is
  often the integrated GPU. It now uses the highest-performance adapter with
  shader model 6.6, unless `LARP_D3D12_ADAPTER` names one.
- The process now runs above normal priority, because the title's
  below-normal streaming thread was starved by other busy programs.
  Thread placement is still larp's own (`LARP_CORES`).

*From RedHex, after eikkapine/jaxe amd 09023980.*

</details>

### Tried and shelved

<details>
<summary><b>Castable sRGB formats</b> (<code>pr/amd-castable-formats</code>)</summary>

This makes sRGB textures with unordered access typed, with a cast list, so
that RDNA4 keeps their color compression. A full six-minute coverage run saw
only four such textures, all in the alias pool, which the change has to leave
alone. In this title the switch does nothing, so the branch is kept but not
proposed.

</details>

---

## Switches

These are the switches the changes add. Without them, every change behaves
as described above.

| Switch | Values | Default |
|---|---|---|
| `LARP_LOW_WINDOW_MB` | MB to reserve below 4 GiB; `0` = none | `256` |
| `LARP_DSTORAGE_IO` | `one`, `handles`, `overlapped`, `direct` | `one` |
| `LARP_DSTORAGE_WORKERS` | count or `auto` | all processors |
| `LARP_DSTORAGE_PRIORITY` | worker thread priority | `normal` |
| `LARP_DSTORAGE_BUFFERS` / `LARP_DSTORAGE_BUFFER_BUDGET` | `0` = no kept buffers / budget for all workers | on / 256 MiB |
| `LARP_COMPILER_GUARD` | `0` = don't catch compiler crashes | on |
| `LARP_WARM_BAD` | `0` = ignore `warm-bad.txt` | on |
| `LARP_D3D12_ADAPTER` | DXGI index, part of the adapter's name, or `default` | high-performance |
| `LARP_PROCESS_PRIORITY` | `normal` / `0` = leave as started | above normal |
| `LARP_ANTILAG2` | `0`/`1`, `off`/`on` (also in the F10 menu) | off |
| `LARP_CASTABLE_FORMATS` | `1` = on (shelved) | off |

---

## How RedLarp follows larp

larp stays the main project. Changes flow one way, from here to larp:

```
  larp (larpcity/larp)  ── main, amd-test, releases: the main project
        ▲  pull request, one change each (pr/*)
        │
  GitHub fork (snakeed/RedLarp)   ── pr/* branches, mirrors of main/amd-test, test releases
        ▲
  Codeberg (snaked/RedLarp)       ── full history, every branch and tag (backup)
```

### Step by step

1. **Every change is a pull request first.** Each one lives on its own
   `pr/*` branch, made from larp's `main` (vendor-neutral fixes) or
   `amd-test` (AMD-only ones), with one change per branch and its source
   credited in the commit message.
2. **The release branch is rebuilt, not merged.** `amd-port-test` is always
   larp's `amd-test` plus the open `pr/*` branches, picked in order. When larp
   publishes a new version, the `pr/*` branches are rebased onto it, conflicts
   are fixed there (and pushed to their pull requests), then `amd-port-test` is
   rebuilt from the new base. Nothing from larp is ever merged into RedLarp's
   history in a way that hides what larp shipped.
3. **A merged change leaves.** Once larp merges a pull request, the next
   rebuild takes it from larp itself and its `pr/*` branch is deleted.
4. **A release follows a tested rebuild**: the same route on the RX 9070 XT,
   runs with and without each new switch, then the tag
   `v<larp version>-amd-redlarp.<n>`. `<n>` starts at 1 for each new larp base.
5. **Review comments upstream win.** If larp asks for a change to a pull
   request, the `pr/*` branch changes and the next release follows it.

When every change is merged, RedLarp has nothing left to ship and its releases
stop: larp's own AMD build is then the one to use.

## Branches

The page you are reading is on the `home` branch, which holds only this README
and the license. The code is on the other branches:

| Branch | Contents |
|---|---|
| `main`, `amd-test` | Snapshots of `larpcity/larp`'s branches with the same names |
| `amd-<version>` (e.g. `amd-1.3.0`) | Development/RC branch: upstream base + RedLarp stack + candidate PRs |
| `amd-<version>-stable` | Stable release branch: validated subset for Radeon users |
| `pr/*` | One change per branch, based on `larpcity/larp`'s `main` or `amd-test` |

Tags: upstream release tags, `v*-amd-redlarp.*` for Stable releases, and
`v*-amd-redlarp.*-rc*` for `[Test]` pre-releases.

## References

These are public specifications and SDKs used to write the changes. They are
not part of this repository; get them from their own sources.

- [DirectX-Specs](https://github.com/microsoft/DirectX-Specs) (D3D12 features: enhanced barriers, relaxed format casting)
- [DirectX Agility SDK](https://devblogs.microsoft.com/directx/directx12agility/)
- [DirectStorage](https://github.com/microsoft/DirectStorage)
- [AMD GPUOpen manuals and tools](https://gpuopen.com/manuals/) (Anti-Lag 2, RGA, RGD)
- [PresentMon](https://github.com/GameTechDev/PresentMon) (frame-time and present-mode capture)
- [PIX on Windows](https://devblogs.microsoft.com/pix/download/)

## Credits

All work here is clean-room. Every ported change names its source project,
commit and author in its commit message.

- [VIctory](https://github.com/Marvisak/VIctory) and
  [larp](https://github.com/larpcity/larp): the base
- [jaxe](https://github.com/eikkapine/jaxe) by eikkapine: AMD work (Anti-Lag 2, compiler guard, adapter choice)
- [ReVIctory](https://github.com/ReTerryDavis/ReVIctory) by staticman256: low window, sampler null view
- [Darner](https://github.com/tyr0nsur/Darner) by Andreww2009: BCPack decoder
- [SandBar](https://github.com/SandBar-developer/VIctory-SandBar) by thatblend: DirectStorage workers and handles
- [RedHex](https://codeberg.org/snaked/redhex): where these changes were first
  built and measured

Report RedLarp problems in [RedLarp's issues on Codeberg](https://codeberg.org/snaked/RedLarp/issues);
report a problem to larp only after reproducing it on larp's official build.

## License

GPL-3.0-or-later, the same license as upstream. See [LICENSE](LICENSE).
