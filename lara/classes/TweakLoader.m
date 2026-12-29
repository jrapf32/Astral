// Rendering for the three linked effects. The libraries only calculate visual
// parameters. Keep Home view access inside Lara's existing Home worker.
#import "TweakLoader.h"
#import "tweaks/TweakLoader/Plugins/TweakABI.h"
#import "cyanide_home/CHome.h"
#import <CoreGraphics/CoreGraphics.h>
#import <math.h>

static uint64_t iconManager(void) {
    uint64_t controller = r_msg2_main(r_class("SBIconController"), "sharedInstance", 0, 0, 0, 0);
    return r_msg2_main(controller, "iconManager", 0, 0, 0, 0);
}

static uint64_t rootFolder(uint64_t manager) {
    if (r_responds(manager, "rootFolderController"))
        return r_msg2_main(manager, "rootFolderController", 0, 0, 0, 0);
    if (r_responds(manager, "_rootFolderController"))
        return r_msg2_main(manager, "_rootFolderController", 0, 0, 0, 0);
    return 0;
}

// CH declares even unused argument slots nonnull. Use a zero-length
// placeholder for those slots.
static const uint64_t unused = 0;
#define NO_ARG &unused, 0

// Use the Home helpers' typed property path for Core Animation's mixed
// float, CGFloat and struct setters. Stop at the first unconfirmed setter.
#define SET_CA(object, property, value) do { \
    __auto_type propertyValue = (value); \
    r_msg2_main_raw(object, "set" #property ":", &propertyValue, sizeof(propertyValue), \
                    NO_ARG, NO_ARG, NO_ARG); \
    if (!r_last_main_ok()) return false; \
} while (0)

static bool configureSnow(uint64_t emitter, uint64_t cell, uint64_t image, uint64_t color,
                          uint64_t shape, uint64_t cells, uint64_t name, CGRect bounds, LaraSnow snow) {
    uint64_t sprite = r_msg2_main(image, "CGImage", 0, 0, 0, 0);
    uint64_t tint = r_msg2_main(color, "CGColor", 0, 0, 0, 0);
    if (!sprite || !tint) return false;
    SET_CA(cell, Contents, sprite);
    SET_CA(cell, Color, tint);
    SET_CA(cell, ContentsScale, 2.0);
    SET_CA(cell, BirthRate, snow.birthRate);
    SET_CA(cell, Lifetime, snow.lifetime);
    SET_CA(cell, LifetimeRange, snow.lifetimeRange);
    SET_CA(cell, Velocity, snow.velocity);
    SET_CA(cell, VelocityRange, snow.velocityRange);
    SET_CA(cell, EmissionLongitude, M_PI_2);
    SET_CA(cell, EmissionRange, M_PI);
    SET_CA(cell, YAcceleration, snow.acceleration);
    SET_CA(cell, Scale, 0.38);
    SET_CA(cell, ScaleRange, 0.22);
    SET_CA(cell, SpinRange, snow.spinRange);
    SET_CA(cell, AlphaSpeed, snow.alphaSpeed);
    SET_CA(emitter, Name, name);
    SET_CA(emitter, Frame, bounds);
    SET_CA(emitter, ZPosition, 1000000.0);
    SET_CA(emitter, EmitterShape, shape);
    SET_CA(emitter, EmitterPosition, CGPointMake(bounds.size.width / 2, -20));
    SET_CA(emitter, EmitterSize, CGSizeMake(bounds.size.width * 0.9, 0));
    SET_CA(emitter, EmitterCells, cells);
    return true;
}

static bool addSnow(uint64_t layer, uint64_t name, LaraSnow snow) {
    CGRect bounds;
    if (!r_msg2_main_struct_ret(layer, "bounds", &bounds, sizeof(bounds), NO_ARG, NO_ARG, NO_ARG, NO_ARG)
        || CGRectIsEmpty(bounds)) return false;

    uint64_t encoded = r_cfstr(snow.flakePNGBase64);
    if (!encoded) return false;
    uint64_t data = r_msg2_main(r_class("NSData"), "alloc", 0, 0, 0, 0);
    data = r_msg2_main(data, "initWithBase64EncodedString:options:", encoded, 0, 0, 0);
    r_release(encoded);
    if (!data) return false;
    uint64_t image = r_msg2_main(r_class("UIImage"), "alloc", 0, 0, 0, 0);
    image = r_msg2_main(image, "initWithData:", data, 0, 0, 0);
    r_release(data);
    if (!image) return false;

    double alpha = 1;
    uint64_t color = r_msg2_main(r_class("UIColor"), "alloc", 0, 0, 0, 0);
    color = r_msg2_main_raw(color, "initWithRed:green:blue:alpha:",
                            &snow.red, sizeof(double), &snow.green, sizeof(double),
                            &snow.blue, sizeof(double), &alpha, sizeof(double));
    uint64_t emitter = r_msg2_main(r_class("CAEmitterLayer"), "new", 0, 0, 0, 0);
    uint64_t cell = r_msg2_main(r_class("CAEmitterCell"), "new", 0, 0, 0, 0);
    uint64_t shape = r_cfstr("line");
    uint64_t cells = r_msg2_main(r_class("NSMutableArray"), "new", 0, 0, 0, 0);
    if (cell && cells) r_msg2_main(cells, "addObject:", cell, 0, 0, 0);
    bool ok = emitter && cell && cells && r_last_main_ok() && shape && color &&
        configureSnow(emitter, cell, image, color, shape, cells, name, bounds, snow);
    if (ok) {
        // One-argument void selector: performSelectorOnMainThread is a single
        // remote round trip instead of building/reusing an NSInvocation.
        r_perform_main(layer, r_sel("addSublayer:"), emitter, true);
        ok = r_last_call_ok();
    }
    r_release(cells);
    r_release(shape);
    r_release(cell);
    r_release(emitter);
    r_release(color);
    r_release(image);
    return ok;
}

static bool removeSnow(uint64_t layer, uint64_t name) {
    uint64_t layers = r_msg2_main_retained(layer, "sublayers");
    if (!layers) return r_last_main_ok();
    uint64_t emitters[32];
    uint64_t cls = r_class("CAEmitterLayer");
    int n = cls ? r_array_items_of_class(layers, cls, emitters, 32) : -1;
    bool ok = n >= 0 && n < 32;
    for (int i = 0; ok && i < n; ++i) {
        uint64_t existing = r_msg2_main(emitters[i], "name", 0, 0, 0, 0);
        ok = r_last_main_ok();
        if (!ok || !existing) continue;
        bool ours = r_msg2_main(name, "isEqualToString:", existing, 0, 0, 0) != 0;
        ok = r_last_main_ok();
        if (ok && ours) {
            r_perform_main(emitters[i], r_sel("removeFromSuperlayer"), 0, true);
            ok = r_last_call_ok();
        }
    }
    r_release(layers);
    return ok;
}

bool lara_snow(bool enabled, double flakes, double speed, uint32_t rgb) {
    if (enabled && (!(flakes >= 10 && flakes <= 200) || !(speed >= 0.25 && speed <= 3))) return false;
    // A foreground app can make keyWindow refer to a system overlay.
    uint64_t root = rootFolder(iconManager());
    uint64_t view = r_msg2_main(root, "view", 0, 0, 0, 0);
    uint64_t window = r_msg2_main(view, "window", 0, 0, 0, 0);
    uint64_t layer = r_msg2_main_retained(window, "layer");
    uint64_t name = r_cfstr("laraSnowLayer");
    bool ok = layer && name && removeSnow(layer, name);
    if (ok && enabled) ok = addSnow(layer, name, LaraSnowEffect(flakes, speed, rgb));
    r_release(name);
    r_release(layer);
    return ok;
}

// Keep snapshots alive only for the visit. Never keep view addresses between
// edits, across SpringBoard targets or after a layout change.
typedef bool (^IconVisitor)(uint64_t view, uint64_t layer, unsigned index, double x);

static bool tl_page_seen(uint64_t page, const uint64_t *pages, int count) {
    for (int i = 0; i < count; i++) if (pages[i] == page) return true;
    return false;
}

static bool visitIcons(bool includeDock, bool needPosition, IconVisitor visit) {
    uint64_t pages[66] = {0};
    int count = ch_home_page_list_views(pages, 64);
    uint64_t dock = includeDock ? ch_home_dock_list_view() : 0;
    if (r_is_objc_ptr(dock) && !tl_page_seen(dock, pages, count) && count < 65)
        pages[count++] = dock;
    if (count <= 0) {
        ch_logf("[Tweak Loader] No home page list views found\n");
        return false;
    }

    unsigned visited = 0;
    bool ok = true;
    int pagesWithIcons = 0;
    for (int i = 0; i < count && ok; ++i) {
        uint64_t page = pages[i];
        if (!r_is_objc_ptr(page)) continue;
        uint64_t icons[257];
        // Materialises icon views on off-screen pages too, so animations and
        // transforms reach every page instead of only the current one.
        int n = ch_list_view_icon_views(page, icons, 256, true);
        if (n <= 0 || n > 256) continue;
        pagesWithIcons++;
        CGRect bounds = CGRectZero;
        if (needPosition &&
            !(r_msg2_main_struct_ret(page, "bounds", &bounds, sizeof(bounds),
                                     NO_ARG, NO_ARG, NO_ARG, NO_ARG) && bounds.size.width > 0)) {
            ok = false;
            break;
        }
        for (int j = 0; j < n; ++j) {
            double x = 0;
            if (needPosition) {
                CGPoint center;
                if (!r_msg2_main_struct_ret(icons[j], "center", &center, sizeof(center),
                                             NO_ARG, NO_ARG, NO_ARG, NO_ARG)) {
                    ok = false;
                    break;
                }
                x = (center.x - CGRectGetMidX(bounds)) * 2 / bounds.size.width;
            }
            uint64_t layer = r_msg2_main(icons[j], "layer", 0, 0, 0, 0);
            if (!layer || !visit(icons[j], layer, visited, x)) {
                ok = false;
                break;
            }
            ++visited;
        }
    }
    ch_logf("[Tweak Loader] Updated %u icons across %d page(s)%s\n",
            visited, pagesWithIcons, ok ? "" : " (partial)");
    return ok && visited > 0;
}
static bool changeAnimation(uint64_t layer, uint64_t key, uint64_t animation) {
    if (animation) r_msg2_main(layer, "addAnimation:forKey:", animation, key, 0, 0);
    else r_msg2_main(layer, "removeAnimationForKey:", key, 0, 0, 0);
    return r_last_main_ok();
}

// addAnimation:forKey: has two arguments, so a single retained NSInvocation
// per (animation phase, key) can be retargeted per icon: setTarget: + perform
// instead of rebuilding the argument setup for every SBIconView.
static uint64_t retainAddAnimation(uint64_t sampleLayer, uint64_t animation, uint64_t key) {
    return r_invocation_retained2(sampleLayer, "addAnimation:forKey:",
                                  &animation, sizeof(animation),
                                  &key, sizeof(key));
}

static uint64_t retainRemoveAnimation(uint64_t sampleLayer, uint64_t key) {
    return r_invocation_retained(sampleLayer, "removeAnimationForKey:",
                                 &key, sizeof(key));
}

static bool configureAnimation(uint64_t animation, uint64_t path, uint64_t from, uint64_t to,
                               double duration, double offset, bool oscillate) {
    SET_CA(animation, KeyPath, path);
    SET_CA(animation, FromValue, from);
    SET_CA(animation, ToValue, to);
    SET_CA(animation, Additive, (BOOL)YES);
    SET_CA(animation, Duration, duration);
    SET_CA(animation, RepeatCount, HUGE_VALF);
    if (oscillate) {
        SET_CA(animation, Autoreverses, (BOOL)YES);
        SET_CA(animation, TimeOffset, offset);
        uint64_t ease = r_cfstr("easeInEaseOut");
        if (!ease) return false;
        uint64_t timing = r_msg2_main(r_class("CAMediaTimingFunction"), "functionWithName:", ease, 0, 0, 0);
        r_release(ease);
        if (!timing) return false;
        SET_CA(animation, TimingFunction, timing);
    }
    return true;
}

static uint64_t oscillation(uint64_t path, LaraOscillation motion) {
    uint64_t numbers = r_class("NSNumber");
    uint64_t from = r_msg2_main(numbers, "alloc", 0, 0, 0, 0);
    from = r_msg2_main_raw(from, "initWithDouble:", &motion.from, sizeof(double),
                            NO_ARG, NO_ARG, NO_ARG);
    uint64_t to = r_msg2_main(numbers, "alloc", 0, 0, 0, 0);
    to = r_msg2_main_raw(to, "initWithDouble:", &motion.to, sizeof(double),
                          NO_ARG, NO_ARG, NO_ARG);
    uint64_t animation = r_msg2_main(r_class("CABasicAnimation"), "new", 0, 0, 0, 0);
    bool ok = from && to && animation &&
        configureAnimation(animation, path, from, to, motion.duration, motion.offset, true);
    r_release(from);
    r_release(to);
    if (!ok) r_release(animation);
    return ok ? animation : 0;
}

bool lara_icon_bounce(bool enabled, double lift) {
    if (enabled && !(lift >= 5 && lift <= 24)) return false;
    uint64_t bounce = r_cfstr("laraIconBounce"), wiggle = r_cfstr("laraIconWiggle");
    uint64_t y = enabled ? r_cfstr("transform.translation.y") : 0;
    uint64_t z = enabled ? r_cfstr("transform.rotation.z") : 0;
    // CALayer copies animations. Reuse a staggered sequence across pages.
    enum { phases = 8 };
    uint64_t animations[phases][2] = {0};
    uint64_t invBounce[phases] = {0}, invWiggle[phases] = {0};
    uint64_t (*invBouncePtr) = invBounce;
    uint64_t (*invWigglePtr) = invWiggle;
    __block uint64_t invRemoveBounce = 0, invRemoveWiggle = 0;
    uint64_t (*pairs)[2] = animations;
    bool ok = bounce && wiggle && (!enabled || (y && z)) &&
        visitIcons(true, false, ^bool(uint64_t view, uint64_t layer, unsigned index, double x) {
            (void)view; (void)x;
            unsigned slot = index % phases;
            uint64_t *pair = pairs[slot];
            if (enabled) {
                if (!pair[0]) {
                    LaraIconBounce effect = LaraIconBounceEffect(lift, slot);
                    pair[0] = oscillation(y, effect.bounce);
                    pair[1] = oscillation(z, effect.wiggle);
                    if (!pair[0] || !pair[1]) return false;
                }
                if (!invBouncePtr[slot])
                    invBouncePtr[slot] = retainAddAnimation(layer, pair[0], bounce);
                if (!invWigglePtr[slot])
                    invWigglePtr[slot] = retainAddAnimation(layer, pair[1], wiggle);
                if (!invBouncePtr[slot] || !invWigglePtr[slot]) return false;
                return r_invocation_invoke_main(invBouncePtr[slot], layer) &&
                       r_invocation_invoke_main(invWigglePtr[slot], layer);
            }
            if (!invRemoveBounce) invRemoveBounce = retainRemoveAnimation(layer, bounce);
            if (!invRemoveWiggle) invRemoveWiggle = retainRemoveAnimation(layer, wiggle);
            if (!invRemoveBounce || !invRemoveWiggle) return false;
            return r_invocation_invoke_main(invRemoveBounce, layer) &&
                   r_invocation_invoke_main(invRemoveWiggle, layer);
        });
    for (int i = 0; i < phases; ++i) {
        r_release(invBounce[i]);
        r_release(invWiggle[i]);
        r_release(animations[i][0]);
        r_release(animations[i][1]);
    }
    r_release(invRemoveBounce);
    r_release(invRemoveWiggle);
    r_release(y);
    r_release(z);
    r_release(bounce);
    r_release(wiggle);
    return ok;
}

static uint64_t tl_cyl_controller(void)
{
    uint64_t cls = r_class("SBIconController");
    return cls ? r_msg2_main(cls, "sharedInstance", 0, 0, 0, 0) : 0;
}

static bool tl_cyl_get_rect(uint64_t obj, const char *selName, CGRect *out)
{
    if (!r_is_objc_ptr(obj) || !selName || !out) return false;
    memset(out, 0, sizeof(*out));
    return r_msg2_main_struct_ret(obj, selName, out, sizeof(*out),
                                  NO_ARG, NO_ARG, NO_ARG, NO_ARG);
}

static void tl_cyl_dict_set(uint64_t dict, const char *key, uint64_t value)
{
    if (!r_is_objc_ptr(dict) || !key || !r_is_objc_ptr(value)) return;
    uint64_t k = r_nsstr_retained(key);
    if (!k) return;
    r_msg2_main(dict, "setObject:forKey:", value, k, 0, 0);
    r_release(k);
}

static uint64_t tl_cyl_dict_get(uint64_t dict, const char *key)
{
    if (!r_is_objc_ptr(dict) || !key) return 0;
    uint64_t k = r_nsstr_retained(key);
    if (!k) return 0;
    uint64_t v = r_msg2_main(dict, "objectForKey:", k, 0, 0, 0);
    r_release(k);
    return v;
}

static uint64_t tl_cyl_array_count(uint64_t array)
{
    if (!r_is_objc_ptr(array)) return 0;
    return r_msg2_main(array, "count", 0, 0, 0, 0);
}

static uint64_t tl_cyl_array_object(uint64_t array, uint64_t index)
{
    if (!r_is_objc_ptr(array)) return 0;
    return r_msg2_main(array, "objectAtIndex:", index, 0, 0, 0);
}

static uint64_t tl_cyl_state_get(uint64_t ctrl, const char *keyName)
{
    if (!ctrl || !keyName) return 0;
    uint64_t key = r_sel(keyName);
    if (!key) return 0;
    return r_dlsym_call(R_TIMEOUT, "objc_getAssociatedObject",
                        ctrl, key, 0, 0, 0, 0, 0, 0);
}

static void tl_cyl_state_set(uint64_t ctrl, const char *keyName, uint64_t value)
{
    if (!ctrl || !keyName) return;
    uint64_t key = r_sel(keyName);
    if (!key) return;
    r_dlsym_call(R_TIMEOUT, "objc_setAssociatedObject",
                 ctrl, key, value, value ? 1 : 0, 0, 0, 0, 0);
}

static uint64_t tl_cyl_number(double v)
{
    uint64_t cls = r_class("NSNumber");
    if (!cls) return 0;
    uint64_t num = r_msg2_main(cls, "alloc", 0, 0, 0, 0);
    if (!num) return 0;
    return r_msg2_main_raw(num, "initWithDouble:", &v, sizeof(v),
                           NO_ARG, NO_ARG, NO_ARG);
}

static uint64_t tl_cyl_motion_effect(const char *keyPath, int type,
                                     double minV, double maxV)
{
    uint64_t cls = r_class("UIInterpolatingMotionEffect");
    if (!cls || !keyPath) return 0;
    uint64_t obj = r_msg2_main(cls, "alloc", 0, 0, 0, 0);
    uint64_t path = r_cfstr(keyPath);
    if (!obj || !path) {
        if (obj) r_release(obj);
        if (path) r_release(path);
        return 0;
    }
    uint64_t effect = r_msg2_main(obj, "initWithKeyPath:type:",
                                  path, (uint64_t)(int64_t)type, 0, 0);
    r_release(path);
    if (!effect) {
        r_release(obj);
        return 0;
    }
    uint64_t minNum = tl_cyl_number(minV);
    uint64_t maxNum = tl_cyl_number(maxV);
    if (minNum && maxNum) {
        r_msg2_main(effect, "setMinimumRelativeValue:", minNum, 0, 0, 0);
        r_msg2_main(effect, "setMaximumRelativeValue:", maxNum, 0, 0, 0);
    }
    if (minNum) r_release(minNum);
    if (maxNum) r_release(maxNum);
    return effect;
}

static uint64_t tl_cyl_motion_group_for_x(double x, double rotation)
{
    double strength = rotation / 90.0;
    if (strength <= 0.0) strength = 1.0;
    double bank = 26.0 * strength * x;
    double sway = 18.0 * strength * x;
    uint64_t horiz = tl_cyl_motion_effect("center.y", 0, -bank, bank);
    uint64_t vert = tl_cyl_motion_effect("center.x", 1, -sway, sway);
    if (!horiz || !vert) {
        if (horiz) r_release(horiz);
        if (vert) r_release(vert);
        return 0;
    }
    uint64_t arrayCls = r_class("NSMutableArray");
    uint64_t effects = arrayCls ? r_msg2_main(arrayCls, "new", 0, 0, 0, 0) : 0;
    if (effects) {
        r_msg2_main(effects, "addObject:", horiz, 0, 0, 0);
        r_msg2_main(effects, "addObject:", vert, 0, 0, 0);
    }
    uint64_t groupCls = r_class("UIMotionEffectGroup");
    uint64_t group = groupCls ? r_msg2_main(groupCls, "alloc", 0, 0, 0, 0) : 0;
    if (group) group = r_msg2_main(group, "init", 0, 0, 0, 0);
    if (group && effects) {
        r_msg2_main(group, "setMotionEffects:", effects, 0, 0, 0);
    }
    r_release(horiz);
    r_release(vert);
    if (effects) r_release(effects);
    if (!group || !r_last_main_ok()) {
        if (group) r_release(group);
        return 0;
    }
    return group;
}

static bool configure_cylinder_animation(uint64_t animation, uint64_t path, uint64_t value)
{
    SET_CA(animation, KeyPath, path);
    SET_CA(animation, FromValue, value);
    SET_CA(animation, ToValue, value);
    SET_CA(animation, Additive, (BOOL)NO);
    SET_CA(animation, Duration, 1.0);
    SET_CA(animation, RepeatCount, HUGE_VALF);
    SET_CA(animation, RemovedOnCompletion, (BOOL)NO);
    uint64_t forwards = r_cfstr("forwards");
    if (!forwards) return false;
    r_msg2_main(animation, "setFillMode:", forwards, 0, 0, 0);
    r_release(forwards);
    return r_last_main_ok();
}

static void tl_cyl_layout_list_view(uint64_t listView)
{
    if (!r_is_objc_ptr(listView)) return;
    if (r_responds_main(listView, "setIconsNeedLayout"))
        r_msg2_main(listView, "setIconsNeedLayout", 0, 0, 0, 0);
    if (r_responds_main(listView, "layoutIconsIfNeeded:domino:")) {
        double duration = 0.2;
        uint8_t no = 0;
        r_msg2_main_raw(listView, "layoutIconsIfNeeded:domino:",
                        &duration, sizeof(duration),
                        &no, sizeof(no), NULL, 0, NULL, 0);
    } else if (r_responds_main(listView, "setNeedsLayout")) {
        r_msg2_main(listView, "setNeedsLayout", 0, 0, 0, 0);
        if (r_responds_main(listView, "layoutIfNeeded"))
            r_msg2_main(listView, "layoutIfNeeded", 0, 0, 0, 0);
    }
}

static void tl_cyl_set_alpha(uint64_t view, double alpha)
{
    if (!r_is_objc_ptr(view) || !r_responds_main(view, "setAlpha:")) return;
    r_msg2_main_raw(view, "setAlpha:", &alpha, sizeof(alpha),
                    NULL, 0, NULL, 0, NULL, 0);
}

static bool tl_cyl_gravity_has_snapshots(uint64_t ctrl)
{
    uint64_t state = tl_cyl_state_get(ctrl, "cyanideGravityLiteState");
    if (!r_is_objc_ptr(state)) return false;
    uint64_t groups = tl_cyl_dict_get(state, "groups");
    uint64_t count = tl_cyl_array_count(groups);
    if (count > 64) count = 64;
    for (uint64_t i = 0; i < count; i++) {
        uint64_t group = tl_cyl_array_object(groups, i);
        uint64_t snaps = tl_cyl_dict_get(group, "copySnapshots");
        if (tl_cyl_array_count(snaps) > 0) return true;
    }
    return false;
}

static void tl_cyl_collect_gravity_targets(uint64_t ctrl,
                                           NSMutableArray<NSNumber *> *views,
                                           NSMutableArray<NSNumber *> *xs)
{
    uint64_t state = tl_cyl_state_get(ctrl, "cyanideGravityLiteState");
    if (!r_is_objc_ptr(state)) return;
    uint64_t groups = tl_cyl_dict_get(state, "groups");
    uint64_t count = tl_cyl_array_count(groups);
    if (count > 64) count = 64;
    for (uint64_t gi = 0; gi < count; gi++) {
        uint64_t group = tl_cyl_array_object(groups, gi);
        uint64_t listView = tl_cyl_dict_get(group, "listView");
        uint64_t snaps = tl_cyl_dict_get(group, "copySnapshots");
        uint64_t n = tl_cyl_array_count(snaps);
        if (n == 0 || n > 256) continue;
        CGRect pf = CGRectZero;
        if (!tl_cyl_get_rect(listView, "frame", &pf) || pf.size.width <= 1.0 ||
            pf.size.height <= 1.0) continue;
        double mid = pf.origin.x + pf.size.width * 0.5;
        for (uint64_t i = 0; i < n; i++) {
            uint64_t view = tl_cyl_array_object(snaps, i);
            if (!r_is_objc_ptr(view)) continue;
            CGRect f = CGRectZero;
            if (!tl_cyl_get_rect(view, "frame", &f) || f.size.width <= 1.0) continue;
            double x = ((f.origin.x + f.size.width * 0.5) - mid) * 2.0 / pf.size.width;
            [views addObject:@(view)];
            [xs addObject:@(x)];
        }
    }
}

static void tl_cyl_collect_own_targets(uint64_t ctrl,
                                       NSMutableArray<NSNumber *> *views,
                                       NSMutableArray<NSNumber *> *xs)
{
    uint64_t state = tl_cyl_state_get(ctrl, "laraCylinderSnapshotsKey");
    if (!r_is_objc_ptr(state)) return;
    uint64_t count = tl_cyl_array_count(state);
    if (count > 64) count = 64;
    for (uint64_t gi = 0; gi < count; gi++) {
        uint64_t group = tl_cyl_array_object(state, gi);
        uint64_t listView = tl_cyl_dict_get(group, "listView");
        uint64_t snaps = tl_cyl_dict_get(group, "snapshots");
        uint64_t n = tl_cyl_array_count(snaps);
        if (n == 0 || n > 256) continue;
        CGRect pf = CGRectZero;
        if (!tl_cyl_get_rect(listView, "frame", &pf) || pf.size.width <= 1.0 ||
            pf.size.height <= 1.0) continue;
        double mid = pf.origin.x + pf.size.width * 0.5;
        for (uint64_t i = 0; i < n; i++) {
            uint64_t view = tl_cyl_array_object(snaps, i);
            if (!r_is_objc_ptr(view)) continue;
            CGRect f = CGRectZero;
            if (!tl_cyl_get_rect(view, "frame", &f) || f.size.width <= 1.0) continue;
            double x = ((f.origin.x + f.size.width * 0.5) - mid) * 2.0 / pf.size.width;
            [views addObject:@(view)];
            [xs addObject:@(x)];
        }
    }
}

static void tl_cyl_collect_targets(uint64_t ctrl,
                                   NSMutableArray<NSNumber *> *views,
                                   NSMutableArray<NSNumber *> *xs)
{
    tl_cyl_collect_gravity_targets(ctrl, views, xs);
    if (views.count == 0) tl_cyl_collect_own_targets(ctrl, views, xs);
}

static void tl_cyl_drop_own_snapshots(uint64_t ctrl, bool restoreListViews)
{
    uint64_t state = tl_cyl_state_get(ctrl, "laraCylinderSnapshotsKey");
    if (!r_is_objc_ptr(state)) return;
    uint64_t gc = tl_cyl_array_count(state);
    if (gc > 64) gc = 64;
    for (uint64_t gi = 0; gi < gc; gi++) {
        uint64_t group = tl_cyl_array_object(state, gi);
        uint64_t listView = tl_cyl_dict_get(group, "listView");
        uint64_t snaps = tl_cyl_dict_get(group, "snapshots");
        uint64_t n = tl_cyl_array_count(snaps);
        if (n > 256) n = 256;
        for (uint64_t i = 0; i < n; i++) {
            uint64_t snap = tl_cyl_array_object(snaps, i);
            if (r_is_objc_ptr(snap))
                r_msg2_main(snap, "removeFromSuperview", 0, 0, 0, 0);
        }
        if (restoreListViews && r_is_objc_ptr(listView)) {
            tl_cyl_set_alpha(listView, 1.0);
            tl_cyl_layout_list_view(listView);
        }
    }
    tl_cyl_state_set(ctrl, "laraCylinderSnapshotsKey", 0);
}

static bool tl_cyl_create_own_snapshots(uint64_t ctrl)
{
    uint64_t pages[66] = {0};
    int pageCount = ch_home_page_list_views(pages, 64);
    if (pageCount <= 0) return false;
    uint64_t groupsCls = r_class("NSMutableArray");
    uint64_t state = groupsCls ? r_msg2_main(groupsCls, "new", 0, 0, 0, 0) : 0;
    if (!r_is_objc_ptr(state)) return false;

    uint64_t tapSel = r_sel("performTap");
    if (!tapSel) tapSel = r_sel("_handleTap");
    int totalAdded = 0;
    for (int pi = 0; pi < pageCount; pi++) {
        uint64_t listView = pages[pi];
        if (!r_is_objc_ptr(listView)) continue;
        uint64_t iconViews[257] = {0};
        int iconCount = ch_list_view_icon_views(listView, iconViews, 256, true);
        if (iconCount <= 0) continue;
        CGRect pageBounds = CGRectZero;
        if (!tl_cyl_get_rect(listView, "bounds", &pageBounds) ||
            pageBounds.size.width <= 1.0 || pageBounds.size.height <= 1.0) continue;
        uint64_t host = r_msg2_main(listView, "superview", 0, 0, 0, 0);
        if (!r_is_objc_ptr(host) || host == listView) continue;
        CGRect pageFrame = CGRectZero;
        if (!tl_cyl_get_rect(listView, "frame", &pageFrame) ||
            pageFrame.size.width <= 1.0 || pageFrame.size.height <= 1.0) continue;

        uint64_t arrayCls = r_class("NSMutableArray");
        uint64_t snaps = arrayCls ? r_msg2_main(arrayCls, "new", 0, 0, 0, 0) : 0;
        if (!r_is_objc_ptr(snaps)) continue;
        int added = 0;
        for (int i = 0; i < iconCount; i++) {
            uint64_t icon = iconViews[i];
            if (!r_is_objc_ptr(icon)) continue;
            if (r_responds_main(icon, "isHidden") &&
                (r_msg2_main(icon, "isHidden", 0, 0, 0, 0) & 0xff) != 0) continue;
            uint64_t parent = r_msg2_main(icon, "superview", 0, 0, 0, 0);
            if (!r_is_objc_ptr(parent) || parent != listView) continue;
            CGRect frame = CGRectZero;
            CGRect bounds = CGRectZero;
            if (!tl_cyl_get_rect(icon, "frame", &frame) ||
                !tl_cyl_get_rect(icon, "bounds", &bounds) ||
                frame.size.width <= 1.0 || frame.size.height <= 1.0) continue;
            if (frame.origin.x + frame.size.width <= pageBounds.origin.x + 1.0 ||
                frame.origin.y + frame.size.height <= pageBounds.origin.y + 1.0 ||
                frame.origin.x >= pageBounds.origin.x + pageBounds.size.width - 1.0 ||
                frame.origin.y >= pageBounds.origin.y + pageBounds.size.height - 1.0) continue;
            CGRect hostFrame = CGRectMake(pageFrame.origin.x + frame.origin.x - pageBounds.origin.x,
                                          pageFrame.origin.y + frame.origin.y - pageBounds.origin.y,
                                          frame.size.width, frame.size.height);
            uint64_t snap = r_msg2_main(icon, "snapshotViewAfterScreenUpdates:", 1, 0, 0, 0);
            if (!r_is_objc_ptr(snap))
                snap = r_msg2_main(icon, "snapshotViewAfterScreenUpdates:", 0, 0, 0, 0);
            if (!r_is_objc_ptr(snap)) continue;
            r_msg2_main_raw(snap, "setFrame:", &hostFrame, sizeof(hostFrame),
                            NULL, 0, NULL, 0, NULL, 0);
            if (r_responds_main(snap, "setUserInteractionEnabled:"))
                r_msg2_main(snap, "setUserInteractionEnabled:", 1, 0, 0, 0);
            if (tapSel && r_responds_main(icon, "performTap")) {
                uint64_t grCls = r_class("UITapGestureRecognizer");
                uint64_t gr = grCls ? r_msg2_main(grCls, "alloc", 0, 0, 0, 0) : 0;
                if (gr) {
                    gr = r_msg2_main(gr, "initWithTarget:action:", icon, tapSel, 0, 0);
                    if (r_is_objc_ptr(gr)) {
                        r_msg2_main(snap, "addGestureRecognizer:", gr, 0, 0, 0);
                        r_release(gr);
                    }
                }
            }
            r_msg2_main(host, "addSubview:", snap, 0, 0, 0);
            r_msg2_main(snaps, "addObject:", snap, 0, 0, 0);
            added++;
        }
        if (added > 0) {
            uint64_t dictCls = r_class("NSMutableDictionary");
            uint64_t group = dictCls ? r_msg2_main(dictCls, "new", 0, 0, 0, 0) : 0;
            if (r_is_objc_ptr(group)) {
                tl_cyl_dict_set(group, "listView", listView);
                tl_cyl_dict_set(group, "snapshots", snaps);
                r_msg2_main(state, "addObject:", group, 0, 0, 0);
                r_release(group);
                tl_cyl_set_alpha(listView, 0.0);
                totalAdded += added;
            } else {
                tl_cyl_set_alpha(listView, 1.0);
            }
        } else {
            tl_cyl_set_alpha(listView, 1.0);
        }
        r_release(snaps);
    }
    if (totalAdded > 0) {
        tl_cyl_state_set(ctrl, "laraCylinderSnapshotsKey", state);
    }
    r_release(state);
    return totalAdded > 0;
}

static bool tl_cyl_apply_to_targets(uint64_t ctrl,
                                    NSMutableArray<NSNumber *> *views,
                                    NSMutableArray<NSNumber *> *xs,
                                    double rotation, bool reverse)
{
    if (!ctrl || views.count == 0 || xs.count != views.count) return false;
    uint64_t key = r_cfstr("laraCylinder");
    uint64_t path = r_cfstr("transform");
    if (!key || !path) {
        if (key) r_release(key);
        if (path) r_release(path);
        return false;
    }
    uint64_t oldGroups = tl_cyl_state_get(ctrl, "laraCylinderMotionGroupsKey");
    uint64_t oldCount = tl_cyl_array_count(oldGroups);
    if (oldCount > 32) oldCount = 32;
    for (NSUInteger i = 0; i < views.count; i++) {
        uint64_t view = views[i].unsignedLongLongValue;
        if (!r_is_objc_ptr(view)) continue;
        for (uint64_t gi = 0; gi < oldCount; gi++) {
            uint64_t group = tl_cyl_array_object(oldGroups, gi);
            if (group && r_responds_main(view, "removeMotionEffect:"))
                r_msg2_main(view, "removeMotionEffect:", group, 0, 0, 0);
        }
    }

    uint64_t groupCls = r_class("NSMutableArray");
    uint64_t newGroups = groupCls ? r_msg2_main(groupCls, "new", 0, 0, 0, 0) : 0;
    NSMutableDictionary<NSNumber *, NSNumber *> *animations = [NSMutableDictionary dictionary];
    NSMutableDictionary<NSNumber *, NSNumber *> *invAdd = [NSMutableDictionary dictionary];
    NSMutableDictionary<NSNumber *, NSNumber *> *motionGroups = [NSMutableDictionary dictionary];
    bool ok = newGroups;
    CATransform3D identity = {0};
    identity.m11 = 1.0; identity.m22 = 1.0; identity.m33 = 1.0; identity.m44 = 1.0;
    (void)identity;

    for (NSUInteger i = 0; ok && i < views.count; i++) {
        uint64_t view = views[i].unsignedLongLongValue;
        double x = xs[i].doubleValue;
        if (!r_is_objc_ptr(view)) continue;
        uint64_t layer = r_msg2_main(view, "layer", 0, 0, 0, 0);
        if (!r_is_objc_ptr(layer)) continue;
        if (r_responds_main(layer, "removeAnimationForKey:"))
            r_msg2_main(layer, "removeAnimationForKey:", key, 0, 0, 0);

        NSNumber *columnKey = @(round(x * 100.0) / 100.0);
        uint64_t animation = animations[columnKey].unsignedLongLongValue;
        CATransform3D matrix = LaraCylinderEffect(rotation, reverse, x);
        if (!animation) {
            animation = r_msg2_main(r_class("CABasicAnimation"), "new", 0, 0, 0, 0);
            if (!animation) { ok = false; break; }
            uint64_t value = r_msg2_main_raw(r_class("NSValue"), "valueWithCATransform3D:",
                                              &matrix, sizeof(matrix), NO_ARG, NO_ARG, NO_ARG);
            if (!value || !configure_cylinder_animation(animation, path, value)) {
                r_release(animation);
                ok = false;
                break;
            }
            animations[columnKey] = @(animation);
        }
        uint64_t inv = invAdd[columnKey].unsignedLongLongValue;
        if (!inv) {
            inv = retainAddAnimation(layer, animation, key);
            if (!inv) { ok = false; break; }
            invAdd[columnKey] = @(inv);
        }
        if (!r_invocation_invoke_main(inv, layer)) { ok = false; break; }
        r_msg2_main_raw(layer, "setTransform:", &matrix, sizeof(matrix),
                        NULL, 0, NULL, 0, NULL, 0);
        if (!r_last_main_ok()) { ok = false; break; }

        uint64_t group = motionGroups[columnKey].unsignedLongLongValue;
        if (!group) {
            group = tl_cyl_motion_group_for_x(x, rotation);
            if (group) motionGroups[columnKey] = @(group);
        }
        if (group) {
            if (r_responds_main(view, "addMotionEffect:"))
                r_msg2_main(view, "addMotionEffect:", group, 0, 0, 0);
            else if (r_responds_main(view, "_addMotionEffect:"))
                r_msg2_main(view, "_addMotionEffect:", group, 0, 0, 0);
            if (!r_last_main_ok()) { ok = false; break; }
        }
    }

    if (newGroups) {
        for (NSNumber *columnKey in motionGroups) {
            uint64_t group = motionGroups[columnKey].unsignedLongLongValue;
            if (group) r_msg2_main(newGroups, "addObject:", group, 0, 0, 0);
        }
        tl_cyl_state_set(ctrl, "laraCylinderMotionGroupsKey", newGroups);
        r_release(newGroups);
    }
    for (NSNumber *inv in invAdd.allValues) r_release(inv.unsignedLongLongValue);
    for (NSNumber *animation in animations.allValues) r_release(animation.unsignedLongLongValue);
    for (NSNumber *group in motionGroups.allValues) r_release(group.unsignedLongLongValue);
    r_release(path);
    r_release(key);
    return ok;
}

bool lara_cylinder(bool enabled, double rotation, bool reverse) {
    if (enabled && !(rotation >= 30 && rotation <= 180)) return false;
    uint64_t ctrl = tl_cyl_controller();
    if (!r_is_objc_ptr(ctrl)) return false;

    if (!enabled) {
        NSMutableArray<NSNumber *> *views = [NSMutableArray array];
        NSMutableArray<NSNumber *> *xs = [NSMutableArray array];
        tl_cyl_collect_targets(ctrl, views, xs);
        uint64_t oldGroups = tl_cyl_state_get(ctrl, "laraCylinderMotionGroupsKey");
        uint64_t oldCount = tl_cyl_array_count(oldGroups);
        if (oldCount > 32) oldCount = 32;
        uint64_t key = r_cfstr("laraCylinder");
        CATransform3D identity = {0};
        identity.m11 = 1.0; identity.m22 = 1.0; identity.m33 = 1.0; identity.m44 = 1.0;
        for (NSUInteger i = 0; i < views.count; i++) {
            uint64_t view = views[i].unsignedLongLongValue;
            if (!r_is_objc_ptr(view)) continue;
            for (uint64_t gi = 0; gi < oldCount; gi++) {
                uint64_t group = tl_cyl_array_object(oldGroups, gi);
                if (group && r_responds_main(view, "removeMotionEffect:"))
                    r_msg2_main(view, "removeMotionEffect:", group, 0, 0, 0);
            }
            uint64_t layer = r_msg2_main(view, "layer", 0, 0, 0, 0);
            if (r_is_objc_ptr(layer)) {
                if (r_responds_main(layer, "removeAnimationForKey:"))
                    r_msg2_main(layer, "removeAnimationForKey:", key, 0, 0, 0);
                r_msg2_main_raw(layer, "setTransform:", &identity, sizeof(identity),
                                NULL, 0, NULL, 0, NULL, 0);
            }
        }
        if (key) r_release(key);
        tl_cyl_state_set(ctrl, "laraCylinderMotionGroupsKey", 0);
        tl_cyl_drop_own_snapshots(ctrl, !tl_cyl_gravity_has_snapshots(ctrl));
        return true;
    }

    bool usingGravity = tl_cyl_gravity_has_snapshots(ctrl);
    if (usingGravity) {
        tl_cyl_drop_own_snapshots(ctrl, false);
    } else {
        tl_cyl_drop_own_snapshots(ctrl, true);
        if (!tl_cyl_create_own_snapshots(ctrl)) {
            ch_logf("[Cylinder] no snapshots could be created\n");
            return false;
        }
    }
    NSMutableArray<NSNumber *> *views = [NSMutableArray array];
    NSMutableArray<NSNumber *> *xs = [NSMutableArray array];
    tl_cyl_collect_targets(ctrl, views, xs);
    if (views.count == 0) {
        ch_logf("[Cylinder] no target views collected usingGravity=%d\n", usingGravity);
        return false;
    }
    bool ok = tl_cyl_apply_to_targets(ctrl, views, xs, rotation, reverse);
    ch_logf("[Cylinder] applied to %lu snapshot(s) usingGravity=%d ok=%d\n",
            (unsigned long)views.count, usingGravity, ok);
    return ok;
}
