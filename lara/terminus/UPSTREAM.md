# Vendored Terminus

This directory contains the Terminus ANE kernel read/write primitive, vendored
for LARA's iOS 27.0 - 27.2.1 backend.

- Upstream: https://github.com/Revealer-team/Terminus (`main`, commit `223661d`)
- LARA uses upstream Terminus as-is. It derives the kernel layout and ANE
  carrier plan at runtime from the exact kernelcache and live ANE hardware, so
  there is no bundled device-profile table or LARA-specific fork patch set.
- `krw_init` downloads/caches the exact kernelcache under
  `Caches/Kernelcaches/kernelcache.<machine>-<build>.im4p` and exposes only the
  public buffer read/write API in `krw/krw.h`.
- Terminus is licensed under GPL-3.0 (see `LICENSE.txt`).
