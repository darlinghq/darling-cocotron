/* Copyright (c) 2006-2007 Christopher J. W. Lloyd
                 2009 Markus Hitter <mah@jump-ing.de>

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

#import "NSViewLayoutInternal.h"
#import <AppKit/NSFont.h>
#import <AppKit/NSImage.h>
#import <AppKit/NSImageCell.h>
#import <AppKit/NSImageView.h>
#import <AppKit/NSRaise.h>
#import <objc/runtime.h>

@interface NSImage (SymbolImage)
- (BOOL) _isSymbolImage;
@end

@implementation NSImageView

// Symbol effects are not animated: what is left of one when its animation is over is shown at once. That is the symbol gone
// for NSSymbolDisappearEffect and NSSymbolDrawOffEffect, and the symbol there for all others. Images that are not symbols are
// drawn as always.
//
// QUIRK: only another effect or removing all effects brings the symbol back. Removing the effect by its type, or setting another
// image, even with a content transition, does not. Not documented. Evidence: black-box observation on macOS 27.3 (tier 2).
// Test: tests/appkit-symbol-effects.m.
static char symbolImageHiddenKey;

- (BOOL) _isSymbolImageHidden {
    return objc_getAssociatedObject(self, &symbolImageHiddenKey) != nil && [[self image] _isSymbolImage];
}

- (void) _setSymbolImageHidden: (BOOL) hidden {
    objc_setAssociatedObject(self, &symbolImageHiddenKey, hidden ? self : nil, OBJC_ASSOCIATION_ASSIGN);
    [self setNeedsDisplay: YES];
}

- (void) _symbolEffectDone: (id) effect {
    // By name: an application that has an effect to add has loaded the Symbols framework, which AppKit does not link.
    [self _setSymbolImageHidden: [effect isKindOfClass: NSClassFromString(@"NSSymbolDisappearEffect")] ||
                                 [effect isKindOfClass: NSClassFromString(@"NSSymbolDrawOffEffect")]];
}

- (void) addSymbolEffect: (NSSymbolEffect *) effect {
    [self _symbolEffectDone: effect];
}

- (void) addSymbolEffect: (NSSymbolEffect *) effect options: (NSSymbolEffectOptions *) options {
    [self _symbolEffectDone: effect];
}

- (void) addSymbolEffect: (NSSymbolEffect *) effect options: (NSSymbolEffectOptions *) options animated: (BOOL) animated {
    [self _symbolEffectDone: effect];
}

- (void) removeAllSymbolEffects {
    [self _setSymbolImageHidden: NO];
}

- (void) removeAllSymbolEffectsWithOptions: (NSSymbolEffectOptions *) options {
    [self _setSymbolImageHidden: NO];
}

- (void) removeAllSymbolEffectsWithOptions: (NSSymbolEffectOptions *) options animated: (BOOL) animated {
    [self _setSymbolImageHidden: NO];
}

- (void) removeSymbolEffectOfType: (NSSymbolEffect *) effect {
}

- (void) removeSymbolEffectOfType: (NSSymbolEffect *) effect options: (NSSymbolEffectOptions *) options {
}

- (void) removeSymbolEffectOfType: (NSSymbolEffect *) effect options: (NSSymbolEffectOptions *) options animated: (BOOL) animated {
}

- (void) setSymbolImage: (NSImage *) image withContentTransition: (NSSymbolContentTransition *) transition {
    [self setImage: image];
}

- (void) setSymbolImage: (NSImage *) image withContentTransition: (NSSymbolContentTransition *) transition
                 options: (NSSymbolEffectOptions *) options {
    [self setImage: image];
}

// An image view hugs like a plain view (observed on macOS 10.14.4 and 26.7.3).
- (NSLayoutPriority) _defaultContentHuggingPriorityForOrientation: (NSLayoutConstraintOrientation) orientation {
    return NSLayoutPriorityDefaultLow;
}


+ (Class) cellClass {
    Class registered = [self _registeredCellClassUpTo: [NSImageView class]];
    return registered != Nil ? registered : [NSImageCell class];
}

- initWithCoder: (NSCoder *) coder {
    self = [super initWithCoder: coder];

    if (![coder allowsKeyedCoding]) {
        // A single byte follows the control; its meaning is unknown (no accessor of the
        // view changes with it).
        char unknown;
        [coder decodeValuesOfObjCTypes: "c", &unknown];
    }
    return self;
}

- (instancetype) initWithImage: (NSImage *) image {
    if ((self = [super initWithFrame: NSMakeRect(0, 0, 0, 0)]) != nil)
        [self setImage: image];
    return self;
}

+ (NSImageView *) imageViewWithImage: (NSImage *) image {
    return [[[self alloc] initWithImage: image] autorelease];
}

- target {
    return _target;
}

- (SEL) action {
    return _action;
}

- (void) setTarget: target {
    _target = target;
}

- (void) setAction: (SEL) action {
    _action = action;
}

- (BOOL) allowsCutCopyPaste {
    // Because cut, copy, paste isn't implemented yet ...
    return NO;
}

- (BOOL) animates {
    // Because animation isn't implemented yet ...
    return NO;
}

- (NSImage *) image {
    return [_cell image];
}

- (NSImageAlignment) imageAlignment {
    return [_cell imageAlignment];
}

- (NSImageFrameStyle) imageFrameStyle {
    return [_cell imageFrameStyle];
}

// The intrinsic size is the size of the image (zero without one), so a view that pins the image view to
// its edges is not asked for the "no preference" size of a plain cell. QUIRK: with an image frame style
// other than NSImageFrameNone the view has no intrinsic size at all (NSViewNoIntrinsicMetric in both
// dimensions). Not documented. Evidence: black-box observation on macOS 10.14.4 and 26.7.3 (tier 2),
// identical on both; probe vd-upstream mac-probes/ua7-imageview-size.m.
// Test: tests/appkit-image-view-intrinsic-size.m (test_quirk_image_view_frame_style_has_no_intrinsic_size)
- (NSSize) intrinsicContentSize {
    if ([self imageFrameStyle] != NSImageFrameNone)
        return NSMakeSize(NSViewNoIntrinsicMetric, NSViewNoIntrinsicMetric);

    NSImage *image = [self image];

    return image != nil ? [image size] : NSZeroSize;
}

- (NSImageScaling) imageScaling {
    return [_cell imageScaling];
}

- (BOOL) refusesFirstResponder {
    // we don't have an NSCell
    return YES;
}

- (BOOL) isEditable {
    return [_cell isEditable];
}

// An image view that is not editable and sends no action takes no part in a click: it goes to the next
// responder, so that an image inside a custom button or a cell is a click on the button or the cell. Not
// documented. Evidence: GoPro Player's close button is a view whose only content is an image view, and
// handles -mouseDown: and -mouseUp: itself; it works on macOS (inferred from the application, not measured
// on a Mac). Test: tests/appkit-image-view-forwards-mouse.m
- (void) mouseDown: (NSEvent *) event {
    if ([self isEditable] || [self action] != NULL)
        [super mouseDown: event];
    else
        [[self nextResponder] mouseDown: event];
}

- (void) setAllowsCutCopyPaste: (BOOL) allow {
    if (allow != NO)
        NSUnimplementedMethod();
}

- (void) setAnimates: (BOOL) flag {
    if (flag != NO)
        ; // NSUnimplementedMethod(); ignore until implemented
}

- (void) setEditable: (BOOL) flag {
    [_cell setEditable: flag];
}

- (void) setImage: (NSImage *) image {
    [_cell setImage: image];
    [self invalidateIntrinsicContentSize];
    [self setNeedsDisplay: YES];
}

- (void) setValuePath: (NSString *) path {
    NSImage *image =
            [[[NSImage alloc] initWithContentsOfFile: path] autorelease];
    [_cell setImage: image];
    [self invalidateIntrinsicContentSize];
    [self setNeedsDisplay: YES];
}

- (void) setValueURL: (NSURL *) url {
    NSImage *image = [[[NSImage alloc] initWithContentsOfURL: url] autorelease];
    [_cell setImage: image];
    [self invalidateIntrinsicContentSize];
    [self setNeedsDisplay: YES];
}

- (void) setImageAlignment: (NSImageAlignment) alignment {
    [_cell setImageAlignment: alignment];
    [self setNeedsDisplay: YES];
}

- (void) setImageFrameStyle: (NSImageFrameStyle) frameStyle {
    [_cell setImageFrameStyle: frameStyle];
    [self invalidateIntrinsicContentSize];
    [self setNeedsDisplay: YES];
}

- (void) setImageScaling: (NSImageScaling) scaling {
    [_cell setImageScaling: scaling];
    [self setNeedsDisplay: YES];
}

static char imageViewContentTintColorKey;
static char imageViewSymbolConfigurationKey;

// Stored only: symbol images are not drawn with a configuration here.
- (NSImageSymbolConfiguration *) symbolConfiguration {
    return objc_getAssociatedObject(self, &imageViewSymbolConfigurationKey);
}

- (void) setSymbolConfiguration: (NSImageSymbolConfiguration *) configuration {
    objc_setAssociatedObject(self, &imageViewSymbolConfigurationKey, configuration, OBJC_ASSOCIATION_COPY);
    [self setNeedsDisplay: YES];
}

- (NSColor *) contentTintColor {
    return objc_getAssociatedObject(self, &imageViewContentTintColorKey);
}

- (void) setContentTintColor: (NSColor *) color {
    objc_setAssociatedObject(self, &imageViewContentTintColorKey, color,
                             OBJC_ASSOCIATION_COPY);
    [self setNeedsDisplay: YES];
}

static char imageViewSymbolScaleKey;
static char imageViewSymbolFontKey;

// Kept and redrawn on change, not applied when drawing. Defaults observed on macOS 26.7.3: the scale reads -1 until set, and
// the font reads the 13 point system font until one is set (setting nil restores it).
- (NSInteger) symbolScale {
    NSNumber *scale = objc_getAssociatedObject(self, &imageViewSymbolScaleKey);

    return scale != nil ? [scale integerValue] : -1;
}

- (void) setSymbolScale: (NSInteger) scale {
    objc_setAssociatedObject(self, &imageViewSymbolScaleKey, [NSNumber numberWithInteger: scale],
                             OBJC_ASSOCIATION_RETAIN);
    [self setNeedsDisplay: YES];
}

- (NSFont *) symbolFont {
    NSFont *font = objc_getAssociatedObject(self, &imageViewSymbolFontKey);

    return font != nil ? font : [NSFont systemFontOfSize: 13];
}

- (void) setSymbolFont: (NSFont *) font {
    objc_setAssociatedObject(self, &imageViewSymbolFontKey, font, OBJC_ASSOCIATION_COPY);
    [self setNeedsDisplay: YES];
}

static char imageViewDynamicRangeKey;
static NSImageDynamicRange defaultImageDynamicRange = NSImageDynamicRangeConstrainedHigh;

// Defaults observed on macOS 26.7.3: new views prefer the constrained high range, and the preference is not archived.
+ (NSImageDynamicRange) defaultPreferredImageDynamicRange {
    return defaultImageDynamicRange;
}

+ (void) setDefaultPreferredImageDynamicRange: (NSImageDynamicRange) range {
    defaultImageDynamicRange = range;
}

- (NSImageDynamicRange) preferredImageDynamicRange {
    NSNumber *range = objc_getAssociatedObject(self, &imageViewDynamicRangeKey);

    return range != nil ? [range integerValue] : defaultImageDynamicRange;
}

- (void) setPreferredImageDynamicRange: (NSImageDynamicRange) range {
    objc_setAssociatedObject(self, &imageViewDynamicRangeKey, [NSNumber numberWithInteger: range],
                             OBJC_ASSOCIATION_RETAIN);
}

// Only the standard range is drawn here
- (NSImageDynamicRange) imageDynamicRange {
    return NSImageDynamicRangeStandard;
}

@end
