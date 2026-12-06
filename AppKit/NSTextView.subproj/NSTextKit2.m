/*
 This file is part of Darling.

 Copyright (C) 2026 Darling developers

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

// NSTextView's TextKit 2 accessors. TextKit 2 itself (NSTextRange, NSTextContentManager, NSTextContentStorage,
// NSTextLayoutManager) is in UIFoundation. A text view made with +textViewUsingTextLayoutManager: YES answers a content storage
// and a layout manager that work on the view's own text storage and text container, so a client written for TextKit 2 can
// ask the view for fragments, segments and viewport layout. The TextKit 1 layout manager stays attached to the same storage and
// container and still answers the layout queries; its layoutManager is not nil. What the view draws, and where it puts the caret,
// comes from the TextKit 2 layout (see "Drawing").

#import <AppKit/NSAttributedString.h>
#import <AppKit/NSColor.h>
#import <AppKit/NSGraphicsContext.h>
#import <AppKit/NSTextContentManager.h>
#import <AppKit/NSTextLayoutManager.h>
#import <AppKit/NSTextView.h>
#import <objc/runtime.h>

@interface NSTextLayoutManager (NSTextViewAdoption)
// Provided by UIFoundation: works for the view's own layout manager and container instead of making its own.
- (void) _adoptLayoutManager: (NSLayoutManager *) layoutManager textContainer: (NSTextContainer *) container;
@end

// The TextKit 2 API the drawing below uses, from the public documentation; UIFoundation implements it.
@class NSTextLayoutFragment;
@interface NSTextLayoutFragment : NSObject
- (CGRect) layoutFragmentFrame;
- (void) drawAtPoint: (CGPoint) point inContext: (CGContextRef) context;
@end

@interface NSTextViewportLayoutController : NSObject
- (void) setDelegate: (id) delegate;
- (void) layoutViewport;
@end

@interface NSTextLayoutManager (NSTextViewDrawing)
- (NSTextViewportLayoutController *) textViewportLayoutController;
- (void) enumerateTextSegmentsInRange: (NSTextRange *) textRange
                                 type: (NSInteger) type
                              options: (NSUInteger) options
                           usingBlock: (BOOL (^)(NSTextRange *segmentRange, CGRect frame, CGFloat baseline,
                                                 NSTextContainer *container)) block;
@end

enum { NSTextLayoutManagerSegmentTypeStandard = 0, NSTextLayoutManagerSegmentTypeSelection = 1 };

static const char textKit2RequestedKey;
static const char textContentStorageKey;
static const char textLayoutManagerKey;

@implementation NSTextView (NSTextKit2)

+ (instancetype) textViewUsingTextLayoutManager: (BOOL) usingTextLayoutManager {
    NSTextView *view = [[[self alloc] initWithFrame: NSZeroRect] autorelease];
    if (usingTextLayoutManager)
        objc_setAssociatedObject(view, &textKit2RequestedKey, [NSNumber numberWithBool: YES], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return view;
}

// The TextKit 2 objects of a view that asked for them, made on first use. nil for other views, and when UIFoundation cannot
// adopt the view's layout manager.
- (void) _makeTextKit2ObjectsIfNeeded {
    if (objc_getAssociatedObject(self, &textKit2RequestedKey) == nil)
        return;
    NSTextLayoutManager *existing = objc_getAssociatedObject(self, &textLayoutManagerKey);
    NSTextContentStorage *existingContent = objc_getAssociatedObject(self, &textContentStorageKey);
    // Made again when the view's container or text storage has been replaced since.
    if (existing != nil && [existing textContainer] == [self textContainer] && [existingContent textStorage] == [self textStorage])
        return;
    NSTextLayoutManager *layoutManager = [[[NSTextLayoutManager alloc] init] autorelease];
    if (![layoutManager respondsToSelector: @selector(_adoptLayoutManager:textContainer:)])
        return;
    NSTextContentStorage *contentStorage = [[[NSTextContentStorage alloc] init] autorelease];
    [layoutManager _adoptLayoutManager: [self layoutManager] textContainer: [self textContainer]];
    [contentStorage setTextStorage: [self textStorage]];
    [contentStorage addTextLayoutManager: layoutManager];
    objc_setAssociatedObject(self, &textContentStorageKey, contentStorage, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(self, &textLayoutManagerKey, layoutManager, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

- (NSTextLayoutManager *) textLayoutManager {
    [self _makeTextKit2ObjectsIfNeeded];
    return objc_getAssociatedObject(self, &textLayoutManagerKey);
}

- (NSTextContentStorage *) textContentStorage {
    [self _makeTextKit2ObjectsIfNeeded];
    return objc_getAssociatedObject(self, &textContentStorageKey);
}

@end

// Drawing. In TextKit 2 mode the view asks its layout manager's viewport layout controller for the fragments that intersect the
// rectangle to draw and has each draw itself, so the layout manager's rendering attributes, underlines and strikethroughs show.
// The controller's delegate is this collector: its bounds are the rectangle in the text container's coordinates.
@interface _NSTextViewFragmentCollector : NSObject {
@public
    CGRect bounds;
    NSMutableArray *fragments;
}
@end

@implementation _NSTextViewFragmentCollector

- (CGRect) viewportBoundsForTextViewportLayoutController: (id) controller {
    return bounds;
}

- (void) textViewportLayoutController: (id) controller configureRenderingSurfaceForTextLayoutFragment: (NSTextLayoutFragment *) fragment {
    [fragments addObject: fragment];
}

- (void) dealloc {
    [fragments release];
    [super dealloc];
}

@end

static const char fragmentCollectorKey;

@implementation NSTextView (NSTextKit2Drawing)

// The text range of a character range, in the view's content storage; a range past the end of the text is cut to it.
- (NSTextRange *) _textKit2RangeForCharacterRange: (NSRange) range {
    NSTextContentStorage *content = [self textContentStorage];
    NSUInteger length = [[self textStorage] length];
    range.location = MIN(range.location, length);
    range.length = MIN(range.length, length - range.location);
    id<NSTextLocation> start = [content locationFromLocation: [[content documentRange] location] withOffset: (NSInteger) range.location];
    id<NSTextLocation> end = [content locationFromLocation: start withOffset: (NSInteger) range.length];
    return [[[NSTextRange alloc] initWithLocation: start endLocation: end] autorelease];
}

- (BOOL) _drawTextWithTextLayoutManagerInRect: (NSRect) rect {
    NSTextLayoutManager *manager = [self textLayoutManager];
    if (manager == nil)
        return NO;
    NSPoint origin = [self textContainerOrigin];
    CGContextRef context = [[NSGraphicsContext currentContext] graphicsPort];

    // The selection goes under the text.
    NSRange selected = [self selectedRange];
    if (selected.length > 0 && selected.location != NSNotFound) {
        NSColor *color = [[self selectedTextAttributes] objectForKey: NSBackgroundColorAttributeName] ?: [NSColor selectedTextBackgroundColor];
        [manager enumerateTextSegmentsInRange: [self _textKit2RangeForCharacterRange: selected]
                                         type: NSTextLayoutManagerSegmentTypeSelection
                                      options: 0
                                   usingBlock: ^BOOL (NSTextRange *segmentRange, CGRect frame, CGFloat baseline, NSTextContainer *container) {
            CGContextSaveGState(context);
            CGContextSetFillColorWithColor(context, [color CGColor]);
            CGContextFillRect(context, CGRectOffset(frame, origin.x, origin.y));
            CGContextRestoreGState(context);
            return YES;
        }];
    }

    _NSTextViewFragmentCollector *collector = objc_getAssociatedObject(self, &fragmentCollectorKey);
    if (collector == nil) {
        collector = [[[_NSTextViewFragmentCollector alloc] init] autorelease];
        objc_setAssociatedObject(self, &fragmentCollectorKey, collector, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    collector->bounds = CGRectMake(rect.origin.x - origin.x, rect.origin.y - origin.y, rect.size.width, rect.size.height);
    collector->fragments = [[NSMutableArray alloc] init];
    NSTextViewportLayoutController *controller = [manager textViewportLayoutController];
    [controller setDelegate: collector];
    [controller layoutViewport];
    for (NSTextLayoutFragment *fragment in collector->fragments) {
        CGRect frame = [fragment layoutFragmentFrame];
        [fragment drawAtPoint: CGPointMake(origin.x + frame.origin.x, origin.y + frame.origin.y) inContext: context];
    }
    [collector->fragments release];
    collector->fragments = nil;
    return YES;
}

// The view rectangle of the characters, from the layout manager's text segments: the union of their frames, or for an empty
// range the one pixel wide insertion point. NO when the view does not use TextKit 2, or the segments are not there.
- (BOOL) _textLayoutManagerViewRect: (NSRect *) result forCharacterRange: (NSRange) range {
    NSTextLayoutManager *manager = [self textLayoutManager];
    if (manager == nil)
        return NO;
    __block NSRect found = NSZeroRect;
    __block BOOL any = NO;
    [manager enumerateTextSegmentsInRange: [self _textKit2RangeForCharacterRange: range]
                                     type: NSTextLayoutManagerSegmentTypeStandard
                                  options: 0
                               usingBlock: ^BOOL (NSTextRange *segmentRange, CGRect frame, CGFloat baseline, NSTextContainer *container) {
        found = any ? NSUnionRect(found, NSRectFromCGRect(frame)) : NSRectFromCGRect(frame);
        any = YES;
        return YES;
    }];
    if (!any)
        return NO;
    if (range.length == 0)
        found.size.width = 1;
    NSPoint origin = [self textContainerOrigin];
    found.origin.x += origin.x;
    found.origin.y += origin.y;
    *result = found;
    return YES;
}

@end
