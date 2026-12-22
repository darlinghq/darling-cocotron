// What Onyx2D/O2zlib.m needs from Foundation, for tests/onyx2d-zlib-inflate-host.c.
#include <stdlib.h>

#define NSLog(...) ((void) 0)
#define NSZoneMalloc(zone, size) malloc(size)
#define NSZoneRealloc(zone, pointer, size) realloc(pointer, size)
