# ✦ Astral — Build 12.6 (`v0.12.6`)

Adds automatic SpringBoard respring recovery.

## Features

- Adds an **Auto-Reapply After Respring** setting (enabled by default).
- Keeps Astral alive in the background with the existing silent-audio keepalive while RemoteCall is active.
- Watches for SpringBoard's PID to exit and respawn, then reinitializes RemoteCall to the new SpringBoard in the background and runs the existing auto-apply flow.
- Disables auto-reapply if two resprings occur within 30 seconds to avoid a respring loop.
- Skips remote cleanup when a RemoteCall target task has already exited, so replacing a dead SpringBoard session does not hang on dead-thread operations.
- Retains the Build 12.5 backboardd debug probe and Build 12.4 RemoteCall deadlock fix.
