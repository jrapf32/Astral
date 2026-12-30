# ✦ Astral — Build 12.4 (`v0.12.4`)

Fixes the iOS 27 RemoteCall watchdog deadlock during TRO setup.

## Fixes

- Marks the suspended dummy TRO thread with `TH_OPT_IDLE_THREAD` while the session owns its forged mutex, so `proc_info` does not block on it while holding the task lock.
- Publishes the ownerless `NEEDS_WAKEUP` dummy-mutex handoff as a full 64-bit store so stale MCS tail bits cannot suppress the helper wake.
- Restores the dummy thread's original options during cleanup.
- Retains the Build 12.3 IPC tag fix and Build 12.2 CPU sampler fix.

## Assets

- Installable IPA: `astralbuild12.4.ipa`
- Version: `0.12.4`
