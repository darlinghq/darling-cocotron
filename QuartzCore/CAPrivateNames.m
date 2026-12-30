/*
 This file is part of Darling.

 Darling is free software: you can redistribute it and/or modify
 it under the terms of the GNU General Public License as published by
 the Free Software Foundation, either version 3 of the License, or
 (at your option) any later version.

 Darling is distributed in the hope that it will be useful,
 but WITHOUT ANY WARRANTY; without even the implied warranty of
 MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 GNU General Public License for more details.

 You should have received a copy of the GNU General Public License
 along with Darling.  If not, see <http://www.gnu.org/licenses/>.
*/

#import <Foundation/Foundation.h>
#import <QuartzCore/CALayer.h>

// Private QuartzCore names that stock applications import at launch (Freeform, Photos, Podcasts, Journal, Mail,
// FindMy). Each is an NSString constant with the value a real Mac printed (macOS 26.1, probe 12 section 1,
// darling_probe12.txt lines 3-18). The values are not derived from the names: kCASnapshotMode is "mode",
// kCASnapshotIgnoreRootAccessibilityFilters is "ignoreAccessibility", kCAPackageTypeArchive is
// "com.apple.coreanimation-archive". Nothing in Cocotron reads them.

NSString *const kCAAnimationAbsolute = @"absolute";
NSString *const kCASnapshotBottomLeftOrigin = @"bottomLeftOrigin";
NSString *const kCASnapshotContextId = @"contextId";
NSString *const kCASnapshotDestination = @"destination";
NSString *const kCASnapshotDisplayName = @"displayName";
NSString *const kCASnapshotIgnoreRootAccessibilityFilters = @"ignoreAccessibility";
NSString *const kCASnapshotLayerId = @"layerId";
NSString *const kCASnapshotMode = @"mode";
NSString *const kCASnapshotModeLayer = @"modeLayer";
NSString *const kCASnapshotReuseBackdropContents = @"reuseBackdrops";
NSString *const kCASnapshotTransform = @"transform";
NSString *const kCAPackageTypeArchive = @"com.apple.coreanimation-archive";
NSString *const kCAContentsFormatRGBA8ColorRGBA8LinearGlyphMask = @"RGBA8ColorRGBA8Mask";

// Private layer class (Podcasts). It exists on the real Mac (probe 12, darling_probe12.txt line 21). GUESS, not in
// the public documentation and not observed: the superclass is CALayer (type) and the class has no interface of
// its own (meaning: it behaves as a plain layer).
@interface CAPortalLayer : CALayer
@end

@implementation CAPortalLayer
@end

// Private remote effect classes: empty placeholders, unimplemented selectors fail loud via the ObjC runtime.
// The superclasses are the ones the runtime reports on macOS 26.7.3 and 27.3.
@interface CARemoteEffect : NSObject
@end

@implementation CARemoteEffect
@end

@interface CARemoteExternalEffect : CARemoteEffect
@end

@implementation CARemoteExternalEffect
@end

// Private function (SwiftUI built from OpenSwiftUI imports it), not in the public documentation. The signature is the one
// OpenSwiftUI's own source declares for it (a CALayer in, a CALayer or NULL out); observed on macOS 26.7.3 (black box,
// tier 2): the result is the layer's superlayer, nil for a layer without one.
// Test: tests/quartzcore-private-layer-superlayer-completion-item.m
__attribute__((visibility("default"))) CALayer *CALayerGetSuperlayer(CALayer *layer) {
    return [layer superlayer];
}

// Private function (SwiftUICore imports it, called at launch), not in the public documentation and not declared by any
// SDK header; the macOS QuartzCore tbd exports it next to CALayerGetSuperlayer, CALayerGetContext and CALayerGetRenderId.
// The signature follows CALayerGetSuperlayer (a CALayer in; INFERRED). Observed on macOS 26.1 (probe X27): the result is the
// layer's delegate, as -[CALayer delegate] returns it (autoreleased at most, no reference kept once the pool is drained; same on macOS 26.7.3), nil for a layer without one and nil for NULL.
// Test: tests/quartzcore-private-layer-delegate.m
__attribute__((visibility("default"))) id CALayerGetDelegate(CALayer *layer) {
    return [layer delegate];
}

// Private, imported by Journal: the sizes of the four corners. Observed on macOS 26.7.3: only equal numbers count as
// equal, without a tolerance, and NaN never does. Test: tests/quartzcore-corner-radii-equal.m
typedef struct {
    CGSize corners[4];
} CACornerRadii;

__attribute__((visibility("default"))) BOOL CACornerRadiiEqualToRadii(CACornerRadii a, CACornerRadii b) {
    for (int i = 0; i < 4; i++) {
        if (!CGSizeEqualToSize(a.corners[i], b.corners[i]))
            return NO;
    }
    return YES;
}
