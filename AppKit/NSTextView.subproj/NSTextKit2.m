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
#import <AppKit/NSTextContainer.h>
#import <AppKit/NSTextLayoutManager.h>
#import <AppKit/NSTextView.h>
#import <objc/runtime.h>

@interface NSTextLayoutManager (NSTextViewAdoption)
// Provided by UIFoundation: works for the view's own layout manager and container instead of making its own.
- (void) _adoptLayoutManager: (NSLayoutManager *) layoutManager textContainer: (NSTextContainer *) container;
// Provided by UIFoundation: the NSLayoutManager a client-built layout manager makes for its container.
- (NSLayoutManager *) _textKit1LayoutManager;
@end

@interface NSTextContainer (NSTextViewClientStack)
// Provided by UIFoundation: the client-built layout manager that works on the container; nil for a container of a text
// view that made its own (+textViewUsingTextLayoutManager:).
- (NSTextLayoutManager *) textLayoutManager;
@end

// The TextKit 2 API the drawing below uses, from the public documentation; UIFoundation implements it.
@class NSTextLayoutFragment;
@interface NSTextLayoutFragment : NSObject
- (NSTextRange *) rangeInElement;
- (CGFloat) topMargin;
- (CGFloat) bottomMargin;
- (CGRect) layoutFragmentFrame;
- (void) drawAtPoint: (CGPoint) point inContext: (CGContextRef) context;
@end

@interface NSTextViewportLayoutController : NSObject
- (id) delegate;
- (void) setDelegate: (id) delegate;
- (void) layoutViewport;
@end

@interface NSTextLayoutManager (NSTextViewDrawing)
- (NSTextViewportLayoutController *) textViewportLayoutController;
- (NSTextLayoutFragment *) textLayoutFragmentForPosition: (CGPoint) position;
#if __BLOCKS__
- (id<NSTextLocation>) enumerateTextLayoutFragmentsFromLocation: (id<NSTextLocation>) location
                                                        options: (NSUInteger) options
                                                     usingBlock: (BOOL (^)(NSTextLayoutFragment *fragment)) block;
- (void) enumerateTextSegmentsInRange: (NSTextRange *) textRange
                                 type: (NSInteger) type
                              options: (NSUInteger) options
                           usingBlock: (BOOL (^)(NSTextRange *segmentRange, CGRect frame, CGFloat baseline,
                                                 NSTextContainer *container)) block;
#endif /* __BLOCKS__ */
@end

enum { NSTextLayoutManagerSegmentTypeStandard = 0, NSTextLayoutManagerSegmentTypeSelection = 1 };
enum { NSTextLayoutManagerSegmentOptionsUpstreamAffinity = 1 << 4 };
enum { NSTextLayoutFragmentEnumerationOptionsEnsuresLayout = 1 << 2 };

static const char textKit2RequestedKey;
static const char textContentStorageKey;
static const char textLayoutManagerKey;
static const char textKit2ClientStackKey;   // set while the view works on a stack a client built (see below)
static const char textKit2ClientStorageKey; // the view's retained text storage in that mode

@interface NSTextView (NSTextKit2Hooks)
- (void) _setTextStorage: (NSTextStorage *) storage; // NSTextView.m
- (BOOL) _usesClientTextKit2Stack;
- (BOOL) _adoptClientTextKit2StackOfContainer: (NSTextContainer *) container;
- (void) _leaveClientTextKit2Stack;
@end

@implementation NSTextView (NSTextKit2)

+ (instancetype) textViewUsingTextLayoutManager: (BOOL) usingTextLayoutManager {
    NSTextView *view = [[[self alloc] initWithFrame: NSZeroRect] autorelease];
    if (usingTextLayoutManager)
        objc_setAssociatedObject(view, &textKit2RequestedKey, [NSNumber numberWithBool: YES], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return view;
}

// The TextKit 2 objects of a view that asked for them, made on first use. nil for other views, and when UIFoundation cannot
// adopt the view's layout manager. They are the view's for good: when the view's container or text storage has been replaced
// since, the same objects are pointed at the new ones, so a client that holds them does not see the old container.
- (void) _makeTextKit2ObjectsIfNeeded {
#if !__BLOCKS__
    // Without Blocks UIFoundation has no TextKit 2 (its API takes Blocks throughout): the view stays on TextKit 1.
    return;
#else
    if ([self _usesClientTextKit2Stack])
        return; // the client's stack is not pointed at the view's storage, unlike the view's own objects below
    if (objc_getAssociatedObject(self, &textKit2RequestedKey) == nil)
        return;
    NSTextLayoutManager *layoutManager = objc_getAssociatedObject(self, &textLayoutManagerKey);
    NSTextContentStorage *contentStorage = objc_getAssociatedObject(self, &textContentStorageKey);
    if (layoutManager == nil) {
        layoutManager = [[[NSTextLayoutManager alloc] init] autorelease];
        if (![layoutManager respondsToSelector: @selector(_adoptLayoutManager:textContainer:)])
            return;
        contentStorage = [[[NSTextContentStorage alloc] init] autorelease];
        [layoutManager _adoptLayoutManager: [self layoutManager] textContainer: [self textContainer]];
        [contentStorage setTextStorage: [self textStorage]];
        [contentStorage addTextLayoutManager: layoutManager];
        objc_setAssociatedObject(self, &textContentStorageKey, contentStorage, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(self, &textLayoutManagerKey, layoutManager, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }
    if ([layoutManager textContainer] != [self textContainer])
        [layoutManager _adoptLayoutManager: [self layoutManager] textContainer: [self textContainer]];
    if ([contentStorage textStorage] != [self textStorage])
        [contentStorage setTextStorage: [self textStorage]];
#endif /* __BLOCKS__ */
}

// For -setTextContainer: (which -replaceTextContainer: calls): a view that has TextKit 2 objects points them at the new
// container now, instead of leaving them to the next accessor call. A container of another text storage (one another layout
// manager holds) leaves the view without TextKit 2 objects; the objects a client holds stay on the old container and
// storage. Observed on macOS 26.7.3 (black-box, a view made with +textViewUsingTextLayoutManager: YES, then
// -setTextContainer: with a container of another layout manager and text storage: textLayoutManager is nil afterwards).
// Test: tests/appkit-textview-text-layout-manager-replace-container.m
- (void) _updateTextKit2ObjectsForReplacedContainer {
    if ([self _adoptClientTextKit2StackOfContainer: [self textContainer]]) {
        [self _setTextStorage: [[self textContentStorage] textStorage]];
        return;
    }
    if ([self _usesClientTextKit2Stack]) {
        // Darling's choice (not probed): a container without a text layout manager takes the view back to TextKit 1.
        [self _leaveClientTextKit2Stack];
        return;
    }
    if (objc_getAssociatedObject(self, &textLayoutManagerKey) == nil)
        return;
    NSTextContentStorage *contentStorage = objc_getAssociatedObject(self, &textContentStorageKey);
    if ([contentStorage textStorage] != [self textStorage]) {
        objc_setAssociatedObject(self, &textLayoutManagerKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(self, &textContentStorageKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(self, &textKit2RequestedKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }
    [self _makeTextKit2ObjectsIfNeeded];
}

// A client-built TextKit 2 stack: a text container that a text layout manager works on (-textLayoutManager, not nil) makes
// the view use that layout manager, its content storage and the text storage the content storage holds, and keep following
// the content storage when the client gives it another one. Observed on macOS 26.1 (black-box probe P37, cases 3 and 4:
// -initWithFrame:textContainer: with such a container; a container without a layout manager is TextKit 1).
// Test: tests/appkit-textview-client-textkit2-stack.m
- (BOOL) _usesClientTextKit2Stack {
    return objc_getAssociatedObject(self, &textKit2ClientStackKey) != nil;
}

// YES, and the view is in client stack mode, when the container has a client-built layout manager. The view's own factory
// objects (textKit2RequestedKey) are given up: the client's stack is the view's from now on.
- (BOOL) _adoptClientTextKit2StackOfContainer: (NSTextContainer *) container {
#if !__BLOCKS__
    return NO;
#else
    if (![container respondsToSelector: @selector(textLayoutManager)])
        return NO;
    NSTextLayoutManager *layoutManager = [container textLayoutManager];
    if (layoutManager == nil)
        return NO;
    id contentManager = [layoutManager textContentManager];
    NSTextContentStorage *contentStorage = [contentManager isKindOfClass: [NSTextContentStorage class]] ? contentManager : nil;
    objc_setAssociatedObject(self, &textKit2RequestedKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(self, &textLayoutManagerKey, layoutManager, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(self, &textContentStorageKey, contentStorage, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(self, &textKit2ClientStackKey, [NSNumber numberWithBool: YES], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return YES;
#endif /* __BLOCKS__ */
}

// For -initWithFrame:textContainer: in place of the container's layout manager's storage, which is nil for a container that
// answers no layout manager (as the one Apple Notes makes).
- (NSTextStorage *) _textStorageOfContainer: (NSTextContainer *) container {
    if ([self _adoptClientTextKit2StackOfContainer: container])
        return [[self textContentStorage] textStorage];
    return [[container layoutManager] textStorage];
}

- (void) _leaveClientTextKit2Stack {
    objc_setAssociatedObject(self, &textKit2ClientStackKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(self, &textKit2ClientStorageKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(self, &textLayoutManagerKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(self, &textContentStorageKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

// For -_setTextStorage: in client stack mode: the view keeps the storage the content storage holds, so the reads of the
// view's storage do not dangle when the client lets go of it. Called for every assignment, nil included (the client may
// give the content storage none; Darling's choice, not probed). Does nothing in other views.
- (void) _retainClientTextKit2Storage: (NSTextStorage *) storage {
    if ([self _usesClientTextKit2Stack])
        objc_setAssociatedObject(self, &textKit2ClientStorageKey, storage, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

// For -layoutManager when the container answers none: the one the client's layout manager makes for the container, so that
// hit-testing, line moves and sizing work. Darling approximates P37 case 6 (-layoutManager of a TextKit 2 view makes it a
// TextKit 1 view) without the switch.
- (NSLayoutManager *) _clientTextKit2LayoutManager {
    NSTextLayoutManager *layoutManager = [self _usesClientTextKit2Stack] ? objc_getAssociatedObject(self, &textLayoutManagerKey) : nil;
    return [layoutManager respondsToSelector: @selector(_textKit1LayoutManager)] ? [layoutManager _textKit1LayoutManager] : nil;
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

// Drawing. In TextKit 2 mode the view draws the layout fragments that intersect the rectangle, each drawing itself, so the
// layout manager's rendering attributes, underlines and strikethroughs show. drawRect: finds them through the layout manager's
// viewport layout controller, whose viewport is the view's visible rectangle; the controller's delegate is this collector, for the
// time of the layout.
@interface _NSTextViewFragmentCollector : NSObject {
@public
    CGRect viewport; // the visible rectangle, in the text container's coordinates
    CGRect dirty;    // the rectangle to draw, in the same
    NSMutableArray *fragments; // the caller's, not retained
}
@end

@implementation _NSTextViewFragmentCollector

- (CGRect) viewportBoundsForTextViewportLayoutController: (id) controller {
    return viewport;
}

- (void) textViewportLayoutController: (id) controller configureRenderingSurfaceForTextLayoutFragment: (NSTextLayoutFragment *) fragment {
    CGRect frame = [fragment layoutFragmentFrame];
    if (CGRectGetMaxY(frame) + [fragment bottomMargin] > CGRectGetMinY(dirty) && CGRectGetMinY(frame) - [fragment topMargin] < CGRectGetMaxY(dirty))
        [fragments addObject: fragment];
}

@end

@implementation NSTextView (NSTextKit2Drawing)

// The text range of a character range, in the view's content storage; a range past the end of the text is cut to it.
- (NSTextRange *) _textKit2RangeForCharacterRange: (NSRange) range {
#if !__BLOCKS__
    return nil; // see -_makeTextKit2ObjectsIfNeeded
#else
    NSTextContentStorage *content = [self textContentStorage];
    NSUInteger length = [[self textStorage] length];
    range.location = MIN(range.location, length);
    range.length = MIN(range.length, length - range.location);
    id<NSTextLocation> start = [content locationFromLocation: [[content documentRange] location] withOffset: (NSInteger) range.location];
    id<NSTextLocation> end = [content locationFromLocation: start withOffset: (NSInteger) range.length];
    return [[[NSTextRange alloc] initWithLocation: start endLocation: end] autorelease];
#endif /* __BLOCKS__ */
}

// Draws the selection under the fragments that intersect `rect`, in the view's coordinates. `usingViewport` finds the
// fragments through the viewport layout controller; the redraw under the insertion point does not, since it would make the
// controller's viewport that one point.
- (BOOL) _drawTextWithTextLayoutManagerInRect: (NSRect) rect usingViewport: (BOOL) usingViewport {
#if !__BLOCKS__
    // TextKit 2 is only reachable through Blocks; the text is drawn by the TextKit 1 layout manager.
    return NO;
#else
    NSTextLayoutManager *manager = [self textLayoutManager];
    if (manager == nil)
        return NO;
    NSPoint origin = [self textContainerOrigin];
    CGContextRef context = [[NSGraphicsContext currentContext] graphicsPort];

    // The selection goes under the text.
    NSColor *selectionColor = [[self selectedTextAttributes] objectForKey: NSBackgroundColorAttributeName] ?: [NSColor selectedTextBackgroundColor];
    for (NSValue *value in [self selectedRanges]) {
        NSRange selected = [value rangeValue];
        if (selected.length == 0 || selected.location == NSNotFound)
            continue;
        [manager enumerateTextSegmentsInRange: [self _textKit2RangeForCharacterRange: selected]
                                         type: NSTextLayoutManagerSegmentTypeSelection
                                      options: 0
                                   usingBlock: ^BOOL (NSTextRange *segmentRange, CGRect frame, CGFloat baseline, NSTextContainer *container) {
            CGContextSaveGState(context);
            CGContextSetFillColorWithColor(context, [selectionColor CGColor]);
            CGContextFillRect(context, CGRectOffset(frame, origin.x, origin.y));
            CGContextRestoreGState(context);
            return YES;
        }];
    }

    CGRect dirty = CGRectMake(rect.origin.x - origin.x, rect.origin.y - origin.y, rect.size.width, rect.size.height);
    NSMutableArray *fragments = [NSMutableArray array];
    if (usingViewport) {
        _NSTextViewFragmentCollector *collector = [[[_NSTextViewFragmentCollector alloc] init] autorelease];
        // The visible rectangle (the rectangle to draw when the view shows nothing, as when it is drawn into a bitmap) and what is
        // to be drawn.
        NSRect visible = [self visibleRect];
        visible = NSIsEmptyRect(visible) ? rect : NSUnionRect(visible, rect);
        collector->viewport = CGRectMake(visible.origin.x - origin.x, visible.origin.y - origin.y, visible.size.width, visible.size.height);
        collector->dirty = dirty;
        collector->fragments = fragments;
        NSTextViewportLayoutController *controller = [manager textViewportLayoutController];
        id previous = [controller delegate];
        [controller setDelegate: collector];
        [controller layoutViewport];
        [controller setDelegate: previous];
    } else {
        // No fragment at the top of the rectangle (it is below the text): nothing to draw.
        NSTextLayoutFragment *first = [manager textLayoutFragmentForPosition: CGPointMake(0, MAX(0, CGRectGetMinY(dirty)))];
        if (first != nil) {
            [manager enumerateTextLayoutFragmentsFromLocation: [[first rangeInElement] location]
                                                      options: NSTextLayoutFragmentEnumerationOptionsEnsuresLayout
                                                   usingBlock: ^BOOL (NSTextLayoutFragment *fragment) {
                CGRect frame = [fragment layoutFragmentFrame];
                if (CGRectGetMinY(frame) - [fragment topMargin] >= CGRectGetMaxY(dirty))
                    return NO;
                if (CGRectGetMaxY(frame) + [fragment bottomMargin] > CGRectGetMinY(dirty))
                    [fragments addObject: fragment];
                return YES;
            }];
        }
    }
    // Text without a colour of its own is drawn in the text colour, which is the fill colour of the fragments' context.
    CGContextSaveGState(context);
    CGContextSetFillColorWithColor(context, [[NSColor textColor] CGColor]);
    for (NSTextLayoutFragment *fragment in fragments) {
        CGRect frame = [fragment layoutFragmentFrame];
        [fragment drawAtPoint: CGPointMake(origin.x + frame.origin.x, origin.y + frame.origin.y) inContext: context];
    }
    CGContextRestoreGState(context);
    return YES;
#endif /* __BLOCKS__ */
}

// The view rectangle of the characters, from the layout manager's text segments: the union of their frames, or for an empty
// range the one pixel wide insertion point. NO when the view does not use TextKit 2, or the segments are not there.
- (BOOL) _textLayoutManagerViewRect: (NSRect *) result forCharacterRange: (NSRange) range {
#if !__BLOCKS__
    // TextKit 2 segments are only reachable through Blocks.
    return NO;
#else
    NSTextLayoutManager *manager = [self textLayoutManager];
    if (manager == nil)
        return NO;
    __block NSRect found = NSZeroRect;
    __block BOOL any = NO;
    [manager enumerateTextSegmentsInRange: [self _textKit2RangeForCharacterRange: range]
                                     type: NSTextLayoutManagerSegmentTypeStandard
                                  options: [self selectionAffinity] == NSSelectionAffinityUpstream
                                                   ? NSTextLayoutManagerSegmentOptionsUpstreamAffinity : 0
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
#endif /* __BLOCKS__ */
}

@end
