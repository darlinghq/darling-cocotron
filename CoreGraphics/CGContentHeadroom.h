#include <stdbool.h>

// Zero means unknown; anything else must be at least one (this also rejects
// NaN). Shared by CGImage and CGColor.
static inline bool CGContentHeadroomIsAllowed(float headroom) {
    return headroom == 0 || headroom >= 1;
}
