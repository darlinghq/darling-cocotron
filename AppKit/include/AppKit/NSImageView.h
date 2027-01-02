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

#import <AppKit/AppKitIvarLayout.h>
#import <AppKit/NSControl.h>
#import <AppKit/NSImageCell.h>

@class NSSymbolEffect, NSSymbolEffectOptions, NSSymbolContentTransition;
@class NSColor, NSFont, NSImageSymbolConfiguration;

// Legacy ObjC ABI (i386): instance size must stay 0x68, Apple's; these ivars
// sit at Apple's offsets. New state needs an extra ivars struct
// (AppKitIvarLayout.h), never a new ivar.
NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, NSImageDynamicRange) {
    NSImageDynamicRangeUnspecified = -1,
    NSImageDynamicRangeStandard = 0,
    NSImageDynamicRangeConstrainedHigh = 1,
    NSImageDynamicRangeHigh = 2,
} API_AVAILABLE(macos(14.0));

@interface NSImageView : NSControl {
    NS_LEGACY_IVAR_PAD(_NSImageViewReserved1, 4)
    id _target;
    SEL _action;
}

@property(nonatomic) BOOL allowsCutCopyPaste;
- (void) addSymbolEffect: (NSSymbolEffect *) effect API_AVAILABLE(macos(14.0));
- (void) addSymbolEffect: (NSSymbolEffect *) effect options: (NSSymbolEffectOptions *) options API_AVAILABLE(macos(14.0));
- (void) addSymbolEffect: (NSSymbolEffect *) effect options: (NSSymbolEffectOptions *) options
                 animated: (BOOL) animated API_AVAILABLE(macos(14.0));
- (void) removeAllSymbolEffects API_AVAILABLE(macos(14.0));
- (void) removeAllSymbolEffectsWithOptions: (NSSymbolEffectOptions *) options API_AVAILABLE(macos(14.0));
- (void) removeAllSymbolEffectsWithOptions: (NSSymbolEffectOptions *) options animated: (BOOL) animated API_AVAILABLE(macos(14.0));
- (void) removeSymbolEffectOfType: (NSSymbolEffect *) effect API_AVAILABLE(macos(14.0));
- (void) removeSymbolEffectOfType: (NSSymbolEffect *) effect options: (NSSymbolEffectOptions *) options API_AVAILABLE(macos(14.0));
- (void) removeSymbolEffectOfType: (NSSymbolEffect *) effect options: (NSSymbolEffectOptions *) options
                         animated: (BOOL) animated API_AVAILABLE(macos(14.0));
- (void) setSymbolImage: (NSImage *) image withContentTransition: (NSSymbolContentTransition *) transition API_AVAILABLE(macos(14.0));
- (void) setSymbolImage: (NSImage *) image withContentTransition: (NSSymbolContentTransition *) transition
                 options: (NSSymbolEffectOptions *) options API_AVAILABLE(macos(14.0));
@property(nonatomic) BOOL animates;
+ (null_unspecified NSImageView *) imageViewWithImage: (NSImage *) image;
- (null_unspecified instancetype) initWithImage: (null_unspecified NSImage *) image;
@property(nullable, nonatomic, retain) NSImage *image;
@property(nonatomic) NSImageAlignment imageAlignment;
@property(nonatomic) NSImageFrameStyle imageFrameStyle;
@property(nonatomic) NSImageScaling imageScaling;
@property(nonatomic, getter=isEditable) BOOL editable;
@property(nullable, copy) NSColor *contentTintColor API_AVAILABLE(macos(10.14));
@property(nullable, copy) NSImageSymbolConfiguration *symbolConfiguration API_AVAILABLE(macos(11.0));
// Kept, not applied when drawing.
@property NSInteger symbolScale;
@property(nullable, copy) NSFont *symbolFont;

// The preference is kept; images are drawn in the standard range.
@property NSImageDynamicRange preferredImageDynamicRange API_AVAILABLE(macos(14.0));
@property(readonly) NSImageDynamicRange imageDynamicRange API_AVAILABLE(macos(14.0));
@property(class) NSImageDynamicRange defaultPreferredImageDynamicRange API_AVAILABLE(macos(14.0));

@end

NS_ASSUME_NONNULL_END
