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

#import <AppKit/NSGraphics.h>
#import <AppKit/AppKitIvarLayout.h>
#import <ApplicationServices/ApplicationServices.h>
#import <Foundation/Foundation.h>

@class CIContext;
@class NSWindow, NSBitmapImageRep;

NS_ASSUME_NONNULL_BEGIN

typedef enum {
    NSImageInterpolationDefault = kCGInterpolationDefault,
    NSImageInterpolationNone = kCGInterpolationNone,
    NSImageInterpolationLow = kCGInterpolationLow,
    NSImageInterpolationHigh = kCGInterpolationHigh,
} NSImageInterpolation;

typedef enum {
    NSColorRenderingIntentDefault = kCGRenderingIntentDefault,
    NSColorRenderingIntentAbsoluteColorimetric =
            kCGRenderingIntentAbsoluteColorimetric,
    NSColorRenderingIntentRelativeColorimetric =
            kCGRenderingIntentRelativeColorimetric,
    NSColorRenderingIntentPerceptual = kCGRenderingIntentPerceptual,
    NSColorRenderingIntentSaturation = kCGRenderingIntentSaturation,
} NSColorRenderingIntent;

typedef NSString *NSGraphicsContextAttributeKey NS_STRING_ENUM;

APPKIT_EXPORT NSGraphicsContextAttributeKey const NSGraphicsContextDestinationAttributeName;
APPKIT_EXPORT NSGraphicsContextAttributeKey const NSGraphicsContextRepresentationFormatAttributeName;
APPKIT_EXPORT NSString *const NSGraphicsContextPDFFormat;
APPKIT_EXPORT NSString *const NSGraphicsContextPSFormat;

#define _NS_SIDE_NSGraphicsContext 0, 1,
@interface NSGraphicsContext : NSObject {
    NS_EXTRA_IVARS_BEGIN(NSGraphicsContext)
    CGContextRef _graphicsPort;
    CIContext *_ciContext;
    NSMutableArray *_focusStack;
    BOOL _isDrawingToScreen;
    BOOL _isFlipped;
    NSDictionary *_deviceDescription;
    NSDictionary *_attributes;
    BOOL _ownsPDFContext;
    BOOL _shouldAntialias;
    NSColorRenderingIntent _renderingIntent;
    NSPoint _patternPhase;
    // Focus ring style set by NSSetFocusRingStyle (0 = none, else placement + 1) and its saved states
    NSInteger _focusRingPlacement;
    BOOL _focusRingOuterOnly;
    NSMutableArray *_focusRingStack;
    NSInteger _flushedWindow; // the number of the window a thread other than the main one draws into with this, or 0
    BOOL _flushQueued;
    NS_SIDE_IVARS_END(NSGraphicsContext)
}

+ (nullable NSGraphicsContext *) graphicsContextWithAttributes: (NSDictionary<NSGraphicsContextAttributeKey, id> *) attributes;
@property(readonly, copy, nullable) NSDictionary<NSGraphicsContextAttributeKey, id> *attributes;
+ (void) setGraphicsState: (NSInteger) gState;
+ (NSGraphicsContext *) graphicsContextWithWindow: (NSWindow *) window;
+ (NSGraphicsContext *) graphicsContextWithGraphicsPort: (CGContextRef) context
                                                flipped: (BOOL) flipped;
+ (nullable NSGraphicsContext *) graphicsContextWithBitmapImageRep:
        (NSBitmapImageRep *) imageRep;
+ (NSGraphicsContext *) graphicsContextWithCGContext: (CGContextRef) context
                                             flipped: (BOOL) flipped;

@property (nullable, class, readonly, retain) NSGraphicsContext *currentContext NS_SWIFT_NAME(current);
+ (void) setCurrentContext: (nullable NSGraphicsContext *) context;

+ (void) saveGraphicsState;
+ (void) restoreGraphicsState;

+ (BOOL) currentContextDrawingToScreen;

@property (readonly) void *graphicsPort NS_RETURNS_INNER_POINTER;
@property (readonly) CGContextRef CGContext NS_RETURNS_INNER_POINTER NS_SWIFT_NAME(cgContext);
- (void) setFocusStack: (null_unspecified NSMutableArray *) stack;
- (null_unspecified NSMutableArray *) focusStack;

@property (readonly) BOOL isDrawingToScreen;
@property (readonly) BOOL isFlipped;


@property(nonatomic) BOOL shouldAntialias;
@property(nonatomic) NSImageInterpolation imageInterpolation;
@property(nonatomic) NSColorRenderingIntent colorRenderingIntent;
@property NSCompositingOperation compositingOperation;
@property(nonatomic) NSPoint patternPhase;

- (nullable CIContext *) CIContext;

- (void) saveGraphicsState;
- (void) restoreGraphicsState;

- (void) flushGraphics;

// The window server connection id for this context, as passed to CGS* calls.
// All windows belong to the process's main connection.
- (NSInteger) contextID;

@end

@interface NSGraphicsContext (QuartzDebugging)

+ (void) setQuartzDebuggingEnabled: (BOOL) enabled;

+ (BOOL) quartzDebuggingIsEnabled;

+ (BOOL) inQuartzDebugMode;

+ (void) setQuartzDebugMode: (BOOL) mode;

@end

NS_ASSUME_NONNULL_END
