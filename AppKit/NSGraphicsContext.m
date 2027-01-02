/* Copyright (c) 2006-2007 Christopher J. W. Lloyd

Permission is hereby granted, free of charge, to any person obtaining a copy of
this software and associated documentation files (the "Software"), to deal in
the Software without restriction, including without limitation the rights to
use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of
the Software, and to permit persons to whom the Software is furnished to do so,
subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS
FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR
COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER
IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN
CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE. */
#import <AppKit/NSBitmapImageRep-Private.h>
#import <AppKit/NSCachedImageRep.h>
#import <AppKit/NSGraphicsContext.h>
#import <CoreGraphics/CoreGraphicsPrivate.h>
#import <AppKit/NSRaise.h>
#import <AppKit/NSWindow-Private.h>
#import <AppKit/AKThreadShared.h>
#import <ApplicationServices/ApplicationServices.h>
#import <QuartzCore/CIContext.h>
#import "NSGraphics-Private.h"

NSGraphicsContextAttributeKey const NSGraphicsContextDestinationAttributeName = @"NSGraphicsContextDestinationAttributeName";
NSGraphicsContextAttributeKey const NSGraphicsContextRepresentationFormatAttributeName = @"NSGraphicsContextRepresentationFormatAttributeName";
NSString *const NSGraphicsContextPDFFormat = @"NSGraphicsContextPDFFormat";
NSString *const NSGraphicsContextPSFormat = @"NSGraphicsContextPSFormat";

@class NSColor;

@interface NSBitmapGraphicsContext : NSGraphicsContext
@end

@implementation NSBitmapGraphicsContext
@end

@implementation NSGraphicsContext

- (NSInteger) contextID {
    return CGSMainConnectionID();
}

+ (void) initialize {
    if (self != [NSGraphicsContext class])
        return;

    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];

    BOOL enabled = [defaults boolForKey: @"NSQuartzDebugEnabled"];

    if (enabled) {
        NSLog(@"enabling Quartz Debugging emulation");
    }

    [NSGraphicsContext setQuartzDebuggingEnabled: enabled];

    [pool drain];
}

- initWithWindow: (NSWindow *) window {
    NS_EXTRA(NSGraphicsContext, self)->_graphicsPort = CGContextRetain([window cgContext]);
    NS_EXTRA(NSGraphicsContext, self)->_focusStack = [NSMutableArray new];
    NS_EXTRA(NSGraphicsContext, self)->_isDrawingToScreen = YES;
    NS_EXTRA(NSGraphicsContext, self)->_isFlipped = NO;
    NS_EXTRA(NSGraphicsContext, self)->_deviceDescription = [[window deviceDescription] copy];
    NS_EXTRA(NSGraphicsContext, self)->_shouldAntialias = YES;
    NS_EXTRA(NSGraphicsContext, self)->_renderingIntent = NSColorRenderingIntentDefault;
    if (![NSThread isMainThread])
        NS_EXTRA(NSGraphicsContext, self)->_flushedWindow = [window windowNumber];
    return self;
}

- initWithGraphicsPort: (CGContextRef) context flipped: (BOOL) flipped {
    NS_EXTRA(NSGraphicsContext, self)->_graphicsPort = CGContextRetain(context);
    NS_EXTRA(NSGraphicsContext, self)->_focusStack = [NSMutableArray new];
    NS_EXTRA(NSGraphicsContext, self)->_isDrawingToScreen = CGContextIsBitmapContext(context);
    NS_EXTRA(NSGraphicsContext, self)->_isFlipped = flipped;
    NS_EXTRA(NSGraphicsContext, self)->_deviceDescription =
            [[NSDictionary dictionaryWithObject: [NSNumber numberWithBool: NO]
                                         forKey: NSDeviceIsScreen] copy];
    NS_EXTRA(NSGraphicsContext, self)->_shouldAntialias = YES;
    NS_EXTRA(NSGraphicsContext, self)->_renderingIntent = NSColorRenderingIntentDefault;
    return self;
}

- initWithBitmapImageRep: (NSBitmapImageRep *) imageRep {
    CGColorSpaceRef colorSpace = [imageRep CGColorSpace];

    if (colorSpace == nil) {
        [self dealloc];
        return nil;
    }

    NS_EXTRA(NSGraphicsContext, self)->_graphicsPort = CGBitmapContextCreate(
            [imageRep bitmapData], [imageRep pixelsWide], [imageRep pixelsHigh],
            [imageRep bitsPerSample], [imageRep bytesPerRow], colorSpace,
            [imageRep CGBitmapInfo]);

    if (NS_EXTRA(NSGraphicsContext, self)->_graphicsPort == nil) {
        [self dealloc];
        return nil;
    }

    // One unit is a point of the bitmap's size, not a pixel (macOS 26.7.3; appkit-bitmap-size-in-points.m).
    NSSize size = [imageRep size];
    if (size.width > 0 && size.height > 0)
        CGContextScaleCTM(NS_EXTRA(NSGraphicsContext, self)->_graphicsPort,
                          [imageRep pixelsWide] / size.width, [imageRep pixelsHigh] / size.height);

    NS_EXTRA(NSGraphicsContext, self)->_focusStack = [NSMutableArray new];
    NS_EXTRA(NSGraphicsContext, self)->_isDrawingToScreen = YES;
    NS_EXTRA(NSGraphicsContext, self)->_isFlipped = NO;
    NS_EXTRA(NSGraphicsContext, self)->_deviceDescription =
            [[NSDictionary dictionaryWithObject: [NSNumber numberWithBool: YES]
                                         forKey: NSDeviceIsScreen] copy];
    NS_EXTRA(NSGraphicsContext, self)->_shouldAntialias = YES;
    return self;
}

- (void) dealloc {
    if (NS_EXTRA(NSGraphicsContext, self)->_ownsPDFContext)
        CGPDFContextClose(NS_EXTRA(NSGraphicsContext, self)->_graphicsPort);
    [NS_EXTRA(NSGraphicsContext, self)->_attributes release];
    if (NS_EXTRA(NSGraphicsContext, self)->_graphicsPort != NULL)
        CGContextRelease(NS_EXTRA(NSGraphicsContext, self)->_graphicsPort);
    [NS_EXTRA(NSGraphicsContext, self)->_ciContext release];
    [NS_EXTRA(NSGraphicsContext, self)->_focusStack release];
    [NS_EXTRA(NSGraphicsContext, self)->_focusRingStack release];
    [NS_EXTRA(NSGraphicsContext, self)->_deviceDescription release];
    NS_EXTRA_FREE(NSGraphicsContext, self);
    [super dealloc];
}

// macOS uses this private class for every context that is not a window's, PDF contexts included.
static Class classForContext(Class class) {
    return class == [NSGraphicsContext class] ? [NSBitmapGraphicsContext class] : class;
}

+ (NSGraphicsContext *) graphicsContextWithWindow: (NSWindow *) window {
    return [[[self alloc] initWithWindow: window] autorelease];
}

+ (NSGraphicsContext *) graphicsContextWithGraphicsPort: (CGContextRef) context
                                                flipped: (BOOL) flipped
{
    return [[[classForContext(self) alloc]
            initWithGraphicsPort: context
                         flipped: flipped] autorelease];
}

+ (NSGraphicsContext *) graphicsContextWithBitmapImageRep:
        (NSBitmapImageRep *) imageRep
{
    return [[[classForContext(self) alloc]
            initWithBitmapImageRep: imageRep] autorelease];
}

+ (NSGraphicsContext *) graphicsContextWithCGContext: (CGContextRef) context
                                             flipped: (BOOL) flipped
{
    return [[[classForContext(self) alloc]
            initWithGraphicsPort: context
                         flipped: flipped] autorelease];
}

+ (NSGraphicsContext *) graphicsContextWithAttributes: (NSDictionary *) attributes {
    id destination = [attributes objectForKey: NSGraphicsContextDestinationAttributeName];
    NSString *format = [attributes objectForKey: NSGraphicsContextRepresentationFormatAttributeName];
    NSGraphicsContext *context = nil;
    if (format == nil && [destination isKindOfClass: [NSWindow class]]) {
        context = [self graphicsContextWithWindow: destination];
    } else if (format == nil && [destination isKindOfClass: [NSBitmapImageRep class]]) {
        context = [self graphicsContextWithBitmapImageRep: destination];
    } else if ([format isEqualToString: NSGraphicsContextPDFFormat]) {
        CGContextRef port = NULL;
        if ([destination isKindOfClass: [NSMutableData class]]) {
            CGDataConsumerRef consumer = CGDataConsumerCreateWithCFData((CFMutableDataRef)destination);
            if (consumer != NULL) {
                port = CGPDFContextCreate(consumer, NULL, NULL);
                CGDataConsumerRelease(consumer);
            }
        } else if ([destination isKindOfClass: [NSURL class]] && [destination isFileURL]) {
            port = CGPDFContextCreateWithURL((CFURLRef)destination, NULL, NULL);
        }
        if (port != NULL) {
            context = [self graphicsContextWithCGContext: port flipped: NO];
            if (context != nil)
                NS_EXTRA(NSGraphicsContext, context)->_ownsPDFContext = YES;
            CGContextRelease(port);
        }
    }
    // There is no PostScript drawing backend. A context for a window or a bitmap does not report its attributes.
    if (context != nil && format != nil)
        NS_EXTRA(NSGraphicsContext, context)->_attributes = [attributes copy];
    return context;
}

- (NSDictionary *) attributes {
    return NS_EXTRA(NSGraphicsContext, self)->_attributes;
}

+ (void) setGraphicsState: (NSInteger) gState {
    // No context publishes a window-server graphics state identifier.
}

static NSMutableArray *_contextStack() {
    NSMutableDictionary *shared = AKThreadSharedDictionary();
    NSMutableArray *stack = [shared objectForKey: @"NSGraphicsContext.stack"];

    if (stack == nil) {
        stack = [NSMutableArray array];
        [shared setObject: stack forKey: @"NSGraphicsContext.stack"];
    }

    return stack;
}

static NSGraphicsContext *_currentContext() {
    NSMutableDictionary *shared = AKThreadSharedDictionary();
    id result = [shared objectForKey: @"NSGraphicsContext"];

    if (result == [NSNull null])
        return nil;

    return result;
}

CGContextRef NSCurrentGraphicsPort() {
    if (_currentContext() == nil)
        return NULL;

    return NS_EXTRA(NSGraphicsContext, _currentContext())->_graphicsPort;
}

NSMutableArray *NSCurrentFocusStack() {
    if (_currentContext() == nil)
        return nil;

    return NS_EXTRA(NSGraphicsContext, _currentContext())->_focusStack;
}

+ (NSGraphicsContext *) currentContext {
    NSGraphicsContext *current = _currentContext();

    return current;
}

+ (void) setCurrentContext: (NSGraphicsContext *) context {
    NSMutableDictionary *shared = AKThreadSharedDictionary();

    if (context == nil)
        [shared setObject: [NSNull null] forKey: @"NSGraphicsContext"];
    else
        [shared setObject: context forKey: @"NSGraphicsContext"];
}

+ (void) saveGraphicsState {
    NSGraphicsContext *current = _currentContext();

    // Having no context is a state too: the matching restore goes back to none.
    [_contextStack() addObject: current != nil ? (id) current : [NSNull null]];
    [current saveGraphicsState];
}

+ (void) restoreGraphicsState {
    id saved = [_contextStack() lastObject];

    if (saved != nil) {
        NSGraphicsContext *current = saved != [NSNull null] ? saved : nil;

        [self setCurrentContext: current];
        [_contextStack() removeLastObject];
        [current restoreGraphicsState];
    }
}

// How many states +saveGraphicsState has saved on this thread
+ (NSUInteger) _savedGraphicsStateCount {
    return [_contextStack() count];
}

+ (BOOL) currentContextDrawingToScreen {
    return [[NSGraphicsContext currentContext] isDrawingToScreen];
}

- (void *) graphicsPort {
    return NS_EXTRA(NSGraphicsContext, self)->_graphicsPort;
}

- (CGContextRef) CGContext {
    return [self graphicsPort];
}

- (NSMutableArray *) focusStack {
    return NS_EXTRA(NSGraphicsContext, self)->_focusStack;
}

- (void) setFocusStack: (NSMutableArray *) stack {
    NSMutableArray *replacement = [stack retain];
    [NS_EXTRA(NSGraphicsContext, self)->_focusStack release];
    NS_EXTRA(NSGraphicsContext, self)->_focusStack = replacement;
}

- (BOOL) isDrawingToScreen {
    return NS_EXTRA(NSGraphicsContext, self)->_isDrawingToScreen;
}

- (BOOL) isFlipped {
    NSView *focusView = [NS_EXTRA(NSGraphicsContext, self)->_focusStack lastObject];

    if (focusView != nil)
        return [focusView isFlipped];

    return NS_EXTRA(NSGraphicsContext, self)->_isFlipped;
}

- (void) setShouldAntialias: (BOOL) flag {
    CGContextSetShouldAntialias(NS_EXTRA(NSGraphicsContext, self)->_graphicsPort, flag);
    NS_EXTRA(NSGraphicsContext, self)->_shouldAntialias = flag;
}

- (void) setImageInterpolation: (NSImageInterpolation) value {
    CGContextSetInterpolationQuality(NS_EXTRA(NSGraphicsContext, self)->_graphicsPort, (CGInterpolationQuality)value);
}

- (void) setColorRenderingIntent: (NSColorRenderingIntent) value {
    CGContextSetRenderingIntent(NS_EXTRA(NSGraphicsContext, self)->_graphicsPort, (CGColorRenderingIntent)value);
    NS_EXTRA(NSGraphicsContext, self)->_renderingIntent = value;
}

- (void) setCompositingOperation: (NSCompositingOperation) value {
    if (value > NSCompositingOperationLuminosity)
        return;
    CGContextSetBlendMode(NS_EXTRA(NSGraphicsContext, self)->_graphicsPort, _NSBlendModeForCompositingOperation(value));
}

- (void) setPatternPhase: (NSPoint) phase {
    CGContextSetPatternPhase(NS_EXTRA(NSGraphicsContext, self)->_graphicsPort, CGSizeMake(phase.x, phase.y));
    NS_EXTRA(NSGraphicsContext, self)->_patternPhase = phase;
}

- (BOOL) shouldAntialias {
    return NS_EXTRA(NSGraphicsContext, self)->_shouldAntialias;
}

- (NSImageInterpolation) imageInterpolation {
    return (NSImageInterpolation)CGContextGetInterpolationQuality(NS_EXTRA(NSGraphicsContext, self)->_graphicsPort);
}

- (NSColorRenderingIntent) colorRenderingIntent {
    return NS_EXTRA(NSGraphicsContext, self)->_renderingIntent;
}

// QUIRK: this is the blend mode of the CGContext, and the operations that are not Porter-Duff ones (highlight and
// multiply to luminosity) read as source-over. Not documented. Evidence: black-box observation on macOS 26.7.3 (tier 2).
// Test: appkit-context-compositing-operation.m
- (NSCompositingOperation) compositingOperation {
    CGBlendMode mode = CGContextGetBlendMode(NS_EXTRA(NSGraphicsContext, self)->_graphicsPort);

    for (NSCompositingOperation op = NSCompositingOperationClear; op <= NSCompositingOperationPlusLighter; op++) {
        if (_NSBlendModeForCompositingOperation(op) == mode)
            return op;
    }
    return NSCompositingOperationSourceOver;
}

- (NSPoint) patternPhase {
    return NS_EXTRA(NSGraphicsContext, self)->_patternPhase;
}

- (CIContext *) CIContext {
#ifndef __ppc__ // CoreImage has no ppc slice (yet)
    if (NS_EXTRA(NSGraphicsContext, self)->_ciContext == nil)
        NS_EXTRA(NSGraphicsContext, self)->_ciContext = [[CIContext contextWithCGContext: NS_EXTRA(NSGraphicsContext, self)->_graphicsPort
                                              options: nil] retain];
#endif /* __ppc__ */

    return NS_EXTRA(NSGraphicsContext, self)->_ciContext;
}

- (void) saveGraphicsState {
    CGContextSaveGState(NS_EXTRA(NSGraphicsContext, self)->_graphicsPort);
    // the focus ring style is part of the graphics state
    if (NS_EXTRA(NSGraphicsContext, self)->_focusRingStack == nil)
        NS_EXTRA(NSGraphicsContext, self)->_focusRingStack = [[NSMutableArray alloc] init];
    NSInteger packed = NS_EXTRA(NSGraphicsContext, self)->_focusRingPlacement * 2 +
                       (NS_EXTRA(NSGraphicsContext, self)->_focusRingOuterOnly ? 1 : 0);
    [NS_EXTRA(NSGraphicsContext, self)->_focusRingStack addObject: [NSNumber numberWithInteger: packed]];
}

- (void) restoreGraphicsState {
    CGContextRestoreGState(NS_EXTRA(NSGraphicsContext, self)->_graphicsPort);
    NSMutableArray *stack = NS_EXTRA(NSGraphicsContext, self)->_focusRingStack;

    if ([stack count] > 0) {
        NSInteger packed = [[stack lastObject] integerValue];

        NS_EXTRA(NSGraphicsContext, self)->_focusRingPlacement = packed / 2;
        NS_EXTRA(NSGraphicsContext, self)->_focusRingOuterOnly = (packed & 1) ? YES : NO;
        [stack removeLastObject];
    }
}

- (NSInteger) _focusRingPlacement {
    return NS_EXTRA(NSGraphicsContext, self)->_focusRingPlacement;
}

- (BOOL) _focusRingOuterOnly {
    return NS_EXTRA(NSGraphicsContext, self)->_focusRingOuterOnly;
}

- (void) _setFocusRingPlacement: (NSInteger) placement outerOnly: (BOOL) outerOnly {
    NS_EXTRA(NSGraphicsContext, self)->_focusRingPlacement = placement;
    NS_EXTRA(NSGraphicsContext, self)->_focusRingOuterOnly = outerOnly;
}

- (void) flushGraphics {
    CGContextFlush(NS_EXTRA(NSGraphicsContext, self)->_graphicsPort);
    // The main thread shows what another thread drew into a window; this one does not wait for it.
    if (NS_EXTRA(NSGraphicsContext, self)->_flushedWindow > 0 &&
        !__atomic_exchange_n(&NS_EXTRA(NSGraphicsContext, self)->_flushQueued, YES, __ATOMIC_ACQ_REL))
        [self performSelectorOnMainThread: @selector(_flushWindow) withObject: nil waitUntilDone: NO];
}

- (void) _flushWindow {
    __atomic_store_n(&NS_EXTRA(NSGraphicsContext, self)->_flushQueued, NO, __ATOMIC_RELEASE);
    // By its number, as the window may be gone by now.
    NSWindow *window = [NSApp windowWithWindowNumber: NS_EXTRA(NSGraphicsContext, self)->_flushedWindow];
    [window dirtyRect: NSMakeRect(0, 0, [window frame].size.width, [window frame].size.height)];
    [window flushWindow];
}

- (NSDictionary *) deviceDescription {
    return NS_EXTRA(NSGraphicsContext, self)->_deviceDescription;
}

@end

static BOOL sQuartzDebuggingEnabled = NO;
static BOOL sQuartzDebugging = NO;

@implementation NSGraphicsContext (QuartzDebugging)

+ (void) setQuartzDebuggingEnabled: (BOOL) enabled {
    sQuartzDebuggingEnabled = enabled;
}

+ (BOOL) quartzDebuggingIsEnabled {
    return sQuartzDebuggingEnabled;
}

+ (BOOL) inQuartzDebugMode {
    return sQuartzDebuggingEnabled && sQuartzDebugging;
}

+ (void) setQuartzDebugMode: (BOOL) mode {
    sQuartzDebugging = mode;
}

@end
