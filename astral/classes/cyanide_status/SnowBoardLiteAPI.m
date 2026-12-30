//
//  SnowBoardLiteAPI.m
//  lara — Tweak Loader / SnowBoard Lite C-ABI bridge.
//
//  Subset of the Cyanide status bridge needed by Tweak Loader:
//  SnowBoard Lite theme import and apply/stop on the active SpringBoard
//  RemoteCall session. All other status overlays are intentionally omitted.
//

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <string.h>

#import "CYRemoteCompat.h"
#import "CYRemoteCompatBridge.h"
#import "snowboardlite.h"
#import "SBLArchiveExtractor.h"
#import "themer.h"

static RemoteCall *cy_proc(void *p)
{
    return p ? (__bridge RemoteCall *)p : nil;
}

static bool cy_begin_sb(void *procPtr, bool *owned)
{
    if (owned) *owned = false;
    if (!ch_remote_begin_operation()) return false;
    if (procPtr) {
        cy_set_external_proc(cy_proc(procPtr));
        return true;
    }
    if (init_remote_call("SpringBoard", false) == 0) {
        if (owned) *owned = true;
        return true;
    }
    ch_remote_end_operation();
    return false;
}

static void cy_end_sb(bool owned)
{
    if (owned) destroy_remote_call();
    ch_remote_end_operation();
}

static void cy_copy_string(char *out, size_t outLen, NSString *s)
{
    if (!out || outLen == 0) return;
    out[0] = '\0';
    if (!s) return;
    const char *u = s.UTF8String;
    if (!u) return;
    strncpy(out, u, outLen - 1);
    out[outLen - 1] = '\0';
}

__attribute__((visibility("default")))
bool cy_sbl_apply(void *proc)
{
    bool owned = false;
    if (!cy_begin_sb(proc, &owned)) return false;
    bool ok = settings_apply_snowboardlite_from_defaults_locked(
        NSUserDefaults.standardUserDefaults);
    cy_end_sb(owned);
    return ok;
}

__attribute__((visibility("default")))
bool cy_sbl_stop(void *proc)
{
    bool owned = false;
    if (!cy_begin_sb(proc, &owned)) return false;
    bool ok = themer_stop_in_session();
    if (ok) themer_forget_remote_state();
    cy_end_sb(owned);
    return ok;
}

__attribute__((visibility("default")))
bool cy_sbl_import_folder(const char *path, const char *name,
                          char *errOut, size_t errLen)
{
    if (errOut && errLen) errOut[0] = '\0';
    if (!path || !path[0]) return false;
    NSError *error = nil;
    NSString *display = (name && name[0]) ? @(name) : nil;
    BOOL ok = settings_sbl_import_folder_theme_named(
        [NSURL fileURLWithPath:@(path)], display, @"folder", &error);
    if (!ok) cy_copy_string(errOut, errLen,
                            error.localizedDescription ?: @"Import failed.");
    return ok;
}

__attribute__((visibility("default")))
bool cy_sbl_import_archive(const char *path, const char *name,
                           char *errOut, size_t errLen)
{
    if (errOut && errLen) errOut[0] = '\0';
    if (!path || !path[0]) return false;
    NSString *staging = [NSTemporaryDirectory() stringByAppendingPathComponent:
        [NSString stringWithFormat:@"sbl-import-%@", NSUUID.UUID.UUIDString]];
    NSError *error = nil;
    if (!SBLExtractArchiveToDirectory([NSURL fileURLWithPath:@(path)], staging, &error)) {
        cy_copy_string(errOut, errLen,
                       error.localizedDescription ?: @"Could not extract the archive.");
        return false;
    }
    NSString *display = (name && name[0]) ? @(name)
        : [[@(path) lastPathComponent] stringByDeletingPathExtension];
    BOOL ok = settings_sbl_import_folder_theme_named(
        [NSURL fileURLWithPath:staging], display, @"archive", &error);
    [[NSFileManager defaultManager] removeItemAtPath:staging error:nil];
    if (!ok) cy_copy_string(errOut, errLen,
                            error.localizedDescription ?: @"Import failed.");
    return ok;
}

__attribute__((visibility("default")))
bool cy_icon_theme_apply(void *proc, NSDictionary *images)
{
    if (![images isKindOfClass:NSDictionary.class] || images.count == 0) return false;
    bool owned = false;
    if (!cy_begin_sb(proc, &owned)) return false;
    bool ok = themer_apply_data_in_session(images);
    cy_end_sb(owned);
    return ok;
}

__attribute__((visibility("default")))
bool cy_icon_theme_stop(void *proc)
{
    bool owned = false;
    if (!cy_begin_sb(proc, &owned)) return false;
    bool ok = themer_stop_in_session();
    if (ok) themer_forget_remote_state();
    cy_end_sb(owned);
    return ok;
}

__attribute__((visibility("default")))
bool cy_sbl_has_selected(void)
{
    return settings_snowboardlite_has_selected_theme();
}

__attribute__((visibility("default")))
void cy_sbl_selected_name(char *out, size_t outLen)
{
    cy_copy_string(out, outLen,
                   settings_snowboardlite_selected_theme_display_name());
}

__attribute__((visibility("default")))
void cy_sbl_forget(void)
{
    themer_forget_remote_state();
}
