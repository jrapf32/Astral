# ✦ Astral — Build 12.9 (`v0.12.9`) — Phase 0A safe probe

Updates the Phase 0 target-code-execution probe after 24A5418b feedback.

## Findings

- `Phase 0A` calling `dlopen` on the locally built/ad-hoc test dylib inside SpringBoard triggered a fatal `EXC_GUARD` (`GUARD_TYPE_USER`, LIBSYSTEM code 5) and killed/resprung SpringBoard.
- That confirms direct local dylib `dlopen` into SpringBoard is not viable without a code-signing/AMFI bypass.

## Changes

- Phase 0A now only tests safe `dlopen` paths (already-loaded system frameworks and a missing path) and reports `dlerror`, while explicitly skipping the local ad-hoc dylib.
- Phase 0B/0C (RWX and RW→RX mapped-code execution probes) remain available for the next test.
