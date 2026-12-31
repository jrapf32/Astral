//
//  gravitylite.m
//  RemoteCall-only core port of Julio Verne's Gravity tweak.
//


#import "CHome.h"
#import "CHInternal.h"
#import <Foundation/Foundation.h>
#import <math.h>
#import <stdio.h>
#import <stdlib.h>
#import <string.h>
#import <time.h>
#import <unistd.h>

typedef struct {
    double a;
    double b;
    double c;
    double d;
    double tx;
    double ty;
} GL_CGAffineTransform;

typedef struct {
    double x;
    double y;
    double w;
    double h;
} GL_CGRect;

typedef struct {
    double x;
    double y;
} GL_CGPoint;

typedef struct {
    double top;
    double left;
    double bottom;
    double right;
} GL_UIEdgeInsets;

// Up to 64 collected pages, a separately resolved current page, the Dock and
// the live Control Center capture.
enum { GL_GROUP_CAP = 68 };
static uint64_t s_gravity_ptrs[GL_GROUP_CAP];
static volatile int s_gravity_ptr_count = 0;
static volatile bool s_gravity_animation_active = false;
static double s_gravity_magnitude = 1.0;
static double s_gravity_angle = M_PI_2;
static int s_gravity_last_device_orientation = 1;
// Control Center is captured lazily while it is presented. SpringBoard has a
// single Gravity session, so the active settings can live here for the poll
// callback to reuse when the overlay opens.
static CHGravityConfig s_cc_config;
static bool s_cc_enabled = false;
static bool s_cc_presented = false;
static int s_cc_attempts = 0;
static double s_cc_last_attempt = 0.0;
static const uint64_t kGravityLiteOverlayTag = 0x47524156ULL; // "GRAV"
static const double kGravityLiteSnapshotScale = 1.22;

static double gl_monotonic_seconds(void)
{
    struct timespec ts = {0, 0};
    if (clock_gettime(CLOCK_MONOTONIC, &ts) != 0) return 0.0;
    return (double)ts.tv_sec + (double)ts.tv_nsec / 1000000000.0;
}

static uint64_t gl_safe_msg(uint64_t obj, const char *selName,
                            uint64_t a0, uint64_t a1, uint64_t a2, uint64_t a3)
{
    if (!r_is_objc_ptr(obj) || !selName) return 0;
    if (!r_responds_main(obj, selName)) return 0;
    return r_msg2_main(obj, selName, a0, a1, a2, a3);
}

static uint64_t gl_icon_controller(void)
{
    uint64_t cls = r_class("SBIconController");
    if (!r_is_objc_ptr(cls)) return 0;
    return r_msg2(cls, "sharedInstance", 0, 0, 0, 0);
}

static uint64_t gl_icon_manager(uint64_t ctrl)
{
    return gl_safe_msg(ctrl, "iconManager", 0, 0, 0, 0);
}

static uint64_t gl_root_folder_controller(uint64_t ctrl, uint64_t mgr);

static uint64_t gl_dock_list_view(uint64_t ctrl, uint64_t mgr)
{
    uint64_t rootFC = gl_root_folder_controller(ctrl, mgr);
    uint64_t rootView = r_is_objc_ptr(rootFC)
        ? gl_safe_msg(rootFC, "rootFolderView", 0, 0, 0, 0) : 0;
    if (!r_is_objc_ptr(rootView) && r_is_objc_ptr(rootFC))
        rootView = gl_safe_msg(rootFC, "folderView", 0, 0, 0, 0);
    uint64_t roots[] = { rootView, rootFC, mgr, ctrl };
    const char *sels[] = {
        "dockListView", "dockIconListView", "externalDockListView",
        "externalDockIconListView", NULL
    };
    for (int r = 0; r < 4; r++) {
        uint64_t root = roots[r];
        if (!r_is_objc_ptr(root)) continue;
        for (int i = 0; sels[i]; i++) {
            uint64_t dock = gl_safe_msg(root, sels[i], 0, 0, 0, 0);
            if (r_is_objc_ptr(dock)) return dock;
        }
    }
    return 0;
}

static uint64_t gl_dock_list_view_legacy(uint64_t ctrl, uint64_t mgr)
{
    uint64_t dock = gl_safe_msg(mgr, "dockListView", 0, 0, 0, 0);
    if (!r_is_objc_ptr(dock)) dock = gl_safe_msg(ctrl, "dockListView", 0, 0, 0, 0);
    return dock;
}

static uint64_t gl_dock_list_view_for_path(uint64_t ctrl, uint64_t mgr, bool useIOS26Path)
{
    return useIOS26Path ? gl_dock_list_view(ctrl, mgr) : gl_dock_list_view_legacy(ctrl, mgr);
}

static uint64_t gl_current_root_list_view(uint64_t ctrl, uint64_t mgr);

static uint64_t gl_state_key(void)
{
    return r_sel("cyanideGravityLiteState");
}

static uint64_t gl_get_state(uint64_t ctrl)
{
    uint64_t key = gl_state_key();
    if (!r_is_objc_ptr(ctrl) || !key) return 0;
    return r_dlsym_call(R_TIMEOUT, "objc_getAssociatedObject",
                        ctrl, key, 0, 0, 0, 0, 0, 0);
}

static void gl_set_state(uint64_t ctrl, uint64_t state)
{
    uint64_t key = gl_state_key();
    if (!r_is_objc_ptr(ctrl) || !key) return;
    r_dlsym_call(R_TIMEOUT, "objc_setAssociatedObject",
                 ctrl, key, state, state ? 1 : 0, 0, 0, 0, 0);
}

static uint64_t gl_new_remote(const char *className)
{
    uint64_t cls = r_class(className);
    if (!r_is_objc_ptr(cls)) return 0;
    return r_msg2(cls, "new", 0, 0, 0, 0);
}

static void gl_release(uint64_t obj)
{
    if (r_is_objc_ptr(obj)) r_msg2(obj, "release", 0, 0, 0, 0);
}

static uint64_t gl_key(const char *s)
{
    return r_nsstr_retained(s);
}

static int gl_remote_ios_major(void)
{
    uint64_t uid = r_class("UIDevice");
    uint64_t device = r_is_objc_ptr(uid) ? r_msg2(uid, "currentDevice", 0, 0, 0, 0) : 0;
    uint64_t version = r_is_objc_ptr(device) ? gl_safe_msg(device, "systemVersion", 0, 0, 0, 0) : 0;
    char buf[32] = {0};
    if (!r_read_nsstring(version, buf, sizeof(buf))) return 0;
    int major = atoi(buf);
    return major > 0 ? major : 0;
}

static void gl_dict_set(uint64_t dict, const char *key, uint64_t value)
{
    if (!r_is_objc_ptr(dict) || !r_is_objc_ptr(value)) return;
    uint64_t k = gl_key(key);
    if (!r_is_objc_ptr(k)) return;
    r_msg2(dict, "setObject:forKey:", value, k, 0, 0);
    gl_release(k);
}

static uint64_t gl_dict_get(uint64_t dict, const char *key)
{
    if (!r_is_objc_ptr(dict)) return 0;
    uint64_t k = gl_key(key);
    if (!r_is_objc_ptr(k)) return 0;
    uint64_t value = r_msg2(dict, "objectForKey:", k, 0, 0, 0);
    gl_release(k);
    return value;
}

static void gl_array_add(uint64_t array, uint64_t obj)
{
    if (!r_is_objc_ptr(array) || !r_is_objc_ptr(obj)) return;
    r_msg2(array, "addObject:", obj, 0, 0, 0);
}

static uint64_t gl_array_count(uint64_t array)
{
    if (!r_is_objc_ptr(array)) return 0;
    return r_msg2(array, "count", 0, 0, 0, 0);
}

static uint64_t gl_array_object(uint64_t array, uint64_t index)
{
    if (!r_is_objc_ptr(array)) return 0;
    return r_msg2(array, "objectAtIndex:", index, 0, 0, 0);
}

static uint64_t gl_subviews(uint64_t view)
{
    return gl_safe_msg(view, "subviews", 0, 0, 0, 0);
}

static bool gl_ptr_seen(uint64_t ptr, const uint64_t *items, int count)
{
    for (int i = 0; i < count; i++) {
        if (items[i] == ptr) return true;
    }
    return false;
}

static void gl_set_double(uint64_t obj, const char *selName, double value)
{
    if (!r_is_objc_ptr(obj) || !r_responds_main(obj, selName)) return;
    r_msg2_main_raw(obj, selName,
                    &value, sizeof(value),
                    NULL, 0, NULL, 0, NULL, 0);
}

static void gl_set_bool(uint64_t obj, const char *selName, bool value)
{
    if (!r_is_objc_ptr(obj) || !r_responds_main(obj, selName)) return;
    uint8_t v = value ? 1 : 0;
    r_msg2_main_raw(obj, selName,
                    &v, sizeof(v),
                    NULL, 0, NULL, 0, NULL, 0);
}

static void gl_set_integer(uint64_t obj, const char *selName, uint64_t value)
{
    if (!r_is_objc_ptr(obj) || !r_responds_main(obj, selName)) return;
    r_msg2_main(obj, selName, value, 0, 0, 0);
}

static uint64_t gl_get_integer(uint64_t obj, const char *selName)
{
    if (!r_is_objc_ptr(obj) || !r_responds_main(obj, selName)) return 0;
    return r_msg2_main(obj, selName, 0, 0, 0, 0);
}

static bool gl_get_rect(uint64_t obj, const char *selName, GL_CGRect *out)
{
    if (!r_is_objc_ptr(obj) || !selName || !out || !r_responds_main(obj, selName)) return false;
    memset(out, 0, sizeof(*out));
    return r_msg2_main_struct_ret(obj, selName,
                                  out, sizeof(*out),
                                  NULL, 0, NULL, 0, NULL, 0, NULL, 0);
}

static void gl_set_rect(uint64_t obj, const char *selName, GL_CGRect rect)
{
    if (!r_is_objc_ptr(obj) || !selName || !r_responds_main(obj, selName)) return;
    r_msg2_main_raw(obj, selName,
                    &rect, sizeof(rect),
                    NULL, 0, NULL, 0, NULL, 0);
}

static uint64_t gl_value_with_rect(GL_CGRect rect)
{
    uint64_t cls = r_class("NSValue");
    if (!r_is_objc_ptr(cls)) return 0;
    return r_msg2_main_raw(cls, "valueWithCGRect:",
                           &rect, sizeof(rect),
                           NULL, 0, NULL, 0, NULL, 0);
}

static bool gl_rect_from_value(uint64_t value, GL_CGRect *out)
{
    if (!r_is_objc_ptr(value) || !out) return false;
    memset(out, 0, sizeof(*out));
    return r_msg2_main_struct_ret(value, "CGRectValue",
                                  out, sizeof(*out),
                                  NULL, 0, NULL, 0, NULL, 0, NULL, 0);
}

static bool gl_rect_valid(GL_CGRect rect)
{
    return rect.w > 1.0 && rect.h > 1.0;
}

static GL_CGRect gl_rect_intersection(GL_CGRect a, GL_CGRect b)
{
    double x1 = fmax(a.x, b.x);
    double y1 = fmax(a.y, b.y);
    double x2 = fmin(a.x + a.w, b.x + b.w);
    double y2 = fmin(a.y + a.h, b.y + b.h);
    if (x2 <= x1 || y2 <= y1) return (GL_CGRect){0};
    return (GL_CGRect){x1, y1, x2 - x1, y2 - y1};
}

static bool gl_rect_overlaps_bounds(GL_CGRect rect, GL_CGRect bounds)
{
    double maxX = rect.x + rect.w;
    double maxY = rect.y + rect.h;
    return maxX > 1.0 &&
           maxY > 1.0 &&
           rect.x < bounds.w - 1.0 &&
           rect.y < bounds.h - 1.0;
}

static GL_CGRect gl_rect_scale_about_center(GL_CGRect rect, double scale)
{
    if (scale <= 0.0) return rect;
    double newW = rect.w * scale;
    double newH = rect.h * scale;
    rect.x -= (newW - rect.w) * 0.5;
    rect.y -= (newH - rect.h) * 0.5;
    rect.w = newW;
    rect.h = newH;
    return rect;
}

static uint64_t gl_view_window(uint64_t view)
{
    return gl_safe_msg(view, "window", 0, 0, 0, 0);
}

static bool gl_convert_rect_to_view(uint64_t view,
                                    GL_CGRect rect,
                                    uint64_t targetView,
                                    GL_CGRect *out)
{
    if (!r_is_objc_ptr(view) || !out || !r_responds_main(view, "convertRect:toView:")) return false;
    uint64_t target = targetView;
    memset(out, 0, sizeof(*out));
    return r_msg2_main_struct_ret(view, "convertRect:toView:",
                                  out, sizeof(*out),
                                  &rect, sizeof(rect),
                                  &target, sizeof(target),
                                  NULL, 0, NULL, 0);
}

static bool gl_view_is_hidden(uint64_t view)
{
    if (!r_is_objc_ptr(view)) return true;
    if (r_responds_main(view, "isHidden") &&
        (r_msg2_main(view, "isHidden", 0, 0, 0, 0) & 0xff) != 0) return true;
    return false;
}

static bool gl_class_name_contains(uint64_t obj, const char *needle)
{
    if (!r_is_objc_ptr(obj) || !needle || !needle[0]) return false;
    char cls[192] = {0};
    ch_read_class_name(obj, cls, sizeof(cls));
    if (!cls[0] || strcmp(cls, "<none>") == 0) return false;
    return strstr(cls, needle) != NULL;
}

static bool gl_view_is_decorative(uint64_t view)
{
    if (!r_is_objc_ptr(view)) return false;
    char cls[192] = {0};
    ch_read_class_name(view, cls, sizeof(cls));
    if (!cls[0] || strcmp(cls, "<none>") == 0) return false;
    static const char *parts[] = {
        "Background", "Shadow", "Dimming", "Separator", "Gravity",
        "PageControl", "ScrollIndicator", "Wallpaper", "Dock", NULL
    };
    for (int i = 0; parts[i]; i++) {
        if (strstr(cls, parts[i]) != NULL) return true;
    }
    return false;
}

static bool gl_view_is_widget(uint64_t view)
{
    if (!r_is_objc_ptr(view)) return false;
    if (gl_view_is_decorative(view)) return false;
    if (gl_class_name_contains(view, "Widget")) return true;
    uint64_t icon = gl_safe_msg(view, "icon", 0, 0, 0, 0);
    if (!r_is_objc_ptr(icon)) return false;
    if (gl_class_name_contains(icon, "Widget")) return true;
    if (r_responds_main(icon, "isWidgetIcon") &&
        (r_msg2_main(icon, "isWidgetIcon", 0, 0, 0, 0) & 0xff) != 0) {
        return true;
    }
    return false;
}

static bool gl_view_has_visible_window_rect(uint64_t view)
{
    uint64_t window = gl_view_window(view);
    if (!r_is_objc_ptr(window) || gl_view_is_hidden(view)) return false;

    GL_CGRect bounds;
    GL_CGRect windowBounds;
    GL_CGRect inWindow;
    if (!gl_get_rect(view, "bounds", &bounds) || !gl_rect_valid(bounds)) return false;
    if (!gl_get_rect(window, "bounds", &windowBounds) || !gl_rect_valid(windowBounds)) return false;
    if (!gl_convert_rect_to_view(view, bounds, window, &inWindow) || !gl_rect_valid(inWindow)) return false;

    double maxX = inWindow.x + inWindow.w;
    double maxY = inWindow.y + inWindow.h;
    return maxX > 1.0 &&
           maxY > 1.0 &&
           inWindow.x < windowBounds.w - 1.0 &&
           inWindow.y < windowBounds.h - 1.0;
}

static void gl_reset_transform(uint64_t view)
{
    if (!r_is_objc_ptr(view) || !r_responds_main(view, "setTransform:")) return;
    GL_CGAffineTransform t = { 1.0, 0.0, 0.0, 1.0, 0.0, 0.0 };
    r_msg2_main_raw(view, "setTransform:",
                    &t, sizeof(t),
                    NULL, 0, NULL, 0, NULL, 0);
}

static bool gl_get_transform(uint64_t view, GL_CGAffineTransform *out)
{
    if (!r_is_objc_ptr(view) || !out || !r_responds_main(view, "transform")) return false;
    memset(out, 0, sizeof(*out));
    return r_msg2_main_struct_ret(view, "transform",
                                  out, sizeof(*out),
                                  NULL, 0, NULL, 0, NULL, 0, NULL, 0);
}

static bool gl_transform_is_identity(GL_CGAffineTransform t)
{
    return fabs(t.a - 1.0) < 0.0001 && fabs(t.b) < 0.0001 &&
           fabs(t.c) < 0.0001 && fabs(t.d - 1.0) < 0.0001 &&
           fabs(t.tx) < 0.0001 && fabs(t.ty) < 0.0001;
}

static uint64_t gl_value_with_transform(GL_CGAffineTransform transform)
{
    uint64_t cls = r_class("NSValue");
    if (!r_is_objc_ptr(cls)) return 0;
    return r_msg2_main_raw(cls, "valueWithCGAffineTransform:",
                           &transform, sizeof(transform),
                           NULL, 0, NULL, 0, NULL, 0);
}

static bool gl_transform_from_value(uint64_t value, GL_CGAffineTransform *out)
{
    if (!r_is_objc_ptr(value) || !out) return false;
    memset(out, 0, sizeof(*out));
    return r_msg2_main_struct_ret(value, "CGAffineTransformValue",
                                  out, sizeof(*out),
                                  NULL, 0, NULL, 0, NULL, 0, NULL, 0);
}

static void gl_set_transform(uint64_t view, GL_CGAffineTransform transform)
{
    if (!r_is_objc_ptr(view) || !r_responds_main(view, "setTransform:")) return;
    r_msg2_main_raw(view, "setTransform:",
                    &transform, sizeof(transform),
                    NULL, 0, NULL, 0, NULL, 0);
}

static void gl_layout_list_view(uint64_t listView)
{
    if (!r_is_objc_ptr(listView)) return;

    if (r_responds_main(listView, "setIconsNeedLayout")) {
        r_msg2_main(listView, "setIconsNeedLayout", 0, 0, 0, 0);
    }
    if (r_responds_main(listView, "layoutIconsIfNeeded:domino:")) {
        double duration = 0.2;
        uint8_t no = 0;
        r_msg2_main_raw(listView, "layoutIconsIfNeeded:domino:",
                        &duration, sizeof(duration),
                        &no, sizeof(no),
                        NULL, 0, NULL, 0);
    } else {
        gl_safe_msg(listView, "setNeedsLayout", 0, 0, 0, 0);
        gl_safe_msg(listView, "layoutIfNeeded", 0, 0, 0, 0);
    }
}

static uint64_t gl_alloc_init_with_items(const char *className, uint64_t items)
{
    uint64_t cls = r_class(className);
    if (!r_is_objc_ptr(cls) || !r_is_objc_ptr(items)) return 0;
    uint64_t obj = r_msg2(cls, "alloc", 0, 0, 0, 0);
    if (!r_is_objc_ptr(obj)) return 0;
    uint64_t inited = r_msg2_main(obj, "initWithItems:", items, 0, 0, 0);
    return r_is_objc_ptr(inited) ? inited : obj;
}

static void gl_collision_add_edge(uint64_t collision,
                                  const char *identifier,
                                  GL_CGPoint from,
                                  GL_CGPoint to)
{
    if (!r_is_objc_ptr(collision) || !identifier ||
        !r_responds_main(collision, "addBoundaryWithIdentifier:fromPoint:toPoint:")) return;
    uint64_t ident = r_nsstr_retained(identifier);
    if (!r_is_objc_ptr(ident)) return;
    r_msg2_main_raw(collision, "addBoundaryWithIdentifier:fromPoint:toPoint:",
                    &ident, sizeof(ident),
                    &from, sizeof(from),
                    &to, sizeof(to),
                    NULL, 0);
    r_release(ident);
}

static uint64_t gl_animator_for_reference_view(uint64_t referenceView)
{
    uint64_t cls = r_class("UIDynamicAnimator");
    if (!r_is_objc_ptr(cls) || !r_is_objc_ptr(referenceView)) return 0;
    uint64_t obj = r_msg2(cls, "alloc", 0, 0, 0, 0);
    if (!r_is_objc_ptr(obj)) return 0;
    uint64_t inited = r_msg2_main(obj, "initWithReferenceView:", referenceView, 0, 0, 0);
    return r_is_objc_ptr(inited) ? inited : obj;
}

static uint64_t gl_view_with_frame(GL_CGRect frame)
{
    uint64_t cls = r_class("UIView");
    if (!r_is_objc_ptr(cls) || !gl_rect_valid(frame)) return 0;
    uint64_t obj = r_msg2(cls, "alloc", 0, 0, 0, 0);
    if (!r_is_objc_ptr(obj)) return 0;
    uint64_t inited = r_msg2_main_raw(obj, "initWithFrame:",
                                      &frame, sizeof(frame),
                                      NULL, 0, NULL, 0, NULL, 0);
    return r_is_objc_ptr(inited) ? inited : obj;
}

static uint64_t gl_snapshot_for_view(uint64_t view,
                                     GL_CGRect sourceBounds,
                                     GL_CGRect frame,
                                     bool afterUpdates,
                                     bool preferRectSnapshot)
{
    if (!r_is_objc_ptr(view)) return 0;
    uint64_t snapshot = 0;
    if (preferRectSnapshot && r_responds_main(view, "resizableSnapshotViewFromRect:afterScreenUpdates:withCapInsets:")) {
        uint8_t updates = afterUpdates ? 1 : 0;
        GL_UIEdgeInsets insets = {0};
        snapshot = r_msg2_main_raw(view, "resizableSnapshotViewFromRect:afterScreenUpdates:withCapInsets:",
                                   &sourceBounds, sizeof(sourceBounds),
                                   &updates, sizeof(updates),
                                   &insets, sizeof(insets),
                                   NULL, 0);
    }
    if (!r_is_objc_ptr(snapshot)) {
        snapshot = gl_safe_msg(view, "snapshotViewAfterScreenUpdates:", afterUpdates ? 1 : 0, 0, 0, 0);
    }
    if (!r_is_objc_ptr(snapshot)) {
        // iOS 27 can refuse a non-updating snapshot for a freshly laid out
        // icon; retry once with afterScreenUpdates:YES.
        snapshot = gl_safe_msg(view, "snapshotViewAfterScreenUpdates:", 1, 0, 0, 0);
    }
    if (!r_is_objc_ptr(snapshot)) {
        // Last-resort off-screen snapshot: render the icon image view's own
        // layer snapshot to a UIImageView so the page is still captured.
        uint64_t imageView = gl_safe_msg(view, "_iconImageView", 0, 0, 0, 0);
        if (r_is_objc_ptr(imageView) && r_responds_main(imageView, "snapshot")) {
            uint64_t image = r_msg2_main(imageView, "snapshot", 0, 0, 0, 0);
            uint64_t cls = r_class("UIImageView");
            if (r_is_objc_ptr(image) && r_is_objc_ptr(cls)) {
                uint64_t obj = r_msg2(cls, "alloc", 0, 0, 0, 0);
                uint64_t iv = r_is_objc_ptr(obj)
                    ? r_msg2_main(obj, "initWithImage:", image, 0, 0, 0) : 0;
                if (r_is_objc_ptr(iv)) snapshot = iv;
            }
        }
    }
    if (!r_is_objc_ptr(snapshot)) return 0;
    gl_set_rect(snapshot, "setFrame:", frame);
    return snapshot;
}

static uint64_t gl_overlay_in_host(uint64_t host, GL_CGRect frame, GL_CGRect *overlayFrameOut)
{
    if (!r_is_objc_ptr(host) || !gl_rect_valid(frame)) return 0;
    uint64_t overlay = gl_view_with_frame(frame);
    if (!r_is_objc_ptr(overlay)) return 0;
    gl_set_integer(overlay, "setTag:", kGravityLiteOverlayTag);
    gl_set_bool(overlay, "setClipsToBounds:", true);
    gl_set_bool(overlay, "setUserInteractionEnabled:", false);
    r_msg2_main(host, "addSubview:", overlay, 0, 0, 0);
    if (overlayFrameOut) *overlayFrameOut = frame;
    return overlay;
}

static uint64_t gl_overlay_for_list_view(uint64_t listView, GL_CGRect *overlayFrameOut)
{
    GL_CGRect listBounds;
    if (!r_is_objc_ptr(listView) || !gl_get_rect(listView, "bounds", &listBounds) ||
        !gl_rect_valid(listBounds)) {
        ch_logf("[GRAVITY] overlay: listView bounds invalid\n");
        return 0;
    }

    // Off-screen pages are laid out outside the window bounds. Put their
    // overlay on the page's superview at the list view frame so it scrolls
    // with the page instead of failing the window-clipped check or sitting
    // off-screen forever.
    uint64_t superview = gl_safe_msg(listView, "superview", 0, 0, 0, 0);
    GL_CGRect pageFrame = {0};
    bool havePageFrame = r_is_objc_ptr(superview) &&
        ((gl_convert_rect_to_view(listView, listBounds, superview, &pageFrame) &&
          gl_rect_valid(pageFrame)) ||
         (gl_get_rect(listView, "frame", &pageFrame) && gl_rect_valid(pageFrame)));

    // Host the overlay on the page container so it scrolls with the page.
    // Window-hosted overlays stayed on screen when swiping and made page 1
    // icons appear over page 2.
    if (havePageFrame) {
        uint64_t overlay = gl_overlay_in_host(superview, pageFrame, overlayFrameOut);
        if (r_is_objc_ptr(overlay)) return overlay;
    }
    uint64_t window = gl_view_window(listView);
    GL_CGRect windowBounds;
    GL_CGRect overlayFrame;
    if (r_is_objc_ptr(window) &&
        gl_get_rect(window, "bounds", &windowBounds) && gl_rect_valid(windowBounds) &&
        gl_convert_rect_to_view(listView, listBounds, window, &overlayFrame) &&
        gl_rect_valid(overlayFrame)) {
        GL_CGRect clippedFrame = gl_rect_intersection(overlayFrame, windowBounds);
        if (gl_rect_valid(clippedFrame) && clippedFrame.w >= overlayFrame.w * 0.5 &&
            clippedFrame.h >= overlayFrame.h * 0.5) {
            uint64_t overlay = gl_overlay_in_host(window, clippedFrame, overlayFrameOut);
            if (r_is_objc_ptr(overlay)) return overlay;
        }
    }

    // Last resort: still create a local overlay inside the list view.
    if (pageFrame.w <= 1.0 || pageFrame.h <= 1.0) pageFrame = listBounds;
    ch_logf("[GRAVITY] overlay: using local list-view overlay %.0fx%.0f\n",
            pageFrame.w, pageFrame.h);
    return gl_overlay_in_host(listView, (GL_CGRect){0, 0, listBounds.w, listBounds.h},
                              overlayFrameOut);
}

static uint64_t gl_overlay_for_list_view_ios26_legacy(uint64_t listView, GL_CGRect *overlayFrameOut)
{
    uint64_t window = gl_view_window(listView);
    if (!r_is_objc_ptr(window)) window = listView;
    if (!r_is_objc_ptr(window)) return 0;

    GL_CGRect listBounds;
    GL_CGRect overlayFrame;
    if (!gl_get_rect(listView, "bounds", &listBounds) || !gl_rect_valid(listBounds)) {
        ch_logf("[GRAVITY] live overlay: root bounds invalid\n"); return 0;
    }
    if (listView == window) {
        overlayFrame = listBounds;
    } else {
        uint64_t superview = gl_safe_msg(listView, "superview", 0, 0, 0, 0);
        if (!r_is_objc_ptr(superview) ||
            !gl_convert_rect_to_view(listView, listBounds, superview, &overlayFrame) ||
            !gl_rect_valid(overlayFrame)) {
            if (!gl_convert_rect_to_view(listView, listBounds, window, &overlayFrame) ||
                !gl_rect_valid(overlayFrame)) {
                ch_logf("[GRAVITY] live overlay: convertRect failed\n");
                return 0;
            }
            superview = window;
        }
        uint64_t overlay = gl_view_with_frame(overlayFrame);
        if (!r_is_objc_ptr(overlay)) { ch_logf("[GRAVITY] live overlay: UIView init failed\n"); return 0; }
        gl_set_bool(overlay, "setClipsToBounds:", true);
        gl_set_bool(overlay, "setUserInteractionEnabled:", false);
        r_msg2_main(superview, "addSubview:", overlay, 0, 0, 0);
        if (overlayFrameOut) *overlayFrameOut = overlayFrame;
        return overlay;
    }

    uint64_t overlay = gl_view_with_frame(overlayFrame);
    if (!r_is_objc_ptr(overlay)) { ch_logf("[GRAVITY] live overlay: UIView init failed\n"); return 0; }
    gl_set_bool(overlay, "setClipsToBounds:", true);
    gl_set_bool(overlay, "setUserInteractionEnabled:", false);
    r_msg2_main(window, "addSubview:", overlay, 0, 0, 0);
    if (overlayFrameOut) *overlayFrameOut = overlayFrame;
    return overlay;
}

static void gl_set_array_views_alpha(uint64_t views, double alpha)
{
    uint64_t count = gl_array_count(views);
    if (count > 256) count = 256;
    for (uint64_t i = 0; i < count; i++) {
        uint64_t view = gl_array_object(views, i);
        if (r_is_objc_ptr(view)) gl_set_double(view, "setAlpha:", alpha);
    }
}

static void gl_restore_hidden_icons(uint64_t icons)
{
    uint64_t count = gl_array_count(icons);
    if (count > 256) count = 256;
    for (uint64_t i = 0; i < count; i++) {
        uint64_t icon = gl_array_object(icons, i);
        if (!r_is_objc_ptr(icon)) continue;
        gl_set_double(icon, "setAlpha:", 1.0);
        gl_set_bool(icon, "setHidden:", false);
        gl_reset_transform(icon);
    }
}

static int gl_unhide_icon_array(uint64_t icons)
{
    uint64_t count = gl_array_count(icons);
    if (count > 256) count = 256;

    int restored = 0;
    for (uint64_t i = 0; i < count; i++) {
        uint64_t icon = gl_array_object(icons, i);
        if (!r_is_objc_ptr(icon)) continue;
        gl_set_bool(icon, "setHidden:", false);
        gl_reset_transform(icon);
        restored++;
    }
    return restored;
}

static int gl_restore_live_items(uint64_t items, uint64_t parents, uint64_t frames)
{
    uint64_t count = gl_array_count(items);
    uint64_t parentCount = gl_array_count(parents);
    uint64_t frameCount = gl_array_count(frames);
    if (count > parentCount) count = parentCount;
    if (count > frameCount) count = frameCount;
    if (count > 256) count = 256;

    int restored = 0;
    for (uint64_t i = 0; i < count; i++) {
        uint64_t item = gl_array_object(items, i);
        uint64_t parent = gl_array_object(parents, i);
        uint64_t frameValue = gl_array_object(frames, i);
        GL_CGRect frame;
        if (!r_is_objc_ptr(item) ||
            !r_is_objc_ptr(parent) ||
            !gl_rect_from_value(frameValue, &frame) ||
            !gl_rect_valid(frame)) {
            continue;
        }

        // In-place icons retain their original stacking order and layout mask.
        if (gl_safe_msg(item, "superview", 0, 0, 0, 0) != parent)
            r_msg2_main(parent, "addSubview:", item, 0, 0, 0);
        gl_set_rect(item, "setFrame:", frame);
        restored++;
    }
    return restored;
}

static void gl_relayout_live_parents(uint64_t parents)
{
    uint64_t count = gl_array_count(parents);
    if (count > 256) count = 256;
    for (uint64_t i = 0; i < count; i++) {
        uint64_t parent = gl_array_object(parents, i);
        if (!r_is_objc_ptr(parent)) continue;
        if (r_responds_main(parent, "setNeedsLayout"))
            r_msg2_main(parent, "setNeedsLayout", 0, 0, 0, 0);
        if (r_responds_main(parent, "layoutIfNeeded"))
            r_msg2_main(parent, "layoutIfNeeded", 0, 0, 0, 0);
    }
}

static void gl_restore_live_mask_flags(uint64_t views)
{
    uint64_t count = gl_array_count(views);
    if (count > 256) count = 256;
    for (uint64_t i = 0; i < count; i++) {
        uint64_t view = gl_array_object(views, i);
        if (!r_is_objc_ptr(view)) continue;
        if (r_responds_main(view, "setTranslatesAutoresizingMaskIntoConstraints:"))
            gl_set_bool(view, "setTranslatesAutoresizingMaskIntoConstraints:", false);
    }
}

static void gl_restore_live_transforms(uint64_t views, uint64_t transforms)
{
    uint64_t count = gl_array_count(views);
    uint64_t transformCount = gl_array_count(transforms);
    if (count > transformCount) count = transformCount;
    if (count > 256) count = 256;
    for (uint64_t i = 0; i < count; i++) {
        uint64_t view = gl_array_object(views, i);
        uint64_t value = gl_array_object(transforms, i);
        GL_CGAffineTransform transform;
        if (!r_is_objc_ptr(view) || !gl_transform_from_value(value, &transform)) continue;
        gl_set_transform(view, transform);
    }
}

// Control Center modules are captured as snapshots or moved while visible;
// only their alpha/hidden state is changed, so leave their transforms alone.
static void gl_restore_hidden_views(uint64_t views)
{
    uint64_t count = gl_array_count(views);
    if (count > 256) count = 256;
    for (uint64_t i = 0; i < count; i++) {
        uint64_t view = gl_array_object(views, i);
        if (!r_is_objc_ptr(view)) continue;
        gl_set_double(view, "setAlpha:", 1.0);
        gl_set_bool(view, "setHidden:", false);
    }
}

static int gl_cleanup_gravity_overlays_in_window(uint64_t window, uint64_t uiViewCls)
{
    (void)uiViewCls;
    // subviews must be captured (and retained) on SpringBoard's main thread;
    // messaging the live view hierarchy off-main can PAC-fault SpringBoard.
    uint64_t subviews = r_msg2_main_retained(window, "subviews");
    if (!r_is_objc_ptr(subviews)) return 0;
    uint64_t count = gl_array_count(subviews);
    if (count > 512) count = 512;

    int removed = 0;
    for (uint64_t i = 0; i < count; i++) {
        uint64_t view = gl_array_object(subviews, i);
        if (!r_is_objc_ptr(view)) continue;

        if ((r_msg2_main(view, "tag", 0, 0, 0, 0) & 0xffffffffULL) != kGravityLiteOverlayTag)
            continue;

        r_msg2_main(view, "removeFromSuperview", 0, 0, 0, 0);
        removed++;
    }
    r_release(subviews);
    return removed;
}

static int gl_cleanup_gravity_overlays_in_app_windows(void)
{
    uint64_t uiViewCls = r_class("UIView");
    uint64_t appCls = r_class("UIApplication");
    uint64_t app = r_is_objc_ptr(appCls) ? r_msg2_main(appCls, "sharedApplication", 0, 0, 0, 0) : 0;
    uint64_t windows = r_is_objc_ptr(app) ? gl_safe_msg(app, "windows", 0, 0, 0, 0) : 0;
    if (!r_is_objc_ptr(uiViewCls) || !r_is_objc_ptr(windows)) return 0;

    uint64_t count = gl_array_count(windows);
    if (count > 64) count = 64;

    int removed = 0;
    for (uint64_t i = 0; i < count; i++) {
        uint64_t window = gl_array_object(windows, i);
        if (!r_is_objc_ptr(window)) continue;
        removed += gl_cleanup_gravity_overlays_in_window(window, uiViewCls);
    }
    return removed;
}

static void gl_remove_push_behaviors(uint64_t animator)
{
    if (!r_is_objc_ptr(animator)) return;
    uint64_t pushCls = r_class("UIPushBehavior");
    uint64_t behaviors = gl_safe_msg(animator, "behaviors", 0, 0, 0, 0);
    if (!r_is_objc_ptr(pushCls) || !r_is_objc_ptr(behaviors)) return;

    uint64_t copy = r_msg2(behaviors, "copy", 0, 0, 0, 0);
    uint64_t list = r_is_objc_ptr(copy) ? copy : behaviors;
    uint64_t count = gl_array_count(list);
    if (count > 256) count = 256;
    for (uint64_t i = 0; i < count; i++) {
        uint64_t behavior = gl_array_object(list, i);
        if (!r_is_objc_ptr(behavior)) continue;
        if ((r_msg2(behavior, "isKindOfClass:", pushCls, 0, 0, 0) & 0xff) == 0) continue;
        r_msg2_main(animator, "removeBehavior:", behavior, 0, 0, 0);
    }
    if (copy) gl_release(copy);
}

static uint64_t gl_root_folder_controller(uint64_t ctrl, uint64_t mgr)
{
    uint64_t roots[] = { mgr, ctrl };
    const char *sels[] = {
        "rootFolderController",
        "_rootFolderController",
        "rootFolderViewController",
        NULL,
    };
    for (int i = 0; i < 2; i++) {
        uint64_t root = roots[i];
        if (!r_is_objc_ptr(root)) continue;
        for (int s = 0; sels[s]; s++) {
            uint64_t fc = gl_safe_msg(root, sels[s], 0, 0, 0, 0);
            if (r_is_objc_ptr(fc)) return fc;
        }
    }
    return 0;
}

static uint64_t gl_usable_icon_list_candidate(uint64_t candidate, uint64_t iconViewCls);

static uint64_t gl_icon_list_from_array(uint64_t lists, uint64_t iconViewCls)
{
    uint64_t count = gl_array_count(lists);
    if (count > 16) count = 16;
    for (uint64_t i = 0; i < count; i++) {
        uint64_t list = gl_array_object(lists, i);
        uint64_t usable = gl_usable_icon_list_candidate(list, iconViewCls);
        if (r_is_objc_ptr(usable)) return usable;
    }
    return 0;
}

static uint64_t gl_icon_list_from_folder_controller(uint64_t folderController,
                                                    uint64_t iconViewCls)
{
    if (!r_is_objc_ptr(folderController)) return 0;

    const char *singleSels[] = {
        "currentIconListView",
        "currentRootIconListView",
        "currentIconList",
        "currentRootIconList",
        NULL,
    };
    for (int i = 0; singleSels[i]; i++) {
        uint64_t list = gl_safe_msg(folderController, singleSels[i], 0, 0, 0, 0);
        uint64_t usable = gl_usable_icon_list_candidate(list, iconViewCls);
        if (r_is_objc_ptr(usable)) return usable;
    }

    const char *arraySels[] = { "visibleIconListViews", "iconListViews", NULL };
    for (int i = 0; arraySels[i]; i++) {
        uint64_t lists = gl_safe_msg(folderController, arraySels[i], 0, 0, 0, 0);
        uint64_t usable = gl_icon_list_from_array(lists, iconViewCls);
        if (r_is_objc_ptr(usable)) return usable;
    }

    if (r_responds_main(folderController, "iconListViewCount") &&
        r_responds_main(folderController, "iconListViewAtIndex:")) {
        uint64_t count = gl_get_integer(folderController, "iconListViewCount");
        if (count > 16) count = 16;
        for (uint64_t i = 0; i < count; i++) {
            uint64_t list = r_msg2_main(folderController, "iconListViewAtIndex:", i, 0, 0, 0);
            uint64_t usable = gl_usable_icon_list_candidate(list, iconViewCls);
            if (r_is_objc_ptr(usable)) return usable;
        }
    }

    return 0;
}

static uint64_t gl_current_root_list_view(uint64_t ctrl, uint64_t mgr)
{
    uint64_t list = 0;
    if ((gl_safe_msg(ctrl, "hasOpenFolder", 0, 0, 0, 0) & 0xff) != 0) {
        list = gl_safe_msg(ctrl, "currentFolderIconList", 0, 0, 0, 0);
        if (!r_is_objc_ptr(list)) list = gl_safe_msg(ctrl, "currentFolderIconListView", 0, 0, 0, 0);
    }

    uint64_t rootFC = gl_root_folder_controller(ctrl, mgr);
    if (!r_is_objc_ptr(list)) list = gl_safe_msg(rootFC, "currentIconListView", 0, 0, 0, 0);
    if (!r_is_objc_ptr(list)) list = gl_safe_msg(rootFC, "currentRootIconListView", 0, 0, 0, 0);
    if (!r_is_objc_ptr(list)) list = gl_safe_msg(rootFC, "currentIconList", 0, 0, 0, 0);
    if (!r_is_objc_ptr(list)) list = gl_safe_msg(ctrl, "currentRootIconList", 0, 0, 0, 0);
    if (!r_is_objc_ptr(list)) list = gl_safe_msg(ctrl, "currentRootIconListView", 0, 0, 0, 0);
    if (!r_is_objc_ptr(list)) list = gl_safe_msg(ctrl, "currentIconListView", 0, 0, 0, 0);
    if (!r_is_objc_ptr(list)) list = gl_safe_msg(mgr, "currentRootIconListView", 0, 0, 0, 0);
    if (!r_is_objc_ptr(list)) list = gl_safe_msg(mgr, "currentIconListView", 0, 0, 0, 0);
    return list;
}

static uint64_t gl_current_root_list_view_ios26_legacy(uint64_t ctrl)
{
    uint64_t list = 0;
    if ((gl_safe_msg(ctrl, "hasOpenFolder", 0, 0, 0, 0) & 0xff) != 0) {
        list = gl_safe_msg(ctrl, "currentFolderIconList", 0, 0, 0, 0);
    }
    if (!r_is_objc_ptr(list)) list = gl_safe_msg(ctrl, "currentRootIconList", 0, 0, 0, 0);
    if (!r_is_objc_ptr(list)) list = gl_safe_msg(ctrl, "currentRootIconListView", 0, 0, 0, 0);
    if (!r_is_objc_ptr(list)) list = gl_safe_msg(ctrl, "currentIconListView", 0, 0, 0, 0);
    return list;
}

static int gl_icon_views_from_list(uint64_t listView, uint64_t iconViewCls,
                                   uint64_t *out, int cap)
{
    (void)iconViewCls;
    int found = 0;

    const char *directSels[] = {"visibleIconViews", "iconViews", NULL};
    for (int s = 0; directSels[s]; s++) {
        if (!r_responds_main(listView, directSels[s])) continue;
        uint64_t arr = r_msg2_main(listView, directSels[s], 0, 0, 0, 0);
        if (!r_is_objc_ptr(arr)) continue;
        uint64_t n = r_msg2_main(arr, "count", 0, 0, 0, 0);
        if (n == 0 || n > 256) continue;
        for (uint64_t i = 0; i < n && found < cap; i++) {
            uint64_t icon = r_msg2_main(arr, "objectAtIndex:", i, 0, 0, 0);
            if (r_is_objc_ptr(icon) && !gl_ptr_seen(icon, out, found)) out[found++] = icon;
        }
    }

    const char *iconArraySels[] = {"visibleIcons", "icons", NULL};
    const char *viewForIconSels[] = {"displayedIconViewForIcon:", "iconViewForIcon:", "_iconViewForIcon:", NULL};
    for (int a = 0; iconArraySels[a]; a++) {
        if (!r_responds_main(listView, iconArraySels[a])) continue;
        uint64_t icons = r_msg2_main(listView, iconArraySels[a], 0, 0, 0, 0);
        if (!r_is_objc_ptr(icons)) continue;
        uint64_t n = r_msg2_main(icons, "count", 0, 0, 0, 0);
        if (n == 0 || n > 256) continue;

        for (int v = 0; viewForIconSels[v]; v++) {
            if (!r_responds_main(listView, viewForIconSels[v])) continue;
            for (uint64_t i = 0; i < n && found < cap; i++) {
                uint64_t icon = r_msg2_main(icons, "objectAtIndex:", i, 0, 0, 0);
                if (!r_is_objc_ptr(icon)) continue;
                uint64_t iconView = r_msg2_main(listView, viewForIconSels[v], icon, 0, 0, 0);
                if (r_is_objc_ptr(iconView) && !gl_ptr_seen(iconView, out, found)) out[found++] = iconView;
            }
        }
    }

    if (found == 0 && r_is_objc_ptr(iconViewCls)) {
        // Off-screen pages can have icon views that are not in the
        // visibleIconViews cache yet. Build/layout them and walk subviews.
        if (r_responds_main(listView, "layoutIconsNow")) {
            r_msg2_main(listView, "layoutIconsNow", 0, 0, 0, 0);
        }
        int walked = ch_collect_views_main(listView, iconViewCls, out, cap);
        if (walked > 0) found = walked;
    }
    return found;
}

static int gl_collect_home_list_views(uint64_t ctrl, uint64_t mgr, uint64_t *out, int cap)
{
    if (!out || cap <= 0) return 0;
    uint64_t clsListView = r_class("SBIconListView");
    if (!r_is_objc_ptr(clsListView)) return 0;
    int count = 0;
    uint64_t rootFC = gl_root_folder_controller(ctrl, mgr);
    if (!r_is_objc_ptr(rootFC)) return 0;

    uint64_t folderView = 0;
    const char *viewSels[] = { "folderView", "rootFolderView", "contentView", "view", NULL };
    for (int i = 0; viewSels[i] && !r_is_objc_ptr(folderView); i++) {
        folderView = gl_safe_msg(rootFC, viewSels[i], 0, 0, 0, 0);
    }
    if (r_is_objc_ptr(folderView)) {
        uint64_t lists = gl_safe_msg(folderView, "iconListViews", 0, 0, 0, 0);
        uint64_t n = gl_array_count(lists);
        if (n > (uint64_t)cap) n = (uint64_t)cap;
        for (uint64_t i = 0; i < n; i++) {
            uint64_t v = gl_array_object(lists, i);
            if (!r_is_objc_ptr(v) || gl_ptr_seen(v, out, count)) continue;
            if ((r_msg2_main(v, "isKindOfClass:", clsListView, 0, 0, 0) & 0xff) == 0) continue;
            out[count++] = v;
        }
    }

    // iconListViewAtIndex: is authoritative and also returns pages that the
    // folder view's iconListViews array may omit while off-screen.
    if (r_responds_main(rootFC, "iconListViewCount") &&
        r_responds_main(rootFC, "iconListViewAtIndex:")) {
        uint64_t n = r_msg2_main(rootFC, "iconListViewCount", 0, 0, 0, 0);
        if (n > (uint64_t)cap) n = (uint64_t)cap;
        for (uint64_t i = 0; i < n; i++) {
            uint64_t v = r_msg2_main(rootFC, "iconListViewAtIndex:", i, 0, 0, 0);
            if (!r_is_objc_ptr(v) || gl_ptr_seen(v, out, count)) continue;
            if ((r_msg2_main(v, "isKindOfClass:", clsListView, 0, 0, 0) & 0xff) == 0) continue;
            if (count < cap) out[count++] = v;
        }
    }
    return count;
}

static bool gl_list_has_icon_views(uint64_t listView, uint64_t iconViewCls)
{
    if (!r_is_objc_ptr(listView) || !r_is_objc_ptr(iconViewCls)) return false;
    uint64_t sample[4] = {0};
    uint32_t oldSettle = r_settle_us(0);
    int count = gl_icon_views_from_list(listView, iconViewCls, sample, 4);
    r_settle_us(oldSettle);
    return count > 0;
}

static uint64_t gl_usable_icon_list_candidate(uint64_t candidate, uint64_t iconViewCls)
{
    if (!r_is_objc_ptr(candidate)) return 0;
    // Reject scroll indicators / tiny helper views that happen to expose one
    // icon-view-like child (reporter log showed a 23x743 candidate on iOS 27).
    GL_CGRect b;
    if (!gl_get_rect(candidate, "bounds", &b) || !gl_rect_valid(b) || b.w < 100.0 || b.h < 100.0) return 0;
    return gl_list_has_icon_views(candidate, iconViewCls) ? candidate : 0;
}

static uint64_t gl_find_home_icon_list_view_ios26(uint64_t ctrl, uint64_t mgr, uint64_t iconViewCls)
{
    uint64_t rootFC = gl_root_folder_controller(ctrl, mgr);
    uint64_t usable = gl_icon_list_from_folder_controller(rootFC, iconViewCls);
    if (r_is_objc_ptr(usable)) return usable;

    uint64_t direct = gl_current_root_list_view(ctrl, mgr);
    usable = gl_usable_icon_list_candidate(direct, iconViewCls);
    if (r_is_objc_ptr(usable)) return usable;

    uint64_t roots[] = { ctrl, mgr };
    const char *singleSels[] = {
        "currentIconListView",
        "currentRootIconListView",
        "currentIconList",
        "currentRootIconList",
        NULL,
    };
    for (int r = 0; r < 2; r++) {
        uint64_t root = roots[r];
        if (!r_is_objc_ptr(root)) continue;
        for (int s = 0; singleSels[s]; s++) {
            uint64_t list = gl_safe_msg(root, singleSels[s], 0, 0, 0, 0);
            usable = gl_usable_icon_list_candidate(list, iconViewCls);
            if (r_is_objc_ptr(usable)) return usable;
        }
    }

    return 0;
}

static uint64_t gl_find_home_icon_list_view_legacy(uint64_t ctrl, uint64_t mgr, uint64_t iconViewCls)
{
    uint64_t direct = gl_current_root_list_view(ctrl, mgr);
    uint64_t usable = gl_usable_icon_list_candidate(direct, iconViewCls);
    if (r_is_objc_ptr(usable)) return usable;

    uint64_t rootFC = gl_root_folder_controller(ctrl, mgr);
    usable = gl_icon_list_from_folder_controller(rootFC, iconViewCls);
    if (r_is_objc_ptr(usable)) return usable;

    uint64_t roots[] = { ctrl, mgr };
    const char *singleSels[] = {
        "currentIconListView",
        "currentRootIconListView",
        "currentIconList",
        "currentRootIconList",
        NULL,
    };
    for (int r = 0; r < 2; r++) {
        uint64_t root = roots[r];
        if (!r_is_objc_ptr(root)) continue;
        for (int s = 0; singleSels[s]; s++) {
            uint64_t list = gl_safe_msg(root, singleSels[s], 0, 0, 0, 0);
            usable = gl_usable_icon_list_candidate(list, iconViewCls);
            if (r_is_objc_ptr(usable)) return usable;
        }
    }

    const char *arraySels[] = { "visibleIconListViews", "iconListViews", NULL };
    for (int r = 0; r < 2; r++) {
        uint64_t root = roots[r];
        if (!r_is_objc_ptr(root)) continue;
        for (int s = 0; arraySels[s]; s++) {
            uint64_t lists = gl_safe_msg(root, arraySels[s], 0, 0, 0, 0);
            usable = gl_icon_list_from_array(lists, iconViewCls);
            if (r_is_objc_ptr(usable)) return usable;
        }
    }

    return 0;
}

static uint64_t gl_find_home_icon_list_view(uint64_t ctrl,
                                            uint64_t mgr,
                                            uint64_t iconViewCls,
                                            bool useIOS26Path)
{
    if (useIOS26Path) return gl_find_home_icon_list_view_ios26(ctrl, mgr, iconViewCls);
    return gl_find_home_icon_list_view_legacy(ctrl, mgr, iconViewCls);
}

static bool gl_bundle_for_icon_view(uint64_t view, char *out, size_t cap)
{
    if (!out || cap == 0) return false;
    out[0] = '\0';
    if (!r_is_objc_ptr(view)) return false;
    static const char *sels[] = {
        "applicationBundleIdentifier",
        "applicationBundleIdentifierForShortcuts", NULL
    };
    for (int i = 0; sels[i]; i++) {
        if (!r_responds_main(view, sels[i])) continue;
        uint64_t ns = r_msg2_main_retained(view, sels[i]);
        if (!r_is_objc_ptr(ns)) continue;
        bool ok = r_read_nsstring(ns, out, cap) && out[0] != '\0';
        gl_release(ns);
        if (ok) return true;
        out[0] = '\0';
    }
    return false;
}

static bool gl_item_seen(const uint64_t *items, int count, uint64_t item)
{
    if (!r_is_objc_ptr(item)) return true;
    for (int i = 0; i < count; i++) {
        if (items[i] == item) return true;
    }
    return false;
}

static bool gl_large_item_rect(uint64_t view,
                               uint64_t overlay,
                               GL_CGRect overlayBounds,
                               GL_CGRect *outRect)
{
    if (!r_is_objc_ptr(view) || gl_view_is_hidden(view)) return false;

    GL_CGRect bounds;
    GL_CGRect inOverlay;
    if (!gl_get_rect(view, "bounds", &bounds) || !gl_rect_valid(bounds)) return false;
    if (!gl_convert_rect_to_view(view, bounds, overlay, &inOverlay) ||
        !gl_rect_valid(inOverlay)) {
        return false;
    }
    if (!gl_rect_overlaps_bounds(inOverlay, overlayBounds)) return false;

    double area = inOverlay.w * inOverlay.h;
    double overlayArea = overlayBounds.w * overlayBounds.h;
    if (inOverlay.w < 88.0 || inOverlay.h < 88.0) return false;
    if (overlayArea > 0.0 && area > overlayArea * 0.82) return false;
    if (inOverlay.w > overlayBounds.w * 0.95 && inOverlay.h > overlayBounds.h * 0.85) return false;

    if (outRect) *outRect = inOverlay;
    return true;
}

static bool gl_widget_item_rect(uint64_t view,
                                uint64_t overlay,
                                GL_CGRect overlayBounds,
                                GL_CGRect *outRect)
{
    if (!r_is_objc_ptr(view) || gl_view_is_hidden(view)) return false;
    GL_CGRect bounds;
    GL_CGRect inOverlay;
    if (!gl_get_rect(view, "bounds", &bounds) || !gl_rect_valid(bounds)) return false;
    if (!gl_convert_rect_to_view(view, bounds, overlay, &inOverlay) ||
        !gl_rect_valid(inOverlay)) {
        return false;
    }
    if (!gl_rect_overlaps_bounds(inOverlay, overlayBounds)) return false;
    if (inOverlay.w < 88.0 || inOverlay.h < 88.0) return false;
    double area = inOverlay.w * inOverlay.h;
    double overlayArea = overlayBounds.w * overlayBounds.h;
    if (overlayArea > 0.0 && area > overlayArea * 0.97 &&
        inOverlay.w > overlayBounds.w * 0.95 &&
        inOverlay.h > overlayBounds.h * 0.90) {
        return false;
    }
    if (outRect) *outRect = inOverlay;
    return true;
}

static bool gl_view_has_ancestor_in(uint64_t view, const uint64_t *items, int count)
{
    uint64_t cur = gl_safe_msg(view, "superview", 0, 0, 0, 0);
    for (int i = 0; i < 10 && r_is_objc_ptr(cur); i++) {
        if (gl_ptr_seen(cur, items, count)) return true;
        cur = gl_safe_msg(cur, "superview", 0, 0, 0, 0);
    }
    return false;
}

static int gl_collect_large_item_views(uint64_t listView,
                                       uint64_t iconViewCls,
                                       uint64_t overlay,
                                       GL_CGRect overlayBounds,
                                       uint64_t *items,
                                       int existing,
                                       int cap)
{
    if (!r_is_objc_ptr(listView) || !r_is_objc_ptr(overlay) || !items || existing >= cap) {
        return 0;
    }

    uint64_t selCnt = r_sel("count");
    uint64_t selObj = r_sel("objectAtIndex:");
    if (!selCnt || !selObj) return 0;

    enum { QMAX = 384 };
    uint64_t q[QMAX] = {0};
    uint8_t depth[QMAX] = {0};
    int head = 0, tail = 0;

    uint64_t subs = r_msg2_main_retained(listView, "subviews");
    uint64_t count = r_is_objc_ptr(subs) ? r_msg(subs, selCnt, 0, 0, 0, 0) : 0;
    if (count > 96) count = 96;
    for (uint64_t i = 0; i < count && tail < QMAX; i++) {
        uint64_t child = r_msg(subs, selObj, i, 0, 0, 0);
        if (r_is_objc_ptr(child)) {
            q[tail] = child;
            depth[tail] = 0;
            tail++;
        }
    }
    if (r_is_objc_ptr(subs)) r_release(subs);

    int added = 0;
    while (head < tail && existing + added < cap) {
        uint64_t view = q[head];
        uint8_t d = depth[head];
        head++;
        if (!r_is_objc_ptr(view) || gl_item_seen(items, existing + added, view)) continue;

        bool isIconView = r_is_objc_ptr(iconViewCls) &&
                          (r_msg2_main(view, "isKindOfClass:", iconViewCls, 0, 0, 0) & 0xff) != 0;
        if (isIconView) {
            // Widgets can be nested SBIconViews under iOS 26/27 layout
            // containers and are absent from the list model's icon views.
            // Collect any large/widget-sized icon view before skipping.
            bool widgetLike = gl_view_is_widget(view);
            GL_CGRect iconRect;
            bool large = gl_large_item_rect(view, overlay, overlayBounds, &iconRect);
            bool widgetRect = widgetLike && gl_widget_item_rect(view, overlay, overlayBounds, &iconRect);
            if ((large || widgetRect) && !gl_item_seen(items, existing + added, view)) {
                items[existing + added++] = view;
            }
            continue;
        }
        if (gl_view_is_decorative(view)) continue;

        bool widgetView = gl_view_is_widget(view);
        GL_CGRect rect;
        if ((widgetView && gl_widget_item_rect(view, overlay, overlayBounds, &rect)) ||
            (!widgetView && gl_large_item_rect(view, overlay, overlayBounds, &rect))) {
            items[existing + added++] = view;
            continue;
        }

        if (d >= 6) continue;
        // Never read -[UIView subviews] off SpringBoard's main thread: it races
        // layout and has caused PAC/unexpected-trap failures in RemoteCall.
        uint64_t childSubs = r_msg2_main_retained(view, "subviews");
        uint64_t childCount = r_is_objc_ptr(childSubs) ? r_msg(childSubs, selCnt, 0, 0, 0, 0) : 0;
        if (childCount > 64) childCount = 64;
        for (uint64_t i = 0; i < childCount && tail < QMAX; i++) {
            uint64_t child = r_msg(childSubs, selObj, i, 0, 0, 0);
            if (!r_is_objc_ptr(child) || gl_item_seen(items, existing + added, child)) continue;
            q[tail] = child;
            depth[tail] = d + 1;
            tail++;
        }
        if (r_is_objc_ptr(childSubs)) r_release(childSubs);
    }

    return added;
}

static int gl_collect_sibling_widget_views(uint64_t listView,
                                           uint64_t iconViewCls,
                                           uint64_t overlay,
                                           GL_CGRect overlayBounds,
                                           uint64_t *items,
                                           int existing,
                                           int cap)
{
    if (!r_is_objc_ptr(listView) || !r_is_objc_ptr(overlay) ||
        !items || existing >= cap) return 0;

    uint64_t roots[6] = {0};
    int rootCount = 0;
    uint64_t cur = listView;
    for (int i = 0; i < 6; i++) {
        cur = gl_safe_msg(cur, "superview", 0, 0, 0, 0);
        if (!r_is_objc_ptr(cur)) break;
        bool dup = false;
        for (int j = 0; j < rootCount; j++) if (roots[j] == cur) dup = true;
        if (!dup) roots[rootCount++] = cur;
    }

    int added = 0;
    for (int r = 0; r < rootCount && existing + added < cap; r++) {
        uint64_t root = roots[r];
        if (!r_is_objc_ptr(root)) continue;
        enum { QMAX = 384 };
        uint64_t q[QMAX] = {0};
        uint8_t depth[QMAX] = {0};
        int head = 0, tail = 0;
        uint64_t subs = r_msg2_main_retained(root, "subviews");
        if (!r_is_objc_ptr(subs)) continue;
        uint64_t n = gl_array_count(subs);
        if (n > 96) n = 96;
        for (uint64_t i = 0; i < n && tail < QMAX; i++) {
            uint64_t child = gl_array_object(subs, i);
            if (!r_is_objc_ptr(child) || child == listView) continue;
            q[tail] = child;
            depth[tail] = 0;
            tail++;
        }
        gl_release(subs);

        while (head < tail && existing + added < cap) {
            uint64_t view = q[head];
            uint8_t d = depth[head];
            head++;
            if (!r_is_objc_ptr(view) || view == listView ||
                gl_item_seen(items, existing + added, view)) continue;
            if (gl_view_is_hidden(view)) continue;

            bool isIconView = r_is_objc_ptr(iconViewCls) &&
                (r_msg2_main(view, "isKindOfClass:", iconViewCls, 0, 0, 0) & 0xff) != 0;
            bool isListView = gl_class_name_contains(view, "SBIconListView");
            if (isListView) continue;
            if (isIconView) {
                bool widgetLike = gl_view_is_widget(view);
                GL_CGRect iconRect;
                bool large = gl_large_item_rect(view, overlay, overlayBounds, &iconRect);
                bool widgetRect = widgetLike && gl_widget_item_rect(view, overlay, overlayBounds, &iconRect);
                if ((large || widgetRect) &&
                    !gl_item_seen(items, existing + added, view) &&
                    !gl_view_has_ancestor_in(view, items, existing + added)) {
                    items[existing + added++] = view;
                }
                continue;
            }
            if (gl_view_is_decorative(view)) continue;

            int tag = (int)(r_msg2_main(view, "tag", 0, 0, 0, 0) & 0xffffffffULL);
            if (tag == (int)kGravityLiteOverlayTag) continue;
            bool widgetView = gl_view_is_widget(view);
            GL_CGRect rect;
            bool isCandidate = widgetView
                ? gl_widget_item_rect(view, overlay, overlayBounds, &rect)
                : gl_large_item_rect(view, overlay, overlayBounds, &rect);
            if (isCandidate && !gl_view_has_ancestor_in(view, items, existing + added)) {
                items[existing + added++] = view;
                continue;
            }

            if (d >= 5) continue;
            uint64_t childSubs = r_msg2_main_retained(view, "subviews");
            uint64_t cn = r_is_objc_ptr(childSubs) ? gl_array_count(childSubs) : 0;
            if (cn > 64) cn = 64;
            for (uint64_t i = 0; i < cn && tail < QMAX; i++) {
                uint64_t child = gl_array_object(childSubs, i);
                if (!r_is_objc_ptr(child) || child == listView ||
                    gl_item_seen(items, existing + added, child)) continue;
                q[tail] = child;
                depth[tail] = d + 1;
                tail++;
            }
            if (r_is_objc_ptr(childSubs)) gl_release(childSubs);
        }
    }
    return added;
}

static bool gl_build_group_ios26_per_icon(uint64_t groups,
                                          uint64_t listView,
                                          uint64_t iconViewCls,
                                          CHGravityConfig config,
                                          bool isDock)
{
    enum { ICON_CAP = 256 };
    uint64_t iconViews[ICON_CAP] = {0};
    int iconCount = ch_list_view_icon_views(listView, iconViews, ICON_CAP, true);
    if (iconCount <= 0) {
        ch_logf("[GRAVITY] live: root has 0 SBIconViews\n");
        return false;
    }

    uint64_t icons = gl_new_remote("NSMutableArray");
    if (!r_is_objc_ptr(icons)) return false;

    uint64_t liveItems = gl_new_remote("NSMutableArray");
    uint64_t liveParents = gl_new_remote("NSMutableArray");
    uint64_t liveFrames = gl_new_remote("NSMutableArray");
    GL_CGRect overlayFrame = {0};
    uint64_t overlay = gl_overlay_for_list_view_ios26_legacy(listView, &overlayFrame);
    if (!r_is_objc_ptr(liveItems) ||
        !r_is_objc_ptr(liveParents) ||
        !r_is_objc_ptr(liveFrames) ||
        !r_is_objc_ptr(overlay)) {
        if (r_is_objc_ptr(overlay)) {
            r_msg2_main(overlay, "removeFromSuperview", 0, 0, 0, 0);
            gl_release(overlay);
        }
        gl_release(icons);
        if (liveItems) gl_release(liveItems);
        if (liveParents) gl_release(liveParents);
        if (liveFrames) gl_release(liveFrames);
        return false;
    }

    GL_CGRect overlayBounds = {0.0, 0.0, overlayFrame.w, overlayFrame.h};
    int added = 0;

    uint32_t oldSettle = r_settle_us(0);
    for (int i = 0; i < iconCount; i++) {
        uint64_t icon = iconViews[i];
        if (!r_is_objc_ptr(icon) || gl_view_is_hidden(icon)) continue;

        uint64_t parent = gl_safe_msg(icon, "superview", 0, 0, 0, 0);
        GL_CGRect originalFrame;
        GL_CGRect iconBounds;
        GL_CGRect iconInOverlay;
        if (!r_is_objc_ptr(parent) ||
            !gl_get_rect(icon, "frame", &originalFrame) ||
            !gl_get_rect(icon, "bounds", &iconBounds) ||
            !gl_convert_rect_to_view(icon, iconBounds, overlay, &iconInOverlay) ||
            !gl_rect_valid(iconInOverlay) ||
            !gl_rect_overlaps_bounds(iconInOverlay, overlayBounds)) {
            continue;
        }

        uint64_t frameValue = gl_value_with_rect(originalFrame);
        if (!r_is_objc_ptr(frameValue)) continue;

        gl_reset_transform(icon);
        gl_array_add(liveItems, icon);
        gl_array_add(liveParents, parent);
        gl_array_add(liveFrames, frameValue);
        r_msg2_main(overlay, "addSubview:", icon, 0, 0, 0);
        gl_set_rect(icon, "setFrame:", iconInOverlay);
        gl_array_add(icons, icon);
        added++;
    }
    r_settle_us(oldSettle);

    if (added <= 0) {
        ch_logf("[GRAVITY] No visible icons found for this group.\n");
        gl_restore_live_items(liveItems, liveParents, liveFrames);
        r_msg2_main(overlay, "removeFromSuperview", 0, 0, 0, 0);
        gl_release(overlay);
        gl_release(icons);
        gl_release(liveItems);
        gl_release(liveParents);
        gl_release(liveFrames);
        return false;
    }

    uint64_t animator = gl_animator_for_reference_view(overlay);
    if (!r_is_objc_ptr(animator)) {
        ch_logf("[GRAVITY] Could not start physics for this icon group.\n");
        gl_restore_live_items(liveItems, liveParents, liveFrames);
        r_msg2_main(overlay, "removeFromSuperview", 0, 0, 0, 0);
        gl_release(overlay);
        gl_release(icons);
        gl_release(liveItems);
        gl_release(liveParents);
        gl_release(liveFrames);
        return false;
    }

    uint64_t collision = gl_alloc_init_with_items("UICollisionBehavior", icons);
    if (r_is_objc_ptr(collision)) {
        gl_set_bool(collision, "setTranslatesReferenceBoundsIntoBoundary:", true);
        r_msg2_main(animator, "addBehavior:", collision, 0, 0, 0);
        gl_release(collision);
    }

    uint64_t itemBehavior = gl_alloc_init_with_items("UIDynamicItemBehavior", icons);
    if (r_is_objc_ptr(itemBehavior)) {
        gl_set_double(itemBehavior, "setElasticity:", 0.3);
        gl_set_double(itemBehavior, "setFriction:", 0.2);
        gl_set_double(itemBehavior, "setDensity:", 1.0);
        gl_set_double(itemBehavior, "setResistance:", 0.0);
        gl_set_double(itemBehavior, "setAngularResistance:", 0.0);
        gl_set_bool(itemBehavior, "setAllowsRotation:", config.allowsRotation);
        r_msg2_main(animator, "addBehavior:", itemBehavior, 0, 0, 0);
        gl_release(itemBehavior);
    }

    uint64_t gravity = gl_alloc_init_with_items("UIGravityBehavior", icons);
    if (r_is_objc_ptr(gravity)) {
        gl_set_double(gravity, "setAngle:", M_PI_2);
        gl_set_double(gravity, "setMagnitude:", 3.0);
        r_msg2_main(animator, "addBehavior:", gravity, 0, 0, 0);
        int n = __atomic_load_n(&s_gravity_ptr_count, __ATOMIC_RELAXED);
        if (n < GL_GROUP_CAP) {
            s_gravity_ptrs[n] = gravity;
            __atomic_store_n(&s_gravity_ptr_count, n + 1, __ATOMIC_SEQ_CST);
        }
        gl_release(gravity);
    }

    uint64_t group = gl_new_remote("NSMutableDictionary");
    if (r_is_objc_ptr(group)) {
        gl_dict_set(group, "animator", animator);
        gl_dict_set(group, "icons", icons);
        gl_dict_set(group, "snapshots", icons);
        gl_dict_set(group, "liveItems", liveItems);
        gl_dict_set(group, "liveParents", liveParents);
        gl_dict_set(group, "liveFrames", liveFrames);
        gl_dict_set(group, "listView", listView);
        gl_dict_set(group, "referenceView", overlay);
        gl_dict_set(group, "overlay", overlay);
        gl_array_add(groups, group);
        gl_release(group);
    } else {
        gl_restore_live_items(liveItems, liveParents, liveFrames);
        r_msg2_main(overlay, "removeFromSuperview", 0, 0, 0, 0);
        gl_release(animator);
        gl_release(overlay);
        gl_release(icons);
        gl_release(liveItems);
        gl_release(liveParents);
        gl_release(liveFrames);
        return false;
    }

    uint64_t isRunning = gl_safe_msg(animator, "isRunning", 0, 0, 0, 0) & 0xff;
    uint64_t behaviorCount = gl_array_count(gl_safe_msg(animator, "behaviors", 0, 0, 0, 0));
    ch_logf("[GRAVITY] Captured %s: %d live item(s) (%.0f×%.0f pt), physics=%s behaviors=%llu\n",
           isDock ? "dock" : "home screen",
           added,
           overlayFrame.w, overlayFrame.h,
           isRunning ? "running" : "starting",
           behaviorCount);

    gl_release(animator);
    gl_release(overlay);
    gl_release(icons);
    gl_release(liveItems);
    gl_release(liveParents);
    gl_release(liveFrames);
    return true;
}

static bool gl_build_group_snapshot(uint64_t groups,
                                    uint64_t listView,
                                    uint64_t iconViewCls,
                                    CHGravityConfig config,
                                    bool isDock)
{
    enum { ICON_CAP = 256 };
    uint64_t itemViews[ICON_CAP] = {0};
    uint32_t oldCollectSettle = r_settle_us(0);
    int iconCount = ch_list_view_icon_views(listView, itemViews, ICON_CAP, true);
    r_settle_us(oldCollectSettle);

    GL_CGRect overlayFrame = {0};
    uint64_t overlay = gl_overlay_for_list_view(listView, &overlayFrame);
    if (!r_is_objc_ptr(overlay)) {
        ch_logf("[GRAVITY] snapshot: overlay creation failed (iconViews=%d).\n", iconCount);
        return false;
    }
    // Keep this non-interactive. Gesture recognizers attached through
    // RemoteCall made startup slower and could pin live SBIconViews into the
    // overlay corner by fighting SpringBoard's own gesture/layout machinery.

    uint64_t snapshots = gl_new_remote("NSMutableArray");
    uint64_t liveItems = gl_new_remote("NSMutableArray");
    uint64_t liveParents = gl_new_remote("NSMutableArray");
    uint64_t liveFrames = gl_new_remote("NSMutableArray");
    uint64_t hiddenIcons = gl_new_remote("NSMutableArray");
    if (!r_is_objc_ptr(snapshots) ||
        !r_is_objc_ptr(liveItems) ||
        !r_is_objc_ptr(liveParents) ||
        !r_is_objc_ptr(liveFrames) ||
        !r_is_objc_ptr(hiddenIcons)) {
        r_msg2_main(overlay, "removeFromSuperview", 0, 0, 0, 0);
        gl_release(overlay);
        if (snapshots) gl_release(snapshots);
        if (liveItems) gl_release(liveItems);
        if (liveParents) gl_release(liveParents);
        if (liveFrames) gl_release(liveFrames);
        if (hiddenIcons) gl_release(hiddenIcons);
        return false;
    }

    int added = 0;
    int snapshotFails = 0;
    uint32_t oldSettle = r_settle_us(0);
    GL_CGRect overlayBounds = {0.0, 0.0, overlayFrame.w, overlayFrame.h};
    int largeItemCount = 0;
    if (!isDock) {
        largeItemCount = gl_collect_large_item_views(listView,
                                                     iconViewCls,
                                                     overlay,
                                                     overlayBounds,
                                                     itemViews,
                                                     iconCount,
                                                     ICON_CAP);
        largeItemCount += gl_collect_sibling_widget_views(listView,
                                                          iconViewCls,
                                                          overlay,
                                                          overlayBounds,
                                                          itemViews,
                                                          iconCount + largeItemCount,
                                                          ICON_CAP);
    }
    int itemCount = iconCount + largeItemCount;
    if (itemCount <= 0) {
        ch_logf("[GRAVITY] snapshot: no icon or widget views on page.\n");
        r_msg2_main(overlay, "removeFromSuperview", 0, 0, 0, 0);
        gl_release(overlay);
        gl_release(snapshots);
        gl_release(liveItems);
        gl_release(liveParents);
        gl_release(liveFrames);
        gl_release(hiddenIcons);
        return false;
    }
    for (int i = 0; i < itemCount; i++) {
        uint64_t icon = itemViews[i];
        if (!r_is_objc_ptr(icon) || gl_view_is_hidden(icon)) continue;

        GL_CGRect iconBounds;
        GL_CGRect iconInOverlay;
        if (!gl_get_rect(icon, "bounds", &iconBounds) || !gl_rect_valid(iconBounds)) continue;
        if (!gl_convert_rect_to_view(icon, iconBounds, overlay, &iconInOverlay) ||
            !gl_rect_valid(iconInOverlay)) continue;
        if (!gl_rect_overlaps_bounds(iconInOverlay, overlayBounds)) continue;

        bool widgetSizedItem = !isDock &&
            (iconInOverlay.w >= 88.0 || iconInOverlay.h >= 88.0 || gl_view_is_widget(icon));
        if (!widgetSizedItem) {
            iconInOverlay = gl_rect_scale_about_center(iconInOverlay, kGravityLiteSnapshotScale);
        }
        uint64_t physicsItem = 0;
        if (widgetSizedItem) {
            // Widget snapshots come back blank on iOS 26/27 because their
            // content is hosted by a remote WidgetKit layer. Move the live
            // widget view into the overlay instead so its content stays
            // visible while the physics animator drives it.
            uint64_t parent = gl_safe_msg(icon, "superview", 0, 0, 0, 0);
            GL_CGRect originalFrame;
            if (!r_is_objc_ptr(parent) || !gl_get_rect(icon, "frame", &originalFrame)) {
                snapshotFails++;
                continue;
            }
            uint64_t frameValue = gl_value_with_rect(originalFrame);
            if (!r_is_objc_ptr(frameValue)) {
                snapshotFails++;
                continue;
            }
            if (r_responds_main(icon, "setTranslatesAutoresizingMaskIntoConstraints:"))
                gl_set_bool(icon, "setTranslatesAutoresizingMaskIntoConstraints:", true);
            gl_reset_transform(icon);
            gl_set_bool(icon, "setHidden:", false);
            gl_set_double(icon, "setAlpha:", 1.0);
            gl_array_add(liveItems, icon);
            gl_array_add(liveParents, parent);
            gl_array_add(liveFrames, frameValue);
            r_msg2_main(overlay, "addSubview:", icon, 0, 0, 0);
            gl_set_rect(icon, "setFrame:", iconInOverlay);
            physicsItem = icon;
        } else {
            uint64_t snapshot = gl_snapshot_for_view(icon,
                                                     iconBounds,
                                                     iconInOverlay,
                                                     true,
                                                     false);
            if (!r_is_objc_ptr(snapshot)) {
                snapshotFails++;
                continue;
            }
            char snapBundle[192] = {0};
            if (gl_bundle_for_icon_view(icon, snapBundle, sizeof(snapBundle))) {
                uint64_t ns = r_nsstr_retained(snapBundle);
                if (r_is_objc_ptr(ns)) {
                    if (r_responds_main(snapshot, "setAccessibilityIdentifier:"))
                        r_msg2_main(snapshot, "setAccessibilityIdentifier:", ns, 0, 0, 0);
                    gl_release(ns);
                }
            }
            r_msg2_main(overlay, "addSubview:", snapshot, 0, 0, 0);
            gl_set_double(icon, "setAlpha:", 0.0);
            gl_set_bool(icon, "setHidden:", true);
            gl_array_add(hiddenIcons, icon);
            physicsItem = snapshot;
        }

        gl_array_add(snapshots, physicsItem);
        added++;
    }
    r_settle_us(oldSettle);

    if (added <= 0) {
        ch_logf("[GRAVITY] snapshot: no snapshots captured (icons=%d snapshotFails=%d).\n",
               iconCount, snapshotFails);
        gl_restore_live_items(liveItems, liveParents, liveFrames);
        gl_restore_hidden_icons(hiddenIcons);
        r_msg2_main(overlay, "removeFromSuperview", 0, 0, 0, 0);
        gl_release(overlay);
        gl_release(snapshots);
        gl_release(liveItems);
        gl_release(liveParents);
        gl_release(liveFrames);
        gl_release(hiddenIcons);
        return false;
    }
    uint64_t animator = gl_animator_for_reference_view(overlay);
    if (!r_is_objc_ptr(animator)) {
        gl_restore_live_items(liveItems, liveParents, liveFrames);
        gl_restore_hidden_icons(hiddenIcons);
        r_msg2_main(overlay, "removeFromSuperview", 0, 0, 0, 0);
        gl_release(overlay);
        gl_release(snapshots);
        gl_release(liveItems);
        gl_release(liveParents);
        gl_release(liveFrames);
        gl_release(hiddenIcons);
        return false;
    }

    // Keep the physics behaviors staged until Lara backgrounds. Otherwise the
    // whole simulation finishes behind Lara's window before the user reaches
    // the Home Screen.
    uint64_t pendingBehaviors = gl_new_remote("NSMutableArray");
    uint64_t collision = gl_alloc_init_with_items("UICollisionBehavior", snapshots);
    if (r_is_objc_ptr(collision)) {
        gl_set_bool(collision, "setTranslatesReferenceBoundsIntoBoundary:", true);
        if (r_responds_main(collision, "setCollisionMode:")) {
            r_msg2_main(collision, "setCollisionMode:", 3, 0, 0, 0);
        }
        if (r_is_objc_ptr(pendingBehaviors)) gl_array_add(pendingBehaviors, collision);
        gl_release(collision);
    }

    uint64_t itemBehavior = gl_alloc_init_with_items("UIDynamicItemBehavior", snapshots);
    if (r_is_objc_ptr(itemBehavior)) {
        gl_set_double(itemBehavior, "setElasticity:", config.bounce);
        gl_set_double(itemBehavior, "setFriction:", config.friction);
        gl_set_double(itemBehavior, "setDensity:", 1.0);
        gl_set_double(itemBehavior, "setResistance:", config.resistance);
        gl_set_double(itemBehavior, "setAngularResistance:", config.angularResistance);
        gl_set_bool(itemBehavior, "setAllowsRotation:", config.allowsRotation);
        if (r_is_objc_ptr(pendingBehaviors)) gl_array_add(pendingBehaviors, itemBehavior);
        gl_release(itemBehavior);
    }

    uint64_t gravity = gl_alloc_init_with_items("UIGravityBehavior", snapshots);
    if (r_is_objc_ptr(gravity)) {
        gl_set_double(gravity, "setAngle:", M_PI_2);
        gl_set_double(gravity, "setMagnitude:", config.magnitude);
        if (r_is_objc_ptr(pendingBehaviors)) gl_array_add(pendingBehaviors, gravity);
        int n = __atomic_load_n(&s_gravity_ptr_count, __ATOMIC_RELAXED);
        if (n < GL_GROUP_CAP) {
            s_gravity_ptrs[n] = gravity;
            __atomic_store_n(&s_gravity_ptr_count, n + 1, __ATOMIC_SEQ_CST);
        }
        gl_release(gravity);
    }

    uint64_t group = gl_new_remote("NSMutableDictionary");
    if (r_is_objc_ptr(group)) {
        gl_dict_set(group, "animator", animator);
        gl_dict_set(group, "pendingBehaviors", pendingBehaviors);
        gl_dict_set(group, "snapshots", snapshots);
        gl_dict_set(group, "liveItems", liveItems);
        gl_dict_set(group, "liveParents", liveParents);
        gl_dict_set(group, "liveFrames", liveFrames);
        gl_dict_set(group, "hiddenIcons", hiddenIcons);
        gl_dict_set(group, "listView", listView);
        gl_dict_set(group, "overlay", overlay);
        gl_array_add(groups, group);
        gl_release(group);
    } else {
        gl_restore_live_items(liveItems, liveParents, liveFrames);
        gl_restore_hidden_icons(hiddenIcons);
        gl_layout_list_view(listView);
        r_msg2_main(overlay, "removeFromSuperview", 0, 0, 0, 0);
        gl_release(animator);
        gl_release(overlay);
        gl_release(snapshots);
        gl_release(liveItems);
        gl_release(liveParents);
        gl_release(liveFrames);
        gl_release(hiddenIcons);
        if (pendingBehaviors) gl_release(pendingBehaviors);
        return false;
    }


    ch_logf("[GRAVITY] Captured %s snapshots: %d item(s), %d icon API view(s) + %d widget-sized view(s) (%.0f×%.0f pt)\n",
           isDock ? "dock" : "home screen",
           added,
           iconCount,
           largeItemCount,
           overlayFrame.w, overlayFrame.h);

    gl_release(animator);
    gl_release(overlay);
    gl_release(snapshots);
    gl_release(liveItems);
    gl_release(liveParents);
    gl_release(liveFrames);
    gl_release(hiddenIcons);
    if (pendingBehaviors) gl_release(pendingBehaviors);
    return true;
}

static uint64_t gl_double_number(double value)
{
    uint64_t cls = r_class("NSNumber");
    if (!r_is_objc_ptr(cls)) return 0;
    return r_msg2_main_raw(cls, "numberWithDouble:", &value, sizeof(value),
                           NULL, 0, NULL, 0, NULL, 0);
}

static uint64_t gl_keyframe_animation(const char *keyPath, const double *values,
                                      const double *times, int count, double duration)
{
    if (!keyPath || !values || count <= 0) return 0;
    uint64_t cls = r_class("CAKeyframeAnimation");
    if (!r_is_objc_ptr(cls)) return 0;
    uint64_t path = r_cfstr(keyPath);
    if (!path) return 0;
    uint64_t anim = r_msg2(cls, "alloc", 0, 0, 0, 0);
    if (r_is_objc_ptr(anim))
        anim = r_msg2_main(anim, "init", 0, 0, 0, 0);
    if (r_is_objc_ptr(anim) && r_responds_main(anim, "setKeyPath:"))
        r_msg2_main(anim, "setKeyPath:", path, 0, 0, 0);
    r_release(path);
    if (!r_is_objc_ptr(anim)) return 0;
    uint64_t vals = gl_new_remote("NSMutableArray");
    if (!r_is_objc_ptr(vals)) { r_release(anim); return 0; }
    for (int i = 0; i < count; i++) {
        uint64_t num = gl_double_number(values[i]);
        if (r_is_objc_ptr(num)) gl_array_add(vals, num);
    }
    r_msg2_main(anim, "setValues:", vals, 0, 0, 0);
    r_release(vals);
    if (times) {
        uint64_t tarr = gl_new_remote("NSMutableArray");
        if (r_is_objc_ptr(tarr)) {
            for (int i = 0; i < count; i++) {
                uint64_t num = gl_double_number(times[i]);
                if (r_is_objc_ptr(num)) gl_array_add(tarr, num);
            }
            r_msg2_main(anim, "setTimes:", tarr, 0, 0, 0);
            r_release(tarr);
        }
    }
    gl_set_double(anim, "setDuration:", duration);
    uint64_t forwards = r_cfstr("forwards");
    if (forwards) {
        r_msg2_main(anim, "setFillMode:", forwards, 0, 0, 0);
        r_release(forwards);
    }
    gl_set_bool(anim, "setRemovedOnCompletion:", false);
    return anim;
}

static void gl_remove_gravity_animations(uint64_t view)
{
    if (!r_is_objc_ptr(view)) return;
    uint64_t layer = gl_safe_msg(view, "layer", 0, 0, 0, 0);
    if (!r_is_objc_ptr(layer)) return;
    const char *keys[] = { "laraGravityFall", "laraGravitySpin", NULL };
    for (int i = 0; keys[i]; i++) {
        uint64_t key = r_cfstr(keys[i]);
        if (key) {
            if (r_responds_main(layer, "removeAnimationForKey:"))
                r_msg2_main(layer, "removeAnimationForKey:", key, 0, 0, 0);
            r_release(key);
        }
    }
}

// Gravity is applied as persistent Core Animation keyframes on each icon's
// view transform. SpringBoard lays icon views out again when a page is swiped;
// that overwrote UIDynamicAnimator's center positions and put icons back in the
// grid. A model transform translation plus a forwards-filling keyframe
// animation survives page layout passes and keeps the fallen icons on every
// page.
static bool gl_build_group_in_place(uint64_t groups,
                                    uint64_t listView,
                                    uint64_t iconViewCls,
                                    CHGravityConfig config,
                                    bool isDock)
{
    enum { ICON_CAP = 256 };
    uint64_t iconViews[ICON_CAP] = {0};
    int iconCount = ch_list_view_icon_views(listView, iconViews, ICON_CAP, true);
    GL_CGRect pageBounds = {0};
    if (!gl_get_rect(listView, "bounds", &pageBounds) || !gl_rect_valid(pageBounds)) {
        ch_logf("[GRAVITY] live: invalid page bounds\n");
        return false;
    }

    // Animate each real view once. A page relayout can unhide a source
    // underneath a snapshot, leaving two visible copies of the same icon.
    uint64_t host = listView;
    uint64_t liveItems = gl_new_remote("NSMutableArray");
    uint64_t liveParents = gl_new_remote("NSMutableArray");
    uint64_t liveFrames = gl_new_remote("NSMutableArray");
    if (!r_is_objc_ptr(liveItems) || !r_is_objc_ptr(liveParents) ||
        !r_is_objc_ptr(liveFrames)) {
        if (liveItems) gl_release(liveItems);
        if (liveParents) gl_release(liveParents);
        if (liveFrames) gl_release(liveFrames);
        return false;
    }

    gl_set_double(listView, "setAlpha:", 1.0);

    int added = 0;
    int largeItemCount = 0;
    if (!isDock) {
        largeItemCount = gl_collect_large_item_views(listView,
                                                         iconViewCls,
                                                         listView,
                                                         pageBounds,
                                                         iconViews,
                                                         iconCount,
                                                         ICON_CAP);
        largeItemCount += gl_collect_sibling_widget_views(listView,
                                                          iconViewCls,
                                                          listView,
                                                          pageBounds,
                                                          iconViews,
                                                          iconCount + largeItemCount,
                                                          ICON_CAP);
    }
    int itemCount = iconCount + largeItemCount;
    if (itemCount <= 0) {
        ch_logf("[GRAVITY] live: no SBIconViews or widgets on this page\n");
        gl_release(liveItems);
        gl_release(liveParents);
        gl_release(liveFrames);
        return false;
    }
    for (int i = 0; i < itemCount; i++) {
        uint64_t icon = iconViews[i];
        if (!r_is_objc_ptr(icon) || gl_ptr_seen(icon, iconViews, i) || gl_view_is_hidden(icon)) continue;
        bool isIcon = r_is_objc_ptr(iconViewCls) &&
            (r_msg2_main(icon, "isKindOfClass:", iconViewCls, 0, 0, 0) & 0xff) != 0;
        uint64_t parent = gl_safe_msg(icon, "superview", 0, 0, 0, 0);
        GL_CGRect frame;
        GL_CGRect iconBounds;
        GL_CGRect originalFrame;
        if (!r_is_objc_ptr(parent) ||
            !gl_get_rect(icon, "bounds", &iconBounds) ||
            !gl_rect_valid(iconBounds) ||
            !gl_get_rect(icon, "frame", &originalFrame) ||
            !gl_rect_valid(originalFrame) ||
            !gl_convert_rect_to_view(icon, iconBounds, listView, &frame) ||
            !gl_rect_valid(frame) ||
            !gl_rect_overlaps_bounds(frame, pageBounds)) {
            continue;
        }
        bool widgetItem = !isDock &&
            (gl_view_is_widget(icon) || frame.w >= 88.0 || frame.h >= 88.0);
        if (!widgetItem && !isIcon) continue;
        if (!widgetItem && !isDock && parent != host) continue;
        uint64_t frameValue = gl_value_with_rect(originalFrame);
        if (!r_is_objc_ptr(frameValue)) continue;
        gl_array_add(liveItems, icon);
        gl_array_add(liveParents, parent);
        gl_array_add(liveFrames, frameValue);
        // Nested Dock icons and widgets need coordinates in the animator's view.
        if (parent != host) {
            r_msg2_main(host, "addSubview:", icon, 0, 0, 0);
            gl_set_rect(icon, "setFrame:", frame);
        }
        added++;
    }
    if (added <= 0) {
        ch_logf("[GRAVITY] live: no visible items on page\n");
        gl_release(liveItems);
        gl_release(liveParents);
        gl_release(liveFrames);
        return false;
    }

    uint64_t animator = gl_animator_for_reference_view(host);
    if (!r_is_objc_ptr(animator)) {
        gl_restore_live_items(liveItems, liveParents, liveFrames);
        gl_layout_list_view(listView);
        gl_release(liveItems);
        gl_release(liveParents);
        gl_release(liveFrames);
        return false;
    }

    uint64_t pendingBehaviors = gl_new_remote("NSMutableArray");
    if (!r_is_objc_ptr(pendingBehaviors)) {
        gl_restore_live_items(liveItems, liveParents, liveFrames);
        gl_layout_list_view(listView);
        gl_release(animator);
        gl_release(liveItems);
        gl_release(liveParents);
        gl_release(liveFrames);
        return false;
    }
    uint64_t collision = gl_alloc_init_with_items("UICollisionBehavior", liveItems);
    if (r_is_objc_ptr(collision)) {
        gl_set_bool(collision, "setTranslatesReferenceBoundsIntoBoundary:", false);
        if (r_responds_main(collision, "setCollisionMode:"))
            r_msg2_main(collision, "setCollisionMode:", 3, 0, 0, 0);
        double left = 0.0;
        double top = 0.0;
        double right = pageBounds.w;
        double bottom = pageBounds.h;
        gl_collision_add_edge(collision, "lara.gravity.top",
                              (GL_CGPoint){left, top}, (GL_CGPoint){right, top});
        gl_collision_add_edge(collision, "lara.gravity.bottom",
                              (GL_CGPoint){left, bottom}, (GL_CGPoint){right, bottom});
        gl_collision_add_edge(collision, "lara.gravity.left",
                              (GL_CGPoint){left, top}, (GL_CGPoint){left, bottom});
        gl_collision_add_edge(collision, "lara.gravity.right",
                              (GL_CGPoint){right, top}, (GL_CGPoint){right, bottom});
        if (r_is_objc_ptr(pendingBehaviors)) gl_array_add(pendingBehaviors, collision);
        gl_release(collision);
    }
    uint64_t itemBehavior = gl_alloc_init_with_items("UIDynamicItemBehavior", liveItems);
    if (r_is_objc_ptr(itemBehavior)) {
        gl_set_double(itemBehavior, "setElasticity:", config.bounce);
        gl_set_double(itemBehavior, "setFriction:", config.friction);
        gl_set_double(itemBehavior, "setDensity:", 1.0);
        gl_set_double(itemBehavior, "setResistance:", config.resistance);
        gl_set_double(itemBehavior, "setAngularResistance:", config.angularResistance);
        gl_set_bool(itemBehavior, "setAllowsRotation:", config.allowsRotation);
        if (config.allowsRotation && r_responds_main(itemBehavior, "addAngularVelocity:forItem:")) {
            uint64_t n = gl_array_count(liveItems);
            if (n > 256) n = 256;
            for (uint64_t i = 0; i < n; i++) {
                uint64_t item = gl_array_object(liveItems, i);
                if (!r_is_objc_ptr(item)) continue;
                double spin = 0.65 + 0.07 * (double)(i % 6);
                if ((i & 1) != 0) spin = -spin;
                r_msg2_main_raw(itemBehavior, "addAngularVelocity:forItem:",
                                &spin, sizeof(spin), &item, sizeof(item),
                                NULL, 0, NULL, 0);
            }
        }
        if (r_is_objc_ptr(pendingBehaviors)) gl_array_add(pendingBehaviors, itemBehavior);
        gl_release(itemBehavior);
    }
    uint64_t gravity = gl_alloc_init_with_items("UIGravityBehavior", liveItems);
    if (r_is_objc_ptr(gravity)) {
        gl_set_double(gravity, "setAngle:", M_PI_2);
        gl_set_double(gravity, "setMagnitude:", config.magnitude);
        if (r_is_objc_ptr(pendingBehaviors)) gl_array_add(pendingBehaviors, gravity);
        gl_release(gravity);
    }

    uint64_t group = gl_new_remote("NSMutableDictionary");
    if (r_is_objc_ptr(group)) {
        gl_dict_set(group, "animator", animator);
        gl_dict_set(group, "pendingBehaviors", pendingBehaviors);
        gl_dict_set(group, "icons", liveItems);
        gl_dict_set(group, "snapshots", liveItems);
        gl_dict_set(group, "liveItems", liveItems);
        gl_dict_set(group, "liveParents", liveParents);
        gl_dict_set(group, "liveFrames", liveFrames);
        gl_dict_set(group, "listView", listView);
        gl_array_add(groups, group);
        if (r_is_objc_ptr(gravity) && r_is_objc_ptr(pendingBehaviors)) {
            int n = __atomic_load_n(&s_gravity_ptr_count, __ATOMIC_RELAXED);
            if (n < GL_GROUP_CAP) {
                s_gravity_ptrs[n] = gravity;
                __atomic_store_n(&s_gravity_ptr_count, n + 1, __ATOMIC_SEQ_CST);
            }
        }
        gl_release(group);
    } else {
        gl_restore_live_items(liveItems, liveParents, liveFrames);
        gl_layout_list_view(listView);
        gl_release(animator);
        gl_release(liveItems);
        gl_release(liveParents);
        gl_release(liveFrames);
        if (pendingBehaviors) gl_release(pendingBehaviors);
        return false;
    }

    ch_logf("[GRAVITY] Captured %s live: %d item(s), %d extra widget(s) page=%0.f×%.0f pt, pending physics\n",
           isDock ? "dock" : "home screen", added, largeItemCount, pageBounds.w, pageBounds.h);
    gl_release(animator);
    gl_release(liveItems);
    gl_release(liveParents);
    gl_release(liveFrames);
    if (pendingBehaviors) gl_release(pendingBehaviors);
    return true;
}

static bool gl_build_group(uint64_t groups,
                           uint64_t listView,
                           uint64_t iconViewCls,
                           CHGravityConfig config,
                           bool isDock,
                           bool useIOS26Path)
{
    (void)useIOS26Path;
    return gl_build_group_in_place(groups, listView, iconViewCls, config, isDock);
}

// MARK: - Control Center physics

static void gl_register_gravity_behavior(uint64_t gravity)
{
    if (!r_is_objc_ptr(gravity)) return;
    int count = __atomic_load_n(&s_gravity_ptr_count, __ATOMIC_SEQ_CST);
    if (count > GL_GROUP_CAP) count = GL_GROUP_CAP;
    // Reuse slots left by a previous Control Center capture so repeatedly
    // opening and closing Control Center does not exhaust the table.
    for (int i = 0; i < count; i++) {
        if (__atomic_load_n(&s_gravity_ptrs[i], __ATOMIC_SEQ_CST) == 0) {
            __atomic_store_n(&s_gravity_ptrs[i], gravity, __ATOMIC_SEQ_CST);
            return;
        }
    }
    if (count < GL_GROUP_CAP) {
        __atomic_store_n(&s_gravity_ptrs[count], gravity, __ATOMIC_SEQ_CST);
        __atomic_store_n(&s_gravity_ptr_count, count + 1, __ATOMIC_SEQ_CST);
    }
}

static void gl_unregister_gravity_behavior(uint64_t gravity)
{
    if (!r_is_objc_ptr(gravity)) return;
    int count = __atomic_load_n(&s_gravity_ptr_count, __ATOMIC_SEQ_CST);
    if (count > GL_GROUP_CAP) count = GL_GROUP_CAP;
    for (int i = 0; i < count; i++) {
        if (__atomic_load_n(&s_gravity_ptrs[i], __ATOMIC_RELAXED) == gravity)
            __atomic_store_n(&s_gravity_ptrs[i], (uint64_t)0, __ATOMIC_SEQ_CST);
    }
}

static uint64_t gl_control_center_controller(bool createIfNeeded)
{
    uint64_t cls = r_class("SBControlCenterController");
    if (!r_is_objc_ptr(cls)) return 0;
    uint64_t ctrl = gl_safe_msg(cls, "sharedInstanceIfExists", 0, 0, 0, 0);
    if (!r_is_objc_ptr(ctrl) && createIfNeeded)
        ctrl = gl_safe_msg(cls, "sharedInstance", 0, 0, 0, 0);
    return ctrl;
}

static bool gl_control_center_is_presented(uint64_t ctrl)
{
    if (!r_is_objc_ptr(ctrl)) return false;
    if (r_responds_main(ctrl, "isPresented"))
        return (r_msg2_main(ctrl, "isPresented", 0, 0, 0, 0) & 0xff) != 0;
    uint64_t vc = gl_safe_msg(ctrl, "viewController", 0, 0, 0, 0);
    if (!r_is_objc_ptr(vc)) vc = gl_safe_msg(ctrl, "_viewController", 0, 0, 0, 0);
    if (r_is_objc_ptr(vc) && r_responds_main(vc, "isActive"))
        return (r_msg2_main(vc, "isActive", 0, 0, 0, 0) & 0xff) != 0;
    uint64_t window = gl_safe_msg(ctrl, "window", 0, 0, 0, 0);
    if (!r_is_objc_ptr(window)) window = gl_safe_msg(ctrl, "_window", 0, 0, 0, 0);
    return r_is_objc_ptr(window) && !gl_view_is_hidden(window);
}

static bool gl_control_center_is_dismissing(uint64_t ctrl)
{
    if (!r_is_objc_ptr(ctrl)) return false;
    if (!r_responds_main(ctrl, "isPresentedOrDismissing") ||
        !r_responds_main(ctrl, "isPresented")) return false;
    bool presentedOrDismissing =
        (r_msg2_main(ctrl, "isPresentedOrDismissing", 0, 0, 0, 0) & 0xff) != 0;
    bool presented = (r_msg2_main(ctrl, "isPresented", 0, 0, 0, 0) & 0xff) != 0;
    return presentedOrDismissing && !presented;
}

static bool gl_cc_window_like(uint64_t window)
{
    if (!r_is_objc_ptr(window)) return false;
    if (gl_class_name_contains(window, "ControlCenter") ||
        gl_class_name_contains(window, "CCUI")) return true;
    uint64_t rootVC = gl_safe_msg(window, "rootViewController", 0, 0, 0, 0);
    if (r_is_objc_ptr(rootVC) &&
        (gl_class_name_contains(rootVC, "ControlCenter") ||
         gl_class_name_contains(rootVC, "CCUI"))) return true;
    return false;
}

static int gl_control_center_roots(uint64_t *roots, int cap, uint64_t *hostOut)
{
    if (!roots || cap <= 0) return 0;
    int n = 0;
    uint64_t window = 0;
    uint64_t ctrl = gl_control_center_controller(false);
    if (r_is_objc_ptr(ctrl)) {
        window = gl_safe_msg(ctrl, "window", 0, 0, 0, 0);
        if (!r_is_objc_ptr(window)) window = gl_safe_msg(ctrl, "_controlCenterWindow", 0, 0, 0, 0);
        if (!r_is_objc_ptr(window)) window = gl_safe_msg(ctrl, "_window", 0, 0, 0, 0);
        uint64_t vc = gl_safe_msg(ctrl, "viewController", 0, 0, 0, 0);
        if (!r_is_objc_ptr(vc)) vc = gl_safe_msg(ctrl, "_viewController", 0, 0, 0, 0);
        uint64_t rootView = r_is_objc_ptr(vc) ? gl_safe_msg(vc, "view", 0, 0, 0, 0) : 0;
        uint64_t collection = r_is_objc_ptr(vc)
            ? gl_safe_msg(vc, "overlayModuleCollectionView", 0, 0, 0, 0) : 0;
        if (!r_is_objc_ptr(collection) && r_is_objc_ptr(vc)) {
            uint64_t collectionVC = gl_safe_msg(vc, "moduleCollectionViewController", 0, 0, 0, 0);
            if (r_is_objc_ptr(collectionVC))
                collection = gl_safe_msg(collectionVC, "moduleCollectionView", 0, 0, 0, 0);
        }
        if (r_is_objc_ptr(window) && n < cap) roots[n++] = window;
        if (r_is_objc_ptr(collection) && collection != window && n < cap)
            roots[n++] = collection;
        if (r_is_objc_ptr(rootView) && rootView != window && rootView != collection && n < cap)
            roots[n++] = rootView;
        if (!r_is_objc_ptr(window) && r_is_objc_ptr(rootView))
            window = gl_view_window(rootView);
    }
    if (n == 0) {
        uint64_t appCls = r_class("UIApplication");
        uint64_t app = r_is_objc_ptr(appCls)
            ? gl_safe_msg(appCls, "sharedApplication", 0, 0, 0, 0) : 0;
        uint64_t wins = r_is_objc_ptr(app) ? gl_safe_msg(app, "windows", 0, 0, 0, 0) : 0;
        uint64_t wc = gl_array_count(wins);
        if (wc > 64) wc = 64;
        for (uint64_t i = 0; i < wc && n < cap; i++) {
            uint64_t win = gl_array_object(wins, i);
            if (gl_cc_window_like(win)) roots[n++] = win;
        }
        if (n > 0) window = roots[0];
    }
    if (hostOut) {
        uint64_t host = 0;
        if (r_is_objc_ptr(window)) host = window;
        else if (n > 0) {
            host = gl_view_window(roots[0]);
            if (!r_is_objc_ptr(host)) host = roots[0];
        }
        *hostOut = host;
    }
    return n;
}

static bool gl_cc_view_is_chrome(uint64_t view)
{
    if (!r_is_objc_ptr(view)) return true;
    char cls[192] = {0};
    ch_read_class_name(view, cls, sizeof(cls));
    if (!cls[0] || strcmp(cls, "<none>") == 0) return false;
    static const char *parts[] = {
        "Background", "Shadow", "Dimming", "Separator", "Gravity", "PageControl",
        "ScrollIndicator", "Gradient", "Header", "StatusBar", "Grabber", "Effect",
        "Material", "Blur", "Overlay", NULL
    };
    for (int i = 0; parts[i]; i++) {
        if (strstr(cls, parts[i]) != NULL) return true;
    }
    return false;
}

static bool gl_cc_module_class(uint64_t view)
{
    if (!r_is_objc_ptr(view)) return false;
    char cls[192] = {0};
    ch_read_class_name(view, cls, sizeof(cls));
    if (!cls[0] || strcmp(cls, "<none>") == 0) return false;
    if (strstr(cls, "ModuleCollection") != NULL || strstr(cls, "ScrollView") != NULL)
        return false;
    return strstr(cls, "ModuleContainerView") != NULL ||
           strstr(cls, "ModuleView") != NULL ||
           strstr(cls, "ControlHostView") != NULL ||
           strstr(cls, "ControlContainerView") != NULL ||
           strstr(cls, "ControlTemplateView") != NULL;
}

static int gl_cc_collect_from_root(uint64_t root,
                                   uint64_t overlay,
                                   GL_CGRect overlayBounds,
                                   uint64_t *items,
                                   int existing,
                                   int cap)
{
    (void)overlayBounds;
    if (!r_is_objc_ptr(root) || !items || existing >= cap) return 0;
    enum { QMAX = 512 };
    uint64_t q[QMAX] = {0};
    uint8_t depth[QMAX] = {0};
    int head = 0, tail = 0;
    q[tail] = root;
    depth[tail] = 0;
    tail++;
    int added = 0;

    while (head < tail && existing + added < cap) {
        uint64_t view = q[head];
        uint8_t d = depth[head];
        head++;
        if (!r_is_objc_ptr(view) || view == overlay) continue;
        if (gl_item_seen(items, existing + added, view)) continue;

        bool moduleClass = gl_cc_module_class(view);
        if (moduleClass) {
            if (!gl_view_is_hidden(view) && !gl_cc_view_is_chrome(view))
                items[existing + added++] = view;
            continue;
        }

        uint64_t subs = r_msg2_main_retained(view, "subviews");
        uint64_t cn = r_is_objc_ptr(subs) ? gl_array_count(subs) : 0;
        if (cn > 96) cn = 96;
        if (d < 12) {
            for (uint64_t i = 0; i < cn && tail < QMAX; i++) {
                uint64_t child = gl_array_object(subs, i);
                if (!r_is_objc_ptr(child) || child == overlay) continue;
                if (gl_item_seen(items, existing + added, child)) continue;
                q[tail] = child;
                depth[tail] = d + 1;
                tail++;
            }
        }
        if (r_is_objc_ptr(subs)) gl_release(subs);
    }
    return added;
}

static int gl_cc_collect_collection_fallback(const uint64_t *roots,
                                             int rootCount,
                                             uint64_t overlay,
                                             GL_CGRect overlayBounds,
                                             uint64_t *items,
                                             int existing,
                                             int cap)
{
    int added = 0;
    for (int r = 0; r < rootCount && existing + added < cap; r++) {
        uint64_t root = roots[r];
        if (!r_is_objc_ptr(root)) continue;
        if (!gl_class_name_contains(root, "CollectionView")) continue;
        uint64_t subs = r_msg2_main_retained(root, "subviews");
        uint64_t cn = r_is_objc_ptr(subs) ? gl_array_count(subs) : 0;
        if (cn > 96) cn = 96;
        for (uint64_t i = 0; i < cn && existing + added < cap; i++) {
            uint64_t child = gl_array_object(subs, i);
            if (!r_is_objc_ptr(child) || child == overlay) continue;
            if (gl_item_seen(items, existing + added, child)) continue;
            if (gl_view_is_hidden(child) || gl_cc_view_is_chrome(child)) continue;
            GL_CGRect bounds;
            GL_CGRect rect;
            if (!gl_get_rect(child, "bounds", &bounds) || !gl_rect_valid(bounds)) continue;
            if (!gl_convert_rect_to_view(child, bounds, overlay, &rect) ||
                !gl_rect_valid(rect)) continue;
            if (!gl_rect_overlaps_bounds(rect, overlayBounds)) continue;
            if (rect.w < 24.0 || rect.h < 24.0) continue;
            if (rect.w > overlayBounds.w * 0.98 && rect.h > overlayBounds.h * 0.98) continue;
            items[existing + added++] = child;
        }
        if (r_is_objc_ptr(subs)) gl_release(subs);
    }
    return added;
}

static bool gl_build_control_center_group(uint64_t groups, CHGravityConfig config)
{
    uint64_t roots[6] = {0};
    uint64_t host = 0;
    int rootCount = gl_control_center_roots(roots, 6, &host);
    if (rootCount <= 0 || !r_is_objc_ptr(host)) {
        ch_logf("[GRAVITY] Control Center: window/view unavailable\n");
        return false;
    }
    for (int i = 0; i < rootCount; i++) {
        if (!r_is_objc_ptr(roots[i])) continue;
        if (r_responds_main(roots[i], "layoutIfNeeded"))
            r_msg2_main(roots[i], "layoutIfNeeded", 0, 0, 0, 0);
    }

    GL_CGRect hostBounds;
    GL_CGRect overlayFrame = {0};
    if (!gl_get_rect(host, "bounds", &hostBounds) || !gl_rect_valid(hostBounds)) {
        ch_logf("[GRAVITY] Control Center: host bounds invalid\n");
        return false;
    }
    uint64_t overlay = gl_overlay_in_host(host, hostBounds, &overlayFrame);
    if (!r_is_objc_ptr(overlay)) {
        ch_logf("[GRAVITY] Control Center: overlay creation failed\n");
        return false;
    }
    GL_CGRect overlayBounds = {0.0, 0.0, overlayFrame.w, overlayFrame.h};

    enum { CC_CAND_CAP = 64, CC_ITEM_CAP = 48 };
    uint64_t candidates[CC_CAND_CAP] = {0};
    int candidateCount = 0;
    uint32_t oldSettle = r_settle_us(0);
    for (int i = 0; i < rootCount && candidateCount < CC_CAND_CAP; i++) {
        candidateCount += gl_cc_collect_from_root(roots[i], overlay, overlayBounds,
                                                 candidates, candidateCount, CC_CAND_CAP);
    }
    if (candidateCount <= 0) {
        candidateCount = gl_cc_collect_collection_fallback(roots, rootCount, overlay,
                                                            overlayBounds, candidates, 0,
                                                            CC_CAND_CAP);
    }
    r_settle_us(oldSettle);
    if (candidateCount <= 0) {
        ch_logf("[GRAVITY] Control Center: no module views found\n");
        r_msg2_main(overlay, "removeFromSuperview", 0, 0, 0, 0);
        gl_release(overlay);
        return false;
    }

    uint64_t snapshots = gl_new_remote("NSMutableArray");
    uint64_t liveItems = gl_new_remote("NSMutableArray");
    uint64_t liveParents = gl_new_remote("NSMutableArray");
    uint64_t liveFrames = gl_new_remote("NSMutableArray");
    uint64_t liveMaskChanged = gl_new_remote("NSMutableArray");
    uint64_t liveTransformViews = gl_new_remote("NSMutableArray");
    uint64_t liveTransforms = gl_new_remote("NSMutableArray");
    uint64_t hiddenIcons = gl_new_remote("NSMutableArray");
    if (!r_is_objc_ptr(snapshots) || !r_is_objc_ptr(liveItems) ||
        !r_is_objc_ptr(liveParents) || !r_is_objc_ptr(liveFrames) ||
        !r_is_objc_ptr(liveMaskChanged) || !r_is_objc_ptr(liveTransformViews) ||
        !r_is_objc_ptr(liveTransforms) || !r_is_objc_ptr(hiddenIcons)) {
        if (snapshots) gl_release(snapshots);
        if (liveItems) gl_release(liveItems);
        if (liveParents) gl_release(liveParents);
        if (liveFrames) gl_release(liveFrames);
        if (liveMaskChanged) gl_release(liveMaskChanged);
        if (liveTransformViews) gl_release(liveTransformViews);
        if (liveTransforms) gl_release(liveTransforms);
        if (hiddenIcons) gl_release(hiddenIcons);
        r_msg2_main(overlay, "removeFromSuperview", 0, 0, 0, 0);
        gl_release(overlay);
        return false;
    }

    uint64_t accepted[CC_ITEM_CAP] = {0};
    int acceptedCount = 0;
    int added = 0;
    int liveFallback = 0;
    int captureFails = 0;
    oldSettle = r_settle_us(0);
    for (int i = 0; i < candidateCount && acceptedCount < CC_ITEM_CAP; i++) {
        uint64_t view = candidates[i];
        if (!r_is_objc_ptr(view) || gl_view_is_hidden(view)) continue;
        if (gl_view_has_ancestor_in(view, accepted, acceptedCount)) continue;

        GL_CGRect bounds;
        GL_CGRect rect;
        if (!gl_get_rect(view, "bounds", &bounds) || !gl_rect_valid(bounds)) continue;
        if (!gl_convert_rect_to_view(view, bounds, overlay, &rect) || !gl_rect_valid(rect)) continue;
        if (!gl_rect_overlaps_bounds(rect, overlayBounds)) continue;
        if (rect.w < 24.0 || rect.h < 24.0) continue;
        if (rect.w > overlayBounds.w * 0.98 && rect.h > overlayBounds.h * 0.98) continue;
        double area = rect.w * rect.h;
        double overlayArea = overlayBounds.w * overlayBounds.h;
        if (overlayArea > 0.0 && area > overlayArea * 0.75) continue;

        uint64_t physicsItem = 0;
        uint64_t snapshot = gl_snapshot_for_view(view, bounds, rect, true, false);
        if (r_is_objc_ptr(snapshot)) {
            r_msg2_main(overlay, "addSubview:", snapshot, 0, 0, 0);
            gl_set_double(view, "setAlpha:", 0.0);
            gl_set_bool(view, "setHidden:", true);
            gl_array_add(hiddenIcons, view);
            physicsItem = snapshot;
        } else {
            uint64_t parent = gl_safe_msg(view, "superview", 0, 0, 0, 0);
            GL_CGRect originalFrame;
            if (!r_is_objc_ptr(parent) ||
                !gl_get_rect(view, "frame", &originalFrame) ||
                !gl_rect_valid(originalFrame)) {
                captureFails++;
                continue;
            }
            uint64_t frameValue = gl_value_with_rect(originalFrame);
            if (!r_is_objc_ptr(frameValue)) {
                captureFails++;
                continue;
            }
            GL_CGAffineTransform originalTransform = {1.0, 0.0, 0.0, 1.0, 0.0, 0.0};
            bool resetTransform = gl_get_transform(view, &originalTransform) &&
                !gl_transform_is_identity(originalTransform);
            uint64_t transformValue = 0;
            if (resetTransform) {
                transformValue = gl_value_with_transform(originalTransform);
                if (!r_is_objc_ptr(transformValue)) {
                    captureFails++;
                    continue;
                }
            }
            bool hadMask = true;
            if (r_responds_main(view, "translatesAutoresizingMaskIntoConstraints"))
                hadMask = (r_msg2_main(view, "translatesAutoresizingMaskIntoConstraints",
                                       0, 0, 0, 0) & 0xff) != 0;
            if (!hadMask && r_responds_main(view, "setTranslatesAutoresizingMaskIntoConstraints:")) {
                gl_set_bool(view, "setTranslatesAutoresizingMaskIntoConstraints:", true);
                gl_array_add(liveMaskChanged, view);
            }
            if (resetTransform) {
                gl_reset_transform(view);
                gl_array_add(liveTransformViews, view);
                gl_array_add(liveTransforms, transformValue);
            }
            gl_array_add(liveItems, view);
            gl_array_add(liveParents, parent);
            gl_array_add(liveFrames, frameValue);
            r_msg2_main(overlay, "addSubview:", view, 0, 0, 0);
            gl_set_rect(view, "setFrame:", rect);
            physicsItem = view;
            liveFallback++;
        }
        if (!r_is_objc_ptr(physicsItem)) continue;
        accepted[acceptedCount++] = view;
        gl_array_add(snapshots, physicsItem);
        added++;
    }
    r_settle_us(oldSettle);

    if (added <= 0) {
        ch_logf("[GRAVITY] Control Center: no module snapshots captured (candidates=%d fails=%d).\n",
               candidateCount, captureFails);
        gl_restore_live_items(liveItems, liveParents, liveFrames);
        gl_restore_live_mask_flags(liveMaskChanged);
        gl_restore_live_transforms(liveTransformViews, liveTransforms);
        gl_relayout_live_parents(liveParents);
        gl_restore_hidden_views(hiddenIcons);
        r_msg2_main(overlay, "removeFromSuperview", 0, 0, 0, 0);
        gl_release(overlay);
        gl_release(snapshots);
        gl_release(liveItems);
        gl_release(liveParents);
        gl_release(liveFrames);
        gl_release(liveMaskChanged);
        gl_release(liveTransformViews);
        gl_release(liveTransforms);
        gl_release(hiddenIcons);
        return false;
    }

    uint64_t animator = gl_animator_for_reference_view(overlay);
    uint64_t pendingBehaviors = r_is_objc_ptr(animator) ? gl_new_remote("NSMutableArray") : 0;
    if (!r_is_objc_ptr(animator) || !r_is_objc_ptr(pendingBehaviors)) {
        gl_restore_live_items(liveItems, liveParents, liveFrames);
        gl_restore_live_mask_flags(liveMaskChanged);
        gl_restore_live_transforms(liveTransformViews, liveTransforms);
        gl_relayout_live_parents(liveParents);
        gl_restore_hidden_views(hiddenIcons);
        r_msg2_main(overlay, "removeFromSuperview", 0, 0, 0, 0);
        if (r_is_objc_ptr(animator)) gl_release(animator);
        if (r_is_objc_ptr(pendingBehaviors)) gl_release(pendingBehaviors);
        gl_release(overlay);
        gl_release(snapshots);
        gl_release(liveItems);
        gl_release(liveParents);
        gl_release(liveFrames);
        gl_release(liveMaskChanged);
        gl_release(liveTransformViews);
        gl_release(liveTransforms);
        gl_release(hiddenIcons);
        return false;
    }

    uint64_t collision = gl_alloc_init_with_items("UICollisionBehavior", snapshots);
    if (r_is_objc_ptr(collision)) {
        gl_set_bool(collision, "setTranslatesReferenceBoundsIntoBoundary:", true);
        if (r_responds_main(collision, "setCollisionMode:"))
            r_msg2_main(collision, "setCollisionMode:", 3, 0, 0, 0);
        gl_array_add(pendingBehaviors, collision);
        gl_release(collision);
    }

    // Port of the GravityTiles playground: each Control Center module moves as
    // one piece with bounce/spin tuned for the rounded tiles.
    uint64_t itemBehavior = gl_alloc_init_with_items("UIDynamicItemBehavior", snapshots);
    if (r_is_objc_ptr(itemBehavior)) {
        gl_set_double(itemBehavior, "setElasticity:", config.bounce > 0.0 ? config.bounce : 0.43);
        gl_set_double(itemBehavior, "setFriction:", config.friction > 0.0 ? config.friction : 0.24);
        gl_set_double(itemBehavior, "setDensity:", 1.0);
        gl_set_double(itemBehavior, "setResistance:", config.resistance > 0.0 ? config.resistance : 0.35);
        gl_set_double(itemBehavior, "setAngularResistance:",
                      config.angularResistance > 0.0 ? config.angularResistance : 0.7);
        gl_set_bool(itemBehavior, "setAllowsRotation:", config.allowsRotation);
        if (config.allowsRotation && r_responds_main(itemBehavior, "addAngularVelocity:forItem:")) {
            uint64_t n = gl_array_count(snapshots);
            if (n > 256) n = 256;
            for (uint64_t j = 0; j < n; j++) {
                uint64_t item = gl_array_object(snapshots, j);
                if (!r_is_objc_ptr(item)) continue;
                double spin = 0.42 + 0.09 * (double)(j % 5);
                if ((j & 1) != 0) spin = -spin;
                r_msg2_main_raw(itemBehavior, "addAngularVelocity:forItem:",
                                &spin, sizeof(spin), &item, sizeof(item),
                                NULL, 0, NULL, 0);
            }
        }
        gl_array_add(pendingBehaviors, itemBehavior);
        gl_release(itemBehavior);
    }

    uint64_t gravity = gl_alloc_init_with_items("UIGravityBehavior", snapshots);
    if (r_is_objc_ptr(gravity)) {
        gl_set_double(gravity, "setAngle:", s_gravity_angle);
        gl_set_double(gravity, "setMagnitude:", config.magnitude > 0.0 ? config.magnitude : 1.0);
        gl_array_add(pendingBehaviors, gravity);
    }

    uint64_t ctrl = gl_control_center_controller(false);
    uint64_t group = gl_new_remote("NSMutableDictionary");
    if (r_is_objc_ptr(group)) {
        gl_dict_set(group, "animator", animator);
        gl_dict_set(group, "pendingBehaviors", pendingBehaviors);
        gl_dict_set(group, "snapshots", snapshots);
        gl_dict_set(group, "liveItems", liveItems);
        gl_dict_set(group, "liveParents", liveParents);
        gl_dict_set(group, "liveFrames", liveFrames);
        gl_dict_set(group, "liveMaskChanged", liveMaskChanged);
        gl_dict_set(group, "liveTransformViews", liveTransformViews);
        gl_dict_set(group, "liveTransforms", liveTransforms);
        gl_dict_set(group, "hiddenIcons", hiddenIcons);
        gl_dict_set(group, "overlay", overlay);
        gl_dict_set(group, "controlCenter", animator);
        if (r_is_objc_ptr(gravity)) {
            gl_dict_set(group, "ccGravityBehavior", gravity);
            gl_register_gravity_behavior(gravity);
        }
        if (r_is_objc_ptr(ctrl)) gl_dict_set(group, "ccController", ctrl);
        gl_array_add(groups, group);
        gl_release(group);
    } else {
        gl_restore_live_items(liveItems, liveParents, liveFrames);
        gl_restore_live_mask_flags(liveMaskChanged);
        gl_restore_live_transforms(liveTransformViews, liveTransforms);
        gl_relayout_live_parents(liveParents);
        gl_restore_hidden_views(hiddenIcons);
        r_msg2_main(overlay, "removeFromSuperview", 0, 0, 0, 0);
        gl_release(animator);
        gl_release(pendingBehaviors);
        gl_release(overlay);
        gl_release(snapshots);
        gl_release(liveItems);
        gl_release(liveParents);
        gl_release(liveFrames);
        gl_release(liveMaskChanged);
        gl_release(liveTransformViews);
        gl_release(liveTransforms);
        gl_release(hiddenIcons);
        if (r_is_objc_ptr(gravity)) gl_release(gravity);
        return false;
    }

    ch_logf("[GRAVITY] Captured Control Center: %d module(s), %d live fallback(s), %.0fx%.0f pt\n",
           added, liveFallback, overlayFrame.w, overlayFrame.h);
    if (r_is_objc_ptr(gravity)) gl_release(gravity);
    gl_release(animator);
    gl_release(pendingBehaviors);
    gl_release(overlay);
    gl_release(snapshots);
    gl_release(liveItems);
    gl_release(liveParents);
    gl_release(liveFrames);
    gl_release(liveMaskChanged);
    gl_release(liveTransformViews);
    gl_release(liveTransforms);
    gl_release(hiddenIcons);
    return true;
}

static int gl_release_pending_group_behaviors(uint64_t group)
{
    if (!r_is_objc_ptr(group)) return 0;
    if (r_is_objc_ptr(gl_dict_get(group, "started"))) return 0;
    uint64_t animator = gl_dict_get(group, "animator");
    uint64_t behaviors = gl_dict_get(group, "pendingBehaviors");
    if (!r_is_objc_ptr(animator) || !r_is_objc_ptr(behaviors)) return 0;
    uint64_t n = gl_array_count(behaviors);
    if (n > 16) n = 16;
    for (uint64_t j = 0; j < n; j++) {
        uint64_t behavior = gl_array_object(behaviors, j);
        if (r_is_objc_ptr(behavior))
            r_msg2_main(animator, "addBehavior:", behavior, 0, 0, 0);
    }
    gl_dict_set(group, "started", animator);
    return 1;
}

static void gl_teardown_control_center_group(uint64_t group)
{
    if (!r_is_objc_ptr(group)) return;
    uint64_t gravity = gl_dict_get(group, "ccGravityBehavior");
    gl_unregister_gravity_behavior(gravity);

    uint64_t animator = gl_dict_get(group, "animator");
    if (r_is_objc_ptr(animator))
        r_msg2_main(animator, "removeAllBehaviors", 0, 0, 0, 0);

    uint64_t snapshots = gl_dict_get(group, "snapshots");
    uint64_t sn = gl_array_count(snapshots);
    if (sn > 256) sn = 256;
    for (uint64_t j = 0; j < sn; j++) {
        uint64_t item = gl_array_object(snapshots, j);
        if (r_is_objc_ptr(item))
            r_msg2_main(item, "removeFromSuperview", 0, 0, 0, 0);
    }

    uint64_t liveItems = gl_dict_get(group, "liveItems");
    uint64_t liveParents = gl_dict_get(group, "liveParents");
    uint64_t liveFrames = gl_dict_get(group, "liveFrames");
    uint64_t liveMaskChanged = gl_dict_get(group, "liveMaskChanged");
    uint64_t liveTransformViews = gl_dict_get(group, "liveTransformViews");
    uint64_t liveTransforms = gl_dict_get(group, "liveTransforms");
    uint64_t hiddenIcons = gl_dict_get(group, "hiddenIcons");
    uint64_t overlay = gl_dict_get(group, "overlay");
    gl_restore_live_items(liveItems, liveParents, liveFrames);
    gl_restore_live_mask_flags(liveMaskChanged);
    gl_restore_live_transforms(liveTransformViews, liveTransforms);
    gl_relayout_live_parents(liveParents);
    gl_restore_hidden_views(hiddenIcons);
    if (r_is_objc_ptr(overlay))
        r_msg2_main(overlay, "removeFromSuperview", 0, 0, 0, 0);
}

static int gl_teardown_control_center_groups(uint64_t state)
{
    uint64_t groups = gl_dict_get(state, "groups");
    uint64_t count = gl_array_count(groups);
    if (count > GL_GROUP_CAP) count = GL_GROUP_CAP;
    int torn = 0;
    for (uint64_t i = count; i > 0; i--) {
        uint64_t index = i - 1;
        uint64_t group = gl_array_object(groups, index);
        if (!r_is_objc_ptr(group)) continue;
        if (!r_is_objc_ptr(gl_dict_get(group, "controlCenter"))) continue;
        gl_teardown_control_center_group(group);
        r_msg2(groups, "removeObjectAtIndex:", index, 0, 0, 0);
        torn++;
    }
    return torn;
}

static int gl_release_control_center_release_pending(uint64_t groups)
{
    uint64_t count = gl_array_count(groups);
    if (count > GL_GROUP_CAP) count = GL_GROUP_CAP;
    int released = 0;
    uint32_t oldSettle = r_settle_us(0);
    for (uint64_t i = 0; i < count; i++) {
        uint64_t group = gl_array_object(groups, i);
        if (!r_is_objc_ptr(group)) continue;
        if (!r_is_objc_ptr(gl_dict_get(group, "controlCenter"))) continue;
        released += gl_release_pending_group_behaviors(group);
    }
    r_settle_us(oldSettle);
    return released;
}

// Called from the live accelerometer poll (and the background release path).
// Control Center modules are only available once SpringBoard has actually
// presented the overlay, so capture happens on the closed -> open transition
// and the group is cleaned up again after dismissal.
static int gl_sync_control_center_physics(uint64_t state)
{
    if (!r_is_objc_ptr(state)) return 0;
    uint64_t groups = gl_dict_get(state, "groups");
    if (!r_is_objc_ptr(groups)) return 0;
    uint64_t count = gl_array_count(groups);
    if (count > GL_GROUP_CAP) count = GL_GROUP_CAP;
    bool hasGroup = false;
    for (uint64_t i = 0; i < count; i++) {
        uint64_t group = gl_array_object(groups, i);
        if (!r_is_objc_ptr(group)) continue;
        if (r_is_objc_ptr(gl_dict_get(group, "controlCenter"))) {
            hasGroup = true;
            break;
        }
    }

    if (!s_cc_enabled) {
        if (hasGroup) return gl_teardown_control_center_groups(state);
        return 0;
    }

    uint64_t ctrl = gl_control_center_controller(false);
    bool presented = gl_control_center_is_presented(ctrl);
    if (presented) {
        if (hasGroup) {
            int released = gl_release_control_center_release_pending(groups);
            if (released > 0) {
                s_gravity_animation_active = true;
                ch_logf("[GRAVITY] Physics released for Control Center (%d group(s))\n", released);
            }
            s_cc_presented = true;
            return released;
        }
        double now = gl_monotonic_seconds();
        if (!s_cc_presented) {
            s_cc_presented = true;
            s_cc_attempts = 0;
            // Let the Control Center presentation animation settle so module
            // bounds and transforms are captured at their final positions.
            s_cc_last_attempt = now;
        }
        if (s_cc_attempts >= 5) return 0;
        if (s_cc_last_attempt > 0.0 && now - s_cc_last_attempt < 0.35) return 0;
        s_cc_last_attempt = now;
        s_cc_attempts++;
        if (!gl_build_control_center_group(groups, s_cc_config)) return 0;
        int released = gl_release_control_center_release_pending(groups);
        if (released > 0) {
            s_gravity_animation_active = true;
            ch_logf("[GRAVITY] Physics released for Control Center (%d group(s))\n", released);
        }
        return released;
    }

    if (hasGroup) {
        if (gl_control_center_is_dismissing(ctrl)) return 0;
        int torn = gl_teardown_control_center_groups(state);
        if (torn > 0)
            ch_logf("[GRAVITY] Restored Control Center modules (%d group(s))\n", torn);
    }
    if (s_cc_presented) {
        s_cc_presented = false;
        s_cc_attempts = 0;
        s_cc_last_attempt = 0.0;
    }
    return 0;
}

static void gl_arm_control_center(CHGravityConfig config)
{
    s_cc_config = config;
    s_cc_enabled = config.includeControlCenter;
    s_cc_presented = false;
    s_cc_attempts = 0;
    s_cc_last_attempt = 0.0;
    if (s_cc_enabled)
        ch_logf("[GRAVITY] Control Center physics armed (captures when Control Center opens)\n");
}

static bool gl_gravity_stop_inner(void)
{
    __atomic_store_n(&s_gravity_ptr_count, 0, __ATOMIC_SEQ_CST);
    memset(s_gravity_ptrs, 0, sizeof(s_gravity_ptrs));
    s_cc_enabled = false;
    s_cc_presented = false;
    s_cc_attempts = 0;
    s_cc_last_attempt = 0.0;

    uint64_t ctrl = gl_icon_controller();
    if (!r_is_objc_ptr(ctrl)) {
        ch_logf("[GRAVITY] stop: SBIconController missing\n");
        return false;
    }
    ch_gravity_stop_motion();

    uint64_t state = gl_get_state(ctrl);
    if (!r_is_objc_ptr(state)) {
        int orphans = gl_cleanup_gravity_overlays_in_app_windows();
        if (orphans > 0)
            ch_logf("[GRAVITY] stop: removed %d orphaned overlay(s).\n", orphans);
        return true;
    }

    uint64_t groups = gl_dict_get(state, "groups");
    uint64_t count = gl_array_count(groups);
    if (count > GL_GROUP_CAP) count = GL_GROUP_CAP;
    int restoredIcons = 0;
    for (uint64_t i = 0; i < count; i++) {
        uint64_t group = gl_array_object(groups, i);
        uint64_t animator  = gl_dict_get(group, "animator");
        uint64_t icons     = gl_dict_get(group, "icons");
        uint64_t snapshots = gl_dict_get(group, "snapshots");
        uint64_t liveItems = gl_dict_get(group, "liveItems");
        uint64_t liveParents = gl_dict_get(group, "liveParents");
        uint64_t liveFrames = gl_dict_get(group, "liveFrames");
        uint64_t liveMaskChanged = gl_dict_get(group, "liveMaskChanged");
        uint64_t liveTransformViews = gl_dict_get(group, "liveTransformViews");
        uint64_t liveTransforms = gl_dict_get(group, "liveTransforms");
        uint64_t controlCenter = gl_dict_get(group, "controlCenter");
        uint64_t originalIcons = gl_dict_get(group, "originalIcons");
        uint64_t sources   = gl_dict_get(group, "sources");
        uint64_t listView  = gl_dict_get(group, "listView");
        uint64_t overlay   = gl_dict_get(group, "overlay");
        uint64_t pauseAssertions = gl_dict_get(group, "pauseAssertions");
        uint64_t copySnapshots = gl_dict_get(group, "copySnapshots");
        uint64_t hiddenIcons = gl_dict_get(group, "hiddenIcons");

        if (r_is_objc_ptr(animator)) {
            r_msg2_main(animator, "removeAllBehaviors", 0, 0, 0, 0);
        }
        if (r_is_objc_ptr(copySnapshots)) {
            uint64_t sn = gl_array_count(copySnapshots);
            if (sn > 256) sn = 256;
            for (uint64_t j = 0; j < sn; j++) {
                uint64_t snap = gl_array_object(copySnapshots, j);
                if (r_is_objc_ptr(snap))
                    r_msg2_main(snap, "removeFromSuperview", 0, 0, 0, 0);
            }
        }

        if (r_is_objc_ptr(pauseAssertions) && r_is_objc_ptr(listView)) {
            uint64_t pn = gl_array_count(pauseAssertions);
            if (pn > 256) pn = 256;
            for (uint64_t j = 0; j < pn; j++) {
                uint64_t assertion = gl_array_object(pauseAssertions, j);
                if (!r_is_objc_ptr(assertion)) continue;
                if (r_responds_main(listView, "removePauseLayoutAssertion:"))
                    r_msg2_main(listView, "removePauseLayoutAssertion:", assertion, 0, 0, 0);
                else if (r_responds_main(assertion, "invalidate"))
                    r_msg2_main(assertion, "invalidate", 0, 0, 0, 0);
            }
        }

        uint64_t resetItems = r_is_objc_ptr(icons) ? icons : snapshots;
        uint64_t n = gl_array_count(resetItems);
        if (n > 256) n = 256;
        for (uint64_t j = 0; j < n; j++) {
            uint64_t item = gl_array_object(resetItems, j);
            if (!r_is_objc_ptr(item)) continue;
            gl_remove_gravity_animations(item);
            gl_reset_transform(item);
            restoredIcons++;
        }

        gl_restore_live_items(liveItems, liveParents, liveFrames);
        gl_restore_live_mask_flags(liveMaskChanged);
        gl_restore_live_transforms(liveTransformViews, liveTransforms);
        if (r_is_objc_ptr(controlCenter))
            gl_relayout_live_parents(liveParents);
        restoredIcons += gl_unhide_icon_array(originalIcons);
        if (r_is_objc_ptr(controlCenter))
            gl_restore_hidden_views(hiddenIcons);
        else
            gl_restore_hidden_icons(hiddenIcons);
        gl_set_array_views_alpha(sources, 1.0);
        if (r_is_objc_ptr(listView)) {
            gl_set_double(listView, "setAlpha:", 1.0);
            gl_layout_list_view(listView);
        }

        if (r_is_objc_ptr(overlay)) {
            r_msg2_main(overlay, "removeFromSuperview", 0, 0, 0, 0);
        }
    }
    gl_set_state(ctrl, 0);
    s_gravity_animation_active = false;
    int orphans = gl_cleanup_gravity_overlays_in_app_windows();
    if (orphans > 0)
        ch_logf("[GRAVITY] Cleaned up %d orphaned overlay(s) and restored %d icons.\n", orphans, restoredIcons);
    else
        ch_logf("[GRAVITY] Restored %d icons to the home screen.\n", restoredIcons);
    return true;
}

bool ch_gravity_stop(void)
{
    int oldMode = r_settle_get_mode();
    r_settle_set_mode(2);
    bool ok = gl_gravity_stop_inner();
    r_settle_set_mode(oldMode);
    return ok;
}

// Called while Lara is moving to the background, before RemoteCall/KRW are
// torn down. Releases the staged physics behaviors so the icons are seen
// falling and colliding as the Home Screen becomes visible.
bool ch_gravity_start_pending(void)
{
    uint64_t ctrl = gl_icon_controller();
    uint64_t state = r_is_objc_ptr(ctrl) ? gl_get_state(ctrl) : 0;
    if (!r_is_objc_ptr(state)) return false;
    uint64_t groups = gl_dict_get(state, "groups");
    uint64_t count = gl_array_count(groups);
    if (count > GL_GROUP_CAP) count = GL_GROUP_CAP;
    int started = 0;
    uint32_t oldSettle = r_settle_us(0);
    for (uint64_t i = 0; i < count; i++) {
        uint64_t group = gl_array_object(groups, i);
        if (!r_is_objc_ptr(group)) continue;
        if (r_is_objc_ptr(gl_dict_get(group, "started"))) continue;
        // Control Center tiles stay staged until Control Center is presented.
        if (r_is_objc_ptr(gl_dict_get(group, "controlCenter"))) continue;
        started += gl_release_pending_group_behaviors(group);
    }
    (void)gl_sync_control_center_physics(state);
    r_settle_us(oldSettle);
    if (started > 0) {
        s_gravity_animation_active = true;
        ch_logf("[GRAVITY] Physics released on background for %d page(s)\n", started);
    }
    return started > 0;
}

static bool gl_gravity_apply_inner(CHGravityConfig config)
{
    if (config.magnitude <= 0.0) config.magnitude = 1.0;
    if (config.bounce < 0.0) config.bounce = 0.0;
    if (config.bounce > 1.0) config.bounce = 1.0;
    if (config.friction < 0.0) config.friction = 0.0;
    if (config.friction > 1.0) config.friction = 1.0;
    if (config.resistance < 0.0) config.resistance = 0.0;
    if (config.explosionForce <= 0.0) config.explosionForce = 1.0;

    uint64_t ctrl = gl_icon_controller();
    if (!r_is_objc_ptr(ctrl)) {
        ch_logf("[GRAVITY] SBIconController missing\n");
        return false;
    }
    (void)ch_gravity_stop();
    s_gravity_animation_active = false;
    __atomic_store_n(&s_gravity_ptr_count, 0, __ATOMIC_SEQ_CST);
    memset(s_gravity_ptrs, 0, sizeof(s_gravity_ptrs));
    s_cc_enabled = false;
    s_cc_presented = false;
    s_cc_attempts = 0;
    s_cc_last_attempt = 0.0;

    uint64_t iconViewCls = r_class("SBIconView");
    if (!r_is_objc_ptr(iconViewCls)) {
        ch_logf("[GRAVITY] SpringBoard icon classes not found.\n");
        return false;
    }
    int iosMajor = gl_remote_ios_major();
    bool ios26Detected = iosMajor == 26;
    bool ios17Detected = iosMajor == 17;
    // iOS 27 changed the SpringBoard icon-list hierarchy that the live-icon
    // path walks; use the generic snapshot/overlay path there instead of
    // failing the whole apply. (The snapshot path still moves the real icons
    // via liveItems/liveParents and restores them on stop.)
    bool useLiveIconPath = ios26Detected || ios17Detected;
    ch_logf("[GRAVITY] Using iOS %d %s path.\n",
           iosMajor > 0 ? iosMajor : 0,
           useLiveIconPath
               ? "live icon"
               : "snapshot");
    ch_logf("[GRAVITY] Resolving SpringBoard icon lists...\n");

    uint64_t mgr = gl_icon_manager(ctrl);

    uint64_t state = gl_new_remote("NSMutableDictionary");
    uint64_t groups = gl_new_remote("NSMutableArray");
    if (!r_is_objc_ptr(state) || !r_is_objc_ptr(groups)) {
        if (state) gl_release(state);
        if (groups) gl_release(groups);
        ch_logf("[GRAVITY] state allocation failed\n");
        return false;
    }

    int built = 0;
    bool homeBuilt = false;
    bool dockBuilt = false;

    if (useLiveIconPath) {
        uint64_t listViewCls = r_class("SBIconListView");
        if (!r_is_objc_ptr(listViewCls)) {
            gl_release(groups);
            gl_release(state);
            ch_logf("[GRAVITY] Home screen icon list class lookup failed.\n");
            return false;
        }

        enum { LV_CAP = 64 };
        uint64_t processed[LV_CAP] = {0};
        int processedCount = 0;
        uint64_t dockListView = gl_dock_list_view(ctrl, mgr);

        uint64_t currentListView = gl_current_root_list_view_ios26_legacy(ctrl);
        if (r_is_objc_ptr(currentListView) &&
            (r_msg2(currentListView, "isKindOfClass:", listViewCls, 0, 0, 0) & 0xff) != 0) {
            ch_logf("[GRAVITY] Capturing current home screen page...\n");
            if (gl_build_group(groups, currentListView, iconViewCls, config, false, true)) {
                if (processedCount < LV_CAP) processed[processedCount++] = currentListView;
                built++;
                homeBuilt = true;
            } else {
                ch_logf("[GRAVITY] Current page was not ready; checking visible pages...\n");
            }
        }

        uint64_t listViews[LV_CAP] = {0};
        int count = gl_collect_home_list_views(ctrl, mgr, listViews, LV_CAP);
        if (count <= 0) {
            count = ch_collect_views_in_windows_main(listViewCls, listViews, LV_CAP);
        }
        if (count <= 0) {
            uint64_t rootFC = gl_safe_msg(mgr, "rootFolderController", 0, 0, 0, 0);
            if (!r_is_objc_ptr(rootFC)) rootFC = gl_safe_msg(mgr, "_rootFolderController", 0, 0, 0, 0);
            uint64_t rootView = gl_safe_msg(rootFC, "rootFolderView", 0, 0, 0, 0);
            if (r_is_objc_ptr(rootView)) {
                count = ch_collect_views_main(rootView, listViewCls, listViews, LV_CAP);
            }
        }

        for (int i = 0; i < count; i++) {
            uint64_t listView = listViews[i];
            if (!r_is_objc_ptr(listView)) continue;
            if (gl_ptr_seen(listView, processed, processedCount)) continue;

            bool isDock = (dockListView && listView == dockListView);
            if (isDock) continue;
            if (processedCount < LV_CAP) processed[processedCount++] = listView;

            ch_logf("[GRAVITY] Capturing visible home screen page %d/%d...\n",
                   i + 1, count);
            if (gl_build_group(groups, listView, iconViewCls, config, false, true)) {
                built++;
                homeBuilt = true;
            }
        }

        if (r_is_objc_ptr(dockListView) && config.includeDock &&
            !gl_ptr_seen(dockListView, processed, processedCount)) {
            if (processedCount < LV_CAP) processed[processedCount++] = dockListView;
            ch_logf("[GRAVITY] Capturing dock icons...\n");
            if (gl_build_group(groups, dockListView, iconViewCls, config, true, true)) {
                built++;
                dockBuilt = true;
            } else {
                ch_logf("[GRAVITY] Dock icons were not ready.\n");
            }
        }

        if (built <= 0) {
            gl_release(groups);
            gl_release(state);
            ch_logf("[GRAVITY] No icon groups could be captured from %d visible page(s).\n",
                   count);
            return false;
        }

        ch_logf("[GRAVITY] Installing physics behaviors in SpringBoard...\n");
        gl_dict_set(state, "groups", groups);
        gl_set_state(ctrl, state);
        s_gravity_animation_active = true;
        gl_arm_control_center(config);
        ch_logf("[GRAVITY] Physics started — groups=%d home=%d dock=%d visiblePages=%d\n",
               built, homeBuilt, dockBuilt, count);
        ch_logf("[WARN] TO STOP GRAVITY: USE APP SWITCHER TO RETURN TO CYANIDE AND DEACTIVATE.\n");

        gl_release(groups);
        gl_release(state);
        return true;
    }

    bool homeListResolved = false;
    bool homeCaptureLogged = false;
    uint64_t dockListView = gl_dock_list_view(ctrl, mgr);
    uint32_t oldCollectSettle = r_settle_us(0);
    for (int attempt = 0; attempt < 3 && !homeBuilt; attempt++) {
        if (attempt > 0) ch_logf("[GRAVITY] Retrying home screen capture (%d/3)...\n", attempt + 1);
        uint64_t homeViews[64] = {0};
        int homeCount = gl_collect_home_list_views(ctrl, mgr, homeViews, 64);
        if (homeCount > 0) {
            homeListResolved = true;
            if (!homeCaptureLogged) {
                ch_logf("[GRAVITY] Capturing home screen icons (%d page(s))...\n", homeCount);
                homeCaptureLogged = true;
            }
            int capturedPages = 0;
            for (int i = 0; i < homeCount; i++) {
                uint64_t listView = homeViews[i];
                if (!r_is_objc_ptr(listView)) continue;
                if (r_is_objc_ptr(dockListView) && listView == dockListView) continue;
                if (gl_build_group(groups, listView, iconViewCls, config, false, false)) {
                    built++;
                    homeBuilt = true;
                    capturedPages++;
                }
            }
            if (capturedPages > 0) {
                ch_logf("[GRAVITY] Captured %d home page(s)\n", capturedPages);
                break;
            }
        }
        if (attempt == 0) ch_logf("[GRAVITY] Waiting for home screen icon list/window...\n");
        usleep(100000);
    }
    r_settle_us(oldCollectSettle);

    if (!homeBuilt) {
        // Last-resort direct window capture: collect visible SBIconViews from
        // the SpringBoard key window and move them into a full-window overlay.
        // This bypasses the list-view selector hierarchy that changed on
        // iOS 27 and returned only one icon view in reporter logs.
        uint64_t appCls = r_class("UIApplication");
        uint64_t app = r_is_objc_ptr(appCls) ? gl_safe_msg(appCls, "sharedApplication", 0, 0, 0, 0) : 0;
        if (r_is_objc_ptr(app)) {
            ch_logf("[GRAVITY] Direct window icon capture fallback...\n");
            uint64_t wins = gl_safe_msg(app, "windows", 0, 0, 0, 0);
            uint64_t wc = gl_array_count(wins);
            if (wc > 64) wc = 64;
            for (uint64_t wi = 0; wi < wc && !homeBuilt; wi++) {
                uint64_t win = gl_array_object(wins, wi);
                if (!r_is_objc_ptr(win)) continue;
                uint64_t sample[4] = {0};
                if (ch_collect_views_main(win, iconViewCls, sample, 4) <= 0) continue;
                ch_logf("[GRAVITY] Direct window %llu has SBIconViews; capturing live icons...\n", (unsigned long long)wi);
                if (gl_build_group_ios26_per_icon(groups, win, iconViewCls, config, false)) {
                    built++;
                    homeBuilt = true;
                }
            }
        }
    }

    if (!homeBuilt) {
        ch_logf("[GRAVITY] Home screen icon list %s on %s path.\n",
               homeListResolved ? "was found, but could not be captured" : "was not found",
               "snapshot");
        gl_release(groups);
        gl_release(state);
        return false;
    }

    if (config.includeDock) {
        ch_logf("[GRAVITY] Resolving dock icon list...\n");
        if (!r_is_objc_ptr(dockListView))
            dockListView = gl_dock_list_view_for_path(ctrl, mgr, false);
        if (r_is_objc_ptr(dockListView)) {
            ch_logf("[GRAVITY] Capturing dock icons...\n");
            if (gl_build_group(groups, dockListView, iconViewCls, config, true, false)) {
                built++;
                dockBuilt = true;
            }
        }
    }

    if (built <= 0) {
        gl_release(groups);
        gl_release(state);
        ch_logf("[GRAVITY] No icon groups created.\n");
        return false;
    }

    ch_logf("[GRAVITY] Installing physics behaviors in SpringBoard...\n");
    gl_dict_set(state, "groups", groups);
    gl_set_state(ctrl, state);
    s_gravity_animation_active = true;
    gl_arm_control_center(config);
    ch_logf("[GRAVITY] Physics started — magnitude=%.1fx, bounce=%.2f, friction=%.2f%s\n",
           config.magnitude, config.bounce, config.friction,
           dockBuilt ? ", dock included" : "");
    ch_logf("[WARN] TO STOP GRAVITY: USE APP SWITCHER TO RETURN TO CYANIDE AND DEACTIVATE.\n");

    gl_release(groups);
    gl_release(state);
    return true;
}

bool ch_gravity_apply(CHGravityConfig config)
{
    // RemoteCall settle sleeps are useful for slow tweak chains but made the
    // Gravity capture loop take ~55 s (1105 settles) before failing (#106
    // follow-up). Disable settle sleeps for the duration of the apply.
    int oldMode = r_settle_get_mode();
    r_settle_set_mode(2);
    bool ok = gl_gravity_apply_inner(config);
    r_settle_set_mode(oldMode);
    return ok;
}

bool ch_gravity_explosion(double force)
{
    if (force <= 0.0) force = 1.0;

    uint64_t ctrl = gl_icon_controller();
    uint64_t state = r_is_objc_ptr(ctrl) ? gl_get_state(ctrl) : 0;
    if (!r_is_objc_ptr(state)) return false;

    uint64_t pushCls = r_class("UIPushBehavior");
    if (!r_is_objc_ptr(pushCls)) return false;

    uint64_t groups = gl_dict_get(state, "groups");
    uint64_t count = gl_array_count(groups);
    if (count > GL_GROUP_CAP) count = GL_GROUP_CAP;

    int pulses = 0;
    for (uint64_t i = 0; i < count; i++) {
        uint64_t group = gl_array_object(groups, i);
        uint64_t animator  = gl_dict_get(group, "animator");
        uint64_t snapshots = gl_dict_get(group, "snapshots");
        if (!r_is_objc_ptr(animator) || !r_is_objc_ptr(snapshots)) continue;

        gl_remove_push_behaviors(animator);

        uint64_t obj = r_msg2(pushCls, "alloc", 0, 0, 0, 0);
        uint64_t push = r_is_objc_ptr(obj)
            ? r_msg2_main(obj, "initWithItems:mode:", snapshots, 1, 0, 0)
            : 0;
        if (!r_is_objc_ptr(push)) continue;

        double angle = ((double)arc4random_uniform(62832) / 10000.0);
        gl_set_double(push, "setAngle:", angle);
        gl_set_double(push, "setMagnitude:", force);
        r_msg2_main(animator, "addBehavior:", push, 0, 0, 0);
        gl_set_bool(push, "setActive:", true);
        gl_release(push);
        pulses++;
    }

    if (pulses > 0)
        ch_logf("[GRAVITY] Shake pulse applied to %d group(s).\n", pulses);
    return pulses > 0;
}

bool ch_gravity_set_accelerometer_angle(double angle)
{
    if (!(angle == angle) || angle < -M_PI * 4.0 || angle > M_PI * 4.0) return false;
    s_gravity_angle = angle;
    int count = __atomic_load_n(&s_gravity_ptr_count, __ATOMIC_SEQ_CST);
    if (count <= 0) return s_gravity_animation_active;
    uint32_t oldSettle = r_settle_us(0);
    for (int i = 0; i < count; i++) {
        uint64_t gb = s_gravity_ptrs[i];
        if (!r_is_objc_ptr(gb)) continue;
        gl_set_double(gb, "setAngle:", angle);
        gl_set_double(gb, "setMagnitude:", s_gravity_magnitude);
    }
    r_settle_us(oldSettle);
    return true;
}

// Runs inside SpringBoard, which stays foreground while Lara is backgrounded.
// Polling CMMotionManager.deviceMotion from the Lara background task lets the
// gravity angle keep following the accelerometer during the fall.
bool ch_gravity_live_active(void)
{
    uint64_t ctrl = gl_icon_controller();
    uint64_t state = r_is_objc_ptr(ctrl) ? gl_get_state(ctrl) : 0;
    if (!r_is_objc_ptr(state)) return false;
    uint64_t groups = gl_dict_get(state, "groups");
    uint64_t count = gl_array_count(groups);
    if (count > GL_GROUP_CAP) count = GL_GROUP_CAP;
    for (uint64_t i = 0; i < count; i++) {
        uint64_t group = gl_array_object(groups, i);
        if (!r_is_objc_ptr(group)) continue;
        if (r_is_objc_ptr(gl_dict_get(group, "animator")))
            return true;
    }
    return false;
}

bool ch_gravity_motion_start(void)
{
    uint64_t ctrl = gl_icon_controller();
    uint64_t state = r_is_objc_ptr(ctrl) ? gl_get_state(ctrl) : 0;
    if (!r_is_objc_ptr(state)) return false;
    uint64_t manager = gl_dict_get(state, "motionManager");
    if (!r_is_objc_ptr(manager)) {
        uint64_t cls = r_class("CMMotionManager");
        if (!r_is_objc_ptr(cls)) {
            ch_logf("[GRAVITY] CMMotionManager unavailable in SpringBoard\n");
            return false;
        }
        manager = r_msg2(cls, "alloc", 0, 0, 0, 0);
        if (!r_is_objc_ptr(manager)) return false;
        manager = r_msg2_main(manager, "init", 0, 0, 0, 0);
        if (!r_is_objc_ptr(manager)) return false;
        gl_set_double(manager, "setDeviceMotionUpdateInterval:", 0.05);
        gl_dict_set(state, "motionManager", manager);
        gl_release(manager);
    }
    if (r_responds_main(manager, "isDeviceMotionAvailable") &&
        (r_msg2_main(manager, "isDeviceMotionAvailable", 0, 0, 0, 0) & 0xff) == 0) {
        ch_logf("[GRAVITY] device motion unavailable in SpringBoard\n");
        return false;
    }
    uint64_t uidCls = r_class("UIDevice");
    uint64_t device = r_is_objc_ptr(uidCls) ? r_msg2(uidCls, "currentDevice", 0, 0, 0, 0) : 0;
    if (r_is_objc_ptr(device)) {
        int orientation = (int)(r_msg2_main(device, "orientation", 0, 0, 0, 0) & 0x7fffffff);
        if (orientation >= 1 && orientation <= 4)
            s_gravity_last_device_orientation = orientation;
    }
    if (r_responds_main(manager, "isDeviceMotionActive") &&
        (r_msg2_main(manager, "isDeviceMotionActive", 0, 0, 0, 0) & 0xff) != 0)
        return true;
    if (r_responds_main(manager, "startDeviceMotionUpdates"))
        r_msg2_main(manager, "startDeviceMotionUpdates", 0, 0, 0, 0);
    ch_logf("[GRAVITY] SpringBoard device motion started (orientation=%d)\n",
            s_gravity_last_device_orientation);
    return true;
}

bool ch_gravity_poll_motion(void)
{
    uint32_t oldSettle = r_settle_us(0);
    uint64_t ctrl = gl_icon_controller();
    uint64_t state = r_is_objc_ptr(ctrl) ? gl_get_state(ctrl) : 0;
    if (!r_is_objc_ptr(state)) { r_settle_us(oldSettle); return false; }
    // Control Center is captured and released while it is presented, so sync
    // here independently of whether a motion sample is available.
    (void)gl_sync_control_center_physics(state);
    uint64_t manager = gl_dict_get(state, "motionManager");
    if (!r_is_objc_ptr(manager)) { r_settle_us(oldSettle); return false; }
    uint64_t motion = gl_safe_msg(manager, "deviceMotion", 0, 0, 0, 0);
    if (!r_is_objc_ptr(motion)) { r_settle_us(oldSettle); return false; }
    struct { double x, y, z; } g = { 0.0, 0.0, 0.0 };
    if (!r_msg2_main_struct_ret(motion, "gravity", &g, sizeof(g),
                                NULL, 0, NULL, 0, NULL, 0, NULL, 0)) {
        r_settle_us(oldSettle);
        return false;
    }
    uint64_t uidCls = r_class("UIDevice");
    uint64_t device = r_is_objc_ptr(uidCls) ? r_msg2(uidCls, "currentDevice", 0, 0, 0, 0) : 0;
    int orientation = r_is_objc_ptr(device)
        ? (int)(r_msg2_main(device, "orientation", 0, 0, 0, 0) & 0x7fffffff) : 0;
    if (orientation >= 1 && orientation <= 4)
        s_gravity_last_device_orientation = orientation;
    else
        orientation = s_gravity_last_device_orientation;
    double dx = 0.0, dy = 0.0;
    switch (orientation) {
    case 2: // UIDeviceOrientationPortraitUpsideDown
        dx = -g.x; dy = g.y;
        break;
    case 3: // UIDeviceOrientationLandscapeLeft (home button right)
        dx = -g.y; dy = -g.x;
        break;
    case 4: // UIDeviceOrientationLandscapeRight (home button left)
        dx = g.y; dy = g.x;
        break;
    default: // Portrait
        dx = g.x; dy = -g.y;
        break;
    }
    bool ok = false;
    if (hypot(dx, dy) >= 0.2) {
        double angle = atan2(dy, dx);
        ok = ch_gravity_set_accelerometer_angle(angle);
    }
    r_settle_us(oldSettle);
    return ok;
}

void ch_gravity_stop_motion(void)
{
    uint64_t ctrl = gl_icon_controller();
    uint64_t state = r_is_objc_ptr(ctrl) ? gl_get_state(ctrl) : 0;
    if (!r_is_objc_ptr(state)) return;
    uint64_t manager = gl_dict_get(state, "motionManager");
    if (r_is_objc_ptr(manager) && r_responds_main(manager, "stopDeviceMotionUpdates"))
        r_msg2_main(manager, "stopDeviceMotionUpdates", 0, 0, 0, 0);
}

bool ch_gravity_update_angle(double angle, double magnitude)
{
    s_gravity_angle = angle;
    s_gravity_magnitude = magnitude;
    int count = __atomic_load_n(&s_gravity_ptr_count, __ATOMIC_SEQ_CST);
    if (count <= 0) return s_gravity_animation_active;
    uint32_t oldSettle = r_settle_us(0);
    for (int i = 0; i < count; i++) {
        uint64_t gb = s_gravity_ptrs[i];
        if (!r_is_objc_ptr(gb)) continue;
        gl_set_double(gb, "setAngle:", angle);
        gl_set_double(gb, "setMagnitude:", magnitude);
    }
    r_settle_us(oldSettle);
    return true;
}

void ch_gravity_forget(void)
{
    __atomic_store_n(&s_gravity_ptr_count, 0, __ATOMIC_SEQ_CST);
    memset(s_gravity_ptrs, 0, sizeof(s_gravity_ptrs));
    s_cc_enabled = false;
    s_cc_presented = false;
    s_cc_attempts = 0;
    s_cc_last_attempt = 0.0;
}

bool ch_gravity_apply_ex(bool includeDock, bool allowsRotation, double magnitude, double bounce,
                         double friction, double resistance, double angularResistance, double explosionForce,
                         bool includeControlCenter)
{
    CHGravityConfig config = {
        .includeDock = includeDock,
        .allowsRotation = allowsRotation,
        .magnitude = magnitude,
        .bounce = bounce,
        .friction = friction,
        .resistance = resistance,
        .angularResistance = angularResistance,
        .explosionForce = explosionForce,
        .includeControlCenter = includeControlCenter,
    };
    return ch_gravity_apply(config);
}
