# Vendored Terminus

This directory contains the Terminus ANE kernel read/write primitive, vendored
for LARA's iOS 27.0 - 27.2.1 backend.

- Upstream: https://github.com/Revealer-team/Terminus (`main`, commit `b13ceb9`)
- Updated 2026-12-29 from upstream main.
- LARA applies small local patches on top of upstream:
  - transport.m: lower unload high-water to 1 and delay to 200 ms
  - transport.m: reuse a small fixed pool of model files/keys to limit ANE DataVault accumulation
- `krw_init` downloads/caches the exact kernelcache under
  `Caches/Kernelcaches/kernelcache.<machine>-<build>.im4p` and exposes only the
  public buffer read/write API in `krw/krw.h`.
- Terminus is licensed under GPL-3.0 (see `LICENSE.txt`).
