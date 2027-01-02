/*
 This file is part of Darling.

 Copyright (C) 2019 Lubos Dolezel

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

#import <AppKit/NSVisualEffectView.h>
#import <AppKit/NSColor.h>
#import <AppKit/NSGraphics.h>
#import <AppKit/NSGraphicsContext.h>
#import <AppKit/NSImage.h>
#import <objc/runtime.h>

static char groupNameKey;
static char cornerRadiusKey;

@implementation NSVisualEffectView

@synthesize blendingMode = _blendingMode;
@synthesize state = _state;
@synthesize maskImage = _maskImage;
@synthesize emphasized = _emphasized;

- (NSVisualEffectMaterial) material {
    return _material;
}

- (void) setMaterial: (NSVisualEffectMaterial) material {
    if (_material == material)
        return;
    _material = material;
    [self setNeedsDisplay: YES];
}

- (void) dealloc {
    [_maskImage release];
    [super dealloc];
}

// Private; semantics inferred from the selector name (store-only, no rendering effect). A new view and a view whose name
// was set to nil answer the empty string, as macOS 26.7.3 does, not nil.
- (void) _setGroupName: (NSString *) name {
    objc_setAssociatedObject(self, &groupNameKey, name, OBJC_ASSOCIATION_COPY_NONATOMIC);
}

- (NSString *) _groupName {
    NSString *name = objc_getAssociatedObject(self, &groupNameKey);

    return name != nil ? name : @"";
}

// GUESS: private; -_setCornerRadius: was inferred from runtime lookup, while the paired
// -_cornerRadius getter, CGFloat type, default 0.0, and clamping are unmeasured on macOS (store-only).
- (void) _setCornerRadius: (CGFloat) radius {
    objc_setAssociatedObject(self, &cornerRadiusKey, [NSNumber numberWithDouble: (double) radius], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

- (CGFloat) _cornerRadius {
    NSNumber *radius = objc_getAssociatedObject(self, &cornerRadiusKey);

    return radius != nil ? (CGFloat) [radius doubleValue] : 0.0;
}

- (instancetype) initWithFrame: (NSRect) frame {
    self = [super initWithFrame: frame];
    if (self) {
        _material = NSVisualEffectMaterialWindowBackground;
        _blendingMode = NSVisualEffectBlendingModeBehindWindow;
        _state = NSVisualEffectStateFollowsWindowActiveState;
    }
    return self;
}

- (void) setMaskImage: (NSImage *) image {
    [image retain];
    [_maskImage release];
    _maskImage = image;
    [self setNeedsDisplay: YES];
}

// Only an emphasized selection calls for contents that stand out from it (observed on macOS 10.14.4, 26.7.3 and 27.3 for
// every material, state and appearance; test: tests/appkit-layout-controls-api.m).
- (NSBackgroundStyle) interiorBackgroundStyle {
    return [self material] == NSVisualEffectMaterialSelection && [self isEmphasized] ? NSBackgroundStyleEmphasized
                                                                                     : NSBackgroundStyleNormal;
}

- (BOOL) isOpaque {
    return _maskImage == nil && [[self _fillColorForMaterial] alphaComponent] >= 1.0;
}

- (NSColor *) _fillColorForMaterial {
    switch (_material) {
    case NSVisualEffectMaterialContentBackground:
    case NSVisualEffectMaterialHeaderView:
        return [NSColor controlBackgroundColor];
    case NSVisualEffectMaterialUnderPageBackground:
        return [NSColor underPageBackgroundColor];
    case NSVisualEffectMaterialDark:
    case NSVisualEffectMaterialUltraDark:
    case NSVisualEffectMaterialHUDWindow:
    case NSVisualEffectMaterialFullScreenUI:
        // GUESS: opaque dark approximation for legacy/dark materials without vibrancy compositing.
        return [NSColor colorWithSRGBRed: 0.149f green: 0.149f blue: 0.149f alpha: 1.0f];
    default:
        return [NSColor windowBackgroundColor];
    }
}

// The material is a plain color. The mask image, stretched over the bounds, cuts it out, but not the subviews.
- (void) drawRect: (NSRect) rect {
    NSColor *fill = [self _fillColorForMaterial];
    [fill setFill];
    if (_maskImage == nil) {
        if ([fill alphaComponent] < 1.0)
            NSRectFillUsingOperation(rect, NSCompositingOperationSourceOver);
        else
            NSRectFill(rect);
        return;
    }

    CGContextRef context = [[NSGraphicsContext currentContext] graphicsPort];
    CGContextBeginTransparencyLayer(context, NULL);
    [_maskImage drawInRect: [self bounds]];
    NSRectFillUsingOperation([self bounds], NSCompositingOperationSourceIn);
    CGContextEndTransparencyLayer(context);
}

@end

#import <AppKit/NSCalledStandins-Private.h>

// Observed on macOS 26.1: 2 for an NSVisualEffectView with the sidebar material or within-window blending,
// 1 for plain views, labels and window content views. Other effect views were not probed (GUESS: 1).
NSInteger NSViewGetEffectiveVibrantBlendingStyle(NSView *view) {
    if ([view isKindOfClass: [NSVisualEffectView class]]) {
        NSVisualEffectView *v = (NSVisualEffectView *)view;
        if (v.material == NSVisualEffectMaterialSidebar || v.blendingMode == NSVisualEffectBlendingModeWithinWindow)
            return 2;
    }
    return 1;
}

// Private, App Store links it. Its contents are not to be blended with what is behind the window,
// which never happens here.
@interface NSBehindWindowVibrancyKillingView : NSView
@end

@implementation NSBehindWindowVibrancyKillingView
@end
