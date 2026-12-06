# RedLarp

AMD / RDNA4 fixes and optimizations for
[larp](https://github.com/gamingwithhomie/larp), a community fork of
[VIctory](https://github.com/Marvisak/VIctory). Every change here is made and
tested on a Radeon RX 9070 XT first, then sent upstream as a pull request.

**This is not a release channel.** There are no builds here. Download releases
from the upstream project.

**This repository contains no game files, code or assets.** It is not
affiliated with or endorsed by the game's developer or publisher.

---

## Contents

- [Status](#status)
- [The changes](#the-changes)
  - [Stability](#stability)
  - [Loading and streaming](#loading-and-streaming)
  - [Latency and the host](#latency-and-the-host)
  - [Tried and shelved](#tried-and-shelved)
- [Switches](#switches)
- [How this repository works](#how-this-repository-works)
- [Branches](#branches)
- [References](#references)
- [Credits](#credits)
- [License](#license)

---

## Status

All of the changes below together (branch `amd-port-test`) reached the world
on an RX 9070 XT with the wide view heap and held 60 fps.

| Change | Upstream | Branch | State |
|---|---|---|---|
| Low window below 4 GiB | `main` | `pr/low-window` | [#511](https://github.com/gamingwithhomie/larp/pull/511) open |
| Sampler record → null view | `main` | `pr/sampler-null-view` | [#665](https://github.com/gamingwithhomie/larp/pull/665) open |
| BCPack strip decoder | `main` | `pr/bcpack-strips` | [#666](https://github.com/gamingwithhomie/larp/pull/666) open |
| DirectStorage workers and I/O modes | `main` | `pr/dstorage-workers` | [#667](https://github.com/gamingwithhomie/larp/pull/667) open |
| View heap sync on `amd-test` | `amd-test` | `pr/amd-test-descriptor-sync` | [#668](https://github.com/gamingwithhomie/larp/pull/668) open |
| Compiler crash guard | `amd-test` | `pr/amd-compiler-guard` | [#669](https://github.com/gamingwithhomie/larp/pull/669) open |
| Adapter choice and process priority | `amd-test` | `pr/amd-adapter-priority` | [#670](https://github.com/gamingwithhomie/larp/pull/670) open |
| Anti-Lag 2 (with F10 menu row) | `amd-test` | `pr/amd-antilag2` | [#671](https://github.com/gamingwithhomie/larp/pull/671) open; menu version (`feat/antilag2-menu`) in review |
| Castable sRGB formats | `amd-test` | `pr/amd-castable-formats` | [#672](https://github.com/gamingwithhomie/larp/pull/672) open; no effect measured in this title |

---

## The changes

### Stability

**Low window below 4 GiB** (`pr/low-window`, fixes larp #385)
At boot the title asks once for a placeholder of about 185 MB below 4 GiB, for
its 32-bit graphics heap. By then the title image, its DLLs and the graphics
driver may have taken the low addresses, so no stretch is big enough left and
the title stops (`0x80000003` at `+0x19f4f58`) with memory to spare. A run now
reserves 256 MB below 4 GiB before anything else and splits the title's heap
off its front. A refused 32-bit request logs what holds the low addresses.
*Port of ReVIctory 03d164e by staticman256.*

**A sampler's record in a view heap becomes a null view** (`pr/sampler-null-view`)
The title's view heap lives in its frame allocator's memory, so a slot can
still hold a sampler record from an earlier use. The host used to call
`CreateSampler` on a slot of a view heap, which D3D12 only allows in a sampler
heap. On the AMD driver that wrote sampler state over the descriptor, and the
copy to the shader-visible heap later faulted inside `amdxc64.dll`. A sampler
is never read through a view slot, so such a slot now gets a null view.
*Port of ReVIctory c8e29fa (part A) by staticman256.*

**View heap sync on `amd-test`** (`pr/amd-test-descriptor-sync`, larp #193)
Merges of `main` into `amd-test` kept `amd-test`'s side of
`descriptor/host.rs` and `shader_replace.rs`, so two of `main`'s changes never
reached the AMD branch:
- **#227:** the wide view heap (2,097,152 slots) whenever every replacement
  shader has its wide variant. `amd-test` still caps AMD at 1,000,000 slots, so
  the title's slots past 606,782 read null. The stable build's log says so:
  `title slots past 606782 read a null slot`.
- **#240:** integer typed buffer views get their marks, so the d16 fix for
  integer views actually runs.

**Compiler crash guard** (`pr/amd-compiler-guard`, larp #208)
AMD's shader compiler (`amdxc64.dll`) can crash under parallel load, and not
on the same pipelines every run. A vectored handler catches such a crash on a
pipeline worker. The worker is parked, the pipeline's key goes into
`warm-bad.txt`, and a new worker takes its place. Later runs skip the listed
pipelines until the translator, the build, the vendor or the driver version
changes. If no pipeline is made for 120 s after a crash, the run ends as a
host failure instead of freezing. On AMD the default worker count is capped
at 8.
*From RedHex, after eikkapine/jaxe amd 09023980.*

### Loading and streaming

**BCPack strip decoder** (`pr/bcpack-strips`)
The decoder works through strips of 256 blocks that stay in L1 cache, rebuilds
blocks with SWAR arithmetic, and keeps the BC6H/BC7 history rings per thread
instead of allocating them on each call. The output is the same byte for byte:
an independent scalar oracle checks every format, BC7 mode, rotation and
subset, every BC6H mode, strip boundaries, errors and noise. Decoded stores
written by the old decoder are rebuilt once.
*From RedHex 6ed403af, after Darner 02c89696 and bfc8c50d by Andreww2009.*

**DirectStorage workers and I/O modes** (`pr/dstorage-workers`)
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

### Latency and the host

**AMD Radeon Anti-Lag 2** (`feat/antilag2-menu`, off by default)
The AMD driver starts each game tick as late as the card can take the frame,
so input shows on screen sooner. It is called on the title's update thread,
right before the tick reads input (where Reflex sleeps). There is a row in the
F10 menu next to Reflex that shows the driver's answer, translated into all
nine languages. It turns itself off while frame generation runs. Without the
driver extension it is logged once and does nothing. In-game runs showed no
frame-time regression. Input latency has not been measured yet.
*From RedHex 9ef8e0d3, after eikkapine/jaxe amd 09023980.*

**Adapter choice and process priority** (`pr/amd-adapter-priority`)
- The device used to be made on DXGI's default adapter, which on a laptop is
  often the integrated GPU. It now uses the highest-performance adapter with
  shader model 6.6, unless `LARP_D3D12_ADAPTER` names one.
- The process now runs above normal priority, because the title's
  below-normal streaming thread was starved by other busy programs.
  Thread placement is still larp's own (`LARP_CORES`).

*From RedHex, after eikkapine/jaxe amd 09023980.*

### Tried and shelved

**Castable sRGB formats** (`pr/amd-castable-formats`)
This makes sRGB textures with unordered access typed, with a cast list, so
that RDNA4 keeps their color compression. A full six-minute coverage run saw
only four such textures, all in the alias pool, which the change has to leave
alone. In this title the switch does nothing, so the branch is kept but not
proposed.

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

## How this repository works

```
this repository (full history)  ──►  GitHub fork (pr/* only)  ──►  pull request to larp
```

- **Here:** every branch, the history of every port and every test build.
- **GitHub fork:** used only to open pull requests. A `pr/*` branch is pushed
  when its pull request is opened and deleted after the pull request is merged
  or closed.
- **Upstream:** [`gamingwithhomie/larp`](https://github.com/gamingwithhomie/larp)
  (`main` and `amd-test`) decides what ships.

## Branches

This page is on the `home` branch, which holds only this README and the
license. The code is on the other branches:

| Branch | Contents |
|---|---|
| `main`, `amd-test` | Snapshots of the upstream branches with the same names |
| `pr/*` | One change per branch, based on upstream `main` or `amd-test` |
| `feat/*` | Work in progress |

Tags are the upstream release tags.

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
  [larp](https://github.com/gamingwithhomie/larp): the base
- [jaxe](https://github.com/eikkapine/jaxe) by eikkapine: AMD work (Anti-Lag 2, compiler guard, adapter choice)
- [ReVIctory](https://github.com/ReTerryDavis/ReVIctory) by staticman256: low window, sampler null view
- [Darner](https://github.com/tyr0nsur/Darner) by Andreww2009: BCPack decoder
- [SandBar](https://github.com/SandBar-developer/VIctory-SandBar) by thatblend: DirectStorage workers and handles
- [RedHex](https://codeberg.org/snaked/redhex): where these changes were first
  built and measured

## License

GPL-3.0-or-later, the same license as upstream. See [LICENSE](LICENSE).
