# ✦ Astral — Build 12.1 (`v0.12.1`)

Follow-up hardening for the RemoteCall IPC lookup panic reported on iOS 27 39-bit beta kernels.

## Fixes

- Rejects canonical kernel addresses below `VM_MIN_KERNEL_ADDRESS` on 39-bit layouts so invalid pointers can no longer reach `copy_validate_kernel_addr()` and panic.
- Validates alignment and kernel range before reading `ipc_space.is_table` and rejects unaligned IPC-space/table/entry pointers.
- Removes the unsafe task-offset fallback scan and keeps strict bounds checks on the decoded IPC entry table.
- Retains the raw zone/VM kalloc-array decoder from Build 12 for 39-bit and 47-bit layouts.

## Assets

- Installable IPA: `astralbuild12.1.ipa`
- Version: `0.12.1`
