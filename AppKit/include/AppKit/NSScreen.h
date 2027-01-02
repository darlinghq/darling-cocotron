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

#import <CoreGraphics/CGDirectDisplay.h>
#import <AppKit/AppKitIvarLayout.h>
#import <AppKit/NSGraphics.h>
#import <Foundation/Foundation.h>

@class CADisplayLink, NSColorSpace;

NS_ASSUME_NONNULL_BEGIN

extern NSNotificationName const NSScreenColorSpaceDidChangeNotification;

typedef NSString *NSDeviceDescriptionKey;

@interface NSScreen : NSObject {
    NS_LEGACY_IVAR_PAD(_NSScreenReserved, 24)
    NS_EXTRA_IVARS_BEGIN(NSScreen)
    NSWindowDepth _depth;
    NSRect _frame;
    NSRect _visibleFrame;
    NSData *_edid;
    CGDirectDisplayID _directDisplayID;
    CGFloat _backingScale;
    NSString *_outputName;
    NS_EXTRA_IVARS_END(NSScreen)
}

@property(readonly) NSWindowDepth depth;
// Zero-terminated.
- (const NSWindowDepth *) supportedWindowDepths NS_RETURNS_INNER_POINTER;
@property(readonly, copy) NSDictionary<NSDeviceDescriptionKey, id> *deviceDescription;

@property (nullable, class, readonly, retain) NSScreen *mainScreen;
@property (nullable, class, readonly, retain) NSScreen *deepestScreen;

@property(class, readonly, retain, nonnull) NSArray<NSScreen *> *screens;

@property(class, readonly) BOOL screensHaveSeparateSpaces API_AVAILABLE(macos(10.9));

- (null_unspecified instancetype) initWithFrame: (NSRect) frame visibleFrame: (NSRect) visibleFrame;

@property (readonly) NSRect frame;

@property(nonatomic, readonly) NSRect visibleFrame;

@property(nonatomic, readonly) CGFloat userSpaceScaleFactor;
@property (readonly) CGFloat backingScaleFactor;
@property(nullable, nonatomic, readonly) NSColorSpace *colorSpace;
@property(nonatomic, readonly) NSString *localizedName;

@property(nonatomic, readonly) CGFloat maximumExtendedDynamicRangeColorComponentValue;
@property(nonatomic, readonly) CGFloat maximumPotentialExtendedDynamicRangeColorComponentValue;
@property(nonatomic, readonly) CGFloat maximumReferenceExtendedDynamicRangeColorComponentValue;

@property(nonatomic, readonly) NSTimeInterval minimumRefreshInterval;
@property(nonatomic, readonly) NSTimeInterval maximumRefreshInterval;
@property(nonatomic, readonly) NSInteger maximumFramesPerSecond;

@property(readonly) NSEdgeInsets safeAreaInsets;
@property(readonly) NSRect auxiliaryTopLeftArea;
@property(readonly) NSRect auxiliaryTopRightArea;
@property(nonatomic, readonly) NSTimeInterval displayUpdateGranularity;

// The link calls back at the screen's refresh rate, whether or not a window is on the screen.
- (CADisplayLink *) displayLinkWithTarget: (id) target selector: (SEL) selector API_AVAILABLE(macos(14.0));

- (BOOL) canRepresentDisplayGamut: (NSDisplayGamut) displayGamut;
- (NSRect) convertRectToBacking: (NSRect) rect;
- (NSRect) convertRectFromBacking: (NSRect) rect;
- (NSRect) backingAlignedRect: (NSRect) rect options: (NSAlignmentOptions) options;

@property(readonly) CGDirectDisplayID CGDirectDisplayID API_AVAILABLE(macos(14.0));
@property(readonly) CFTimeInterval lastDisplayUpdateTimestamp API_AVAILABLE(macos(15.0));

@end

@interface NSScreen (Darling)
@property(null_unspecified, nonatomic, copy) NSData *edid;

@property(nonatomic) CGDirectDisplayID cgDirectDisplayID;

// What the display this screen is made from reports (see -[NSDisplay screens]).
- (void) _setBackingScaleFactor: (CGFloat) scale;
- (void) _setOutputName: (null_unspecified NSString *) name;
@end

NS_ASSUME_NONNULL_END
