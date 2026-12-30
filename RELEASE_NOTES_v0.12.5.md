# ✦ Astral — Build 12.5 (`v0.12.5`) — debug PoC

Debug-only backboardd RemoteCall probe.

## PoC

- Adds a debug-only button in RemoteCall Customizer to open a temporary RemoteCall session to `backboardd`.
- Calls `getpid`, `getuid`, `geteuid`, and `getppid` inside backboardd to verify remote execution.
- Saves and restores RemoteCall's shared-cache slide state around the probe so the active SpringBoard session is not disturbed.
- Destroys the temporary session after the probe.
- Retains the Build 12.4 RemoteCall deadlock fix.
