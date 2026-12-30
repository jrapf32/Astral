#pragma once

#include <stdbool.h>
#include <stdint.h>

// Remote-only port of MilkyWayReborn (floating app windows / backgrounding)
// with Zetsu-style multitasking additions: split placement modes, per-window
// orientation, optional scene scaling and global show/hide.
// All UI lives in SpringBoard and is driven through lara's SpringBoard
// RemoteCall session. Call these helpers inside a springBoard operation.

typedef enum {
    MWWindowModeFloating    = 0,
    MWWindowModeSplitTop    = 1,
    MWWindowModeSplitBottom = 2,
    MWWindowModeSplitAuto   = 3,
    MWWindowModeSplitLeft   = 4,
    MWWindowModeSplitRight  = 5,
} MWWindowMode;

bool mw_start(void);
bool mw_tick(void);
void mw_stop(void);
void mw_forget(void);
bool mw_open_app(const char *bundleID, const char *sceneID);
bool mw_open_app_mode(const char *bundleID, const char *sceneID,
                      int mode, int scaleOverride, int orientation);
bool mw_rotate_window(const char *bundleID);
bool mw_set_windows_hidden(bool hidden);
bool mw_windows_hidden(void);
bool mw_close_all_windows(void);
bool mw_return_to_home(void);
int mw_window_count(void);
