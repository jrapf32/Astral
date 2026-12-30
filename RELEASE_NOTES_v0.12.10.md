# ✦ Astral — Build 12.10 (`v0.12.10`) — Phase 0B/0C write fix

Fixes the mapped-code probe staging path.

## Finding

- Phase 0A safe probe confirmed remote `dlopen`/`dlerror` work in SpringBoard, while loading a local ad-hoc dylib caused a fatal EXC_GUARD/respring.
- Phase 0B returned `remote_write failed addr=0x100000000000`: `remote_write` cannot map the newly created private anonymous page through the existing vm-map page mapper.

## Changes

- Phase 0B/0C now stage the tiny probe code in a remote `malloc` buffer via `remote_write`, then copy it into the mapped executable page using a remote `memcpy` call before executing it.
- Phase 0C still performs the `mprotect(RW→RX)` transition before invocation.
