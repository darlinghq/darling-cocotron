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

// Private function (SwiftUI built from OpenSwiftUI imports it). Not in the public documentation and not observed;
// GUESS (rung 6): the signature is the one OpenSwiftUI's own source declares for it (a CALayer in, a CALayer or NULL out), and
// the meaning is what the name says, the public -[CALayer superlayer]. NULL gives NULL.
// Test: tests/quartzcore-private-layer-superlayer-completion-item.m
__attribute__((visibility("default"))) CALayer *CALayerGetSuperlayer(CALayer *layer) {
    return [layer superlayer];
}

// Private class (SwiftUI built from OpenSwiftUI imports it). Not in the public documentation and not observed. GUESS
// (rung 6):
// OpenSwiftUI's own source calls +completionItem inside an animation block, keeps the item and sends -invalidate when
// the animation ends, so the item is a handle on the current transaction's completion that is released by -invalidate.
// Cocotron's CATransaction does not track animations (a completion block runs once the commit returns, see
// CATransaction.m), so there is no completion to hold open: +completionItem returns a handle that has no effect on
// the transaction, and -invalidate does nothing, however often it is sent.
// Test: tests/quartzcore-private-layer-superlayer-completion-item.m
__attribute__((visibility("default")))
@interface CATransactionCompletionItem : NSObject
+ (CATransactionCompletionItem *) completionItem;
- (void) invalidate;
@end

@implementation CATransactionCompletionItem

+ (CATransactionCompletionItem *) completionItem {
    return [[[self alloc] init] autorelease];
}

- (void) invalidate {
}

@end
