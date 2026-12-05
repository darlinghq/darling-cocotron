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

#import <AppKit/NSAssetCatalog.h>
#import <AppKit/NSBitmapImageRep.h>
#import <AppKit/NSBezierPath.h>
#import <AppKit/NSCachedImageRep.h>
#import <AppKit/NSColor.h>
#import <AppKit/NSCustomImageRep.h>
#import <AppKit/NSEPSImageRep.h>
#import <AppKit/NSGraphicsContextFunctions.h>
#import <AppKit/NSImage.h>
#import <AppKit/NSImageRep.h>
#import <AppKit/NSPDFImageRep.h>
#import <AppKit/NSPasteboard.h>
#import <AppKit/NSRaise.h>
#import <Foundation/NSKeyedArchiver.h>
#import <objc/runtime.h>
#include <math.h>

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

NSImageName const NSImageNameTouchBarDeleteTemplate =
        @"NSTouchBarDeleteTemplate";
NSImageName const NSImageNameTouchBarPauseTemplate = @"NSTouchBarPauseTemplate";
NSImageName const NSImageNameTouchBarPlayTemplate = @"NSTouchBarPlayTemplate";
NSImageName const NSImageNameTouchBarRecordStopTemplate =
        @"NSTouchBarRecordStopTemplate";
NSImageName const NSImageNameTouchBarAddDetailTemplate =
        @"NSImageNameTouchBarAddDetailTemplate";
NSImageName const NSImageNameTouchBarAddTemplate =
        @"NSImageNameTouchBarAddTemplate";
NSImageName const NSImageNameTouchBarAlarmTemplate =
        @"NSImageNameTouchBarAlarmTemplate";
NSImageName const NSImageNameTouchBarAudioInputMuteTemplate =
        @"NSImageNameTouchBarAudioInputMuteTemplate";
NSImageName const NSImageNameTouchBarAudioInputTemplate =
        @"NSImageNameTouchBarAudioInputTemplate";
NSImageName const NSImageNameTouchBarAudioOutputMuteTemplate =
        @"NSImageNameTouchBarAudioOutputMuteTemplate";
NSImageName const NSImageNameTouchBarAudioOutputVolumeHighTemplate =
        @"NSImageNameTouchBarAudioOutputVolumeHighTemplate";
NSImageName const NSImageNameTouchBarAudioOutputVolumeLowTemplate =
        @"NSImageNameTouchBarAudioOutputVolumeLowTemplate";
NSImageName const NSImageNameTouchBarAudioOutputVolumeMediumTemplate =
        @"NSImageNameTouchBarAudioOutputVolumeMediumTemplate";
NSImageName const NSImageNameTouchBarAudioOutputVolumeOffTemplate =
        @"NSImageNameTouchBarAudioOutputVolumeOffTemplate";
NSImageName const NSImageNameTouchBarBookmarksTemplate =
        @"NSImageNameTouchBarBookmarksTemplate";
NSImageName const NSImageNameTouchBarColorPickerFill =
        @"NSImageNameTouchBarColorPickerFill";
NSImageName const NSImageNameTouchBarColorPickerFont =
        @"NSImageNameTouchBarColorPickerFont";
NSImageName const NSImageNameTouchBarColorPickerStroke =
        @"NSImageNameTouchBarColorPickerStroke";
NSImageName const NSImageNameTouchBarCommunicationAudioTemplate =
        @"NSImageNameTouchBarCommunicationAudioTemplate";
NSImageName const NSImageNameTouchBarCommunicationVideoTemplate =
        @"NSImageNameTouchBarCommunicationVideoTemplate";
NSImageName const NSImageNameTouchBarComposeTemplate =
        @"NSImageNameTouchBarComposeTemplate";
NSImageName const NSImageNameTouchBarDownloadTemplate =
        @"NSImageNameTouchBarDownloadTemplate";
NSImageName const NSImageNameTouchBarEnterFullScreenTemplate =
        @"NSImageNameTouchBarEnterFullScreenTemplate";
NSImageName const NSImageNameTouchBarExitFullScreenTemplate =
        @"NSImageNameTouchBarExitFullScreenTemplate";
NSImageName const NSImageNameTouchBarFastForwardTemplate =
        @"NSImageNameTouchBarFastForwardTemplate";
NSImageName const NSImageNameTouchBarFolderCopyToTemplate =
        @"NSImageNameTouchBarFolderCopyToTemplate";
NSImageName const NSImageNameTouchBarFolderMoveToTemplate =
        @"NSImageNameTouchBarFolderMoveToTemplate";
NSImageName const NSImageNameTouchBarFolderTemplate =
        @"NSImageNameTouchBarFolderTemplate";
NSImageName const NSImageNameTouchBarGetInfoTemplate =
        @"NSImageNameTouchBarGetInfoTemplate";
NSImageName const NSImageNameTouchBarGoBackTemplate =
        @"NSImageNameTouchBarGoBackTemplate";
NSImageName const NSImageNameTouchBarGoDownTemplate =
        @"NSImageNameTouchBarGoDownTemplate";
NSImageName const NSImageNameTouchBarGoForwardTemplate =
        @"NSImageNameTouchBarGoForwardTemplate";
NSImageName const NSImageNameTouchBarGoUpTemplate =
        @"NSImageNameTouchBarGoUpTemplate";
NSImageName const NSImageNameTouchBarHistoryTemplate =
        @"NSImageNameTouchBarHistoryTemplate";
NSImageName const NSImageNameTouchBarIconViewTemplate =
        @"NSImageNameTouchBarIconViewTemplate";
NSImageName const NSImageNameTouchBarListViewTemplate =
        @"NSImageNameTouchBarListViewTemplate";
NSImageName const NSImageNameTouchBarMailTemplate =
        @"NSImageNameTouchBarMailTemplate";
NSImageName const NSImageNameTouchBarNewFolderTemplate =
        @"NSImageNameTouchBarNewFolderTemplate";
NSImageName const NSImageNameTouchBarNewMessageTemplate =
        @"NSImageNameTouchBarNewMessageTemplate";
NSImageName const NSImageNameTouchBarOpenInBrowserTemplate =
        @"NSImageNameTouchBarOpenInBrowserTemplate";
NSImageName const NSImageNameTouchBarPlayheadTemplate =
        @"NSImageNameTouchBarPlayheadTemplate";
NSImageName const NSImageNameTouchBarPlayPauseTemplate =
        @"NSImageNameTouchBarPlayPauseTemplate";
NSImageName const NSImageNameTouchBarQuickLookTemplate =
        @"NSImageNameTouchBarQuickLookTemplate";
NSImageName const NSImageNameTouchBarRecordStartTemplate =
        @"NSImageNameTouchBarRecordStartTemplate";
NSImageName const NSImageNameTouchBarRefreshTemplate =
        @"NSImageNameTouchBarRefreshTemplate";
NSImageName const NSImageNameTouchBarRemoveTemplate =
        @"NSImageNameTouchBarRemoveTemplate";
NSImageName const NSImageNameTouchBarRewindTemplate =
        @"NSImageNameTouchBarRewindTemplate";
NSImageName const NSImageNameTouchBarRotateLeftTemplate =
        @"NSImageNameTouchBarRotateLeftTemplate";
NSImageName const NSImageNameTouchBarRotateRightTemplate =
        @"NSImageNameTouchBarRotateRightTemplate";
NSImageName const NSImageNameTouchBarSearchTemplate =
        @"NSImageNameTouchBarSearchTemplate";
NSImageName const NSImageNameTouchBarShareTemplate =
        @"NSImageNameTouchBarShareTemplate";
NSImageName const NSImageNameTouchBarSidebarTemplate =
        @"NSImageNameTouchBarSidebarTemplate";
NSImageName const NSImageNameTouchBarSkipAhead15SecondsTemplate =
        @"NSImageNameTouchBarSkipAhead15SecondsTemplate";
NSImageName const NSImageNameTouchBarSkipAhead30SecondsTemplate =
        @"NSImageNameTouchBarSkipAhead30SecondsTemplate";
NSImageName const NSImageNameTouchBarSkipAheadTemplate =
        @"NSImageNameTouchBarSkipAheadTemplate";
NSImageName const NSImageNameTouchBarSkipBack15SecondsTemplate =
        @"NSImageNameTouchBarSkipBack15SecondsTemplate";
NSImageName const NSImageNameTouchBarSkipBack30SecondsTemplate =
        @"NSImageNameTouchBarSkipBack30SecondsTemplate";
NSImageName const NSImageNameTouchBarSkipBackTemplate =
        @"NSImageNameTouchBarSkipBackTemplate";
NSImageName const NSImageNameTouchBarSkipToEndTemplate =
        @"NSImageNameTouchBarSkipToEndTemplate";
NSImageName const NSImageNameTouchBarSkipToStartTemplate =
        @"NSImageNameTouchBarSkipToStartTemplate";
NSImageName const NSImageNameTouchBarSlideshowTemplate =
        @"NSImageNameTouchBarSlideshowTemplate";
NSImageName const NSImageNameTouchBarTagIconTemplate =
        @"NSImageNameTouchBarTagIconTemplate";
NSImageName const NSImageNameTouchBarTextBoldTemplate =
        @"NSImageNameTouchBarTextBoldTemplate";
NSImageName const NSImageNameTouchBarTextBoxTemplate =
        @"NSImageNameTouchBarTextBoxTemplate";
NSImageName const NSImageNameTouchBarTextCenterAlignTemplate =
        @"NSImageNameTouchBarTextCenterAlignTemplate";
NSImageName const NSImageNameTouchBarTextItalicTemplate =
        @"NSImageNameTouchBarTextItalicTemplate";
NSImageName const NSImageNameTouchBarTextJustifiedAlignTemplate =
        @"NSImageNameTouchBarTextJustifiedAlignTemplate";
NSImageName const NSImageNameTouchBarTextLeftAlignTemplate =
        @"NSImageNameTouchBarTextLeftAlignTemplate";
NSImageName const NSImageNameTouchBarTextListTemplate =
        @"NSImageNameTouchBarTextListTemplate";
NSImageName const NSImageNameTouchBarTextRightAlignTemplate =
        @"NSImageNameTouchBarTextRightAlignTemplate";
NSImageName const NSImageNameTouchBarTextStrikethroughTemplate =
        @"NSImageNameTouchBarTextStrikethroughTemplate";
NSImageName const NSImageNameTouchBarTextUnderlineTemplate =
        @"NSImageNameTouchBarTextUnderlineTemplate";
NSImageName const NSImageNameTouchBarUserAddTemplate =
        @"NSImageNameTouchBarUserAddTemplate";
NSImageName const NSImageNameTouchBarUserGroupTemplate =
        @"NSImageNameTouchBarUserGroupTemplate";
NSImageName const NSImageNameTouchBarUserTemplate =
        @"NSImageNameTouchBarUserTemplate";
NSImageName const NSImageNameTouchBarVolumeDownTemplate =
        @"NSImageNameTouchBarVolumeDownTemplate";
NSImageName const NSImageNameTouchBarVolumeUpTemplate =
        @"NSImageNameTouchBarVolumeUpTemplate";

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

@interface _NSDrawingHandlerImageRep : NSImageRep {
    BOOL (^_handler)(NSRect dstRect);
}
- (instancetype) initWithSize: (NSSize) size
                      handler: (BOOL (^)(NSRect dstRect)) handler;
@end

@implementation _NSDrawingHandlerImageRep

- (instancetype) initWithSize: (NSSize) size
                      handler: (BOOL (^)(NSRect dstRect)) handler
{
    if ((self = [super init]) != nil) {
        [self setSize: size];
        _handler = [handler copy];
    }
    return self;
}

- (void) dealloc {
    [_handler release];
    [super dealloc];
}

- (BOOL) draw {
    NSSize size = [self size];
    return _handler != nil ? _handler(NSMakeRect(0, 0, size.width, size.height))
                           : YES;
}

@end

@interface NSImage (NSImagePrivateCaching)
- (NSCachedImageRep *) _cachedImageRepCreateIfNeeded;
@end

@implementation NSImage

+ (NSArray *) imageTypes {
    return [NSImageRep imageTypes];
}

+ (instancetype) imageWithSize: (NSSize) size
                       flipped: (BOOL) flipped
                drawingHandler: (BOOL (^)(NSRect dstRect)) drawingHandler
{
    NSImage *image = [[[self alloc] initWithSize: size] autorelease];
    NSImageRep *rep = [[[_NSDrawingHandlerImageRep alloc]
            initWithSize: size
                 handler: drawingHandler] autorelease];

    [image setFlipped: flipped];
    [image addRepresentation: rep];
    return image;
}

+ (NSArray *) imageFileTypes {
    return [self imageUnfilteredFileTypes];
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

static NSImage *NSImageCreateStandardTemplateImage(NSString *name) {
    if (![name isEqualToString: NSImageNameActionTemplate] &&
        ![name isEqualToString: NSImageNameAddTemplate] &&
        ![name isEqualToString: NSImageNameRemoveTemplate] &&
        ![name isEqualToString: NSImageNameLeftFacingTriangleTemplate] &&
        ![name isEqualToString: NSImageNameRightFacingTriangleTemplate] &&
        ![name isEqualToString: NSImageNameGoLeftTemplate] &&
        ![name isEqualToString: NSImageNameGoRightTemplate] &&
        ![name isEqualToString: NSImageNameRefreshTemplate] &&
        ![name isEqualToString: NSImageNameStopProgressTemplate])
        return nil;

    const CGFloat size = 16.0;
    NSBitmapImageRep *bitmap = [[NSBitmapImageRep alloc]
            initWithBitmapDataPlanes: NULL
                          pixelsWide: 16
                          pixelsHigh: 16
                       bitsPerSample: 8
                     samplesPerPixel: 4
                            hasAlpha: YES
                            isPlanar: NO
                      colorSpaceName: NSDeviceRGBColorSpace
                         bytesPerRow: 0
                        bitsPerPixel: 32];
    if (bitmap == nil)
        return nil;

    NSGraphicsContext *context =
            [NSGraphicsContext graphicsContextWithBitmapImageRep: bitmap];
    if (context == nil) {
        [bitmap release];
        return nil;
    }

    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext: context];
    CGContextClearRect([context CGContext], NSMakeRect(0, 0, size, size));
    [[NSColor blackColor] set];

    if ([name isEqualToString: NSImageNameActionTemplate]) {
        NSBezierPath *gear = [NSBezierPath bezierPath];
        int i;
        for (i = 0; i < 32; i++) {
            CGFloat angle = ((CGFloat) i / 32.0) * 6.28318530718;
            CGFloat radius = (i % 4 < 2) ? 6.0 : 7.4;
            NSPoint point = NSMakePoint(8.0 + cos(angle) * radius,
                                        8.0 + sin(angle) * radius);
            if (i == 0)
                [gear moveToPoint: point];
            else
                [gear lineToPoint: point];
        }
        [gear closePath];
        [gear appendBezierPathWithOvalInRect: NSMakeRect(5.7, 5.7, 4.6, 4.6)];
        [gear setWindingRule: NSEvenOddWindingRule];
        [gear fill];
    } else if ([name isEqualToString: NSImageNameAddTemplate] ||
               [name isEqualToString: NSImageNameRemoveTemplate]) {
        NSBezierPath *mark = [NSBezierPath bezierPath];
        [mark setLineWidth: 2.0];
        [mark setLineCapStyle: NSRoundLineCapStyle];
        [mark moveToPoint: NSMakePoint(3.0, 8.0)];
        [mark lineToPoint: NSMakePoint(13.0, 8.0)];
        if ([name isEqualToString: NSImageNameAddTemplate]) {
            [mark moveToPoint: NSMakePoint(8.0, 3.0)];
            [mark lineToPoint: NSMakePoint(8.0, 13.0)];
        }
        [mark stroke];
    } else if ([name isEqualToString:
                       NSImageNameLeftFacingTriangleTemplate] ||
               [name isEqualToString:
                       NSImageNameRightFacingTriangleTemplate]) {
        BOOL pointsRight =
                [name isEqualToString: NSImageNameRightFacingTriangleTemplate];
        NSBezierPath *triangle = [NSBezierPath bezierPath];
        if (pointsRight) {
            [triangle moveToPoint: NSMakePoint(4.0, 2.5)];
            [triangle lineToPoint: NSMakePoint(12.5, 8.0)];
            [triangle lineToPoint: NSMakePoint(4.0, 13.5)];
        } else {
            [triangle moveToPoint: NSMakePoint(12.0, 2.5)];
            [triangle lineToPoint: NSMakePoint(3.5, 8.0)];
            [triangle lineToPoint: NSMakePoint(12.0, 13.5)];
        }
        [triangle closePath];
        [triangle fill];
    } else if ([name isEqualToString: NSImageNameGoLeftTemplate] ||
               [name isEqualToString: NSImageNameGoRightTemplate]) {
        BOOL pointsRight = [name isEqualToString: NSImageNameGoRightTemplate];
        NSBezierPath *shaft = [NSBezierPath bezierPath];
        [shaft setLineWidth: 2.0];
        [shaft setLineCapStyle: NSRoundLineCapStyle];
        if (pointsRight) {
            [shaft moveToPoint: NSMakePoint(3.0, 8.0)];
            [shaft lineToPoint: NSMakePoint(11.0, 8.0)];
        } else {
            [shaft moveToPoint: NSMakePoint(13.0, 8.0)];
            [shaft lineToPoint: NSMakePoint(5.0, 8.0)];
        }
        [shaft stroke];

        NSBezierPath *head = [NSBezierPath bezierPath];
        if (pointsRight) {
            [head moveToPoint: NSMakePoint(9.0, 12.0)];
            [head lineToPoint: NSMakePoint(13.0, 8.0)];
            [head lineToPoint: NSMakePoint(9.0, 4.0)];
        } else {
            [head moveToPoint: NSMakePoint(7.0, 12.0)];
            [head lineToPoint: NSMakePoint(3.0, 8.0)];
            [head lineToPoint: NSMakePoint(7.0, 4.0)];
        }
        [head closePath];
        [head fill];
    } else if ([name isEqualToString: NSImageNameRefreshTemplate]) {
        NSBezierPath *arc = [NSBezierPath bezierPath];
        [arc appendBezierPathWithArcWithCenter: NSMakePoint(8.0, 8.0)
                                        radius: 5.0
                                    startAngle: 45.0
                                      endAngle: 315.0];
        [arc setLineWidth: 2.0];
        [arc setLineCapStyle: NSRoundLineCapStyle];
        [arc stroke];
        NSBezierPath *head = [NSBezierPath bezierPath];
        [head moveToPoint: NSMakePoint(11.0, 13.0)];
        [head lineToPoint: NSMakePoint(14.5, 13.0)];
        [head lineToPoint: NSMakePoint(13.5, 9.5)];
        [head closePath];
        [head fill];
    } else if ([name isEqualToString: NSImageNameStopProgressTemplate]) {
        NSBezierPath *stop = [NSBezierPath bezierPath];
        [stop moveToPoint: NSMakePoint(5.0, 2.5)];
        [stop lineToPoint: NSMakePoint(11.0, 2.5)];
        [stop lineToPoint: NSMakePoint(13.5, 5.0)];
        [stop lineToPoint: NSMakePoint(13.5, 11.0)];
        [stop lineToPoint: NSMakePoint(11.0, 13.5)];
        [stop lineToPoint: NSMakePoint(5.0, 13.5)];
        [stop lineToPoint: NSMakePoint(2.5, 11.0)];
        [stop lineToPoint: NSMakePoint(2.5, 5.0)];
        [stop closePath];
        [stop fill];
    }

    [NSGraphicsContext restoreGraphicsState];

    NSImage *image = [[[NSImage alloc] initWithSize: NSMakeSize(size, size)]
            autorelease];
    [image addRepresentation: bitmap];
    [bitmap release];
    [image setTemplate: YES];
    [image setName: name];
    return image;
}

+ imageNamed: (NSString *) name {
    if (name == nil)
        return nil;

    NSImage *image = [[self allImages] objectForKey: name];
    if (image == nil) {
        NSArray *bundles = [self _checkBundles];
        int i, count = [bundles count];

        for (i = 0; i < count; i++) {
            NSBundle *bundle = [bundles objectAtIndex: i];
            NSString *path = [bundle pathForImageResource: name];

            if (path != nil) {
                image = [[[NSImage alloc] initWithContentsOfFile: path]
                        autorelease];
                [image setName: name];
                if (image) {
                    break;
                }
            }
        }

        if (image == nil)
            image = [NSAssetCatalog imageNamed: name inBundles: bundles];

        if (image == nil)
            image = NSImageCreateStandardTemplateImage(name);
    }

    // Cocoa AppKit always returns the same shared cached image
    return image;
}

+ (instancetype)imageWithSystemSymbolName:(NSString *)name
                 accessibilityDescription:(NSString *)description {
    (void)description;
    if (name == nil)
        return nil;

    // System symbols are resolved only from AppKit's own bundle. A missing
    // resource has no suitable symbol image to return.
    NSBundle *systemBundle = [NSBundle bundleForClass:self];
    NSImage *image = [systemBundle imageForResource:name];
    if (image == nil)
        image = [NSAssetCatalog imageNamed:name
                                  inBundles:[NSArray arrayWithObject:systemBundle]];
    [image setAccessibilityDescription:description];
    return image;
}

+ (instancetype)imageWithSymbolName:(NSString *)name variableValue:(double)value {
    return [self imageWithSymbolName:name
                              bundle:[NSBundle mainBundle]
                       variableValue:value];
}

+ (instancetype)imageWithSymbolName:(NSString *)name
                             bundle:(NSBundle *)bundle
                      variableValue:(double)value {
    // The asset-catalog raster decoder does not expose variable-symbol data.
    (void)value;
    if (name == nil)
        return nil;

    NSBundle *sourceBundle = bundle != nil ? bundle : [NSBundle mainBundle];
    NSImage *image = [sourceBundle imageForResource:name];
    if (image == nil)
        image = [NSAssetCatalog imageNamed:name
                                  inBundles:[NSArray arrayWithObject:sourceBundle]];
    return image;
}

- (void) encodeWithCoder: (NSCoder *) coder {
    [self isValid];
    if ([coder allowsKeyedCoding]) {
        NSData *data = [self TIFFRepresentation];
        if (data == nil) {
            [NSException raise: NSInvalidArchiveOperationException
                        format: @"%@ has no TIFF representation to archive",
                                [self class]];
            return;
        }
        [coder encodeBytes: [data bytes]
                    length: [data length]
                    forKey: @"NSTIFFRepresentation"];
        return;
    }

    [coder encodeObject: _name];
    uint8_t flags[14] = { 0 };
    NSUInteger index;
    for (index = 0; index < sizeof(flags); index++)
        [coder encodeValueOfObjCType: "c" at: &flags[index]];
    [coder encodeSize: _size];
    short shortValue = 0;
    [coder encodeValueOfObjCType: @encode(short) at: &shortValue];
    uint8_t finalFlag = 0;
    [coder encodeValueOfObjCType: "c" at: &finalFlag];
    [coder encodeObject: [_representations count] != 0
                             ? [_representations objectAtIndex: 0]
                             : nil];
    [coder encodeObject: _backgroundColor];
    [coder encodeObject: _delegate];
}

- initWithCoder: (NSCoder *) coder {
    if ([coder allowsKeyedCoding]) {
        NSKeyedUnarchiver *keyed = (NSKeyedUnarchiver *) coder;
        NSUInteger length;
        const unsigned char *tiff =
                [keyed decodeBytesForKey: @"NSTIFFRepresentation"
                          returnedLength: &length];
        NSBitmapImageRep *rep;

        if (tiff == NULL) {
            [self release];
            return nil;
        }

        rep = [NSBitmapImageRep
                imageRepWithData: [NSData dataWithBytes: tiff length: length]];
        if (rep == nil) {
            [self release];
            return nil;
        }

        _name = nil;
        _size = NSMakeSize(0, 0);
        _representations = [NSMutableArray new];

        [_representations addObject: rep];
    } else {
        NSInteger version = [coder versionForClassName: @"NSImage"];

        if (version >= 17) {
            _name = [[coder decodeObject] retain];

            NSUnarchiver *unarchiver = (NSUnarchiver *)coder;

            uint8_t byteOne = [unarchiver decodeByte];
            uint8_t byteTwo = [unarchiver decodeByte];

            // TODO: There's some logic involving these decoded
            // bytes and the internal _flags of NSImage to determine
            // decoding the rest of these.

            for (int i = 0; i < 12; ++i) {
                uint8_t btye = [unarchiver decodeByte];
            }

            _size = [coder decodeSize];

            short shortValue;
            [coder decodeValueOfObjCType:"s" at: &shortValue];

            uint8_t anotherBtye = [unarchiver decodeByte];

            NSBitmapImageRep *rep = [coder decodeObject];
            _representations = [NSMutableArray new];
            [_representations addObject: rep];

            _backgroundColor = [[coder decodeObject] retain];
            _delegate = [coder decodeObject];
        } else {
            [NSException raise: NSInvalidArgumentException
                    format: @"-[%@ %s] is not implemented for coder %@",
                            [self class], sel_getName(_cmd), coder];
        }
    }
    return self;
}

- initWithSize: (NSSize) size {
    _name = nil;
    _size = size;
    _representations = [NSMutableArray new];
    return self;
}

- init {
    return [self initWithSize: NSMakeSize(0, 0)];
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
    _representations = [NSMutableArray new];

    [_representations addObjectsFromArray: reps];

    return self;
}

- initWithContentsOfFile: (NSString *) path {
    NSArray *reps = [NSImageRep imageRepsWithContentsOfFile: path];

    if ([reps count] == 0) {
        [self release];
        return nil;
    }

    _name = nil;
    _size = NSMakeSize(0, 0);
    _representations = [NSMutableArray new];

    [_representations addObjectsFromArray: reps];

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
        [_representations addObject: rep];
    }
    return self;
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

- initByReferencingFile: (NSString *) path {
    return [self initWithContentsOfFile: path];
}

- initByReferencingURL: (NSURL *) url {
    // Better than nothing
    return [self initWithContentsOfURL: url];
}

- (void) dealloc {
    CGImageRelease(_proposedCGImage);
    [_name release];
    [_backgroundColor release];
    [_representations release];
    [super dealloc];
}

- copyWithZone: (NSZone *) zone {
    NSImage *result = NSCopyObject(self, 0, zone);

    result->_proposedCGImage = NULL;
    result->_name = [_name copy];
    result->_backgroundColor = [_backgroundColor copy];
    result->_representations = [_representations mutableCopy];

    return result;
}

- (NSString *) name {
    return _name;
}

- (NSSize) size {
    if (_size.width == 0.0 && _size.height == 0.0) {
        int i, count = [_representations count];
        NSSize largestSize = NSMakeSize(0, 0);

        for (i = 0; i < count; i++) {
            NSImageRep *check = [_representations objectAtIndex: i];
            NSSize checkSize = [check size];

            if (checkSize.width * checkSize.height >
                largestSize.width * largestSize.height)
                largestSize = checkSize;
        }

        return largestSize;
    }

    return _size;
}

- (NSColor *) backgroundColor {
    return _backgroundColor;
}

- (BOOL) isFlipped {
    return _isFlipped;
}

- (BOOL) isTemplate {
    return _isTemplate;
}

- (BOOL) scalesWhenResized {
    return _scalesWhenResized;
}

- (BOOL) matchesOnMultipleResolution {
    return _matchesOnMultipleResolution;
}

- (BOOL) usesEPSOnResolutionMismatch {
    return _usesEPSOnResolutionMismatch;
}

- (BOOL) prefersColorMatch {
    return _prefersColorMatch;
}

- (NSImageCacheMode) cacheMode {
    return _cacheMode;
}

- (BOOL) isCachedSeparately {
    return _isCachedSeparately;
}

- (BOOL) cacheDepthMatchesImageDepth {
    return _cacheDepthMatchesImageDepth;
}

- (BOOL) isDataRetained {
    return _isDataRetained;
}

- delegate {
    return _delegate;
}

- (BOOL) setName: (NSString *) name {
    if (_name != nil && [[NSImage allImages] objectForKey: _name] == self)
        [[NSImage allImages] removeObjectForKey: _name];

    name = [name copy];
    [_name release];
    _name = name;

    if ([[NSImage allImages] objectForKey: _name] != nil)
        return NO;

    [[NSImage allImages] setObject: self forKey: _name];
    return YES;
}

- (NSRect) alignmentRect {
    if (!_hasAlignmentRect) {
        NSSize size = [self size];
        return NSMakeRect(0, 0, size.width, size.height);
    }
    return _alignmentRect;
}

- (void) setAlignmentRect: (NSRect) rect {
    _alignmentRect = rect;
    _hasAlignmentRect = YES;
}

- (NSEdgeInsets) capInsets {
    return _capInsets;
}

- (void) setCapInsets: (NSEdgeInsets) insets {
    _capInsets = insets;
}

- (NSImageResizingMode) resizingMode {
    return _resizingMode;
}

- (void) setResizingMode: (NSImageResizingMode) mode {
    _resizingMode = mode;
}

- (NSImageRep *) bestRepresentationForRect: (NSRect) rect
                                   context: (NSGraphicsContext *) context
                                     hints: (NSDictionary *) hints
{
    NSImageRep *rep = [self _bestUncachedFallbackCachedRepresentationForDevice: nil
                                                                          size: rect.size];

    if (rep == nil)
        rep = [self bestRepresentationForDevice: hints];
    return rep;
}

- (CGImageRef) CGImageForProposedRect: (NSRect *) proposedDestRect
                              context: (NSGraphicsContext *) context
                                hints: (NSDictionary *) hints
{
    NSRect rect = proposedDestRect != NULL
                          ? *proposedDestRect
                          : NSMakeRect(0, 0, [self size].width, [self size].height);
    NSImageRep *rep = [self bestRepresentationForRect: rect
                                              context: context
                                                hints: hints];

    if (rep != nil && ![rep isKindOfClass: [NSCachedImageRep class]]) {
        CGImageRef image = [rep CGImageForProposedRect: proposedDestRect
                                               context: context
                                                 hints: hints];
        if (image != NULL)
            return image;
    }

    // Render the image into a bitmap to produce a snapshot.
    size_t width = (size_t) ceil(rect.size.width);
    size_t height = (size_t) ceil(rect.size.height);
    if (width == 0 || height == 0)
        return NULL;

    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef bitmap = CGBitmapContextCreate(NULL, width, height, 8, 0, space,
                                                kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    if (bitmap == NULL)
        return NULL;

    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext:
                               [NSGraphicsContext
                                       graphicsContextWithGraphicsPort: bitmap
                                                               flipped: NO]];
    [self drawInRect: NSMakeRect(0, 0, width, height)
            fromRect: NSZeroRect
           operation: NSCompositeSourceOver
            fraction: 1.0];
    [NSGraphicsContext restoreGraphicsState];

    CGImageRelease(_proposedCGImage);
    _proposedCGImage = CGBitmapContextCreateImage(bitmap);
    CGContextRelease(bitmap);
    return _proposedCGImage;
}

- (CGFloat) recommendedLayerContentsScale: (CGFloat) preferredContentsScale {
    return preferredContentsScale > 0 ? preferredContentsScale : 1.0;
}

- (id) layerContentsForContentsScale: (CGFloat) layerContentsScale {
    NSSize size = [self size];
    NSRect rect = NSMakeRect(0, 0, size.width * layerContentsScale,
                             size.height * layerContentsScale);

    return (id) [self CGImageForProposedRect: &rect context: nil hints: nil];
}

- (void) lockFocusFlipped: (BOOL) flipped {
    BOOL previous = _isFlipped;

    // The flag only decides how the drawing context is set up; the image
    // itself keeps its own flippedness.
    _isFlipped = flipped;
    [self lockFocus];
    _isFlipped = previous;
}

- (void) drawInRect: (NSRect) rect {
    [self drawInRect: rect
            fromRect: NSZeroRect
           operation: NSCompositeSourceOver
            fraction: 1.0
      respectFlipped: YES
               hints: nil];
}

- (void) setSize: (NSSize) size {
    _size = size;
    [self recache];
}

- (void) setBackgroundColor: (NSColor *) value {
    value = [value copy];
    [_backgroundColor release];
    _backgroundColor = value;
}

- (void) setFlipped: (BOOL) value {
    _isFlipped = value;
}

- (void) setTemplate: (BOOL) value {
    _isTemplate = value;
}

- (void) setScalesWhenResized: (BOOL) value {
    _scalesWhenResized = value;
}

- (void) setMatchesOnMultipleResolution: (BOOL) value {
    _matchesOnMultipleResolution = value;
}

- (void) setUsesEPSOnResolutionMismatch: (BOOL) value {
    _usesEPSOnResolutionMismatch = value;
}

- (void) setPrefersColorMatch: (BOOL) value {
    _prefersColorMatch = value;
}

- (void) setCacheMode: (NSImageCacheMode) value {
    _cacheMode = value;
}

- (void) setCachedSeparately: (BOOL) value {
    _isCachedSeparately = value;
}

- (void) setCacheDepthMatchesImageDepth: (BOOL) value {
    _cacheDepthMatchesImageDepth = value;
}

- (void) setDataRetained: (BOOL) value {
    _isDataRetained = value;
}

- (void) setDelegate: delegate {
    _delegate = delegate;
}

- (BOOL) isValid {
    if ([_representations count] != 0)
        return YES;
    if (_representations == nil)
        _representations = [NSMutableArray new];
    return [self _cachedImageRepCreateIfNeeded] != nil;
}

- (NSArray *) representations {
    return _representations;
}

- (void) addRepresentation: (NSImageRep *) representation {
    if (representation != nil)
        [_representations addObject: representation];
}

- (void) addRepresentations: (NSArray *) array {
    int i, count = [array count];

    for (i = 0; i < count; i++)
        [self addRepresentation: [array objectAtIndex: i]];
}

- (void) removeRepresentation: (NSImageRep *) representation {
    [_representations removeObjectIdenticalTo: representation];
}

- (NSCachedImageRep *) _cachedImageRepCreateIfNeeded {
    int count = [_representations count];

    while (--count >= 0) {
        NSCachedImageRep *check = [_representations objectAtIndex: count];

        if ([check isKindOfClass: [NSCachedImageRep class]]) {

            if (_cacheIsValid)
                return check;

            [_representations removeObjectAtIndex: count];
        }
    }

    NSCachedImageRep *cached =
            [[NSCachedImageRep alloc] initWithSize: [self size]
                                             depth: 0
                                          separate: _isCachedSeparately
                                             alpha: YES];
    [self addRepresentation: cached];
    [cached release];
    return cached;
}

- (NSImageRep *) _bestUncachedRepresentationForDevice: (NSDictionary *) device {
    int i, count = [_representations count];

    for (i = 0; i < count; i++) {
        NSImageRep *check = [_representations objectAtIndex: i];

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
    int i, count = [_representations count];
    NSImageRep *best = nil;

    size.width = ABS(size.width);
    size.height = ABS(size.height);

    for (i = 0; i < count; i++) {
        NSImageRep *check = [_representations objectAtIndex: i];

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
        NSImageRep *check = [_representations objectAtIndex: i];

        if ([check isKindOfClass: [NSCachedImageRep class]]) {
            return check;
        }
    }

    return nil;
}

- (NSImageRep *) bestRepresentationForDevice: (NSDictionary *) device {
    if (device == nil)
        device = [[NSGraphicsContext currentContext] deviceDescription];

    if ([device objectForKey: NSDeviceIsPrinter] != nil) {
        int i, count = [_representations count];

        for (i = 0; i < count; i++) {
            NSImageRep *check = [_representations objectAtIndex: i];

            if (![check isKindOfClass: [NSCachedImageRep class]])
                return check;
        }
    }

    if ([device objectForKey: NSDeviceIsScreen] != nil) {
        NSImageRep *uncached =
                [self _bestUncachedRepresentationForDevice: device];
        NSImageCacheMode caching = _cacheMode;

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

        if (!_cacheIsValid) {
            [self lockFocusOnRepresentation: cached];
            NSRect rect;
            rect.origin.x = 0;
            rect.origin.y = 0;
            rect.size = [self size];

            if ([self scalesWhenResized]) {
                [self drawRepresentation: uncached inRect: rect];
            } else
                [uncached drawAtPoint: rect.origin];

            [self unlockFocus];
            _cacheIsValid = YES;
        }

        return cached;
    }

    return [_representations lastObject];
}

- (void) recache {
    // This doesn't actually remove the cache, it just marks it as invalid
    // This is important because you can change the size of a drawn image
    // and it doesn't destroy the cache. It is recached next time it is drawn.
    _cacheIsValid = NO;
}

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

    for (NSImageRep *check in _representations) {
        if ([check isKindOfClass: [NSBitmapImageRep class]]) {
            [bitmaps addObject: check];
        } else if ([check isKindOfClass: [NSCachedImageRep class]]) {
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

- (void) lockFocusOnRepresentation: (NSImageRep *) representation {
    NSGraphicsContext *context = nil;
    CGContextRef graphicsPort;

    if (representation == nil) {
        // FIXME: Cocoa doesn't add the cached rep until the unlockFocus, it
        // just creates the drawing context then snaps the image during unlock
        // and adds it
        representation = [self _cachedImageRepCreateIfNeeded];

        [self lockFocusOnRepresentation: representation];
        NSRect rect;
        id uncached = [self _bestUncachedRepresentationForDevice: nil];
        rect.origin.x = 0;
        rect.origin.y = 0;
        rect.size = [self size];

        //    if([self scalesWhenResized])
        [uncached drawInRect: rect];
        // drawAtPoint: is not working with NSPDFImageRep
        // Should probably ditch all the caching stuff anyway as it is
        // deprecated
        //   else
        //   [uncached drawAtPoint:rect.origin];

        [self unlockFocus];
        _cacheIsValid = YES;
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
                    format: @"NSImageRep %@ can not be lockFocus'd"];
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

- (void) unlockFocus {
    // Remove the pushed view
    [[[NSGraphicsContext currentContext] focusStack] removeLastObject];

    CGContextRef graphicsPort = NSCurrentGraphicsPort();

    CGContextRestoreGState(graphicsPort);

    [NSGraphicsContext restoreGraphicsState];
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

    NSSize size = [self size];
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
                  fraction: 1.0];
}

- (void) dissolveToPoint: (NSPoint) point fraction: (CGFloat) fraction {
    [self dissolveToPoint: point fromRect: NSZeroRect fraction: fraction];
}

- (void) dissolveToPoint: (NSPoint) point
                fromRect: (NSRect) rect
                fraction: (CGFloat) fraction
{
    [self drawAtPoint: point
             fromRect: rect
            operation: NSCompositeSourceOver
             fraction: fraction];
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

- (void) drawInRect: (NSRect) rect
           fromRect: (NSRect) source
          operation: (NSCompositingOperation) operation
           fraction: (CGFloat) fraction
{

    // Keep a lid on any intermediate allocations while producing caches
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    NSImageRep *any = [[[self
            _bestUncachedFallbackCachedRepresentationForDevice: nil
                                                          size: rect.size]
            retain] autorelease];
    NSImageRep *cachedRep = nil;
    CGContextRef context;
    NSRect fullRect = {.origin = NSZeroPoint, .size = self.size};
    BOOL drawFullImage =
            (NSIsEmptyRect(source) || NSEqualRects(source, fullRect));
    BOOL canCache = drawFullImage && !_isFlipped;

    if (canCache) {
        // If we're drawing the full image unflipped then we can just draw from
        // a cached rep or a bitmap rep (assuming we have one)
        if ([any isKindOfClass: [NSCachedImageRep class]] ||
            [any isKindOfClass: [NSBitmapImageRep class]]) {
            cachedRep = any;
        }
    }

    if (cachedRep == nil) {
        // Looks like we need to create a cached rep for this image
        NSImageRep *uncached = any;
        // (the source is a part of the image, whatever size the rep has)
        NSSize uncachedSize = fullRect.size;
        BOOL useSourceRect = NSIsEmptyRect(source) ? NO : YES;
        NSSize cachedSize = useSourceRect ? source.size : uncachedSize;

        // Create a cached image rep to hold our image
        NSCachedImageRep *cached =
                [[[NSCachedImageRep alloc] initWithSize: cachedSize
                                                  depth: 0
                                               separate: YES
                                                  alpha: YES]
                        autorelease]; // remember that pool we created earlier

        // a non-nil object passed here means we need to manually add the rep
        [self lockFocusOnRepresentation: cached];

        context = NSCurrentGraphicsPort();
        if (useSourceRect) {
            // move to the origin of the source rect - remember we've locked
            // focus so we've got a fresh CTM to work with
            CGContextTranslateCTM(context, -source.origin.x, -source.origin.y);
        }
        if (_isFlipped) {
            // Flip the CTM so the image is drawn the right way up in the cache
            CGContextTranslateCTM(context, 0, uncachedSize.height);
            CGContextScaleCTM(context, 1, -1);
        }
        // Draw into the new cache rep
        [self drawRepresentation: uncached
                          inRect: NSMakeRect(0, 0, uncachedSize.width,
                                             uncachedSize.height)];

        [self unlockFocus];

        // And keep it if it makes sense
        if (canCache) {
            [self addRepresentation: cached];
        }

        cachedRep = cached;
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

    [self drawRepresentation: cachedRep inRect: rect];

    CGContextRestoreGState(context);

    [pool release];
}

- (void) drawInRect: (NSRect) rect
           fromRect: (NSRect) source
          operation: (NSCompositingOperation) operation
           fraction: (CGFloat) fraction
     respectFlipped: (BOOL) respectFlipped
                 hints: (NSDictionary<NSString *, id> *) hints
{
    // Darling draws the same way whether or not the flipped context is
    // respected (the plain variant is what every caller sees today).
    [self drawInRect: rect
            fromRect: source
           operation: operation
            fraction: fraction];
}

static const char NSImageAccessibilityDescriptionKey;

- (NSString *) accessibilityDescription {
    return objc_getAssociatedObject(self, &NSImageAccessibilityDescriptionKey);
}

- (void) setAccessibilityDescription: (NSString *) description {
    objc_setAssociatedObject(self, &NSImageAccessibilityDescriptionKey,
                             description, OBJC_ASSOCIATION_COPY);
}

- (NSString *) description {
    NSSize size = [self size];

    return [NSString
            stringWithFormat:
                    @"<%@[%p] name: %@ size: { %f, %f } representations: %@>",
                    [self class], self, _name, size.width, size.height,
                    _representations];
}

@end

@implementation NSBundle (NSImage)

- (NSString *) pathForImageResource: (NSString *) name {
    NSString *extension = [name pathExtension];
    if (extension && extension.length) {
        NSString *baseName = [name stringByDeletingPathExtension];
        return [self pathForResource: baseName ofType: extension];
    }
    NSArray *types = [NSImage imageFileTypes];
    int i, count = [types count];

    for (i = 0; i < count; i++) {
        NSString *type = [types objectAtIndex: i];
        NSString *path = [self pathForResource: name ofType: type];

        if (path != nil)
            return path;
    }

    return [self pathForResource: [name stringByDeletingPathExtension]
                          ofType: [name pathExtension]];
}

// As on macOS, images that only exist in the bundle's asset catalog are found
// too (Xcode's DVTKit toolbar images are only in Assets.car).
- (NSImage *) imageForResource: (NSString *) name {
    if (name == nil)
        return nil;

    NSString *path = [self pathForImageResource: name];
    if (path != nil) {
        NSImage *image =
                [[[NSImage alloc] initByReferencingFile: path] autorelease];
        if (image != nil)
            return image;
    }

    return [NSAssetCatalog imageNamed: name
                            inBundles: [NSArray arrayWithObject: self]];
}

@end
