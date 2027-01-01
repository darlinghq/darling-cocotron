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
#import <AppKit/NSLayoutManager.h>
#import <AppKit/NSTextContentManager.h>
#import <AppKit/NSTextContainer.h>
#import <AppKit/NSTextLayoutManager.h>
#import <AppKit/NSTextView.h>
#import <objc/runtime.h>
#include <math.h>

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
- (NSArray *) textAttachmentViewProviders;
- (CGRect) frameForTextAttachmentAtLocation: (id<NSTextLocation>) location;
@end

#if __BLOCKS__
@protocol _NSTextViewAttachmentViewProvider <NSObject>
- (id<NSTextLocation>) location;
- (NSView *) view;
@end
#endif /* __BLOCKS__ */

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
#if __BLOCKS__
static const char textKit2AttachmentViewsKey; // NSMutableArray of attachment subviews added by TextKit 2 sync
#endif /* __BLOCKS__ */

// NSTextContainer's own -layoutManager: a client's override may forbid the call.
static NSLayoutManager *containerLayoutManager(NSTextContainer *container) {
    SEL selector = @selector(layoutManager);
    return ((NSLayoutManager * (*) (id, SEL))[NSTextContainer instanceMethodForSelector: selector])(container, selector);
}

// YES when the client put the container in a layout manager of its own, which takes it out of TextKit 2 (macOS 26.7.3).
static BOOL containerWasMoved(NSTextContainer *container, NSTextLayoutManager *textLayoutManager) {
    NSLayoutManager *held = containerLayoutManager(container);
    return held != nil && [textLayoutManager respondsToSelector: @selector(_textKit1LayoutManager)] &&
           held != [textLayoutManager _textKit1LayoutManager];
}

@interface NSTextView (NSTextKit2Hooks)
- (void) _setTextStorage: (NSTextStorage *) storage; // NSTextView.m
- (NSLayoutManager *) _backingLayoutManager;       // NSTextView.m
- (BOOL) _usesTextKit2;
- (BOOL) _usesClientTextKit2Stack;
- (BOOL) _replaceClientTextKit2TextStorage: (NSTextStorage *) textStorage;
- (BOOL) _adoptClientTextKit2StackOfContainer: (NSTextContainer *) container;
- (void) _leaveClientTextKit2Stack;
- (void) _removeTrackedTextKit2AttachmentViews;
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
    if (objc_getAssociatedObject(self, &textKit2RequestedKey) == nil)
        return;
    NSTextLayoutManager *layoutManager = objc_getAssociatedObject(self, &textLayoutManagerKey);
    NSTextContentStorage *contentStorage = objc_getAssociatedObject(self, &textContentStorageKey);
    if (layoutManager == nil) {
        layoutManager = [[[NSTextLayoutManager alloc] init] autorelease];
        if (![layoutManager respondsToSelector: @selector(_adoptLayoutManager:textContainer:)])
            return;
        contentStorage = [[[NSTextContentStorage alloc] init] autorelease];
        [layoutManager _adoptLayoutManager: [self _backingLayoutManager] textContainer: [self textContainer]];
        [contentStorage setTextStorage: [self textStorage]];
        [contentStorage addTextLayoutManager: layoutManager];
        objc_setAssociatedObject(self, &textContentStorageKey, contentStorage, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(self, &textLayoutManagerKey, layoutManager, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }
    if ([layoutManager textContainer] != [self textContainer])
        [layoutManager _adoptLayoutManager: [self _backingLayoutManager] textContainer: [self textContainer]];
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
        [self _removeTrackedTextKit2AttachmentViews];
        objc_setAssociatedObject(self, &textLayoutManagerKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(self, &textContentStorageKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(self, &textKit2RequestedKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }
    [self _makeTextKit2ObjectsIfNeeded];
}

// A client-built TextKit 2 stack: a container with a -textLayoutManager makes the view use that layout manager, derive its
// content storage live from it, and follow storage or content-manager switches (macOS 26.1 probes P37 cases 3-4 and P43).
// Test: tests/appkit-textview-client-textkit2-stack.m
- (BOOL) _usesClientTextKit2Stack {
    return objc_getAssociatedObject(self, &textKit2ClientStackKey) != nil;
}

- (BOOL) _usesTextKit2 {
#if !__BLOCKS__
    return NO;
#else
    return [self _usesClientTextKit2Stack] || objc_getAssociatedObject(self, &textKit2RequestedKey) != nil;
#endif /* __BLOCKS__ */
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
    if (containerWasMoved(container, layoutManager))
        return NO;
    if (objc_getAssociatedObject(self, &textLayoutManagerKey) != layoutManager)
        [self _removeTrackedTextKit2AttachmentViews];
    objc_setAssociatedObject(self, &textKit2RequestedKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(self, &textLayoutManagerKey, layoutManager, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(self, &textContentStorageKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(self, &textKit2ClientStackKey, [NSNumber numberWithBool: YES], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return YES;
#endif /* __BLOCKS__ */
}

// For -initWithFrame:textContainer: and -setTextContainer:, the container's text storage. A TextKit 2 client's container may
// answer no layout manager (as the one Apple Notes makes), so its content storage is asked first.
- (NSTextStorage *) _textStorageOfContainer: (NSTextContainer *) container {
    if ([self _adoptClientTextKit2StackOfContainer: container])
        return [[self textContentStorage] textStorage];
    return [[container layoutManager] textStorage];
}

- (void) _leaveMovedClientTextKit2Stack {
    if (![self _usesClientTextKit2Stack])
        return;
    NSTextLayoutManager *textLayoutManager = objc_getAssociatedObject(self, &textLayoutManagerKey);
    if (!containerWasMoved([self textContainer], textLayoutManager))
        return;
    // -addTextContainer: leaves it listed in the client's manager too, which would hand the view its storage again.
    NSLayoutManager *clients = [textLayoutManager _textKit1LayoutManager];
    NSUInteger index = [[clients textContainers] indexOfObjectIdenticalTo: [self textContainer]];
    if (index != NSNotFound)
        [clients removeTextContainerAtIndex: index];
    [self _leaveClientTextKit2Stack];
}

- (void) _leaveClientTextKit2Stack {
    [self _removeTrackedTextKit2AttachmentViews];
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

- (BOOL) _replaceClientTextKit2TextStorage: (NSTextStorage *) textStorage {
    if (![self _usesClientTextKit2Stack])
        return NO;
    if (textStorage == nil)
        [NSException raise: NSInvalidArgumentException format: @"-[NSTextView replaceTextStorage:]: nil textStorage"];
    NSTextContentStorage *contentStorage = [self textContentStorage];
    if (contentStorage != nil)
        [contentStorage setTextStorage: textStorage];
    return YES;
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
#if __BLOCKS__
    if ([self _usesClientTextKit2Stack]) {
        NSTextLayoutManager *layoutManager = objc_getAssociatedObject(self, &textLayoutManagerKey);
        id contentManager = [layoutManager textContentManager];
        return [contentManager isKindOfClass: [NSTextContentStorage class]] ? contentManager : nil;
    }
#endif /* __BLOCKS__ */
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
    CGRect viewport;           // the visible rectangle, in the text container's coordinates
    NSMutableArray *fragments; // the caller's, not retained
}
@end

@implementation _NSTextViewFragmentCollector

- (CGRect) viewportBoundsForTextViewportLayoutController: (id) controller {
    return viewport;
}

- (void) textViewportLayoutController: (id) controller configureRenderingSurfaceForTextLayoutFragment: (NSTextLayoutFragment *) fragment {
    [fragments addObject: fragment];
}

@end

@implementation NSTextView (NSTextKit2Drawing)

- (void) _removeTrackedTextKit2AttachmentViews {
#if __BLOCKS__
    NSMutableArray *tracked = objc_getAssociatedObject(self, &textKit2AttachmentViewsKey);
    if (tracked == nil)
        return;
    NSArray *snapshot = [[tracked copy] autorelease];
    objc_setAssociatedObject(self, &textKit2AttachmentViewsKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    for (NSView *view in snapshot) {
        if ([view superview] == self)
            [view removeFromSuperview];
    }
#endif /* __BLOCKS__ */
}

#if __BLOCKS__
- (NSArray *) _collectTextKit2ViewportFragmentsInRect: (NSRect) rect {
    NSTextLayoutManager *manager = [self textLayoutManager];
    if (manager == nil)
        return nil;
    NSPoint origin = [self textContainerOrigin];
    // The visible rectangle (the fallback rectangle when the view shows nothing, as when it is drawn into a bitmap) and
    // the requested rectangle.
    NSRect visible = [self visibleRect];
    visible = NSIsEmptyRect(visible) ? rect : NSUnionRect(visible, rect);
    if (NSIsEmptyRect(visible))
        return [NSArray array];
    NSMutableArray *fragments = [NSMutableArray array];
    _NSTextViewFragmentCollector *collector = [[[_NSTextViewFragmentCollector alloc] init] autorelease];
    collector->viewport = CGRectMake(visible.origin.x - origin.x, visible.origin.y - origin.y, visible.size.width, visible.size.height);
    collector->fragments = fragments;
    NSTextViewportLayoutController *controller = [manager textViewportLayoutController];
    id previous = [controller delegate];
    @try {
        [controller setDelegate: collector];
        [controller layoutViewport];
    } @finally {
        [controller setDelegate: previous];
    }
    return fragments;
}

// Places TextKit 2 attachment views directly in NSTextView at textContainerOrigin + fragmentFrame.origin + attFrame.origin
// (Darling's choice; macOS uses an internal viewport element container) and removes tracked views no longer in the viewport.
- (void) _syncTextKit2AttachmentViewsForFragments: (NSArray *) fragments {
    NSPoint origin = [self textContainerOrigin];
    NSMutableArray *visible = nil;

    for (NSTextLayoutFragment *fragment in fragments) {
        if (![fragment respondsToSelector: @selector(textAttachmentViewProviders)] ||
            ![fragment respondsToSelector: @selector(frameForTextAttachmentAtLocation:)])
            continue;
        NSArray *providers = [fragment textAttachmentViewProviders];
        if ([providers count] == 0)
            continue;
        CGRect fragFrame = [fragment layoutFragmentFrame];
        for (id<_NSTextViewAttachmentViewProvider> provider in providers) {
            if (![provider respondsToSelector: @selector(view)] ||
                ![provider respondsToSelector: @selector(location)])
                continue;
            NSView *av = [provider view];
            if (av == nil || [self isDescendantOf: av])
                continue;
            id<NSTextLocation> loc = [provider location];
            if (loc == nil)
                continue;
            CGRect attFrame = [fragment frameForTextAttachmentAtLocation: loc];
            NSRect viewFrame = NSMakeRect(origin.x + fragFrame.origin.x + attFrame.origin.x,
                                          origin.y + fragFrame.origin.y + attFrame.origin.y,
                                          attFrame.size.width,
                                          attFrame.size.height);
            if (!isfinite(viewFrame.origin.x) || !isfinite(viewFrame.origin.y) ||
                !isfinite(viewFrame.size.width) || !isfinite(viewFrame.size.height) ||
                !(viewFrame.size.width > 0) || !(viewFrame.size.height > 0))
                continue;
            if (!NSEqualRects([av frame], viewFrame))
                [av setFrame: viewFrame];
            if ([av superview] != self)
                [self addSubview: av];
            if (visible == nil)
                visible = [NSMutableArray array];
            if ([visible indexOfObjectIdenticalTo: av] == NSNotFound)
                [visible addObject: av];
        }
    }

    NSMutableArray *tracked = objc_getAssociatedObject(self, &textKit2AttachmentViewsKey);
    NSMutableArray *stale = nil;
    if (tracked != nil) {
        for (NSView *old in tracked) {
            if (visible == nil || [visible indexOfObjectIdenticalTo: old] == NSNotFound) {
                if (stale == nil)
                    stale = [NSMutableArray array];
                [stale addObject: old];
            }
        }
    }

    if (visible != nil)
        objc_setAssociatedObject(self, &textKit2AttachmentViewsKey, visible, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    else if (tracked != nil)
        objc_setAssociatedObject(self, &textKit2AttachmentViewsKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    for (NSView *old in stale) {
        if ([old superview] == self)
            [old removeFromSuperview];
    }
}

- (void) viewWillDraw {
    if ([self textLayoutManager] != nil) {
        NSRect visible = [self visibleRect];
        NSArray *fragments = NSIsEmptyRect(visible)
            ? [NSArray array]
            : [self _collectTextKit2ViewportFragmentsInRect: visible];
        [self _syncTextKit2AttachmentViewsForFragments: fragments];
    }
    [super viewWillDraw];
}
#endif /* __BLOCKS__ */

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
        NSArray *viewportFragments = [self _collectTextKit2ViewportFragmentsInRect: rect];
        [self _syncTextKit2AttachmentViewsForFragments: viewportFragments];
        for (NSTextLayoutFragment *fragment in viewportFragments) {
            CGRect frame = [fragment layoutFragmentFrame];
            if (CGRectGetMaxY(frame) + [fragment bottomMargin] > CGRectGetMinY(dirty) &&
                CGRectGetMinY(frame) - [fragment topMargin] < CGRectGetMaxY(dirty))
                [fragments addObject: fragment];
        }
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
