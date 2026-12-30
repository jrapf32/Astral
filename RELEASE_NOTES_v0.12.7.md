# ✦ Astral — Build 12.7 (`v0.12.7`)

Fixes A14 Bionic Terminus ANE setup failure on iOS 27.2.

## Fixes

- Retries ANE model loads through the compiler-service clone transport when the direct precompiled loader returns ANE error 57 (`Program load failed — operation not permitted` / underlying `0x17`).
- Derives the clone architecture (`h13` for A14) from the live ANE CPU subtype.
- Keeps all existing RemoteCall, respring recovery, and probe changes.
