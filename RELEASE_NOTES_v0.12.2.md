# ✦ Astral — Build 12.2 (`v0.12.2`)

Fixes a kernel panic caused by the Device Information CPU usage sampler racing with Terminus.

## Fixes

- Switched the Home/Device performance CPU sampler from `host_statistics(HOST_CPU_LOAD_INFO)` to `host_processor_info(PROCESSOR_CPU_LOAD_INFO)`.
- Avoids reading the same host-statistics cache record that the Terminus ANE bulk carrier temporarily redirects while preparing the persistent socket carrier.
- Preserves the Build 12/12.1 RemoteCall IPC validation and kalloc-array decoding fixes.

## Assets

- Installable IPA: `astralbuild12.2.ipa`
- Version: `0.12.2`
