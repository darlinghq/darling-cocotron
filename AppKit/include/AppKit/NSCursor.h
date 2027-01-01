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

#import <Foundation/NSGeometry.h>
#import <AppKit/AppKitIvarLayout.h>
#import <Foundation/NSObject.h>

@class NSImage, NSColor, NSEvent;

// macOS 15: the edge or corner of a rectangular frame a resize cursor is for, and the directions the frame can
// resize in, with the values of the SDK. The Swift name is the documented NSCursor.FrameResizePosition.
NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSUInteger, NSCursorFrameResizePosition) {
    NSCursorFrameResizePositionTop = 1 << 0,
    NSCursorFrameResizePositionLeft = 1 << 1,
    NSCursorFrameResizePositionBottom = 1 << 2,
    NSCursorFrameResizePositionRight = 1 << 3,
    NSCursorFrameResizePositionTopLeft = NSCursorFrameResizePositionTop | NSCursorFrameResizePositionLeft,
    NSCursorFrameResizePositionTopRight = NSCursorFrameResizePositionTop | NSCursorFrameResizePositionRight,
    NSCursorFrameResizePositionBottomLeft = NSCursorFrameResizePositionBottom | NSCursorFrameResizePositionLeft,
    NSCursorFrameResizePositionBottomRight = NSCursorFrameResizePositionBottom | NSCursorFrameResizePositionRight,
} NS_SWIFT_NAME(NSCursor.FrameResizePosition);

typedef NS_OPTIONS(NSUInteger, NSCursorFrameResizeDirections) {
    NSCursorFrameResizeDirectionsInward = 1 << 0,
    NSCursorFrameResizeDirectionsOutward = 1 << 1,
    NSCursorFrameResizeDirectionsAll = NSCursorFrameResizeDirectionsInward | NSCursorFrameResizeDirectionsOutward,
};

// macOS 15: the directions a column or a row can be resized in.
typedef NS_OPTIONS(NSUInteger, NSHorizontalDirections) {
    NSHorizontalDirectionsLeft = 1 << 0,
    NSHorizontalDirectionsRight = 1 << 1,
    NSHorizontalDirectionsAll = NSHorizontalDirectionsLeft | NSHorizontalDirectionsRight,
};

typedef NS_OPTIONS(NSUInteger, NSVerticalDirections) {
    NSVerticalDirectionsUp = 1 << 0,
    NSVerticalDirectionsDown = 1 << 1,
    NSVerticalDirectionsAll = NSVerticalDirectionsUp | NSVerticalDirectionsDown,
};

@interface NSCursor : NSObject <NSCoding> {
    NS_LEGACY_IVAR_PAD(_NSCursorReserved, 12)
    NS_EXTRA_IVARS_BEGIN(NSCursor)
    NSImage *_image;
    NSPoint _hotSpot;
    BOOL _isSetOnMouseEntered;
    BOOL _isSetOnMouseExited;
    id _platformCursor;
    NS_EXTRA_IVARS_END(NSCursor)
}

@property(class, readonly, retain, nonnull) NSCursor *currentCursor;
@property(nullable, class, readonly, retain) NSCursor *currentSystemCursor;

@property(class, readonly, retain, nonnull) NSCursor *arrowCursor;
@property(class, readonly, retain, nonnull) NSCursor *closedHandCursor;
@property(class, readonly, retain, nonnull) NSCursor *contextualMenuCursor;
@property(class, readonly, retain, nonnull) NSCursor *crosshairCursor;
@property(class, readonly, retain, nonnull) NSCursor *disappearingItemCursor;
@property(class, readonly, retain, nonnull) NSCursor *IBeamCursor;
@property(class, readonly, retain, nonnull) NSCursor *IBeamCursorForVerticalLayout;
@property(class, readonly, retain, nonnull) NSCursor *zoomInCursor;
@property(class, readonly, retain, nonnull) NSCursor *zoomOutCursor;
@property(class, readonly, retain, nonnull) NSCursor *openHandCursor;
@property(class, readonly, retain, nonnull) NSCursor *pointingHandCursor;
@property(class, readonly, retain, nonnull) NSCursor *resizeDownCursor;
@property(class, readonly, retain, nonnull) NSCursor *resizeLeftCursor;
@property(class, readonly, retain, nonnull) NSCursor *resizeLeftRightCursor;
@property(class, readonly, retain, nonnull) NSCursor *resizeRightCursor;
@property(class, readonly, retain, nonnull) NSCursor *resizeUpCursor;
@property(class, readonly, retain, nonnull) NSCursor *resizeUpDownCursor;

@property(class, readonly, retain, nonnull) NSCursor *columnResizeCursor;
@property(class, readonly, retain, nonnull) NSCursor *rowResizeCursor;

// nil without a direction
+ (nullable NSCursor *) columnResizeCursorInDirections: (NSHorizontalDirections) directions;
+ (nullable NSCursor *) rowResizeCursorInDirections: (NSVerticalDirections) directions;

// The cursor for resizing a frame from an edge or corner; directions must not be empty.
+ (NSCursor *) frameResizeCursorFromPosition: (NSCursorFrameResizePosition) position
                                 inDirections: (NSCursorFrameResizeDirections) directions;

@property(class, readonly, retain, nonnull) NSCursor *dragCopyCursor;
@property(class, readonly, retain, nonnull) NSCursor *dragLinkCursor;
@property(class, readonly, retain, nonnull) NSCursor *operationNotAllowedCursor;

+ (void) hide;
+ (void) unhide;

+ (void) setHiddenUntilMouseMoves: (BOOL) flag;

- (instancetype) initWithImage: (NSImage *) image
        foregroundColorHint: (nullable NSColor *) foregroundHint
        backgroundColorHint: (nullable NSColor *) backgroundHint
                    hotSpot: (NSPoint) hotSpot;
- (instancetype) initWithImage: (null_unspecified NSImage *) image hotSpot: (NSPoint) hotSpot;

- (null_unspecified NSImage *) image;
- (NSPoint) hotSpot;

- (BOOL) isSetOnMouseEntered;
- (BOOL) isSetOnMouseExited;

- (void) setOnMouseEntered: (BOOL) value;
- (void) setOnMouseExited: (BOOL) value;

- (void) mouseEntered: (NSEvent *) event;
- (void) mouseExited: (NSEvent *) event;

- (void) pop;

- (void) set;

- (void) push;
+ (void) pop;

@end

NS_ASSUME_NONNULL_END
