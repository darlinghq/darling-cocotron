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

#import <AppKit/NSCell.h>
#import <AppKit/AppKitIvarLayout.h>
#import <AppKit/NSControl.h>
#import <AppKit/NSText.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSUInteger, NSSegmentSwitchTracking) {
    NSSegmentSwitchTrackingSelectOne,
    NSSegmentSwitchTrackingSelectAny,
    NSSegmentSwitchTrackingMomentary,
    NSSegmentSwitchTrackingMomentaryAccelerator // macOS 10.10.3
};

typedef NS_ENUM(NSInteger, NSSegmentStyle) {
    NSSegmentStyleAutomatic = 0,
    NSSegmentStyleRounded = 1,
    NSSegmentStyleTexturedRounded = 2,
    NSSegmentStyleRoundRect = 3,
    NSSegmentStyleTexturedSquare = 4,
    NSSegmentStyleCapsule = 5,
    NSSegmentStyleSmallSquare = 6,
};

typedef NS_ENUM(NSInteger, NSSegmentDistribution) {
    NSSegmentDistributionFit = 0,
    NSSegmentDistributionFill,
    NSSegmentDistributionFillEqually,
    NSSegmentDistributionFillProportionally,
};

@class NSUserInterfaceCompressionOptions;

// Legacy ObjC ABI (i386): instance size must stay 0x6c, Apple's; an
// application's subclass is laid out right after it. New state goes to a
// side structure, never to a larger ivar block.
@interface NSSegmentedControl : NSControl {
    NS_LEGACY_IVAR_PAD(_NSSegmentedControlReserved1, 16)
}

@property(nonatomic) NSInteger segmentCount;
@property(nonatomic) NSSegmentStyle segmentStyle;
@property(nonatomic) NSSegmentSwitchTracking trackingMode;
@property(readonly) NSInteger indexOfSelectedItem;
@property(readonly) double doubleValueForSelectedSegment;
@property(nullable, readonly, copy) NSUserInterfaceCompressionOptions *activeCompressionOptions API_AVAILABLE(macos(10.13));
- (void) compressWithPrioritizedCompressionOptions: (NSArray<NSUserInterfaceCompressionOptions *> *) options
    API_AVAILABLE(macos(10.13));
- (NSSize) minimumSizeWithPrioritizedCompressionOptions: (NSArray<NSUserInterfaceCompressionOptions *> *) options
    API_AVAILABLE(macos(10.13));
@property(nonatomic) NSSegmentDistribution segmentDistribution API_AVAILABLE(macos(10.13));
@property(nonatomic) NSControlBorderShape borderShape API_AVAILABLE(macos(26.0));
@property(getter=isSpringLoaded) BOOL springLoaded API_AVAILABLE(macos(10.10.3));
@property(nullable, copy) NSColor *selectedSegmentBezelColor API_AVAILABLE(macos(10.12.2));

+ (instancetype) segmentedControlWithLabels: (NSArray<NSString *> *) labels
                               trackingMode: (NSSegmentSwitchTracking) trackingMode
                                     target: (nullable id) target
                                     action: (nullable SEL) action API_AVAILABLE(macos(10.12));
+ (instancetype) segmentedControlWithImages: (NSArray<NSImage *> *) images
                               trackingMode: (NSSegmentSwitchTracking) trackingMode
                                     target: (nullable id) target
                                     action: (nullable SEL) action API_AVAILABLE(macos(10.12));

- (NSInteger) tagForSegment: (NSInteger) segment;
- (nullable NSImage *) imageForSegment: (NSInteger) segment;
- (NSTextAlignment) alignmentForSegment: (NSInteger) segment API_AVAILABLE(macos(10.13));
- (BOOL) isEnabledForSegment: (NSInteger) segment;
- (nullable NSString *) labelForSegment: (NSInteger) segment;
- (nullable NSMenu *) menuForSegment: (NSInteger) segment;
- (BOOL) showsMenuIndicatorForSegment: (NSInteger) segment API_AVAILABLE(macos(10.13));
- (nullable NSString *) toolTipForSegment: (NSInteger) segment;
- (CGFloat) widthForSegment: (NSInteger) segment;
- (NSImageScaling) imageScalingForSegment: (NSInteger) segment;

@property(nonatomic) NSInteger selectedSegment;
- (BOOL) isSelectedForSegment: (NSInteger) segment;


- (void) setTag: (NSInteger) tag forSegment: (NSInteger) segment;
- (void) setImage: (nullable NSImage *) image forSegment: (NSInteger) segment;
- (void) setEnabled: (BOOL) enabled forSegment: (NSInteger) segment;
- (void) setLabel: (NSString *) label forSegment: (NSInteger) segment;
- (void) setMenu: (nullable NSMenu *) menu forSegment: (NSInteger) segment;
- (void) setShowsMenuIndicator: (BOOL) showsMenuIndicator forSegment: (NSInteger) segment API_AVAILABLE(macos(10.13));
- (void) setToolTip: (nullable NSString *) string forSegment: (NSInteger) segment;
- (void) setWidth: (CGFloat) width forSegment: (NSInteger) segment;
- (void) setImageScaling: (NSImageScaling) value
              forSegment: (NSInteger) segment;

- (void) setAlignment: (NSTextAlignment) alignment forSegment: (NSInteger) segment API_AVAILABLE(macos(10.13));
- (BOOL) selectSegmentWithTag: (NSInteger) tag;
- (void) setSelected: (BOOL) flag forSegment: (NSInteger) segment;

@end

NS_ASSUME_NONNULL_END
