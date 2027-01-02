/* Copyright (c) 2006-2007 Christopher J. W. Lloyd <cjwl@objc.net>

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

#import "NSImageSystemTemplates.h"
#import "NSSVGDocumentImageRep.h"
#import <AppKit/NSBezierPath.h>
#import <AppKit/NSBitmapImageRep.h>
#import <AppKit/NSCachedImageRep.h>
#import <AppKit/NSColor.h>
#import <AppKit/NSCustomImageRep.h>
#import <AppKit/NSEPSImageRep.h>
#import <AppKit/NSGraphicsContextFunctions.h>
#import <AppKit/NSCell.h>
#import <AppKit/NSImage.h>
#import "NSImage-Private.h"
#import <AppKit/NSScreen.h>
#import <AppKit/NSWorkspace.h>
#import <Onyx2D/O2Context.h>
#import "NSCoder+AppKit.h"
#import <AppKit/NSAppearance.h>
#import <AppKit/NSApplication.h>
#import "NSImageDrawingCache.h"
#import "NSAssetCatalog.h"
#import <objc/runtime.h>
#import "NSImage+TemplateDrawing.h"
#import <AppKit/NSLinkedOnOrAfter.h>
#import <AppKit/NSImageRep.h>
#import <AppKit/NSPDFImageRep.h>
#import <AppKit/NSPasteboard.h>
#import "NSPasteboardAliases.h"
#import <AppKit/NSRaise.h>
#import <Foundation/NSKeyedArchiver.h>
#import <AppKit/NSPrivateConstants.h>

@interface NSImageSymbolConfiguration (Private)
- (CGFloat) _placeholderSide;
// The size, weight, scale and text style the configuration asks for, 0 or nil where it does not.
- (CGFloat) _requestedPointSize;
- (CGFloat) _requestedWeight;
- (NSImageSymbolScale) _requestedScale;
- (NSFontTextStyle) _requestedTextStyle;
@end

static CGFloat symbolTextStylePointSize(NSFontTextStyle style);

// Defined in NSImageSymbolGlyphs.m.
BOOL NSImageSymbolHasGlyph(NSString *name);
void NSImageSymbolDrawGlyph(NSString *name, NSRect rect);

NSImageName const NSImageNameActionTemplate = @"NSActionTemplate";
NSImageName const NSImageNameAddTemplate = @"NSAddTemplate";
NSImageName const NSImageNameAdvanced = @"NSAdvanced";
NSImageName const NSImageNameApplicationIcon = @"NSApplicationIcon";
NSImageName const NSImageNameBluetoothTemplate = @"NSBluetoothTemplate";
NSImageName const NSImageNameBonjour = @"NSBonjour";
NSImageName const NSImageNameBookmarksTemplate = @"NSBookmarksTemplate";
NSImageName const NSImageNameCaution = @"NSCaution";
NSImageName const NSImageNameColorPanel = @"NSColorPanel";
NSImageName const NSImageNameColumnViewTemplate = @"NSColumnViewTemplate";
NSImageName const NSImageNameComputer = @"NSComputer";
NSImageName const NSImageNameDotMac = @"NSDotMac";
NSImageName const NSImageNameEnterFullScreenTemplate =
        @"NSEnterFullScreenTemplate";
NSImageName const NSImageNameEveryone = @"NSEveryone";
NSImageName const NSImageNameExitFullScreenTemplate =
        @"NSExitFullScreenTemplate";
NSImageName const NSImageNameFlowViewTemplate = @"NSFlowViewTemplate";
NSImageName const NSImageNameFolder = @"NSFolder";
NSImageName const NSImageNameFolderBurnable = @"NSFolderBurnable";
NSImageName const NSImageNameFolderSmart = @"NSFolderSmart";
NSImageName const NSImageNameFollowLinkFreestandingTemplate =
        @"NSFollowLinkFreestandingTemplate";
NSImageName const NSImageNameFontPanel = @"NSFontPanel";
NSImageName const NSImageNameGoLeftTemplate = @"NSGoLeftTemplate";
NSImageName const NSImageNameGoRightTemplate = @"NSGoRightTemplate";
NSImageName const NSImageNameHomeTemplate = @"NSHomeTemplate";
NSImageName const NSImageNameIChatTheaterTemplate = @"NSIChatTheaterTemplate";
NSImageName const NSImageNameIconViewTemplate = @"NSIconViewTemplate";
NSImageName const NSImageNameInfo = @"NSInfo";
NSImageName const NSImageNameInvalidDataFreestandingTemplate =
        @"NSInvalidDataFreestandingTemplate";
NSImageName const NSImageNameLeftFacingTriangleTemplate =
        @"NSLeftFacingTriangleTemplate";
NSImageName const NSImageNameListViewTemplate = @"NSListViewTemplate";
NSImageName const NSImageNameLockLockedTemplate = @"NSLockLockedTemplate";
NSImageName const NSImageNameLockUnlockedTemplate = @"NSLockUnlockedTemplate";
NSImageName const NSImageNameMenuMixedStateTemplate =
        @"NSMenuMixedStateTemplate";
NSImageName const NSImageNameMenuOnStateTemplate = @"NSMenuOnStateTemplate";
NSImageName const NSImageNameMobileMe = @"NSMobileMe";
NSImageName const NSImageNameMultipleDocuments = @"NSMultipleDocuments";
NSImageName const NSImageNameNetwork = @"NSNetwork";
NSImageName const NSImageNamePathTemplate = @"NSPathTemplate";
NSImageName const NSImageNamePreferencesGeneral = @"NSPreferencesGeneral";
NSImageName const NSImageNameQuickLookTemplate = @"NSQuickLookTemplate";
NSImageName const NSImageNameRefreshFreestandingTemplate =
        @"NSRefreshFreestandingTemplate";
NSImageName const NSImageNameRefreshTemplate = @"NSRefreshTemplate";
NSImageName const NSImageNameRemoveTemplate = @"NSRemoveTemplate";
NSImageName const NSImageNameRevealFreestandingTemplate =
        @"NSRevealFreestandingTemplate";
NSImageName const NSImageNameRightFacingTriangleTemplate =
        @"NSRightFacingTriangleTemplate";
NSImageName const NSImageNameShareTemplate = @"NSShareTemplate";
NSImageName const NSImageNameSlideshowTemplate = @"NSSlideshowTemplate";
NSImageName const NSImageNameSmartBadgeTemplate = @"NSSmartBadgeTemplate";
NSImageName const NSImageNameStatusAvailable = @"NSStatusAvailable";
NSImageName const NSImageNameStatusNone = @"NSStatusNone";
NSImageName const NSImageNameStatusPartiallyAvailable =
        @"NSStatusPartiallyAvailable";
NSImageName const NSImageNameStatusUnavailable = @"NSStatusUnavailable";
NSImageName const NSImageNameStopProgressFreestandingTemplate =
        @"NSStopProgressFreestandingTemplate";
NSImageName const NSImageNameStopProgressTemplate = @"NSStopProgressTemplate";
NSImageName const NSImageNameTrashEmpty = @"NSTrashEmpty";
NSImageName const NSImageNameTrashFull = @"NSTrashFull";
NSImageName const NSImageNameUser = @"NSUser";
NSImageName const NSImageNameUserAccounts = @"NSUserAccounts";
NSImageName const NSImageNameUserGroup = @"NSUserGroup";
NSImageName const NSImageNameUserGuest = @"NSUserGuest";
NSImageName const NSImageNameGoBackTemplate = @"NSGoBackTemplate";
NSImageName const NSImageNameGoForwardTemplate = @"NSGoForwardTemplate";

NSImageHintKey const NSImageHintInterpolation = @"NSImageHintInterpolation";
NSImageHintKey const NSImageHintCTM = @"NSImageHintCTM";
NSImageHintKey const NSImageHintUserInterfaceLayoutDirection =
        @"NSImageHintUserInterfaceLayoutDirection";

// Not declared in a public header.
APPKIT_EXPORT NSImageHintKey const NSImageHintSymbolFont;
NSImageHintKey const NSImageHintSymbolFont = @"NSImageHintSymbolFont";
APPKIT_EXPORT NSImageName const NSImageNameToolbarBookmarks;
NSImageName const NSImageNameToolbarBookmarks = @"NSToolbarBookmarks";
// Values read by a program run in a Darling guest from the shared cache of macOS 26.6.2 (25G83).
APPKIT_EXPORT NSImageName const NSImageNamePlayTemplate;
NSImageName const NSImageNamePlayTemplate = @"NSPlayTemplate";
APPKIT_EXPORT NSImageName const NSImageNamePauseTemplate;
NSImageName const NSImageNamePauseTemplate = @"NSPauseTemplate";

NSImageName const NSImageNameTouchBarDeleteTemplate =
        @"NSTouchBarDeleteTemplate";
NSImageName const NSImageNameTouchBarPauseTemplate = @"NSTouchBarPauseTemplate";
NSImageName const NSImageNameTouchBarPlayTemplate = @"NSTouchBarPlayTemplate";
NSImageName const NSImageNameTouchBarRecordStopTemplate =
        @"NSTouchBarRecordStopTemplate";
NSImageName const NSImageNameTouchBarAddDetailTemplate =
        @"NSTouchBarAddDetailTemplate";
NSImageName const NSImageNameTouchBarAddTemplate =
        @"NSTouchBarAddTemplate";
NSImageName const NSImageNameTouchBarAddTabTemplate =
        @"NSImageNameTouchBarAddTabTemplate";
NSImageName const NSImageNameTouchBarAlarmTemplate =
        @"NSTouchBarAlarmTemplate";
NSImageName const NSImageNameTouchBarAudioInputMuteTemplate =
        @"NSTouchBarAudioInputMuteTemplate";
NSImageName const NSImageNameTouchBarAudioInputTemplate =
        @"NSTouchBarAudioInputTemplate";
NSImageName const NSImageNameTouchBarAudioOutputMuteTemplate =
        @"NSTouchBarAudioOutputMuteTemplate";
NSImageName const NSImageNameTouchBarAudioOutputVolumeHighTemplate =
        @"NSTouchBarAudioOutputVolumeHighTemplate";
// AppKit.tbd lists the name, no header or documentation gives the value. The value is what the constant holds on
// macOS 26.7.3 (read through dlsym, black-box observation); test: tests/appkit-tbd-string-constants.m
NSImageName const NSImageNameAudioOutputVolumeHighTemplate =
        @"NSAudioOutputVolumeHighTemplate";
NSImageName const NSImageNameTouchBarAudioOutputVolumeLowTemplate =
        @"NSTouchBarAudioOutputVolumeLowTemplate";
NSImageName const NSImageNameTouchBarAudioOutputVolumeMediumTemplate =
        @"NSTouchBarAudioOutputVolumeMediumTemplate";
NSImageName const NSImageNameTouchBarAudioOutputVolumeOffTemplate =
        @"NSTouchBarAudioOutputVolumeOffTemplate";
NSImageName const NSImageNameTouchBarBookmarksTemplate =
        @"NSTouchBarBookmarksTemplate";
NSImageName const NSImageNameTouchBarColorPickerFill =
        @"NSTouchBarColorPickerFill";
NSImageName const NSImageNameTouchBarColorPickerFont =
        @"NSTouchBarColorPickerFont";
NSImageName const NSImageNameTouchBarColorPickerStroke =
        @"NSTouchBarColorPickerStroke";
NSImageName const NSImageNameTouchBarCommunicationAudioTemplate =
        @"NSTouchBarCommunicationAudioTemplate";
NSImageName const NSImageNameTouchBarCommunicationVideoTemplate =
        @"NSTouchBarCommunicationVideoTemplate";
NSImageName const NSImageNameTouchBarComposeTemplate =
        @"NSTouchBarComposeTemplate";
NSImageName const NSImageNameTouchBarDownloadTemplate =
        @"NSTouchBarDownloadTemplate";
NSImageName const NSImageNameTouchBarEnterFullScreenTemplate =
        @"NSTouchBarEnterFullScreenTemplate";
NSImageName const NSImageNameTouchBarExitFullScreenTemplate =
        @"NSTouchBarExitFullScreenTemplate";
NSImageName const NSImageNameTouchBarFastForwardTemplate =
        @"NSTouchBarFastForwardTemplate";
NSImageName const NSImageNameTouchBarFolderCopyToTemplate =
        @"NSTouchBarFolderCopyToTemplate";
NSImageName const NSImageNameTouchBarFolderMoveToTemplate =
        @"NSTouchBarFolderMoveToTemplate";
NSImageName const NSImageNameTouchBarFolderTemplate =
        @"NSTouchBarFolderTemplate";
NSImageName const NSImageNameTouchBarGetInfoTemplate =
        @"NSTouchBarGetInfoTemplate";
NSImageName const NSImageNameTouchBarGoBackTemplate =
        @"NSTouchBarGoBackTemplate";
NSImageName const NSImageNameTouchBarGoDownTemplate =
        @"NSTouchBarGoDownTemplate";
NSImageName const NSImageNameTouchBarGoForwardTemplate =
        @"NSTouchBarGoForwardTemplate";
NSImageName const NSImageNameTouchBarGoUpTemplate =
        @"NSTouchBarGoUpTemplate";
NSImageName const NSImageNameTouchBarHistoryTemplate =
        @"NSTouchBarHistoryTemplate";
NSImageName const NSImageNameTouchBarIconViewTemplate =
        @"NSTouchBarIconViewTemplate";
NSImageName const NSImageNameTouchBarListViewTemplate =
        @"NSTouchBarListViewTemplate";
NSImageName const NSImageNameTouchBarMailTemplate =
        @"NSTouchBarMailTemplate";
NSImageName const NSImageNameTouchBarNewFolderTemplate =
        @"NSTouchBarNewFolderTemplate";
NSImageName const NSImageNameTouchBarNewMessageTemplate =
        @"NSTouchBarNewMessageTemplate";
NSImageName const NSImageNameTouchBarOpenInBrowserTemplate =
        @"NSTouchBarOpenInBrowserTemplate";
NSImageName const NSImageNameTouchBarPlayheadTemplate =
        @"NSTouchBarPlayheadTemplate";
NSImageName const NSImageNameTouchBarPlayPauseTemplate =
        @"NSTouchBarPlayPauseTemplate";
NSImageName const NSImageNameTouchBarQuickLookTemplate =
        @"NSTouchBarQuickLookTemplate";
NSImageName const NSImageNameTouchBarRecordStartTemplate =
        @"NSTouchBarRecordStartTemplate";
NSImageName const NSImageNameTouchBarRefreshTemplate =
        @"NSTouchBarRefreshTemplate";
NSImageName const NSImageNameTouchBarRemoveTemplate =
        @"NSTouchBarRemoveTemplate";
NSImageName const NSImageNameTouchBarRewindTemplate =
        @"NSTouchBarRewindTemplate";
NSImageName const NSImageNameTouchBarRotateLeftTemplate =
        @"NSTouchBarRotateLeftTemplate";
NSImageName const NSImageNameTouchBarRotateRightTemplate =
        @"NSTouchBarRotateRightTemplate";
NSImageName const NSImageNameTouchBarSearchTemplate =
        @"NSTouchBarSearchTemplate";
NSImageName const NSImageNameTouchBarShareTemplate =
        @"NSTouchBarShareTemplate";
NSImageName const NSImageNameTouchBarSidebarTemplate =
        @"NSTouchBarSidebarTemplate";
NSImageName const NSImageNameTouchBarSkipAhead15SecondsTemplate =
        @"NSTouchBarSkipAhead15SecondsTemplate";
NSImageName const NSImageNameTouchBarSkipAhead30SecondsTemplate =
        @"NSTouchBarSkipAhead30SecondsTemplate";
NSImageName const NSImageNameTouchBarSkipAheadTemplate =
        @"NSTouchBarSkipAheadTemplate";
NSImageName const NSImageNameTouchBarSkipBack15SecondsTemplate =
        @"NSTouchBarSkipBack15SecondsTemplate";
NSImageName const NSImageNameTouchBarSkipBack30SecondsTemplate =
        @"NSTouchBarSkipBack30SecondsTemplate";
NSImageName const NSImageNameTouchBarSkipBackTemplate =
        @"NSTouchBarSkipBackTemplate";
NSImageName const NSImageNameTouchBarSkipToEndTemplate =
        @"NSTouchBarSkipToEndTemplate";
NSImageName const NSImageNameTouchBarSkipToStartTemplate =
        @"NSTouchBarSkipToStartTemplate";
NSImageName const NSImageNameTouchBarSlideshowTemplate =
        @"NSTouchBarSlideshowTemplate";
NSImageName const NSImageNameTouchBarTagIconTemplate =
        @"NSTouchBarTagIconTemplate";
NSImageName const NSImageNameTouchBarTextBoldTemplate =
        @"NSTouchBarTextBoldTemplate";
NSImageName const NSImageNameTouchBarTextBoxTemplate =
        @"NSTouchBarTextBoxTemplate";
NSImageName const NSImageNameTouchBarTextCenterAlignTemplate =
        @"NSTouchBarTextCenterAlignTemplate";
NSImageName const NSImageNameTouchBarTextItalicTemplate =
        @"NSTouchBarTextItalicTemplate";
NSImageName const NSImageNameTouchBarTextJustifiedAlignTemplate =
        @"NSTouchBarTextJustifiedAlignTemplate";
NSImageName const NSImageNameTouchBarTextLeftAlignTemplate =
        @"NSTouchBarTextLeftAlignTemplate";
NSImageName const NSImageNameTouchBarTextListTemplate =
        @"NSTouchBarTextListTemplate";
NSImageName const NSImageNameTouchBarTextRightAlignTemplate =
        @"NSTouchBarTextRightAlignTemplate";
NSImageName const NSImageNameTouchBarTextStrikethroughTemplate =
        @"NSTouchBarTextStrikethroughTemplate";
NSImageName const NSImageNameTouchBarTextUnderlineTemplate =
        @"NSTouchBarTextUnderlineTemplate";
NSImageName const NSImageNameTouchBarUserAddTemplate =
        @"NSTouchBarUserAddTemplate";
NSImageName const NSImageNameTouchBarUserGroupTemplate =
        @"NSTouchBarUserGroupTemplate";
NSImageName const NSImageNameTouchBarUserTemplate =
        @"NSTouchBarUserTemplate";
NSImageName const NSImageNameTouchBarVolumeDownTemplate =
        @"NSTouchBarVolumeDownTemplate";
NSImageName const NSImageNameTouchBarVolumeUpTemplate =
        @"NSTouchBarVolumeUpTemplate";

// Private class used so the context knows the flipped status of a locked image
// 10.4 does something like that - probably for more than just getting the
// flippiness - 10.6 uses some special NSSnapshotBitmapGraphicsContext
@interface NSImageCacheView : NSView {
    BOOL _flipped;
}
- (id) initWithFlipped: (BOOL) flipped;
@end
@implementation NSImageCacheView
- (id) initWithFlipped: (BOOL) flipped {
    if ((self = [super init])) {
        _flipped = flipped;
    }
    return self;
}
- (BOOL) isFlipped {
    return _flipped;
}
@end

@interface NSBundle (NSImageFiles)
- (NSImage *) _imageFromFilesNamed: (NSString *) name;
@end

@interface NSImage (NineParts)
- (BOOL) _drawNinePartInRect: (NSRect) rect
                    fromRect: (NSRect) source
                   operation: (NSCompositingOperation) operation
                    fraction: (CGFloat) fraction;
- (void) _drawPlainInRect: (NSRect) rect
                 fromRect: (NSRect) source
                operation: (NSCompositingOperation) operation
                 fraction: (CGFloat) fraction;
- (void) _drawTiledInRect: (NSRect) rect
                 tileSize: (NSSize) tile
                 fromRect: (NSRect) source
                operation: (NSCompositingOperation) operation
                 fraction: (CGFloat) fraction
                  flipped: (BOOL) flipped;
@end

@interface NSApplication (BundleIcon)
- (NSImage *) _bundleApplicationIconImage;
@end

@interface NSImage ()
- (BOOL) _hasAppearanceVariants;
- (NSArray *) _representationsForCurrentAppearance;
- (BOOL) _hasResolutionVariantsOnly;
+ (NSImage *) _drawnTemplateNamed: (NSString *) name;
- (NSDictionary *) _scaleHint: (CGFloat) scale;
- (BOOL) _focusBitmapHasNoAlphaForOldPrograms;
@end

static NSSize destinationScale(NSGraphicsContext *context, NSDictionary *hints);

@implementation NSImage

+ (BOOL) supportsSecureCoding {
    return YES;
}

+ (NSArray *) imageFileTypes {
    return [self imageUnfilteredFileTypes];
}

+ (NSArray *) imageTypes {
    return [NSImageRep imageTypes];
}

+ (NSArray *) imageUnfilteredTypes {
    return [self imageTypes];
}

+ (NSArray *) imageUnfilteredFileTypes {
    NSMutableArray *result = [NSMutableArray array];
    NSArray *allClasses = [NSImageRep registeredImageRepClasses];
    int i, count = [allClasses count];

    for (i = 0; i < count; i++)
        [result addObjectsFromArray: [[allClasses objectAtIndex: i]
                                             imageUnfilteredFileTypes]];

    return result;
}

+ (NSArray *) imagePasteboardTypes {
    return [self imageUnfilteredPasteboardTypes];
}

+ (NSArray *) imageUnfilteredPasteboardTypes {
    NSMutableArray *result = [NSMutableArray array];
    NSArray *allClasses = [NSImageRep registeredImageRepClasses];
    int i, count = [allClasses count];

    for (i = 0; i < count; i++)
        [result addObjectsFromArray: [[allClasses objectAtIndex: i]
                                             imageUnfilteredPasteboardTypes]];

    return result;
}

+ (BOOL) canInitWithPasteboard: (NSPasteboard *) pasteboard {
    NSString *available = [pasteboard
            availableTypeFromArray: [self imageUnfilteredPasteboardTypes]];

    return (available != nil) ? YES : NO;
}

+ (NSArray *) _checkBundles {
    return [NSArray
            arrayWithObjects: [NSBundle
                                      mainBundle], // Check the main bundle
                                                   // first according to the doc
                              [NSBundle bundleForClass: self], nil];
}

+ (NSMutableDictionary *) allImages {
    NSMutableDictionary *result = [[[NSThread currentThread] threadDictionary]
            objectForKey: @"__allImages"];

    if (result == nil) {
        result = [NSMutableDictionary dictionary];
        [[[NSThread currentThread] threadDictionary] setObject: result
                                                        forKey: @"__allImages"];
    }

    return result;
}

+ imageNamed: (NSString *) name {
    if (name == nil)
        return nil;

    // The application icon is the icon of the main bundle. Setting the application icon image does not
    // change it (observed on macOS 10.14.4 and 26.7.3, tests/appkit-application-icon-image.m).
    if ([name isEqualToString: NSImageNameApplicationIcon] && NSApp != nil) {
        NSImage *icon = [NSApp _bundleApplicationIconImage];
        if (icon != nil)
            return icon;
    }

    NSImage *image = [[self allImages] objectForKey: name];
    if (image == nil) {
        NSArray *bundles = [self _checkBundles];
        int i, count = [bundles count];

        for (i = 0; i < count; i++) {
            NSBundle *bundle = [bundles objectAtIndex: i];
            image = [bundle _imageFromFilesNamed: name];
            if (image) {
                [image setName: name];
                // Images whose name ends in "Template" are template images.
                // So are the default state images of menu items.
                if ([name hasSuffix: @"Template"] || [name isEqualToString: @"NSMenuCheckmark"] ||
                    [name isEqualToString: @"NSMenuMixedState"])
                    [image setTemplate: YES];
                break;
            }
        }
    }
    // Then the image sets of the bundles' asset catalogs.
    if (image == nil) {
        for (NSBundle *bundle in [self _checkBundles]) {
            image = [[NSAssetCatalog catalogForBundle: bundle] imageNamed: name];
            if (image != nil) {
                [image setName: name];
                break;
            }
        }
    }

    if (image == nil)
        image = [self _drawnTemplateNamed: name];
    if (image == nil)
        image = NSImageSystemTemplateNamed(name);

    // Private system image name: the icon of an executable file, which is the workspace's icon for the Unix
    // executable type, looked up when first asked for and kept, so the same image comes back every time.
    // Provenance: the name was seen at run time, in an application's own assertion text and in our imageNamed:
    // log; the behaviour is inferred from the name and the public executable-file icon (tier: name only).
    if (image == nil && [name isEqualToString: @"NSExecutableBinary"]) {
        static NSImage *executableBinaryIcon;
        @synchronized([NSImage class]) {
            if (executableBinaryIcon == nil)
                executableBinaryIcon = [[[NSWorkspace sharedWorkspace] iconForFileType: @"public.unix-executable"] retain];
            image = executableBinaryIcon;
        }
    }

    // Cocoa AppKit always returns the same shared cached image
    return image;
}

// The Add and Remove template images have no artwork installed with AppKit, so they are drawn: a plus in an
// 18 x 16 image and a minus in an 18 x 4 image (the sizes of the named images on macOS 26.7.3), both template images.
// Test: tests/appkit-add-remove-template-images.m
static void drawAddRemoveTemplate(NSSize size, BOOL add) {
    NSBezierPath *path = [NSBezierPath bezierPath];
    CGFloat middleY = size.height / 2;

    [path setLineWidth: 2.0];
    [path moveToPoint: NSMakePoint(2.0, middleY)];
    [path lineToPoint: NSMakePoint(size.width - 2.0, middleY)];
    if (add) {
        [path moveToPoint: NSMakePoint(size.width / 2, 1.0)];
        [path lineToPoint: NSMakePoint(size.width / 2, size.height - 1.0)];
    }
    [[NSColor blackColor] setStroke];
    [path stroke];
}

+ (NSImage *) _drawnTemplateNamed: (NSString *) name {
    BOOL add = [name isEqualToString: NSImageNameAddTemplate];

    if (!add && ![name isEqualToString: NSImageNameRemoveTemplate])
        return nil;

    NSSize size = add ? NSMakeSize(18, 16) : NSMakeSize(18, 4);
#if __BLOCKS__
    NSImage *image = [self imageWithSize: size
                                 flipped: NO
                          drawingHandler: ^BOOL(NSRect rect) {
        drawAddRemoveTemplate(size, add);
        return YES;
    }];
#else
    // drawn once, at the size of the image
    NSImage *image = [[[self alloc] initWithSize: size] autorelease];
    [image lockFocus];
    drawAddRemoveTemplate(size, add);
    [image unlockFocus];
#endif /* __BLOCKS__ */

    [image setTemplate: YES];
    [image setName: name];
    return image;
}

// An image archived by name stands for the image of that name again. Any other image is
// archived as a TIFF of all its representations.
- (void) encodeWithCoder: (NSCoder *) coder {
    if ([coder allowsKeyedCoding]) {
        if (NS_EXTRA(NSImage, self)->_locale == nil && _name != nil && [NSImage imageNamed: _name] != nil) {
            [coder encodeObject: _name forKey: @"NSName"];
            return;
        }
        NSData *tiff = [self TIFFRepresentation];
        if (tiff != nil)
            [coder encodeBytes: [tiff bytes] length: [tiff length] forKey: @"NSTIFFRepresentation"];
        [coder encodeInt: 0 forKey: @"NSInternalLayoutDirection"];
        // The size is stored when it is not the one of the representations
        if (!NSEqualSizes(_size, NSZeroSize))
            [coder encodeSize: _size forKey: @"NSImageExplicitSize"];
        // Private key (ours, not an Apple archive key): keeps -_isSymbolImage across a round trip.
        if (NS_EXTRA(NSImage, self)->_symbolName != nil)
            [coder encodeObject: NS_EXTRA(NSImage, self)->_symbolName forKey: @"DarlingSymbolName"];
        if (NS_EXTRA(NSImage, self)->_locale != nil)
            [coder encodeObject: NS_EXTRA(NSImage, self)->_locale forKey: @"DarlingImageLocale"];
        return;
    }
    NSUnimplementedMethod();
}

- initWithCoder: (NSCoder *) coder {
    if ([coder allowsKeyedCoding]) {
        NSKeyedUnarchiver *keyed = (NSKeyedUnarchiver *) coder;
        NSUInteger length;

        if ([keyed containsValueForKey: @"NSName"] && ![keyed containsValueForKey: @"NSTIFFRepresentation"]) {
            NSString *name = [keyed decodeObjectForKey: @"NSName"];
            NSImage *named = name != nil ? [NSImage imageNamed: name] : nil;
            if (named != nil) {
                [self release];
                return [named retain];
            }
        }

        const unsigned char *tiff =
                [keyed decodeBytesForKey: @"NSTIFFRepresentation"
                          returnedLength: &length];

        if (tiff == NULL) {
            [self release];
            return nil;
        }

        // The data of an image with several representations holds all of them
        NSArray *reps = [NSBitmapImageRep imageRepsWithData: [NSData dataWithBytes: tiff length: length]];
        if ([reps count] == 0) {
            [self release];
            return nil;
        }

        _name = nil;
        _size = NSMakeSize(0, 0);
        NS_EXTRA(NSImage, self)->_representations = [NSMutableArray new];

        [NS_EXTRA(NSImage, self)->_representations addObjectsFromArray: reps];
        if ([keyed containsValueForKey: @"NSImageExplicitSize"])
            _size = [keyed decodeSizeForKey: @"NSImageExplicitSize"];
        if ([keyed containsValueForKey: @"DarlingSymbolName"])
            NS_EXTRA(NSImage, self)->_symbolName = [[keyed decodeObjectOfClass: [NSString class] forKey: @"DarlingSymbolName"] copy];
        NS_EXTRA(NSImage, self)->_locale = [[keyed decodeObjectOfClass: [NSLocale class] forKey: @"DarlingImageLocale"] copy];
    } else {
        NSInteger version = [coder versionForClassName: @"NSImage"];

        NS_EXTRA(NSImage, self)->_representations = [NSMutableArray new];

        if (version >= 17) {
            // Layouts as recorded from Mac archives: the name, a byte per flag (12 bytes up to
            // version 44, 13 at 45, 14 at 46, 15 at 47 and 14 from 48 on), an explicit size when
            // flag byte 2 is set, a short, then for each of that many representations a byte and
            // the representation, then the background colour and the delegate.
            _name = [[coder decodeObject] retain];

            int count = version <= 44 ? 12 : version == 45 ? 13 : version == 46 ? 14 : version == 47 ? 15 : 14;
            char flags[16] = { 0 };
            // An image that is archived by name (one of the first two bytes set) has nothing
            // else but those two bytes; it stands for the named image.
            for (int i = 0; i < 2; i++) {
                [coder decodeValuesOfObjCTypes: "c", &flags[i]];
            }
            if (flags[0] || flags[1]) {
                NSImage *named = [NSImage imageNamed: _name];

                if (named != nil && named != self) {
                    [self release];
                    return [named retain];
                }
                return self;
            }

            // Only the first four bytes are read when the fourth selects the shorter layout.
            for (int i = 2; i < 4; i++) {
                [coder decodeValuesOfObjCTypes: "c", &flags[i]];
            }

            if (flags[3]) {
                // A shorter layout follows the first four bytes: the explicit size when byte 2
                // is set, a rectangle-like pair of floats and one object (of unknown meaning,
                // read and dropped).
                float unknownFloats[2];
                if (flags[2]) {
                    float width, height;
                    [coder decodeValuesOfObjCTypes: "ff", &width, &height];
                    _size = NSMakeSize(width, height);
                }
                [coder decodeValuesOfObjCTypes: "ff", &unknownFloats[0], &unknownFloats[1]];
                [coder decodeObject];
                return self;
            }

            for (int i = 4; i < count; i++) {
                [coder decodeValuesOfObjCTypes: "c", &flags[i]];
            }

            if (flags[2]) {
                float width, height;
                [coder decodeValuesOfObjCTypes: "ff", &width, &height];
                _size = NSMakeSize(width, height);
            }

            // The bytes are the image's flag word, one byte per bit: scales when resized (4),
            // data retained (5), cached separately (6), uses EPS on resolution mismatch (7),
            // prefers colour match (8), matches on multiple resolution (9) and flipped (12, from
            // version 45). Bytes 0, 1, 10, 11, 13 and 14 have unknown meaning.
            NS_EXTRA(NSImage, self)->_scalesWhenResized = flags[4] != 0;
            NS_EXTRA(NSImage, self)->_isDataRetained = flags[5] != 0;
            NS_EXTRA(NSImage, self)->_isCachedSeparately = flags[6] != 0;
            NS_EXTRA(NSImage, self)->_usesEPSOnResolutionMismatch = flags[7] != 0;
            NS_EXTRA(NSImage, self)->_prefersColorMatch = flags[8] != 0;
            NS_EXTRA(NSImage, self)->_matchesOnMultipleResolution = flags[9] != 0;
            NS_EXTRA(NSImage, self)->_isFlipped = count > 12 && flags[12] != 0;

            short repCount;
            [coder decodeValueOfObjCType: @encode(short) at: &repCount];
            for (int i = 0; i < repCount; i++) {
                char unknownByte;
                [coder decodeValueOfObjCType: @encode(char) at: &unknownByte];
                id rep = [coder decodeObject];
                if ([rep isKindOfClass: [NSImageRep class]]) {
                    [NS_EXTRA(NSImage, self)->_representations addObject: rep];
                }
            }

            NS_EXTRA(NSImage, self)->_backgroundColor = [[coder decodeObject] retain];
            NS_EXTRA(NSImage, self)->_delegate = [coder decodeObject];
        } else {
            // Up to version 16: a short and the name as one call, a short, and from version 3
            // two objects (version 2: a NeXT colour and one object). What the shorts and the
            // objects mean is unknown beyond the name; objects that are representations are kept.
            short unknownShort1, unknownShort2;
            char *name = NULL;

            [coder decodeValuesOfObjCTypes: "s*", &unknownShort1, &name];
            if (name != NULL) {
                _name = [[NSString alloc] initWithBytesNoCopy: name
                                                       length: strlen(name)
                                                     encoding: NSNEXTSTEPStringEncoding
                                                 freeWhenDone: YES];
            }
            [coder decodeValueOfObjCType: @encode(short) at: &unknownShort2];

            if (version == 2) {
                [coder decodeNXColor];
                id rep = [coder decodeObject];
                if ([rep isKindOfClass: [NSImageRep class]]) {
                    [NS_EXTRA(NSImage, self)->_representations addObject: rep];
                }
            } else if (version >= 3) {
                id first = [coder decodeObject];
                id second = [coder decodeObject];
                if ([first isKindOfClass: [NSImageRep class]]) {
                    [NS_EXTRA(NSImage, self)->_representations addObject: first];
                }
                if ([second isKindOfClass: [NSImageRep class]]) {
                    [NS_EXTRA(NSImage, self)->_representations addObject: second];
                }
            }
        }
    }
    return self;
}

#if __BLOCKS__
+ (instancetype) imageWithSize: (NSSize) size
                       flipped: (BOOL) flipped
                drawingHandler: (BOOL (^)(NSRect)) handler {
    NSCustomImageRep *rep = [[[NSCustomImageRep alloc]
            initWithSize: size flipped: flipped drawingHandler: handler]
            autorelease];
    if (rep == nil)
        return nil;
    NSImage *image = [[[self alloc] initWithSize: size] autorelease];
    [image addRepresentation: rep];
    return image;
}

// Private selector, seen missing as a runtime exception in Darling (Terminal). Black-box observation, macOS 26.7.3: the
// type encoding is @40@0:8{CGSize=dd}16@?32; the image has one NSCustomImageRep, runs the handler when drawn, not before, and not
// flipped. Test: tests/appkit-nsimage-nowin-selectors.m
+ (instancetype) imageWithSize: (NSSize) size
                   drawHandler: (BOOL (^)(NSRect)) handler {
    return [self imageWithSize: size flipped: NO drawingHandler: handler];
}
#endif /* __BLOCKS__ */

// QUIRK: Xcode's DVTIcon creates menu images with this private initializer (darlinghq/darling#1733). The
// argument is an IconServices ISIcon, which Darling cannot render, so it is never asked for an image. Observed
// at run time: the argument is an ISBundleIcon with -url (NSURL, always Xcode.app) and -type (NSString, a UTI
// such as com.apple.xcode.project). The workspace icon of that type stands in, else that of an existing file
// URL; an icon with neither gives a blank image, as callers only need a non-nil image of a plausible size.
- initWithISIcon: icon {
    NSImage *stand = nil;
    NSWorkspace *workspace = [NSWorkspace sharedWorkspace];
    if ([icon respondsToSelector: @selector(type)]) {
        NSString *type = [icon performSelector: @selector(type)];
        if ([type isKindOfClass: [NSString class]] && [type length] > 0)
            stand = [workspace iconForFileType: type];
    }
    if (stand == nil && [icon respondsToSelector: @selector(url)]) {
        NSURL *url = [icon performSelector: @selector(url)];
        if ([url isKindOfClass: [NSURL class]] && [url isFileURL] &&
            [[NSFileManager defaultManager] fileExistsAtPath: [url path]])
            stand = [workspace iconForFile: [url path]];
    }
    if (stand != nil) {
        [self release];
        return [stand copy];
    }
    return [self initWithSize: NSMakeSize(32, 32)];
}

- initWithSize: (NSSize) size {
    _name = nil;
    _size = size;
    NS_EXTRA(NSImage, self)->_representations = [NSMutableArray new];
    // Representation selection for a destination matches on multiple resolutions by default
    NS_EXTRA(NSImage, self)->_matchesOnMultipleResolution = YES;
    return self;
}

- init {
    return [self initWithSize: NSMakeSize(0, 0)];
}

// Not in the public headers: wraps a single representation in a new image.
- initWithImageRep: (NSImageRep *) rep {
    if (rep == nil) {
        [self release];
        return nil;
    }
    self = [self initWithSize: [rep size]];
    [self addRepresentation: rep];
    return self;
}

// The image of an icon of Icon Services is 32 points, with a representation for each size that the icon can be drawn
// at; no icon fails an assertion. Black-box observation on macOS 26.7.3. Test: appkit-image-iconref.
- initWithIconRef: (struct OpaqueIconRef *) iconRef {
    NSParameterAssert(iconRef != NULL);

    // The icon family of all the data holds the larger sizes as PNG images, named by their type.
    static const struct {
        char type[5];
        unsigned points;
    } pictures[] = { { "ic11", 16 }, { "ic12", 32 }, { "ic07", 128 }, { "ic13", 128 },
                     { "ic08", 256 }, { "ic14", 256 }, { "ic09", 512 }, { "ic10", 512 } };
    IconFamilyHandle family = NULL;
    if (IconRefToIconFamily(iconRef, kSelectorAllAvailableData, &family) != noErr) {
        [self release];
        return nil;
    }
    self = [self initWithSize: NSMakeSize(32, 32)];

    const uint8_t *bytes = (const uint8_t *) *family;
    size_t length = GetHandleSize((Handle) family);
    size_t offset = 8;
    while (offset + 8 <= length) {
        size_t chunk = ((size_t) bytes[offset + 4] << 24) | ((size_t) bytes[offset + 5] << 16) |
                       ((size_t) bytes[offset + 6] << 8) | bytes[offset + 7];
        if (chunk < 8 || chunk > length - offset)
            break;
        for (size_t i = 0; i < sizeof(pictures) / sizeof(pictures[0]); i++) {
            if (memcmp(bytes + offset, pictures[i].type, 4) != 0)
                continue;
            NSData *data = [NSData dataWithBytes: bytes + offset + 8 length: chunk - 8];
            NSBitmapImageRep *rep = [NSBitmapImageRep imageRepWithData: data];
            if (rep != nil) {
                [rep setSize: NSMakeSize(pictures[i].points, pictures[i].points)];
                [self addRepresentation: rep];
            }
        }
        offset += chunk;
    }
    DisposeHandle((Handle) family);

    if ([[self representations] count] == 0) {
        [self release];
        return nil;
    }
    return self;
}

- initWithData: (NSData *) data {
    Class repClass = [NSImageRep imageRepClassForData: data];
    NSArray *reps = nil;

    if ([repClass respondsToSelector: @selector(imageRepsWithData:)])
        reps = [repClass performSelector: @selector(imageRepsWithData:)
                              withObject: data];
    else if ([repClass respondsToSelector: @selector(imageRepWithData:)]) {
        NSImageRep *rep =
                [repClass performSelector: @selector(imageRepWithData:)
                               withObject: data];

        if (rep != nil)
            reps = [NSArray arrayWithObject: rep];
    }

    if ([reps count] == 0) {
        [self release];
        return nil;
    }

    _name = nil;
    _size = NSMakeSize(0, 0);
    NS_EXTRA(NSImage, self)->_representations = [NSMutableArray new];

    [NS_EXTRA(NSImage, self)->_representations addObjectsFromArray: reps];

    return self;
}

// The bitmap decoders keep the pixels as stored and do not apply an orientation tag, so there is
// nothing to ignore.
- initWithDataIgnoringOrientation: (NSData *) data {
    return [self initWithData: data];
}

- initWithContentsOfFile: (NSString *) path {
    NSArray *reps = [NSImageRep imageRepsWithContentsOfFile: path];

    if ([reps count] == 0) {
        [self release];
        return nil;
    }

    _name = nil;
    _size = NSMakeSize(0, 0);
    NS_EXTRA(NSImage, self)->_representations = [NSMutableArray new];

    [NS_EXTRA(NSImage, self)->_representations addObjectsFromArray: reps];

    // "name@2x.png" has two pixels for each point.
    NSString *name = [[path lastPathComponent] stringByDeletingPathExtension];
    CGFloat scale = [name hasSuffix: @"@2x"] ? 2 : [name hasSuffix: @"@3x"] ? 3 : 1;
    if (scale > 1) {
        for (NSImageRep *rep in reps) {
            if ([rep isKindOfClass: [NSBitmapImageRep class]])
                [rep setSize: NSMakeSize([rep pixelsWide] / scale, [rep pixelsHigh] / scale)];
        }
    }

    return self;
}

- initWithContentsOfURL: (NSURL *) url {
    NSData *data = [NSData dataWithContentsOfURL: url];

    if (data == nil) {
        [self release];
        return nil;
    }

    return [self initWithData: data];
}

- initWithCGImage: (CGImageRef) cgImage size: (NSSize) size; {
    if (self = [self initWithSize: size]) {
        NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc]
                initWithCGImage: cgImage] autorelease];
        if (rep != nil)
            [NS_EXTRA(NSImage, self)->_representations addObject: rep];
    }
    return self;
}

- (CGImageRef) CGImageForProposedRect: (NSRect *) proposedDestRect
                              context: (NSGraphicsContext *) context
                                hints: (NSDictionary *) hints
{
    NSSize size = (proposedDestRect != NULL) ? proposedDestRect->size : [self size];
    if (!(size.width > 0 && size.height > 0 && isfinite(size.width) && isfinite(size.height)))
        return NULL;
    // The rect is in the coordinates of the context or of the transform hint, and the image gets their pixels.
    // Without both it has a pixel for each point (macOS takes the scale of the screen).
    NSSize scale = context != nil || [hints objectForKey: NSImageHintCTM] != nil ? destinationScale(context, hints)
                                                                                 : NSMakeSize(1, 1);
    size_t width = ceil(size.width * scale.width - 1e-6), height = ceil(size.height * scale.height - 1e-6);

    CGColorSpaceRef colorSpace = CGColorSpaceCreateDeviceRGB();
    // An explicit byte order: Onyx2D stores the default order as ABGR, unlike Apple's RGBA.
    CGContextRef bitmap = CGBitmapContextCreate(NULL, width, height, 8, width * 4,
            colorSpace, kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(colorSpace);
    if (bitmap == NULL)
        return NULL;
    CGContextClearRect(bitmap, CGRectMake(0, 0, width, height));
    CGContextScaleCTM(bitmap, width / size.width, height / size.height);

    // The thread dictionary may be the only owner of the current context.
    NSGraphicsContext *previous = [[NSGraphicsContext currentContext] retain];
    [NSGraphicsContext setCurrentContext:
            [NSGraphicsContext graphicsContextWithGraphicsPort: bitmap flipped: NO]];
    [self drawInRect: NSMakeRect(0, 0, size.width, size.height)
            fromRect: NSZeroRect
           operation: NSCompositeSourceOver
            fraction: 1.0];
    [NSGraphicsContext setCurrentContext: previous];
    [previous release];
    CGImageRef image = CGBitmapContextCreateImage(bitmap);
    CGContextRelease(bitmap);

    // The caller doesn't own the result.
    return (CGImageRef) [(id) image autorelease];
}

- initWithPasteboard: (NSPasteboard *) pasteboard {

    NSString *available =
            [pasteboard availableTypeFromArray:
                                [[self class] imageUnfilteredPasteboardTypes]];
    NSData *data = [pasteboard dataForType: available];
    if (data == nil) {
        [self release];
        return nil;
    }
    return [self initWithData: data];
}

#pragma mark NSPasteboardWriting, NSPasteboardReading

- (NSArray<NSPasteboardType> *) writableTypesForPasteboard: (NSPasteboard *) pasteboard {
    return [NSArray arrayWithObject: NSPasteboardTypeTIFF];
}

- (id) pasteboardPropertyListForType: (NSPasteboardType) type {
    if (!NSPasteboardTypeConformsTo(type, NSPasteboardTypeTIFF))
        return nil;
    return [self TIFFRepresentation];
}

+ (NSArray<NSPasteboardType> *) readableTypesForPasteboard: (NSPasteboard *) pasteboard {
    NSMutableArray *types = [NSMutableArray arrayWithObjects: NSPasteboardTypeTIFF, NSPasteboardTypePNG,
                                                              NSPasteboardTypePDF, nil];
    for (NSPasteboardType type in NSPasteboardCanonicalTypes([self imageUnfilteredPasteboardTypes])) {
        if (![types containsObject: type])
            [types addObject: type];
    }
    return types;
}

- (id) initWithPasteboardPropertyList: (id) propertyList ofType: (NSPasteboardType) type {
    if (![propertyList isKindOfClass: [NSData class]]) {
        [self release];
        return nil;
    }
    return [self initWithData: propertyList];
}

- initByReferencingFile: (NSString *) path {
    return [self initWithContentsOfFile: path];
}

- initByReferencingURL: (NSURL *) url {
    // Better than nothing
    return [self initWithContentsOfURL: url];
}

- (void) dealloc {
    [_name release];
    [NS_EXTRA(NSImage, self)->_backgroundColor release];
    [NS_EXTRA(NSImage, self)->_representations release];
    [NS_EXTRA(NSImage, self)->_accessibilityDescription release];
    [NS_EXTRA(NSImage, self)->_locale release];
    [NS_EXTRA(NSImage, self)->_symbolConfiguration release];
    [NS_EXTRA(NSImage, self)->_symbolName release];
    [NS_EXTRA(NSImage, self)->_catalogSymbolSource release];
    [NS_EXTRA(NSImage, self)->_scaledRepCache release];
    [NS_EXTRA(NSImage, self)->_drawingHandlerRepCache release];
    [NS_EXTRA(NSImage, self)->_focusSnapshot release];
    NS_EXTRA_FREE(NSImage, self);
    [super dealloc];
}

- copyWithZone: (NSZone *) zone {
    NSImage *result = NSCopyObject(self, 0, zone);
    NS_EXTRA_COPY(NSImage, result, self);

    result->_name = [_name copy];
    NS_EXTRA(NSImage, result)->_locale = [NS_EXTRA(NSImage, self)->_locale copy];
    NS_EXTRA(NSImage, result)->_backgroundColor = [NS_EXTRA(NSImage, self)->_backgroundColor copy];
    NS_EXTRA(NSImage, result)->_representations = [NS_EXTRA(NSImage, self)->_representations mutableCopy];
    NS_EXTRA(NSImage, result)->_accessibilityDescription = [NS_EXTRA(NSImage, self)->_accessibilityDescription copy];
    NS_EXTRA(NSImage, result)->_symbolConfiguration = [NS_EXTRA(NSImage, self)->_symbolConfiguration retain];
    NS_EXTRA(NSImage, result)->_symbolName = [NS_EXTRA(NSImage, self)->_symbolName copy];
    NS_EXTRA(NSImage, result)->_catalogSymbolSource = [NS_EXTRA(NSImage, self)->_catalogSymbolSource retain];
    NS_EXTRA(NSImage, result)->_scaledRepCache = nil;
    NS_EXTRA(NSImage, result)->_drawingHandlerRepCache = nil;

    return result;
}

// Only a symbol image can look different in another language, so any other is returned as it is. The catalog reader has no
// renditions for a language: the locale is kept, and the picture stays the same.
- (NSImage *) imageWithLocale: (NSLocale *) locale {
    if (NS_EXTRA(NSImage, self)->_symbolName == nil)
        return self;
    NSImage *result = [[self copy] autorelease];
    [NS_EXTRA(NSImage, result)->_locale release];
    NS_EXTRA(NSImage, result)->_locale = [locale copy];
    return result;
}

- (NSLocale *) locale {
    return NS_EXTRA(NSImage, self)->_locale;
}

- (NSString *) name {
    return _name;
}

- (NSSize) size {
    if (_size.width == 0.0 && _size.height == 0.0) {
        int i, count = [NS_EXTRA(NSImage, self)->_representations count];
        NSSize largestSize = NSMakeSize(0, 0);

        for (i = 0; i < count; i++) {
            NSImageRep *check = [NS_EXTRA(NSImage, self)->_representations objectAtIndex: i];
            NSSize checkSize = [check size];

            if (checkSize.width * checkSize.height >
                largestSize.width * largestSize.height)
                largestSize = checkSize;
        }

        return largestSize;
    }

    return _size;
}

- (NSRect) alignmentRect {
    if (NS_EXTRA(NSImage, self)->_hasCustomAlignmentRect)
        return NS_EXTRA(NSImage, self)->_alignmentRect;

    NSSize size = [self size];
    return NSMakeRect(0, 0, size.width, size.height);
}

- (void) setAlignmentRect: (NSRect) rect {
    NS_EXTRA(NSImage, self)->_alignmentRect = rect;
    NS_EXTRA(NSImage, self)->_hasCustomAlignmentRect = YES;
}

- (NSColor *) backgroundColor {
    return NS_EXTRA(NSImage, self)->_backgroundColor;
}

- (BOOL) isFlipped {
    return NS_EXTRA(NSImage, self)->_isFlipped;
}

- (BOOL) isTemplate {
    return NS_EXTRA(NSImage, self)->_isTemplate;
}

- (BOOL) scalesWhenResized {
    return NS_EXTRA(NSImage, self)->_scalesWhenResized;
}

- (BOOL) matchesOnMultipleResolution {
    return NS_EXTRA(NSImage, self)->_matchesOnMultipleResolution;
}

- (BOOL) usesEPSOnResolutionMismatch {
    return NS_EXTRA(NSImage, self)->_usesEPSOnResolutionMismatch;
}

- (BOOL) prefersColorMatch {
    return NS_EXTRA(NSImage, self)->_prefersColorMatch;
}

- (NSImageCacheMode) cacheMode {
    return NS_EXTRA(NSImage, self)->_cacheMode;
}

- (BOOL) isCachedSeparately {
    return NS_EXTRA(NSImage, self)->_isCachedSeparately;
}

- (BOOL) cacheDepthMatchesImageDepth {
    return NS_EXTRA(NSImage, self)->_cacheDepthMatchesImageDepth;
}

- (BOOL) isDataRetained {
    return NS_EXTRA(NSImage, self)->_isDataRetained;
}

- delegate {
    return NS_EXTRA(NSImage, self)->_delegate;
}

- (BOOL) setName: (NSString *) name {
    if (_name != nil && [[NSImage allImages] objectForKey: _name] == self)
        [[NSImage allImages] removeObjectForKey: _name];

    name = [name copy];
    [_name release];
    _name = name;

    if (_name == nil)
        return YES; // a nil name takes the image out of the name registry

    if ([[NSImage allImages] objectForKey: _name] != nil)
        return NO;

    [[NSImage allImages] setObject: self forKey: _name];
    return YES;
}

- (void) setSize: (NSSize) size {
    _size = size;
    [self recache];
}

- (void) setBackgroundColor: (NSColor *) value {
    [NS_EXTRA(NSImage, self)->_drawingHandlerRepCache removeAllObjects];
    value = [value copy];
    [NS_EXTRA(NSImage, self)->_backgroundColor release];
    NS_EXTRA(NSImage, self)->_backgroundColor = value;
}

- (void) setFlipped: (BOOL) value {
    [NS_EXTRA(NSImage, self)->_drawingHandlerRepCache removeAllObjects];
    NS_EXTRA(NSImage, self)->_isFlipped = value;
}

- (void) setTemplate: (BOOL) value {
    NS_EXTRA(NSImage, self)->_isTemplate = value;
}

- (void) setScalesWhenResized: (BOOL) value {
    NS_EXTRA(NSImage, self)->_scalesWhenResized = value;
}

- (BOOL) matchesOnlyOnBestFittingAxis {
    return NS_EXTRA(NSImage, self)->_matchesOnlyOnBestFittingAxis;
}

- (void) setMatchesOnlyOnBestFittingAxis: (BOOL) value {
    NS_EXTRA(NSImage, self)->_matchesOnlyOnBestFittingAxis = value;
}

- (void) setMatchesOnMultipleResolution: (BOOL) value {
    NS_EXTRA(NSImage, self)->_matchesOnMultipleResolution = value;
}

- (void) setUsesEPSOnResolutionMismatch: (BOOL) value {
    NS_EXTRA(NSImage, self)->_usesEPSOnResolutionMismatch = value;
}

- (void) setPrefersColorMatch: (BOOL) value {
    NS_EXTRA(NSImage, self)->_prefersColorMatch = value;
}

- (void) setCacheMode: (NSImageCacheMode) value {
    [NS_EXTRA(NSImage, self)->_drawingHandlerRepCache removeAllObjects];
    NS_EXTRA(NSImage, self)->_cacheMode = value;
}

- (void) setCachedSeparately: (BOOL) value {
    NS_EXTRA(NSImage, self)->_isCachedSeparately = value;
}

- (void) setCacheDepthMatchesImageDepth: (BOOL) value {
    NS_EXTRA(NSImage, self)->_cacheDepthMatchesImageDepth = value;
}

- (void) setDataRetained: (BOOL) value {
    NS_EXTRA(NSImage, self)->_isDataRetained = value;
}

- (void) setDelegate: delegate {
    NS_EXTRA(NSImage, self)->_delegate = delegate;
}

// An image can be drawn unless every one of its representations is an empty bitmap. An image
// with no representations at all is valid (there is nothing that failed).
- (BOOL) isValid {
    NSArray *reps = NS_EXTRA(NSImage, self)->_representations;
    if ([reps count] == 0)
        return YES;
    for (NSImageRep *rep in reps) {
        if (![rep isKindOfClass: [NSBitmapImageRep class]] || [rep pixelsWide] > 0 || [rep pixelsHigh] > 0)
            return YES;
    }
    return NO;
}

- (NSArray *) representations {
    return NS_EXTRA(NSImage, self)->_representations;
}

- (void) addRepresentation: (NSImageRep *) representation {
    if (representation != nil) {
        [NS_EXTRA(NSImage, self)->_representations addObject: representation];
        [NS_EXTRA(NSImage, self)->_drawingHandlerRepCache removeAllObjects];
        [NS_EXTRA(NSImage, self)->_scaledRepCache removeAllObjects];
    }
}

- (void) addRepresentations: (NSArray *) array {
    int i, count = [array count];

    for (i = 0; i < count; i++)
        [self addRepresentation: [array objectAtIndex: i]];
}

- (void) removeRepresentation: (NSImageRep *) representation {
    [NS_EXTRA(NSImage, self)->_drawingHandlerRepCache removeAllObjects];
    [NS_EXTRA(NSImage, self)->_representations removeObjectIdenticalTo: representation];
    [NS_EXTRA(NSImage, self)->_scaledRepCache removeAllObjects];
}

- (NSCachedImageRep *) _cachedImageRepCreateIfNeeded {
    int count = [NS_EXTRA(NSImage, self)->_representations count];

    while (--count >= 0) {
        NSCachedImageRep *check = [NS_EXTRA(NSImage, self)->_representations objectAtIndex: count];

        if ([check isKindOfClass: [NSCachedImageRep class]]) {

            if (NS_EXTRA(NSImage, self)->_cacheIsValid)
                return check;

            [NS_EXTRA(NSImage, self)->_representations removeObjectAtIndex: count];
        }
    }

    NSCachedImageRep *cached =
            [[NSCachedImageRep alloc] initWithSize: [self size]
                                             depth: 0
                                          separate: NS_EXTRA(NSImage, self)->_isCachedSeparately
                                             alpha: YES];
    [self addRepresentation: cached];
    [cached release];
    return cached;
}

- (NSImageRep *) _bestUncachedRepresentationForDevice: (NSDictionary *) device {
    NSArray *representations = [self _representationsForCurrentAppearance];
    int i, count = [representations count];

    for (i = 0; i < count; i++) {
        NSImageRep *check = [representations objectAtIndex: i];

        if (![check isKindOfClass: [NSCachedImageRep class]]) {
            return check;
        }
    }

    return nil;
}

- (NSImageRep *)
        _bestUncachedFallbackCachedRepresentationForDevice:
                (NSDictionary *) device
                                                      size: (NSSize) size
{
    // A catalog image with appearance variants: the variant, and of it the scale, that suits the destination.
    // Likewise for representations that differ only in resolution, where the points do not tell them apart.
    if ([self _hasAppearanceVariants] || [self _hasResolutionVariantsOnly])
        return [self bestRepresentationForRect: NSMakeRect(0, 0, ABS(size.width), ABS(size.height))
                                       context: nil
                                         hints: nil];

    int i, count = [NS_EXTRA(NSImage, self)->_representations count];
    NSImageRep *best = nil;

    size.width = ABS(size.width);
    size.height = ABS(size.height);

    for (i = 0; i < count; i++) {
        NSImageRep *check = [NS_EXTRA(NSImage, self)->_representations objectAtIndex: i];

        if (![check isKindOfClass: [NSCachedImageRep class]]) {
            if (best == nil)
                best = check;
            else {
                NSSize checkSize = [check size];
                NSSize bestSize = [best size];
                CGFloat checkArea = checkSize.width * checkSize.height;
                CGFloat bestArea = bestSize.width * bestSize.height;
                CGFloat desiredArea = size.width * size.height;

                // downsampling is better than upsampling
                if (bestArea < desiredArea && checkArea >= desiredArea)
                    best = check;
                // downsampling a closer image is better
                if (checkArea < bestArea && checkArea >= desiredArea)
                    best = check;
                // if we have to upsample, biggest is better
                if (checkArea > bestArea && bestArea < desiredArea)
                    best = check;
            }
        }
    }

    if (best != nil)
        return best;

    for (i = 0; i < count; i++) {
        NSImageRep *check = [NS_EXTRA(NSImage, self)->_representations objectAtIndex: i];

        if ([check isKindOfClass: [NSCachedImageRep class]]) {
            return check;
        }
    }

    return nil;
}

static BOOL isAnimatedBitmapRep(NSImageRep *rep) {
    if (![rep isKindOfClass: [NSBitmapImageRep class]])
        return NO;
    return [[(NSBitmapImageRep *) rep valueForProperty: NSImageFrameCount] unsignedIntegerValue] > 1;
}

- (NSImageRep *) bestRepresentationForDevice: (NSDictionary *) device {
    if (device == nil)
        device = [[NSGraphicsContext currentContext] deviceDescription];

    if ([device objectForKey: NSDeviceIsPrinter] != nil) {
        int i, count = [NS_EXTRA(NSImage, self)->_representations count];

        for (i = 0; i < count; i++) {
            NSImageRep *check = [NS_EXTRA(NSImage, self)->_representations objectAtIndex: i];

            if (![check isKindOfClass: [NSCachedImageRep class]])
                return check;
        }
    }

    if ([device objectForKey: NSDeviceIsScreen] != nil) {
        NSImageRep *uncached =
                [self _bestUncachedRepresentationForDevice: device];
        // A cache would keep the variant of the appearance it was made in, or freeze an animated frame.
        if ([self _hasAppearanceVariants] || isAnimatedBitmapRep(uncached))
            return uncached;
        NSImageCacheMode caching = NS_EXTRA(NSImage, self)->_cacheMode;

        if (caching == NSImageCacheDefault) {
            if ([uncached isKindOfClass: [NSBitmapImageRep class]])
                caching = NSImageCacheBySize;
            else if ([uncached isKindOfClass: [NSPDFImageRep class]])
                caching = NSImageCacheAlways;
            else if ([uncached isKindOfClass: [NSEPSImageRep class]])
                caching = NSImageCacheAlways;
            else if ([uncached isKindOfClass: [NSCustomImageRep class]])
                caching = NSImageCacheAlways;
        }

        switch (caching) {

        case NSImageCacheDefault:
        case NSImageCacheAlways:
            break;

        case NSImageCacheBySize:
            if ([[uncached colorSpaceName]
                        isEqual: [device objectForKey:
                                                 NSDeviceColorSpaceName]]) {
                NSSize size = [self size];

                if ((size.width == [uncached pixelsWide]) &&
                    (size.height == [uncached pixelsHigh])) {
                    int deviceBPS = [[device
                            objectForKey: NSDeviceBitsPerSample] intValue];

                    if (deviceBPS == [uncached bitsPerSample])
                        return uncached;
                }
            }
            break;

        case NSImageCacheNever:
            return uncached;
        }

        NSCachedImageRep *cached = [self _cachedImageRepCreateIfNeeded];

        if (!NS_EXTRA(NSImage, self)->_cacheIsValid) {
            [self lockFocusOnRepresentation: cached];
            BOOL rendered = NO;
            @try {
                NSRect rect;
                rect.origin = NSZeroPoint;
                rect.size = [self size];
                if ([self scalesWhenResized]) {
                    rendered = [self drawRepresentation: uncached inRect: rect];
                } else
                    rendered = [uncached drawAtPoint: rect.origin];
            } @finally {
                [self unlockFocus];
                // Do not leave a partially rendered cache available to other
                // representation-selection paths, including after an exception.
                if (!rendered)
                    [self removeRepresentation: cached];
            }
            NS_EXTRA(NSImage, self)->_cacheIsValid = rendered;
        }

        return NS_EXTRA(NSImage, self)->_cacheIsValid ? cached : uncached;
    }

    return [[self _representationsForCurrentAppearance] lastObject];
}

#pragma mark Representation selection for a destination

// The factor by which a context or a CTM hint scales drawing, per axis.
static NSSize destinationScale(NSGraphicsContext *context, NSDictionary *hints) {
    NSAffineTransform *ctm = [hints objectForKey: NSImageHintCTM];
    if ([ctm isKindOfClass: [NSAffineTransform class]]) {
        NSAffineTransformStruct m = [ctm transformStruct];
        return NSMakeSize(hypot(m.m11, m.m12), hypot(m.m21, m.m22));
    }
    if (context == nil)
        context = [NSGraphicsContext currentContext];
    CGContextRef port = [context graphicsPort];
    if (port == NULL)
        return NSMakeSize(1, 1);
    CGAffineTransform t = CGContextGetUserSpaceToDeviceSpaceTransform(port);
    return NSMakeSize(hypot(t.a, t.b), hypot(t.c, t.d));
}

// A representation that is not made of a fixed number of pixels (a PDF, a drawing handler) reports
// a pixel size of 0 (NSImageRepMatchesDevice).
static BOOL isVectorRep(NSImageRep *rep) {
    return [rep pixelsWide] <= 0 || [rep pixelsHigh] <= 0;
}

// An image of an asset catalog with variants for the dark appearance holds the representations of both, each
// marked with the appearance it is for. It draws the ones of the appearance it is drawn in, so the same image
// follows the view it is in (observed on macOS 26.7.3, test tests/appkit-asset-catalog-appearance.m), while
// -representations lists all of them.
static const char catalogAppearanceKey;

static BOOL appearanceIsDark(NSAppearance *appearance) {
    NSArray *names = [NSArray arrayWithObjects: NSAppearanceNameAqua, NSAppearanceNameDarkAqua, nil];
    return [[appearance bestMatchFromAppearancesWithNames: names] isEqualToString: NSAppearanceNameDarkAqua];
}

- (BOOL) _hasAppearanceVariants {
    for (NSImageRep *rep in NS_EXTRA(NSImage, self)->_representations)
        if (objc_getAssociatedObject(rep, &catalogAppearanceKey) != nil)
            return YES;
    return NO;
}

// Whether there are several bitmaps of one point size and different numbers of pixels, and nothing else to draw.
- (BOOL) _hasResolutionVariantsOnly {
    NSArray *representations = [self _drawableRepresentations];
    if ([representations count] < 2)
        return NO;
    NSImageRep *first = [representations objectAtIndex: 0];
    BOOL differ = NO;
    for (NSImageRep *rep in representations) {
        if (![rep isKindOfClass: [NSBitmapImageRep class]] || !NSEqualSizes([rep size], [first size]))
            return NO;
        differ = differ || [rep pixelsWide] != [first pixelsWide];
    }
    return differ;
}

// The representations without the ones that are for another appearance than the current one.
- (NSArray *) _representationsForCurrentAppearance {
    NSArray *representations = NS_EXTRA(NSImage, self)->_representations;
    if (![self _hasAppearanceVariants])
        return representations;
    BOOL dark = appearanceIsDark([NSAppearance currentDrawingAppearance]);
    NSMutableArray *result = [NSMutableArray array];
    for (NSImageRep *rep in representations) {
        NSNumber *variant = objc_getAssociatedObject(rep, &catalogAppearanceKey);
        if (variant == nil || [variant boolValue] == dark)
            [result addObject: rep];
    }
    return result;
}

// The drawable representations (cached ones only when nothing else exists).
- (NSArray *) _drawableRepresentations {
    NSMutableArray *result = [NSMutableArray array];
    NSArray *representations = [self _representationsForCurrentAppearance];
    for (NSImageRep *rep in representations) {
        if (![rep isKindOfClass: [NSCachedImageRep class]])
            [result addObject: rep];
    }
    if ([result count] == 0)
        [result addObjectsFromArray: representations];
    return result;
}

// The representation with the fewest pixels that still has as many as the destination needs; when
// none has, the one with the most. A representation without a pixel size (a PDF, a drawing
// handler) fits any size, and is the choice when no bitmap has enough pixels. A destination size
// is the rect scaled by the context (or by the CTM hint), whatever -matchesOnMultipleResolution
// says (macOS 10.14.4 and 26.7.3 select the same with it off). With -matchesOnlyOnBestFittingAxis
// only the axis that needs the most pixels is compared (no evidence for that one). The selection
// rule is this implementation's; it is checked against the results of macOS for images with
// representations of one point size and several pixel sizes (MAC-EVIDENCE V615).
- (NSImageRep *) bestRepresentationForRect: (NSRect) rect
                                   context: (NSGraphicsContext *) referenceContext
                                     hints: (NSDictionary<NSImageHintKey, id> *) hints
{
    NSArray *reps = [self _drawableRepresentations];
    if ([reps count] == 0)
        return nil;

    NSSize scale = destinationScale(referenceContext, hints);
    NSSize size = NSIsEmptyRect(rect) ? [self size] : rect.size;
    CGFloat needWide = ceil(ABS(size.width) * scale.width - 1e-6);
    CGFloat needHigh = ceil(ABS(size.height) * scale.height - 1e-6);
    BOOL oneAxis = NS_EXTRA(NSImage, self)->_matchesOnlyOnBestFittingAxis;
    CGFloat needOneAxis = MAX(needWide, needHigh);

    NSImageRep *enough = nil, *largest = nil, *vector = nil;
    CGFloat enoughPixels = 0, largestPixels = 0;
    for (NSImageRep *rep in reps) {
        if (isVectorRep(rep)) {
            if (vector == nil)
                vector = rep;
            continue;
        }
        CGFloat wide = [rep pixelsWide], high = [rep pixelsHigh];
        CGFloat pixels = oneAxis ? MAX(wide, high) : wide * high;
        BOOL fits = oneAxis ? pixels >= needOneAxis : (wide >= needWide && high >= needHigh);
        if (fits && (enough == nil || pixels < enoughPixels)) {
            enough = rep;
            enoughPixels = pixels;
        }
        if (largest == nil || pixels > largestPixels) {
            largest = rep;
            largestPixels = pixels;
        }
    }

    if (enough != nil)
        return enough;
    if (vector != nil)
        return vector;
    return largest;
}

// The scale of a representation: its pixels per point of the image.
static CGFloat repScale(NSImageRep *rep, NSSize imageSize) {
    NSSize repSize = [rep size];
    if (isVectorRep(rep) || repSize.width <= 0)
        return 0;
    return [rep pixelsWide] / repSize.width;
}

- (CGFloat) recommendedLayerContentsScale: (CGFloat) preferredContentsScale {
    CGFloat preferred = MAX(preferredContentsScale, 1.0);
    CGFloat smallestEnough = 0, largest = 0;
    NSSize size = [self size];
    for (NSImageRep *rep in [self _drawableRepresentations]) {
        CGFloat scale = repScale(rep, size);
        if (scale <= 0)
            continue;
        if (scale >= preferred - 1e-6 && (smallestEnough == 0 || scale < smallestEnough))
            smallestEnough = scale;
        if (scale > largest)
            largest = scale;
    }
    if (smallestEnough > 0)
        return smallestEnough;
    // Nothing is as sharp as asked for: the sharpest there is. Only scalable representations (or
    // none) mean any scale will do.
    return largest > 0 ? largest : preferred;
}

// The CGImage of the representation that suits the scale, which is what a CALayer takes as its
// contents.
- (id) layerContentsForContentsScale: (CGFloat) layerContentsScale {
    CGFloat scale = [self recommendedLayerContentsScale: layerContentsScale];
    NSSize size = [self size];

    NSImageRep *rep = [self bestRepresentationForRect: NSMakeRect(0, 0, size.width, size.height)
                                              context: nil
                                                hints: [self _scaleHint: scale]];
    if ([rep isKindOfClass: [NSBitmapImageRep class]] && repScale(rep, size) == scale) {
        CGImageRef image = [(NSBitmapImageRep *) rep CGImage];
        if (image != NULL)
            return (id) image;
    }

    // No bitmap of that scale: the image drawn at it.
    NSRect rect = NSMakeRect(0, 0, ceil(size.width * scale), ceil(size.height * scale));
    return (id) [self CGImageForProposedRect: &rect context: nil hints: nil];
}

- (NSDictionary *) _scaleHint: (CGFloat) scale {
    NSAffineTransform *transform = [NSAffineTransform transform];
    [transform scaleBy: scale];
    return [NSDictionary dictionaryWithObject: transform forKey: NSImageHintCTM];
}

- (BOOL) hitTestRect: (NSRect) testRect
        withImageDestinationRect: (NSRect) imageRect
                         context: (NSGraphicsContext *) context
                           hints: (NSDictionary<NSImageHintKey, id> *) hints
                         flipped: (BOOL) flipped
{
    NSRect area = NSIntersectionRect(testRect, imageRect);
    if (NSIsEmptyRect(area) || NSIsEmptyRect(imageRect))
        return NO;

    NSImageRep *rep = [self bestRepresentationForRect: imageRect context: context hints: hints];
    if (![rep isKindOfClass: [NSBitmapImageRep class]] || ![(NSBitmapImageRep *) rep hasAlpha])
        return YES; // opaque, or not made of pixels: the whole rect is the image

    NSBitmapImageRep *bitmap = (NSBitmapImageRep *) rep;
    NSInteger wide = [bitmap pixelsWide], high = [bitmap pixelsHigh];
    // The pixels of the image under the test rect, columns left to right, rows top to bottom.
    CGFloat left = (NSMinX(area) - NSMinX(imageRect)) / NSWidth(imageRect);
    CGFloat right = (NSMaxX(area) - NSMinX(imageRect)) / NSWidth(imageRect);
    CGFloat top, bottom;
    if (flipped) {
        top = (NSMinY(area) - NSMinY(imageRect)) / NSHeight(imageRect);
        bottom = (NSMaxY(area) - NSMinY(imageRect)) / NSHeight(imageRect);
    } else {
        top = (NSMaxY(imageRect) - NSMaxY(area)) / NSHeight(imageRect);
        bottom = (NSMaxY(imageRect) - NSMinY(area)) / NSHeight(imageRect);
    }
    NSInteger firstColumn = MAX(0, (NSInteger) floor(left * wide));
    NSInteger lastColumn = MIN(wide - 1, (NSInteger) ceil(right * wide) - 1);
    NSInteger firstRow = MAX(0, (NSInteger) floor(top * high));
    NSInteger lastRow = MIN(high - 1, (NSInteger) ceil(bottom * high) - 1);

    // A test rect covering a lot of pixels is sampled, not read pixel by pixel.
    NSInteger stepX = MAX((NSInteger) 1, (lastColumn - firstColumn + 1) / 64);
    NSInteger stepY = MAX((NSInteger) 1, (lastRow - firstRow + 1) / 64);
    for (NSInteger y = firstRow; y <= lastRow; y += stepY) {
        for (NSInteger x = firstColumn; x <= lastColumn; x += stepX) {
            if ([[bitmap colorAtX: x y: y] alphaComponent] > 0)
                return YES;
        }
    }
    return NO;
}

- (void) recache {
    [NS_EXTRA(NSImage, self)->_drawingHandlerRepCache removeAllObjects];
    // This doesn't actually remove the cache, it just marks it as invalid
    // This is important because you can change the size of a drawn image
    // and it doesn't destroy the cache. It is recached next time it is drawn.
    NS_EXTRA(NSImage, self)->_cacheIsValid = NO;

    // The pre-scaled representations are derived from the reps and from
    // -size, so they do not survive this. -setSize: goes through here too.
    [NS_EXTRA(NSImage, self)->_scaledRepCache removeAllObjects];
}

// Images are decoded when they are created, so there is no incremental load to cancel.
- (void) cancelIncrementalLoad {
}

- (NSData *) TIFFRepresentation {
    return [self TIFFRepresentationUsingCompression: NSTIFFCompressionNone
                                             factor: 0.0];
}

- (NSData *) TIFFRepresentationUsingCompression: (NSTIFFCompression) compression
                                         factor: (float) factor
{
    NSMutableArray *bitmaps = [NSMutableArray array];

    for (NSImageRep *check in NS_EXTRA(NSImage, self)->_representations) {
        if ([check isKindOfClass: [NSBitmapImageRep class]]) {
            [bitmaps addObject: check];
        } else if ([check isKindOfClass: [NSCachedImageRep class]] && [self isFlipped]) {
            // (An unflipped image goes through the general case below: capturing the focused view
            // is not implemented for the display contexts of this system.)
            // We don't use the general case else we get flipped results for
            // flipped images since lockFocusOnRepresentation is flipping and
            // the Cache content is already flipped
            NSRect r = {.origin = NSZeroPoint, .size = check.size};
            [self lockFocus];
            NSBitmapImageRep *image =
                    [[NSBitmapImageRep alloc] initWithFocusedViewRect: r];
            [self unlockFocus];

            [bitmaps addObject: image];
            [image release];
        } else {
            NSSize size = [check size];
            NSBitmapImageRep *image = [[NSBitmapImageRep alloc]
                    initWithBitmapDataPlanes: NULL
                                  pixelsWide: size.width
                                  pixelsHigh: size.height
                               bitsPerSample: 8
                             samplesPerPixel: 4
                                    hasAlpha: YES
                                    isPlanar: NO
                              colorSpaceName: NSDeviceRGBColorSpace
                                 bytesPerRow: 0
                                bitsPerPixel: 32];

            [self lockFocusOnRepresentation: image];
            // we should probably use -draw here but not all reps implement it,
            // or not?
            [check draw];
            [self unlockFocus];

            [bitmaps addObject: image];
            [image release];
        }
    }

    return [NSBitmapImageRep TIFFRepresentationOfImageRepsInArray: bitmaps
                                                 usingCompression: compression
                                                           factor: factor];
}

- (void) lockFocus {
    [self lockFocusOnRepresentation: nil];
}

// Focus is locked with the given flippedness, the image's own property is left as it was.
// The context asks the image whether it is flipped for as long as the focus is locked, so the
// flippedness stays set until -unlockFocus.
- (void) lockFocusFlipped: (BOOL) flipped {
    BOOL previous = NS_EXTRA(NSImage, self)->_isFlipped;
    NS_EXTRA(NSImage, self)->_isFlipped = flipped;
    @try {
        [self lockFocus];
    } @catch (NSException *e) {
        NS_EXTRA(NSImage, self)->_isFlipped = previous;
        @throw;
    }
    NS_EXTRA(NSImage, self)->_lockedFlippedActive = YES;
    NS_EXTRA(NSImage, self)->_lockedFlippedPrevious = previous;
}

- (void) lockFocusOnRepresentation: (NSImageRep *) representation {
    NSGraphicsContext *context = nil;
    CGContextRef graphicsPort;

    if (representation == nil) {
        // Focusing the image draws into a bitmap that starts out with what the image shows.
        // -unlockFocus then makes that bitmap the image's only representation (see
        // -_finishFocusSnapshot), so no window-backed cache and no second copy of the pixels
        // is kept.
        NSSize size = [self size];
        NSBitmapImageRep *snapshot = [[[NSBitmapImageRep alloc]
                initWithBitmapDataPlanes: NULL
                              pixelsWide: MAX(1, (NSInteger) ceil(size.width))
                              pixelsHigh: MAX(1, (NSInteger) ceil(size.height))
                           bitsPerSample: 8
                         samplesPerPixel: 4
                                hasAlpha: YES
                                isPlanar: NO
                          colorSpaceName: NSDeviceRGBColorSpace
                             bytesPerRow: 0
                            bitsPerPixel: 32] autorelease];
        if (snapshot == nil) {
            [NSException raise: NSInvalidArgumentException
                        format: @"-[NSImage lockFocus]: cannot create a bitmap for an image of size %@",
                                NSStringFromSize(size)];
            return;
        }
        NSImageRep *uncached = [self _bestUncachedRepresentationForDevice: nil];
        NS_EXTRA(NSImage, self)->_focusSnapshotDropsAlpha = [self _focusBitmapHasNoAlphaForOldPrograms];
        // macOS does not scale the context of an image whose size is not a whole number of points (macOS 26.7.3,
        // tests/appkit-bitmap-size-in-points.m). The context takes its scale from the bitmap's size when it is made,
        // so that size is the pixel count until then.
        [snapshot setSize: NSMakeSize([snapshot pixelsWide], [snapshot pixelsHigh])];
        [self lockFocusOnRepresentation: snapshot];
        [snapshot setSize: size];
        // Remembered before drawing, so that focus changes made by the drawing itself pair up.
        NS_EXTRA(NSImage, self)->_focusSnapshot = [snapshot retain];
        NS_EXTRA(NSImage, self)->_focusSnapshotContext = [NSGraphicsContext currentContext];
        [uncached drawInRect: NSMakeRect(0, 0, size.width, size.height)];
        return;
    }

    if ([representation isKindOfClass: [NSCachedImageRep class]])
        context = [NSGraphicsContext
                graphicsContextWithWindow: [(NSCachedImageRep *) representation
                                                   window]];
    else if ([representation isKindOfClass: [NSBitmapImageRep class]])
        context = [NSGraphicsContext
                graphicsContextWithBitmapImageRep: (NSBitmapImageRep *)
                                                           representation];

    if (context == nil) {
        [NSException raise: NSInvalidArgumentException
                    format: @"NSImageRep %@ can not be lockFocus'd", representation];
        return;
    }

    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext: context];

    graphicsPort = NSCurrentGraphicsPort();
    CGContextSaveGState(graphicsPort);
    CGContextClipToRect(graphicsPort,
                        NSMakeRect(0, 0, [representation size].width,
                                   [representation size].height));

    // Some fake view, just so the context knows if it's flipped or not
    NSView *view = [[[NSImageCacheView alloc] initWithFlipped: [self isFlipped]]
            autorelease];
    [[context focusStack] addObject: self];

    if ([self isFlipped]) {
        CGAffineTransform flip = {1, 0, 0, -1, 0, [self size].height};
        CGContextConcatCTM(graphicsPort, flip);
    }
}

// QUIRK: for a program built against an SDK older than 10.6, the bitmap that results from
// focusing an image that has no alpha channel (-lockFocus, drawing, -unlockFocus) has no alpha
// channel either: 3 samples per pixel, 24 bits per pixel. Before 10.6 the focus was an offscreen
// window whose bitmap had 3 or 4 samples depending on whether the image had alpha; from 10.6 on it
// is a buffer that always has alpha (4 samples, 32 bits), which programs built for newer SDKs get.
// Programs from the older era read the bitmap data of such an image (typically via
// -TIFFRepresentation and +imageRepWithData:) at 3 bytes per pixel.
// Evidence (tier 1, public documentation): the AppKit release notes for 10.6, section "NSImage,
// CGImage, and CoreGraphics impedance matching" (the focus no longer draws into an offscreen
// window); a message by an Apple AppKit engineer on cocoa-dev, 2004-06-18, "Setting a
// NSPitmapImageRep which NSImages draw to" (a rep from initWithFocusedViewRect: inside an image's
// lockFocus has 8 bits per sample and 3 or 4 samples per pixel, depending on whether the image has
// alpha), https://web.archive.org/web/20140116080313/https://lists.apple.com/archives/Cocoa-dev/2004/Jun/msg01243.html
// Black-box observation on macOS 10.14.4: 4 samples, 32 bits (the newer behaviour, kept for
// programs built for 10.6 and later).
// Affected: programs built against SDKs before 10.6 (NSProgramLinkedOnOrAfterSDK). An image counts
// as having no alpha when it has at least one representation and none of them has alpha.
// Test: tests/appkit-image-lockfocus-old-sdk-opaque-bitmap.m (the quirk test; the same source built
// for a newer SDK pins the 10.6 behaviour).
- (BOOL) _focusBitmapHasNoAlphaForOldPrograms {
    if (NSProgramLinkedOnOrAfterSDK(NS_SDK_VERSION_MACOSX_10_6))
        return NO;

    NSArray *representations = NS_EXTRA(NSImage, self)->_representations;

    if ([representations count] == 0)
        return NO;
    for (NSImageRep *representation in representations)
        if ([representation hasAlpha])
            return NO;
    return YES;
}

// The snapshot's color samples as a 3 sample, 24 bit rep. The snapshot holds premultiplied
// samples, so dropping alpha leaves the picture composited over black.
- (NSBitmapImageRep *) _bitmapWithoutAlphaFromSnapshot: (NSBitmapImageRep *) snapshot {
    NSInteger width = [snapshot pixelsWide], height = [snapshot pixelsHigh];
    NSBitmapImageRep *opaque = [[[NSBitmapImageRep alloc]
            initWithBitmapDataPlanes: NULL
                          pixelsWide: width
                          pixelsHigh: height
                       bitsPerSample: 8
                     samplesPerPixel: 3
                            hasAlpha: NO
                            isPlanar: NO
                      colorSpaceName: NSDeviceRGBColorSpace
                         bytesPerRow: 0
                        bitsPerPixel: 24] autorelease];

    if (opaque == nil)
        return snapshot;

    const unsigned char *source = [snapshot bitmapData];
    unsigned char *destination = [opaque bitmapData];
    NSInteger sourceRow = [snapshot bytesPerRow], destinationRow = [opaque bytesPerRow];

    for (NSInteger y = 0; y < height; y++)
        for (NSInteger x = 0; x < width; x++)
            memcpy(destination + y * destinationRow + x * 3, source + y * sourceRow + x * 4, 3);
    [opaque setSize: [snapshot size]];
    return opaque;
}

// The bitmap an image-level lock drew into becomes the image's content: the previous
// representations are dropped, as they were drawn into it when the focus was locked.
- (void) _finishFocusSnapshot {
    NSBitmapImageRep *snapshot = NS_EXTRA(NSImage, self)->_focusSnapshot;

    NS_EXTRA(NSImage, self)->_focusSnapshot = nil;
    NS_EXTRA(NSImage, self)->_focusSnapshotContext = nil;
    NSBitmapImageRep *result = snapshot;

    if (NS_EXTRA(NSImage, self)->_focusSnapshotDropsAlpha)
        result = [self _bitmapWithoutAlphaFromSnapshot: snapshot];
    NS_EXTRA(NSImage, self)->_focusSnapshotDropsAlpha = NO;
    [NS_EXTRA(NSImage, self)->_representations removeAllObjects];
    [NS_EXTRA(NSImage, self)->_representations addObject: result];
    [snapshot release];
    [self recache];
}

- (void) unlockFocus {
    BOOL finishesSnapshot = NS_EXTRA(NSImage, self)->_focusSnapshot != nil &&
            [NSGraphicsContext currentContext] == NS_EXTRA(NSImage, self)->_focusSnapshotContext;

    // Remove the pushed view
    [[[NSGraphicsContext currentContext] focusStack] removeLastObject];

    CGContextRef graphicsPort = NSCurrentGraphicsPort();

    CGContextRestoreGState(graphicsPort);

    [NSGraphicsContext restoreGraphicsState];

    if (NS_EXTRA(NSImage, self)->_lockedFlippedActive) {
        NS_EXTRA(NSImage, self)->_isFlipped = NS_EXTRA(NSImage, self)->_lockedFlippedPrevious;
        NS_EXTRA(NSImage, self)->_lockedFlippedActive = NO;
    }

    if (finishesSnapshot)
        [self _finishFocusSnapshot];
}

- (BOOL) drawRepresentation: (NSImageRep *) representation
                     inRect: (NSRect) rect
{
    NSColor *bg = [self backgroundColor];

    if (bg != nil) {
        [bg setFill];
        NSRectFill(rect);
    }

    return [representation drawInRect: rect];
}

- (void) compositeToPoint: (NSPoint) point
                 fromRect: (NSRect) rect
                operation: (NSCompositingOperation) operation
{
    [self compositeToPoint: point
                  fromRect: rect
                 operation: operation
                  fraction: 1.0];
}

- (void) compositeToPoint: (NSPoint) point
                 fromRect: (NSRect) source
                operation: (NSCompositingOperation) operation
                 fraction: (CGFloat) fraction
{
    /* Compositing is a blitting operation. We simulate it using the draw
       operation.

       Compositing does not honor all aspects of the CTM, e.g. it will keep an
       image upright regardless of the orientation of CTM. To deal with that we
       use a negative height in a flipped coordinate system. There are probably
       other cases which are not right here.
     */

    NSSize size = NSIsEmptyRect(source) ? [self size] : source.size;
    NSRect rect = NSMakeRect(point.x, point.y, size.width, size.height);

    NSGraphicsContext *graphicsContext = [NSGraphicsContext currentContext];
    CGContextRef context = [graphicsContext graphicsPort];

    CGContextSaveGState(context);
    if ([[NSGraphicsContext currentContext] isFlipped]) {
        rect.size.height = -rect.size.height;
    }

    [self drawInRect: rect
             fromRect: source
            operation: operation
             fraction: fraction];
    CGContextRestoreGState(context);
}

- (void) compositeToPoint: (NSPoint) point
                operation: (NSCompositingOperation) operation
{
    [self compositeToPoint: point operation: operation fraction: 1.0];
}

- (void) compositeToPoint: (NSPoint) point
                operation: (NSCompositingOperation) operation
                 fraction: (CGFloat) fraction
{
    [self compositeToPoint: point
                  fromRect: NSZeroRect
                 operation: operation
                  fraction: fraction];
}

- (void) dissolveToPoint: (NSPoint) point fraction: (CGFloat) fraction {
    [self dissolveToPoint: point fromRect: NSZeroRect fraction: fraction];
}

- (void) dissolveToPoint: (NSPoint) point
                fromRect: (NSRect) rect
                fraction: (CGFloat) fraction
{
    // macOS places it as compositeToPoint: does, above the point and upright in a flipped view
    [self compositeToPoint: point fromRect: rect operation: NSCompositeSourceOver fraction: fraction];
}

- (void) drawAtPoint: (NSPoint) point
            fromRect: (NSRect) source
           operation: (NSCompositingOperation) operation
            fraction: (CGFloat) fraction
{
    NSSize size = NSIsEmptyRect(source) ? [self size] : source.size;

    [self drawInRect: NSMakeRect(point.x, point.y, size.width, size.height)
             fromRect: source
            operation: operation
             fraction: fraction];
}

/* NSImage.h declares -[NSImage drawInRect:] but nothing implemented it: only the
 * fromRect:operation:fraction: variants below existed, so calling it raised
 * "unrecognized selector". Any app drawing an image the ordinary way hit that. An empty
 * source rect is how the variant below spells "the whole image". Unlike that
 * variant, macOS draws this one upright in a flipped view. */
- (void) drawInRect: (NSRect) rect {
    [self drawInRect: rect
            fromRect: NSZeroRect
           operation: NSCompositeSourceOver
            fraction: 1.0
      respectFlipped: YES
               hints: nil];
}

// Bounds on the pre-scaled representations kept per image. The count bounds
// the linear lookup below and the number of live entries; the byte budget
// bounds what they actually cost, since entries are destination-sized RGBA
// bitmaps and a few large ones outweigh many small ones. Refusing any single
// entry larger than the budget also keeps the pixel counts inside the int
// arithmetic NSBitmapImageRep sizes its allocation with.
enum {
    scaledRepCacheCapacity = 4
};
static const NSUInteger scaledRepCacheByteBudget = 16 * 1024 * 1024;

// A cache entry is {source representation, bitmap pre-scaled from it}, and
// _scaledRepCache holds them least recently used first.
static NSUInteger scaledRepBytes(NSBitmapImageRep *rep) {
    return (NSUInteger) [rep pixelsWide] * (NSUInteger) [rep pixelsHigh] * 4;
}

static NSUInteger scaledRepCacheBytes(NSArray *cache) {
    NSUInteger total = 0;

    for (NSArray *entry in cache)
        total += scaledRepBytes([entry objectAtIndex: 1]);

    return total;
}

// Returns sourceRep rasterized at the device resolution destRect maps to, or
// nil when that would not pay off or cannot be produced.
//
// Only for callers drawing the whole of an unflipped image:
// -lockFocusOnRepresentation: builds its flip transform from -size, which is
// not the size being rasterized here. The returned representation is never
// added to -representations, so it can never become the source of a later
// draw.
- (NSBitmapImageRep *) _scaledRepresentationOf: (NSImageRep *) sourceRep
                                      destRect: (NSRect) destRect
{
    // NSImageCacheNever is the caller asking for no rasterization to be kept
    // on the image. Animated bitmaps change frames and must not be frozen in a scaled cache.
    if (NS_EXTRA(NSImage, self)->_cacheMode == NSImageCacheNever ||
        isAnimatedBitmapRep(sourceRep))
        return nil;

    // A print or PDF destination wants the source representation at its own
    // resolution, not one resampled down to the page's device transform.
    if (![[NSGraphicsContext currentContext] isDrawingToScreen])
        return nil;

    // The pre-scaled copy is made with the default resampling, so with interpolation
    // turned off the source has to be sampled by the draw itself.
    if ([[NSGraphicsContext currentContext] imageInterpolation] == NSImageInterpolationNone)
        return nil;

    CGAffineTransform toDevice = CGContextGetUserSpaceToDeviceSpaceTransform(
            NSCurrentGraphicsPort());

    // The whole saving is that later draws blit one to one, which O2 only
    // does for an axis-aligned unit-scale transform. If the destination is
    // rotated or sheared, or does not land on a whole number of device
    // pixels, the entry would be resampled on every draw anyway and the cache
    // would be pure overhead.
    if (toDevice.b != 0.0 || toDevice.c != 0.0)
        return nil;

    CGFloat wide = destRect.size.width * ABS(toDevice.a);
    CGFloat high = destRect.size.height * ABS(toDevice.d);

    // Inverted so that a NaN or infinite size or transform is rejected too,
    // every comparison against those being false.
    if (!(wide >= 1.0 && high >= 1.0 && wide == floor(wide) &&
          high == floor(high) &&
          wide * high * 4.0 <= (CGFloat) scaledRepCacheByteBudget))
        return nil;

    int pixelsWide = (int) wide;
    int pixelsHigh = (int) high;

    // Nothing to save when the source already rasterizes one to one.
    if (pixelsWide == [sourceRep pixelsWide] &&
        pixelsHigh == [sourceRep pixelsHigh])
        return nil;

    // The source is part of an entry's identity, not just the resolution:
    // -_bestUncachedFallbackCachedRepresentationForDevice:size: picks it by
    // the size in points, so two draws landing on the same device pixels from
    // different point sizes can want different source artwork.
    NSArray *hit = nil;

    for (NSArray *entry in NS_EXTRA(NSImage, self)->_scaledRepCache) {
        NSBitmapImageRep *scaled = [entry objectAtIndex: 1];

        if ([entry objectAtIndex: 0] == sourceRep &&
            [scaled pixelsWide] == pixelsWide &&
            [scaled pixelsHigh] == pixelsHigh) {
            hit = entry;
            break;
        }
    }

    if (hit != nil) {
        // Move to the most recently used end. The retain spans the removal,
        // which would otherwise drop the last reference to the entry.
        [[hit retain] autorelease];
        [NS_EXTRA(NSImage, self)->_scaledRepCache removeObjectIdenticalTo: hit];
        [NS_EXTRA(NSImage, self)->_scaledRepCache addObject: hit];
        return [hit objectAtIndex: 1];
    }

    NSBitmapImageRep *scaled = [[[NSBitmapImageRep alloc]
            initWithBitmapDataPlanes: NULL
                          pixelsWide: pixelsWide
                          pixelsHigh: pixelsHigh
                       bitsPerSample: 8
                     samplesPerPixel: 4
                            hasAlpha: YES
                            isPlanar: NO
                      colorSpaceName: NSDeviceRGBColorSpace
                         bytesPerRow: 0
                        bitsPerPixel: 32] autorelease];

    // Not merely defensive: -lockFocusOnRepresentation: takes nil to mean
    // "recache the whole image", which is not what a failed allocation should
    // trigger.
    if (scaled == nil)
        return nil;

    // The background color is deliberately not baked in: the caller's
    // -drawRepresentation:inRect: applies it to this entry exactly as it would
    // to the source representation.
    [self lockFocusOnRepresentation: scaled];
    BOOL rendered = NO;
    @try {
        rendered = [sourceRep drawInRect:
                NSMakeRect(0, 0, pixelsWide, pixelsHigh)];
    } @finally {
        [self unlockFocus];
    }
    if (!rendered)
        return nil;

    if (NS_EXTRA(NSImage, self)->_scaledRepCache == nil)
        NS_EXTRA(NSImage, self)->_scaledRepCache = [[NSMutableArray alloc] init];

    // Evict least recently used entries until the new one fits both bounds.
    while ([NS_EXTRA(NSImage, self)->_scaledRepCache count] > 0 &&
           ([NS_EXTRA(NSImage, self)->_scaledRepCache count] >= scaledRepCacheCapacity ||
            scaledRepCacheBytes(NS_EXTRA(NSImage, self)->_scaledRepCache) + scaledRepBytes(scaled) >
                    scaledRepCacheByteBudget))
        [NS_EXTRA(NSImage, self)->_scaledRepCache removeObjectAtIndex: 0];

    [NS_EXTRA(NSImage, self)->_scaledRepCache
            addObject: [NSArray arrayWithObjects: sourceRep, scaled, nil]];
    return scaled;
}

- (NSImageDrawingCache *) _drawingHandlerCache {
    if (NS_EXTRA(NSImage, self)->_drawingHandlerRepCache == nil)
        NS_EXTRA(NSImage, self)->_drawingHandlerRepCache = [NSImageDrawingCache new];
    return NS_EXTRA(NSImage, self)->_drawingHandlerRepCache;
}

// Nine-part drawing. The cap insets cut the image into four corners, four edges and a centre.
// The corners are drawn at their natural size in the corners of the destination, and the edges
// and the centre fill what is left, either stretched or, with NSImageResizingModeTile, repeated
// from the lower left corner of each destination part and clipped to it. With no caps the
// whole image is the centre, so tile mode repeats the image. Geometry is in the image's own
// (y up) space; flipping is left to the plain drawing of each part. Returns NO when the image
// is drawn the ordinary way: stretch mode without caps, a partial source rectangle or a
// destination with a negative size (as composite drawing in a flipped context passes).
- (BOOL) _drawNinePartInRect: (NSRect) rect
                    fromRect: (NSRect) source
                   operation: (NSCompositingOperation) operation
                    fraction: (CGFloat) fraction
{
    NSEdgeInsets caps = NS_EXTRA(NSImage, self)->_capInsets;
    BOOL hasCaps = caps.top > 0 || caps.left > 0 || caps.bottom > 0 || caps.right > 0;
    if (!hasCaps && NS_EXTRA(NSImage, self)->_resizingMode != NSImageResizingModeTile)
        return NO;

    NSSize size = [self size];
    NSRect fullRect = {.origin = NSZeroPoint, .size = size};
    if (!NSIsEmptyRect(source) && !NSEqualRects(source, fullRect))
        return NO;
    if (!(size.width > 0) || !(size.height > 0) || !(rect.size.width > 0) || !(rect.size.height > 0) ||
        !isfinite(rect.origin.x) || !isfinite(rect.origin.y) || !isfinite(rect.size.width) ||
        !isfinite(rect.size.height))
        return NO;

    // Caps are clamped so that opposite caps do not exceed the image.
    CGFloat left = MIN(MAX(caps.left, 0), size.width);
    CGFloat right = MIN(MAX(caps.right, 0), size.width - left);
    CGFloat bottom = MIN(MAX(caps.bottom, 0), size.height);
    CGFloat top = MIN(MAX(caps.top, 0), size.height - bottom);

    // Column and row extents in the image and in the destination, lower left first. The
    // centre is empty in the destination when the caps do not fit.
    CGFloat srcX[3] = {0, left, size.width - right};
    CGFloat srcW[3] = {left, size.width - left - right, right};
    CGFloat srcY[3] = {0, bottom, size.height - top};
    CGFloat srcH[3] = {bottom, size.height - bottom - top, top};
    CGFloat dstX[3] = {rect.origin.x, rect.origin.x + left, NSMaxX(rect) - right};
    CGFloat dstW[3] = {left, MAX(rect.size.width - left - right, 0), right};
    CGFloat dstY[3] = {rect.origin.y, rect.origin.y + bottom, NSMaxY(rect) - top};
    CGFloat dstH[3] = {bottom, MAX(rect.size.height - bottom - top, 0), top};

    // Bottom row first, then upwards, each row from left to right: where the caps overlap in
    // a destination smaller than they are, the later part is on top.
    for (int row = 0; row < 3; row++) {
        for (int column = 0; column < 3; column++) {
            if (srcW[column] <= 0 || srcH[row] <= 0 || dstW[column] <= 0 || dstH[row] <= 0)
                continue;
            NSRect from = NSMakeRect(srcX[column], srcY[row], srcW[column], srcH[row]);
            NSRect to = NSMakeRect(dstX[column], dstY[row], dstW[column], dstH[row]);
            BOOL isCorner = (column != 1 && row != 1);
            if (isCorner || NS_EXTRA(NSImage, self)->_resizingMode != NSImageResizingModeTile) {
                [self _drawPlainInRect: to fromRect: from operation: operation fraction: fraction];
                continue;
            }
            // An edge is as thick as its cap, so it repeats along its length only.
            [self _drawTiledInRect: to tileSize: from.size fromRect: from
                         operation: operation fraction: fraction flipped: NO];
        }
    }
    return YES;
}

- (void) drawInRect: (NSRect) rect
           fromRect: (NSRect) source
          operation: (NSCompositingOperation) operation
           fraction: (CGFloat) fraction
{
    if (![self _drawNinePartInRect: rect
                          fromRect: source
                         operation: operation
                          fraction: fraction])
    {
        [self _drawPlainInRect: rect
                      fromRect: source
                     operation: operation
                      fraction: fraction];
    }
}

// Repeats the source over the rectangle in tiles of the given size, whole tiles from the
// minimum x and y, clipped to the rectangle. With flipped each tile is mirrored around its
// own middle, which keeps the image upright in a flipped coordinate system.
- (void) _drawTiledInRect: (NSRect) rect
                 tileSize: (NSSize) tile
                 fromRect: (NSRect) source
                operation: (NSCompositingOperation) operation
                 fraction: (CGFloat) fraction
                  flipped: (BOOL) flipped
{
    NSSize size = [self size];
    if (!(size.width > 0) || !(size.height > 0) || !(tile.width > 0) || !(tile.height > 0) ||
        !(rect.size.width > 0) || !(rect.size.height > 0))
        return;
    // A very large number of tiles is drawn stretched instead.
    if (ceil(rect.size.width / tile.width) * ceil(rect.size.height / tile.height) > 1000000)
        tile = rect.size;

    CGContextRef context = NSCurrentGraphicsPort();
    CGContextSaveGState(context);
    CGContextClipToRect(context, NSRectToCGRect(rect));
    for (CGFloat y = rect.origin.y; y < NSMaxY(rect); y += tile.height) {
        for (CGFloat x = rect.origin.x; x < NSMaxX(rect); x += tile.width) {
            if (flipped) {
                CGContextSaveGState(context);
                CGContextTranslateCTM(context, 0, 2 * y + tile.height);
                CGContextScaleCTM(context, 1, -1);
            }
            [self _drawPlainInRect: NSMakeRect(x, y, tile.width, tile.height)
                          fromRect: source
                         operation: operation
                          fraction: fraction];
            if (flipped)
                CGContextRestoreGState(context);
        }
    }
    CGContextRestoreGState(context);
}

// The image drawn as one piece, stretched to fill the rectangle.
- (void) _drawPlainInRect: (NSRect) rect
                 fromRect: (NSRect) source
                operation: (NSCompositingOperation) operation
                 fraction: (CGFloat) fraction
{

    // Keep a lid on any intermediate allocations while producing caches
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    @try {
        NSImageRep *any = [[[self
                _bestUncachedFallbackCachedRepresentationForDevice: nil
                                                              size: rect.size]
                retain] autorelease];
        if (any == nil) {
            // Nothing to draw: the delegate may have another image for the rect.
            id delegate = NS_EXTRA(NSImage, self)->_delegate;
            NSImage *replacement = [delegate respondsToSelector: @selector(imageDidNotDraw:inRect:)]
                    ? [delegate imageDidNotDraw: self inRect: rect]
                    : nil;
            if (replacement != nil && replacement != self)
                [replacement drawInRect: rect fromRect: NSZeroRect operation: operation fraction: fraction];
            return;
        }
        NSImageRep *cachedRep = nil;
        CGContextRef context;
        NSRect fullRect = {.origin = NSZeroPoint, .size = self.size};
        BOOL drawFullImage =
                (NSIsEmptyRect(source) || NSEqualRects(source, fullRect));
        BOOL canCache = drawFullImage && !NS_EXTRA(NSImage, self)->_isFlipped;

        if (canCache) {
            // If we're drawing the full image unflipped then we can just draw from
            // a cached rep or a bitmap rep (assuming we have one)
            if ([any isKindOfClass: [NSCachedImageRep class]] ||
                [any isKindOfClass: [NSBitmapImageRep class]]) {
                cachedRep = any;
            }
        }

        // An SVG document is drawn at the size of the destination, and keeps the pixels of that itself.
        NSRect repRect = rect;
        BOOL isSVG = !NS_EXTRA(NSImage, self)->_isFlipped && [any isKindOfClass: [NSSVGDocumentImageRep class]];
        if (isSVG) {
            cachedRep = any;
            if (!drawFullImage) {
                CGFloat scaleX = rect.size.width / source.size.width, scaleY = rect.size.height / source.size.height;
                repRect = NSMakeRect(rect.origin.x - source.origin.x * scaleX, rect.origin.y - source.origin.y * scaleY,
                                     fullRect.size.width * scaleX, fullRect.size.height * scaleY);
            }
        }

        if (cachedRep == nil) {
            // Looks like we need to create a cached rep for this image
            NSImageRep *uncached = any;
            NSSize uncachedSize = [uncached size];
            BOOL useSourceRect = NSIsEmptyRect(source) ? NO : YES;
            NSSize cachedSize = useSourceRect ? source.size : uncachedSize;
            NSSize logicalCacheSize = cachedSize;
            CGFloat cacheScaleX = 1, cacheScaleY = 1;
            NSArray *drawingCacheKey = nil;
            NSUInteger drawingCacheGeneration = 0;
            BOOL usesDrawingHandler =
                    [uncached isKindOfClass: [NSCustomImageRep class]] &&
                    [(NSCustomImageRep *)uncached drawingHandler] != nil;
            if (usesDrawingHandler) {
                CGAffineTransform destination =
                        CGContextGetUserSpaceToDeviceSpaceTransform(NSCurrentGraphicsPort());
                CGFloat width = ceil(ABS(rect.size.width) *
                        hypot(destination.a, destination.b));
                CGFloat height = ceil(ABS(rect.size.height) *
                        hypot(destination.c, destination.d));
                // Invalid geometry must not fall through to an unrelated
                // logical-size window allocation or invoke the handler.
                if (!isfinite(logicalCacheSize.width) ||
                    !isfinite(logicalCacheSize.height) ||
                    logicalCacheSize.width <= 0 || logicalCacheSize.height <= 0 ||
                    !isfinite(width) || !isfinite(height) || width < 1 || height < 1 ||
                    width > INT32_MAX || height > INT32_MAX)
                    return;
                // NSBitmapImageRep's row stride and allocation product use int.
                // Supply an explicit stride and reject unrepresentable products
                // before entering its initializer (including transient rasters).
                if (width > INT32_MAX / 4 || height > INT32_MAX / (width * 4))
                    return;
                {
                    // Retention policy must not reduce rendering resolution.
                    // Oversized rasters are transient, not logical-size fallbacks.
                    cachedSize = NSMakeSize(width, height);
                    cacheScaleX = width / logicalCacheSize.width;
                    cacheScaleY = height / logicalCacheSize.height;
                    if (width * height <= 16 * 1024 * 1024 / 4 &&
                        NS_EXTRA(NSImage, self)->_cacheMode != NSImageCacheNever &&
                        [NSGraphicsContext currentContext] != nil) {
                        drawingCacheKey = [NSArray arrayWithObjects:
                            uncached, [NSGraphicsContext currentContext],
                            [NSValue valueWithRect: source], [NSValue valueWithRect: rect],
                            [NSValue valueWithSize: [self size]],
                            [NSValue valueWithSize: uncachedSize],
                            [NSNumber numberWithDouble: destination.a], [NSNumber numberWithDouble: destination.b], [NSNumber numberWithDouble: destination.c],
                            [NSNumber numberWithDouble: destination.d], [NSNumber numberWithDouble: destination.tx], [NSNumber numberWithDouble: destination.ty],
                            [NSNumber numberWithBool: (NS_EXTRA(NSImage, self)->_isFlipped)], NS_EXTRA(NSImage, self)->_backgroundColor ?: (id)[NSNull null],
                            [NSAppearance currentAppearance] ?: (id)[NSNull null], nil
                        ];
                        cachedRep = [[self _drawingHandlerCache]
                                representationForKey: drawingCacheKey];
                        drawingCacheGeneration = [[self _drawingHandlerCache] generation];
                    }
                }
            }

            // A PDF is drawn to a window-backed cache the same way every time, so keep it with the image
            // instead of making a window (and a layout generation bump) on every draw. Other representations
            // can draw something else on the next call, so they are not kept.
            // The window's backing has the screen's scale, so the scale is part of what is cached and of its cost.
            CGFloat windowScale = [[NSScreen mainScreen] backingScaleFactor];
            if (!usesDrawingHandler && [uncached isKindOfClass: [NSPDFImageRep class]] &&
                NS_EXTRA(NSImage, self)->_cacheMode != NSImageCacheNever &&
                cachedSize.width * cachedSize.height * windowScale * windowScale <= 16 * 1024 * 1024 / 4) {
                // What else changes the pixels (flipping, background, representations, size) clears the cache.
                drawingCacheKey = [NSArray arrayWithObjects:
                    uncached, [NSNumber numberWithInt: ([(NSPDFImageRep *)uncached currentPage])], [NSValue valueWithRect: source],
                    [NSValue valueWithSize: uncachedSize], [NSNumber numberWithDouble: windowScale], nil
                ];
                cachedRep = [[self _drawingHandlerCache] representationForKey: drawingCacheKey];
            }

            if (cachedRep == nil) {
                // Create a cached image rep to hold our image
                NSImageRep *cached;
                if (usesDrawingHandler) {
                    // A window-backed cache inherits the screen's backing scale,
                    // even when the destination is an unrelated bitmap. Allocate
                    // exactly the destination device footprint instead.
                    cached = [[[NSBitmapImageRep alloc]
                            initWithBitmapDataPlanes: NULL
                            pixelsWide: (int)cachedSize.width
                            pixelsHigh: (int)cachedSize.height
                            bitsPerSample: 8 samplesPerPixel: 4
                            hasAlpha: YES isPlanar: NO
                            colorSpaceName: NSDeviceRGBColorSpace
                            bitmapFormat: 0
                            bytesPerRow: (int)cachedSize.width * 4
                            bitsPerPixel: 32] autorelease];
                } else {
                    cached =
                        [[[NSCachedImageRep alloc] initWithSize: cachedSize
                                                          depth: 0
                                                       separate: YES
                                                          alpha: YES]
                                autorelease]; // remember that pool we created earlier
                }

                if (cached == nil)
                    return;

                // a non-nil object passed here means we need to manually add the rep
                [self lockFocusOnRepresentation: cached];

                BOOL rendered = NO;
                @try {
                    context = NSCurrentGraphicsPort();
                    if (usesDrawingHandler && NS_EXTRA(NSImage, self)->_isFlipped) {
                        // lockFocus installed an image-sized flip before the cache's
                        // density/crop transform. Undo it before setting up that transform;
                        // the flipped-image adjustment below is in source coordinates.
                        CGContextTranslateCTM(context, 0, [self size].height);
                        CGContextScaleCTM(context, 1, -1);
                    }
                    CGContextScaleCTM(context, cacheScaleX, cacheScaleY);
                    if (useSourceRect) {
                        // move to the origin of the source rect - remember we've locked
                        // focus so we've got a fresh CTM to work with
                        CGContextTranslateCTM(context, -source.origin.x, -source.origin.y);
                    }
                    if (NS_EXTRA(NSImage, self)->_isFlipped) {
                        // Flip the CTM so the image is drawn the right way up in the cache
                        CGContextTranslateCTM(context, 0, uncachedSize.height);
                        CGContextScaleCTM(context, 1, -1);
                    }
                    // Draw into the new cache rep
                    rendered = [self drawRepresentation: uncached
                                      inRect: NSMakeRect(0, 0, uncachedSize.width,
                                                         uncachedSize.height)];

                } @finally {
                    [self unlockFocus];
                }
                if (!rendered)
                    return;

                // And keep it if it makes sense
                if (usesDrawingHandler) {
                    // Account for actual backing density and row padding, not
                    // the requested logical size or an assumed four-byte pixel.
                    NSUInteger rowBytes = CGBitmapContextGetBytesPerRow(context);
                    NSUInteger rows = CGBitmapContextGetHeight(context);
                    // A handler may invalidate its image while drawing. Do not
                    // publish a result computed before that invalidation.
                    if (rowBytes != 0 && rows != 0 && rows <= NSUIntegerMax / rowBytes &&
                        rendered && drawingCacheKey != nil &&
                        drawingCacheGeneration == [[self _drawingHandlerCache] generation])
                        [[self _drawingHandlerCache] setRepresentation: cached
                                forKey: drawingCacheKey
                                byteCost: rowBytes * rows];
                } else if (drawingCacheKey != nil) {
                    [[self _drawingHandlerCache] setRepresentation: cached
                            forKey: drawingCacheKey
                            byteCost: (NSUInteger) (cachedSize.width * cachedSize.height * windowScale * windowScale * 4)];
                }

                cachedRep = cached;
            }
        }

        // A full bitmap drawn scaled this frame is very likely to be drawn at the
        // same scale on the next one (a scrolling icon grid), so re-interpolating
        // it every frame is wasted work.
        if (canCache && [cachedRep isKindOfClass: [NSBitmapImageRep class]] &&
            !([any isKindOfClass: [NSCustomImageRep class]] &&
              [(NSCustomImageRep *)any drawingHandler] != nil)) {
            NSBitmapImageRep *scaled = [self _scaledRepresentationOf: cachedRep
                                                            destRect: rect];

            if (scaled != nil)
                cachedRep = scaled;
        }

        // OK now we've got a rep we can draw

        context = NSCurrentGraphicsPort();

        CGContextSaveGState(context);

        if (CGContextSupportsGlobalAlpha(context) == NO) {
            // That should really be done by setting the context alpha - and the
            // compositing done in the context implementation
            if (fraction != 1.0) {
                // fraction is accomplished with a 1x1 alpha mask
                // FIXME: could use a float format image to completely preserve
                // fraction
                uint8_t bytes[1] = {MIN(MAX(0, fraction * 255), 255)};
                CGDataProviderRef provider =
                        CGDataProviderCreateWithData(NULL, bytes, 1, NULL);
                CGImageRef mask =
                        CGImageMaskCreate(1, 1, 8, 8, 1, provider, NULL, NO);

                CGContextClipToMask(context, rect, mask);
                CGImageRelease(mask);
                CGDataProviderRelease(provider);
            }
        } else {
            CGContextSetAlpha(context, fraction);
        }
        [[NSGraphicsContext currentContext] setCompositingOperation: operation];

        if (isSVG && !drawFullImage)
            CGContextClipToRect(context, CGRectStandardize(NSRectToCGRect(rect)));
        [self drawRepresentation: cachedRep inRect: repRect];

        CGContextRestoreGState(context);

    } @finally {
        [pool release];
    }
}

- (void) drawInRect: (NSRect) rect
           fromRect: (NSRect) source
          operation: (NSCompositingOperation) operation
           fraction: (CGFloat) fraction
     respectFlipped: (BOOL) respectFlipped
                 hints: (NSDictionary<NSString *, id> *) hints
{
    NSImage *image = self;
    NSNumber *scale = [hints objectForKey: NSImageHintSymbolScale];
    if (NS_EXTRA(NSImage, self)->_symbolConfiguration != nil && [scale respondsToSelector: @selector(integerValue)]) {
        NSImageSymbolConfiguration *configuration = [NSImageSymbolConfiguration
                configurationWithScale: (NSImageSymbolScale) [scale integerValue]];
        image = [self imageWithSymbolConfiguration: configuration];
    }
    if (!respectFlipped || ![[NSGraphicsContext currentContext] isFlipped]) {
        [image drawInRect: rect
                 fromRect: source
                operation: operation
                 fraction: fraction];
        return;
    }
    // Upright in a flipped context: flip the rect's own coordinates back
    // around its vertical centre.
    CGContextRef context = NSCurrentGraphicsPort();
    CGContextSaveGState(context);
    CGContextTranslateCTM(context, 0, NSMinY(rect) + NSMaxY(rect));
    CGContextScaleCTM(context, 1, -1);
    [image drawInRect: rect
             fromRect: source
            operation: operation
             fraction: fraction];
    CGContextRestoreGState(context);
}

// Private AppKit method that Disk Utility calls. Apple documents no such
// method, so this follows the documented way to tint a mask image: fill the
// rectangle with the color, then draw the image over it with
// NSCompositeDestinationIn, which keeps the color where the image has alpha and
// scales the color's own alpha by the image's. (Source-atop would paint the
// image's own alpha opaque for a translucent tint.) The drawing goes into a
// bitmap, so it needs no window. With no color there is nothing to tint with:
// the result is a copy.
- (NSImage *) _imageByApplyingTintColor: (NSColor *) color {
    if (color == nil)
        return [[self copy] autorelease];

    NSSize size = [self size];
    NSRect rect = NSMakeRect(0, 0, size.width, size.height);
    NSImage *tinted = [[[NSImage alloc] initWithSize: size] autorelease];
    NSInteger pixelsWide = ceil(size.width), pixelsHigh = ceil(size.height);

    if (pixelsWide < 1 || pixelsHigh < 1)
        return tinted;

    NSBitmapImageRep *bitmap = [[[NSBitmapImageRep alloc]
            initWithBitmapDataPlanes: NULL
                          pixelsWide: pixelsWide
                          pixelsHigh: pixelsHigh
                       bitsPerSample: 8
                     samplesPerPixel: 4
                            hasAlpha: YES
                            isPlanar: NO
                      colorSpaceName: NSDeviceRGBColorSpace
                         bytesPerRow: 0
                        bitsPerPixel: 32] autorelease];
    if (bitmap == nil)
        return nil;

    [tinted addRepresentation: bitmap];
    [tinted lockFocusOnRepresentation: bitmap];
    @try {
        [color set];
        NSRectFillUsingOperation(rect, NSCompositeSourceOver);
        [self drawInRect: rect
                fromRect: NSZeroRect
               operation: NSCompositeDestinationIn
                fraction: 1.0];
    } @finally {
        [tinted unlockFocus];
    }
    return tinted;
}

- (NSString *) description {
    NSSize size = [self size];

    return [NSString
            stringWithFormat:
                    @"<%@[%p] name: %@ size: { %f, %f } representations: %@>",
                    [self class], self, _name, size.width, size.height,
                    NS_EXTRA(NSImage, self)->_representations];
}

- (NSString *) accessibilityDescription {
    return NS_EXTRA(NSImage, self)->_accessibilityDescription;
}

- (void) setAccessibilityDescription: (NSString *) description {
    description = [description copy];
    [NS_EXTRA(NSImage, self)->_accessibilityDescription release];
    NS_EXTRA(NSImage, self)->_accessibilityDescription = description;
}

// Darling does not ship SF Symbols artwork (it is Apple's proprietary asset
// catalog). A few symbols that apps commonly use have simple drawings of our
// own (NSImageSymbolGlyphs.m), sized like a symbol at the configured point
// size. As on macOS, a name that is empty or that has no symbol gives nil
// (here: no drawing of ours); the system symbol methods never answer a
// stand-in image. Observed on macOS 26.7.3 (nil for an unknown name), and
// documented for init(systemSymbolName:accessibilityDescription:).
// Test: tests/appkit-system-symbol-unknown-nil.m
+ (NSImage *) _systemSymbolImageNamed: (NSString *) name
                          description: (NSString *) description
                        configuration: (NSImageSymbolConfiguration *) configuration
{
    if ([name length] == 0 || !NSImageSymbolHasGlyph(name))
        return nil;

    if (configuration == nil)
        configuration = [NSImageSymbolConfiguration
                configurationWithScale: NSImageSymbolScaleMedium];

    CGFloat side = [configuration _placeholderSide];
    NSSize size = NSMakeSize(side, side);
    NSString *glyph = [[name copy] autorelease];
    NSImage *image = [[[self alloc] initWithSize: size] autorelease];
#if __BLOCKS__
    NSCustomImageRep *rep = [[NSCustomImageRep alloc]
            initWithSize: size
                 flipped: NO
          drawingHandler: ^BOOL(NSRect rect) {
              NSImageSymbolDrawGlyph(glyph, rect);
              return YES;
          }];

    [image addRepresentation: rep];
    [rep release];
#else
    // drawn once, at the size of the image
    [image lockFocus];
    NSImageSymbolDrawGlyph(glyph, NSMakeRect(0, 0, size.width, size.height));
    [image unlockFocus];
#endif /* __BLOCKS__ */
    [image setTemplate: YES];
    [image setAccessibilityDescription: description];
    NS_EXTRA(NSImage, image)->_symbolConfiguration = [configuration retain];
    NS_EXTRA(NSImage, image)->_symbolName = [glyph copy];
    return image;
}

+ (instancetype) imageWithSystemSymbolName: (NSString *) name
                  accessibilityDescription: (NSString *) description
{
    if ([name length] == 0)
        return nil;
    return [self _systemSymbolImageNamed: name
                             description: description
                           configuration: nil];
}

+ (instancetype) imageWithSystemSymbolName: (NSString *) name
                             variableValue: (double) value
                  accessibilityDescription: (NSString *) description
{
    return [self imageWithSystemSymbolName: name
                  accessibilityDescription: description];
}

// A symbol of the application's own is an image set of the main bundle's asset catalog, which is
// looked up first.
// Darling has no symbol artwork, so the catalog's renditions are used as they are (all weights and
// scales kept; the image picks among them when drawn). The image is a plain NSImage, whatever the
// receiving class.
// Observed on macOS 26.7.3 with a catalog compiled from a custom symbol set into an application bundle (the
// documentation describes the bundle parameter of the symbolName initializer as "The bundle containing the
// image file or asset catalog"): the method returns the catalog's symbol for its name as a template image, the
// same image +imageNamed: gives, and nil for a system symbol name and for any name the catalog does not have;
// the system symbol method does not consult the catalog. The catalog lookup below is that behaviour.
// A name that is not in the catalog gives nil, also when it names a system symbol, as on macOS.
// Test: tests/appkit-nsimage-symbol-name-catalog.m
+ (instancetype) imageWithSymbolName: (NSString *) name
                       variableValue: (double) value
{
    return [self imageWithSymbolName: name bundle: nil variableValue: value];
}

// The same lookup in the asset catalog of the given bundle, "The bundle containing the image file or asset
// catalog" (documentation of init(symbolName:bundle:variableValue:)); nil stands for the main bundle.
// Test: tests/appkit-nsimage-symbol-name-bundle.m
+ (instancetype) imageWithSymbolName: (NSString *) name
                              bundle: (NSBundle *) bundle
                       variableValue: (double) value
{
    if (bundle == nil)
        bundle = [NSBundle mainBundle];
    NSImage *image = [[NSAssetCatalog catalogForBundle: bundle] imageNamed: name];
    [image setTemplate: YES];
    return image;
}

// Private spelling of imageWithSystemSymbolName:accessibilityDescription: (selector observed in a runtime
// exception raised by an application's menu builder); same lookup, nil for a name that is not a symbol.
// Test: tests/appkit-private-system-symbol-image.m
+ (instancetype) imageWithPrivateSystemSymbolName: (NSString *) name
                         accessibilityDescription: (NSString *) description
{
    return [self imageWithSystemSymbolName: name accessibilityDescription: description];
}

+ (instancetype) _imageWithSystemSymbolName: (NSString *) name {
    return [self imageWithSystemSymbolName: name accessibilityDescription: nil];
}

// Private: YES for an image made from a symbol name (system symbol or catalog symbol), NO otherwise.
// Selector observed in a runtime exception; semantics follow its name only.
// Test: tests/appkit-nsimage-is-symbol-image.m
- (BOOL) _isSymbolImage
{
    return NS_EXTRA(NSImage, self)->_symbolName != nil;
}

// Private (selector seen in a runtime exception from SwiftUI's resolvedAccessibilityDescription). Darling has
// no symbol-to-label table and a user-set accessibilityDescription is not a default, so always nil.
// Test: tests/appkit-image-default-accessibility-description.m
- (NSString *) _defaultAccessibilityDescription
{
    return nil;
}

- (NSImage *) imageWithSymbolConfiguration:
        (NSImageSymbolConfiguration *) configuration
{
    // A custom symbol of an asset catalog is sized again from the catalog for the configuration. Observed on
    // macOS 26.7.3: the configuration replaces the one the image has, it is not merged into it (a point size
    // given earlier does not survive a configuration that only has a scale), and a custom symbol's
    // configuration of any other kind does not change its size.
    // Test: tests/appkit-nsimage-symbol-name-catalog-actool.m
    NSAssetCatalog *source = NS_EXTRA(NSImage, self)->_catalogSymbolSource;
    if (source != nil) {
        CGFloat pointSize = [configuration _requestedPointSize];
        if (pointSize <= 0 && [configuration _requestedTextStyle] != nil)
            pointSize = symbolTextStylePointSize([configuration _requestedTextStyle]);
        NSImage *image = [source symbolImageNamed: NS_EXTRA(NSImage, self)->_symbolName
                                        pointSize: pointSize
                                           weight: [configuration _requestedWeight]
                                            scale: [configuration _requestedScale]];
        if (image != nil) {
            [NS_EXTRA(NSImage, image)->_symbolConfiguration release];
            NS_EXTRA(NSImage, image)->_symbolConfiguration =
                    [(configuration != nil ? configuration : [NSImageSymbolConfiguration configurationWithScale: 0]) retain];
            [image setAccessibilityDescription: NS_EXTRA(NSImage, self)->_accessibilityDescription];
            return image;
        }
        return [[self copy] autorelease];
    }

    if (NS_EXTRA(NSImage, self)->_symbolConfiguration == nil)
        return [[self copy] autorelease];

    NSImageSymbolConfiguration *merged = [NS_EXTRA(NSImage, self)->_symbolConfiguration
            configurationByApplyingConfiguration: configuration];
    return [[self class]
            _systemSymbolImageNamed: NS_EXTRA(NSImage, self)->_symbolName
                        description: NS_EXTRA(NSImage, self)->_accessibilityDescription
                      configuration: merged];
}

// Private selector, seen missing as a runtime exception in Darling (Dictionary). Its argument is not an NSImageSymbolConfiguration: given one, a symbol image
// raises on macOS. Black-box observation, macOS 26.7.3: the type encoding is @24@0:8@16, and with nil or a dictionary a
// plain image and a symbol image return themselves.
// GUESS: they also do with a dictionary that would select another representation.
// Test: tests/appkit-nsimage-nowin-selectors.m
- (NSImage *) _imageWithConfiguration: (id) configuration {
    return self;
}

- (NSImageSymbolConfiguration *) symbolConfiguration {
    return NS_EXTRA(NSImage, self)->_symbolConfiguration;
}

- (NSEdgeInsets) capInsets {
    return NS_EXTRA(NSImage, self)->_capInsets;
}

- (void) setCapInsets: (NSEdgeInsets) capInsets {
    NS_EXTRA(NSImage, self)->_capInsets = capInsets;
}

- (NSImageResizingMode) resizingMode {
    return NS_EXTRA(NSImage, self)->_resizingMode;
}

- (void) setResizingMode: (NSImageResizingMode) resizingMode {
    NS_EXTRA(NSImage, self)->_resizingMode = resizingMode;
}

@end

// The point size macOS gives each text style, from the table of built-in text styles in the Human Interface
// Guidelines; 13 (the body) for a style it does not know.
static CGFloat symbolTextStylePointSize(NSFontTextStyle style) {
    static const struct { NSString *const *style; CGFloat pointSize; } sizes[] = {
        { &NSFontTextStyleLargeTitle, 26 }, { &NSFontTextStyleTitle1, 22 }, { &NSFontTextStyleTitle2, 17 },
        { &NSFontTextStyleTitle3, 15 }, { &NSFontTextStyleHeadline, 13 }, { &NSFontTextStyleSubheadline, 11 },
        { &NSFontTextStyleBody, 13 }, { &NSFontTextStyleCallout, 12 }, { &NSFontTextStyleFootnote, 10 },
        { &NSFontTextStyleCaption1, 10 }, { &NSFontTextStyleCaption2, 10 },
    };
    for (size_t i = 0; i < sizeof(sizes) / sizeof(sizes[0]); i++)
        if ([style isEqualToString: *sizes[i].style])
            return sizes[i].pointSize;
    return 13;
}

// NSDrawThreePartImage and NSDrawNinePartImage. Not documented by Apple: a nil or empty piece
// draws nothing, and caps too big for the frame are clipped to it, the later one on top.
typedef struct {
    NSImage *image;
    NSRect rect;
    NSSize tile;
} NSPartImage;

// Moves the edges to whole device pixels, so that tiles of whole points share none.
static NSRect pixelAlignedFrame(NSRect frame)
{
    CGAffineTransform m = CGContextGetUserSpaceToDeviceSpaceTransform(NSCurrentGraphicsPort());
    if (NSIsEmptyRect(frame) || m.b != 0 || m.c != 0 || m.a == 0 || m.d == 0)
        return frame;
    CGRect device = CGRectApplyAffineTransform(NSRectToCGRect(frame), m);
    CGFloat x = round(CGRectGetMinX(device)), y = round(CGRectGetMinY(device));
    device = CGRectMake(x, y, MAX(round(CGRectGetMaxX(device)) - x, 1), MAX(round(CGRectGetMaxY(device)) - y, 1));
    return NSRectFromCGRect(CGRectApplyAffineTransform(device, CGAffineTransformInvert(m)));
}

static void drawPartImages(NSRect frame, const NSPartImage *parts, int count,
                           NSCompositingOperation operation, CGFloat alpha, BOOL flipped)
{
    if (NSIsEmptyRect(frame) || !isfinite(NSMinX(frame)) || !isfinite(NSMinY(frame)) ||
        !isfinite(NSWidth(frame)) || !isfinite(NSHeight(frame)))
        return;

    CGContextRef context = NSCurrentGraphicsPort();
    CGContextSaveGState(context);
    CGContextClipToRect(context, NSRectToCGRect(frame));
    // One sample at each pixel's centre gives a pixel to one of two abutting tiles. The shift, far
    // below a pixel, keeps a shared edge off the centres, where the last bit of a coordinate decides.
    O2ContextSetAntialiasingQuality((O2ContextRef) context, 1);
    CGContextTranslateCTM(context, -1.7e-7, -1.3e-7);
    for (int i = 0; i < count; i++)
        [parts[i].image _drawTiledInRect: parts[i].rect tileSize: parts[i].tile fromRect: NSZeroRect
                               operation: operation fraction: alpha flipped: flipped];
    CGContextRestoreGState(context);
}

// A message to nil leaves a struct result unset in the 32-bit PowerPC slice
static NSSize partSize(NSImage *image) {
    return image != nil ? [image size] : NSZeroSize;
}

void NSDrawThreePartImage(NSRect frame, NSImage *startCap, NSImage *centerFill,
                          NSImage *endCap, BOOL vertical,
                          NSCompositingOperation operation, CGFloat alpha,
                          BOOL flipped)
{
    frame = pixelAlignedFrame(frame);
    CGFloat x = NSMinX(frame), y = NSMinY(frame), w = NSWidth(frame), h = NSHeight(frame);
    // The centre comes first, so that the caps are on top. A piece is scaled across the
    // frame and keeps its own length along it.
    NSPartImage parts[3] = {{centerFill}, {startCap}, {endCap}};
    if (vertical) {
        // Documented: the start cap is at the top of the screen unflipped and at the bottom
        // flipped, which is the maximum y in both.
        CGFloat start = partSize(startCap).height, end = partSize(endCap).height;
        parts[0].rect = NSMakeRect(x, y + end, w, h - start - end);
        parts[0].tile = NSMakeSize(w, partSize(centerFill).height);
        parts[1].rect = NSMakeRect(x, NSMaxY(frame) - start, w, start);
        parts[2].rect = NSMakeRect(x, y, w, end);
    } else {
        CGFloat start = partSize(startCap).width, end = partSize(endCap).width;
        parts[0].rect = NSMakeRect(x + start, y, w - start - end, h);
        parts[0].tile = NSMakeSize(partSize(centerFill).width, h);
        parts[1].rect = NSMakeRect(x, y, start, h);
        parts[2].rect = NSMakeRect(NSMaxX(frame) - end, y, end, h);
    }
    parts[1].tile = parts[1].rect.size;
    parts[2].tile = parts[2].rect.size;
    drawPartImages(frame, parts, 3, operation, alpha, flipped);
}

void NSDrawNinePartImage(NSRect frame, NSImage *topLeftCorner,
                         NSImage *topEdgeFill, NSImage *topRightCorner,
                         NSImage *leftEdgeFill, NSImage *centerFill,
                         NSImage *rightEdgeFill, NSImage *bottomLeftCorner,
                         NSImage *bottomEdgeFill, NSImage *bottomRightCorner,
                         NSCompositingOperation operation, CGFloat alpha,
                         BOOL flipped)
{
    NSImage *images[9] = {topLeftCorner,    topEdgeFill,    topRightCorner,
                          leftEdgeFill,     centerFill,     rightEdgeFill,
                          bottomLeftCorner, bottomEdgeFill, bottomRightCorner};
    frame = pixelAlignedFrame(frame);
    // Documented: the top left and bottom right corners give the thickness of the edges,
    // and the other two corners are scaled to fit.
    NSSize first = partSize(topLeftCorner), last = partSize(bottomRightCorner);
    CGFloat columnX[3] = {NSMinX(frame), NSMinX(frame) + first.width, NSMaxX(frame) - last.width};
    CGFloat columnW[3] = {first.width, NSWidth(frame) - first.width - last.width, last.width};
    // Rows from the top, which flipped says is the minimum y.
    CGFloat rowH[3] = {first.height, NSHeight(frame) - first.height - last.height, last.height};
    CGFloat rowY[3] = {flipped ? NSMinY(frame) : NSMaxY(frame) - first.height,
                       NSMinY(frame) + (flipped ? first.height : last.height),
                       flipped ? NSMaxY(frame) - last.height : NSMinY(frame)};

    NSPartImage parts[9];
    for (int i = 0; i < 9; i++) {
        int row = i / 3, column = i % 3;
        NSRect rect = NSMakeRect(columnX[column], rowY[row], columnW[column], rowH[row]);
        NSSize tile = rect.size;
        if (column == 1)
            tile.width = partSize(images[i]).width;
        if (row == 1)
            tile.height = partSize(images[i]).height;
        parts[i] = (NSPartImage){images[i], rect, tile};
    }
    drawPartImages(frame, parts, 9, operation, alpha, flipped);
}

@implementation NSImage (NSAssetCatalogSymbol)

- (void) _setCatalogSymbolSource: (NSAssetCatalog *) catalog name: (NSString *) name {
    [NS_EXTRA(NSImage, self)->_catalogSymbolSource release];
    NS_EXTRA(NSImage, self)->_catalogSymbolSource = [catalog retain];
    [NS_EXTRA(NSImage, self)->_symbolName release];
    NS_EXTRA(NSImage, self)->_symbolName = [name copy];
    if (NS_EXTRA(NSImage, self)->_symbolConfiguration == nil)
        NS_EXTRA(NSImage, self)->_symbolConfiguration = [[NSImageSymbolConfiguration configurationWithScale: 0] retain];
}

@end

static char symbolColorRenderingModeKey, symbolVariableValueModeKey;

@implementation NSImageSymbolConfiguration

// The catalog renderer does not supply gradient layers or variable-draw geometry.
+ (instancetype) configurationWithColorRenderingMode: (NSImageSymbolColorRenderingMode) mode {
    if (mode != NSImageSymbolColorRenderingModeFlat && mode != NSImageSymbolColorRenderingModeGradient)
        mode = NSImageSymbolColorRenderingModeAutomatic;
    NSImageSymbolConfiguration *result = [[[self alloc] init] autorelease];
    objc_setAssociatedObject(result, &symbolColorRenderingModeKey,
        [NSNumber numberWithInteger: mode], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return result;
}

+ (instancetype) configurationWithVariableValueMode: (NSImageSymbolVariableValueMode) mode {
    if (mode != NSImageSymbolVariableValueModeColor && mode != NSImageSymbolVariableValueModeDraw)
        mode = NSImageSymbolVariableValueModeAutomatic;
    NSImageSymbolConfiguration *result = [[[self alloc] init] autorelease];
    objc_setAssociatedObject(result, &symbolVariableValueModeKey,
        [NSNumber numberWithInteger: mode], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return result;
}

- (void) dealloc {
    [_paletteColors release];
    [_hierarchicalColor release];
    [_textStyle release];
    [super dealloc];
}

+ (instancetype) configurationWithHierarchicalColor: (NSColor *) color {
    NSImageSymbolConfiguration *result = [[[self alloc] init] autorelease];
    // Like the palette, kept but not drawn: the placeholder has one layer.
    result->_hierarchicalColor = [color retain];
    return result;
}

+ (instancetype) configurationPreferringMulticolor {
    NSImageSymbolConfiguration *result = [[[self alloc] init] autorelease];
    result->_prefersMulticolor = YES;
    return result;
}

+ (instancetype) configurationPreferringMonochrome {
    NSImageSymbolConfiguration *result = [[[self alloc] init] autorelease];
    result->_prefersMonochrome = YES;
    return result;
}

+ (instancetype) configurationPreferringHierarchical {
    NSImageSymbolConfiguration *result = [[[self alloc] init] autorelease];
    result->_prefersHierarchical = YES;
    return result;
}

+ (instancetype) configurationWithTextStyle: (NSFontTextStyle) style
                                      scale: (NSImageSymbolScale) scale
{
    NSImageSymbolConfiguration *result = [[[self alloc] init] autorelease];
    // Kept but not used to size the placeholder: the point size of each text
    // style is not part of the public contract.
    result->_textStyle = [style copy];
    result->_scale = scale;
    return result;
}

+ (instancetype) configurationWithTextStyle: (NSFontTextStyle) style {
    return [self configurationWithTextStyle: style scale: 0];
}

+ (instancetype) configurationWithPaletteColors: (NSArray<NSColor *> *) colors {
    NSImageSymbolConfiguration *result = [[[self alloc] init] autorelease];
    // Keep immutable configuration state even when the caller passes a mutable
    // array. The generic template placeholder has no palette layers to color.
    result->_paletteColors = [colors copy];
    return result;
}

+ (instancetype) configurationWithPointSize: (CGFloat) pointSize
                                     weight: (NSFontWeight) weight
                                      scale: (NSImageSymbolScale) scale
{
    NSImageSymbolConfiguration *result = [[[self alloc] init] autorelease];
    result->_pointSize = pointSize;
    result->_weight = weight;
    result->_scale = scale;
    return result;
}

+ (instancetype) configurationWithPointSize: (CGFloat) pointSize
                                     weight: (NSFontWeight) weight
{
    return [self configurationWithPointSize: pointSize
                                     weight: weight
                                      scale: 0];
}

+ (instancetype) configurationWithScale: (NSImageSymbolScale) scale {
    return [self configurationWithPointSize: 0 weight: 0 scale: scale];
}

- (NSImageSymbolConfiguration *) configurationByApplyingConfiguration:
        (NSImageSymbolConfiguration *) configuration
{
    // A copy is the receiver itself, so the result is a new object:
    // configurations are immutable.
    NSImageSymbolConfiguration *result =
            [[[[self class] alloc] init] autorelease];
    NSArray<NSColor *> *paletteColors = _paletteColors;
    NSColor *hierarchicalColor = _hierarchicalColor;
    NSFontTextStyle textStyle = _textStyle;

    result->_pointSize = _pointSize;
    result->_weight = _weight;
    result->_scale = _scale;
    result->_prefersMulticolor = _prefersMulticolor;
    result->_prefersMonochrome = _prefersMonochrome;
    result->_prefersHierarchical = _prefersHierarchical;

    if (configuration != nil) {
        // GUESS: a point size and a text style are two ways to give the size,
        // so the one in the argument replaces the other in the receiver. The
        // reference says only that the argument's values take priority.
        if (configuration->_pointSize > 0) {
            result->_pointSize = configuration->_pointSize;
            result->_weight = configuration->_weight;
            textStyle = nil;
        }
        if (configuration->_scale != 0)
            result->_scale = configuration->_scale;
        if (configuration->_paletteColors != nil)
            paletteColors = configuration->_paletteColors;
        if (configuration->_hierarchicalColor != nil)
            hierarchicalColor = configuration->_hierarchicalColor;
        if (configuration->_textStyle != nil) {
            textStyle = configuration->_textStyle;
            result->_pointSize = 0;
            result->_weight = 0;
        }
        // The argument's values take priority, with one exception observed by black-box test on macOS 26.7.3
        // (rendered output of the receiver/argument pairs): a monochrome or hierarchical preference in the
        // argument replaces the receiver's preference, but a multicolor preference in the argument applies only
        // when the receiver has no monochrome, hierarchical or multicolor preference of its own to keep.
        // Test: appkit-symbol-configuration-factories.m, test_preferences
        if (configuration->_prefersMonochrome || configuration->_prefersHierarchical) {
            result->_prefersMulticolor = NO;
            result->_prefersMonochrome = configuration->_prefersMonochrome;
            result->_prefersHierarchical = configuration->_prefersHierarchical;
        } else if (configuration->_prefersMulticolor && !_prefersMonochrome && !_prefersHierarchical) {
            result->_prefersMulticolor = YES;
        }
    }

    result->_paletteColors = [paletteColors copy];
    result->_hierarchicalColor = [hierarchicalColor retain];
    result->_textStyle = [textStyle copy];
    const void *modeKeys[] = {&symbolColorRenderingModeKey, &symbolVariableValueModeKey};
    for (size_t i = 0; i < sizeof modeKeys / sizeof modeKeys[0]; i++) {
        id mode = objc_getAssociatedObject(configuration, modeKeys[i]);
        if (mode == nil)
            mode = objc_getAssociatedObject(self, modeKeys[i]);
        if (mode != nil)
            objc_setAssociatedObject(result, modeKeys[i], mode, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return result;
}

- copyWithZone: (NSZone *) zone {
    return [self retain];
}

// Keys as written by ibtool and by AppKit's own archiving of a configuration.
+ (BOOL) supportsSecureCoding {
    return YES;
}

- (instancetype) initWithCoder: (NSCoder *) coder {
    if ((self = [super init]) == nil)
        return nil;
    _pointSize = [coder decodeDoubleForKey: @"NSPointSize"];
    _weight = [coder decodeDoubleForKey: @"NSFontWeight"];
    _scale = (NSImageSymbolScale) [coder decodeIntegerForKey: @"NSSymbolScale"];
    objc_setAssociatedObject(self, &symbolColorRenderingModeKey,
        [coder decodeObjectOfClass: [NSNumber class] forKey: @"DarlingSymbolColorRenderingMode"], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(self, &symbolVariableValueModeKey,
        [coder decodeObjectOfClass: [NSNumber class] forKey: @"DarlingSymbolVariableValueMode"], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return self;
}

- (void) encodeWithCoder: (NSCoder *) coder {
    [coder encodeDouble: _pointSize forKey: @"NSPointSize"];
    [coder encodeDouble: _weight forKey: @"NSFontWeight"];
    [coder encodeInteger: _scale forKey: @"NSSymbolScale"];
    id rendering = objc_getAssociatedObject(self, &symbolColorRenderingModeKey);
    id variable = objc_getAssociatedObject(self, &symbolVariableValueModeKey);
    if (rendering != nil)
        [coder encodeObject: rendering forKey: @"DarlingSymbolColorRenderingMode"];
    if (variable != nil)
        [coder encodeObject: variable forKey: @"DarlingSymbolVariableValueMode"];
}

- (BOOL) isEqual: (id) other {
    if (other == self)
        return YES;
    if (![other isKindOfClass: [NSImageSymbolConfiguration class]])
        return NO;
    NSImageSymbolConfiguration *o = other;
    const void *modeKeys[] = {&symbolColorRenderingModeKey, &symbolVariableValueModeKey};
    for (size_t i = 0; i < sizeof modeKeys / sizeof modeKeys[0]; i++) {
        id a = objc_getAssociatedObject(self, modeKeys[i]);
        id b = objc_getAssociatedObject(o, modeKeys[i]);
        if (a != b && ![a isEqual: b])
            return NO;
    }
    return o->_pointSize == _pointSize && o->_weight == _weight &&
           o->_scale == _scale &&
           o->_prefersMulticolor == _prefersMulticolor &&
           o->_prefersMonochrome == _prefersMonochrome &&
           o->_prefersHierarchical == _prefersHierarchical &&
           (o->_textStyle == _textStyle || [o->_textStyle isEqual: _textStyle]) &&
           (o->_paletteColors == _paletteColors ||
            [o->_paletteColors isEqual: _paletteColors]) &&
           (o->_hierarchicalColor == _hierarchicalColor ||
            [o->_hierarchicalColor isEqual: _hierarchicalColor]);
}

- (NSUInteger) hash {
    return (NSUInteger) (_pointSize * 31) ^ (NSUInteger) _scale ^
           [_paletteColors hash];
}

- (CGFloat) _requestedPointSize {
    return _pointSize;
}

- (CGFloat) _requestedWeight {
    return _weight;
}

- (NSImageSymbolScale) _requestedScale {
    return _scale;
}

- (NSFontTextStyle) _requestedTextStyle {
    return _textStyle;
}

// Side of the square placeholder: the point size (default: the system font
// size) plus a little padding, adjusted for the symbol scale.
- (CGFloat) _placeholderSide {
    CGFloat pointSize = _pointSize > 0 ? _pointSize : 13.0;
    CGFloat factor = 1.0;
    if (_scale == NSImageSymbolScaleSmall)
        factor = 0.8;
    else if (_scale == NSImageSymbolScaleLarge)
        factor = 1.3;
    return ceil(pointSize * factor + 3.0);
}

@end

@implementation NSImage (NSTemplateDrawing)

// The image is drawn into a transparency layer and the colour is put where it left coverage
// (source-in), so that only the shape of the image is kept, not its colours.
- (void) _drawTemplateInRect: (NSRect) rect color: (NSColor *) color fraction: (CGFloat) fraction {
    CGContextRef context = [[NSGraphicsContext currentContext] graphicsPort];

    CGContextSaveGState(context);
    CGContextSetAlpha(context, fraction);
    CGContextBeginTransparencyLayerWithRect(context, rect, NULL);
    [self drawInRect: rect fromRect: NSZeroRect operation: NSCompositeSourceOver fraction: 1.0];
    [color setFill];
    NSRectFillUsingOperation(rect, NSCompositeSourceIn);
    CGContextEndTransparencyLayer(context);
    CGContextRestoreGState(context);
}

- (NSImage *) _imageTintedWithColor: (NSColor *) color {
    NSImage *original = [[self retain] autorelease];
    NSSize size = [self size];
#if __BLOCKS__
    NSImage *tinted = [NSImage imageWithSize: size
                                     flipped: NO
                              drawingHandler: ^BOOL(NSRect rect) {
        [original _drawTemplateInRect: NSMakeRect(0, 0, size.width, size.height) color: color fraction: 1.0];
        return YES;
    }];
#else
    // drawn once, at the size of the image
    NSImage *tinted = [[[NSImage alloc] initWithSize: size] autorelease];
    [tinted lockFocus];
    [original _drawTemplateInRect: NSMakeRect(0, 0, size.width, size.height) color: color fraction: 1.0];
    [tinted unlockFocus];
#endif /* __BLOCKS__ */

    return tinted;
}

@end

@implementation NSBundle (NSImage)

- (NSString *) _pathForImageFileNamed: (NSString *) name {
    NSString *extension = [name pathExtension];
    if (extension && extension.length) {
        NSString *baseName = [name stringByDeletingPathExtension];
        NSString *path = [self pathForResource: baseName ofType: extension];
        // "com.example.icon" has a path extension that is not an image type:
        // fall through and try the image types on the whole name.
        if (path != nil)
            return path;
    }
    NSArray *types = [NSImage imageFileTypes];
    int i, count = [types count];

    for (i = 0; i < count; i++) {
        NSString *type = [types objectAtIndex: i];
        NSString *path = [self pathForResource: name ofType: type];

        if (path != nil)
            return path;
    }

    // An extension written in capitals ("icon.PDF") is found on macOS, whose file system ignores case by default.
    for (i = 0; i < count; i++) {
        NSString *path = [self pathForResource: name ofType: [[types objectAtIndex: i] uppercaseString]];

        if (path != nil)
            return path;
    }

    return [self pathForResource: [name stringByDeletingPathExtension]
                          ofType: [name pathExtension]];
}

static void addScaledFileNames(NSMutableSet *names, NSString *folder, BOOL localized) {
    for (NSString *file in [[NSFileManager defaultManager] contentsOfDirectoryAtPath: folder error: NULL]) {
        NSString *name = [file stringByDeletingPathExtension];
        if ([name hasSuffix: @"@2x"] || [name hasSuffix: @"@3x"])
            [names addObject: name];
        else if (localized && [[file pathExtension] isEqualToString: @"lproj"])
            addScaledFileNames(names, [folder stringByAppendingPathComponent: file], NO);
    }
}

// The names of the files for scales of 2 and 3 in all localizations, without their extensions. Listed once, because
// most images have no such file and looking for one means a search for each image type.
- (NSSet *) _scaledFileNames {
    static char key;
    NSSet *result = objc_getAssociatedObject(self, &key);

    if (result == nil) {
        NSMutableSet *names = [NSMutableSet set];
        addScaledFileNames(names, [self resourcePath], YES);
        objc_setAssociatedObject(self, &key, names, OBJC_ASSOCIATION_RETAIN);
        result = names;
    }
    return result;
}

- (NSString *) _pathForImageFileNamed: (NSString *) name scale: (int) scale {
    if (scale == 1 || name == nil)
        return [self _pathForImageFileNamed: name];

    NSString *scaled = [name stringByAppendingFormat: @"@%dx", scale];
    // The list has no files of other folders.
    if ([name rangeOfString: @"/"].location == NSNotFound && ![[self _scaledFileNames] containsObject: scaled])
        return nil;
    return [self _pathForImageFileNamed: scaled];
}

// The file for a scale of 1, else the one for 2 or 3.
- (NSString *) pathForImageResource: (NSString *) name {
    NSString *path = nil;
    for (int scale = 1; path == nil && scale <= 3; scale++)
        path = [self _pathForImageFileNamed: name scale: scale];
    return path;
}

// One image with the bitmaps of "name@3x", "name@2x" and "name", which can be files of different types.
- (NSImage *) _imageFromFilesNamed: (NSString *) name {
    NSImage *result = nil;

    for (int scale = 3; scale >= 1; scale--) {
        NSString *path = [self _pathForImageFileNamed: name scale: scale];
        NSImage *image = path != nil ? [[[NSImage alloc] initWithContentsOfFile: path] autorelease] : nil;
        if (result == nil)
            result = image;
        else
            [result addRepresentations: [image representations]];
    }
    return result;
}

- (NSURL *) URLForImageResource: (NSString *) name {
    NSString *path = [self pathForImageResource: name];
    if (path == nil)
        return nil;
    return [NSURL fileURLWithPath: path];
}

// The image files of the bundle, else an image set of its asset catalog.
- (NSImage *) imageForResource: (NSString *) name {
    NSImage *image = [self _imageFromFilesNamed: name];
    return image != nil ? image : [[NSAssetCatalog catalogForBundle: self] imageNamed: name];
}

@end

// Values observed on macOS 26.1 (black-box probe of the exported symbols).
NSString *const NSImageHintSymbolNamedColorOverrides = @"NSImageHintSymbolNamedColorOverrides";
NSString *const NSImageNameDropDownIndicatorTemplate = @"NSDropDownIndicatorTemplate";
NSString *const NSImageNameSecurity = @"NSSecurity";
NSString *const NSImageNameTouchBarCloseTemplate = @"NSTouchBarCloseTemplate";

@implementation NSImageRep (NSAssetCatalogAppearance)

- (void) _setCatalogDarkAppearance: (BOOL) dark {
    objc_setAssociatedObject(self, &catalogAppearanceKey, [NSNumber numberWithBool: dark],
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

@end

#if __OBJC2__ && __BLOCKS__
@implementation NSImage (NSItemProvider)

// QUIRK: these are the image types without the vector formats PDF and SVG, JPEG, PNG and GIF first. public.image is not
// listed, so a provider that has registered nothing more specific cannot give an image. Undocumented; black-box
// observation on macOS 26.7.3 (tier 2). Test: tests/appkit-image-item-provider.m
+ (NSArray<NSString *> *) readableTypeIdentifiersForItemProvider {
    // The order decides what is read, and +imageTypes has none.
    NSMutableArray *rest = [NSMutableArray arrayWithArray: [self imageTypes]];
    [rest removeObject: @"com.adobe.pdf"];
    [rest removeObject: @"public.svg-image"];
    [rest sortUsingSelector: @selector(compare:)];
    NSMutableArray *types = [NSMutableArray array];
    for (NSString *type in [NSArray arrayWithObjects: @"public.jpeg", @"public.png", @"com.compuserve.gif",
                                                      @"public.tiff", nil]) {
        if ([rest containsObject: type]) {
            [types addObject: type];
            [rest removeObject: type];
        }
    }
    [types addObjectsFromArray: rest];
    return types;
}

// QUIRK: data that is not an image gives NSItemProviderUnavailableCoercionError. Undocumented; black-box observation on
// macOS 26.7.3 (tier 2). Test: tests/appkit-image-item-provider.m
+ (instancetype) objectWithItemProviderData: (NSData *) data
                             typeIdentifier: (NSString *) typeIdentifier
                                      error: (NSError **) outError
{
    NSImage *image = [[[self alloc] initWithData: data] autorelease];
    if (image == nil && outError != NULL)
        *outError = [NSError errorWithDomain: NSItemProviderErrorDomain
                                        code: NSItemProviderUnavailableCoercionError
                                    userInfo: nil];
    return image;
}

// Highest fidelity first, as documented: TIFF holds every representation, JPEG has no transparency. macOS lists more
// types, and in another order.
+ (NSArray<NSString *> *) writableTypeIdentifiersForItemProvider {
    return [NSArray arrayWithObjects: @"public.tiff", @"public.png", @"public.jpeg", nil];
}

- (NSProgress *) loadDataWithTypeIdentifier: (NSString *) typeIdentifier
           forItemProviderCompletionHandler: (void (^)(NSData *, NSError *)) completionHandler
{
    NSData *data = nil;
    BOOL png = [typeIdentifier isEqualToString: @"public.png"];
    if ([typeIdentifier isEqualToString: @"public.tiff"])
        data = [self TIFFRepresentation];
    else if (png || [typeIdentifier isEqualToString: @"public.jpeg"]) {
        // These hold one bitmap: the one with the most pixels.
        NSBitmapImageRep *best = nil;
        for (NSBitmapImageRep *rep in [NSBitmapImageRep imageRepsWithData: [self TIFFRepresentation]]) {
            if (best == nil || [rep pixelsWide] * [rep pixelsHigh] > [best pixelsWide] * [best pixelsHigh])
                best = rep;
        }
        data = [best representationUsingType: png ? NSPNGFileType : NSJPEGFileType
                                  properties: [NSDictionary dictionary]];
    }
    NSError *error = nil;
    if (data == nil)
        error = [NSError errorWithDomain: NSItemProviderErrorDomain
                                    code: NSItemProviderItemUnavailableError
                                userInfo: nil];
    completionHandler(data, error);
    return nil;
}

@end
#endif /* __OBJC2__ && __BLOCKS__ */
