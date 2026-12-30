#import "TweakABI.h"
#include <math.h>

// Static per-column perspective from b0ce531. The 90 degree preview setting
// corresponds to the original 0.24 radian curve and 18 point depth.
CATransform3D LaraCylinderEffect(double rotation, bool reverse, double x) {
    x = fmax(-1.25, fmin(x, 1.25));
    double strength = rotation / 90;
    // The old 0.24 rad / 18 pt curve only shrank outer columns by ~2% on
    // iPad, which looked like nothing happened. Keep the same column-relative
    // curve shape but make the depth/perspective clearly visible.
    double angle = (reverse ? 1 : -1) * 0.62 * strength * x;
    double scale = fmax(0.86, 1 - 0.075 * x * x);
    double c = cos(angle) * scale, s = sin(angle) * scale;
    return (CATransform3D){
        .m11 = c, .m13 = -s, .m22 = scale, .m31 = s, .m33 = c,
        .m34 = -1.0 / 1000, .m43 = -30 * strength * x * x, .m44 = 1
    };
}
