# RedLarp

Working repository for AMD / RDNA4 contributions to
[larp](https://github.com/gamingwithhomie/larp), a community fork of
[VIctory](https://github.com/Marvisak/VIctory).

**This is not a release channel.** There are no builds here. Download releases
from the upstream project. **This repository contains no game files, code or
assets**, and it is not affiliated with or endorsed by the game's developer or
publisher.

## What this repository is for

Changes are made and tested here first, mostly on a Radeon RX 9070 XT. Then
they go upstream as pull requests.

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

This page is on the `home` branch, which holds only this README and the license.
The code is on the other branches:

| Branch | Contents |
|---|---|
| `main`, `amd-test` | Snapshots of the upstream branches with the same names |
| `pr/*` | One change per branch, ready for a pull request, based on upstream `main` or `amd-test` |
| `amd-port-test` | Upstream `amd-test` plus every `pr/*` change, used for in-game testing |
| `redhex-amd*`, `port/*` | History of the port from RedHex (the integration branch and the lane branches) |
| `feat/*`, `test/*` | Work in progress and experiments |
| `stable-*` | Stable upstream releases plus a single fix, used for A/B comparison |

Tags are the upstream release tags.

## Upstream pull requests

| PR | Change | Base |
|---|---|---|
| [#511](https://github.com/gamingwithhomie/larp/pull/511) | xmem: keep a stretch below 4 GiB for the title's 32-bit graphics heap | `main` |
| [#665](https://github.com/gamingwithhomie/larp/pull/665) | Descriptors: a sampler's record in a heap of views becomes a null view | `main` |
| [#666](https://github.com/gamingwithhomie/larp/pull/666) | BCPack: 256-block strips, SWAR block rebuild, per-thread history rings | `main` |
| [#667](https://github.com/gamingwithhomie/larp/pull/667) | DirectStorage: enqueue without the scheduler's lock, kept read buffers, `LARP_DSTORAGE_IO` modes | `main` |

## Credits

All work here is clean-room. A ported change names its source project, commit
and author in its commit message. Sources:

- [VIctory](https://github.com/Marvisak/VIctory) and
  [larp](https://github.com/gamingwithhomie/larp), the base
- [jaxe](https://github.com/eikkapine/jaxe) by eikkapine (AMD Anti-Lag 2, among others)
- RedHex, Darner, SandBar and ReVIctory, credited per commit

## License

GPL-3.0-or-later, the same license as upstream. See [LICENSE](LICENSE).
