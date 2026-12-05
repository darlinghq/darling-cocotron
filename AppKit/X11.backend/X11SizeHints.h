#ifndef X11_SIZE_HINTS_H
#define X11_SIZE_HINTS_H

#include <math.h>

static inline int X11MinimumSizeHint(double size) {
    if (isnan(size) || size <= 1)
        return 1;
    if (!isfinite(size) || size >= 65535)
        return 65535;
    return (int)ceil(size);
}

static inline int X11MaximumSizeHint(double size) {
    if (isnan(size))
        return 65535;
    if (size <= 1)
        return 1;
    if (!isfinite(size) || size >= 65535)
        return 65535;
    return (int)floor(size);
}

static inline int X11FixedSizeHint(double size) {
    if (isnan(size) || size <= 1)
        return 1;
    if (!isfinite(size) || size >= 65535)
        return 65535;
    return (int)floor(size + 0.5);
}

#endif
