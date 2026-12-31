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

#import <AppKit/AppKitIvarLayout.h>
#import <AppKit/NSActionCell.h>
#import <AppKit/NSImageCell.h>

@class NSSound;

NS_ASSUME_NONNULL_BEGIN

enum {
    NSNoCellMask = 0x00,
    NSContentsCellMask = 0x01,
    NSPushInCellMask = 0x02,
    NSChangeGrayCellMask = 0x04,
    NSChangeBackgroundCellMask = 0x08,
};

typedef NS_ENUM(NSUInteger, NSButtonType) {
    NSButtonTypeMomentaryLight = 0,
    NSButtonTypePushOnPushOff = 1,
    NSButtonTypeToggle = 2,
    NSButtonTypeSwitch = 3,
    NSButtonTypeRadio = 4,
    NSButtonTypeMomentaryChange = 5,
    NSButtonTypeOnOff = 6,
    NSButtonTypeMomentaryPushIn = 7,
    NSButtonTypeAccelerator API_AVAILABLE(macos(10.10.3)) = 8,
    NSButtonTypeMultiLevelAccelerator API_AVAILABLE(macos(10.10.3)) = 9,
};

// Names used before the modern spellings; plain constants, so Swift does not see them.
enum {
    NSMomentaryLightButton = NSButtonTypeMomentaryLight,
    NSPushOnPushOffButton = NSButtonTypePushOnPushOff,
    NSToggleButton = NSButtonTypeToggle,
    NSSwitchButton = NSButtonTypeSwitch,
    NSRadioButton = NSButtonTypeRadio,
    NSMomentaryChangeButton = NSButtonTypeMomentaryChange,
    NSOnOffButton = NSButtonTypeOnOff,
    NSMomentaryPushInButton = NSButtonTypeMomentaryPushIn,
    NSMomentaryPushButton = 0,
    NSMomentaryLight = 7,
};

// Values, names and availability of the macOS 26.2 SDK. The modern names come first; the older spellings follow as aliases of the
// same values (the SDK deprecates them in favour of the modern ones; ThickSquare and ThickerSquare are not in the SDK enum and
// stay plain constants below).
typedef NS_ENUM(NSUInteger, NSBezelStyle) {
    NSBezelStyleAutomatic API_AVAILABLE(macos(14.0)) = 0,
    NSBezelStylePush = 1,
    NSBezelStyleFlexiblePush = 2,
    NSBezelStyleDisclosure = 5,
    NSBezelStyleCircular = 7,
    NSBezelStyleHelpButton = 9,
    NSBezelStyleSmallSquare = 10,
    NSBezelStyleToolbar = 11,
    NSBezelStyleAccessoryBarAction = 12,
    NSBezelStyleAccessoryBar = 13,
    NSBezelStylePushDisclosure = 14,
    NSBezelStyleBadge API_AVAILABLE(macos(10.7)) = 15,
    NSBezelStyleGlass API_AVAILABLE(macos(26.0)) = 16,
    NSBezelStyleShadowlessSquare = 6,
    NSBezelStyleTexturedSquare = 8,
    NSBezelStyleRounded = NSBezelStylePush,
    NSBezelStyleRegularSquare = NSBezelStyleFlexiblePush,
    NSBezelStyleTexturedRounded = NSBezelStyleToolbar,
    NSBezelStyleRoundRect = NSBezelStyleAccessoryBarAction,
    NSBezelStyleRecessed = NSBezelStyleAccessoryBar,
    NSBezelStyleRoundedDisclosure = NSBezelStylePushDisclosure,
    NSBezelStyleInline = NSBezelStyleBadge,
};

// Names used before the modern spellings; plain constants, so Swift does not see them.
enum {
    NSRoundedBezelStyle = NSBezelStyleRounded,
    NSRegularSquareBezelStyle = NSBezelStyleRegularSquare,
    NSDisclosureBezelStyle = NSBezelStyleDisclosure,
    NSShadowlessSquareBezelStyle = NSBezelStyleShadowlessSquare,
    NSCircularBezelStyle = NSBezelStyleCircular,
    NSTexturedSquareBezelStyle = NSBezelStyleTexturedSquare,
    NSHelpButtonBezelStyle = NSBezelStyleHelpButton,
    NSSmallSquareBezelStyle = NSBezelStyleSmallSquare,
    NSTexturedRoundedBezelStyle = NSBezelStyleTexturedRounded,
    NSRoundRectBezelStyle = NSBezelStyleRoundRect,
    NSRecessedBezelStyle = NSBezelStyleRecessed,
    NSRoundedDisclosureBezelStyle = NSBezelStyleRoundedDisclosure,
    NSInlineBezelStyle = NSBezelStyleInline,
    NSThickSquareBezelStyle = 3,
    NSThickerSquareBezelStyle = 4,
};

typedef NS_ENUM(NSUInteger, NSGradientType) {
    NSGradientNone = 0,
    NSGradientConcaveWeak = 1,
    NSGradientConcaveStrong = 2,
    NSGradientConvexWeak = 3,
    NSGradientConvexStrong = 4,
};

// Legacy ObjC ABI (i386): instance size must stay 0x44, Apple's; the ivars
// before the extras sit at Apple's offsets. Add new state to the extra
// struct, never as an ivar.
@interface NSButtonCell : NSActionCell {
    NSString *_alternateTitle;
    NSSound *_sound;
    NSString *_keyEquivalent;
    NS_LEGACY_IVAR_PAD(_NSButtonCellReserved1, 12)
    NSImage *_normalImage;
    NS_EXTRA_IVARS_BEGIN(NSButtonCell)
        id _altContents;
        NSUInteger _bcFlags2;
        NSImage *_alternateImage;
        int _imagePosition;
        unsigned _highlightsBy : 4;
        unsigned _showsStateBy : 4;
        NSBezelStyle _bezelStyle;
        BOOL _isTransparent;
        BOOL _imageDimsWhenDisabled;
        unsigned _keyEquivalentModifierMask;
        BOOL _showsBorderOnlyWhileMouseInside;
        BOOL _imageHugsTitle;
        NSGradientType _gradientType;
        NSImageScaling _imageScaling;
        NSFont *_keyEquivalentFont;
        NSColor *_backgroundColor;
        NSInteger _maxAcceleratorLevel; // 0 if it was not set
        BOOL _isMultiLevelAcceleratorType;
        float _periodicDelay, _periodicInterval;
        NSImage *_alternateImageOrKeyEquivalentFont;
        NSUInteger _bcFlags;
        BOOL _mouseInside;
        BOOL _isRadioType;
        BOOL _borderedAttribute; // NSCellIsBordered, see -cellAttribute:
    NS_EXTRA_IVARS_END(NSButtonCell)
}

- (BOOL) isTransparent;
- (NSString *) keyEquivalent;
- (NSCellImagePosition) imagePosition;
- (NSString *) title;
- (NSString *) alternateTitle;
- (nullable NSImage *) alternateImage;
- (NSAttributedString *) attributedTitle;
- (NSAttributedString *) attributedAlternateTitle;
- (int) highlightsBy;
- (int) showsStateBy;
- (BOOL) imageDimsWhenDisabled;
- (unsigned) keyEquivalentModifierMask;
- (NSBezelStyle) bezelStyle;
- (BOOL) showsBorderOnlyWhileMouseInside;
- (BOOL) imageHugsTitle;
- (nullable NSSound *) sound;
- (NSGradientType) gradientType;
- (NSImageScaling) imageScaling;
- (BOOL) isOpaque;
- (nullable NSFont *) keyEquivalentFont;
- (nullable NSColor *) backgroundColor;
- (NSString *) alternateMnemonic;
@property NSUInteger alternateMnemonicLocation;
- (void) setAlternateTitleWithMnemonic: (NSString *) title;
- (void) getPeriodicDelay: (nullable float *) delay interval: (nullable float *) interval;

- (void) setTransparent: (BOOL) flag;
- (void) setKeyEquivalent: (NSString *) keyEquivalent;
- (void) setImagePosition: (NSCellImagePosition) position;
- (void) setTitle: (nullable NSString *) title;
- (void) setAlternateTitle: (NSString *) title;
- (void) setAlternateImage: (nullable NSImage *) image;
- (void) setAttributedTitle: (NSAttributedString *) title;
- (void) setAttributedAlternateTitle: (NSAttributedString *) title;
- (void) setHighlightsBy: (int) type;
- (void) setShowsStateBy: (int) type;
- (void) setImageDimsWhenDisabled: (BOOL) flag;
- (void) setKeyEquivalentModifierMask: (unsigned) mask;
- (void) setBezelStyle: (NSBezelStyle) bezelStyle;
- (void) setButtonType: (NSButtonType) buttonType;
- (void) setShowsBorderOnlyWhileMouseInside: (BOOL) show;
- (void) setImageHugsTitle: (BOOL) hugs;
- (void) setSound: (nullable NSSound *) sound;
- (void) setGradientType: (NSGradientType) value;
- (void) setBackgroundColor: (nullable NSColor *) value;
- (void) setImageScaling: (NSImageScaling) value;
- (void) setKeyEquivalentFont: (nullable NSFont *) value;
- (void) setKeyEquivalentFont: (NSString *) value size: (CGFloat) size;
- (void) setPeriodicDelay: (float) delay interval: (float) interval;

- (void) performClick: (nullable id) sender;

- (void) drawBezelWithFrame: (NSRect) rect inView: (NSView *) view;
- (void) drawImage: (NSImage *) image
         withFrame: (NSRect) rect
            inView: (NSView *) view;
- (NSRect) drawTitle: (NSAttributedString *) title
           withFrame: (NSRect) rect
              inView: (NSView *) view;

- (void) mouseEntered: (NSEvent *) event;
- (void) mouseExited: (NSEvent *) event;

@end

NS_ASSUME_NONNULL_END
