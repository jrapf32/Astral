#pragma once

#include <stdbool.h>
#include <stdint.h>

// Remote-only port of MilkyWayReborn (floating app windows / backgrounding).
// All UI lives in SpringBoard and is driven through lara's SpringBoard
// RemoteCall session. Call these helpers inside a springBoard operation.
bool mw_start(void);
bool mw_tick(void);
void mw_stop(void);
void mw_forget(void);
bool mw_open_app(const char *bundleID, const char *sceneID);
bool mw_close_all_windows(void);
bool mw_return_to_home(void);
int mw_window_count(void);
