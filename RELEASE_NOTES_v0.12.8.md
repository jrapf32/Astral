# ✦ Astral — Build 12.8 (`v0.12.8`) — Phase 0 probe

Debug-only target-side code-execution feasibility probes in SpringBoard.

## PoC

- **Phase 0A:** attempts `dlopen` of test dylibs (`LaraProbe.dylib` signed with app entitlements and `LaraProbePlain.dylib` signed without entitlements) into SpringBoard and calls `lara_probe_ping()`.
- **Phase 0B:** maps RWX memory in SpringBoard, writes a tiny `mov w0,#0x1337; ret` arm64e function, and calls it via RemoteCall.
- **Phase 0C:** maps RW, writes the same function, switches to RX with `mprotect`, and calls it.
- Reports handles, return values, dlerror, and RemoteCall errors in the Debug PoC section of RemoteCall Customizer.
- Retains the Build 12.7 A14 fix, Build 12.6 respring trigger, and Build 12.5 backboardd probe.
