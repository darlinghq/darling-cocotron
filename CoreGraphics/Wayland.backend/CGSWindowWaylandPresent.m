/* Permission is hereby granted, free of charge, to any person obtaining a copy of
 this software and associated documentation files (the "Software"), to deal in
 the Software without restriction, including without limitation the rights to
 use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies
 of the Software, and to permit persons to whom the Software is furnished to do
 so, subject to the following conditions:

 The above copyright notice and this permission notice shall be included in all
 copies or substantial portions of the Software.

 THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
 IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
 FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
 AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
 LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
 OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
 SOFTWARE. */

// What a UI layer's toplevel window shows of the backing it draws (see -presentBackingBytes:... in CGSWindow.h): the
// window keeps the backing and the damage until the compositor can take a frame, copies the backing into the free one of
// two reusable buffers (a dma-buf over an IOSurface when the compositor takes one, else wl_shm) when the frame callback of
// the previous frame has come, scales it with the fractional-scale and viewport objects of its surface, and commits.

#import "CGSWindowWayland.h"
#import "WaylandLibrary.h"
#import "WaylandProtocol.h"
#import "WaylandRender.h"

#import <Foundation/NSDictionary.h>
#import <Foundation/NSNumber.h>
#import <Foundation/NSString.h>
#import <sys/mman.h>
#include <dispatch/dispatch.h>
#include <errno.h>
#include <math.h>
#include <pthread.h>
#include <string.h>
#include <unistd.h>

// Protects what is marked for the next frame (_uiBackingPending, _uiBackingDamage, _uiBackingMarks and the buffers' dirty
// rectangles) and the pending _uiSizeSync of every window: one thread can mark a frame or handle events while another one
// presents. Held for a few instructions, never during a copy or a request.
static pthread_mutex_t sMarksLock = PTHREAD_MUTEX_INITIALIZER;

static inline CGRect unionDirtyRect(CGRect existing, CGRect added) {
    return CGRectIsNull(existing) ? added : CGRectUnion(existing, added);
}

static void markDirty(struct CGSWaylandPresentBuffer *buffer, CGRect rect) {
    pthread_mutex_lock(&sMarksLock);
    buffer->dirty = unionDirtyRect(buffer->dirty, rect);
    pthread_mutex_unlock(&sMarksLock);
}

// Whoever takes a sync out of its slot destroys it, so that the presenting and the event thread cannot both do it.
static void replaceSync(struct wl_proxy **slot, struct wl_proxy *next) {
    pthread_mutex_lock(&sMarksLock);
    struct wl_proxy *previous = *slot;
    *slot = next;
    pthread_mutex_unlock(&sMarksLock);
    if (previous != NULL)
        WL.wl_proxy_destroy(previous);
}

static void discardBuffer(CGSConnectionWayland *connection, struct CGSWaylandPresentBuffer *buffer) {
    if (buffer->buffer != NULL) {
        [[connection renderManager] bufferDestroyed: buffer->buffer];
        WaylandMarshal(buffer->buffer, WP_BUFFER_DESTROY, NULL, WL_MARSHAL_FLAG_DESTROY,
                       (union wl_argument[1]) {{.o = NULL}});
    }
    if (buffer->data != NULL)
        munmap(buffer->data, buffer->size);
#ifdef WAYLAND_HAS_IOSURFACE
    if (buffer->surface != NULL)
        CFRelease(buffer->surface);
#endif
    memset(buffer, 0, sizeof(*buffer));
}

@implementation CGSWindowWayland (Present)

#pragma mark - The scale objects of the surface

// The fractional-scale object tells the scale the compositor prefers for the surface, and the viewport scales the buffer
// to the window's size in points. Both belong to the wl_surface, so they follow it (see -recreateToplevelWithAttributes:).
- (void) createPresentScaleObjects {
    if (_uiFractionalScale != NULL || _surface == NULL)
        return;
    struct wl_proxy *manager = [_waylandConnection fractionalScaleManager];
    struct wl_proxy *viewporter = [_waylandConnection viewporter];
    if (manager == NULL || viewporter == NULL)
        return;
    union wl_argument args[2] = {{.o = NULL}, {.o = (struct wl_object *) _surface}};
    _uiFractionalScale = [_waylandConnection createObject: manager
                                                   opcode: WP_FRACTIONAL_MANAGER_GET_SCALE
                                                interface: &wp_fractional_scale_v1_interface
                                                arguments: args
                                                     kind: CGSWaylandObjectFractionalScale
                                                   object: self];
    if (_uiFractionalScale == NULL)
        return;
    args[0].o = NULL;
    _uiViewport = [_waylandConnection createObject: viewporter
                                            opcode: WP_VIEWPORTER_GET_VIEWPORT
                                         interface: &wp_viewport_interface
                                         arguments: args
                                              kind: CGSWaylandObjectNone
                                            object: nil];
}

- (void) destroyPresentScaleObjects {
    if (_uiFractionalScale != NULL)
        WaylandMarshal(_uiFractionalScale, WP_FRACTIONAL_DESTROY, NULL, WL_MARSHAL_FLAG_DESTROY,
                       (union wl_argument[1]) {{.o = NULL}});
    if (_uiViewport != NULL)
        WaylandMarshal(_uiViewport, WP_VIEWPORT_DESTROY, NULL, WL_MARSHAL_FLAG_DESTROY,
                       (union wl_argument[1]) {{.o = NULL}});
    _uiFractionalScale = _uiViewport = NULL;
    _uiPreferredScale120 = 0;
}

- (uint32_t) toplevelPreferredScale120 {
    if (!_ui)
        return 0;
    [self createPresentScaleObjects];
    return _uiPreferredScale120;
}

- (void) preferredScaleChanged: (uint32_t) scale120 {
    if (_uiFractionalScale == NULL || scale120 == 0 || scale120 == _uiPreferredScale120)
        return;
    _uiPreferredScale120 = scale120;
    CGSToplevelEvent event = {.kind = kCGSToplevelEventPreferredScaleChanged, .rect = CGRectNull};
    [self postToplevelEvent: &event];
}

- (CGSize) presentedBackingLogicalSize {
    return _uiCommittedSize;
}

- (void) setPresentedBackingScale: (uint32_t) scale120 integerScale: (int32_t) integerScale logicalSize: (CGSize) logicalSize {
    _uiBufferScale = integerScale > 0 ? integerScale : 1;
    _uiBackingScale120 = scale120;
    _uiLogicalSize = logicalSize;
}

#pragma mark - The backing

// Guards _uiBacking with its size, _uiDrawnElsewhere and _uiInputRegion. Nothing waits or takes another lock under it.
static pthread_mutex_t sDrawnLock = PTHREAD_MUTEX_INITIALIZER;

- (BOOL) presentBackingBytes: (const void *) bytes
                       width: (size_t) width
                      height: (size_t) height
                 bytesPerRow: (size_t) rowBytes
                      damage: (CGRect) damage
                      opaque: (BOOL) opaque
                       owner: (id) owner {
    if (!_ui || _surface == NULL || bytes == NULL || owner == nil || width == 0 || height == 0 ||
        width > INT32_MAX / 4 || height > INT32_MAX / (width * 4) || rowBytes < width * 4)
        return NO;

    BOOL backingReplaced = (_uiBacking == nil || _uiBacking != owner ||
                            _uiBackingBytes != bytes || _uiBackingWidth != width ||
                            _uiBackingHeight != height || _uiBackingRowBytes != rowBytes ||
                            _uiBackingOpaque != opaque);

    [owner retain];
    pthread_mutex_lock(&sDrawnLock);
    id before = _uiBacking;
    _uiBacking = owner;
    _uiBackingBytes = bytes;
    _uiBackingWidth = width;
    _uiBackingHeight = height;
    _uiBackingRowBytes = rowBytes;
    pthread_mutex_unlock(&sDrawnLock);
    [before release];
    _uiBackingOpaque = opaque;

    CGRect full = CGRectMake(0, 0, width, height);
    pthread_mutex_lock(&sMarksLock);
    _uiBackingMarks++;
    if (backingReplaced) {
        for (int i = 0; i < 2; i++)
            if (_uiBuffers[i].buffer != NULL)
                _uiBuffers[i].dirty = full;
        _uiBackingDamage = full;
        _uiBackingPending = YES;
    } else {
        CGRect part = CGRectNull;
        if (isfinite(damage.origin.x) && isfinite(damage.origin.y) &&
            isfinite(damage.size.width) && isfinite(damage.size.height))
            part = CGRectIntersection(CGRectIntegral(damage), full);
        if (!CGRectIsNull(part) && part.size.width >= 1 && part.size.height >= 1) {
            _uiBackingDamage = _uiBackingPending ? CGRectUnion(_uiBackingDamage, part) : part;
            _uiBackingPending = YES;
            for (int i = 0; i < 2; i++)
                if (_uiBuffers[i].buffer != NULL)
                    _uiBuffers[i].dirty = unionDirtyRect(_uiBuffers[i].dirty, part);
        }
    }
    pthread_mutex_unlock(&sMarksLock);
    [self presentBackingIfPossible];
    return YES;
}

- (void) discardPresentedBacking {
    pthread_mutex_lock(&sDrawnLock);
    id before = _uiBacking;
    _uiBacking = nil;
    _uiBackingBytes = NULL;
    pthread_mutex_unlock(&sDrawnLock);
    [before release];
    pthread_mutex_lock(&sMarksLock);
    _uiBackingPending = NO;
    _uiBackingDamage = CGRectNull;
    pthread_mutex_unlock(&sMarksLock);
}

- (void) toplevelConfigureApplying {
    if (_ui)
        _uiConfigureUnapplied = YES;
}

- (void) toplevelConfigureApplied {
    if (!_ui)
        return;
    _uiConfigureApplied = YES;
    _uiConfigureUnapplied = NO;
    [self presentBackingIfPossible];
}

// The window is not shown any more (the role is gone, or the surface is unmapped): what the compositor holds goes with it. The
// backing stays, to be shown again with the next showing.
- (void) presentSurfaceHidden {
    _uiCommittedSize = CGSizeZero;
    if (_uiFrameCallback != NULL) {
        WL.wl_proxy_destroy(_uiFrameCallback);
        _uiFrameCallback = NULL;
    }
    replaceSync(&_uiSizeSync, NULL);
    for (int i = 0; i < 2; i++)
        discardBuffer(_waylandConnection, &_uiBuffers[i]);
    _uiConfigureApplied = _uiConfigureUnapplied = NO;
    if (_uiBacking != nil) {
        pthread_mutex_lock(&sMarksLock);
        _uiBackingMarks++;
        _uiBackingPending = YES;
        _uiBackingDamage = CGRectMake(0, 0, _uiBackingWidth, _uiBackingHeight);
        pthread_mutex_unlock(&sMarksLock);
    }
}

- (void) presentSurfaceShown {
    _uiConfigureApplied = _uiConfigureUnapplied = NO;
}

#pragma mark - Where the window takes the mouse

// The mask, its rectangles and those of the child surfaces, and the requests for the input region belong to the main thread.
// A view that another thread displays is presented there: that thread leaves the changed part in _uiDrawnElsewhere, and
// the main thread looks at it after the commit (-lookAtFrameOfOtherThread).

- (void) setInputRegion: (NSData *) rects {
    pthread_mutex_lock(&sDrawnLock);
    NSData *before = _uiInputRegion;
    _uiInputRegion = [rects retain];
    pthread_mutex_unlock(&sDrawnLock);
    [before release];
}

- (BOOL) inputRegionContainsPoint: (CGPoint) point {
    pthread_mutex_lock(&sDrawnLock);
    const CGSDrawnRect *rects = [_uiInputRegion bytes];
    size_t count = [_uiInputRegion length] / sizeof(*rects);
    BOOL found = _uiInputRegion == nil;
    for (size_t i = 0; i < count && !found; i++)
        found = point.x >= rects[i].x && point.y >= rects[i].y && point.x < rects[i].x + rects[i].width &&
                point.y < rects[i].y + rects[i].height;
    pthread_mutex_unlock(&sDrawnLock);
    return found;
}

// The surface takes the mouse as a whole until a backing is committed again.
- (void) forgetDrawnMask {
    if (![NSThread isMainThread]) {
        [self performSelectorOnMainThread: _cmd
                               withObject: nil
                            waitUntilDone: NO
                                    modes: [NSArray arrayWithObject: NSRunLoopCommonModes]];
        return;
    }
    free(_uiDrawnMask);
    free(_uiDrawnRects);
    _uiDrawnMask = NULL;
    _uiDrawnRects = NULL;
    _uiDrawnRectCount = 0;
    [self setInputRegion: nil];
}

// Whether nothing at all is drawn in a part of the backing, which is most of a clear window.
static BOOL allTransparent(const uint8_t *bytes, size_t rowBytes, size_t width, size_t height) {
    const uint8_t alphaBytes[4] = {0, 0, 0, 255};
    uint32_t alpha;
    memcpy(&alpha, alphaBytes, 4);
    for (; height > 0; height--, bytes += rowBytes) {
        uint32_t any = 0, pixel;
        for (size_t i = 0; i < width; i++) {
            memcpy(&pixel, bytes + i * 4, 4);
            any |= pixel;
        }
        if (any & alpha)
            return NO;
    }
    return YES;
}

- (void) drawnMaskPauseExpired {
    _uiDrawnUpdatePending = NO;
    if (!_uiMouseWhereDrawn || _surface == NULL || _uiCommittedSize.width < 1 || (_uiDrawnMask != NULL && CGRectIsNull(_uiDrawnStale)))
        return;
    [self updateDrawnMaskInRect: CGRectNull logicalWidth: (int32_t) _uiCommittedSize.width];
    [self commitToplevelStateChanges];
}

// On that thread.
- (void) frameOfOtherThreadCommitted {
    if (!__atomic_exchange_n(&_uiDrawnElsewherePending, 1, __ATOMIC_ACQ_REL))
        [self performSelectorOnMainThread: @selector(lookAtFrameOfOtherThread)
                               withObject: nil
                            waitUntilDone: NO
                                    modes: [NSArray arrayWithObject: NSRunLoopCommonModes]];
}

- (void) lookAtFrameOfOtherThread {
    __atomic_exchange_n(&_uiDrawnElsewherePending, 0, __ATOMIC_ACQ_REL); // before the state is read: a later frame asks again
    pthread_mutex_lock(&sDrawnLock);
    CGRect part = _uiDrawnElsewhere;
    _uiDrawnElsewhere = CGRectNull;
    pthread_mutex_unlock(&sDrawnLock);
    if (!_uiMouseWhereDrawn || _surface == NULL || _uiCommittedSize.width < 1)
        return;
    if (!CGRectIsNull(part))
        [self updateDrawnMaskInRect: part logicalWidth: (int32_t) _uiCommittedSize.width];
    // This asks for the rectangles of the child surfaces, too.
    [self commitToplevelStateChanges];
}

// Brings the mask up to date with the part of the backing that is committed, now or after the pause that the last update
// asks for. Without a mask it is made for all of the backing. On the main thread.
- (void) updateDrawnMaskInRect: (CGRect) part logicalWidth: (int32_t) logicalWidth {
    // Another thread can present another backing meanwhile.
    pthread_mutex_lock(&sDrawnLock);
    id backing = [_uiBacking retain];
    const uint8_t *bytes = _uiBackingBytes;
    const size_t pixelsWide = _uiBackingWidth, pixelsHigh = _uiBackingHeight, rowBytes = _uiBackingRowBytes;
    pthread_mutex_unlock(&sDrawnLock);
    if (backing != nil && bytes != NULL)
        [self updateDrawnMaskInRect: part logicalWidth: logicalWidth bytes: bytes width: pixelsWide height: pixelsHigh bytesPerRow: rowBytes];
    [backing release];
}

- (void) updateDrawnMaskInRect: (CGRect) part
                  logicalWidth: (int32_t) logicalWidth
                         bytes: (const uint8_t *) bytes
                         width: (size_t) pixelsWide
                        height: (size_t) pixelsHigh
                   bytesPerRow: (size_t) rowBytes {
    size_t cell = (size_t) MAX(1, lround((double) kCGSDrawnCellPoints * pixelsWide / logicalWidth));
    size_t width = (pixelsWide + cell - 1) / cell, height = (pixelsHigh + cell - 1) / cell;
    BOOL fits = _uiDrawnMask != NULL && _uiDrawnMaskWidth == width && _uiDrawnMaskHeight == height && _uiDrawnCell == cell;
    const CFAbsoluteTime start = CFAbsoluteTimeGetCurrent();
    part = CGRectUnion(_uiDrawnStale, part);
    // The bound keeps a clock that was set back from stopping the updates.
    if (start < _uiDrawnPause && _uiDrawnPause - start <= 0.1) {
        _uiDrawnStale = part;
        if (!fits) {
            [self forgetDrawnMask];
            if (!_uiIgnoresMouse)
                WaylandMarshal(_surface, WP_SURFACE_SET_INPUT_REGION, NULL, 0, (union wl_argument[1]) {{.o = NULL}});
        }
        if (!_uiDrawnUpdatePending) {
            _uiDrawnUpdatePending = YES;
            [self performSelector: @selector(drawnMaskPauseExpired)
                       withObject: nil
                       afterDelay: _uiDrawnPause - start
                          inModes: [NSArray arrayWithObject: NSRunLoopCommonModes]];
        }
        return;
    }
    _uiDrawnStale = CGRectNull;
    part = CGRectIntersection(part, CGRectMake(0, 0, pixelsWide, pixelsHigh));
    if (!fits) {
        free(_uiDrawnMask);
        _uiDrawnMask = malloc(width * height);
        _uiDrawnMaskWidth = width;
        _uiDrawnMaskHeight = height;
        _uiDrawnCell = cell;
        part = CGRectMake(0, 0, pixelsWide, pixelsHigh);
    }
    if (CGRectIsEmpty(part))
        return;
    const uint8_t limit = kCGSDrawnAlphaByte;
    size_t right = MIN(width, ((size_t) CGRectGetMaxX(part) + cell - 1) / cell);
    size_t bottom = MIN(height, ((size_t) CGRectGetMaxY(part) + cell - 1) / cell);
    const size_t left = (size_t) part.origin.x / cell;
    for (size_t y = (size_t) part.origin.y / cell; y < bottom; y++) {
        const uint8_t *rows = bytes + y * cell * rowBytes;
        const size_t rowCount = MIN(cell, pixelsHigh - y * cell);
        for (size_t x = left; x < right; x++) {
            // A look at 16 cells at once
            size_t next = MIN(x + 16, right);
            if ((x - left) % 16 == 0 &&
                allTransparent(rows + x * cell * 4, rowBytes, MIN(next * cell, pixelsWide) - x * cell, rowCount)) {
                memset(_uiDrawnMask + y * width + x, 0, next - x);
                x = next - 1;
                continue;
            }
            size_t pixels = MIN(cell, pixelsWide - x * cell);
            uint8_t drawn = 0;
            for (size_t row = 0; row < rowCount && !drawn; row++) {
                // The alpha is the last byte of a pixel.
                const uint8_t *alpha = rows + row * rowBytes + x * cell * 4 + 3;
                for (size_t i = 0; i < pixels; i++)
                    drawn |= alpha[i * 4] >= limit;
            }
            _uiDrawnMask[y * width + x] = drawn ? 255 : 0;
        }
    }
    free(_uiDrawnRects);
    _uiDrawnRects = CGSDrawnMaskCopyRects(_uiDrawnMask, width, height, (double) cell * logicalWidth / pixelsWide,
                                          &_uiDrawnRectCount);
    const CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    _uiDrawnPause = now + CGSDrawnMaskPause(now - start, &_uiDrawnTook);
}

- (CGError) setToplevelTakesMouseWhereDrawn: (BOOL) whereDrawn {
    if (!_ui)
        return kCGErrorNotImplemented;
    if (_uiMouseWhereDrawn == whereDrawn)
        return kCGSErrorSuccess;
    _uiMouseWhereDrawn = whereDrawn;
    if (whereDrawn) {
        // There is no mask yet, so this makes it for all of the backing.
        if (_uiCommittedSize.width >= 1)
            [self updateDrawnMaskInRect: CGRectNull logicalWidth: (int32_t) _uiCommittedSize.width];
    } else {
        [self forgetDrawnMask];
        [self setToplevelIgnoresMouseEvents: _uiIgnoresMouse];
    }
    return kCGSErrorSuccess;
}

- (void) setToplevelDrawnRects: (const CGSDrawnRect *) rects count: (size_t) count {
    free(_uiDrawnChildRects);
    _uiDrawnChildRects = malloc(count * sizeof(*rects) + 1);
    memcpy(_uiDrawnChildRects, rects, count * sizeof(*rects));
    _uiDrawnChildRectCount = count;
    [self updateInputRegion];
}

// The input region is part of the state that the surface's next commit applies.
- (void) updateInputRegion {
    if (!_uiMouseWhereDrawn || _uiIgnoresMouse || _uiDrawnMask == NULL || _surface == NULL)
        return;
    NSMutableData *rects = [[NSMutableData alloc] initWithBytes: _uiDrawnRects length: _uiDrawnRectCount * sizeof(CGSDrawnRect)];
    [rects appendBytes: _uiDrawnChildRects length: _uiDrawnChildRectCount * sizeof(CGSDrawnRect)];
    // -setToplevelIgnoresMouseEvents: of another thread can replace it at any time.
    pthread_mutex_lock(&sDrawnLock);
    NSData *before = [_uiInputRegion retain];
    pthread_mutex_unlock(&sDrawnLock);
    if (![rects isEqual: before]) {
        struct wl_proxy *region = [_waylandConnection createObject: _waylandConnection->_compositor
                                                            opcode: WP_COMPOSITOR_CREATE_REGION
                                                         interface: &wl_region_interface
                                                         arguments: (union wl_argument[1]) {{.o = NULL}}
                                                              kind: CGSWaylandObjectNone
                                                            object: nil];
        const CGSDrawnRect *rect = [rects bytes];
        for (size_t i = 0; i < [rects length] / sizeof(*rect); i++)
            WaylandMarshal(region, WP_REGION_ADD, NULL, 0, (union wl_argument[4]) {{.i = rect[i].x}, {.i = rect[i].y},
                                                                                   {.i = rect[i].width}, {.i = rect[i].height}});
        WaylandMarshal(_surface, WP_SURFACE_SET_INPUT_REGION, NULL, 0, (union wl_argument[1]) {{.o = (struct wl_object *) region}});
        WaylandMarshal(region, WP_REGION_DESTROY, NULL, WL_MARSHAL_FLAG_DESTROY, (union wl_argument[1]) {{.o = NULL}});
        [self setInputRegion: rects];
    }
    [before release];
    [rects release];
}

- (void) presentTeardown {
    [self presentSurfaceHidden];
    [self discardPresentedBacking];
    [self destroyPresentScaleObjects];
}

- (void) commitToplevelStateChanges {
    if (!_ui || _surface == NULL || !_shown || _role == CGSWaylandRoleNone || !_uiConfigureApplied)
        return;
    [self commitUISurface];
    [_waylandConnection flush];
}

#pragma mark - Buffers

// The free buffer of the two for a frame of this size and format, made when it has none that fits. NULL while both are held by
// the compositor (the release asks for the frame again).
- (struct CGSWaylandPresentBuffer *) presentBufferWithWidth: (int32_t) width height: (int32_t) height format: (uint32_t) format {
    struct CGSWaylandPresentBuffer *reusable = NULL;
    WaylandRenderManager *render = [_waylandConnection renderManager];
    for (int i = 0; i < 2; i++) {
        struct CGSWaylandPresentBuffer *buffer = &_uiBuffers[i];
        // A dma-buf that can no longer be presented is rebuilt as shm.
        if (buffer->buffer != NULL && [render bufferCreationFailed: buffer->buffer])
            discardBuffer(_waylandConnection, buffer);
        if (buffer->busy) {
            // With explicit synchronization there is no wl_buffer.release event.
            if ([render releasePointSignalledForBuffer: buffer->buffer])
                buffer->busy = NO;
            else
                continue;
        }
        if (buffer->buffer != NULL && buffer->width == width && buffer->height == height && buffer->format == format)
            return buffer;
        if (reusable == NULL)
            reusable = buffer;
    }
    // Both buffers are still in use: present again when one is released.
    if (reusable == NULL)
        return NULL;

    if (width < 1 || height < 1 || width > INT32_MAX / 4 || height > INT32_MAX / (width * 4))
        return NULL;

    discardBuffer(_waylandConnection, reusable);

    int32_t stride = width * 4;
    size_t size = (size_t) stride * (size_t) height;

    // When the compositor advertised a format/modifier it can import, the pixels live in an IOSurface whose memory the host
    // exports as a dma-buf. The same IOSurface backs every frame of the slot, so GPU contents survive between commits and
    // the CPU view the copy writes to stays coherent. Any step that is not available falls back to wl_shm.
#ifdef WAYLAND_HAS_IOSURFACE
    uint32_t drmFormat = 0;
    uint64_t modifier = 0;
    BOOL needsAlpha = format == WP_SHM_FORMAT_ARGB8888;
    // The backing is premultiplied 8-bit ARGB, so a plain 8-bit format is asked for.
    if ([render preferredFormat: &drmFormat modifier: &modifier forSurface: _surface
                      needsAlpha: needsAlpha
                     pixelFormat: WaylandRenderPixelFormat8Bit]) {
        // GPU drivers that import a linear dma-buf need its rows to start at a multiple of the hardware pitch alignment (up
        // to 256 bytes); a compositor that samples the buffer with a GPU shows a window sheared when its row length is
        // not so aligned. The rows are padded, the compositor is given the real stride, and the copy honours it.
        size_t pitch = ((size_t) stride + 255) & ~(size_t) 255;
        size_t surfaceSize = pitch * (size_t) height;
        size_t pageSize = (size_t) getpagesize();
        size_t allocSize = (size_t) ((surfaceSize + pageSize - 1) / pageSize) * pageSize;
        if (allocSize >= surfaceSize) {
            NSMutableDictionary *properties = [NSMutableDictionary dictionary];
            [properties setObject: [NSNumber numberWithInt: width] forKey: (id) kIOSurfaceWidth];
            [properties setObject: [NSNumber numberWithInt: height] forKey: (id) kIOSurfaceHeight];
            [properties setObject: [NSNumber numberWithUnsignedInt: 4] forKey: (id) kIOSurfaceBytesPerElement];
            [properties setObject: [NSNumber numberWithUnsignedLong: pitch] forKey: (id) kIOSurfaceBytesPerRow];
            [properties setObject: [NSNumber numberWithUnsignedLongLong: allocSize] forKey: (id) kIOSurfaceAllocSize];
            [properties setObject: [NSNumber numberWithUnsignedInt: 'BGRA'] forKey: (id) kIOSurfacePixelFormat];

            IOSurfaceRef surface = IOSurfaceCreate((CFDictionaryRef) properties);
            if (surface != NULL) {
                struct wl_proxy *proxy = [render newBufferForIOSurface: surface
                                                                format: drmFormat
                                                              modifier: modifier
                                                            forSurface: _surface
                                                                 width: width
                                                                height: height
                                                                offset: 0
                                                                stride: (uint32_t) pitch];
                if (proxy != NULL) {
                    // The buffer has no dispatcher of its own. Without explicit synchronization the compositor still
                    // sends wl_buffer.release, which frees this slot.
                    [_waylandConnection attachDispatcherTo: proxy kind: CGSWaylandObjectPresentBuffer object: self];
                    reusable->buffer = proxy;
                    reusable->surface = surface;
                    reusable->width = width;
                    reusable->height = height;
                    reusable->format = format;
                    markDirty(reusable, CGRectMake(0, 0, width, height));
                    return reusable;
                }
                CFRelease(surface);
            }
        }
    }
#endif

    if (_waylandConnection->_shm == NULL)
        return NULL;
    int fd = WaylandCreateAnonymousFile(size);
    if (fd < 0) {
        NSLog(@"CoreGraphics Wayland backend: cannot allocate a %dx%d window buffer", width, height);
        return NULL;
    }
    void *data = mmap(NULL, size, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
    if (data == MAP_FAILED) {
        NSLog(@"CoreGraphics Wayland backend: cannot map a %dx%d window buffer: %s", width, height, strerror(errno));
        close(fd);
        return NULL;
    }

    // libwayland duplicates the descriptor when it marshals the request.
    union wl_argument poolArgs[3] = {{.o = NULL}, {.h = fd}, {.i = (int32_t) size}};
    struct wl_proxy *pool = [_waylandConnection createObject: _waylandConnection->_shm
                                                      opcode: WP_SHM_CREATE_POOL
                                                   interface: &wl_shm_pool_interface
                                                   arguments: poolArgs
                                                        kind: CGSWaylandObjectNone
                                                      object: nil];
    close(fd);
    if (pool == NULL) {
        munmap(data, size);
        return NULL;
    }
    union wl_argument bufferArgs[6] = {{.o = NULL}, {.i = 0}, {.i = width}, {.i = height}, {.i = stride}, {.u = format}};
    struct wl_proxy *proxy = [_waylandConnection createObject: pool
                                                       opcode: WP_SHM_POOL_CREATE_BUFFER
                                                    interface: &wl_buffer_interface
                                                    arguments: bufferArgs
                                                         kind: CGSWaylandObjectPresentBuffer
                                                       object: self];
    WaylandMarshal(pool, WP_SHM_POOL_DESTROY, NULL, WL_MARSHAL_FLAG_DESTROY, (union wl_argument[1]) {{.o = NULL}});
    if (proxy == NULL) {
        munmap(data, size);
        return NULL;
    }
    reusable->buffer = proxy;
    reusable->data = data;
    reusable->size = size;
    reusable->width = width;
    reusable->height = height;
    reusable->format = format;
    markDirty(reusable, CGRectMake(0, 0, width, height));
    return reusable;
}

- (void) presentBufferEvent: (uint32_t) opcode proxy: (struct wl_proxy *) proxy {
    if (opcode != WP_BUFFER_EV_RELEASE)
        return;
    // The release point is what releases an explicitly synchronized buffer. sway also sends wl_buffer.release for it, for the
    // use before the one the point belongs to: taking that as the release of the buffer lets the window attach it again while
    // the compositor still shows it, and the compositor then waits for the release it must give itself.
    for (int i = 0; i < 2; i++)
        if (_uiBuffers[i].buffer == proxy && !_uiBuffers[i].explicitSync)
            _uiBuffers[i].busy = NO;
    [self presentBackingIfPossible];
}

- (void) frameCallbackDone: (struct wl_proxy *) callback {
    if (callback != _uiFrameCallback)
        return;
    WL.wl_proxy_destroy(_uiFrameCallback);
    _uiFrameCallback = NULL;
    [self presentBackingIfPossible];
}

#pragma mark - Presenting

// Sent ahead of the commit of a new size: the compositor answers in order, so what it sends before the answer to this sync
// was made before it had the size.
- (void) syncBeforeNewSize {
    // The main thread reads the events, also while another thread presents. As long as this one is registered as a reader,
    // on a queue of its own that stays empty, the answer is not read before the proxy has its dispatcher and is stored:
    // an event of a proxy without a dispatcher is dropped.
    struct wl_display *display = _waylandConnection->_wlDisplay;
    struct wl_event_queue *queue = WL.wl_display_create_queue(display);
    BOOL reading = queue != NULL && WL.wl_display_prepare_read_queue(display, queue) == 0;
    union wl_argument args[1] = {{.o = NULL}};
    struct wl_proxy *sync = [_waylandConnection createObject: (struct wl_proxy *) _waylandConnection->_wlDisplay
                                                      opcode: WP_DISPLAY_SYNC
                                                   interface: &wl_callback_interface
                                                   arguments: args
                                                        kind: CGSWaylandObjectSizeSync
                                                      object: self];
    replaceSync(&_uiSizeSync, sync);
    if (reading)
        WL.wl_display_cancel_read(display);
    if (queue != NULL)
        WL.wl_event_queue_destroy(queue);
}

- (void) sizeSyncDone: (struct wl_proxy *) sync {
    pthread_mutex_lock(&sMarksLock);
    BOOL pending = sync == _uiSizeSync;
    if (pending)
        _uiSizeSync = NULL;
    pthread_mutex_unlock(&sMarksLock);
    if (pending)
        WL.wl_proxy_destroy(sync);
}

- (BOOL) presentedBackingSizeInFlight {
    return _uiSizeSync != NULL;
}

- (struct wl_proxy *) newFrameCallback {
    union wl_argument args[1] = {{.o = NULL}};
    return [_waylandConnection createObject: _surface
                                     opcode: WP_SURFACE_FRAME
                                  interface: &wl_callback_interface
                                  arguments: args
                                       kind: CGSWaylandObjectFrameCallback
                                     object: self];
}

// An explicitly synchronized buffer has no wl_buffer.release event: its release point is looked at again shortly, until a
// buffer is free.
- (void) pollExplicitReleases {
    BOOL waiting = NO;
    for (int i = 0; i < 2; i++)
        if (_uiBuffers[i].busy && _uiBuffers[i].explicitSync)
            waiting = YES;
    if (!waiting || _uiReleasePollPending)
        return;
    _uiReleasePollPending = YES;
#if __BLOCKS__
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 4 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        [self releasePollExpired];
    });
#else
    [self performSelector: @selector(releasePollExpired)
               withObject: nil
               afterDelay: 0.004
                  inModes: [NSArray arrayWithObject: NSRunLoopCommonModes]];
#endif
}

- (void) releasePollExpired {
    _uiReleasePollPending = NO;
    [self presentBackingIfPossible];
}

// Copies the backing into a buffer and commits it, at most once per frame callback, and only while the window is ready: shown,
// configured, the last configure applied by the UI layer, and no change of fullscreen waiting for the compositor's answer.
- (void) presentBackingIfPossible {
    if (!_uiBackingPending || !_ui || !_shown || _role == CGSWaylandRoleNone || _surface == NULL || !_uiConfigureApplied ||
        _uiConfigureUnapplied || _uiFullscreenSettling || _uiBacking == nil)
        return;

    // A compositor need not send the frame callback of a surface that nothing shows, as a window that a drawable's
    // subsurface covers as a whole (sway does not). A new size does not wait for it: the window's geometry follows the
    // commit, and the subsurface is clipped to the old geometry until then.
    // Test: tests/appkit-wayland-release-after-done.sh (mode covered)
    if (_uiFrameCallback != NULL) {
        int32_t newWidth = _uiLogicalSize.width >= 1 ? (int32_t) _uiLogicalSize.width : (int32_t) _uiBackingWidth;
        int32_t newHeight = _uiLogicalSize.height >= 1 ? (int32_t) _uiLogicalSize.height : (int32_t) _uiBackingHeight;
        if (CGSizeEqualToSize(_uiCommittedSize, CGSizeMake(newWidth, newHeight)))
            return;
    }

    size_t width = _uiBackingWidth, height = _uiBackingHeight;
    size_t sourceStride = _uiBackingRowBytes;
    const uint8_t *pixels = _uiBackingBytes;
    if (pixels == NULL)
        return;

    // The backing's premultiplied, little-endian ARGB is wl_shm's ARGB8888.
    uint32_t format = _uiBackingOpaque ? WP_SHM_FORMAT_XRGB8888 : WP_SHM_FORMAT_ARGB8888;
    struct CGSWaylandPresentBuffer *buffer = [self presentBufferWithWidth: (int32_t) width height: (int32_t) height format: format];
    if (buffer == NULL) {
        // Both buffers are held by the compositor. A release event presents again (-presentBufferEvent:proxy:). A frame
        // callback is no wake-up here: the compositor registers it with the next commit, and there is nothing to commit, so
        // it would never fire and the window would show no frame again.
        [self pollExplicitReleases];
        return;
    }

    // Read before the pixels are: what another thread draws and marks from here on is for the next frame.
    pthread_mutex_lock(&sMarksLock);
    unsigned marks = _uiBackingMarks;
    CGRect dirty = buffer->dirty, damaged = _uiBackingDamage;
    buffer->dirty = CGRectNull;
    pthread_mutex_unlock(&sMarksLock);

    CGRect full = CGRectMake(0, 0, width, height);
    CGRect copyRect = CGRectIsNull(dirty) ? CGRectNull : CGRectIntersection(CGRectIntegral(dirty), full);
    if (!CGRectIsNull(copyRect) && !CGRectIsEmpty(copyRect) &&
        copyRect.origin.x >= 0 && copyRect.origin.y >= 0 &&
        copyRect.size.width >= 1 && copyRect.size.height >= 1) {
        size_t x0 = (size_t) copyRect.origin.x;
        size_t y0 = (size_t) copyRect.origin.y;
        size_t cw = (size_t) copyRect.size.width;
        size_t ch = (size_t) copyRect.size.height;
        if (x0 < width && y0 < height) {
            if (cw > width - x0)
                cw = width - x0;
            if (ch > height - y0)
                ch = height - y0;
            size_t xOffset = x0 * 4;
            size_t rowCopyBytes = cw * 4;
            BOOL copied = NO;
            // Both start with the top row. An IOSurface's stride can differ from the tight shm stride.
#ifdef WAYLAND_HAS_IOSURFACE
            if (buffer->surface != NULL) {
                if (IOSurfaceLock(buffer->surface, 0, NULL) != kIOSurfaceSuccess) {
                    markDirty(buffer, dirty);
                    return;
                }
                uint8_t *destination = (uint8_t *) IOSurfaceGetBaseAddressOfPlane(buffer->surface, 0);
                size_t destinationStride = IOSurfaceGetBytesPerRowOfPlane(buffer->surface, 0);
                if (destination != NULL && destinationStride >= width * 4) {
                    for (size_t row = y0; row < y0 + ch; row++)
                        memcpy(destination + row * destinationStride + xOffset,
                               pixels + row * sourceStride + xOffset, rowCopyBytes);
                    copied = YES;
                }
                IOSurfaceUnlock(buffer->surface, 0, NULL);
            } else
#endif
            {
                size_t destinationStride = width * 4;
                for (size_t row = y0; row < y0 + ch; row++)
                    memcpy((uint8_t *) buffer->data + row * destinationStride + xOffset,
                           pixels + row * sourceStride + xOffset, rowCopyBytes);
                copied = YES;
            }
            if (!copied) {
                markDirty(buffer, dirty);
                return;
            }
        }
    }

    uint32_t compositorVersion = WL.wl_proxy_get_version(_waylandConnection->_compositor);
    if (compositorVersion >= 3) {
        union wl_argument scale[1] = {{.i = _uiFractionalScale != NULL ? 1 : (_uiBufferScale > 0 ? _uiBufferScale : 1)}};
        WaylandMarshal(_surface, WP_SURFACE_SET_BUFFER_SCALE, NULL, 0, scale);
    }
    int32_t logicalWidth = _uiLogicalSize.width >= 1 ? (int32_t) _uiLogicalSize.width : (int32_t) width;
    int32_t logicalHeight = _uiLogicalSize.height >= 1 ? (int32_t) _uiLogicalSize.height : (int32_t) height;
    if (_uiViewport != NULL) {
        union wl_argument destination[] = {{.i = logicalWidth}, {.i = logicalHeight}};
        WaylandMarshal(_uiViewport, WP_VIEWPORT_SET_DESTINATION, NULL, 0, destination);
    }
    union wl_argument attach[3] = {{.o = (struct wl_object *) buffer->buffer}, {.i = 0}, {.i = 0}};
    pthread_mutex_lock(&_uiFrameLock);
    WaylandMarshal(_surface, WP_SURFACE_ATTACH, NULL, 0, attach);

    union wl_argument damage[4] = {{.i = 0}, {.i = 0}, {.i = logicalWidth}, {.i = logicalHeight}};
    if (compositorVersion >= 4) {
        CGRect part = full;
        if (CGSizeEqualToSize(_uiCommittedSize, CGSizeMake(logicalWidth, logicalHeight))) {
            part = CGRectIntersection(damaged, full);
            if (CGRectIsNull(part) || part.size.width < 1 || part.size.height < 1)
                part = full;
        }
        damage[0].i = (int32_t) part.origin.x;
        damage[1].i = (int32_t) part.origin.y;
        damage[2].i = (int32_t) part.size.width;
        damage[3].i = (int32_t) part.size.height;
    }
    WaylandMarshal(_surface, compositorVersion >= 4 ? WP_SURFACE_DAMAGE_BUFFER : WP_SURFACE_DAMAGE, NULL, 0, damage);

    if (_uiMouseWhereDrawn) {
        CGRect part = CGRectIsNull(_uiBackingDamage) ? full : CGRectIntersection(_uiBackingDamage, full);
        if ([NSThread isMainThread]) {
            [self updateDrawnMaskInRect: part logicalWidth: logicalWidth];
        } else {
            pthread_mutex_lock(&sDrawnLock);
            _uiDrawnElsewhere = CGRectUnion(_uiDrawnElsewhere, part);
            pthread_mutex_unlock(&sDrawnLock);
        }
    }

    BOOL first = _uiCommittedSize.width < 1;
    if (!CGSizeEqualToSize(_uiCommittedSize, CGSizeMake(logicalWidth, logicalHeight)))
        [self syncBeforeNewSize];
    _uiCommittedSize = CGSizeMake(logicalWidth, logicalHeight);
    if (_uiFrameCallback != NULL)
        WL.wl_proxy_destroy(_uiFrameCallback);
    _uiFrameCallback = [self newFrameCallback];

    [self updateWindowGeometryForSize: _uiCommittedSize];
    // fifo (and explicit sync for a dma-buf buffer, if one was attached) must be set before commit.
    buffer->explicitSync = [[_waylandConnection renderManager] beginFrameForSurface: _surface buffer: buffer->buffer];
    // Before the commit: the main thread can read the release while another thread is still in here.
    buffer->busy = YES;
    [self commitUISurface];
    pthread_mutex_unlock(&_uiFrameLock);
    if (first && _role == CGSWaylandRoleSubsurface) {
        // The window now takes the pointer, which may be over it.
        [self commitSubsurfaceParent];
        [_waylandConnection pointerTargetsChanged];
    }
    pthread_mutex_lock(&sMarksLock);
    if (marks == _uiBackingMarks) {
        _uiBackingPending = NO;
        _uiBackingDamage = CGRectNull;
    }
    pthread_mutex_unlock(&sMarksLock);
    [_waylandConnection flush];
    if (first) {
        CGSToplevelEvent event = {.kind = kCGSToplevelEventContentsShown, .rect = CGRectNull};
        [self postToplevelEvent: &event];
    }
}

@end
