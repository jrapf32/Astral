# ✦ Astral — Build 12.3 (`v0.12.3`)

Fixes the RemoteCall IPC lookup tag-check panic on MTE iOS 27 kernels.

## Fixes

- Preserves the live 4-bit MTE allocation tag when decoding `ipc_space.is_table` kalloc-array pointers instead of ORing it into the sign-extension nibble.
- Fixes the kernel tag-check panic while reading an IPC entry on iPhone18,2 / iOS 27.2 (24B119).
- Retains the Build 12/12.1 IPC validation and Build 12.2 CPU sampler fixes.

## Assets

- Installable IPA: `astralbuild12.3.ipa`
- Version: `0.12.3`
