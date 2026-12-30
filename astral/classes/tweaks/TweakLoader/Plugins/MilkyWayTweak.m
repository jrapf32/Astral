//
//  MilkyWayTweak.m
//  Astral / lara
//
//  RemoteCall-only port of MilkyWayReborn (https://github.com/34306/MilkyWayReborn).
//  Original MilkyWay2 by akusio; MilkyWayReborn by 34306.
//
//  There is no dylib injection here. lara creates the passthrough windows,
//  title bars, host scenes and gesture recognizers in SpringBoard through its
//  existing RemoteCall session, and polls their state on the live Tweak SDK
//  ticker. This keeps the port compatible with the same sideloaded build and
//  code-signing model as every other Astral tweak.
//

#import "MilkyWayTweak.h"
#import "../../../cyanide_home/CHome.h"
#import "../../../cyanide_status/sb_walk.h"
#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <math.h>
#import <stdarg.h>
#import <signal.h>
#import <string.h>
#import <stdlib.h>
#import <time.h>

#define MW_MAX_WINDOWS       8
#define MW_MAX_LAYERS        16
#define MW_MAX_PENDING       4
#define MW_MAX_SUBVIEWS      32
#define MW_TITLE_BAR_WIDTH   100.0
#define MW_RESIZE_LEFT       1
#define MW_RESIZE_RIGHT      2
#define MW_RESIZE_TOP        4
#define MW_RESIZE_BOTTOM     8

// Splits are temporarily disabled while the native switcher card integration is
// stabilized. Windowed/floating apps keep working normally.
#define MW_SPLITS_ENABLED    0

typedef struct {
    double x, y, w, h;
} MWCGRect;

typedef struct {
    double x, y;
} MWCGPoint;

typedef struct {
    double a, b, c, d, tx, ty;
} MWAffine;

typedef struct {
    double r, g, b, a;
} MWColor;

typedef struct {
    MWColor closeColor, minColor, maxColor, titleBarColor, titleLabelColor, stretchColor;
    MWCGRect closeFrame, minFrame, maxFrame, stretchFrame, titleLabelFrame;
    double closeRadius, minRadius, maxRadius, stretchRadius;
    bool closeRight, minRight, maxRight, stretchRight;
    double titleBarHeight, titleLabelFontSize;
} MWTheme;

typedef struct {
    bool used;
    int slot;
    char bundleID[192];
    char sceneID[256];
    char title[256];

    uint64_t window;
    uint64_t mainView;
    uint64_t titleBar;
    uint64_t closeView;
    uint64_t minView;
    uint64_t maxView;
    uint64_t closeGlyph;
    uint64_t minGlyph;
    uint64_t maxGlyph;
    uint64_t rotateView;
    uint64_t rotateGlyph;
    uint64_t controlsPill;
    uint64_t pillGesture;
    uint64_t pillDismissButton;
    uint64_t windowPan;
    uint64_t container;
    uint64_t keyboardWindow;
    uint64_t scene;
    MWCGRect sceneOrigFrame;
    uint64_t assertion;
    uint64_t referenceView;

    uint64_t btnClose;
    uint64_t btnMin;
    uint64_t btnMax;
    uint64_t btnRotate;

    uint64_t colClose, colMin, colMax, colRotate, colTitleBar;
    uint64_t colMain, colClear, colBorder, colPill;

    double x, y, w, h;
    double savedX, savedY, savedW, savedH;
    double titleH;
    bool open;
    bool scaleMode;

    bool dragActive;
    int dragMode;
    int dragDir;
    bool btnActive[4];
    double dragStartX, dragStartY;
    double dragTouchStartX, dragTouchStartY;
    double resizeStartX, resizeStartY, resizeStartW, resizeStartH;
    bool zoomed;
    bool controlsExpanded;
    double controlsDeadline;
    double zoomX, zoomY, zoomW, zoomH;

    MWCGRect theme_closeFrame;
    MWCGRect theme_minFrame;
    MWCGRect theme_maxFrame;

    double createdAt;
    double lastWake;
    double lastAppCheck;
    double lastLayerCheck;
    double lastSceneLookup;
    int orientation;
    int requestedOrientation;
    int sceneOrientationSent;
    int placement;

    uint64_t layers[MW_MAX_LAYERS];
    int layerCount;
    int lastContentStateLogged;

} MWWindow;

typedef struct {
    bool active;
    char bundleID[192];
    char sceneID[256];
    int mode;
    int scaleOverride;
    int orientation;
    double deadline;
    double lastAttempt;
} MWPending;

static MWWindow g_windows[MW_MAX_WINDOWS];
static MWPending g_pending[MW_MAX_PENDING];
static bool g_started = false;
static bool g_windowsHidden = false;
static int g_sessionPid = 0;
static uint64_t g_sessionGen = 0;

static uint64_t g_switcherView = 0;
static uint64_t g_switcherRecognizer = 0;
static bool g_switcherTriggered = false;
static bool g_switcherDragging = false;
static uint64_t g_switcherHighlight = 0;
static char g_switcherSourceBundle[192] = {0};
static char g_switcherSourceScene[256] = {0};
static char g_switcherTargetBundle[192] = {0};
static bool g_splitActive = false;
static bool g_splitLandscape = false;
static char g_splitBundleA[192] = {0};
static char g_splitBundleB[192] = {0};
static char g_splitSceneA[256] = {0};
static char g_splitSceneB[256] = {0};
static uint64_t g_splitCardWindow = 0;
static bool g_splitCardOwnWindow = false;
static uint64_t g_splitCardView = 0;
static uint64_t g_splitCardTap = 0;
static uint64_t g_splitHiddenCards[8] = {0};
static int g_splitHiddenCardCount = 0;
static uint64_t g_splitInjectedLayout = 0;
static char g_splitLayoutKey[1024] = {0};
static double g_lastSplitInjectAttempt = 0;
static int g_splitInjectAttempts = 0;
static uint64_t g_splitNativeCard = 0;
static bool g_switcherClosingAfterSplit = false;
static bool g_switcherHidWindows = false;
static bool g_switcherRestorePending = false;
static double g_switcherRestoreAt = 0;
static bool g_splitBackgrounded = false;
static double g_lastSplitRotationCheck = 0;
static double g_lastSplitScreenW = 0;
static double g_lastSplitScreenH = 0;
static bool g_lastSplitLandscape = false;
static bool g_splitPickActive = false;
static uint64_t g_splitPickOverlay = 0;
static uint64_t g_splitPickGesture = 0;
static uint64_t g_splitPickPan = 0;
static uint64_t g_splitPickScrollView = 0;
static double g_splitPickDeadline = 0;
static double g_splitPickPanStartX = 0;
static bool g_splitPickPanActive = false;
static char g_splitPickSource[192] = {0};
static char g_splitPickScene[256] = {0};
static int g_windowLevelClock = 0;
static void mw_update_split_group(void);
static MWWindow *mw_window_for_bundle(const char *bundleID);
static void mw_frontmost_bundle(char *out, size_t cap);
static void mw_layout_window_geometry(MWWindow *win);
static void mw_update_layers(MWWindow *win, bool force);

// Home-screen "Open in Window" shortcut hook (SBIconView.applicationShortcutItems).
#define MW_SHORTCUT_TYPE_PREFIX "com.astral.milkyway.open."
#define MW_SHORTCUT_TYPE_SPLIT_PREFIX "com.astral.milkyway.split."
#define MW_SHORTCUT_CACHE 256
static bool g_shortcutHookInstalled = false;
static bool g_shortcutMaterialized = false;
static uint64_t g_shortcutMethod = 0;
static uint64_t g_shortcutOriginalIMP = 0;
static uint64_t g_shortcutGetterIMP = 0;
static uint64_t g_shortcutKey = 0;
static uint64_t g_shortcutItemsOffset = 0;
static uint64_t g_shortcutFetchedOffset = 0;
static double g_lastShortcutScan = 0;
static double g_lastShortcutFullScan = 0;
static double g_lastSwitcherCheck = 0;
static uint64_t g_shortcutSeenViews[MW_SHORTCUT_CACHE];
static char g_shortcutSeenBundles[MW_SHORTCUT_CACHE][192];
static uint64_t g_shortcutSeenOriginal[MW_SHORTCUT_CACHE];
static uint64_t g_shortcutSeenFetched[MW_SHORTCUT_CACHE];
static int g_shortcutSeenNext = 0;

static void mw_log(const char *fmt, ...) __attribute__((format(printf, 1, 2)));
static void mw_log(const char *fmt, ...)
{
    char buf[1024];
    va_list ap;
    va_start(ap, fmt);
    vsnprintf(buf, sizeof(buf), fmt, ap);
    va_end(ap);
    ch_logf("[MW] %s\n", buf);
}

static double mw_now(void)
{
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (double)ts.tv_sec + (double)ts.tv_nsec / 1000000000.0;
}

static bool mw_kind_of(uint64_t obj, const char *className)
{
    if (!r_is_objc_ptr(obj) || !className) return false;
    uint64_t cls = r_class(className);
    if (!cls) return false;
    if (!r_responds_main(obj, "isKindOfClass:")) return false;
    return r_msg2_main(obj, "isKindOfClass:", cls, 0, 0, 0) != 0;
}

static uint64_t mw_msg_retained(uint64_t obj, const char *sel)
{
    if (!r_is_objc_ptr(obj) || !sel) return 0;
    if (!r_responds_main(obj, sel)) return 0;
    return r_msg2_main_retained(obj, sel);
}

static uint64_t mw_msg_object(uint64_t obj, const char *sel)
{
    if (!r_is_objc_ptr(obj) || !sel) return 0;
    if (!r_responds_main(obj, sel)) return 0;
    return r_msg2_main(obj, sel, 0, 0, 0, 0);
}

static uint64_t mw_msg_object1(uint64_t obj, const char *sel, uint64_t a0)
{
    if (!r_is_objc_ptr(obj) || !sel) return 0;
    if (!r_responds_main(obj, sel)) return 0;
    return r_msg2_main(obj, sel, a0, 0, 0, 0);
}

static uint64_t mw_msg_u64(uint64_t obj, const char *sel)
{
    if (!r_is_objc_ptr(obj) || !sel) return 0;
    if (!r_responds_main(obj, sel)) return 0;
    return r_msg2_main(obj, sel, 0, 0, 0, 0);
}

static bool mw_msg_bool(uint64_t obj, const char *sel)
{
    return (mw_msg_u64(obj, sel) & 0xff) != 0;
}

static void mw_set_bool(uint64_t obj, const char *sel, bool value)
{
    if (!r_is_objc_ptr(obj) || !sel) return;
    if (!r_responds_main(obj, sel)) return;
    uint8_t v = value ? 1 : 0;
    r_msg2_main_raw(obj, sel, &v, sizeof(v), NULL, 0, NULL, 0, NULL, 0);
}

static void mw_set_double(uint64_t obj, const char *sel, double value)
{
    if (!r_is_objc_ptr(obj) || !sel) return;
    if (!r_responds_main(obj, sel)) return;
    r_msg2_main_raw(obj, sel, &value, sizeof(value), NULL, 0, NULL, 0, NULL, 0);
}

static void mw_set_float(uint64_t obj, const char *sel, float value)
{
    if (!r_is_objc_ptr(obj) || !sel) return;
    if (!r_responds_main(obj, sel)) return;
    r_msg2_main_raw(obj, sel, &value, sizeof(value), NULL, 0, NULL, 0, NULL, 0);
}

static void mw_set_int(uint64_t obj, const char *sel, int64_t value)
{
    if (!r_is_objc_ptr(obj) || !sel) return;
    if (!r_responds_main(obj, sel)) return;
    uint64_t v = (uint64_t)value;
    r_msg2_main_raw(obj, sel, &v, sizeof(v), NULL, 0, NULL, 0, NULL, 0);
}

static void mw_set_object(uint64_t obj, const char *sel, uint64_t value)
{
    if (!r_is_objc_ptr(obj) || !sel) return;
    if (!r_responds_main(obj, sel)) return;
    r_msg2_main(obj, sel, value, 0, 0, 0);
}

static void mw_set_rect(uint64_t obj, const char *sel, MWCGRect rect)
{
    if (!r_is_objc_ptr(obj) || !sel) return;
    if (!r_responds_main(obj, sel)) return;
    r_msg2_main_raw(obj, sel, &rect, sizeof(rect), NULL, 0, NULL, 0, NULL, 0);
}

static void mw_set_point(uint64_t obj, const char *sel, MWCGPoint pt)
{
    if (!r_is_objc_ptr(obj) || !sel) return;
    if (!r_responds_main(obj, sel)) return;
    r_msg2_main_raw(obj, sel, &pt, sizeof(pt), NULL, 0, NULL, 0, NULL, 0);
}

static void mw_set_affine(uint64_t obj, const char *sel, MWAffine t)
{
    if (!r_is_objc_ptr(obj) || !sel) return;
    if (!r_responds_main(obj, sel)) return;
    r_msg2_main_raw(obj, sel, &t, sizeof(t), NULL, 0, NULL, 0, NULL, 0);
}

static bool mw_get_rect(uint64_t obj, const char *sel, MWCGRect *out)
{
    if (!r_is_objc_ptr(obj) || !sel || !out) return false;
    if (!r_responds_main(obj, sel)) return false;
    memset(out, 0, sizeof(*out));
    return r_msg2_main_struct_ret(obj, sel, out, sizeof(*out),
                                  NULL, 0, NULL, 0, NULL, 0, NULL, 0);
}

static bool mw_get_point(uint64_t obj, const char *sel, uint64_t arg, MWCGPoint *out)
{
    if (!r_is_objc_ptr(obj) || !sel || !out) return false;
    if (!r_responds_main(obj, sel)) return false;
    memset(out, 0, sizeof(*out));
    return r_msg2_main_struct_ret(obj, sel, out, sizeof(*out),
                                  &arg, sizeof(arg), NULL, 0, NULL, 0, NULL, 0);
}

static uint64_t mw_retain(uint64_t obj)
{
    if (!r_is_objc_ptr(obj)) return 0;
    r_msg2_main(obj, "retain", 0, 0, 0, 0);
    return obj;
}

static void mw_release(uint64_t obj)
{
    if (!r_is_objc_ptr(obj)) return;
    r_msg2_main(obj, "release", 0, 0, 0, 0);
}

static bool mw_read_string(uint64_t obj, char *out, size_t cap)
{
    if (!out || cap == 0) return false;
    out[0] = '\0';
    if (!r_is_objc_ptr(obj)) return false;
    if (!mw_kind_of(obj, "NSString")) return false;
    return r_read_nsstring(obj, out, cap);
}

static uint64_t mw_temp_nsstring(const char *s)
{
    if (!s || !s[0]) return 0;
    return r_nsstr_retained(s);
}

static int mw_collection_count(uint64_t collection)
{
    if (!r_is_objc_ptr(collection)) return 0;
    if (mw_kind_of(collection, "NSArray")) {
        uint64_t n = mw_msg_u64(collection, "count");
        return n > 512 ? 512 : (int)n;
    }
    if (mw_kind_of(collection, "NSSet")) {
        uint64_t arr = mw_msg_retained(collection, "allObjects");
        if (!arr) return 0;
        uint64_t n = mw_msg_u64(arr, "count");
        mw_release(arr);
        return n > 512 ? 512 : (int)n;
    }
    return 0;
}

// Returns a +1 NSArray snapshot for arrays or sets, or 0.
static uint64_t mw_collection_array(uint64_t collection)
{
    if (!r_is_objc_ptr(collection)) return 0;
    if (mw_kind_of(collection, "NSArray")) return mw_retain(collection);
    if (mw_kind_of(collection, "NSSet")) return mw_msg_retained(collection, "allObjects");
    return 0;
}

static uint64_t mw_array_object(uint64_t array, int index)
{
    if (!r_is_objc_ptr(array) || index < 0) return 0;
    if (!mw_kind_of(array, "NSArray")) return 0;
    return r_msg2_main(array, "objectAtIndex:", (uint64_t)index, 0, 0, 0);
}

static uint64_t mw_screen_bounds_rect(MWCGRect *out)
{
    if (!out) return 0;
    memset(out, 0, sizeof(*out));
    uint64_t cls = r_class("UIScreen");
    uint64_t screen = cls ? r_msg2_main(cls, "mainScreen", 0, 0, 0, 0) : 0;
    if (!screen) return 0;
    return mw_get_rect(screen, "bounds", out);
}

static MWCGRect mw_screen_rect(void)
{
    MWCGRect r = {0, 0, 1024, 1366};
    MWCGRect got;
    if (mw_screen_bounds_rect(&got) && got.w > 1 && got.h > 1) r = got;
    return r;
}

static uint64_t mw_fb_scene_manager(void)
{
    uint64_t fb = r_class("FBSceneManager");
    if (fb && r_responds_main(fb, "sharedInstance"))
        return r_msg2_main(fb, "sharedInstance", 0, 0, 0, 0);
    return 0;
}

static uint64_t mw_scene_manager(void)
{
    static const char *workspaces[] = { "SBMainWorkspace", "SBWorkspace", NULL };
    for (int i = 0; workspaces[i]; i++) {
        uint64_t cls = r_class(workspaces[i]);
        if (!cls) continue;
        if (!r_responds_main(cls, "sharedInstance")) continue;
        uint64_t ws = r_msg2_main(cls, "sharedInstance", 0, 0, 0, 0);
        if (!r_is_objc_ptr(ws)) continue;
        uint64_t mgr = mw_msg_object(ws, "sceneManager");
        if (r_is_objc_ptr(mgr)) return mgr;
    }
    return mw_fb_scene_manager();
}

static uint64_t mw_candidate_scene(uint64_t candidate, const char *identifier)
{
    if (!r_is_objc_ptr(candidate) || !identifier || !identifier[0]) return 0;

    uint64_t scene = 0;
    if (r_responds_main(candidate, "scene")) {
        uint64_t s = mw_msg_object(candidate, "scene");
        if (r_is_objc_ptr(s)) scene = s;
    }
    if (!scene && r_responds_main(candidate, "identifier")) scene = candidate;

    char buf[256];
    if (scene) {
        uint64_t sid = mw_msg_object(scene, "identifier");
        if (mw_read_string(sid, buf, sizeof(buf)) && strstr(buf, identifier))
            return scene;
        uint64_t pid = mw_msg_object(scene, "persistentIdentifier");
        if (mw_read_string(pid, buf, sizeof(buf)) && strstr(buf, identifier))
            return scene;
    }
    if (r_responds_main(candidate, "sceneIdentifier")) {
        uint64_t sid = mw_msg_object(candidate, "sceneIdentifier");
        if (mw_read_string(sid, buf, sizeof(buf)) && strstr(buf, identifier)) {
            if (scene) return scene;
            uint64_t s = mw_msg_object(candidate, "scene");
            if (r_is_objc_ptr(s)) return s;
        }
    }
    return 0;
}

static uint64_t mw_scene_from_collection(uint64_t collection, const char *identifier)
{
    uint64_t arr = mw_collection_array(collection);
    if (!arr) return 0;
    int n = mw_collection_count(arr);
    uint64_t found = 0;
    for (int i = 0; i < n && !found; i++) {
        uint64_t candidate = mw_array_object(arr, i);
        found = mw_candidate_scene(candidate, identifier);
    }
    mw_release(arr);
    return found;
}

static uint64_t mw_scene_from_dictionary(uint64_t dict, const char *identifier)
{
    if (!mw_kind_of(dict, "NSDictionary") || !identifier || !identifier[0]) return 0;

    uint64_t key = mw_temp_nsstring(identifier);
    if (key) {
        if (r_responds_main(dict, "objectForKey:")) {
            uint64_t candidate = r_msg2_main(dict, "objectForKey:", key, 0, 0, 0);
            uint64_t scene = mw_candidate_scene(candidate, identifier);
            if (scene) { r_release(key); return scene; }
        }
        r_release(key);
    }

    uint64_t vals = mw_msg_retained(dict, "allValues");
    if (vals) {
        uint64_t found = mw_scene_from_collection(vals, identifier);
        mw_release(vals);
        if (found) return found;
    }

    uint64_t keys = mw_msg_retained(dict, "allKeys");
    if (keys && mw_kind_of(keys, "NSArray")) {
        int n = mw_collection_count(keys);
        uint64_t found = 0;
        for (int i = 0; i < n && !found; i++) {
            uint64_t k = mw_array_object(keys, i);
            char kbuf[256];
            if (!mw_read_string(k, kbuf, sizeof(kbuf)) || !strstr(kbuf, identifier)) continue;
            if (r_responds_main(dict, "objectForKey:")) {
                uint64_t candidate = r_msg2_main(dict, "objectForKey:", k, 0, 0, 0);
                found = mw_candidate_scene(candidate, identifier);
            }
        }
        mw_release(keys);
        if (found) return found;
    } else if (keys) {
        mw_release(keys);
    }
    return 0;
}

// Fallback scene lookup: walk the scene manager's object ivars and look for
// dictionaries / arrays that contain the desired scene or scene handle. Uses
// ivar_getOffset + a remote strchr on the type encoding so we never poke at
// dyld-shared-cache strings through the page-mapping cache. This mirrors
// MilkyWayReborn's deep ivar strategy for OS versions that rename or move the
// scene maps.
static uint64_t mw_scan_manager_ivars_for_scene(uint64_t obj, const char *identifier, int depth)
{
    if (!r_is_objc_ptr(obj) || !identifier || !identifier[0]) return 0;
    uint64_t cls = r_dlsym_call(R_TIMEOUT, "object_getClass", obj, 0, 0, 0, 0, 0, 0, 0);
    if (!r_is_objc_ptr(cls)) return 0;
    uint64_t countPtr = r_dlsym_call(R_TIMEOUT, "malloc", 4, 0, 0, 0, 0, 0, 0, 0);
    if (!countPtr) return 0;
    uint32_t zero = 0;
    ch_remote_write(countPtr, &zero, sizeof(zero));
    uint64_t ivars = r_dlsym_call(R_TIMEOUT, "class_copyIvarList", cls, countPtr,
                                   0, 0, 0, 0, 0, 0);
    uint32_t count = 0;
    if (ivars) ch_remote_read(countPtr, &count, sizeof(count));
    r_dlsym_call(R_TIMEOUT, "free", countPtr, 0, 0, 0, 0, 0, 0, 0);
    if (!ivars) return 0;
    if (count > 128) count = 128;

    uint64_t found = 0;
    for (uint32_t i = 0; i < count && !found; i++) {
        uint64_t ivar = 0;
        if (!ch_remote_read(ivars + (uint64_t)i * 8, &ivar, sizeof(ivar)) || !ivar) continue;
        uint64_t typePtr = r_dlsym_call(R_TIMEOUT, "ivar_getTypeEncoding",
                                        ivar, 0, 0, 0, 0, 0, 0, 0);
        if (!typePtr) continue;
        uint64_t at = r_dlsym_call(R_TIMEOUT, "strchr", typePtr, '@', 0, 0, 0, 0, 0, 0);
        if (at != typePtr) continue; // not an object ivar
        int64_t offset = (int64_t)r_dlsym_call(R_TIMEOUT, "ivar_getOffset",
                                               ivar, 0, 0, 0, 0, 0, 0, 0);
        if (offset < 0) continue;
        uint64_t value = ch_remote_read64(obj + (uint64_t)offset);
        if (!r_is_objc_ptr(value)) continue;
        if (mw_kind_of(value, "NSDictionary")) {
            if (mw_collection_count(value) <= 256)
                found = mw_scene_from_dictionary(value, identifier);
        } else if (mw_kind_of(value, "NSArray") || mw_kind_of(value, "NSSet")) {
            if (mw_collection_count(value) <= 256)
                found = mw_scene_from_collection(value, identifier);
        } else if (depth > 0 &&
                   !mw_kind_of(value, "NSString") &&
                   !mw_kind_of(value, "NSNumber") &&
                   !mw_kind_of(value, "NSData") &&
                   !mw_kind_of(value, "NSURL") &&
                   !mw_kind_of(value, "NSDate") &&
                   !mw_kind_of(value, "NSValue") &&
                   !mw_kind_of(value, "NSIndexSet") &&
                   !mw_kind_of(value, "NSBundle")) {
            // Only descend one level into container-like ivars on fallback.
            uint64_t sub = mw_scan_manager_ivars_for_scene(value, identifier, depth - 1);
            if (sub) found = sub;
        }
    }
    r_dlsym_call(R_TIMEOUT, "free", ivars, 0, 0, 0, 0, 0, 0, 0);
    return found;
}

static bool mw_is_scene_object(uint64_t obj)
{
    return r_is_objc_ptr(obj) &&
           r_responds_main(obj, "layerManager") &&
           r_responds_main(obj, "settings") &&
           r_responds_main(obj, "identifier");
}

static uint64_t mw_scene_from_result(uint64_t result, const char *identifier)
{
    if (!r_is_objc_ptr(result)) return 0;
    if (mw_is_scene_object(result)) return result;
    if (r_responds_main(result, "scene")) {
        uint64_t scene = mw_msg_object(result, "scene");
        if (mw_is_scene_object(scene)) return scene;
    }
    if (mw_kind_of(result, "NSArray") || mw_kind_of(result, "NSSet")) {
        uint64_t scene = identifier ? mw_scene_from_collection(result, identifier) : 0;
        if (scene) return scene;
        uint64_t arr = mw_collection_array(result);
        if (!arr) return 0;
        int n = mw_collection_count(arr);
        if (n > 256) n = 256;
        for (int i = 0; i < n; i++) {
            uint64_t item = mw_array_object(arr, i);
            if (mw_is_scene_object(item)) { mw_release(arr); return item; }
            if (r_responds_main(item, "scene")) {
                uint64_t s = mw_msg_object(item, "scene");
                if (mw_is_scene_object(s)) { mw_release(arr); return s; }
            }
        }
        mw_release(arr);
    }
    return 0;
}

static uint64_t mw_application_for_bundle(const char *bundleID);
static uint64_t mw_fb_scene_manager(void);
static uint64_t mw_scene_manager(void);
static uint64_t mw_scene_from_manager_selectors(uint64_t mgr, const char *identifier);

static uint64_t mw_find_scene_in_application(const char *bundleID, const char *sceneID)
{
    if (!bundleID || !bundleID[0]) return 0;
    uint64_t app = mw_application_for_bundle(bundleID);
    if (!r_is_objc_ptr(app)) return 0;
    static const char *singleSceneSels[] = {
        "mainScene", "scene", "primaryScene", "activeScene", "currentScene", NULL
    };
    for (int i = 0; singleSceneSels[i]; i++) {
        if (!r_responds_main(app, singleSceneSels[i])) continue;
        uint64_t result = mw_msg_object(app, singleSceneSels[i]);
        uint64_t scene = mw_scene_from_result(result, bundleID);
        if (scene) return scene;
        if (sceneID && sceneID[0]) {
            scene = mw_scene_from_result(result, sceneID);
            if (scene) return scene;
        }
    }
    static const char *collections[] = { "scenes", "allScenes", "sceneHandles", NULL };
    for (int i = 0; collections[i]; i++) {
        if (!r_responds_main(app, collections[i])) continue;
        uint64_t coll = mw_msg_object(app, collections[i]);
        uint64_t scene = mw_scene_from_result(coll, bundleID);
        if (scene) return scene;
        if (sceneID && sceneID[0]) {
            scene = mw_scene_from_result(coll, sceneID);
            if (scene) return scene;
        }
    }
    // iOS 13+ exposes the app's base scene identifier; feed it to every scene
    // manager selector (this is the supported way to turn an SBApplication
    // into an FBScene when -mainScene is unavailable).
    static const char *identifierSels[] = {
        "_baseSceneIdentifier", "baseSceneIdentifier", "sceneIdentifier",
        "persistentSceneIdentifier", NULL
    };
    uint64_t managers[2] = { mw_scene_manager(), mw_fb_scene_manager() };
    for (int i = 0; identifierSels[i]; i++) {
        if (!r_responds_main(app, identifierSels[i])) continue;
        uint64_t nsid = mw_msg_object(app, identifierSels[i]);
        char baseID[256];
        if (!mw_read_string(nsid, baseID, sizeof(baseID)) || !baseID[0]) continue;
        for (int m = 0; m < 2; m++) {
            if (!r_is_objc_ptr(managers[m])) continue;
            uint64_t scene = mw_scene_from_manager_selectors(managers[m], baseID);
            if (scene) return scene;
        }
    }
    uint64_t ps = mw_msg_retained(app, "processState");
    if (ps) {
        static const char *psSels[] = { "scene", "mainScene", "scenes", NULL };
        for (int i = 0; psSels[i] && !r_responds_main(ps, psSels[i]); i++) {}
        for (int i = 0; psSels[i]; i++) {
            if (!r_responds_main(ps, psSels[i])) continue;
            uint64_t scene = mw_scene_from_result(mw_msg_object(ps, psSels[i]), bundleID);
            if (scene) { mw_release(ps); return scene; }
        }
        mw_release(ps);
    }
    return 0;
}

static uint64_t mw_scene_from_manager_selectors(uint64_t mgr, const char *identifier)
{
    if (!r_is_objc_ptr(mgr) || !identifier || !identifier[0]) return 0;
    static const char *sels[] = {
        "sceneWithIdentifier:", "sceneForIdentifier:", "existingSceneWithIdentifier:",
        "sceneFromIdentityToken:", "sceneFromIdentityTokenStringRepresentation:", NULL
    };
    uint64_t key = mw_temp_nsstring(identifier);
    if (!key) return 0;
    uint64_t found = 0;
    for (int i = 0; sels[i] && !found; i++) {
        if (!r_responds_main(mgr, sels[i])) continue;
        uint64_t result = r_msg2_main(mgr, sels[i], key, 0, 0, 0);
        found = mw_scene_from_result(result, identifier);
    }
    r_release(key);
    return found;
}

static uint64_t mw_scene_from_manager(uint64_t mgr, const char *identifier)
{
    if (!r_is_objc_ptr(mgr) || !identifier || !identifier[0]) return 0;

    uint64_t selected = mw_scene_from_manager_selectors(mgr, identifier);
    if (selected) return selected;

    static const char *managerDictIvars[] = { "_scenesByID", "_scenes", NULL };
    for (int i = 0; managerDictIvars[i]; i++) {
        uint64_t dict = r_ivar_value(mgr, managerDictIvars[i]);
        uint64_t scene = mw_scene_from_dictionary(dict, identifier);
        if (scene) return scene;
    }

    uint64_t workspace = r_ivar_value(mgr, "_workspace");
    if (r_is_objc_ptr(workspace)) {
        static const char *wsDictIvars[] = {
            "_allScenesByID", "_scenesByIdentifier", "_scenesByID", NULL
        };
        for (int i = 0; wsDictIvars[i]; i++) {
            uint64_t dict = r_ivar_value(workspace, wsDictIvars[i]);
            uint64_t scene = mw_scene_from_dictionary(dict, identifier);
            if (scene) return scene;
        }
    }

    static const char *mapIvars[] = {
        "_persistentMapSceneIdentityToSceneHandle",
        "_transientMapSceneIdentityToSceneHandle", NULL
    };
    for (int i = 0; mapIvars[i]; i++) {
        uint64_t map = r_ivar_value(mgr, mapIvars[i]);
        if (!mw_kind_of(map, "NSDictionary") && !mw_kind_of(map, "NSSet") &&
            !mw_kind_of(map, "NSArray")) continue;
        uint64_t scene = mw_scene_from_collection(map, identifier);
        if (scene) return scene;
        if (mw_kind_of(map, "NSDictionary")) {
            uint64_t vals = mw_msg_retained(map, "allValues");
            if (vals) {
                scene = mw_scene_from_collection(vals, identifier);
                mw_release(vals);
            }
            if (scene) return scene;
        }
    }

    if (r_responds_main(mgr, "sceneWithIdentifier:")) {
        uint64_t scene = mw_scene_from_manager_selectors(mgr, identifier);
        if (scene) return scene;
    }

    if (r_responds_main(mgr, "allScenes")) {
        uint64_t all = mw_msg_retained(mgr, "allScenes");
        if (all) {
            uint64_t scene = mw_scene_from_collection(all, identifier);
            mw_release(all);
            if (scene) return scene;
        }
    }

    uint64_t scanned = mw_scan_manager_ivars_for_scene(mgr, identifier, 1);
    if (scanned) return scanned;
    if (r_is_objc_ptr(workspace)) {
        scanned = mw_scan_manager_ivars_for_scene(workspace, identifier, 1);
        if (scanned) return scanned;
    }
    return 0;
}

static uint64_t mw_find_scene_identifier(const char *identifier)
{
    if (!identifier || !identifier[0]) return 0;
    uint64_t appScene = mw_find_scene_in_application(identifier, identifier);
    if (appScene) return appScene;

    uint64_t managers[2] = { mw_scene_manager(), mw_fb_scene_manager() };
    for (int i = 0; i < 2; i++) {
        if (!r_is_objc_ptr(managers[i])) continue;
        if (i == 1 && managers[1] == managers[0]) continue;
        uint64_t scene = mw_scene_from_manager(managers[i], identifier);
        if (scene) return scene;
    }

    uint64_t sbMgr = r_class("SBSceneManager");
    uint64_t identityProvider = r_class("SBSceneIdentityProvider");
    if (sbMgr && identityProvider &&
        r_responds_main(sbMgr, "existingSceneHandleForSceneIdentity:") &&
        r_responds_main(identityProvider, "identityForIdentifier:")) {
        uint64_t key = mw_temp_nsstring(identifier);
        if (key) {
            uint64_t identity = r_msg2_main(identityProvider, "identityForIdentifier:", key, 0, 0, 0);
            r_release(key);
            if (r_is_objc_ptr(identity)) {
                uint64_t handle = r_msg2_main(sbMgr, "existingSceneHandleForSceneIdentity:",
                                              identity, 0, 0, 0);
                uint64_t scene = mw_candidate_scene(handle, identifier);
                if (scene) return scene;
            }
        }
    }
    return 0;
}

static uint64_t mw_find_scene(const char *bundleID, const char *sceneID)
{
    if (bundleID && bundleID[0]) {
        uint64_t scene = mw_find_scene_identifier(bundleID);
        if (scene) return scene;
    }
    if (sceneID && sceneID[0]) {
        uint64_t scene = mw_find_scene_identifier(sceneID);
        if (scene) return scene;
    }
    return 0;
}

static uint64_t mw_application_controller(void)
{
    uint64_t cls = r_class("SBApplicationController");
    if (!cls || !r_responds_main(cls, "sharedInstance")) return 0;
    return r_msg2_main(cls, "sharedInstance", 0, 0, 0, 0);
}

static uint64_t mw_application_for_bundle(const char *bundleID)
{
    if (!bundleID || !bundleID[0]) return 0;
    uint64_t ctrl = mw_application_controller();
    if (!ctrl || !r_responds_main(ctrl, "applicationWithBundleIdentifier:")) return 0;
    uint64_t key = mw_temp_nsstring(bundleID);
    if (!key) return 0;
    uint64_t app = r_msg2_main(ctrl, "applicationWithBundleIdentifier:", key, 0, 0, 0);
    r_release(key);
    return app;
}

static bool mw_app_is_running(uint64_t app)
{
    if (!r_is_objc_ptr(app)) return false;
    uint64_t ps = mw_msg_retained(app, "processState");
    if (!ps) return false;
    bool running = mw_msg_bool(ps, "isRunning");
    mw_release(ps);
    return running;
}

static int mw_app_pid(uint64_t app)
{
    if (!r_is_objc_ptr(app)) return 0;
    if (r_responds_main(app, "pid")) {
        int64_t pid = (int64_t)r_msg2_main(app, "pid", 0, 0, 0, 0);
        if (pid > 0) return (int)pid;
    }
    uint64_t ps = mw_msg_retained(app, "processState");
    if (!ps) return 0;
    int pid = 0;
    if (r_responds_main(ps, "pid")) pid = (int)(int64_t)r_msg2_main(ps, "pid", 0, 0, 0, 0);
    mw_release(ps);
    return pid;
}

static void mw_update_scene_settings(uint64_t scene, MWCGRect frame, int orientation, bool foreground)
{
    if (!r_is_objc_ptr(scene)) return;
    uint64_t settings = mw_msg_retained(scene, "settings");
    uint64_t mutableSettings = 0;
    if (r_responds_main(scene, "mutableSettings"))
        mutableSettings = mw_msg_retained(scene, "mutableSettings");
    if (!mutableSettings && settings && r_responds_main(settings, "mutableCopy"))
        mutableSettings = mw_msg_retained(settings, "mutableCopy");
    if (!mutableSettings) mutableSettings = mw_retain(settings);
    if (settings) mw_release(settings);
    if (!mutableSettings) return;

    if (frame.w > 1 && frame.h > 1 && r_responds_main(mutableSettings, "setFrame:"))
        mw_set_rect(mutableSettings, "setFrame:", frame);
    if (orientation >= 1 && orientation <= 4 &&
        r_responds_main(mutableSettings, "setInterfaceOrientation:"))
        mw_set_int(mutableSettings, "setInterfaceOrientation:", orientation);
    if (r_responds_main(mutableSettings, "setForeground:"))
        mw_set_bool(mutableSettings, "setForeground:", foreground);
    if (foreground && r_responds_main(mutableSettings, "setDeactivationReasons:"))
        mw_set_int(mutableSettings, "setDeactivationReasons:", 0);

    uint64_t zeroArg = 0;
    if (r_responds_main(scene, "updateSettings:withTransitionContext:")) {
        r_msg2_main_raw(scene, "updateSettings:withTransitionContext:",
                        &mutableSettings, sizeof(mutableSettings),
                        &zeroArg, sizeof(zeroArg), NULL, 0, NULL, 0);
    } else if (r_responds_main(scene, "updateSettings:withTransitionContext:completion:")) {
        r_msg2_main_raw(scene, "updateSettings:withTransitionContext:completion:",
                        &mutableSettings, sizeof(mutableSettings),
                        &zeroArg, sizeof(zeroArg), &zeroArg, sizeof(zeroArg), NULL, 0);
    }
    mw_release(mutableSettings);
}

static void mw_wake_scene(uint64_t scene)
{
    if (!r_is_objc_ptr(scene)) return;
    mw_update_scene_settings(scene, (MWCGRect){0, 0, 0, 0}, 0, true);
}

static bool mw_scene_needs_wake(uint64_t scene)
{
    if (!r_is_objc_ptr(scene)) return false;
    uint64_t settings = mw_msg_retained(scene, "settings");
    if (!settings) return true;
    bool foreground = false;
    if (r_responds_main(settings, "isForeground"))
        foreground = mw_msg_bool(settings, "isForeground");
    else if (r_responds_main(settings, "foreground"))
        foreground = mw_msg_bool(settings, "foreground");
    bool reasonsZero = true;
    if (r_responds_main(settings, "deactivationReasons"))
        reasonsZero = mw_msg_u64(settings, "deactivationReasons") == 0;
    mw_release(settings);
    if (!foreground || !reasonsZero) return true;
    if (r_responds_main(scene, "isValid") && !mw_msg_bool(scene, "isValid")) return false;
    return false;
}

static bool mw_scene_frame_and_orientation(uint64_t scene, MWCGRect *frameOut, int *orientationOut)
{
    MWCGRect frame = mw_screen_rect();
    int orientation = 1;
    uint64_t settings = scene ? mw_msg_retained(scene, "settings") : 0;
    if (settings) {
        if (r_responds_main(settings, "interfaceOrientation")) {
            int64_t o = (int64_t)r_msg2_main(settings, "interfaceOrientation", 0, 0, 0, 0);
            if (o >= 1 && o <= 4) orientation = (int)o;
        }
        if (r_responds_main(settings, "frame")) {
            MWCGRect got;
            if (mw_get_rect(settings, "frame", &got) && got.w > 1 && got.h > 1)
                frame = got;
        }
        mw_release(settings);
    }
    if (frameOut) *frameOut = frame;
    if (orientationOut) *orientationOut = orientation;
    return true;
}

static uint64_t mw_active_window_scene(void)
{
    uint64_t appCls = r_class("UIApplication");
    uint64_t app = appCls ? r_msg2_main(appCls, "sharedApplication", 0, 0, 0, 0) : 0;
    if (!app) return 0;
    uint64_t scenes = mw_msg_retained(app, "connectedScenes");
    if (scenes) {
        uint64_t arr = mw_collection_array(scenes);
        mw_release(scenes);
        if (arr) {
            int n = mw_collection_count(arr);
            uint64_t fallback = 0;
            for (int i = 0; i < n; i++) {
                uint64_t s = mw_array_object(arr, i);
                if (!mw_kind_of(s, "UIWindowScene")) continue;
                if (!fallback) fallback = s;
                int64_t state = (int64_t)mw_msg_u64(s, "activationState");
                if (state == 0) { mw_release(arr); return s; }
            }
            mw_release(arr);
            if (fallback) return fallback;
        }
    }
    uint64_t windows = mw_msg_retained(app, "windows");
    if (windows) {
        int n = mw_collection_count(windows);
        for (int i = 0; i < n; i++) {
            uint64_t w = mw_array_object(windows, i);
            uint64_t ws = mw_msg_object(w, "windowScene");
            if (r_is_objc_ptr(ws)) { mw_release(windows); return ws; }
        }
        mw_release(windows);
    }
    return 0;
}

static uint64_t mw_screen_reference_view(void)
{
    uint64_t iconCtrlCls = r_class("SBIconController");
    uint64_t ctrl = iconCtrlCls ? r_msg2_main(iconCtrlCls, "sharedInstance", 0, 0, 0, 0) : 0;
    if (ctrl) {
        uint64_t mgr = mw_msg_object(ctrl, "iconManager");
        if (mgr) {
            uint64_t root = mw_msg_object(mgr, "rootFolderController");
            if (root) {
                uint64_t v = mw_msg_object(root, "view");
                if (r_is_objc_ptr(v)) return mw_retain(v);
            }
        }
    }
    uint64_t appCls = r_class("UIApplication");
    uint64_t app = appCls ? r_msg2_main(appCls, "sharedApplication", 0, 0, 0, 0) : 0;
    if (!app) return 0;
    uint64_t windows = mw_msg_retained(app, "windows");
    if (!windows) return 0;
    uint64_t view = 0;
    int n = mw_collection_count(windows);
    if (n > 0) view = mw_array_object(windows, 0);
    if (view) mw_retain(view);
    mw_release(windows);
    return view;
}

static uint64_t mw_new_color(MWColor color)
{
    uint64_t cls = r_class("UIColor");
    if (!cls) return 0;
    uint64_t alloc = r_msg2_main(cls, "alloc", 0, 0, 0, 0);
    if (!alloc) return 0;
    double r = color.r, g = color.g, b = color.b, a = color.a;
    return r_msg2_main_raw(alloc, "initWithRed:green:blue:alpha:",
                           &r, sizeof(r), &g, sizeof(g), &b, sizeof(b), &a, sizeof(a));
}

static uint64_t mw_new_view_frame(const char *className, MWCGRect frame)
{
    uint64_t cls = r_class(className);
    if (!cls) return 0;
    uint64_t alloc = r_msg2_main(cls, "alloc", 0, 0, 0, 0);
    if (!alloc) return 0;
    return r_msg2_main_raw(alloc, "initWithFrame:",
                           &frame, sizeof(frame), NULL, 0, NULL, 0, NULL, 0);
}

static uint64_t mw_new_glass_view(MWCGRect frame)
{
    uint64_t glassCls = r_class("UIGlassEffect");
    uint64_t effectViewCls = r_class("UIVisualEffectView");
    if (glassCls && effectViewCls &&
        r_responds_main(glassCls, "effectWithStyle:") &&
        r_responds_main(effectViewCls, "alloc")) {
        // UIGlassEffectStyleClear = 1, interactive glass like SpringBoard's pill.
        uint64_t effect = r_msg2_main(glassCls, "effectWithStyle:", 1, 0, 0, 0);
        if (r_is_objc_ptr(effect)) {
            if (r_responds_main(effect, "setInteractive:"))
                mw_set_bool(effect, "setInteractive:", true);
            uint64_t alloc = r_msg2_main(effectViewCls, "alloc", 0, 0, 0, 0);
            if (alloc) {
                uint64_t view = r_msg2_main(alloc, "initWithEffect:", effect, 0, 0, 0);
                if (r_is_objc_ptr(view)) {
                    mw_set_rect(view, "setFrame:", frame);
                    mw_set_bool(view, "setUserInteractionEnabled:", true);
                    mw_set_bool(view, "setClipsToBounds:", true);
                    return view;
                }
            }
        }
    }
    return mw_new_view_frame("UIView", frame);
}

static void mw_style_traffic_light(uint64_t view, uint64_t color, double radius)
{
    if (!r_is_objc_ptr(view)) return;
    uint64_t layer = mw_msg_object(view, "layer");
    if (!layer) return;
    mw_set_double(layer, "setCornerRadius:", radius);
    mw_set_bool(layer, "setMasksToBounds:", false);
    mw_set_double(layer, "setBorderWidth:", 0.0);
    if (color) {
        uint64_t cg = mw_msg_object(color, "CGColor");
        if (cg) {
            uint64_t val = cg;
            r_msg2_main_raw(layer, "setShadowColor:",
                            &val, sizeof(val), NULL, 0, NULL, 0, NULL, 0);
        }
    }
    mw_set_float(layer, "setShadowOpacity:", 0.35f);
    mw_set_double(layer, "setShadowRadius:", 2.0);
    MWCGPoint offset = {0.0, 1.5};
    r_msg2_main_raw(layer, "setShadowOffset:",
                    &offset, sizeof(offset), NULL, 0, NULL, 0, NULL, 0);
}

static uint64_t mw_symbol_image(const char *name)
{
    if (!name || !name[0]) return 0;
    uint64_t cls = r_class("UIImage");
    if (!cls || !r_responds_main(cls, "systemImageNamed:")) return 0;
    uint64_t ns = mw_temp_nsstring(name);
    if (!ns) return 0;
    uint64_t image = r_msg2_main(cls, "systemImageNamed:", ns, 0, 0, 0);
    r_release(ns);
    if (!r_is_objc_ptr(image)) return 0;
    if (r_responds_main(image, "imageWithRenderingMode:")) {
        uint64_t templateImage = r_msg2_main(image, "imageWithRenderingMode:", 2, 0, 0, 0);
        if (r_is_objc_ptr(templateImage)) image = templateImage;
    }
    return mw_retain(image);
}

static uint64_t mw_add_control_glyph(uint64_t control, MWCGRect controlFrame,
                                     const char *primarySymbol, const char *fallbackSymbol)
{
    if (!r_is_objc_ptr(control)) return 0;
    uint64_t image = mw_symbol_image(primarySymbol);
    if (!image && fallbackSymbol) image = mw_symbol_image(fallbackSymbol);
    if (!image) return 0;
    double side = fmin(controlFrame.w, controlFrame.h);
    double inset = fmax(3.0, side * 0.25);
    MWCGRect glyphFrame = {inset, inset,
                           fmax(0.0, controlFrame.w - 2.0 * inset),
                           fmax(0.0, controlFrame.h - 2.0 * inset)};
    uint64_t glyph = mw_new_view_frame("UIImageView", glyphFrame);
    if (!glyph) { mw_release(image); return 0; }
    mw_set_object(glyph, "setImage:", image);
    mw_release(image);
    mw_set_int(glyph, "setContentMode:", 1);
    mw_set_bool(glyph, "setUserInteractionEnabled:", false);
    uint64_t tint = mw_new_color((MWColor){0.0, 0.0, 0.0, 0.58});
    if (tint) {
        mw_set_object(glyph, "setTintColor:", tint);
        mw_release(tint);
    }
    r_msg2_main(control, "addSubview:", glyph, 0, 0, 0);
    return glyph; // +1 from alloc/init
}

static void mw_update_zoom_glyph(MWWindow *win)
{
    if (!win || !win->maxGlyph) return;
    uint64_t image = win->zoomed
        ? mw_symbol_image("arrow.down.right.and.arrow.up.left")
        : mw_symbol_image("arrow.up.left.and.arrow.down.right");
    if (!image && win->zoomed) image = mw_symbol_image("arrow.down.left.and.arrow.up.right");
    if (!image && !win->zoomed) image = mw_symbol_image("arrow.up.right.and.arrow.down.left");
    if (image) {
        mw_set_object(win->maxGlyph, "setImage:", image);
        mw_release(image);
    }
}

static uint64_t mw_new_window(MWCGRect frame)
{
    uint64_t cls = r_class("UIWindow");
    if (!cls) return 0;
    uint64_t alloc = r_msg2_main(cls, "alloc", 0, 0, 0, 0);
    if (!alloc) return 0;
    uint64_t windowScene = mw_active_window_scene();
    if (windowScene && r_responds_main(alloc, "initWithWindowScene:")) {
        uint64_t w = r_msg2_main(alloc, "initWithWindowScene:", windowScene, 0, 0, 0);
        if (w) return w;
    }
    return r_msg2_main_raw(alloc, "initWithFrame:",
                           &frame, sizeof(frame), NULL, 0, NULL, 0, NULL, 0);
}

static void mw_theme_defaults(MWTheme *t)
{
    memset(t, 0, sizeof(*t));
    t->closeColor = (MWColor){1.0, 0.27, 0.23, 1.0};
    t->minColor = (MWColor){1.0, 0.78, 0.04, 1.0};
    t->maxColor = (MWColor){0.18, 0.78, 0.32, 1.0};
    t->titleBarColor = (MWColor){0.96, 0.96, 0.97, 1.0};
    t->titleLabelColor = (MWColor){0.33, 0.33, 0.33, 1.0};
    t->stretchColor = (MWColor){0.5, 0.5, 0.5, 0.25};
    t->closeFrame = (MWCGRect){8, 4, 16, 16};
    t->minFrame = (MWCGRect){28, 4, 16, 16};
    t->maxFrame = (MWCGRect){48, 4, 16, 16};
    t->stretchFrame = (MWCGRect){76, 0, 24, 24};
    t->titleLabelFrame = (MWCGRect){44, 0, 44, 24};
    t->closeRadius = 8;
    t->minRadius = 8;
    t->maxRadius = 8;
    t->stretchRadius = 5;
    t->closeRight = false;
    t->minRight = false;
    t->maxRight = false;
    t->stretchRight = true;
    t->titleBarHeight = 24;
    t->titleLabelFontSize = 12;
}

static MWColor mw_theme_color(id dict, MWColor fallback)
{
    if (![dict isKindOfClass:NSDictionary.class]) return fallback;
    NSDictionary *c = ((NSDictionary *)dict)[@"Color"];
    if (![c isKindOfClass:NSDictionary.class]) return fallback;
    return (MWColor){
        [c[@"Red"] doubleValue],
        [c[@"Green"] doubleValue],
        [c[@"Blue"] doubleValue],
        [c[@"Alpha"] doubleValue]
    };
}

static MWCGRect mw_theme_frame(id dict, MWCGRect fallback)
{
    if (![dict isKindOfClass:NSDictionary.class]) return fallback;
    NSDictionary *f = ((NSDictionary *)dict)[@"Frame"];
    if (![f isKindOfClass:NSDictionary.class]) return fallback;
    CGFloat x = [f[@"X"] doubleValue];
    CGFloat y = [f[@"Y"] doubleValue];
    CGFloat w = [f[@"Width"] doubleValue];
    CGFloat h = [f[@"Height"] doubleValue];
    if (w < 0 || h < 0) return fallback;
    return (MWCGRect){x, y, w, h};
}

static bool mw_springboard_dark_mode(void)
{
    uint64_t cls = r_class("UITraitCollection");
    uint64_t tc = cls ? r_msg2_main(cls, "currentTraitCollection", 0, 0, 0, 0) : 0;
    if (!tc) return false;
    return mw_msg_u64(tc, "userInterfaceStyle") == 2;
}

static void mw_load_theme(MWTheme *t)
{
    mw_theme_defaults(t);
    @autoreleasepool {
        NSDictionary *theme = [NSDictionary dictionaryWithContentsOfFile:
            @"/var/mobile/Library/Preferences/com.milkyway.reborn.theme.plist"];
        if (![theme isKindOfClass:NSDictionary.class]) {
            theme = [NSDictionary dictionaryWithContentsOfFile:
                @"/var/mobile/Library/Preferences/com.milkyway.reborn.theme.default.plist"];
        }
        if ([theme isKindOfClass:NSDictionary.class]) {
            id close = theme[@"CloseButton"];
            id min = theme[@"MinButton"];
            id max = theme[@"MaxButton"];
            id stretch = theme[@"StretchButton"];
            id titleBar = theme[@"TitleBar"];
            id titleLabel = theme[@"TitleLabel"];
            t->closeColor = mw_theme_color(close, t->closeColor);
            t->minColor = mw_theme_color(min, t->minColor);
            t->maxColor = mw_theme_color(max, t->maxColor);
            t->titleBarColor = mw_theme_color(titleBar, t->titleBarColor);
            t->titleLabelColor = mw_theme_color(titleLabel, t->titleLabelColor);
            t->stretchColor = mw_theme_color(stretch, t->stretchColor);
            t->closeFrame = mw_theme_frame(close, t->closeFrame);
            t->minFrame = mw_theme_frame(min, t->minFrame);
            t->maxFrame = mw_theme_frame(max, t->maxFrame);
            t->stretchFrame = mw_theme_frame(stretch, t->stretchFrame);
            t->titleLabelFrame = mw_theme_frame(titleLabel, t->titleLabelFrame);
            if ([close isKindOfClass:NSDictionary.class]) {
                t->closeRadius = [close[@"CornerRadius"] doubleValue] > 0 ? [close[@"CornerRadius"] doubleValue] : t->closeRadius;
                t->closeRight = [close[@"RightAnchor"] boolValue];
            }
            if ([min isKindOfClass:NSDictionary.class]) {
                t->minRadius = [min[@"CornerRadius"] doubleValue] > 0 ? [min[@"CornerRadius"] doubleValue] : t->minRadius;
                t->minRight = [min[@"RightAnchor"] boolValue];
            }
            if ([max isKindOfClass:NSDictionary.class]) {
                t->maxRadius = [max[@"CornerRadius"] doubleValue] > 0 ? [max[@"CornerRadius"] doubleValue] : t->maxRadius;
                t->maxRight = [max[@"RightAnchor"] boolValue];
            }
            if ([stretch isKindOfClass:NSDictionary.class]) {
                t->stretchRadius = [stretch[@"CornerRadius"] doubleValue] > 0 ? [stretch[@"CornerRadius"] doubleValue] : t->stretchRadius;
                t->stretchRight = [stretch[@"RightAnchor"] boolValue];
            }
            if ([titleBar isKindOfClass:NSDictionary.class]) {
                id frameDict = ((NSDictionary *)titleBar)[@"Frame"];
                if ([frameDict isKindOfClass:NSDictionary.class]) {
                    double h = [frameDict[@"Height"] doubleValue];
                    if (h >= 1) t->titleBarHeight = h;
                }
            }
            if ([titleLabel isKindOfClass:NSDictionary.class]) {
                double fs = [titleLabel[@"FontSize"] doubleValue];
                if (fs >= 1) t->titleLabelFontSize = fs;
            }
        }
    }
    if (t->titleBarHeight < 1) t->titleBarHeight = 24;
    if (t->titleLabelFontSize < 1) t->titleLabelFontSize = 12;
    if (mw_springboard_dark_mode()) {
        MWColor tmp = t->titleBarColor;
        t->titleBarColor = t->titleLabelColor;
        t->titleLabelColor = tmp;
    }
}

static bool mw_scale_mode_for_bundle(const char *bundleID)
{
    if (!bundleID || !bundleID[0]) return false;
    @autoreleasepool {
        NSDictionary *prefs = [NSDictionary dictionaryWithContentsOfFile:
            @"/var/mobile/Library/Preferences/com.milkyway.reborn.scalemode.plist"];
        if (![prefs isKindOfClass:NSDictionary.class]) return false;
        id val = prefs[@(bundleID)];
        return [val respondsToSelector:@selector(boolValue)] ? [val boolValue] : false;
    }
}

static bool mw_class_name_contains(uint64_t obj, const char *needle)
{
    if (!r_is_objc_ptr(obj) || !needle || !needle[0]) return false;
    uint64_t cls = r_dlsym_call(R_TIMEOUT, "object_getClass", obj, 0, 0, 0, 0, 0, 0, 0);
    if (!r_is_objc_ptr(cls)) return false;
    uint64_t name = r_dlsym_call(R_TIMEOUT, "class_getName", cls, 0, 0, 0, 0, 0, 0, 0);
    if (!name) return false;
    uint64_t heap = r_dlsym_call(R_TIMEOUT, "strdup", name, 0, 0, 0, 0, 0, 0, 0);
    if (!heap) return false;
    char buf[192] = {0};
    bool ok = ch_remote_read(heap, buf, sizeof(buf) - 1);
    r_free(heap);
    return ok && strstr(buf, needle) != NULL;
}

static bool mw_is_our_window(uint64_t window)
{
    if (!window) return false;
    if (window == g_splitCardWindow && g_splitCardOwnWindow) return true;
    for (int i = 0; i < MW_MAX_WINDOWS; i++) {
        if (g_windows[i].used && g_windows[i].window == window) return true;
    }
    return false;
}

static uint64_t mw_switcher_view_if_visible(void)
{
    uint64_t cls = r_class("SBMainSwitcherViewController");
    if (!cls || !r_responds_main(cls, "sharedInstance")) return 0;
    uint64_t sw = r_msg2_main(cls, "sharedInstance", 0, 0, 0, 0);
    if (!r_is_objc_ptr(sw)) return 0;
    uint64_t view = mw_msg_retained(sw, "view");
    if (!view) return 0;
    if (mw_msg_bool(view, "isHidden")) { mw_release(view); return 0; }
    uint64_t window = mw_msg_retained(view, "window");
    if (!window) { mw_release(view); return 0; }
    bool hidden = mw_msg_bool(window, "isHidden");
    mw_release(window);
    if (hidden) { mw_release(view); return 0; }
    return view; // +1
}

// iPadOS 26/27 Expose can live in a visible switcher window even while the
// traditional switcher controller's view is hidden. Find that window's view so
// the split card and drag-to-split work in the open-apps grid too.
static uint64_t mw_expose_view_if_visible(void)
{
    uint64_t appCls = r_class("UIApplication");
    uint64_t app = appCls ? r_msg2_main(appCls, "sharedApplication", 0, 0, 0, 0) : 0;
    if (!r_is_objc_ptr(app)) return 0;
    uint64_t windows = mw_msg_retained(app, "windows");
    if (!windows) return 0;
    uint64_t found = 0;
    int n = mw_collection_count(windows);
    if (n > 64) n = 64;
    for (int i = 0; i < n && !found; i++) {
        uint64_t w = mw_array_object(windows, i);
        if (!r_is_objc_ptr(w) || mw_is_our_window(w)) continue;
        if (mw_msg_bool(w, "isHidden")) continue;
        bool looksLikeSwitcher = mw_class_name_contains(w, "Switcher") ||
                                 mw_class_name_contains(w, "Expos") ||
                                 mw_class_name_contains(w, "Fluid");
        uint64_t rvc = r_is_objc_ptr(w) ? mw_msg_object(w, "rootViewController") : 0;
        if (!looksLikeSwitcher && r_is_objc_ptr(rvc)) {
            looksLikeSwitcher = mw_class_name_contains(rvc, "Switcher") ||
                                mw_class_name_contains(rvc, "Expos") ||
                                mw_class_name_contains(rvc, "Fluid");
        }
        if (!looksLikeSwitcher) continue;
        uint64_t v = r_is_objc_ptr(rvc) ? mw_msg_retained(rvc, "view") : 0;
        if (!v || mw_msg_bool(v, "isHidden")) {
            if (v) mw_release(v);
            v = mw_retain(w);
        }
        if (r_is_objc_ptr(v)) found = v;
    }
    mw_release(windows);
    return found; // +1
}

static void mw_dismiss_switcher(void)
{
    uint64_t cls = r_class("SBMainSwitcherViewController");
    if (!cls || !r_responds_main(cls, "sharedInstance")) return;
    uint64_t sw = r_msg2_main(cls, "sharedInstance", 0, 0, 0, 0);
    if (!sw) return;
    const char *sel = "_dismissSwitcherNoninteractivelyToAppLayout:dismissFloatingSwitcher:animated:";
    if (!r_responds_main(sw, sel)) return;
    uint64_t layoutCls = r_class("SBAppLayout");
    if (!layoutCls || !r_responds_main(layoutCls, "homeScreenAppLayout")) return;
    uint64_t home = r_msg2_main(layoutCls, "homeScreenAppLayout", 0, 0, 0, 0);
    if (!home) return;
    r_msg2_main(sw, sel, home, 1, 1, 0);
}

static void mw_press_home_forced(void)
{
    uint64_t appCls = r_class("UIApplication");
    uint64_t app = appCls ? r_msg2_main(appCls, "sharedApplication", 0, 0, 0, 0) : 0;
    if (!r_is_objc_ptr(app)) return;
    static const char *sels[] = {
        "_simulateHomeButtonPress",
        "_simulateHomeButtonPressWithCompletion:",
        "_handleGotoHomeScreenShortcut:",
        "_handleHomeButton", NULL
    };
    for (int i = 0; sels[i]; i++) {
        if (!r_responds_main(app, sels[i])) continue;
        r_msg2_main(app, sels[i], 0, 0, 0, 0);
        return;
    }
}

static bool mw_layout_bundle_and_scene(uint64_t layout, char *bundleOut, size_t bundleCap,
                                       char *sceneOut, size_t sceneCap)
{
    if (!r_is_objc_ptr(layout)) return false;
    if (bundleOut && bundleCap) bundleOut[0] = '\0';
    if (sceneOut && sceneCap) sceneOut[0] = '\0';

    uint64_t items = 0;
    bool releaseItems = false;
    if (r_responds_main(layout, "allItems")) {
        items = mw_msg_retained(layout, "allItems");
        releaseItems = true;
    }
    if (!items && r_responds_main(layout, "centerItem")) {
        uint64_t item = mw_msg_object(layout, "centerItem");
        if (item) items = mw_retain(item);
        releaseItems = true;
    }
    if (!items) {
        uint64_t map = 0;
        if (r_responds_main(layout, "rolesToLayoutItemsMap"))
            map = mw_msg_object(layout, "rolesToLayoutItemsMap");
        if (!map) map = r_ivar_value(layout, "_rolesToLayoutItemsMap");
        if (mw_kind_of(map, "NSDictionary")) {
            uint64_t vals = mw_msg_retained(map, "allValues");
            if (vals && mw_collection_count(vals) > 0) {
                items = mw_retain(mw_array_object(vals, 0));
                releaseItems = true;
            }
            if (vals) mw_release(vals);
        }
    }
    if (!items) return false;

    bool collection = mw_kind_of(items, "NSArray") || mw_kind_of(items, "NSSet");
    uint64_t array = collection ? mw_collection_array(items) : 0;
    int n = collection ? mw_collection_count(array) : 1;
    for (int i = 0; i < n; i++) {
        uint64_t item = collection ? mw_array_object(array, i) : items;
        if (!item) continue;
        if (bundleOut && bundleCap && bundleOut[0] == '\0') {
            uint64_t bid = mw_msg_object(item, "bundleIdentifier");
            mw_read_string(bid, bundleOut, bundleCap);
        }
        if (sceneOut && sceneCap && sceneOut[0] == '\0') {
            uint64_t uid = mw_msg_object(item, "uniqueIdentifier");
            mw_read_string(uid, sceneOut, sceneCap);
        }
        if ((!bundleOut || bundleOut[0]) && (!sceneOut || sceneOut[0])) break;
    }
    if (array) mw_release(array);
    if (releaseItems) mw_release(items);
    return (bundleOut && bundleOut[0] != '\0');
}

static uint64_t mw_app_layout_from_view(uint64_t view)
{
    if (!r_is_objc_ptr(view)) return 0;
    uint64_t cur = mw_retain(view);
    uint64_t found = 0;
    for (int i = 0; i < 32 && r_is_objc_ptr(cur); i++) {
        if (r_responds_main(cur, "appLayout")) {
            uint64_t layout = mw_msg_object(cur, "appLayout");
            if (r_is_objc_ptr(layout)) { found = layout; break; }
        }
        uint64_t parent = mw_msg_retained(cur, "superview");
        mw_release(cur);
        if (!parent || parent == cur) { cur = 0; break; }
        cur = parent;
    }
    if (cur) mw_release(cur);
    return found;
}

static bool mw_switcher_convert_rect(uint64_t view, MWCGRect rect,
                                     uint64_t targetView, MWCGRect *out)
{
    if (!r_is_objc_ptr(view) || !out || !r_responds_main(view, "convertRect:toView:"))
        return false;
    uint64_t target = targetView;
    memset(out, 0, sizeof(*out));
    return r_msg2_main_struct_ret(view, "convertRect:toView:",
                                  out, sizeof(*out),
                                  &rect, sizeof(rect),
                                  &target, sizeof(target),
                                  NULL, 0, NULL, 0);
}

static void mw_switcher_clear_highlight(void)
{
    if (r_is_objc_ptr(g_switcherHighlight)) {
        r_msg2_main(g_switcherHighlight, "removeFromSuperview", 0, 0, 0, 0);
        mw_release(g_switcherHighlight);
    }
    g_switcherHighlight = 0;
    g_switcherTargetBundle[0] = '\0';
}

static void mw_switcher_update_highlight(uint64_t hit, const char *bundle)
{
    if (!r_is_objc_ptr(g_switcherView) || !r_is_objc_ptr(hit) || !bundle || !bundle[0]) {
        mw_switcher_clear_highlight();
        return;
    }
    MWCGRect bounds;
    MWCGRect frame;
    if (!mw_get_rect(hit, "bounds", &bounds) || bounds.w < 1 || bounds.h < 1 ||
        !mw_switcher_convert_rect(hit, bounds, g_switcherView, &frame) ||
        frame.w < 1 || frame.h < 1) {
        mw_switcher_clear_highlight();
        return;
    }
    frame.x -= 6;
    frame.y -= 6;
    frame.w += 12;
    frame.h += 12;
    if (!r_is_objc_ptr(g_switcherHighlight)) {
        g_switcherHighlight = mw_new_view_frame("UIView", frame);
        if (!r_is_objc_ptr(g_switcherHighlight)) return;
        uint64_t fill = mw_new_color((MWColor){0.10, 0.45, 1.0, 0.16});
        uint64_t border = mw_new_color((MWColor){0.10, 0.45, 1.0, 0.92});
        if (fill) {
            mw_set_object(g_switcherHighlight, "setBackgroundColor:", fill);
            mw_release(fill);
        }
        mw_set_bool(g_switcherHighlight, "setUserInteractionEnabled:", false);
        mw_set_bool(g_switcherHighlight, "setClipsToBounds:", true);
        uint64_t layer = mw_msg_object(g_switcherHighlight, "layer");
        if (layer) {
            mw_set_double(layer, "setCornerRadius:", 20.0);
            mw_set_double(layer, "setBorderWidth:", 3.0);
            if (border) {
                uint64_t cg = mw_msg_object(border, "CGColor");
                if (cg) {
                    uint64_t colorVal = cg;
                    r_msg2_main_raw(layer, "setBorderColor:",
                                    &colorVal, sizeof(colorVal), NULL, 0, NULL, 0, NULL, 0);
                }
            }
        }
        if (border) mw_release(border);
        r_msg2_main(g_switcherView, "addSubview:", g_switcherHighlight, 0, 0, 0);
    } else {
        mw_set_rect(g_switcherHighlight, "setFrame:", frame);
    }
    snprintf(g_switcherTargetBundle, sizeof(g_switcherTargetBundle), "%s", bundle);
}

static bool mw_switcher_hit_app(MWCGPoint pt, uint64_t *hitOut,
                                char *bundleOut, size_t bundleCap,
                                char *sceneOut, size_t sceneCap)
{
    if (!r_is_objc_ptr(g_switcherView) || !bundleOut || bundleCap == 0) return false;
    bundleOut[0] = '\0';
    if (sceneOut && sceneCap) sceneOut[0] = '\0';
    uint64_t event = 0;
    uint64_t hit = 0;
    if (r_responds_main(g_switcherView, "hitTest:withEvent:")) {
        hit = r_msg2_main_raw(g_switcherView, "hitTest:withEvent:",
                              &pt, sizeof(pt), &event, sizeof(event),
                              NULL, 0, NULL, 0);
    }
    if (!r_is_objc_ptr(hit)) return false;
    uint64_t layout = mw_app_layout_from_view(hit);
    if (!layout) return false;
    if (!mw_layout_bundle_and_scene(layout, bundleOut, bundleCap,
                                    sceneOut, sceneCap)) return false;
    if (hitOut) *hitOut = hit;
    return true;
}

static bool mw_device_is_landscape(void)
{
    uint64_t appCls = r_class("UIApplication");
    uint64_t app = appCls ? r_msg2_main(appCls, "sharedApplication", 0, 0, 0, 0) : 0;
    if (app) {
        uint64_t scenes = mw_msg_retained(app, "connectedScenes");
        if (scenes) {
            uint64_t arr = mw_collection_array(scenes);
            mw_release(scenes);
            if (arr) {
                uint64_t wsCls = r_class("UIWindowScene");
                int n = mw_collection_count(arr);
                for (int i = 0; i < n; i++) {
                    uint64_t s = mw_array_object(arr, i);
                    if (!r_is_objc_ptr(s)) continue;
                    if (r_is_objc_ptr(wsCls) &&
                        !(r_msg2_main(s, "isKindOfClass:", wsCls, 0, 0, 0) & 0xff))
                        continue;
                    if (!r_responds_main(s, "interfaceOrientation")) continue;
                    int64_t o = (int64_t)r_msg2_main(s, "interfaceOrientation", 0, 0, 0, 0);
                    if (o == 3 || o == 4) { mw_release(arr); return true; }
                    if (o == 1 || o == 2) { mw_release(arr); return false; }
                }
                mw_release(arr);
            }
        }
    }
    uint64_t devCls = r_class("UIDevice");
    uint64_t dev = devCls ? r_msg2_main(devCls, "currentDevice", 0, 0, 0, 0) : 0;
    if (dev && r_responds_main(dev, "orientation")) {
        int64_t o = (int64_t)r_msg2_main(dev, "orientation", 0, 0, 0, 0);
        if (o == 3 || o == 4) return true;
        if (o == 1 || o == 2) return false;
    }
    MWCGRect screen = mw_screen_rect();
    return screen.w > screen.h;
}

static bool mw_switcher_open_split(const char *sourceBundle, const char *sourceScene,
                                   const char *targetBundle, const char *targetScene)
{
#if !MW_SPLITS_ENABLED
    (void)sourceBundle; (void)sourceScene; (void)targetBundle; (void)targetScene;
    return false;
#else
    if (!sourceBundle || !sourceBundle[0] || !targetBundle || !targetBundle[0] ||
        strcmp(sourceBundle, targetBundle) == 0) return false;
    bool landscape = mw_device_is_landscape();
    int firstMode = landscape ? MWWindowModeSplitLeft : MWWindowModeSplitTop;
    int secondMode = landscape ? MWWindowModeSplitRight : MWWindowModeSplitBottom;
    bool first = mw_open_app_mode(sourceBundle,
                                  sourceScene && sourceScene[0] ? sourceScene : NULL,
                                  firstMode, -1, 0);
    bool second = mw_open_app_mode(targetBundle,
                                   targetScene && targetScene[0] ? targetScene : NULL,
                                   secondMode, -1, 0);
    mw_log("switcher split %s + %s (%s) first=%d second=%d",
           sourceBundle, targetBundle, landscape ? "vertical" : "horizontal",
           first, second);
    return first || second;
#endif
}

static void mw_update_split_group(void)
{
#if !MW_SPLITS_ENABLED
    g_splitActive = false;
    g_splitLandscape = false;
    g_splitBundleA[0] = '\0';
    g_splitBundleB[0] = '\0';
    g_splitSceneA[0] = '\0';
    g_splitSceneB[0] = '\0';
    return;
#else
    bool found = false;
    bool landscape = false;
    char ba[192] = {0}, bb[192] = {0}, sa[256] = {0}, sb[256] = {0};
    for (int i = 0; i < MW_MAX_WINDOWS && !found; i++) {
        MWWindow *a = &g_windows[i];
        if (!a->used) continue;
        int p = a->placement;
        if (p != MWWindowModeSplitTop && p != MWWindowModeSplitBottom &&
            p != MWWindowModeSplitLeft && p != MWWindowModeSplitRight) continue;
        int opposite = p == MWWindowModeSplitTop ? MWWindowModeSplitBottom :
                       p == MWWindowModeSplitBottom ? MWWindowModeSplitTop :
                       p == MWWindowModeSplitLeft ? MWWindowModeSplitRight :
                       MWWindowModeSplitLeft;
        for (int j = 0; j < MW_MAX_WINDOWS; j++) {
            if (j == i) continue;
            MWWindow *b = &g_windows[j];
            if (!b->used || b->placement != opposite) continue;
            found = true;
            landscape = (p == MWWindowModeSplitLeft || p == MWWindowModeSplitRight);
            snprintf(ba, sizeof(ba), "%s", a->bundleID);
            snprintf(sa, sizeof(sa), "%s", a->sceneID);
            snprintf(bb, sizeof(bb), "%s", b->bundleID);
            snprintf(sb, sizeof(sb), "%s", b->sceneID);
            break;
        }
    }
    g_splitActive = found;
    g_splitLandscape = landscape;
    if (found) {
        snprintf(g_splitBundleA, sizeof(g_splitBundleA), "%s", ba);
        snprintf(g_splitSceneA, sizeof(g_splitSceneA), "%s", sa);
        snprintf(g_splitBundleB, sizeof(g_splitBundleB), "%s", bb);
        snprintf(g_splitSceneB, sizeof(g_splitSceneB), "%s", sb);
    } else {
        g_splitBundleA[0] = '\0';
        g_splitBundleB[0] = '\0';
        g_splitSceneA[0] = '\0';
        g_splitSceneB[0] = '\0';
    }
#endif
}

static void mw_app_display_name(const char *bundle, char *out, size_t cap)
{
    if (!out || cap == 0) return;
    snprintf(out, cap, "%s", bundle ? bundle : "");
    uint64_t app = bundle ? mw_application_for_bundle(bundle) : 0;
    if (!r_is_objc_ptr(app)) return;
    uint64_t name = mw_msg_object(app, "displayName");
    char tmp[256] = {0};
    if (mw_read_string(name, tmp, sizeof(tmp)) && tmp[0])
        snprintf(out, cap, "%s", tmp);
}

static uint64_t mw_app_icon_image(const char *bundleID)
{
    if (!bundleID || !bundleID[0]) return 0;
    uint64_t appCls = r_class("UIApplication");
    uint64_t app = appCls ? r_msg2_main(appCls, "sharedApplication", 0, 0, 0, 0) : 0;
    if (!r_is_objc_ptr(app)) return 0;
    const char *sel = "_applicationIconImageForBundleIdentifier:format:scale:";
    if (!r_responds_main(app, sel)) return 0;
    uint64_t key = mw_temp_nsstring(bundleID);
    if (!key) return 0;
    uint64_t format = 0;
    double scale = 2.0;
    uint64_t image = r_msg2_main_raw(app, sel,
                                     &key, sizeof(key),
                                     &format, sizeof(format),
                                     &scale, sizeof(scale),
                                     NULL, 0);
    r_release(key);
    if (!r_is_objc_ptr(image)) return 0;
    r_msg2_main(image, "retain", 0, 0, 0, 0);
    return image;
}

static uint64_t mw_card_label(const char *text, MWCGRect frame, double fontSize, bool bold, MWColor color)
{
    uint64_t label = mw_new_view_frame("UILabel", frame);
    if (!label) return 0;
    uint64_t ns = mw_temp_nsstring(text ? text : "");
    if (ns) {
        mw_set_object(label, "setText:", ns);
        r_release(ns);
    }
    uint64_t c = mw_new_color(color);
    if (c) {
        mw_set_object(label, "setTextColor:", c);
        mw_release(c);
    }
    mw_set_int(label, "setTextAlignment:", 1);
    uint64_t fontCls = r_class("UIFont");
    if (fontCls) {
        double size = fontSize;
        uint64_t font = r_msg2_main_raw(fontCls,
                                        bold ? "boldSystemFontOfSize:" : "systemFontOfSize:",
                                        &size, sizeof(size),
                                        NULL, 0, NULL, 0, NULL, 0);
        if (r_is_objc_ptr(font)) {
            mw_set_object(label, "setFont:", font);
            mw_release(font);
        }
    }
    return label;
}

// ---- Native split card injection ------------------------------------------
// MilkyWay's split panes are hosted in custom windows, so SpringBoard never
// knows they belong together. Build a real multi-item SBAppLayout (role 1 +
// role 2) and feed it into SBMainSwitcherControllerCoordinator's model. The
// native switcher then creates the card, live previews and grid placement; we
// only hide the two standalone cards and intercept the native card's tap to
// restore our windows.

static uint64_t mw_switcher_coordinator(void)
{
    uint64_t cls = r_class("SBMainSwitcherControllerCoordinator");
    if (!cls || !r_responds_main(cls, "sharedInstance")) return 0;
    return r_msg2_main(cls, "sharedInstance", 0, 0, 0, 0);
}

static bool mw_layout_contains_bundle(uint64_t layout, const char *bundle)
{
    if (!r_is_objc_ptr(layout) || !bundle || !bundle[0]) return false;
    if (!r_responds_main(layout, "allItems")) return false;
    uint64_t items = mw_msg_retained(layout, "allItems");
    if (!r_is_objc_ptr(items)) return false;
    int n = mw_collection_count(items);
    bool found = false;
    for (int i = 0; i < n && !found; i++) {
        uint64_t item = mw_array_object(items, i);
        if (!r_is_objc_ptr(item)) continue;
        uint64_t bid = mw_msg_object(item, "bundleIdentifier");
        char b[192] = {0};
        if (mw_read_string(bid, b, sizeof(b)) && strcmp(b, bundle) == 0)
            found = true;
    }
    mw_release(items);
    return found;
}

static bool mw_layout_is_split(uint64_t layout)
{
    if (!r_is_objc_ptr(layout)) return false;
    if (r_is_objc_ptr(g_splitInjectedLayout) && layout == g_splitInjectedLayout)
        return true;
    if (!g_splitActive || !g_splitBundleA[0] || !g_splitBundleB[0]) return false;
    return mw_layout_contains_bundle(layout, g_splitBundleA) &&
           mw_layout_contains_bundle(layout, g_splitBundleB);
}

static bool mw_display_item_matches_window(uint64_t item, MWWindow *win)
{
    if (!r_is_objc_ptr(item) || !win) return false;
    char uid[256] = {0};
    uint64_t uidObj = mw_msg_object(item, "uniqueIdentifier");
    if (!mw_read_string(uidObj, uid, sizeof(uid)) || !uid[0]) return false;
    if (win->sceneID[0] && strcmp(uid, win->sceneID) == 0) return true;
    if (!win->scene) return false;
    static const char *sels[] = { "identifier", "persistentIdentifier", NULL };
    for (int i = 0; sels[i]; i++) {
        if (!r_responds_main(win->scene, sels[i])) continue;
        char sid[256] = {0};
        uint64_t obj = mw_msg_object(win->scene, sels[i]);
        if (!mw_read_string(obj, sid, sizeof(sid)) || !sid[0]) continue;
        if (strcmp(uid, sid) == 0 || strstr(uid, sid) || strstr(sid, uid))
            return true;
    }
    return false;
}

static bool mw_window_scene_identifier(MWWindow *win, char *out, size_t cap)
{
    if (!out || cap == 0) return false;
    out[0] = '\0';
    if (!win) return false;
    if (win->sceneID[0]) {
        snprintf(out, cap, "%s", win->sceneID);
        return true;
    }
    if (!win->scene) return false;
    static const char *sels[] = { "persistentIdentifier", "identifier", NULL };
    for (int i = 0; sels[i]; i++) {
        if (!r_responds_main(win->scene, sels[i])) continue;
        char sid[256] = {0};
        uint64_t obj = mw_msg_object(win->scene, sels[i]);
        if (mw_read_string(obj, sid, sizeof(sid)) && sid[0]) {
            snprintf(out, cap, "%s", sid);
            return true;
        }
    }
    return false;
}

static uint64_t mw_native_item_for_bundle(const char *bundle, uint64_t *layoutOut)
{
    if (layoutOut) *layoutOut = 0;
    if (!bundle || !bundle[0]) return 0;
    uint64_t coord = mw_switcher_coordinator();
    if (!coord) return 0;
    uint64_t layouts = mw_msg_retained(coord, "recentAppLayouts");
    if (!r_is_objc_ptr(layouts)) return 0;
    uint64_t firstItem = 0, firstLayout = 0;
    uint64_t bestItem = 0, bestLayout = 0;
    int n = mw_collection_count(layouts);
    for (int i = 0; i < n && !bestItem; i++) {
        uint64_t layout = mw_array_object(layouts, i);
        if (!r_is_objc_ptr(layout) || layout == g_splitInjectedLayout) continue;
        uint64_t items = mw_msg_retained(layout, "allItems");
        if (!r_is_objc_ptr(items)) continue;
        int m = mw_collection_count(items);
        for (int j = 0; j < m; j++) {
            uint64_t item = mw_array_object(items, j);
            if (!r_is_objc_ptr(item)) continue;
            uint64_t bidObj = mw_msg_object(item, "bundleIdentifier");
            char bid[192] = {0};
            if (!mw_read_string(bidObj, bid, sizeof(bid)) || strcmp(bid, bundle) != 0)
                continue;
            if (!firstItem) {
                firstItem = mw_retain(item);
                firstLayout = mw_retain(layout);
            }
            if (mw_display_item_matches_window(item, mw_window_for_bundle(bundle))) {
                bestItem = mw_retain(item);
                bestLayout = mw_retain(layout);
                break;
            }
        }
        mw_release(items);
    }
    mw_release(layouts);
    if (bestItem) {
        mw_release(firstItem);
        mw_release(firstLayout);
        if (layoutOut) *layoutOut = bestLayout; else mw_release(bestLayout);
        return bestItem;
    }
    if (layoutOut) *layoutOut = firstLayout; else mw_release(firstLayout);
    return firstItem;
}

static uint64_t mw_make_display_item(const char *bundle, const char *sceneID)
{
    if (!bundle || !bundle[0]) return 0;
    uint64_t cls = r_class("SBDisplayItem");
    if (!cls) return 0;
    uint64_t bid = mw_temp_nsstring(bundle);
    uint64_t sid = mw_temp_nsstring(sceneID && sceneID[0] ? sceneID : bundle);
    uint64_t item = 0;
    if (r_responds_main(cls, "applicationDisplayItemWithBundleIdentifier:sceneIdentifier:")) {
        item = r_msg2_main(cls, "applicationDisplayItemWithBundleIdentifier:sceneIdentifier:",
                           bid, sid, 0, 0);
    }
    if (!r_is_objc_ptr(item) && r_responds_main(cls, "displayItemWithType:bundleIdentifier:uniqueIdentifier:")) {
        item = r_msg2_main(cls, "displayItemWithType:bundleIdentifier:uniqueIdentifier:",
                           0, bid, sid, 0);
    }
    if (r_is_objc_ptr(item)) mw_retain(item);
    if (bid) mw_release(bid);
    if (sid) mw_release(sid);
    return item;
}

static uint64_t mw_make_split_layout(void)
{
    uint64_t layoutA = 0, layoutB = 0;
    uint64_t itemA = mw_native_item_for_bundle(g_splitBundleA, &layoutA);
    uint64_t itemB = mw_native_item_for_bundle(g_splitBundleB, &layoutB);
    if (!r_is_objc_ptr(itemA)) {
        char sid[256] = {0};
        mw_window_scene_identifier(mw_window_for_bundle(g_splitBundleA), sid, sizeof(sid));
        itemA = mw_make_display_item(g_splitBundleA, sid);
    }
    if (!r_is_objc_ptr(itemB)) {
        char sid[256] = {0};
        mw_window_scene_identifier(mw_window_for_bundle(g_splitBundleB), sid, sizeof(sid));
        itemB = mw_make_display_item(g_splitBundleB, sid);
    }
    uint64_t layout = 0;
    if (r_is_objc_ptr(itemA) && r_is_objc_ptr(itemB)) {
        if (r_is_objc_ptr(layoutA) &&
            r_responds_main(layoutA, "appLayoutByInsertingItem:inLayoutRole:")) {
            uint64_t cand = r_msg2_main(layoutA, "appLayoutByInsertingItem:inLayoutRole:",
                                        itemB, 2, 0, 0);
            if (r_is_objc_ptr(cand) &&
                mw_layout_contains_bundle(cand, g_splitBundleA) &&
                mw_layout_contains_bundle(cand, g_splitBundleB)) {
                layout = mw_retain(cand);
            }
        }
        if (!layout) {
            uint64_t dictCls = r_class("NSMutableDictionary");
            uint64_t dict = dictCls
                ? r_msg2_main(r_msg2_main(dictCls, "alloc", 0, 0, 0, 0), "init", 0, 0, 0, 0)
                : 0;
            uint64_t numCls = r_class("NSNumber");
            if (r_is_objc_ptr(dict) && numCls) {
                uint64_t one = r_msg2_main(r_msg2_main(numCls, "alloc", 0, 0, 0, 0), "initWithInteger:", 1, 0, 0, 0);
                uint64_t two = r_msg2_main(r_msg2_main(numCls, "alloc", 0, 0, 0, 0), "initWithInteger:", 2, 0, 0, 0);
                if (r_is_objc_ptr(one)) r_msg2_main(dict, "setObject:forKey:", itemA, one, 0, 0);
                if (r_is_objc_ptr(two)) r_msg2_main(dict, "setObject:forKey:", itemB, two, 0, 0);
                if (one) mw_release(one);
                if (two) mw_release(two);

                uint64_t cls = r_class("SBAppLayout");
                if (cls) {
                    uint64_t alloc = r_msg2_main(cls, "alloc", 0, 0, 0, 0);
                    if (alloc) {
                        uint64_t obj = r_msg2_main(alloc,
                            "initWithItemsForLayoutRoles:environment:hidden:preferredDisplayOrdinal:",
                            dict, 1, 0, 0);
                        if (r_is_objc_ptr(obj)) layout = obj;
                    }
                    if (!layout) {
                        alloc = r_msg2_main(cls, "alloc", 0, 0, 0, 0);
                        if (alloc) {
                            uint64_t obj = r_msg2_main(alloc,
                                "initWithItemsForLayoutRoles:environment:preferredDisplayOrdinal:",
                                dict, 1, 0, 0);
                            if (r_is_objc_ptr(obj)) layout = obj;
                        }
                    }
                }
            }
            if (r_is_objc_ptr(dict)) mw_release(dict);
        }
    }
    if (itemA) mw_release(itemA);
    if (itemB) mw_release(itemB);
    if (layoutA) mw_release(layoutA);
    if (layoutB) mw_release(layoutB);
    if (r_is_objc_ptr(layout)) {
        mw_log("native split layout created %s + %s type=%lld split=%d",
               g_splitBundleA, g_splitBundleB,
               (long long)mw_msg_u64(layout, "type"),
               mw_msg_bool(layout, "isSplitConfiguration") ? 1 : 0);
    }
    return layout;
}

static bool mw_split_layout_in_model(void)
{
    if (!r_is_objc_ptr(g_splitInjectedLayout)) return false;
    uint64_t coord = mw_switcher_coordinator();
    if (!coord) return false;
    uint64_t layouts = mw_msg_retained(coord, "recentAppLayouts");
    if (!r_is_objc_ptr(layouts)) return false;
    bool found = false;
    int n = mw_collection_count(layouts);
    for (int i = 0; i < n; i++) {
        uint64_t layout = mw_array_object(layouts, i);
        if (!r_is_objc_ptr(layout)) continue;
        if (layout == g_splitInjectedLayout) { found = true; break; }
        if (r_responds_main(layout, "isEqual:") &&
            (r_msg2_main(layout, "isEqual:", g_splitInjectedLayout, 0, 0, 0) & 0xff)) {
            found = true;
            break;
        }
    }
    mw_release(layouts);
    return found;
}

static void mw_remove_injected_split_layout(void)
{
    if (!r_is_objc_ptr(g_splitInjectedLayout)) {
        g_splitLayoutKey[0] = '\0';
        g_splitInjectAttempts = 0;
        return;
    }
    uint64_t coord = mw_switcher_coordinator();
    if (coord) {
        uint64_t model = 0;
        if (r_responds_main(coord, "_recentAppLayoutsController"))
            model = r_msg2_main(coord, "_recentAppLayoutsController", 0, 0, 0, 0);
        if (r_is_objc_ptr(model) && r_responds_main(model, "remove:"))
            r_msg2_main(model, "remove:", g_splitInjectedLayout, 0, 0, 0);
        if (r_responds_main(coord, "_notifySwitcherControllersAppLayoutsDidChange"))
            r_msg2_main(coord, "_notifySwitcherControllersAppLayoutsDidChange", 0, 0, 0, 0);
    }
    mw_release(g_splitInjectedLayout);
    g_splitInjectedLayout = 0;
    g_splitLayoutKey[0] = '\0';
    g_splitInjectAttempts = 0;
    mw_log("removed injected split layout");
}

static void mw_restore_split_hidden_cards(void)
{
    for (int i = 0; i < g_splitHiddenCardCount; i++) {
        uint64_t card = g_splitHiddenCards[i];
        if (r_is_objc_ptr(card)) {
            mw_set_bool(card, "setHidden:", false);
            mw_release(card);
        }
        g_splitHiddenCards[i] = 0;
    }
    g_splitHiddenCardCount = 0;
}

static bool mw_split_hidden_card_seen(uint64_t view)
{
    for (int i = 0; i < g_splitHiddenCardCount; i++) {
        if (g_splitHiddenCards[i] == view) return true;
    }
    return false;
}

static void mw_split_hide_card_view(uint64_t view)
{
    if (!r_is_objc_ptr(view) || mw_split_hidden_card_seen(view)) return;
    if (g_splitHiddenCardCount < 8) {
        mw_retain(view);
        g_splitHiddenCards[g_splitHiddenCardCount++] = view;
    }
    mw_set_bool(view, "setHidden:", true);
}

static void mw_split_clear_touch_overlay(void)
{
    if (r_is_objc_ptr(g_splitCardView)) {
        r_msg2_main(g_splitCardView, "removeFromSuperview", 0, 0, 0, 0);
        mw_release(g_splitCardView);
    }
    if (r_is_objc_ptr(g_splitCardTap)) mw_release(g_splitCardTap);
    if (r_is_objc_ptr(g_splitNativeCard)) mw_release(g_splitNativeCard);
    g_splitCardView = 0;
    g_splitCardTap = 0;
    g_splitNativeCard = 0;
    g_splitCardWindow = 0;
    g_splitCardOwnWindow = false;
}

static void mw_switcher_clear_split_card(void)
{
    mw_split_clear_touch_overlay();
    mw_restore_split_hidden_cards();
}

static void mw_split_attach_touch_overlay(uint64_t card)
{
    if (!r_is_objc_ptr(card)) return;
    if (g_splitNativeCard == card && r_is_objc_ptr(g_splitCardView)) {
        uint64_t parent = mw_msg_object(g_splitCardView, "superview");
        if (parent == card) {
            r_msg2_main(card, "bringSubviewToFront:", g_splitCardView, 0, 0, 0);
            return;
        }
    }
    mw_split_clear_touch_overlay();
    g_splitNativeCard = mw_retain(card);
    MWCGRect bounds = {0, 0, 100, 100};
    if (!mw_get_rect(card, "bounds", &bounds) || bounds.w < 1 || bounds.h < 1)
        bounds = (MWCGRect){0, 0, 100, 100};
    uint64_t overlay = mw_new_view_frame("UIView", bounds);
    if (!overlay) return;
    uint64_t clear = mw_new_color((MWColor){0, 0, 0, 0});
    if (clear) {
        mw_set_object(overlay, "setBackgroundColor:", clear);
        mw_release(clear);
    }
    mw_set_bool(overlay, "setUserInteractionEnabled:", true);
    mw_set_int(overlay, "setAutoresizingMask:", 18);
    uint64_t tapCls = r_class("UITapGestureRecognizer");
    uint64_t action = r_sel("setNeedsLayout");
    if (tapCls && action) {
        uint64_t alloc = r_msg2_main(tapCls, "alloc", 0, 0, 0, 0);
        uint64_t tap = alloc ? r_msg2_main(alloc, "initWithTarget:action:", overlay, action, 0, 0) : 0;
        if (r_is_objc_ptr(tap)) {
            mw_set_bool(tap, "setCancelsTouchesInView:", true);
            mw_set_bool(tap, "setDelaysTouchesEnded:", false);
            if (r_responds_main(overlay, "addGestureRecognizer:"))
                r_msg2_main(overlay, "addGestureRecognizer:", tap, 0, 0, 0);
            g_splitCardTap = tap;
        }
    }
    r_msg2_main(card, "addSubview:", overlay, 0, 0, 0);
    r_msg2_main(card, "bringSubviewToFront:", overlay, 0, 0, 0);
    g_splitCardView = overlay;
    mw_log("attached split card touch target");
}

static void mw_ensure_split_layout(void)
{
    char key[1024];
    snprintf(key, sizeof(key), "%s|%s|%s|%s",
             g_splitBundleA, g_splitSceneA, g_splitBundleB, g_splitSceneB);
    if (g_splitInjectedLayout && strcmp(key, g_splitLayoutKey) != 0) {
        mw_switcher_clear_split_card();
        mw_remove_injected_split_layout();
    }
    if (r_is_objc_ptr(g_splitInjectedLayout) && mw_split_layout_in_model()) return;
    if (r_is_objc_ptr(g_splitInjectedLayout) && g_splitInjectAttempts >= 5) return;
    if (r_is_objc_ptr(g_splitInjectedLayout)) {
        mw_release(g_splitInjectedLayout);
        g_splitInjectedLayout = 0;
    }
    uint64_t layout = mw_make_split_layout();
    if (!r_is_objc_ptr(layout)) {
        g_splitInjectAttempts++;
        return;
    }
    g_splitInjectedLayout = layout;
    snprintf(g_splitLayoutKey, sizeof(g_splitLayoutKey), "%s", key);
    g_splitInjectAttempts++;
    uint64_t coord = mw_switcher_coordinator();
    if (coord && r_responds_main(coord, "_addAppLayoutToFront:")) {
        r_msg2_main(coord, "_addAppLayoutToFront:", layout, 0, 0, 0);
        if (r_responds_main(coord, "_notifySwitcherControllersAppLayoutsDidChange"))
            r_msg2_main(coord, "_notifySwitcherControllersAppLayoutsDidChange", 0, 0, 0, 0);
        mw_log("injected split layout into switcher model (%s + %s)",
               g_splitBundleA, g_splitBundleB);
    } else {
        mw_log("switcher coordinator/model unavailable for split layout");
    }
}

static void mw_tick_split_injection(double now)
{
    if (!g_splitActive) {
        if (r_is_objc_ptr(g_splitInjectedLayout) || r_is_objc_ptr(g_splitCardView) ||
            g_splitHiddenCardCount > 0) {
            mw_switcher_clear_split_card();
            mw_remove_injected_split_layout();
        }
        return;
    }
    if (now - g_lastSplitInjectAttempt < 0.5) return;
    g_lastSplitInjectAttempt = now;
    mw_ensure_split_layout();
}

static uint64_t mw_switcher_card_layout(uint64_t view)
{
    if (!r_is_objc_ptr(view)) return 0;
    if (r_responds_main(view, "appLayout")) {
        uint64_t layout = mw_msg_object(view, "appLayout");
        if (r_is_objc_ptr(layout)) return layout;
    }
    bool cardClass = mw_class_name_contains(view, "SwitcherItemContainer") ||
                     mw_class_name_contains(view, "SwitcherItem") ||
                     mw_class_name_contains(view, "SwitcherSnapshot") ||
                     mw_class_name_contains(view, "AppSwitcherCard") ||
                     mw_class_name_contains(view, "WindowedApp");
    if (cardClass) {
        uint64_t layout = mw_app_layout_from_view(view);
        if (r_is_objc_ptr(layout)) return layout;
    }
    return 0;
}

static void mw_switcher_show_split_card(uint64_t switcherView)
{
    if (!r_is_objc_ptr(switcherView)) return;
    uint64_t root = 0;
    uint64_t win = mw_msg_object(switcherView, "window");
    if (r_is_objc_ptr(win) && !mw_is_our_window(win)) root = win;
    if (!root) root = switcherView;
    enum { QMAX = 512 };
    uint64_t q[QMAX] = {0};
    uint8_t depth[QMAX] = {0};
    int head = 0, tail = 0;
    uint64_t subs = mw_msg_retained(root, "subviews");
    if (!r_is_objc_ptr(subs)) return;
    int n = mw_collection_count(subs);
    if (n > 128) n = 128;
    for (int i = 0; i < n && tail < QMAX; i++) {
        uint64_t v = mw_array_object(subs, i);
        if (r_is_objc_ptr(v)) q[tail++] = v;
    }
    mw_release(subs);
    while (head < tail) {
        uint64_t v = q[head];
        uint8_t d = depth[head];
        head++;
        if (!r_is_objc_ptr(v) || mw_msg_bool(v, "isHidden")) continue;
        uint64_t layout = mw_switcher_card_layout(v);
        if (r_is_objc_ptr(layout)) {
            if (mw_layout_is_split(layout)) {
                mw_split_attach_touch_overlay(v);
            } else {
                char bundle[192] = {0};
                if (mw_layout_bundle_and_scene(layout, bundle, sizeof(bundle),
                                               NULL, 0) &&
                    (strcmp(bundle, g_splitBundleA) == 0 ||
                     strcmp(bundle, g_splitBundleB) == 0)) {
                    mw_split_hide_card_view(v);
                }
            }
            continue;
        }
        if (d >= 8) continue;
        uint64_t cs = mw_msg_retained(v, "subviews");
        if (!r_is_objc_ptr(cs)) continue;
        int cn = mw_collection_count(cs);
        if (cn > 96) cn = 96;
        for (int i = 0; i < cn && tail < QMAX; i++) {
            uint64_t c = mw_array_object(cs, i);
            if (r_is_objc_ptr(c)) {
                q[tail] = c;
                depth[tail] = (uint8_t)(d + 1);
                tail++;
            }
        }
        mw_release(cs);
    }
}

static void mw_set_all_windows_hidden_for_switcher(bool hidden)
{
    for (int i = 0; i < MW_MAX_WINDOWS; i++) {
        if (!g_windows[i].used || !g_windows[i].window) continue;
        // Use alpha instead of -setHidden: hiding a hosted scene window can
        // tear down its layer host views, leaving the restored window blank
        // or transparent. Alpha 0 also removes the window from hit-testing.
        mw_set_double(g_windows[i].window, "setAlpha:", hidden ? 0.0 : 1.0);
        if (!hidden) {
            mw_set_bool(g_windows[i].window, "setHidden:", g_windowsHidden);
            if (!g_windowsHidden) {
                mw_layout_window_geometry(&g_windows[i]);
                mw_update_layers(&g_windows[i], true);
            }
        }
    }
}

static void mw_frontmost_bundle(char *out, size_t cap)
{
    if (!out || cap == 0) return;
    out[0] = '\0';
    uint64_t appCls = r_class("UIApplication");
    uint64_t app = appCls ? r_msg2_main(appCls, "sharedApplication", 0, 0, 0, 0) : 0;
    if (!r_is_objc_ptr(app) || !r_responds_main(app, "_accessibilityFrontMostApplication")) return;
    uint64_t front = mw_msg_object(app, "_accessibilityFrontMostApplication");
    if (!r_is_objc_ptr(front)) return;
    uint64_t bid = mw_msg_object(front, "bundleIdentifier");
    mw_read_string(bid, out, cap);
}

static void mw_switcher_restore_split_windows(void)
{
    mw_set_all_windows_hidden_for_switcher(false);
    g_switcherHidWindows = false;
    g_switcherRestorePending = false;
    g_splitBackgrounded = false;
}

static bool mw_bundle_from_view(uint64_t view, char *out, size_t cap)
{
    if (!out || cap == 0) return false;
    out[0] = '\0';
    uint64_t cur = mw_retain(view);
    for (int depth = 0; depth < 24 && r_is_objc_ptr(cur); depth++) {
        static const char *sels[] = {
            "applicationBundleIdentifier",
            "applicationBundleIdentifierForShortcuts", NULL
        };
        for (int i = 0; sels[i]; i++) {
            if (!r_responds_main(cur, sels[i])) continue;
            uint64_t ns = mw_msg_object(cur, sels[i]);
            if (mw_read_string(ns, out, cap) && out[0]) {
                mw_release(cur);
                return true;
            }
            out[0] = '\0';
        }
        if (r_responds_main(cur, "accessibilityIdentifier")) {
            char ident[192] = {0};
            uint64_t ns = mw_msg_object(cur, "accessibilityIdentifier");
            if (mw_read_string(ns, ident, sizeof(ident)) && ident[0] &&
                strchr(ident, '.') && !strchr(ident, ' ')) {
                snprintf(out, cap, "%s", ident);
                mw_release(cur);
                return true;
            }
        }
        uint64_t next = mw_msg_retained(cur, "superview");
        mw_release(cur);
        if (!next || next == cur) { if (next) mw_release(next); break; }
        cur = next;
    }
    if (r_is_objc_ptr(cur)) mw_release(cur);
    return false;
}

static void mw_split_pick_cleanup(void)
{
    if (r_is_objc_ptr(g_splitPickOverlay)) {
        r_msg2_main(g_splitPickOverlay, "removeFromSuperview", 0, 0, 0, 0);
        mw_release(g_splitPickOverlay);
    }
    if (r_is_objc_ptr(g_splitPickGesture)) mw_release(g_splitPickGesture);
    if (r_is_objc_ptr(g_splitPickPan)) mw_release(g_splitPickPan);
    if (r_is_objc_ptr(g_splitPickScrollView)) mw_release(g_splitPickScrollView);
    g_splitPickOverlay = 0;
    g_splitPickGesture = 0;
    g_splitPickPan = 0;
    g_splitPickScrollView = 0;
    g_splitPickPanStartX = 0;
    g_splitPickPanActive = false;
    g_splitPickActive = false;
    g_splitPickDeadline = 0;
    g_splitPickSource[0] = '\0';
    g_splitPickScene[0] = '\0';
}

static uint64_t mw_home_scroll_view(void)
{
    uint64_t ctrlCls = r_class("SBIconController");
    uint64_t ctrl = ctrlCls ? r_msg2_main(ctrlCls, "sharedInstance", 0, 0, 0, 0) : 0;
    if (!r_is_objc_ptr(ctrl)) return 0;
    uint64_t mgr = mw_msg_object(ctrl, "iconManager");
    uint64_t rootFC = r_is_objc_ptr(mgr) ? mw_msg_object(mgr, "rootFolderController") : 0;
    if (!r_is_objc_ptr(rootFC)) rootFC = r_is_objc_ptr(mgr) ? mw_msg_object(mgr, "_rootFolderController") : 0;
    if (!r_is_objc_ptr(rootFC)) return 0;
    uint64_t folder = mw_msg_object(rootFC, "folderView");
    if (!r_is_objc_ptr(folder)) folder = mw_msg_object(rootFC, "rootFolderView");
    if (!r_is_objc_ptr(folder)) return 0;
    uint64_t scroll = mw_msg_object(folder, "scrollView");
    return r_is_objc_ptr(scroll) ? mw_retain(scroll) : 0;
}

static bool mw_split_pick_start(const char *bundleID, const char *sceneID)
{
    if (!bundleID || !bundleID[0]) return false;
    mw_split_pick_cleanup();
    uint64_t root = mw_screen_reference_view();
    if (!r_is_objc_ptr(root)) {
        mw_log("split pick: home screen root unavailable");
        return false;
    }
    MWCGRect bounds = {0, 0, 756, 1158};
    if (!mw_get_rect(root, "bounds", &bounds) || bounds.w < 10 || bounds.h < 10) {
        bounds = mw_screen_rect();
        bounds.x = 0; bounds.y = 0;
    }
    uint64_t overlay = mw_new_view_frame("UIView", (MWCGRect){0, 0, bounds.w, bounds.h});
    if (!overlay) { mw_release(root); return false; }
    uint64_t dim = mw_new_color((MWColor){0.0, 0.0, 0.0, 0.08});
    if (dim) { mw_set_object(overlay, "setBackgroundColor:", dim); mw_release(dim); }
    mw_set_bool(overlay, "setUserInteractionEnabled:", true);

    char display[256] = {0};
    mw_app_display_name(bundleID, display, sizeof(display));
    char text[384];
    snprintf(text, sizeof(text), "Tap an app to split with %s", display);
    double bannerW = fmin(bounds.w - 48.0, 560.0);
    double bannerH = 52.0;
    double bannerX = (bounds.w - bannerW) / 2.0;
    double bannerY = 88.0;
    uint64_t banner = mw_new_view_frame("UIView", (MWCGRect){bannerX, bannerY, bannerW, bannerH});
    if (banner) {
        uint64_t bg = mw_new_color((MWColor){0.08, 0.085, 0.11, 0.92});
        if (bg) { mw_set_object(banner, "setBackgroundColor:", bg); mw_release(bg); }
        mw_set_bool(banner, "setClipsToBounds:", true);
        mw_set_bool(banner, "setUserInteractionEnabled:", false);
        uint64_t blayer = mw_msg_object(banner, "layer");
        if (blayer) mw_set_double(blayer, "setCornerRadius:", bannerH / 2.0);
        uint64_t label = mw_card_label(text,
                                       (MWCGRect){14, 0, bannerW - 28, bannerH},
                                       16.0, true, (MWColor){1.0, 1.0, 1.0, 0.95});
        if (label) {
            r_msg2_main(banner, "addSubview:", label, 0, 0, 0);
            mw_release(label);
        }
        r_msg2_main(overlay, "addSubview:", banner, 0, 0, 0);
        mw_release(banner);
    }

    uint64_t tapCls = r_class("UITapGestureRecognizer");
    uint64_t action = r_sel("setNeedsLayout");
    uint64_t tap = 0;
    if (tapCls && action) {
        uint64_t alloc = r_msg2_main(tapCls, "alloc", 0, 0, 0, 0);
        tap = alloc ? r_msg2_main(alloc, "initWithTarget:action:", overlay, action, 0, 0) : 0;
        if (r_is_objc_ptr(tap)) {
            mw_set_bool(tap, "setCancelsTouchesInView:", true);
            mw_set_bool(tap, "setDelaysTouchesBegan:", false);
            mw_set_bool(tap, "setDelaysTouchesEnded:", false);
            r_msg2_main(overlay, "addGestureRecognizer:", tap, 0, 0, 0);
        }
    }
    if (!r_is_objc_ptr(tap)) {
        mw_release(overlay);
        mw_release(root);
        return false;
    }
    uint64_t panCls = r_class("UIPanGestureRecognizer");
    uint64_t pan = 0;
    if (panCls && action) {
        uint64_t alloc = r_msg2_main(panCls, "alloc", 0, 0, 0, 0);
        pan = alloc ? r_msg2_main(alloc, "initWithTarget:action:", overlay, action, 0, 0) : 0;
        if (r_is_objc_ptr(pan)) {
            mw_set_bool(pan, "setCancelsTouchesInView:", false);
            mw_set_bool(pan, "setDelaysTouchesBegan:", false);
            r_msg2_main(overlay, "addGestureRecognizer:", pan, 0, 0, 0);
            if (r_responds_main(tap, "requireGestureRecognizerToFail:"))
                r_msg2_main(tap, "requireGestureRecognizerToFail:", pan, 0, 0, 0);
        }
    }
    r_msg2_main(root, "addSubview:", overlay, 0, 0, 0);
    mw_release(root);
    g_splitPickOverlay = overlay;
    g_splitPickGesture = tap;
    g_splitPickPan = pan;
    g_splitPickScrollView = mw_home_scroll_view();
    g_splitPickPanActive = false;
    g_splitPickActive = true;
    g_splitPickDeadline = mw_now() + 12.0;
    snprintf(g_splitPickSource, sizeof(g_splitPickSource), "%s", bundleID);
    if (sceneID && sceneID[0])
        snprintf(g_splitPickScene, sizeof(g_splitPickScene), "%s", sceneID);
    return true;
}

static bool mw_home_bundle_at_point(uint64_t root, MWCGPoint pt, char *out, size_t cap)
{
    if (!out || cap == 0) return false;
    out[0] = '\0';
    if (!r_is_objc_ptr(root)) return false;
    uint64_t iconCls = r_class("SBIconView");
    if (!r_is_objc_ptr(iconCls)) return false;
    enum { QMAX = 512 };
    uint64_t q[QMAX] = {0};
    int head = 0, tail = 0;
    uint64_t subs = mw_msg_retained(root, "subviews");
    if (!r_is_objc_ptr(subs)) return false;
    int n = mw_collection_count(subs);
    if (n > 128) n = 128;
    for (int i = 0; i < n && tail < QMAX; i++) {
        uint64_t v = mw_array_object(subs, i);
        if (r_is_objc_ptr(v)) q[tail++] = v;
    }
    mw_release(subs);
    while (head < tail) {
        uint64_t v = q[head++];
        if (!r_is_objc_ptr(v)) continue;
        bool isIcon = (r_msg2_main(v, "isKindOfClass:", iconCls, 0, 0, 0) & 0xff) != 0;
        if (isIcon) {
            MWCGRect bounds;
            MWCGRect rect;
            if (mw_get_rect(v, "bounds", &bounds) && bounds.w > 2 && bounds.h > 2 &&
                mw_switcher_convert_rect(v, bounds, root, &rect) &&
                pt.x >= rect.x - 4.0 && pt.x <= rect.x + rect.w + 4.0 &&
                pt.y >= rect.y - 4.0 && pt.y <= rect.y + rect.h + 4.0) {
                if (mw_bundle_from_view(v, out, cap) && out[0]) return true;
            }
            continue;
        }
        uint64_t childSubs = mw_msg_retained(v, "subviews");
        if (!r_is_objc_ptr(childSubs)) continue;
        int cn = mw_collection_count(childSubs);
        if (cn > 64) cn = 64;
        for (int i = 0; i < cn && tail < QMAX; i++) {
            uint64_t child = mw_array_object(childSubs, i);
            if (r_is_objc_ptr(child)) q[tail++] = child;
        }
        mw_release(childSubs);
    }
    return false;
}

static void mw_tick_split_pick(double now)
{
    if (!g_splitPickActive) return;
    if (now >= g_splitPickDeadline || !r_is_objc_ptr(g_splitPickOverlay) ||
        !r_is_objc_ptr(g_splitPickGesture)) {
        mw_split_pick_cleanup();
        return;
    }
    if (r_is_objc_ptr(g_splitPickPan) && r_is_objc_ptr(g_splitPickScrollView)) {
        int64_t ps = (int64_t)r_msg2_main(g_splitPickPan, "state", 0, 0, 0, 0);
        MWCGPoint offset = {0, 0}, trans = {0, 0};
        if (ps == 1) {
            if (mw_get_point(g_splitPickScrollView, "contentOffset", 0, &offset)) {
                g_splitPickPanStartX = offset.x;
                g_splitPickPanActive = true;
            }
        } else if (ps == 2 && g_splitPickPanActive) {
            if (mw_get_point(g_splitPickPan, "translationInView:", g_splitPickOverlay, &trans) &&
                mw_get_point(g_splitPickScrollView, "contentOffset", 0, &offset)) {
                MWCGRect bounds;
                MWCGPoint contentSize = {0, 0};
                mw_get_rect(g_splitPickScrollView, "bounds", &bounds);
                mw_get_point(g_splitPickScrollView, "contentSize", 0, &contentSize);
                double maxX = fmax(0.0, contentSize.x - bounds.w);
                double x = g_splitPickPanStartX - trans.x;
                if (x < 0.0) x = 0.0;
                if (x > maxX) x = maxX;
                if (mw_get_point(g_splitPickScrollView, "contentOffset", 0, &offset))
                    mw_set_point(g_splitPickScrollView, "setContentOffset:", (MWCGPoint){x, offset.y});
            }
        } else if ((ps == 3 || ps == 4 || ps == 5) && g_splitPickPanActive) {
            g_splitPickPanActive = false;
            if (mw_get_point(g_splitPickPan, "translationInView:", g_splitPickOverlay, &trans) &&
                mw_get_point(g_splitPickScrollView, "contentOffset", 0, &offset)) {
                MWCGRect bounds;
                MWCGPoint contentSize = {0, 0};
                mw_get_rect(g_splitPickScrollView, "bounds", &bounds);
                mw_get_point(g_splitPickScrollView, "contentSize", 0, &contentSize);
                if (bounds.w > 1.0 && contentSize.x > bounds.w) {
                    double maxX = fmax(0.0, contentSize.x - bounds.w);
                    double x = g_splitPickPanStartX - trans.x;
                    if (x < 0.0) x = 0.0;
                    if (x > maxX) x = maxX;
                    double page = round(x / bounds.w);
                    double target = page * bounds.w;
                    if (target < 0.0) target = 0.0;
                    if (target > maxX) target = maxX;
                    MWCGPoint targetOffset = {target, offset.y};
                    uint8_t animated = 1;
                    if (r_responds_main(g_splitPickScrollView, "setContentOffset:animated:")) {
                        r_msg2_main_raw(g_splitPickScrollView, "setContentOffset:animated:",
                                        &targetOffset, sizeof(targetOffset),
                                        &animated, sizeof(animated),
                                        NULL, 0, NULL, 0);
                    } else {
                        mw_set_point(g_splitPickScrollView, "setContentOffset:", targetOffset);
                    }
                }
            }
        }
    }
    int64_t state = (int64_t)r_msg2_main(g_splitPickGesture, "state", 0, 0, 0, 0);
    if (state != 3) return;
    MWCGPoint pt = {0, 0};
    if (!mw_get_point(g_splitPickGesture, "locationInView:", g_splitPickOverlay, &pt)) {
        mw_split_pick_cleanup();
        return;
    }
    uint64_t root = mw_msg_object(g_splitPickOverlay, "superview");
    if (!r_is_objc_ptr(root)) { mw_split_pick_cleanup(); return; }
    mw_set_bool(g_splitPickOverlay, "setHidden:", true);
    uint64_t event = 0;
    uint64_t hit = 0;
    if (r_responds_main(root, "hitTest:withEvent:")) {
        hit = r_msg2_main_raw(root, "hitTest:withEvent:",
                              &pt, sizeof(pt), &event, sizeof(event),
                              NULL, 0, NULL, 0);
    }
    char target[192] = {0};
    bool found = r_is_objc_ptr(hit) &&
        mw_bundle_from_view(hit, target, sizeof(target)) && target[0] != '\0';
    if (!found) {
        // Gravity hides the real SBIconViews and shows snapshots, so walk the
        // home hierarchy for the icon underneath the touch.
        found = mw_home_bundle_at_point(root, pt, target, sizeof(target)) &&
                target[0] != '\0';
    }
    mw_set_bool(g_splitPickOverlay, "setHidden:", false);
    if (!found || strcmp(target, g_splitPickSource) == 0) {
        mw_log("split pick cancelled");
        mw_split_pick_cleanup();
        return;
    }
    char source[192], scene[256];
    snprintf(source, sizeof(source), "%s", g_splitPickSource);
    snprintf(scene, sizeof(scene), "%s", g_splitPickScene);
    mw_split_pick_cleanup();
    mw_switcher_open_split(source, scene, target, NULL);
}

static uint64_t mw_acquire_assertion(int pid)
{
    if (pid <= 0) return 0;
    uint64_t targetCls = r_class("RBSTarget");
    uint64_t attrCls = r_class("RBSLegacyAttribute");
    uint64_t assertionCls = r_class("RBSAssertion");
    uint64_t nsArrayCls = r_class("NSArray");
    if (!targetCls || !attrCls || !assertionCls || !nsArrayCls) return 0;
    if (!r_responds_main(targetCls, "targetWithPid:") ||
        !r_responds_main(attrCls, "attributeWithReason:flags:") ||
        !r_responds_main(nsArrayCls, "arrayWithObject:")) return 0;

    uint64_t target = r_msg2_main(targetCls, "targetWithPid:",
                                  (uint64_t)(int64_t)pid, 0, 0, 0);
    // prevent task suspend, prevent throttle-down, foreground resource
    // priority, prevent UI throttle-down (43).
    uint64_t attr = r_msg2_main(attrCls, "attributeWithReason:flags:",
                                7, 43, 0, 0);
    uint64_t attrs = r_msg2_main(nsArrayCls, "arrayWithObject:", attr, 0, 0, 0);
    if (!target || !attr || !attrs) return 0;

    uint64_t alloc = r_msg2_main(assertionCls, "alloc", 0, 0, 0, 0);
    if (!alloc) return 0;
    uint64_t explanation = mw_temp_nsstring("MilkyWayReborn keeping app alive");
    if (!explanation) { mw_release(alloc); return 0; }
    uint64_t assertion = r_msg2_main(alloc, "initWithExplanation:target:attributes:",
                                     explanation, target, attrs, 0);
    r_release(explanation);
    if (!assertion) return 0;
    if (!r_responds_main(assertion, "acquireWithError:")) {
        mw_release(assertion);
        return 0;
    }
    bool acquired = (r_msg2_main(assertion, "acquireWithError:", 0, 0, 0, 0) & 0xff) != 0;
    if (!acquired) {
        mw_release(assertion);
        return 0;
    }
    return assertion;
}

static void mw_resume_app_pid(int pid)
{
    if (pid <= 0) return;
    r_dlsym_call(R_TIMEOUT, "kill", (uint64_t)pid, (uint64_t)SIGCONT,
                 0, 0, 0, 0, 0, 0);
}

static uint64_t mw_make_gesture(const char *className, uint64_t target, uint64_t action,
                                uint64_t view, double minPress)
{
    uint64_t cls = r_class(className);
    if (!cls || !r_is_objc_ptr(view)) return 0;
    uint64_t alloc = r_msg2_main(cls, "alloc", 0, 0, 0, 0);
    if (!alloc) return 0;
    uint64_t gesture = r_msg2_main(alloc, "initWithTarget:action:",
                                   target, action, 0, 0);
    if (!gesture) return 0;
    if (minPress >= 0 && r_responds_main(gesture, "setMinimumPressDuration:"))
        mw_set_double(gesture, "setMinimumPressDuration:", minPress);
    if (r_responds_main(view, "addGestureRecognizer:"))
        r_msg2_main(view, "addGestureRecognizer:", gesture, 0, 0, 0);
    return gesture; // +1 from alloc/init
}

static void mw_remove_gesture(uint64_t view, uint64_t gesture)
{
    if (!r_is_objc_ptr(view) || !r_is_objc_ptr(gesture)) return;
    if (r_responds_main(view, "removeGestureRecognizer:"))
        r_msg2_main(view, "removeGestureRecognizer:", gesture, 0, 0, 0);
}

static void mw_layout_window_geometry(MWWindow *win)
{
    if (!win || !win->used) return;
    bool splitPane = win->placement == MWWindowModeSplitTop ||
                     win->placement == MWWindowModeSplitBottom ||
                     win->placement == MWWindowModeSplitLeft ||
                     win->placement == MWWindowModeSplitRight;
    double titleH = splitPane ? 0.0 : (win->titleH > 0 ? win->titleH : 24);
    if (win->w < 60) win->w = 60;
    if (win->h < (splitPane ? 40.0 : titleH)) win->h = splitPane ? 40.0 : titleH;

    mw_set_rect(win->window, "setFrame:", (MWCGRect){win->x, win->y, win->w, win->h});
    if (win->windowPan) mw_set_bool(win->windowPan, "setEnabled:", !splitPane);
    if (win->titleBar) {
        mw_set_bool(win->titleBar, "setHidden:", splitPane);
        mw_set_rect(win->titleBar, "setFrame:", (MWCGRect){0, 0, win->w, titleH});
    }
    bool showMain = win->open;
    mw_set_bool(win->mainView, "setHidden:", !showMain);
    double mainW = win->w;
    double mainH = win->h - titleH;
    if (mainH < 0) mainH = 0;
    mw_set_rect(win->mainView, "setFrame:", (MWCGRect){0, titleH, mainW, mainH});

    // Native-style expanding liquid-glass window control pill.
    bool expanded = win->controlsExpanded;
    double pillW = expanded ? 96.0 : 52.0;
    double pillH = expanded ? 24.0 : 22.0;
    double pillX = 8.0;
    double pillY = fmax(0.0, (titleH - pillH) / 2.0);
    if (win->pillDismissButton)
        mw_set_rect(win->pillDismissButton, "setFrame:", (MWCGRect){0, 0, win->w, titleH});
    if (win->controlsPill) {
        mw_set_rect(win->controlsPill, "setFrame:", (MWCGRect){pillX, pillY, pillW, pillH});
        uint64_t pillLayer = mw_msg_object(win->controlsPill, "layer");
        if (pillLayer) {
            mw_set_double(pillLayer, "setCornerRadius:", pillH / 2.0);
            mw_set_bool(pillLayer, "setMasksToBounds:", true);
        }
    }
    double dot = expanded ? 18.0 : 10.0;
    double dotY = (pillH - dot) / 2.0;
    double dotX[4] = {0};
    if (expanded) {
        dotX[0] = 4.0; dotX[1] = 28.0; dotX[2] = 52.0; dotX[3] = 76.0;
    } else {
        dotX[0] = 8.0; dotX[1] = 21.0; dotX[2] = 34.0; dotX[3] = 34.0;
    }
    uint64_t controls[4] = { win->closeView, win->minView, win->maxView, win->rotateView };
    uint64_t glyphs[4] = { win->closeGlyph, win->minGlyph, win->maxGlyph, win->rotateGlyph };
    for (int i = 0; i < 4; i++) {
        if (i == 3 && !expanded && controls[i]) {
            mw_set_bool(controls[i], "setHidden:", true);
            continue;
        }
        if (i == 3 && controls[i]) mw_set_bool(controls[i], "setHidden:", false);
        if (controls[i]) {
            mw_set_rect(controls[i], "setFrame:", (MWCGRect){dotX[i], dotY, dot, dot});
            uint64_t layer = mw_msg_object(controls[i], "layer");
            if (layer) mw_set_double(layer, "setCornerRadius:", dot / 2.0);
        }
        if (glyphs[i]) {
            mw_set_bool(glyphs[i], "setHidden:", !expanded);
            double glyphInset = dot * 0.25;
            mw_set_rect(glyphs[i], "setFrame:",
                        (MWCGRect){glyphInset, glyphInset, dot * 0.5, dot * 0.5});
        }
    }

    if (!showMain || mainH < 1 || !win->container) return;

    MWCGRect cv = mw_screen_rect();
    int orientation = 1;
    mw_scene_frame_and_orientation(win->scene, &cv, &orientation);
    if (win->requestedOrientation >= 1 && win->requestedOrientation <= 4)
        orientation = win->requestedOrientation;
    win->orientation = orientation;
    MWCGRect screen = mw_screen_rect();
    bool scaleMode = win->scaleMode;

    double contentW = cv.w;
    double contentH = cv.h;
    if (orientation > 2) {
        contentW = cv.h;
        contentH = cv.w;
    }
    if (contentW < 1 || contentH < 1) { contentW = screen.w; contentH = screen.h; }

    if (scaleMode) {
        MWAffine identity = {1, 0, 0, 1, 0, 0};
        mw_set_affine(win->container, "setTransform:", identity);
        mw_set_rect(win->container, "setBounds:", (MWCGRect){0, 0, mainW, mainH});
        mw_set_point(win->container, "setCenter:", (MWCGPoint){mainW / 2.0, mainH / 2.0});
        contentW = mainW;
        contentH = mainH;
        MWCGRect target = (orientation == 1)
            ? (MWCGRect){0, 0, mainW, mainH}
            : (MWCGRect){0, 0, mainH, mainW};
        mw_update_scene_settings(win->scene, target, orientation, true);
        win->sceneOrientationSent = orientation;
    } else if (win->requestedOrientation >= 1 && win->requestedOrientation <= 4 &&
               win->sceneOrientationSent != orientation) {
        mw_update_scene_settings(win->scene, (MWCGRect){0, 0, 0, 0}, orientation, true);
        win->sceneOrientationSent = orientation;
    } else {
        double scaleX = mainW / contentW;
        double scaleY = mainH / contentH;
        if (scaleX > 0 && scaleY > 0) {
            MWAffine t = {scaleX, 0, 0, scaleY, 0, 0};
            mw_set_affine(win->container, "setTransform:", t);
        }
        mw_set_rect(win->container, "setBounds:", (MWCGRect){0, 0, contentW, contentH});
        mw_set_point(win->container, "setCenter:", (MWCGPoint){mainW / 2.0, mainH / 2.0});
    }

    // Keep host views sized to the container's content bounds.
    uint64_t subs = mw_msg_retained(win->container, "subviews");
    if (subs) {
        int n = mw_collection_count(subs);
        for (int i = 0; i < n && i < MW_MAX_SUBVIEWS; i++) {
            uint64_t host = mw_array_object(subs, i);
            if (!r_is_objc_ptr(host)) continue;
            mw_set_rect(host, "setFrame:", (MWCGRect){0, 0, contentW, contentH});
        }
        mw_release(subs);
    }
    if (win->keyboardWindow) {
        mw_set_rect(win->keyboardWindow, "setFrame:", (MWCGRect){screen.x, screen.y, screen.w, screen.h});
    }
}

static void mw_bring_to_front(MWWindow *win)
{
    if (!win || !win->used || !win->window) return;
    // Keep every floating window in the same band just below UIWindowLevelAlert
    // while choosing a deterministic front order. Distinct levels also work
    // across separate UIWindows, where layer zPosition alone is not enough.
    g_windowLevelClock = (g_windowLevelClock + 1) % 900;
    mw_set_double(win->window, "setWindowLevel:", 1999.0 + (double)g_windowLevelClock * 0.001);
    uint64_t layer = mw_msg_object(win->window, "layer");
    if (layer) mw_set_double(layer, "setZPosition:", 1.0);
}

static bool mw_ptr_in_list(uint64_t ptr, const uint64_t *list, int count)
{
    for (int i = 0; i < count; i++) if (list[i] == ptr) return true;
    return false;
}

static void mw_remove_canvas_subviews_except(MWWindow *win, const uint64_t *keep, int keepCount)
{
    if (!win || !win->container) return;
    uint64_t subs = mw_msg_retained(win->container, "subviews");
    if (subs) {
        int n = mw_collection_count(subs);
        for (int i = 0; i < n && i < MW_MAX_SUBVIEWS; i++) {
            uint64_t v = mw_array_object(subs, i);
            if (!r_is_objc_ptr(v) || mw_ptr_in_list(v, keep, keepCount)) continue;
            r_msg2_main(v, "removeFromSuperview", 0, 0, 0, 0);
        }
        mw_release(subs);
    }
    if (win->keyboardWindow) {
        uint64_t ksubs = mw_msg_retained(win->keyboardWindow, "subviews");
        if (ksubs) {
            int n = mw_collection_count(ksubs);
            for (int i = 0; i < n && i < MW_MAX_SUBVIEWS; i++) {
                uint64_t v = mw_array_object(ksubs, i);
                if (r_is_objc_ptr(v)) r_msg2_main(v, "removeFromSuperview", 0, 0, 0, 0);
            }
            mw_release(ksubs);
        }
    }
}

static uint64_t mw_remote_symbol(const char *name)
{
    if (!name || !name[0]) return 0;
    uint64_t remoteName = r_alloc_str(name);
    if (!remoteName) return 0;
    uint64_t sym = r_dlsym_call(R_TIMEOUT, "dlsym", (uint64_t)-2, remoteName,
                                0, 0, 0, 0, 0, 0);
    r_free(remoteName);
    return sym;
}

static uint64_t mw_shortcut_item_for_bundle(const char *bundleID, const char *laraID,
                                            const char *title, const char *prefix)
{
    if (!bundleID || !bundleID[0] || !laraID || !laraID[0]) return 0;
    if (strlen(bundleID) > 300) return 0;
    uint64_t cls = r_class("SBSApplicationShortcutItem");
    if (!cls) return 0;
    uint64_t alloc = r_msg2_main(cls, "alloc", 0, 0, 0, 0);
    if (!alloc) return 0;
    uint64_t item = r_msg2_main(alloc, "init", 0, 0, 0, 0);
    if (!r_is_objc_ptr(item)) return 0;

    char type[512];
    snprintf(type, sizeof(type), "%s%s", prefix ? prefix : MW_SHORTCUT_TYPE_PREFIX, bundleID);
    uint64_t nsTitle = mw_temp_nsstring(title ? title : "Open in Window");
    uint64_t nsLara = mw_temp_nsstring(laraID);
    uint64_t nsType = mw_temp_nsstring(type);
    if (nsTitle) mw_set_object(item, "setLocalizedTitle:", nsTitle);
    if (nsLara) mw_set_object(item, "setBundleIdentifierToLaunch:", nsLara);
    if (nsType) mw_set_object(item, "setType:", nsType);
    // 1 = background activation so selecting "Open in Window" does not bring
    // Astral to the foreground; the already-running scene delegate receives it.
    if (r_responds_main(item, "setActivationMode:"))
        mw_set_int(item, "setActivationMode:", 1);
    if (nsTitle) r_release(nsTitle);
    if (nsLara) r_release(nsLara);
    if (nsType) r_release(nsType);
    return item; // +1 from alloc/init
}

static int mw_shortcut_cache_index(uint64_t view)
{
    for (int i = 0; i < MW_SHORTCUT_CACHE; i++) {
        if (g_shortcutSeenViews[i] == view && view) return i;
    }
    return -1;
}

static void mw_shortcut_cache_store(uint64_t view, const char *bundleID,
                                    uint64_t original, uint64_t fetched)
{
    if (!view || !bundleID) return;
    int idx = mw_shortcut_cache_index(view);
    if (idx < 0) {
        idx = g_shortcutSeenNext;
        g_shortcutSeenNext = (g_shortcutSeenNext + 1) % MW_SHORTCUT_CACHE;
    }
    g_shortcutSeenViews[idx] = view;
    snprintf(g_shortcutSeenBundles[idx], sizeof(g_shortcutSeenBundles[idx]), "%s", bundleID);
    g_shortcutSeenOriginal[idx] = original;
    g_shortcutSeenFetched[idx] = fetched;
}

static void mw_shortcuts_apply_view(uint64_t view, const char *laraID)
{
    if (!r_is_objc_ptr(view) || !g_shortcutHookInstalled || !g_shortcutKey) return;

    // Fast path: read the two backing ivars directly. If neither changed and
    // this view already has a prepared association, skip all RemoteCalls.
    uint64_t original = g_shortcutItemsOffset
        ? ch_remote_read64(view + g_shortcutItemsOffset) : 0;
    uint64_t fetchedRaw = g_shortcutFetchedOffset
        ? ch_remote_read64(view + g_shortcutFetchedOffset) : 0;
    int idx = mw_shortcut_cache_index(view);
    if (idx >= 0 && g_shortcutSeenViews[idx] == view &&
        g_shortcutSeenBundles[idx][0] != '\0' &&
        g_shortcutSeenOriginal[idx] == original &&
        g_shortcutSeenFetched[idx] == fetchedRaw) {
        return;
    }

    char bundle[192] = {0};
    static const char *bundleSels[] = {
        "applicationBundleIdentifier",
        "applicationBundleIdentifierForShortcuts", NULL
    };
    for (int i = 0; bundleSels[i] && !bundle[0]; i++) {
        if (!r_responds_main(view, bundleSels[i])) continue;
        uint64_t ns = mw_msg_object(view, bundleSels[i]);
        if (!mw_read_string(ns, bundle, sizeof(bundle))) bundle[0] = '\0';
    }
    if (!bundle[0]) return;

    uint64_t fetched = fetchedRaw;
    if (!g_shortcutFetchedOffset && r_responds_main(view, "fetchedApplicationShortcutItems"))
        fetched = mw_msg_object(view, "fetchedApplicationShortcutItems");

    bool originalIsArray = r_is_objc_ptr(original) && mw_kind_of(original, "NSArray");
    bool fetchedIsArray = r_is_objc_ptr(fetched) && mw_kind_of(fetched, "NSArray");
    uint64_t source = originalIsArray ? original : (fetchedIsArray ? fetched : 0);

    uint64_t arrCls = r_class("NSMutableArray");
    uint64_t array = arrCls ? r_msg2_main(arrCls, "new", 0, 0, 0, 0) : 0;
    if (!array) return;
    // Preserve SpringBoard's current options. SBIconView.applicationShortcutItems
    // shadows fetchedApplicationShortcutItems when non-nil, so include the
    // fetched quick actions whenever no explicit items are present yet.
    if (source && r_responds_main(array, "addObjectsFromArray:")) {
        r_msg2_main(array, "addObjectsFromArray:", source, 0, 0, 0);
    }
    uint64_t item = mw_shortcut_item_for_bundle(bundle, laraID,
                                                "Open in Window", MW_SHORTCUT_TYPE_PREFIX);
    if (item) {
        r_msg2_main(array, "addObject:", item, 0, 0, 0);
        mw_release(item);
    }
#if MW_SPLITS_ENABLED
    uint64_t splitItem = mw_shortcut_item_for_bundle(bundle, laraID,
                                                     "Open in Split", MW_SHORTCUT_TYPE_SPLIT_PREFIX);
    if (splitItem) {
        r_msg2_main(array, "addObject:", splitItem, 0, 0, 0);
        mw_release(splitItem);
    }
#endif
    r_dlsym_call(R_TIMEOUT, "objc_setAssociatedObject",
                 view, g_shortcutKey, array, 1, 0, 0, 0, 0);
    mw_release(array);
    mw_shortcut_cache_store(view, bundle, original, fetchedRaw);
}

static bool mw_shortcuts_install(void)
{
    if (g_shortcutHookInstalled) return true;
    uint64_t cls = r_class("SBIconView");
    if (!cls) return false;
    uint64_t sel = r_sel("applicationShortcutItems");
    if (!sel) return false;
    uint64_t method = r_dlsym_call(R_TIMEOUT, "class_getInstanceMethod",
                                   cls, sel, 0, 0, 0, 0, 0, 0);
    if (!method) return false;
    uint64_t getAssoc = mw_remote_symbol("objc_getAssociatedObject");
    if (!getAssoc) return false;
    uint64_t original = r_dlsym_call(R_TIMEOUT, "method_getImplementation",
                                     method, 0, 0, 0, 0, 0, 0, 0);
    if (!original) return false;
    if (original == getAssoc) {
        // A previous app session may have left the SpringBoard method swizzled.
        // Recover the original IMP we stashed on the class before hooking.
        uint64_t stored = r_dlsym_call(R_TIMEOUT, "objc_getAssociatedObject",
                                       cls, sel, 0, 0, 0, 0, 0, 0);
        if (r_is_objc_ptr(stored) && r_responds_main(stored, "unsignedLongLongValue")) {
            uint64_t saved = mw_msg_u64(stored, "unsignedLongLongValue");
            if (saved && saved != getAssoc) original = saved;
        }
    } else {
        uint64_t numCls = r_class("NSNumber");
        if (numCls && r_responds_main(numCls, "numberWithUnsignedLongLong:")) {
            uint64_t boxed = r_msg2_main(numCls, "numberWithUnsignedLongLong:",
                                         original, 0, 0, 0);
            if (r_is_objc_ptr(boxed)) {
                r_dlsym_call(R_TIMEOUT, "objc_setAssociatedObject",
                             cls, sel, boxed, 1, 0, 0, 0, 0);
            }
        }
        uint64_t previous = r_dlsym_call(R_TIMEOUT, "method_setImplementation",
                                         method, getAssoc, 0, 0, 0, 0, 0, 0);
        if (!previous) return false;
    }
    g_shortcutMethod = method;
    g_shortcutOriginalIMP = (original && original != getAssoc) ? original : 0;
    g_shortcutGetterIMP = getAssoc;
    g_shortcutKey = sel;
    g_shortcutItemsOffset = r_class_get_ivar_offset(cls, "_applicationShortcutItems");
    g_shortcutFetchedOffset = r_class_get_ivar_offset(cls, "_fetchedApplicationShortcutItems");
    g_shortcutHookInstalled = true;
    g_shortcutMaterialized = false;
    g_lastShortcutScan = 0;
    g_lastShortcutFullScan = 0;
    g_shortcutSeenNext = 0;
    memset(g_shortcutSeenViews, 0, sizeof(g_shortcutSeenViews));
    memset(g_shortcutSeenBundles, 0, sizeof(g_shortcutSeenBundles));
    memset(g_shortcutSeenOriginal, 0, sizeof(g_shortcutSeenOriginal));
    memset(g_shortcutSeenFetched, 0, sizeof(g_shortcutSeenFetched));
    mw_log("installed home icon shortcut hook");
    return true;
}

static void mw_shortcuts_uninstall(void)
{
    if (!g_shortcutHookInstalled) return;
    if (g_shortcutMethod && g_shortcutGetterIMP && g_shortcutOriginalIMP) {
        uint64_t current = r_dlsym_call(R_TIMEOUT, "method_getImplementation",
                                        g_shortcutMethod, 0, 0, 0, 0, 0, 0, 0);
        if (current == g_shortcutGetterIMP) {
            r_dlsym_call(R_TIMEOUT, "method_setImplementation",
                         g_shortcutMethod, g_shortcutOriginalIMP, 0, 0, 0, 0, 0, 0);
            uint64_t cls = r_class("SBIconView");
            if (cls) {
                r_dlsym_call(R_TIMEOUT, "objc_setAssociatedObject",
                             cls, g_shortcutKey, 0, 0, 0, 0, 0, 0);
            }
        }
    }
    g_shortcutHookInstalled = false;
    g_shortcutMaterialized = false;
    g_shortcutMethod = 0;
    g_shortcutOriginalIMP = 0;
    g_shortcutGetterIMP = 0;
    g_shortcutKey = 0;
    g_shortcutItemsOffset = 0;
    g_shortcutFetchedOffset = 0;
    g_shortcutSeenNext = 0;
    memset(g_shortcutSeenViews, 0, sizeof(g_shortcutSeenViews));
    memset(g_shortcutSeenBundles, 0, sizeof(g_shortcutSeenBundles));
    memset(g_shortcutSeenOriginal, 0, sizeof(g_shortcutSeenOriginal));
    memset(g_shortcutSeenFetched, 0, sizeof(g_shortcutSeenFetched));
}

static void mw_shortcuts_scan(double now)
{
    if (!g_shortcutHookInstalled) return;
    if (now - g_lastShortcutScan < 0.5) return;
    g_lastShortcutScan = now;

    char laraID[192] = {0};
    @autoreleasepool {
        NSString *bid = [NSBundle mainBundle].bundleIdentifier;
        if (bid) [bid getCString:laraID maxLength:sizeof(laraID) encoding:NSUTF8StringEncoding];
    }
    if (!laraID[0]) return;

    uint64_t pages[66] = {0};
    int np = ch_home_page_list_views(pages, 64);
    uint64_t dock = ch_home_dock_list_view();
    if (r_is_objc_ptr(dock)) {
        bool seen = false;
        for (int i = 0; i < np; i++) if (pages[i] == dock) { seen = true; break; }
        if (!seen && np < 65) pages[np++] = dock;
    }
    bool buildMissing = !g_shortcutMaterialized;
    uint64_t icons[257];
    for (int i = 0; i < np; i++) {
        if (!r_is_objc_ptr(pages[i])) continue;
        int n = ch_list_view_icon_views(pages[i], icons, 256, buildMissing);
        for (int j = 0; j < n; j++) mw_shortcuts_apply_view(icons[j], laraID);
    }
    if (buildMissing) g_shortcutMaterialized = true;

    if (now - g_lastShortcutFullScan >= 3.0) {
        g_lastShortcutFullScan = now;
        uint64_t cls = r_class("SBIconView");
        if (cls) {
            uint64_t found[129];
            int n = sb_collect_views_in_windows_main(cls, found, 128);
            for (int i = 0; i < n; i++) mw_shortcuts_apply_view(found[i], laraID);
        }
    }
}

static void mw_clear_container_subviews(MWWindow *win)
{
    if (!win) return;
    if (win->container) {
        uint64_t subs = mw_msg_retained(win->container, "subviews");
        if (subs) {
            int n = mw_collection_count(subs);
            for (int i = 0; i < n && i < MW_MAX_SUBVIEWS; i++) {
                uint64_t v = mw_array_object(subs, i);
                if (r_is_objc_ptr(v)) r_msg2_main(v, "removeFromSuperview", 0, 0, 0, 0);
            }
            mw_release(subs);
        }
    }
    if (win->keyboardWindow) {
        uint64_t subs = mw_msg_retained(win->keyboardWindow, "subviews");
        if (subs) {
            int n = mw_collection_count(subs);
            for (int i = 0; i < n && i < MW_MAX_SUBVIEWS; i++) {
                uint64_t v = mw_array_object(subs, i);
                if (r_is_objc_ptr(v)) r_msg2_main(v, "removeFromSuperview", 0, 0, 0, 0);
            }
            mw_release(subs);
        }
    }
}

static uint64_t mw_layers_to_array(uint64_t raw)
{
    if (!r_is_objc_ptr(raw)) return 0;
    if (mw_kind_of(raw, "NSArray")) return mw_retain(raw);
    if (raw && r_responds_main(raw, "array")) {
        uint64_t arr = mw_msg_retained(raw, "array");
        if (mw_kind_of(arr, "NSArray")) return arr;
        if (arr) mw_release(arr);
    }
    if (raw && r_responds_main(raw, "allObjects")) {
        uint64_t arr = mw_msg_retained(raw, "allObjects");
        if (mw_kind_of(arr, "NSArray")) return arr;
        if (arr) mw_release(arr);
    }
    if (raw && r_responds_main(raw, "allLayers")) {
        uint64_t arr = mw_msg_retained(raw, "allLayers");
        if (mw_kind_of(arr, "NSArray") || mw_kind_of(arr, "NSSet")) {
            uint64_t result = mw_collection_array(arr);
            mw_release(arr);
            return result;
        }
        if (arr) mw_release(arr);
    }
    return 0;
}

static uint64_t mw_make_layer_host_view(uint64_t scene, uint64_t layer,
                                       bool *externalOut)
{
    if (externalOut) *externalOut = false;
    if (!r_is_objc_ptr(scene) || !r_is_objc_ptr(layer)) return 0;

    bool keyboard = false;
    if (r_responds_main(layer, "isKeyboardLayer"))
        keyboard = mw_msg_bool(layer, "isKeyboardLayer");
    bool external = false;
    if (!keyboard && r_responds_main(layer, "externalSceneID")) {
        uint64_t ext = mw_msg_object(layer, "externalSceneID");
        external = r_is_objc_ptr(ext);
    }

    const char *clsName = keyboard ? "_UIKeyboardLayerHostView"
        : (external ? "_UIExternalSceneLayerHostView" : "_UIContextLayerHostView");
    const char *initSel = keyboard ? "initWithKeyboardLayer:owningScene:"
        : (external ? "initWithSceneLayer:parentScene:" : "initWithSceneLayer:");
    uint64_t cls = r_class(clsName);
    if (!cls) return 0;
    uint64_t sel = r_sel(initSel);
    if (!sel) return 0;
    uint64_t has = r_msg2_main(cls, "instancesRespondToSelector:", sel, 0, 0, 0);
    if (!(has & 0xff)) return 0;
    uint64_t alloc = r_msg2_main(cls, "alloc", 0, 0, 0, 0);
    if (!alloc) return 0;
    uint64_t host = 0;
    if (keyboard || external) {
        host = r_msg2_main(alloc, initSel, layer, scene, 0, 0);
    } else {
        host = r_msg2_main(alloc, initSel, layer, 0, 0, 0);
    }
    if (!r_is_objc_ptr(host)) return 0;
    if (externalOut) *externalOut = keyboard || external;
    return host; // +1 from alloc/init
}

static void mw_update_layers(MWWindow *win, bool force)
{
    if (!win || !win->used || !win->scene || !win->container) return;
    if (r_responds_main(win->scene, "contentState")) {
        int64_t contentState = (int64_t)mw_msg_u64(win->scene, "contentState");
        if (contentState != 2) {
            if (win->lastContentStateLogged != (int)contentState) {
                win->lastContentStateLogged = (int)contentState;
                mw_log("waiting for contentState %lld for %s", (long long)contentState, win->bundleID);
            }
            win->lastLayerCheck = mw_now();
            return;
        }
        win->lastContentStateLogged = 2;
    }
    uint64_t lm = mw_msg_retained(win->scene, "layerManager");
    if (!lm) return;
    uint64_t rawLayers = mw_msg_retained(lm, "layers");
    mw_release(lm);
    if (!rawLayers) return;
    uint64_t layers = mw_layers_to_array(rawLayers);
    mw_release(rawLayers);
    if (!layers || !mw_kind_of(layers, "NSArray")) {
        if (layers) mw_release(layers);
        return;
    }
    int count = mw_collection_count(layers);
    if (count > MW_MAX_LAYERS) count = MW_MAX_LAYERS;
    uint64_t newLayers[MW_MAX_LAYERS] = {0};
    for (int i = 0; i < count; i++) newLayers[i] = mw_array_object(layers, i);
    mw_release(layers);

    bool changed = force || count != win->layerCount;
    for (int i = 0; !changed && i < count; i++) {
        uint64_t oldLayer = win->layers[i];
        uint64_t newLayer = newLayers[i];
        if (newLayer == oldLayer) continue;
        bool equal = false;
        if (r_is_objc_ptr(newLayer) && r_is_objc_ptr(oldLayer) &&
            r_responds_main(newLayer, "isEqual:")) {
            equal = (r_msg2_main(newLayer, "isEqual:", oldLayer, 0, 0, 0) & 0xff) != 0;
        }
        if (!equal) changed = true;
    }
    if (!changed) return;

    MWCGRect canvasBounds = {0, 0, 1024, 1366};
    if (!mw_get_rect(win->container, "bounds", &canvasBounds) ||
        canvasBounds.w <= 1 || canvasBounds.h <= 1) {
        MWCGRect screen = mw_screen_rect();
        canvasBounds = (MWCGRect){0, 0, screen.w, screen.h};
    }

    // Build and attach new host views first, then remove superseded ones, so
    // the window never flashes through an empty frame while layers change.
    uint64_t newHosts[MW_MAX_LAYERS] = {0};
    int created = 0;
    for (int i = 0; i < count; i++) {
        uint64_t layer = newLayers[i];
        if (!r_is_objc_ptr(layer)) continue;
        bool external = false;
        uint64_t host = mw_make_layer_host_view(win->scene, layer, &external);
        if (!host) continue;
        mw_set_rect(host, "setFrame:", (MWCGRect){0, 0, canvasBounds.w, canvasBounds.h});
        mw_set_int(host, "setAutoresizingMask:", 18);
        r_msg2_main(win->container, "addSubview:", host, 0, 0, 0);
        if (created < MW_MAX_LAYERS) newHosts[created++] = host;
    }
    if (count > 0 && created == 0) {
        for (int i = 0; i < created; i++) mw_release(newHosts[i]);
        return;
    }
    mw_remove_canvas_subviews_except(win, newHosts, created);
    for (int i = 0; i < created; i++) mw_release(newHosts[i]);
    if (!created && win->keyboardWindow)
        mw_set_bool(win->keyboardWindow, "setHidden:", true);
    memset(win->layers, 0, sizeof(win->layers));
    memcpy(win->layers, newLayers, sizeof(uint64_t) * (size_t)count);
    win->layerCount = count;
    win->lastLayerCheck = mw_now();
    if (created > 0)
        mw_log("published %d host view(s) for %s", created, win->bundleID);
}

static MWWindow *mw_window_for_bundle(const char *bundleID)
{
    if (!bundleID || !bundleID[0]) return NULL;
    for (int i = 0; i < MW_MAX_WINDOWS; i++) {
        if (g_windows[i].used && strcmp(g_windows[i].bundleID, bundleID) == 0)
            return &g_windows[i];
    }
    return NULL;
}

static int mw_window_count_internal(void)
{
    int n = 0;
    for (int i = 0; i < MW_MAX_WINDOWS; i++) if (g_windows[i].used) n++;
    return n;
}

static void mw_release_window(MWWindow *win, bool sleepScene)
{
    if (!win || !win->used) return;
    if (sleepScene && win->scene) {
        if (win->scaleMode) {
            MWCGRect restore = win->sceneOrigFrame;
            if (restore.w <= 1 || restore.h <= 1) restore = mw_screen_rect();
            mw_update_scene_settings(win->scene, restore, win->orientation, false);
        } else {
            mw_update_scene_settings(win->scene, (MWCGRect){0, 0, 0, 0}, 0, false);
        }
    }
    if (win->assertion) {
        if (r_responds_main(win->assertion, "invalidate"))
            r_msg2_main(win->assertion, "invalidate", 0, 0, 0, 0);
    }
    if (win->keyboardWindow) {
        mw_set_bool(win->keyboardWindow, "setHidden:", true);
    }
    if (win->window) {
        mw_set_bool(win->window, "setHidden:", true);
        if (r_responds_main(win->window, "setWindowScene:")) {
            uint64_t zeroArg = 0;
            r_msg2_main_raw(win->window, "setWindowScene:",
                            &zeroArg, sizeof(zeroArg), NULL, 0, NULL, 0, NULL, 0);
        }
    }
    if (win->windowPan) mw_remove_gesture(win->window, win->windowPan);
    if (win->pillGesture) mw_remove_gesture(win->controlsPill, win->pillGesture);
    if (win->btnClose) mw_remove_gesture(win->closeView, win->btnClose);
    if (win->btnMin) mw_remove_gesture(win->minView, win->btnMin);
    if (win->btnMax) mw_remove_gesture(win->maxView, win->btnMax);
    if (win->btnRotate) mw_remove_gesture(win->rotateView, win->btnRotate);

    uint64_t releasables[] = {
        win->windowPan, win->pillGesture, win->pillDismissButton,
        win->btnClose, win->btnMin, win->btnMax, win->btnRotate,
        win->closeGlyph, win->minGlyph, win->maxGlyph, win->rotateGlyph,
        win->closeView, win->minView, win->maxView, win->rotateView,
        win->controlsPill, win->titleBar, win->mainView, win->container,
        win->colClose, win->colMin, win->colMax, win->colRotate, win->colTitleBar,
        win->colMain, win->colClear, win->colBorder, win->colPill,
        win->keyboardWindow, win->assertion, win->referenceView, win->scene, win->window
    };
    for (size_t i = 0; i < sizeof(releasables) / sizeof(releasables[0]); i++)
        mw_release(releasables[i]);
    memset(win, 0, sizeof(*win));
    mw_update_split_group();
}

static void mw_local_forget(void)
{
    memset(g_windows, 0, sizeof(g_windows));
    memset(g_pending, 0, sizeof(g_pending));
    g_switcherView = 0;
    g_switcherRecognizer = 0;
    g_switcherTriggered = false;
    g_switcherDragging = false;
    g_switcherHighlight = 0;
    g_switcherSourceBundle[0] = '\0';
    g_switcherSourceScene[0] = '\0';
    g_switcherTargetBundle[0] = '\0';
    g_splitCardWindow = 0;
    g_splitCardOwnWindow = false;
    g_splitCardView = 0;
    g_splitCardTap = 0;
    memset(g_splitHiddenCards, 0, sizeof(g_splitHiddenCards));
    g_splitHiddenCardCount = 0;
    g_splitInjectedLayout = 0;
    g_splitLayoutKey[0] = '\0';
    g_lastSplitInjectAttempt = 0;
    g_splitInjectAttempts = 0;
    g_splitNativeCard = 0;
    g_splitActive = false;
    g_splitLandscape = false;
    g_splitBundleA[0] = '\0';
    g_splitBundleB[0] = '\0';
    g_splitSceneA[0] = '\0';
    g_splitSceneB[0] = '\0';
    g_switcherHidWindows = false;
    g_switcherRestorePending = false;
    g_splitBackgrounded = false;
    g_lastSplitRotationCheck = 0;
    g_lastSplitScreenW = 0;
    g_lastSplitScreenH = 0;
    g_lastSplitLandscape = false;
    g_splitPickActive = false;
    g_splitPickOverlay = 0;
    g_splitPickGesture = 0;
    g_splitPickPan = 0;
    g_splitPickScrollView = 0;
    g_splitPickPanStartX = 0;
    g_splitPickPanActive = false;
    g_splitPickDeadline = 0;
    g_splitPickSource[0] = '\0';
    g_splitPickScene[0] = '\0';
    g_sessionPid = 0;
    g_sessionGen = 0;
    g_windowsHidden = false;
    g_shortcutHookInstalled = false;
    g_shortcutMaterialized = false;
    g_shortcutMethod = 0;
    g_shortcutOriginalIMP = 0;
    g_shortcutGetterIMP = 0;
    g_shortcutKey = 0;
    g_shortcutItemsOffset = 0;
    g_shortcutFetchedOffset = 0;
    g_lastShortcutScan = 0;
    g_lastSwitcherCheck = 0;
    g_lastShortcutFullScan = 0;
    g_shortcutSeenNext = 0;
    memset(g_shortcutSeenViews, 0, sizeof(g_shortcutSeenViews));
    memset(g_shortcutSeenBundles, 0, sizeof(g_shortcutSeenBundles));
    memset(g_shortcutSeenOriginal, 0, sizeof(g_shortcutSeenOriginal));
    memset(g_shortcutSeenFetched, 0, sizeof(g_shortcutSeenFetched));
}

static bool mw_sync_session(void)
{
    int pid = remote_call_current_pid();
    uint64_t gen = remote_call_current_process_generation();
    if (pid <= 0 || gen == 0) {
        if (g_sessionGen != 0) mw_local_forget();
        return false;
    }
    if (g_sessionPid != pid || g_sessionGen != gen) {
        mw_local_forget();
        g_sessionPid = pid;
        g_sessionGen = gen;
    }
    return true;
}

static uint64_t mw_scene_container_new(uint64_t scene)
{
    if (!r_is_objc_ptr(scene)) return 0;
    uint64_t cls = r_class("_UISceneLayerHostContainerView");
    if (!cls) return 0;
    uint64_t alloc = r_msg2_main(cls, "alloc", 0, 0, 0, 0);
    if (!alloc) return 0;
    bool hasDebugInit = false;
    if (r_responds_main(cls, "instancesRespondToSelector:")) {
        uint64_t debugSel = r_sel("initWithScene:debugDescription:");
        hasDebugInit = debugSel &&
            (r_msg2_main(cls, "instancesRespondToSelector:", debugSel, 0, 0, 0) & 0xff) != 0;
    }
    if (hasDebugInit) {
        uint64_t desc = mw_temp_nsstring("MilkyWayReborn");
        uint64_t obj = desc
            ? r_msg2_main(alloc, "initWithScene:debugDescription:", scene, desc, 0, 0)
            : 0;
        r_release(desc);
        return obj; // init owns the allocation on failure as well
    }
    if (r_responds_main(alloc, "initWithScene:"))
        return r_msg2_main(alloc, "initWithScene:", scene, 0, 0, 0);
    mw_release(alloc);
    return 0;
}

static int mw_free_window_slot(void)
{
    for (int i = 0; i < MW_MAX_WINDOWS; i++) if (!g_windows[i].used) return i;
    return -1;
}

static void mw_apply_window_placement(MWWindow *win, int mode)
{
    if (!win || !win->used) return;
    win->placement = mode;
    if (mode == MWWindowModeFloating) return;
    if (mode == MWWindowModeSplitTop || mode == MWWindowModeSplitBottom ||
        mode == MWWindowModeSplitLeft || mode == MWWindowModeSplitRight) {
        // Split panes are real window resizes: let each app lay out to its
        // half-screen scene frame instead of scaling its full-screen layer.
        win->scaleMode = true;
    }
    MWCGRect screen = mw_screen_rect();
    double gap = 0.0;
    if (mode == MWWindowModeSplitTop || mode == MWWindowModeSplitBottom) {
        double h = (screen.h - gap) / 2.0;
        if (h < win->titleH + 80.0) h = win->titleH + 80.0;
        win->x = screen.x;
        win->w = screen.w;
        win->h = h;
        win->y = (mode == MWWindowModeSplitBottom) ? screen.y + screen.h - h : screen.y;
    } else if (mode == MWWindowModeSplitLeft || mode == MWWindowModeSplitRight) {
        double w = (screen.w - gap) / 2.0;
        if (w < 160.0) w = 160.0;
        win->y = screen.y;
        win->h = screen.h;
        win->w = w;
        win->x = (mode == MWWindowModeSplitRight) ? screen.x + screen.w - w : screen.x;
    } else {
        return;
    }
    win->zoomed = false;
    win->open = true;
    mw_layout_window_geometry(win);
    mw_update_split_group();
}

static int mw_resolve_window_mode(int mode)
{
#if !MW_SPLITS_ENABLED
    (void)mode;
    return MWWindowModeFloating;
#else
    if (mode != MWWindowModeSplitAuto &&
        mode != MWWindowModeVerticalSplit &&
        mode != MWWindowModeHorizontalSplit) return mode;
    bool topUsed = false, bottomUsed = false, leftUsed = false, rightUsed = false;
    for (int i = 0; i < MW_MAX_WINDOWS; i++) {
        if (!g_windows[i].used) continue;
        if (g_windows[i].placement == MWWindowModeSplitTop) topUsed = true;
        if (g_windows[i].placement == MWWindowModeSplitBottom) bottomUsed = true;
        if (g_windows[i].placement == MWWindowModeSplitLeft) leftUsed = true;
        if (g_windows[i].placement == MWWindowModeSplitRight) rightUsed = true;
    }
    if (mode == MWWindowModeVerticalSplit) {
        if (!leftUsed) return MWWindowModeSplitLeft;
        if (!rightUsed) return MWWindowModeSplitRight;
        return MWWindowModeSplitLeft;
    }
    if (mode == MWWindowModeHorizontalSplit) {
        if (!topUsed) return MWWindowModeSplitTop;
        if (!bottomUsed) return MWWindowModeSplitBottom;
        return MWWindowModeSplitTop;
    }
    MWCGRect screen = mw_screen_rect();
    if (screen.w > screen.h) {
        if (!leftUsed) return MWWindowModeSplitLeft;
        if (!rightUsed) return MWWindowModeSplitRight;
        return MWWindowModeSplitLeft;
    }
    if (!topUsed) return MWWindowModeSplitTop;
    if (!bottomUsed) return MWWindowModeSplitBottom;
    return MWWindowModeSplitTop;
#endif
}

static bool mw_create_window(const char *bundleID, const char *sceneID,
                             int mode, int scaleOverride, int orientation)
{
    if (!bundleID || !bundleID[0]) return false;
    mode = mw_resolve_window_mode(mode);
    MWWindow *existing = mw_window_for_bundle(bundleID);
    if (existing) {
        if (!existing->open) {
            existing->open = true;
            existing->x = existing->savedX;
            existing->y = existing->savedY;
            existing->w = existing->savedW;
            existing->h = existing->savedH;
        }
        if (mode != MWWindowModeFloating) mw_apply_window_placement(existing, mode);
        if (scaleOverride >= 0) existing->scaleMode = scaleOverride != 0;
        if (orientation >= 1 && orientation <= 4) {
            existing->requestedOrientation = orientation;
            existing->sceneOrientationSent = 0;
        }
        mw_layout_window_geometry(existing);
        mw_update_layers(existing, false);
        mw_set_bool(existing->window, "setHidden:", g_windowsHidden);
        if (!g_windowsHidden) mw_bring_to_front(existing);
        existing->lastWake = 0;
        mw_update_split_group();
        return true;
    }

    uint64_t scene = mw_find_scene(bundleID, sceneID);
    if (!scene) return false;
    int slot = mw_free_window_slot();
    if (slot < 0) {
        mw_log("window limit reached (%d)", MW_MAX_WINDOWS);
        return false;
    }
    mw_retain(scene);
    uint64_t app = mw_application_for_bundle(bundleID);
    int pid = mw_app_pid(app);

    MWTheme theme;
    mw_load_theme(&theme);

    MWWindow *win = &g_windows[slot];
    memset(win, 0, sizeof(*win));
    win->used = true;
    win->slot = slot;
    snprintf(win->bundleID, sizeof(win->bundleID), "%s", bundleID);
    if (sceneID && sceneID[0]) snprintf(win->sceneID, sizeof(win->sceneID), "%s", sceneID);
    uint64_t titleNS = app ? mw_msg_object(app, "displayName") : 0;
    if (!mw_read_string(titleNS, win->title, sizeof(win->title)) || !win->title[0])
        snprintf(win->title, sizeof(win->title), "%s", bundleID);
    win->scene = scene;
    win->orientation = 1;
    win->open = true;
    win->placement = mode == MWWindowModeSplitAuto ? MWWindowModeSplitTop : mode;
    bool splitPlacement = win->placement == MWWindowModeSplitTop ||
                          win->placement == MWWindowModeSplitBottom ||
                          win->placement == MWWindowModeSplitLeft ||
                          win->placement == MWWindowModeSplitRight;
    win->scaleMode = splitPlacement ? true :
        (scaleOverride >= 0 ? (scaleOverride != 0) : mw_scale_mode_for_bundle(bundleID));
    win->requestedOrientation = (orientation >= 1 && orientation <= 4) ? orientation : 0;
    win->titleH = theme.titleBarHeight;
    win->theme_closeFrame = theme.closeFrame;
    win->theme_minFrame = theme.minFrame;
    win->theme_maxFrame = theme.maxFrame;

    MWCGRect screen = mw_screen_rect();
    MWCGRect cv = screen;
    int sceneOrientation = 1;
    mw_scene_frame_and_orientation(scene, &cv, &sceneOrientation);
    int baseOrientation = (orientation >= 1 && orientation <= 4) ? orientation : sceneOrientation;
    win->orientation = baseOrientation;
    win->sceneOrigFrame = cv;
    double initW = (baseOrientation == 1 ? cv.w : cv.h) * 0.5;
    double initH = (baseOrientation == 1 ? cv.h : cv.w) * 0.5 + theme.titleBarHeight;
    if (initW < 160) initW = 160;
    if (initH < theme.titleBarHeight + 80) initH = theme.titleBarHeight + 80;
    if (initW > screen.w) initW = screen.w;
    if (initH > screen.h) initH = screen.h;
    win->x = 0;
    win->y = 100;
    if (win->y + initH > screen.h) win->y = fmax(0, screen.h - initH - 20);
    win->w = initW;
    win->h = initH;
    if (win->placement != MWWindowModeFloating) {
        MWCGRect srect = mw_screen_rect();
        if (win->placement == MWWindowModeSplitTop || win->placement == MWWindowModeSplitBottom) {
            double h = fmax(win->titleH + 80.0, srect.h / 2.0);
            win->x = srect.x;
            win->w = srect.w;
            win->h = h;
            win->y = (win->placement == MWWindowModeSplitBottom) ? srect.y + srect.h - h : srect.y;
        } else if (win->placement == MWWindowModeSplitLeft || win->placement == MWWindowModeSplitRight) {
            double w = fmax(160.0, srect.w / 2.0);
            win->y = srect.y;
            win->h = srect.h;
            win->w = w;
            win->x = (win->placement == MWWindowModeSplitRight) ? srect.x + srect.w - w : srect.x;
        }
    }
    win->createdAt = mw_now();
    win->referenceView = mw_screen_reference_view();

    win->colClose = mw_new_color(theme.closeColor);
    win->colMin = mw_new_color(theme.minColor);
    win->colMax = mw_new_color(theme.maxColor);
    win->colRotate = mw_new_color((MWColor){0.0, 0.48, 1.0, 1.0});
    win->colTitleBar = mw_new_color(theme.titleBarColor);
    win->colMain = mw_new_color((MWColor){0.25, 0.25, 0.25, 1.0});
    win->colClear = mw_new_color((MWColor){0, 0, 0, 0});
    win->colBorder = mw_new_color((MWColor){0.5, 0.5, 0.5, 1.0});
    win->colPill = mw_new_color((MWColor){0.42, 0.42, 0.46, 0.18});

    win->window = mw_new_window((MWCGRect){win->x, win->y, win->w, win->h});
    if (!win->window) {
        mw_log("failed to create window for %s", bundleID);
        mw_release_window(win, false);
        return false;
    }
    mw_set_bool(win->window, "setHidden:", true);
    mw_set_object(win->window, "setBackgroundColor:", win->colClear);
    mw_set_double(win->window, "setWindowLevel:", 1999.0);
    mw_set_bool(win->window, "setClipsToBounds:", true);
    mw_set_int(win->window, "setAutoresizingMask:", 0);
    uint64_t winLayer = mw_msg_object(win->window, "layer");
    if (winLayer) {
        mw_set_double(winLayer, "setCornerRadius:", 10.0);
        mw_set_bool(winLayer, "setMasksToBounds:", true);
        uint64_t cg = mw_msg_object(win->colBorder, "CGColor");
        if (cg) {
            uint64_t colorVal = cg;
            r_msg2_main_raw(winLayer, "setBorderColor:",
                            &colorVal, sizeof(colorVal), NULL, 0, NULL, 0, NULL, 0);
        }
        mw_set_double(winLayer, "setBorderWidth:", 0.0);
    }

    double titleH = theme.titleBarHeight;
    win->mainView = mw_new_view_frame("UIView", (MWCGRect){0, titleH, win->w, win->h - titleH});
    if (win->mainView) {
        mw_set_object(win->mainView, "setBackgroundColor:", win->colMain);
        mw_set_bool(win->mainView, "setClipsToBounds:", true);
        r_msg2_main(win->window, "addSubview:", win->mainView, 0, 0, 0);
    }

    win->titleBar = mw_new_view_frame("UIView", (MWCGRect){0, 0, win->w, titleH});
    if (win->titleBar) {
        mw_set_object(win->titleBar, "setBackgroundColor:", win->colTitleBar);
        mw_set_int(win->titleBar, "setAutoresizingMask:", 18);
    }

    // Background tap target for collapsing the expanded pill.
    win->pillDismissButton = mw_new_view_frame("UIButton", (MWCGRect){0, 0, win->w, titleH});
    if (win->pillDismissButton) {
        mw_set_object(win->pillDismissButton, "setBackgroundColor:", win->colClear);
        mw_set_int(win->pillDismissButton, "setAutoresizingMask:", 18);
        uint64_t dismissAction = r_sel("setNeedsLayout");
        if (dismissAction && r_responds_main(win->pillDismissButton, "addTarget:action:forControlEvents:")) {
            r_msg2_main(win->pillDismissButton, "addTarget:action:forControlEvents:",
                        win->titleBar, dismissAction, 1, 0);
        }
        r_msg2_main(win->titleBar, "addSubview:", win->pillDismissButton, 0, 0, 0);
    }

    // Native-style expanding liquid-glass window control pill.
    win->controlsPill = mw_new_glass_view((MWCGRect){8, 1, 52, 22});
    uint64_t controlParent = win->titleBar;
    if (win->controlsPill) {
        controlParent = win->controlsPill;
        if (r_responds_main(win->controlsPill, "contentView")) {
            uint64_t contentView = mw_msg_object(win->controlsPill, "contentView");
            if (r_is_objc_ptr(contentView)) controlParent = contentView;
        }
        if (controlParent == win->controlsPill) {
            // Fallback for systems without UIGlassEffect.
            mw_set_object(win->controlsPill, "setBackgroundColor:", win->colPill);
        }
        mw_set_bool(win->controlsPill, "setClipsToBounds:", true);
        r_msg2_main(win->titleBar, "addSubview:", win->controlsPill, 0, 0, 0);
    }

    // iOS 27-style colored window controls with small glyphs; no title text.
    win->closeView = mw_new_view_frame("UIView", theme.closeFrame);
    if (win->closeView) {
        mw_set_object(win->closeView, "setBackgroundColor:", win->colClose);
        mw_style_traffic_light(win->closeView, win->colClose,
                               fmin(theme.closeFrame.w, theme.closeFrame.h) / 2.0);
        win->closeGlyph = mw_add_control_glyph(win->closeView, theme.closeFrame,
                                               "xmark", "xmark.circle.fill");
        r_msg2_main(controlParent, "addSubview:", win->closeView, 0, 0, 0);
    }
    win->maxView = mw_new_view_frame("UIView", theme.maxFrame);
    if (win->maxView) {
        mw_set_object(win->maxView, "setBackgroundColor:", win->colMax);
        mw_style_traffic_light(win->maxView, win->colMax,
                               fmin(theme.maxFrame.w, theme.maxFrame.h) / 2.0);
        win->maxGlyph = mw_add_control_glyph(win->maxView, theme.maxFrame,
                                             "arrow.up.left.and.arrow.down.right",
                                             "arrow.up.right.and.arrow.down.left");
        r_msg2_main(controlParent, "addSubview:", win->maxView, 0, 0, 0);
    }
    win->minView = mw_new_view_frame("UIView", theme.minFrame);
    if (win->minView) {
        mw_set_object(win->minView, "setBackgroundColor:", win->colMin);
        mw_style_traffic_light(win->minView, win->colMin,
                               fmin(theme.minFrame.w, theme.minFrame.h) / 2.0);
        win->minGlyph = mw_add_control_glyph(win->minView, theme.minFrame,
                                             "minus", "minus.circle.fill");
        r_msg2_main(controlParent, "addSubview:", win->minView, 0, 0, 0);
    }
    win->rotateView = mw_new_view_frame("UIView", theme.maxFrame);
    if (win->rotateView) {
        mw_set_object(win->rotateView, "setBackgroundColor:", win->colRotate);
        mw_style_traffic_light(win->rotateView, win->colRotate,
                               fmin(theme.maxFrame.w, theme.maxFrame.h) / 2.0);
        win->rotateGlyph = mw_add_control_glyph(win->rotateView, theme.maxFrame,
                                                "rotate.right", "arrow.clockwise");
        r_msg2_main(controlParent, "addSubview:", win->rotateView, 0, 0, 0);
    }
    if (win->titleBar) r_msg2_main(win->window, "addSubview:", win->titleBar, 0, 0, 0);

    // Use a plain canvas with direct scene-layer host views. This is the
    // path used by iOS 26/27 floating-app implementations; the older
    // _UISceneLayerHostContainerView path can produce an empty container
    // when its layer collection is not a plain NSArray.
    win->container = mw_new_view_frame("UIView", (MWCGRect){0, 0, screen.w, screen.h});
    if (!win->container) {
        mw_log("could not create scene canvas for %s", bundleID);
        mw_release_window(win, true);
        return false;
    }
    mw_set_object(win->container, "setBackgroundColor:", win->colClear);
    mw_set_bool(win->container, "setClipsToBounds:", true);
    mw_set_int(win->container, "setAutoresizingMask:", 0);
    if (win->mainView) r_msg2_main(win->mainView, "addSubview:", win->container, 0, 0, 0);

    // Gestures: each recognizer has a harmless existing target/action so its
    // state is tracked even though the action itself does nothing.
    uint64_t action = r_sel("setNeedsLayout");
    if (win->window && action) {
        win->windowPan = mw_make_gesture("UIPanGestureRecognizer",
                                         win->window, action, win->window, -1);
        if (win->windowPan) {
            mw_set_bool(win->windowPan, "setCancelsTouchesInView:", false);
            mw_set_bool(win->windowPan, "setDelaysTouchesBegan:", false);
            mw_set_bool(win->windowPan, "setDelaysTouchesEnded:", false);
        }
    }
    if (win->closeView && action)
        win->btnClose = mw_make_gesture("UILongPressGestureRecognizer", win->closeView, action, win->closeView, 0.0);
    if (win->minView && action)
        win->btnMin = mw_make_gesture("UILongPressGestureRecognizer", win->minView, action, win->minView, 0.0);
    if (win->maxView && action)
        win->btnMax = mw_make_gesture("UILongPressGestureRecognizer", win->maxView, action, win->maxView, 0.0);
    if (win->rotateView && action)
        win->btnRotate = mw_make_gesture("UILongPressGestureRecognizer", win->rotateView, action, win->rotateView, 0.0);
    if (win->controlsPill && action) {
        win->pillGesture = mw_make_gesture("UILongPressGestureRecognizer",
                                           win->controlsPill, action,
                                           win->controlsPill, 0.0);
    }

    mw_layout_window_geometry(win);
    if (win->pillGesture) mw_set_bool(win->pillGesture, "setEnabled:", true);
    if (win->btnClose) mw_set_bool(win->btnClose, "setEnabled:", false);
    if (win->btnMin) mw_set_bool(win->btnMin, "setEnabled:", false);
    if (win->btnMax) mw_set_bool(win->btnMax, "setEnabled:", false);
    if (win->btnRotate) mw_set_bool(win->btnRotate, "setEnabled:", false);
    mw_update_layers(win, true);
    if (win->container) {
        uint64_t subs = mw_msg_retained(win->container, "subviews");
        if (subs) {
            int n = mw_collection_count(subs);
            for (int i = 0; i < n; i++) {
                uint64_t h = mw_array_object(subs, i);
                if (r_is_objc_ptr(h)) mw_set_int(h, "setAutoresizingMask:", 18);
            }
            mw_release(subs);
        }
    }

    win->assertion = mw_acquire_assertion(pid);
    if (pid > 0) mw_resume_app_pid(pid);
    mw_wake_scene(scene);
    win->lastWake = mw_now();
    win->lastAppCheck = win->lastWake;
    win->lastLayerCheck = win->lastWake;
    win->lastSceneLookup = win->lastWake;

    g_windowsHidden = false;
    mw_set_bool(win->window, "setHidden:", false);
    mw_set_double(win->window, "setAlpha:", g_switcherHidWindows ? 0.0 : 1.0);
    mw_bring_to_front(win);
    mw_update_split_group();
    mw_log("window %d opened bundle=%s title=\"%s\" scene=%s pid=%d mode=%d frame=%.0f,%.0f %.0fx%.0f",
           slot, bundleID, win->title,
           win->sceneID[0] ? win->sceneID : bundleID, pid, win->placement,
           win->x, win->y, win->w, win->h);
    return true;
}

static bool mw_launch_app_suspended(const char *bundleID)
{
    if (!bundleID || !bundleID[0]) return false;
    uint64_t appCls = r_class("UIApplication");
    uint64_t app = appCls ? r_msg2_main(appCls, "sharedApplication", 0, 0, 0, 0) : 0;
    if (!app) return false;
    const char *sel = "launchApplicationWithIdentifier:suspended:";
    if (!r_responds_main(app, sel)) return false;
    uint64_t key = mw_temp_nsstring(bundleID);
    if (!key) return false;
    r_msg2_main(app, sel, key, 1, 0, 0);
    r_release(key);
    return true;
}

static void mw_remove_pending_for_bundle(const char *bundleID)
{
    if (!bundleID) return;
    for (int i = 0; i < MW_MAX_PENDING; i++) {
        if (g_pending[i].active && strcmp(g_pending[i].bundleID, bundleID) == 0)
            memset(&g_pending[i], 0, sizeof(g_pending[i]));
    }
}

static void mw_queue_open(const char *bundleID, const char *sceneID,
                          int mode, int scaleOverride, int orientation)
{
    if (!bundleID || !bundleID[0]) return;
    mw_remove_pending_for_bundle(bundleID);
    for (int i = 0; i < MW_MAX_PENDING; i++) {
        if (g_pending[i].active) continue;
        g_pending[i].active = true;
        snprintf(g_pending[i].bundleID, sizeof(g_pending[i].bundleID), "%s", bundleID);
        if (sceneID && sceneID[0])
            snprintf(g_pending[i].sceneID, sizeof(g_pending[i].sceneID), "%s", sceneID);
        g_pending[i].mode = mode;
        g_pending[i].scaleOverride = scaleOverride;
        g_pending[i].orientation = orientation;
        g_pending[i].deadline = mw_now() + 6.0;
        g_pending[i].lastAttempt = mw_now();
        return;
    }
}

static void mw_process_pending(double now)
{
    for (int i = 0; i < MW_MAX_PENDING; i++) {
        MWPending *p = &g_pending[i];
        if (!p->active) continue;
        if (now > p->deadline) {
            uint64_t app = mw_application_for_bundle(p->bundleID);
            uint64_t mgr = mw_scene_manager();
            mw_log("timed out waiting for scene %s (app=%d mgr=%d mainScene=%d scenes=%d allScenes=%d sceneWithId=%d)",
                   p->bundleID, r_is_objc_ptr(app), r_is_objc_ptr(mgr),
                   app && r_responds_main(app, "mainScene"),
                   app && r_responds_main(app, "scenes"),
                   mgr && r_responds_main(mgr, "allScenes"),
                   mgr && r_responds_main(mgr, "sceneWithIdentifier:"));
            memset(p, 0, sizeof(*p));
            continue;
        }
        if (mw_window_for_bundle(p->bundleID)) {
            memset(p, 0, sizeof(*p));
            continue;
        }
        if (now - p->lastAttempt < 0.25) continue;
        p->lastAttempt = now;
        if (mw_create_window(p->bundleID, p->sceneID[0] ? p->sceneID : NULL,
                             p->mode, p->scaleOverride, p->orientation)) {
            memset(p, 0, sizeof(*p));
        }
    }
}

static uint64_t mw_control_view(MWWindow *win, int which)
{
    if (!win) return 0;
    if (which == 0) return win->closeView;
    if (which == 1) return win->minView;
    if (which == 2) return win->maxView;
    if (which == 3) return win->rotateView;
    return 0;
}

static void mw_scale_control(uint64_t view, bool pressed)
{
    if (!r_is_objc_ptr(view)) return;
    MWAffine t = pressed
        ? (MWAffine){1.42, 0, 0, 1.42, 0, 0}
        : (MWAffine){1, 0, 0, 1, 0, 0};
    mw_set_affine(view, "setTransform:", t);
}

static void mw_set_controls_expanded(MWWindow *win, bool expanded)
{
    if (!win || !win->used || win->controlsExpanded == expanded) return;
    win->controlsExpanded = expanded;
    win->controlsDeadline = expanded ? mw_now() + 4.0 : 0.0;
    if (win->pillGesture) mw_set_bool(win->pillGesture, "setEnabled:", !expanded);
    if (win->btnClose) mw_set_bool(win->btnClose, "setEnabled:", expanded);
    if (win->btnMin) mw_set_bool(win->btnMin, "setEnabled:", expanded);
    if (win->btnMax) mw_set_bool(win->btnMax, "setEnabled:", expanded);
    if (win->btnRotate) mw_set_bool(win->btnRotate, "setEnabled:", expanded);
    mw_layout_window_geometry(win);
}

static void mw_handle_pill_gesture(MWWindow *win, uint64_t gesture)
{
    if (!win || !win->used || !r_is_objc_ptr(gesture)) return;
    int64_t state = (int64_t)r_msg2_main(gesture, "state", 0, 0, 0, 0);
    if (state == 1 || state == 2) {
        if (!win->controlsExpanded) mw_set_controls_expanded(win, true);
        else win->controlsDeadline = mw_now() + 4.0;
    }
}

static void mw_handle_gesture_state(MWWindow *win, uint64_t gesture, int which)
{
    if (!win || !win->used || !r_is_objc_ptr(gesture)) return;
    if (which >= 4) return;
    int64_t state = (int64_t)r_msg2_main(gesture, "state", 0, 0, 0, 0);
    uint64_t control = mw_control_view(win, which);
    if (state == 1 || state == 2) {
        if (!win->btnActive[which]) {
            win->btnActive[which] = true;
            if (!win->controlsExpanded) {
                // First tap expands the pill; tap again to activate.
                mw_set_controls_expanded(win, true);
                return;
            }
            win->controlsDeadline = mw_now() + 4.0;
            mw_scale_control(control, true);
            if (which == 0) { // close
                char bundle[192];
                snprintf(bundle, sizeof(bundle), "%s", win->bundleID);
                mw_release_window(win, true);
                mw_remove_pending_for_bundle(bundle);
                mw_log("closed %s", bundle);
            } else if (which == 1) { // minimize
                mw_scale_control(control, false);
                if (win->open) {
                    win->savedX = win->x; win->savedY = win->y;
                    win->savedW = win->w; win->savedH = win->h;
                    win->open = false;
                    win->w = 100;
                    win->h = win->titleH;
                    mw_layout_window_geometry(win);
                } else {
                    win->open = true;
                    win->x = win->savedX; win->y = win->savedY;
                    win->w = win->savedW; win->h = win->savedH;
                    mw_layout_window_geometry(win);
                    mw_update_layers(win, false);
                }
                if (win->used && win->btnActive[which])
                    mw_scale_control(control, true);
                mw_bring_to_front(win);
            } else if (which == 2) { // zoom / unzoom
                mw_scale_control(control, false);
                if (!win->zoomed) {
                    win->zoomX = win->x; win->zoomY = win->y;
                    win->zoomW = win->w; win->zoomH = win->h;
                    MWCGRect screen = mw_screen_rect();
                    win->x = screen.x; win->y = screen.y;
                    win->w = screen.w; win->h = screen.h;
                    win->zoomed = true;
                } else {
                    win->x = win->zoomX; win->y = win->zoomY;
                    win->w = win->zoomW; win->h = win->zoomH;
                    win->zoomed = false;
                }
                win->open = true;
                mw_update_zoom_glyph(win);
                mw_layout_window_geometry(win);
                mw_update_layers(win, false);
                if (win->used && win->btnActive[which])
                    mw_scale_control(control, true);
                mw_bring_to_front(win);
            } else if (which == 3) { // rotate window orientation
                mw_scale_control(control, false);
                if (win->requestedOrientation == 3) win->requestedOrientation = 1;
                else win->requestedOrientation = 3;
                win->sceneOrientationSent = 0;
                mw_layout_window_geometry(win);
                mw_update_layers(win, false);
                if (win->used && win->btnActive[which])
                    mw_scale_control(control, true);
                mw_bring_to_front(win);
            }
        } else if (win->used) {
            // Keep the pressed scale while a layout action changed frames.
            mw_scale_control(control, true);
        }
    } else if (state == 0 || state >= 3) {
        if (win->btnActive[which]) {
            win->btnActive[which] = false;
            mw_scale_control(control, false);
        }
    }
}

// One pan recognizer on the window handles title-bar dragging and resizing
// from any edge or corner. Hit-testing against the original touch location
// decides the mode once, so the gesture never switches between drag and
// resize mid-flight.
static void mw_handle_window_pan(MWWindow *win)
{
    if (!win || !win->used || !r_is_objc_ptr(win->windowPan)) return;
    if (win->placement == MWWindowModeSplitTop ||
        win->placement == MWWindowModeSplitBottom ||
        win->placement == MWWindowModeSplitLeft ||
        win->placement == MWWindowModeSplitRight) {
        if (win->dragActive) {
            win->dragActive = false;
            win->dragMode = 0;
            win->dragDir = 0;
        }
        return;
    }
    uint64_t gesture = win->windowPan;
    int64_t state = (int64_t)r_msg2_main(gesture, "state", 0, 0, 0, 0);
    bool active = (state == 1 || state == 2);
    if (active && !win->dragActive) {
        MWCGPoint local = {0, 0};
        if (!mw_get_point(gesture, "locationInView:", win->window, &local)) {
            MWCGPoint ref = {0, 0};
            if (mw_get_point(gesture, "locationInView:", win->referenceView, &ref)) {
                local.x = ref.x - win->x;
                local.y = ref.y - win->y;
            }
        }
        win->dragActive = true;
        win->dragMode = 0;
        win->dragDir = 0;
        win->dragStartX = win->x;
        win->dragStartY = win->y;
        win->resizeStartX = win->x;
        win->resizeStartY = win->y;
        win->resizeStartW = win->w;
        win->resizeStartH = win->h;
        win->dragTouchStartX = local.x;
        win->dragTouchStartY = local.y;
        MWCGPoint refStart = {0, 0};
        if (mw_get_point(gesture, "locationInView:", win->referenceView, &refStart)) {
            win->dragTouchStartX = refStart.x;
            win->dragTouchStartY = refStart.y;
        } else {
            win->dragTouchStartX = win->x + local.x;
            win->dragTouchStartY = win->y + local.y;
        }

        double titleH = win->titleH > 0 ? win->titleH : 24;
        const double edge = 28.0;
        const double topEdge = 16.0;
        bool inControls = (local.y < titleH && local.x < 96.0);
        if (!inControls) {
            int dir = 0;
            if (local.x <= edge) dir |= MW_RESIZE_LEFT;
            if (local.x >= win->w - edge) dir |= MW_RESIZE_RIGHT;
            if (local.y >= win->h - edge) dir |= MW_RESIZE_BOTTOM;
            if (local.y <= topEdge) dir |= MW_RESIZE_TOP;
            if (dir != 0) {
                win->dragMode = 2;
                win->dragDir = dir;
            } else if (local.y < titleH) {
                win->dragMode = 1;
            }
        }
        if (win->dragMode != 0) mw_bring_to_front(win);
    } else if (state >= 3 || state == 0) {
        win->dragActive = false;
        win->dragMode = 0;
        win->dragDir = 0;
    }
    if (!win->used || !win->dragActive || state != 2 || win->dragMode == 0) return;

    MWCGPoint t = {0, 0};
    double dx = 0, dy = 0;
    bool got = false;
    if (mw_get_point(gesture, "translationInView:", win->referenceView, &t) ||
        mw_get_point(gesture, "translationInView:", 0, &t)) {
        dx = t.x;
        dy = t.y;
        got = true;
    } else {
        MWCGPoint loc = {0, 0};
        if (mw_get_point(gesture, "locationInView:", win->referenceView, &loc)) {
            dx = loc.x - win->dragTouchStartX;
            dy = loc.y - win->dragTouchStartY;
            got = true;
        }
    }
    if (!got) return;

    if (win->dragMode == 1) {
        win->x = win->dragStartX + dx;
        win->y = win->dragStartY + dy;
        mw_layout_window_geometry(win);
        return;
    }

    double minW = 160.0;
    double minH = win->titleH + 80.0;
    double nx = win->resizeStartX;
    double ny = win->resizeStartY;
    double nw = win->resizeStartW;
    double nh = win->resizeStartH;
    int dir = win->dragDir;
    if (dir & MW_RESIZE_LEFT) {
        nw = win->resizeStartW - dx;
        if (nw < minW) nw = minW;
        nx = win->resizeStartX + (win->resizeStartW - nw);
    } else if (dir & MW_RESIZE_RIGHT) {
        nw = win->resizeStartW + dx;
        if (nw < minW) nw = minW;
    }
    if (dir & MW_RESIZE_TOP) {
        nh = win->resizeStartH - dy;
        if (nh < minH) nh = minH;
        ny = win->resizeStartY + (win->resizeStartH - nh);
    } else if (dir & MW_RESIZE_BOTTOM) {
        nh = win->resizeStartH + dy;
        if (nh < minH) nh = minH;
    }
    win->x = nx;
    win->y = ny;
    win->w = nw;
    win->h = nh;
    mw_layout_window_geometry(win);
}

static void mw_tick_window(MWWindow *win, double now)
{
    if (!win || !win->used) return;
    uint64_t scene = win->scene;
    if (!r_is_objc_ptr(scene)) return;

    // Drop the window if the app exited; give a freshly launched suspended
    // app a few seconds to finish starting. Also retry the RBS assertion once
    // the PID becomes visible.
    if (now - win->lastAppCheck >= 0.5) {
        win->lastAppCheck = now;
        uint64_t app = mw_application_for_bundle(win->bundleID);
        if (app && !win->assertion) {
            int pid = mw_app_pid(app);
            if (pid > 0) {
                win->assertion = mw_acquire_assertion(pid);
                mw_resume_app_pid(pid);
            }
        }
        bool running = app && mw_app_is_running(app);
        if (!running && now - win->createdAt > 5.0) {
            char bundle[192];
            snprintf(bundle, sizeof(bundle), "%s", win->bundleID);
            mw_log("app exited: %s", bundle);
            mw_release_window(win, false);
            mw_remove_pending_for_bundle(bundle);
            return;
        }
    }

    // Only update scene settings when the scene actually leaves the foreground.
    // Blindly re-sending updateSettings every tick makes iOS 27 flash/blink the
    // hosted app content.
    if (now - win->lastWake >= 0.4) {
        win->lastWake = now;
        if (mw_scene_needs_wake(scene)) mw_wake_scene(scene);
    }

    if (now - win->lastLayerCheck >= 0.25) {
        win->lastLayerCheck = now;
        mw_update_layers(win, false);
    }

    if (win->windowPan) mw_handle_window_pan(win);
    if (!win->used) return;
    if (!win->controlsExpanded) {
        if (win->pillGesture) mw_handle_pill_gesture(win, win->pillGesture);
        if (!win->used) return;
    } else {
        if (win->pillDismissButton &&
            mw_msg_bool(win->pillDismissButton, "isHighlighted")) {
            mw_set_controls_expanded(win, false);
        }
        if (!win->used) return;
        if (!win->controlsExpanded) {
            if (win->pillGesture) mw_handle_pill_gesture(win, win->pillGesture);
            if (!win->used) return;
        } else {
            if (win->btnClose) mw_handle_gesture_state(win, win->btnClose, 0);
            if (!win->used) return;
            if (win->btnMin) mw_handle_gesture_state(win, win->btnMin, 1);
            if (!win->used) return;
            if (win->btnMax) mw_handle_gesture_state(win, win->btnMax, 2);
            if (!win->used) return;
            if (win->btnRotate) mw_handle_gesture_state(win, win->btnRotate, 3);
            if (!win->used) return;
        }
    }
    if (win->used && win->controlsExpanded && now >= win->controlsDeadline &&
        !win->btnActive[0] && !win->btnActive[1] && !win->btnActive[2] && !win->btnActive[3]) {
        mw_set_controls_expanded(win, false);
    }
}

static void mw_tick_split_rotation(double now)
{
    if (now - g_lastSplitRotationCheck < 0.2) return;
    g_lastSplitRotationCheck = now;
    MWCGRect screen = mw_screen_rect();
    bool landscape = mw_device_is_landscape();
    bool changed = fabs(screen.w - g_lastSplitScreenW) > 1.0 ||
                   fabs(screen.h - g_lastSplitScreenH) > 1.0 ||
                   landscape != g_lastSplitLandscape;
    g_lastSplitScreenW = screen.w;
    g_lastSplitScreenH = screen.h;
    g_lastSplitLandscape = landscape;
    if (!changed || !g_splitActive) return;
    bool flipAxis = g_splitLandscape != landscape;
    for (int i = 0; i < MW_MAX_WINDOWS; i++) {
        MWWindow *win = &g_windows[i];
        if (!win->used) continue;
        int p = win->placement;
        if (p != MWWindowModeSplitTop && p != MWWindowModeSplitBottom &&
            p != MWWindowModeSplitLeft && p != MWWindowModeSplitRight) continue;
        if (flipAxis) {
            if (p == MWWindowModeSplitTop) p = MWWindowModeSplitLeft;
            else if (p == MWWindowModeSplitBottom) p = MWWindowModeSplitRight;
            else if (p == MWWindowModeSplitLeft) p = MWWindowModeSplitTop;
            else if (p == MWWindowModeSplitRight) p = MWWindowModeSplitBottom;
            win->placement = p;
        }
        if (p == MWWindowModeSplitTop || p == MWWindowModeSplitBottom) {
            double h = screen.h / 2.0;
            win->x = screen.x;
            win->w = screen.w;
            win->h = h;
            win->y = (p == MWWindowModeSplitBottom) ? screen.y + screen.h - h : screen.y;
        } else {
            double w = screen.w / 2.0;
            win->y = screen.y;
            win->h = screen.h;
            win->w = w;
            win->x = (p == MWWindowModeSplitRight) ? screen.x + screen.w - w : screen.x;
        }
        win->zoomed = false;
        win->open = true;
        win->scaleMode = true;
        win->sceneOrientationSent = 0;
        mw_layout_window_geometry(win);
        mw_update_layers(win, false);
    }
    mw_update_split_group();
    mw_log("split reflow landscape=%d flip=%d screen=%.0fx%.0f", landscape, flipAxis, screen.w, screen.h);
}

static void mw_tick_switcher(double now)
{
    if (now - g_lastSwitcherCheck < 0.08) return;
    g_lastSwitcherCheck = now;
    uint64_t view = mw_switcher_view_if_visible();
    if (!view) view = mw_expose_view_if_visible();
    if (!view) {
        g_switcherClosingAfterSplit = false;
        if (r_is_objc_ptr(g_splitCardView)) mw_switcher_clear_split_card();
        if (g_switcherHidWindows) {
            g_switcherHidWindows = false;
            g_switcherRestorePending = true;
            g_switcherRestoreAt = now + 0.12;
        }
        mw_switcher_clear_highlight();
        g_switcherTriggered = false;
        g_switcherDragging = false;
        g_switcherSourceBundle[0] = '\0';
        g_switcherSourceScene[0] = '\0';
        if (g_switcherRestorePending && now >= g_switcherRestoreAt) {
            g_switcherRestorePending = false;
            char front[192] = {0};
            mw_frontmost_bundle(front, sizeof(front));
            bool isSplit = g_splitActive &&
                (strcmp(front, g_splitBundleA) == 0 || strcmp(front, g_splitBundleB) == 0);
            if (!g_splitActive || isSplit) {
                mw_switcher_restore_split_windows();
            } else {
                // Going Home or taking a screenshot parks the split in the
                // switcher instead of popping its windows back up.
                g_splitBackgrounded = true;
            }
        }
        if (g_splitBackgrounded) {
            char front[192] = {0};
            mw_frontmost_bundle(front, sizeof(front));
            if (g_splitActive &&
                (strcmp(front, g_splitBundleA) == 0 || strcmp(front, g_splitBundleB) == 0)) {
                mw_switcher_restore_split_windows();
            }
        }
        return;
    }

    if (g_splitPickActive) mw_split_pick_cleanup();
    g_switcherRestorePending = false;
    if (!g_switcherClosingAfterSplit && !g_switcherHidWindows) {
        mw_set_all_windows_hidden_for_switcher(true);
        g_switcherHidWindows = true;
        g_splitBackgrounded = false;
    }
    if (g_switcherView != view) {
        mw_switcher_clear_highlight();
        if (g_switcherView && g_switcherRecognizer)
            mw_remove_gesture(g_switcherView, g_switcherRecognizer);
        mw_release(g_switcherRecognizer);
        mw_release(g_switcherView);
        g_switcherView = view; // take ownership of the +1 from mw_switcher_view_if_visible
        g_switcherRecognizer = 0;
        g_switcherTriggered = false;
        g_switcherDragging = false;
        g_switcherSourceBundle[0] = '\0';
        g_switcherSourceScene[0] = '\0';
        uint64_t cls = r_class("UILongPressGestureRecognizer");
        if (cls) {
            uint64_t alloc = r_msg2_main(cls, "alloc", 0, 0, 0, 0);
            uint64_t action = r_sel("setNeedsLayout");
            if (alloc && action) {
                uint64_t rec = r_msg2_main(alloc, "initWithTarget:action:",
                                           view, action, 0, 0);
                if (rec) {
                    mw_set_double(rec, "setMinimumPressDuration:", 0.45);
                    // Keep tracking after recognition so the held card can be
                    // dragged across the switcher onto another app card.
                    mw_set_double(rec, "setAllowableMovement:", 10000.0);
                    mw_set_bool(rec, "setCancelsTouchesInView:", true);
                    mw_set_bool(rec, "setDelaysTouchesBegan:", false);
                    mw_set_bool(rec, "setDelaysTouchesEnded:", false);
                    if (r_responds_main(view, "addGestureRecognizer:"))
                        r_msg2_main(view, "addGestureRecognizer:", rec, 0, 0, 0);
                    g_switcherRecognizer = rec;
                }
            }
        }
    } else {
        mw_release(view); // already tracking this view
    }

    if (g_switcherClosingAfterSplit) return;
    if (g_splitActive) {
        mw_switcher_show_split_card(g_switcherView);
        if (r_is_objc_ptr(g_splitCardTap)) {
            int64_t tapState = (int64_t)r_msg2_main(g_splitCardTap, "state", 0, 0, 0, 0);
            if (tapState == 3) {
                mw_log("split card tapped while switcher open");
                g_switcherClosingAfterSplit = true;
                mw_switcher_restore_split_windows();
                mw_switcher_clear_split_card();
                mw_switcher_clear_highlight();
                g_switcherTriggered = false;
                g_switcherDragging = false;
                g_switcherSourceBundle[0] = '\0';
                g_switcherSourceScene[0] = '\0';
                mw_dismiss_switcher();
                mw_press_home_forced();
                return;
            }
        }
    } else if (r_is_objc_ptr(g_splitCardView)) {
        mw_switcher_clear_split_card();
    }

    if (!g_switcherRecognizer) return;
    int64_t state = (int64_t)r_msg2_main(g_switcherRecognizer, "state", 0, 0, 0, 0);
    if (state == 1) {
        if (g_switcherTriggered) return;
        g_switcherTriggered = true;
        g_switcherDragging = false;
        g_switcherSourceBundle[0] = '\0';
        g_switcherSourceScene[0] = '\0';
        MWCGPoint pt = {0, 0};
        if (!mw_get_point(g_switcherRecognizer, "locationInView:", g_switcherView, &pt)) return;
        uint64_t hit = 0;
        char bundle[192] = {0}, sceneID[256] = {0};
        if (!mw_switcher_hit_app(pt, &hit, bundle, sizeof(bundle),
                                 sceneID, sizeof(sceneID))) {
            return;
        }
        snprintf(g_switcherSourceBundle, sizeof(g_switcherSourceBundle), "%s", bundle);
        snprintf(g_switcherSourceScene, sizeof(g_switcherSourceScene), "%s", sceneID);
        g_switcherDragging = true;
        return;
    }
    if (state == 2) {
        if (!g_switcherDragging || !g_switcherSourceBundle[0]) return;
        MWCGPoint pt = {0, 0};
        if (!mw_get_point(g_switcherRecognizer, "locationInView:", g_switcherView, &pt)) return;
        uint64_t hit = 0;
        char bundle[192] = {0}, sceneID[256] = {0};
        if (!mw_switcher_hit_app(pt, &hit, bundle, sizeof(bundle),
                                 sceneID, sizeof(sceneID)) ||
            strcmp(bundle, g_switcherSourceBundle) == 0) {
            mw_switcher_clear_highlight();
            return;
        }
        if (strcmp(bundle, g_switcherTargetBundle) != 0)
            mw_switcher_update_highlight(hit, bundle);
        return;
    }
    if (state == 3) {
        bool split = false;
        if (g_switcherDragging && g_switcherSourceBundle[0]) {
            MWCGPoint pt = {0, 0};
            uint64_t hit = 0;
            char targetBundle[192] = {0}, targetScene[256] = {0};
            if (mw_get_point(g_switcherRecognizer, "locationInView:", g_switcherView, &pt) &&
                mw_switcher_hit_app(pt, &hit, targetBundle, sizeof(targetBundle),
                                    targetScene, sizeof(targetScene)) &&
                strcmp(targetBundle, g_switcherSourceBundle) != 0) {
                split = mw_switcher_open_split(g_switcherSourceBundle, g_switcherSourceScene,
                                               targetBundle, targetScene);
            }
            if (!split) {
                char sourceBundle[192];
                char sourceScene[256];
                snprintf(sourceBundle, sizeof(sourceBundle), "%s", g_switcherSourceBundle);
                snprintf(sourceScene, sizeof(sourceScene), "%s", g_switcherSourceScene);
                uint64_t app = mw_application_for_bundle(sourceBundle);
                if (!app || !mw_app_is_running(app)) {
                    mw_log("switcher app not running: %s", sourceBundle);
                } else if (mw_create_window(sourceBundle,
                                            sourceScene[0] ? sourceScene : NULL,
                                            0, -1, 0)) {
                    split = true;
                }
            }
        }
        mw_switcher_clear_highlight();
        bool acted = split;
        g_switcherTriggered = false;
        g_switcherDragging = false;
        g_switcherSourceBundle[0] = '\0';
        g_switcherSourceScene[0] = '\0';
        if (acted) mw_dismiss_switcher();
        return;
    }
    if (state == 0 || state == 4 || state == 5 || state >= 6) {
        mw_switcher_clear_highlight();
        g_switcherTriggered = false;
        g_switcherDragging = false;
        g_switcherSourceBundle[0] = '\0';
        g_switcherSourceScene[0] = '\0';
    }
}

bool mw_start(void)
{
    if (!mw_sync_session()) return false;
    g_started = true;
    mw_shortcuts_install();
    mw_log("started (pid=%d windows=%d)", g_sessionPid, mw_window_count_internal());
    return true;
}

bool mw_tick(void)
{
    if (!g_started) return true;
    if (!mw_sync_session()) return true;
    double now = mw_now();
    mw_process_pending(now);
    mw_shortcuts_scan(now);
    mw_tick_split_pick(now);
    mw_tick_split_rotation(now);
    mw_tick_split_injection(now);
    mw_tick_switcher(now);
    for (int i = 0; i < MW_MAX_WINDOWS; i++) {
        if (g_windows[i].used) mw_tick_window(&g_windows[i], now);
    }
    return true;
}

void mw_stop(void)
{
    if (!mw_sync_session()) {
        mw_local_forget();
        g_started = false;
        return;
    }
    mw_split_pick_cleanup();
    mw_switcher_clear_split_card();
    mw_switcher_clear_highlight();
    g_switcherHidWindows = false;
    g_switcherRestorePending = false;
    g_splitBackgrounded = false;
    if (g_switcherView && g_switcherRecognizer)
        mw_remove_gesture(g_switcherView, g_switcherRecognizer);
    mw_release(g_switcherRecognizer);
    mw_release(g_switcherView);
    g_switcherView = 0;
    g_switcherRecognizer = 0;
    g_switcherTriggered = false;
    g_switcherDragging = false;
    g_switcherSourceBundle[0] = '\0';
    g_switcherSourceScene[0] = '\0';
    memset(g_pending, 0, sizeof(g_pending));
    for (int i = 0; i < MW_MAX_WINDOWS; i++) {
        if (g_windows[i].used) mw_release_window(&g_windows[i], true);
    }
    mw_shortcuts_uninstall();
    g_windowsHidden = false;
    g_started = false;
    mw_log("stopped");
}

void mw_forget(void)
{
    mw_local_forget();
}

bool mw_open_app(const char *bundleID, const char *sceneID)
{
    return mw_open_app_mode(bundleID, sceneID, MWWindowModeFloating, -1, 0);
}

bool mw_open_app_mode(const char *bundleID, const char *sceneID,
                      int mode, int scaleOverride, int orientation)
{
    if (!bundleID || !bundleID[0]) return false;
    if (!mw_sync_session()) return false;
    mode = mw_resolve_window_mode(mode);
    MWWindow *existing = mw_window_for_bundle(bundleID);
    if (existing) {
        if (mode != MWWindowModeFloating) mw_apply_window_placement(existing, mode);
        if (scaleOverride >= 0) {
            existing->scaleMode = scaleOverride != 0;
            mw_layout_window_geometry(existing);
        }
        if (orientation >= 1 && orientation <= 4) {
            existing->requestedOrientation = orientation;
            existing->sceneOrientationSent = 0;
            mw_layout_window_geometry(existing);
        }
        mw_set_bool(existing->window, "setHidden:", false);
        mw_set_double(existing->window, "setAlpha:", g_switcherHidWindows ? 0.0 : 1.0);
        if (g_windowsHidden) {
            g_windowsHidden = false;
            mw_set_windows_hidden(false);
        }
        mw_bring_to_front(existing);
        return true;
    }
    uint64_t app = mw_application_for_bundle(bundleID);
    bool running = app && mw_app_is_running(app);
    if (running) {
        if (mw_create_window(bundleID, sceneID, mode, scaleOverride, orientation)) return true;
        mw_queue_open(bundleID, sceneID, mode, scaleOverride, orientation);
        return true;
    }
    if (!mw_launch_app_suspended(bundleID)) return false;
    mw_queue_open(bundleID, sceneID, mode, scaleOverride, orientation);
    return true;
}

bool mw_begin_split_target(const char *bundleID, const char *sceneID)
{
#if !MW_SPLITS_ENABLED
    (void)bundleID; (void)sceneID;
    return false;
#else
    if (!bundleID || !bundleID[0] || !mw_sync_session()) return false;
    if (!mw_split_pick_start(bundleID, sceneID)) return false;
    mw_return_to_home();
    mw_log("split pick armed for %s", bundleID);
    return true;
#endif
}

void mw_cancel_split_target(void)
{
    if (!mw_sync_session()) return;
    mw_split_pick_cleanup();
}

bool mw_rotate_window(const char *bundleID)
{
    if (!bundleID || !bundleID[0] || !mw_sync_session()) return false;
    MWWindow *win = mw_window_for_bundle(bundleID);
    if (!win) return false;
    win->requestedOrientation = (win->requestedOrientation == 3) ? 1 : 3;
    win->sceneOrientationSent = 0;
    mw_layout_window_geometry(win);
    mw_update_layers(win, false);
    return true;
}

bool mw_set_windows_hidden(bool hidden)
{
    if (!mw_sync_session()) return false;
    g_windowsHidden = hidden;
    for (int i = 0; i < MW_MAX_WINDOWS; i++) {
        if (!g_windows[i].used || !g_windows[i].window) continue;
        mw_set_bool(g_windows[i].window, "setHidden:", hidden);
    }
    return true;
}

bool mw_windows_hidden(void)
{
    return g_windowsHidden;
}

bool mw_return_to_home(void)
{
    if (!mw_sync_session()) return false;
    uint64_t appCls = r_class("UIApplication");
    uint64_t app = appCls ? r_msg2_main(appCls, "sharedApplication", 0, 0, 0, 0) : 0;
    if (!r_is_objc_ptr(app)) return false;

    // Pressing Home while the Home Screen is already showing jumps to the
    // first page. Skip the press when SpringBoard is already frontmost.
    if (r_responds_main(app, "_accessibilityFrontMostApplication")) {
        uint64_t front = mw_msg_object(app, "_accessibilityFrontMostApplication");
        if (!r_is_objc_ptr(front)) return true;
        char bundle[128] = {0};
        uint64_t bid = mw_msg_object(front, "bundleIdentifier");
        if (mw_read_string(bid, bundle, sizeof(bundle)) &&
            strcmp(bundle, "com.apple.springboard") == 0) {
            return true;
        }
    }

    static const char *sels[] = {
        "_simulateHomeButtonPress",
        "_simulateHomeButtonPressWithCompletion:",
        "_handleGotoHomeScreenShortcut:",
        "_handleHomeButton", NULL
    };
    for (int i = 0; sels[i]; i++) {
        if (!r_responds_main(app, sels[i])) continue;
        r_msg2_main(app, sels[i], 0, 0, 0, 0);
        return true;
    }
    return false;
}

bool mw_close_all_windows(void)
{
    if (!mw_sync_session()) return false;
    memset(g_pending, 0, sizeof(g_pending));
    for (int i = 0; i < MW_MAX_WINDOWS; i++) {
        if (g_windows[i].used) mw_release_window(&g_windows[i], true);
    }
    return true;
}

int mw_window_count(void)
{
    if (!mw_sync_session()) return 0;
    return mw_window_count_internal();
}
