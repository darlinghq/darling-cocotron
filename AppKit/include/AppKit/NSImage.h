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
#import <AppKit/NSBitmapImageRep.h>
#import <AppKit/NSFontDescriptor.h>
#import <AppKit/NSGraphics.h>
#import <AppKit/NSPasteboard.h>

@class NSImageRep;
@class NSLocale;
@class NSImageSymbolConfiguration;
@class NSGraphicsContext;

@class NSColor;

NS_ASSUME_NONNULL_BEGIN

typedef NSString *NSImageHintKey NS_TYPED_ENUM NS_SWIFT_NAME(NSImageRep.HintKey);

typedef NS_ENUM(NSUInteger, NSImageCacheMode) {
    NSImageCacheDefault,
    NSImageCacheAlways,
    NSImageCacheBySize,
    NSImageCacheNever,
};

typedef NS_ENUM(NSInteger, NSImageResizingMode) {
    NSImageResizingModeStretch = 0,
    NSImageResizingModeTile = 1,
};

typedef NS_ENUM(NSUInteger, NSImageLoadStatus) {
    NSImageLoadStatusCompleted,
    NSImageLoadStatusCancelled,
    NSImageLoadStatusInvalidData,
    NSImageLoadStatusUnexpectedEOF,
    NSImageLoadStatusReadError,
};

struct OpaqueIconRef;

// Legacy ObjC ABI (i386): instance size must stay 0x1c, Apple's; the ivars
// before the extras sit at Apple's offsets. Add new state to the extra
// struct, never as an ivar.
@interface NSImage : NSObject <NSCopying, NSSecureCoding, NSPasteboardWriting, NSPasteboardReading> {
    NSString *_name;
    NSSize _size;
    NS_LEGACY_IVAR_PAD(_NSImageReserved1, 8)
    NS_EXTRA_IVARS_BEGIN(NSImage)
        NSUInteger _flags;
        NSRect _alignmentRect;
        BOOL _hasCustomAlignmentRect;
        NSEdgeInsets _capInsets;
        NSImageResizingMode _resizingMode;
        NSColor *_backgroundColor;
        NSMutableArray *_representations;
        id _delegate;
        BOOL _isFlipped;
        BOOL _isTemplate;
        BOOL _scalesWhenResized;
        BOOL _matchesOnMultipleResolution;
        BOOL _usesEPSOnResolutionMismatch;
        BOOL _matchesOnlyOnBestFittingAxis;
        // lockFocusFlipped: holds the flippedness until the matching unlockFocus
        BOOL _lockedFlippedActive;
        BOOL _lockedFlippedPrevious;
        BOOL _prefersColorMatch;
        BOOL _isCachedSeparately;
        BOOL _cacheDepthMatchesImageDepth;
        BOOL _isDataRetained;
        BOOL _cacheIsValid;
        NSImageCacheMode _cacheMode;
        NSString *_accessibilityDescription;
        NSImageSymbolConfiguration *_symbolConfiguration;
        NSLocale *_locale;
        // The system symbol a symbol image draws, nil for other images.
        NSString *_symbolName;
        // The catalog (an NSAssetCatalog) a custom symbol image was made from, whose name is _symbolName.
        id _catalogSymbolSource;
        NSMutableArray *_scaledRepCache;
        id _drawingHandlerRepCache;
        // the bitmap an image-level -lockFocus draws into, and its context
        NSBitmapImageRep *_focusSnapshot;
        NSGraphicsContext *_focusSnapshotContext;
        BOOL _focusSnapshotDropsAlpha;
    NS_EXTRA_IVARS_END(NSImage)
}

+ (NSArray<NSString *> *) imageFileTypes;
+ (NSArray<NSString *> *) imageUnfilteredFileTypes;
+ (NSArray<NSString *> *) imageTypes;
+ (NSArray<NSString *> *) imageUnfilteredTypes;
+ (NSArray<NSPasteboardType> *) imagePasteboardTypes;
+ (NSArray<NSPasteboardType> *) imageUnfilteredPasteboardTypes;

+ (BOOL) canInitWithPasteboard: (NSPasteboard *) pasteboard;

+ (nullable instancetype) imageNamed: (null_unspecified NSString *) name;

- (instancetype) initWithSize: (NSSize) size;
#if __BLOCKS__
+ (instancetype) imageWithSize: (NSSize) size
                       flipped: (BOOL) flipped
                drawingHandler: (BOOL (^)(NSRect destinationRect)) handler;
#endif /* __BLOCKS__ */
// Icon Services' IconRef
- (instancetype) initWithIconRef: (struct OpaqueIconRef *) iconRef;
- (nullable instancetype) initWithData: (NSData *) data;
- (nullable instancetype) initWithContentsOfFile: (NSString *) path;
- (nullable instancetype) initWithContentsOfURL: (NSURL *) url;
- (instancetype) initWithCGImage: (CGImageRef) cgImage size: (NSSize) size;
- (nullable CGImageRef) CGImageForProposedRect: (nullable NSRect *) proposedDestRect
                              context: (nullable NSGraphicsContext *) context
                                hints: (nullable NSDictionary<NSImageHintKey, id> *) hints
                                CF_RETURNS_NOT_RETAINED;

// As -initWithData:, but a TIFF or JPEG orientation tag is not applied to the pixels.
- (nullable instancetype) initWithDataIgnoringOrientation: (NSData *) data;

- (nullable instancetype) initWithPasteboard: (NSPasteboard *) pasteboard;
- (nullable instancetype) initByReferencingFile: (NSString *) path;
- (instancetype) initByReferencingURL: (NSURL *) url;

- (null_unspecified NSString *) name;
@property NSSize size;
@property NSRect alignmentRect;
@property NSEdgeInsets capInsets;
@property NSImageResizingMode resizingMode;
@property(nonatomic, retain) NSColor *backgroundColor;
@property (getter=isFlipped) BOOL flipped;
@property (setter=setTemplate:) BOOL isTemplate;
@property(nonatomic) BOOL scalesWhenResized;
@property(nonatomic) BOOL matchesOnMultipleResolution;
@property(nonatomic) BOOL matchesOnlyOnBestFittingAxis;
@property(nonatomic) BOOL usesEPSOnResolutionMismatch;
@property(nonatomic) BOOL prefersColorMatch;
@property(nonatomic) NSImageCacheMode cacheMode;
@property(nonatomic, getter=isCachedSeparately) BOOL cachedSeparately;
@property(nonatomic) BOOL cacheDepthMatchesImageDepth;
@property(nonatomic, getter=isDataRetained) BOOL dataRetained;
- (null_unspecified id) delegate;

- (BOOL) setName: (null_unspecified NSString *) value;
- (void) setDelegate: (null_unspecified id) delegate;

@property(nonatomic, getter=isValid, readonly) BOOL valid;

@property(nonatomic, readonly) NSArray<NSImageRep *> *representations;
- (void) addRepresentation: (NSImageRep *) representation;
- (void) addRepresentations: (NSArray<NSImageRep *> *) array;
- (void) removeRepresentation: (NSImageRep *) representation;
- (null_unspecified NSImageRep *) bestRepresentationForDevice: (null_unspecified NSDictionary *) device;

// The representation to draw into rect of a context, by the scale of the context (or of the
// NSImageHintCTM hint).
- (nullable NSImageRep *) bestRepresentationForRect: (NSRect) rect
                                   context: (nullable NSGraphicsContext *) referenceContext
                                     hints: (nullable NSDictionary<NSImageHintKey, id> *) hints;
// Whether a non-transparent pixel of the image drawn into imageRectDestSpace lies within
// testRectDestSpace.
- (BOOL) hitTestRect: (NSRect) testRectDestSpace
        withImageDestinationRect: (NSRect) imageRectDestSpace
                         context: (nullable NSGraphicsContext *) context
                           hints: (nullable NSDictionary<NSImageHintKey, id> *) hints
                         flipped: (BOOL) flipped;

// For CALayer contents: the scale (1x, 2x ...) of the representation that suits a layer with the
// preferred contents scale, and an object (a CGImage) to assign to the layer for that scale.
- (CGFloat) recommendedLayerContentsScale: (CGFloat) preferredContentsScale;
- (id) layerContentsForContentsScale: (CGFloat) layerContentsScale;

- (void) recache;
- (void) cancelIncrementalLoad;

- (nullable NSData *) TIFFRepresentation;
- (nullable NSData *) TIFFRepresentationUsingCompression: (NSTIFFCompression) compression
                                         factor: (float) factor;

- (void) lockFocus;
- (void) lockFocusFlipped: (BOOL) flipped;
- (void) lockFocusOnRepresentation: (null_unspecified NSImageRep *) representation;
- (void) unlockFocus;

- (BOOL) drawRepresentation: (NSImageRep *) representation
                     inRect: (NSRect) rect;

- (void) compositeToPoint: (NSPoint) point
                 fromRect: (NSRect) rect
                operation: (NSCompositingOperation) operation;
- (void) compositeToPoint: (NSPoint) point
                 fromRect: (NSRect) rect
                operation: (NSCompositingOperation) operation
                 fraction: (CGFloat) fraction;

- (void) compositeToPoint: (NSPoint) point
                operation: (NSCompositingOperation) operation;
- (void) compositeToPoint: (NSPoint) point
                operation: (NSCompositingOperation) operation
                 fraction: (CGFloat) fraction;

- (void) dissolveToPoint: (NSPoint) point fraction: (CGFloat) fraction;
- (void) dissolveToPoint: (NSPoint) point
                fromRect: (NSRect) rect
                fraction: (CGFloat) fraction;

- (void) drawAtPoint: (NSPoint) point
            fromRect: (NSRect) source
           operation: (NSCompositingOperation) operation
            fraction: (CGFloat) fraction;
- (void) drawInRect: (NSRect) rect;
- (void) drawInRect: (NSRect) rect
           fromRect: (NSRect) source
          operation: (NSCompositingOperation) operation
           fraction: (CGFloat) fraction;
- (void) drawInRect: (NSRect) rect
              fromRect: (NSRect) source
             operation: (NSCompositingOperation) operation
              fraction: (CGFloat) fraction
        respectFlipped: (BOOL) respectFlipped
                 hints: (nullable NSDictionary<NSImageHintKey, id> *) hints;

@property (copy, nullable) NSString *accessibilityDescription;

// SF Symbols. Darling has no symbol artwork: these return a template image of
// its own drawing for a few symbols, and of a generic placeholder glyph for any
// other non-empty name (nil for a nil or empty name).
+ (nullable instancetype) imageWithSystemSymbolName: (NSString *) name
                  accessibilityDescription: (nullable NSString *) description;
+ (nullable instancetype) imageWithSystemSymbolName: (NSString *) name
                             variableValue: (double) value
                  accessibilityDescription: (nullable NSString *) description;
// Documented on the AppKit page of NSImage init(symbolName:variableValue:)
// (macOS 13), whose Objective-C declaration is this class method. A name that
// is an image set of the main bundle's asset catalog gives that image as a
// template; any other name answers like
// imageWithSystemSymbolName:variableValue:accessibilityDescription: with no
// description.
+ (nullable instancetype) imageWithSymbolName: (NSString *) name
                             variableValue: (double) value;
// The same for the asset catalog of a given bundle (nil: the main bundle).
+ (nullable instancetype) imageWithSymbolName: (NSString *) name
                                       bundle: (nullable NSBundle *) bundle
                                variableValue: (double) value;
- (NSImage *) imageWithLocale: (NSLocale *) locale API_AVAILABLE(macos(13.0));
@property(readonly, copy, nullable) NSLocale *locale API_AVAILABLE(macos(13.0));
- (nullable NSImage *) imageWithSymbolConfiguration:
        (NSImageSymbolConfiguration *) configuration;
@property(nonatomic, readonly) NSImageSymbolConfiguration *symbolConfiguration;
// Private AppKit spelling of imageWithSystemSymbolName:accessibilityDescription:.
+ (null_unspecified instancetype) _imageWithSystemSymbolName: (null_unspecified NSString *) name;
// Private AppKit spelling of imageWithSystemSymbolName:accessibilityDescription: (same result, nil for an unknown name).
+ (nullable instancetype) imageWithPrivateSystemSymbolName: (NSString *) name
                                  accessibilityDescription: (nullable NSString *) description;
// Private: YES when the image was made from a symbol name.
- (BOOL) _isSymbolImage;
// Private: the description AppKit itself would give the image, independent of accessibilityDescription; nil when none.
- (nullable NSString *) _defaultAccessibilityDescription;
// Private: a new image of the receiver's size whose drawn pixels take the color, alpha kept.
- (NSImage *) _imageByApplyingTintColor: (NSColor *) color;

@end

typedef NS_ENUM(NSInteger, NSImageSymbolScale) {
    NSImageSymbolScaleSmall = 1,
    NSImageSymbolScaleMedium = 2,
    NSImageSymbolScaleLarge = 3,
};

typedef NS_ENUM(NSInteger, NSImageSymbolVariableValueMode) {
    NSImageSymbolVariableValueModeAutomatic = 0,
    NSImageSymbolVariableValueModeColor,
    NSImageSymbolVariableValueModeDraw,
} API_AVAILABLE(macos(26.0));

typedef NS_ENUM(NSInteger, NSImageSymbolColorRenderingMode) {
    NSImageSymbolColorRenderingModeAutomatic = 0,
    NSImageSymbolColorRenderingModeFlat,
    NSImageSymbolColorRenderingModeGradient,
} API_AVAILABLE(macos(26.0));

@interface NSImageSymbolConfiguration : NSObject <NSCopying, NSSecureCoding> {
    CGFloat _pointSize;
    NSFontWeight _weight;
    NSImageSymbolScale _scale;
    NSArray<NSColor *> *_paletteColors;
    NSColor *_hierarchicalColor;
    BOOL _prefersMulticolor;
    BOOL _prefersMonochrome;
    BOOL _prefersHierarchical;
    NSFontTextStyle _textStyle;
}

+ (instancetype) configurationWithPointSize: (CGFloat) pointSize
                                     weight: (NSFontWeight) weight;
+ (instancetype) configurationWithPointSize: (CGFloat) pointSize
                                     weight: (NSFontWeight) weight
                                      scale: (NSImageSymbolScale) scale;
+ (instancetype) configurationWithTextStyle: (NSFontTextStyle) style;
+ (instancetype) configurationWithTextStyle: (NSFontTextStyle) style
                                      scale: (NSImageSymbolScale) scale;
+ (instancetype) configurationWithScale: (NSImageSymbolScale) scale;
+ (instancetype) configurationWithPaletteColors: (NSArray<NSColor *> *) colors;
+ (instancetype) configurationWithHierarchicalColor: (NSColor *) color;
+ (instancetype) configurationPreferringMulticolor;
+ (instancetype) configurationPreferringMonochrome;
+ (instancetype) configurationPreferringHierarchical;
// Kept with the configuration; the symbols are drawn in flat colors.
+ (instancetype) configurationWithVariableValueMode: (NSImageSymbolVariableValueMode) mode API_AVAILABLE(macos(26.0));
+ (instancetype) configurationWithColorRenderingMode: (NSImageSymbolColorRenderingMode) mode API_AVAILABLE(macos(26.0));
- (null_unspecified NSImageSymbolConfiguration *) configurationByApplyingConfiguration:
        (NSImageSymbolConfiguration *) configuration;

@end

@interface NSBundle (NSImage)
- (nullable NSString *) pathForImageResource: (null_unspecified NSString *) name;
// The file URL of pathForImageResource:, or nil.
- (nullable NSURL *) URLForImageResource: (null_unspecified NSString *) name;
// A new image from pathForImageResource:, or nil.
- (nullable NSImage *) imageForResource: (null_unspecified NSString *) name;
@end

@protocol NSImageDelegate <NSObject>
@optional
// Asked when the image has nothing to draw into rect: the image to draw there instead, or nil.
- (nullable NSImage *) imageDidNotDraw: (NSImage *) sender inRect: (NSRect) rect;
// Progressive loading (10.0 - 10.3); images are decoded when created, so none of these is sent.
- (void) image: (NSImage *) image willLoadRepresentation: (NSImageRep *) rep;
- (void) image: (NSImage *) image didLoadRepresentationHeader: (NSImageRep *) rep;
- (void) image: (NSImage *) image didLoadPartOfRepresentation: (NSImageRep *) rep withValidRows: (NSInteger) rows;
- (void) image: (NSImage *) image didLoadRepresentation: (NSImageRep *) rep withStatus: (NSImageLoadStatus) status;
@end

typedef NSString *NSImageName NS_SWIFT_BRIDGED_TYPEDEF;

APPKIT_EXPORT NSImageName const NSImageNameActionTemplate;
APPKIT_EXPORT NSImageName const NSImageNameAddTemplate;
APPKIT_EXPORT NSImageName const NSImageNameAdvanced;
APPKIT_EXPORT NSImageName const NSImageNameApplicationIcon;
APPKIT_EXPORT NSImageName const NSImageNameBluetoothTemplate;
APPKIT_EXPORT NSImageName const NSImageNameBonjour;
APPKIT_EXPORT NSImageName const NSImageNameBookmarksTemplate;
APPKIT_EXPORT NSImageName const NSImageNameCaution;
APPKIT_EXPORT NSImageName const NSImageNameColorPanel;
APPKIT_EXPORT NSImageName const NSImageNameColumnViewTemplate;
APPKIT_EXPORT NSImageName const NSImageNameComputer;
APPKIT_EXPORT NSImageName const NSImageNameDotMac;
APPKIT_EXPORT NSImageName const NSImageNameEnterFullScreenTemplate;
APPKIT_EXPORT NSImageName const NSImageNameEveryone;
APPKIT_EXPORT NSImageName const NSImageNameExitFullScreenTemplate;
APPKIT_EXPORT NSImageName const NSImageNameFlowViewTemplate;
APPKIT_EXPORT NSImageName const NSImageNameFolder;
APPKIT_EXPORT NSImageName const NSImageNameFolderBurnable;
APPKIT_EXPORT NSImageName const NSImageNameFolderSmart;
APPKIT_EXPORT NSImageName const NSImageNameFollowLinkFreestandingTemplate;
APPKIT_EXPORT NSImageName const NSImageNameFontPanel;
APPKIT_EXPORT NSImageName const NSImageNameGoLeftTemplate;
APPKIT_EXPORT NSImageName const NSImageNameGoRightTemplate;
APPKIT_EXPORT NSImageName const NSImageNameHomeTemplate;
APPKIT_EXPORT NSImageName const NSImageNameIChatTheaterTemplate;
APPKIT_EXPORT NSImageName const NSImageNameIconViewTemplate;
APPKIT_EXPORT NSImageName const NSImageNameInfo;
APPKIT_EXPORT NSImageName const NSImageNameInvalidDataFreestandingTemplate;
APPKIT_EXPORT NSImageName const NSImageNameLeftFacingTriangleTemplate;
APPKIT_EXPORT NSImageName const NSImageNameListViewTemplate;
APPKIT_EXPORT NSImageName const NSImageNameLockLockedTemplate;
APPKIT_EXPORT NSImageName const NSImageNameLockUnlockedTemplate;
APPKIT_EXPORT NSImageName const NSImageNameMenuMixedStateTemplate;
APPKIT_EXPORT NSImageName const NSImageNameMenuOnStateTemplate;
APPKIT_EXPORT NSImageName const NSImageNameMobileMe;
APPKIT_EXPORT NSImageName const NSImageNameMultipleDocuments;
APPKIT_EXPORT NSImageName const NSImageNameNetwork;
APPKIT_EXPORT NSImageName const NSImageNamePathTemplate;
APPKIT_EXPORT NSImageName const NSImageNamePreferencesGeneral;
APPKIT_EXPORT NSImageName const NSImageNameQuickLookTemplate;
APPKIT_EXPORT NSImageName const NSImageNameRefreshFreestandingTemplate;
APPKIT_EXPORT NSImageName const NSImageNameRefreshTemplate;
APPKIT_EXPORT NSImageName const NSImageNameRemoveTemplate;
APPKIT_EXPORT NSImageName const NSImageNameRevealFreestandingTemplate;
APPKIT_EXPORT NSImageName const NSImageNameRightFacingTriangleTemplate;
APPKIT_EXPORT NSImageName const NSImageNameShareTemplate;
APPKIT_EXPORT NSImageName const NSImageNameSlideshowTemplate;
APPKIT_EXPORT NSImageName const NSImageNameSmartBadgeTemplate;
APPKIT_EXPORT NSImageName const NSImageNameStatusAvailable;
APPKIT_EXPORT NSImageName const NSImageNameStatusNone;
APPKIT_EXPORT NSImageName const NSImageNameStatusPartiallyAvailable;
APPKIT_EXPORT NSImageName const NSImageNameStatusUnavailable;
APPKIT_EXPORT NSImageName const NSImageNameStopProgressFreestandingTemplate;
APPKIT_EXPORT NSImageName const NSImageNameStopProgressTemplate;
APPKIT_EXPORT NSImageName const NSImageNameTrashEmpty;
APPKIT_EXPORT NSImageName const NSImageNameTrashFull;
APPKIT_EXPORT NSImageName const NSImageNameUser;
APPKIT_EXPORT NSImageName const NSImageNameUserAccounts;
APPKIT_EXPORT NSImageName const NSImageNameUserGroup;
APPKIT_EXPORT NSImageName const NSImageNameUserGuest;

APPKIT_EXPORT NSImageName const NSImageNameGoBackTemplate;
APPKIT_EXPORT NSImageName const NSImageNameGoForwardTemplate;
APPKIT_EXPORT NSImageName const NSImageNameTouchBarDeleteTemplate;
APPKIT_EXPORT NSImageName const NSImageNameTouchBarPauseTemplate;
APPKIT_EXPORT NSImageName const NSImageNameTouchBarPlayTemplate;
APPKIT_EXPORT NSImageName const NSImageNameTouchBarRecordStopTemplate;
APPKIT_EXPORT NSImageName const NSImageNameTouchBarAddTabTemplate;

APPKIT_EXPORT NSImageHintKey const NSImageHintInterpolation;
APPKIT_EXPORT NSImageHintKey const NSImageHintCTM NS_SWIFT_NAME(ctm);
APPKIT_EXPORT NSImageHintKey const NSImageHintSymbolScale;
APPKIT_EXPORT NSImageHintKey const NSImageHintUserInterfaceLayoutDirection;

APPKIT_EXPORT NSImageName const NSImageNameTouchBarAddDetailTemplate;
APPKIT_EXPORT NSImageName const NSImageNameTouchBarAddTemplate;
APPKIT_EXPORT NSImageName const NSImageNameTouchBarAlarmTemplate;
APPKIT_EXPORT NSImageName const NSImageNameTouchBarAudioInputMuteTemplate;
APPKIT_EXPORT NSImageName const NSImageNameTouchBarAudioInputTemplate;
APPKIT_EXPORT NSImageName const NSImageNameTouchBarAudioOutputMuteTemplate;
APPKIT_EXPORT NSImageName const NSImageNameTouchBarAudioOutputVolumeHighTemplate;
APPKIT_EXPORT NSImageName const NSImageNameTouchBarAudioOutputVolumeLowTemplate;
APPKIT_EXPORT NSImageName const NSImageNameTouchBarAudioOutputVolumeMediumTemplate;
APPKIT_EXPORT NSImageName const NSImageNameTouchBarAudioOutputVolumeOffTemplate;
APPKIT_EXPORT NSImageName const NSImageNameTouchBarBookmarksTemplate;
APPKIT_EXPORT NSImageName const NSImageNameTouchBarColorPickerFill;
APPKIT_EXPORT NSImageName const NSImageNameTouchBarColorPickerFont;
APPKIT_EXPORT NSImageName const NSImageNameTouchBarColorPickerStroke;
APPKIT_EXPORT NSImageName const NSImageNameTouchBarCommunicationAudioTemplate;
APPKIT_EXPORT NSImageName const NSImageNameTouchBarCommunicationVideoTemplate;
APPKIT_EXPORT NSImageName const NSImageNameTouchBarComposeTemplate;
APPKIT_EXPORT NSImageName const NSImageNameTouchBarDownloadTemplate;
APPKIT_EXPORT NSImageName const NSImageNameTouchBarEnterFullScreenTemplate;
APPKIT_EXPORT NSImageName const NSImageNameTouchBarExitFullScreenTemplate;
APPKIT_EXPORT NSImageName const NSImageNameTouchBarFastForwardTemplate;
APPKIT_EXPORT NSImageName const NSImageNameTouchBarFolderCopyToTemplate;
APPKIT_EXPORT NSImageName const NSImageNameTouchBarFolderMoveToTemplate;
APPKIT_EXPORT NSImageName const NSImageNameTouchBarFolderTemplate;
APPKIT_EXPORT NSImageName const NSImageNameTouchBarGetInfoTemplate;
APPKIT_EXPORT NSImageName const NSImageNameTouchBarGoBackTemplate;
APPKIT_EXPORT NSImageName const NSImageNameTouchBarGoDownTemplate;
APPKIT_EXPORT NSImageName const NSImageNameTouchBarGoForwardTemplate;
APPKIT_EXPORT NSImageName const NSImageNameTouchBarGoUpTemplate;
APPKIT_EXPORT NSImageName const NSImageNameTouchBarHistoryTemplate;
APPKIT_EXPORT NSImageName const NSImageNameTouchBarIconViewTemplate;
APPKIT_EXPORT NSImageName const NSImageNameTouchBarListViewTemplate;
APPKIT_EXPORT NSImageName const NSImageNameTouchBarMailTemplate;
APPKIT_EXPORT NSImageName const NSImageNameTouchBarNewFolderTemplate;
APPKIT_EXPORT NSImageName const NSImageNameTouchBarNewMessageTemplate;
APPKIT_EXPORT NSImageName const NSImageNameTouchBarOpenInBrowserTemplate;
APPKIT_EXPORT NSImageName const NSImageNameTouchBarPlayPauseTemplate;
APPKIT_EXPORT NSImageName const NSImageNameTouchBarQuickLookTemplate;
APPKIT_EXPORT NSImageName const NSImageNameTouchBarRecordStartTemplate;
APPKIT_EXPORT NSImageName const NSImageNameTouchBarRefreshTemplate;
APPKIT_EXPORT NSImageName const NSImageNameTouchBarRemoveTemplate;
APPKIT_EXPORT NSImageName const NSImageNameTouchBarRewindTemplate;
APPKIT_EXPORT NSImageName const NSImageNameTouchBarRotateLeftTemplate;
APPKIT_EXPORT NSImageName const NSImageNameTouchBarRotateRightTemplate;
APPKIT_EXPORT NSImageName const NSImageNameTouchBarSearchTemplate;
APPKIT_EXPORT NSImageName const NSImageNameTouchBarShareTemplate;
APPKIT_EXPORT NSImageName const NSImageNameTouchBarSidebarTemplate;
APPKIT_EXPORT NSImageName const NSImageNameTouchBarSkipAhead15SecondsTemplate;
APPKIT_EXPORT NSImageName const NSImageNameTouchBarSkipAhead30SecondsTemplate;
APPKIT_EXPORT NSImageName const NSImageNameTouchBarSkipAheadTemplate;
APPKIT_EXPORT NSImageName const NSImageNameTouchBarSkipBack15SecondsTemplate;
APPKIT_EXPORT NSImageName const NSImageNameTouchBarSkipBack30SecondsTemplate;
APPKIT_EXPORT NSImageName const NSImageNameTouchBarSkipBackTemplate;
APPKIT_EXPORT NSImageName const NSImageNameTouchBarSkipToEndTemplate;
APPKIT_EXPORT NSImageName const NSImageNameTouchBarSkipToStartTemplate;
APPKIT_EXPORT NSImageName const NSImageNameTouchBarSlideshowTemplate;
APPKIT_EXPORT NSImageName const NSImageNameTouchBarTagIconTemplate;
APPKIT_EXPORT NSImageName const NSImageNameTouchBarTextBoldTemplate;
APPKIT_EXPORT NSImageName const NSImageNameTouchBarTextBoxTemplate;
APPKIT_EXPORT NSImageName const NSImageNameTouchBarTextCenterAlignTemplate;
APPKIT_EXPORT NSImageName const NSImageNameTouchBarTextItalicTemplate;
APPKIT_EXPORT NSImageName const NSImageNameTouchBarTextJustifiedAlignTemplate;
APPKIT_EXPORT NSImageName const NSImageNameTouchBarTextLeftAlignTemplate;
APPKIT_EXPORT NSImageName const NSImageNameTouchBarTextListTemplate;
APPKIT_EXPORT NSImageName const NSImageNameTouchBarTextRightAlignTemplate;
APPKIT_EXPORT NSImageName const NSImageNameTouchBarTextStrikethroughTemplate;
APPKIT_EXPORT NSImageName const NSImageNameTouchBarTextUnderlineTemplate;
APPKIT_EXPORT NSImageName const NSImageNameTouchBarUserAddTemplate;
APPKIT_EXPORT NSImageName const NSImageNameTouchBarUserGroupTemplate;
APPKIT_EXPORT NSImageName const NSImageNameTouchBarUserTemplate;
APPKIT_EXPORT NSImageName const NSImageNameTouchBarVolumeDownTemplate;
APPKIT_EXPORT NSImageName const NSImageNameTouchBarVolumeUpTemplate;
APPKIT_EXPORT NSImageName const NSImageNameTouchBarPlayheadTemplate;

#if __OBJC2__ // as the protocols in Foundation
@interface NSImage (NSItemProvider) <NSItemProviderReading, NSItemProviderWriting>
@end
#endif

NS_ASSUME_NONNULL_END
