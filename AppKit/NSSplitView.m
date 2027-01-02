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

#import <AppKit/NSColor.h>
#import <AppKit/NSCursor.h>
#import <AppKit/NSEvent.h>
#import <AppKit/NSGraphics.h>
#import <AppKit/NSGraphicsContext.h>
#import <AppKit/NSGraphicsStyle.h>
#import <AppKit/NSImage.h>
#import <AppKit/NSRaise.h>
#import <AppKit/NSSplitView.h>
#import <AppKit/NSWindow.h>
#import <Foundation/NSKeyedArchiver.h>
#import <Foundation/NSRaise.h>
#import <Foundation/NSUserDefaults.h>
#import <AppKit/NSLayoutConstraint.h>
#import <objc/runtime.h>
#import "NSLayoutConstraintInternal.h"
#import "NSWeakOwner.h"

NSString *const NSSplitViewDidResizeSubviewsNotification =
        @"NSSplitViewDidResizeSubviewsNotification";
NSString *const NSSplitViewWillResizeSubviewsNotification =
        @"NSSplitViewWillResizeSubviewsNotification";

@interface NSObject (NSSplitViewControllerManagement)
- (BOOL) _managesSplitView: (NSSplitView *) splitView;
@end

@interface NSSplitView ()
- (NSArray *) _arrangedList;
- (CGFloat) _lengthOfSubview: (NSView *) view;
- (void) _restoreDividerPositions;
- (NSString *) _currentArrangement;
- (void) _recordArrangement;
- (CGFloat) _leadingEdgeOfDividerAtIndex: (NSUInteger) index;
- (void) _getRoomStart: (CGFloat *) start length0: (CGFloat *) length0 length1: (CGFloat *) length1 aroundDividerAtIndex: (NSInteger) index;
@end

@implementation NSSplitView

// Operated at once: the click that activates the window is delivered to it
// (see -[NSWindow sendEvent:]).
// The nib is loaded completely: the divider thickness the subviews were laid
// out for may differ from ours, in which case they are fitted to the split view.
- (void) awakeFromNib {
    if ([[self _arrangedList] count] == 0)
        return;

    CGFloat used = 0;
    NSUInteger visible = 0;

    for (NSView *subview in [self _arrangedList]) {
        if ([self isSubviewCollapsed: subview])
            continue;
        used += [self _lengthOfSubview: subview];
        visible++;
    }
    if (visible > 1)
        used += [self dividerThickness] * (visible - 1);
    if (fabs(used - ([self isVertical] ? NSWidth([self bounds]) : NSHeight([self bounds]))) > 0.5)
        [self adjustSubviews];
}

- (BOOL) acceptsFirstMouse: (NSEvent *) event {
    return YES;
}

- (void) encodeWithCoder: (NSCoder *) coder {
    [super encodeWithCoder: coder];

    if ([coder allowsKeyedCoding]) {
        [coder encodeBool: NS_EXTRA(NSSplitView, self)->_isVertical forKey: @"NSIsVertical"];
        [coder encodeInteger: NS_EXTRA(NSSplitView, self)->_dividerStyle forKey: @"NSDividerStyle"];
        if (NS_EXTRA(NSSplitView, self)->_isPaneSplitter)
            [coder encodeBool: YES forKey: @"NSIsPaneSplitter"];
    }
}

- (instancetype) initWithFrame: (NSRect) frame {
    self = [super initWithFrame: frame];
    if (self != nil)
        NS_EXTRA(NSSplitView, self)->_dividerStyle = NSSplitViewDividerStyleThick;
    return self;
}

- initWithCoder: (NSCoder *) coder {
    [super initWithCoder: coder];

    if ([coder allowsKeyedCoding]) {
        NSKeyedUnarchiver *keyed = (NSKeyedUnarchiver *) coder;

        NS_EXTRA(NSSplitView, self)->_isVertical = [keyed decodeBoolForKey: @"NSIsVertical"];
        NS_EXTRA(NSSplitView, self)->_isPaneSplitter = [keyed decodeBoolForKey: @"NSIsPaneSplitter"];
        // Written for the thin and pane splitter styles; without it the
        // divider is thick, the default.
        if ([keyed containsValueForKey: @"NSDividerStyle"])
            NS_EXTRA(NSSplitView, self)->_dividerStyle = [keyed decodeIntegerForKey: @"NSDividerStyle"];
        else
            NS_EXTRA(NSSplitView, self)->_dividerStyle = NSSplitViewDividerStyleThick;
        // The subviews keep the frames they were archived with. They are not
        // all complete yet when the archive reached one of them before the
        // split view (the nib connects a subview first, and the split view is
        // decoded from its superview reference): fitting them here would lay
        // out a subview whose frame is still empty. -awakeFromNib fits them
        // once the whole nib is loaded.
    } else {
        // The delegate (a one-object group up to version 16), and from version 348 a
        // byte whose bit 0 is the vertical flag (its other bits do not change the
        // divider style: that is not archived).
        NSInteger version = [coder versionForClassName: @"NSSplitView"];
        id delegate = nil;
        char flags = 0;

        if (version <= 16) {
            [coder decodeValuesOfObjCTypes: "@", &delegate];
            [delegate autorelease];
        } else {
            delegate = [coder decodeObject];
        }
        if (version >= 348) {
            [coder decodeValueOfObjCType: @encode(char) at: &flags];
        }
        NS_EXTRA(NSSplitView, self)->_isVertical = (flags & 1) ? YES : NO;
        NS_EXTRA(NSSplitView, self)->_dividerStyle = NSSplitViewDividerStyleThick;
        [self setDelegate: delegate];
    }

    return self;
}

- (void) dealloc {
    objc_storeWeak(&NS_EXTRA(NSSplitView, self)->_delegate, nil);
    [NS_EXTRA(NSSplitView, self)->_autosaveName release];
    [NS_EXTRA(NSSplitView, self)->_explicitArranged release];
    [NS_EXTRA(NSSplitView, self)->_dividerColorOverride release];
    [NS_EXTRA(NSSplitView, self)->_arrangement release];
    NS_EXTRA_FREE(NSSplitView, self);
    [super dealloc];
}

// A zeroing weak reference, as the public documentation declares the delegate
- (id) delegate {
    return objc_loadWeak(&NS_EXTRA(NSSplitView, self)->_delegate);
}

- (BOOL) isVertical {
    return NS_EXTRA(NSSplitView, self)->_isVertical;
}

- (void) _postNoteWillResize {
    [[NSNotificationCenter defaultCenter]
            postNotificationName: NSSplitViewWillResizeSubviewsNotification
                          object: self];
}

- (void) _postNoteDidResize {
    [[NSNotificationCenter defaultCenter]
            postNotificationName: NSSplitViewDidResizeSubviewsNotification
                          object: self];
}

- (void) setDelegate: (id) delegate {
    id previous = objc_loadWeak(&NS_EXTRA(NSSplitView, self)->_delegate);
    if ([previous respondsToSelector: @selector(splitViewDidResizeSubviews:)])
        [[NSNotificationCenter defaultCenter]
                removeObserver: previous
                          name: NSSplitViewDidResizeSubviewsNotification
                        object: self];
    if ([previous respondsToSelector: @selector(splitViewWillResizeSubviews:)])
        [[NSNotificationCenter defaultCenter]
                removeObserver: previous
                          name: NSSplitViewWillResizeSubviewsNotification
                        object: self];

    storeWeakOwner(&NS_EXTRA(NSSplitView, self)->_delegate, delegate);
    id const current = objc_loadWeak(&NS_EXTRA(NSSplitView, self)->_delegate);

    if ([current respondsToSelector: @selector(splitViewDidResizeSubviews:)])
        [[NSNotificationCenter defaultCenter]
                addObserver: current
                   selector: @selector(splitViewDidResizeSubviews:)
                       name: NSSplitViewDidResizeSubviewsNotification
                     object: self];
    if ([current respondsToSelector: @selector(splitViewWillResizeSubviews:)])
        [[NSNotificationCenter defaultCenter]
                addObserver: current
                   selector: @selector(splitViewWillResizeSubviews:)
                       name: NSSplitViewWillResizeSubviewsNotification
                     object: self];
}

- (void) setVertical: (BOOL) flag {
    if (NS_EXTRA(NSSplitView, self)->_isVertical == flag) {
        // Don't do unneccessary work
        return;
    }
    NS_EXTRA(NSSplitView, self)->_isVertical = flag;
    [self setNeedsUpdateConstraints: YES];

    // Now get the split axis sorted
    [self adjustSubviews];
}

- (BOOL) isFlipped {
    return YES;
}

- (BOOL) isSubviewCollapsed: (NSView *) subview {

    /* From Apple's header comments:
     * Collapsed subviews are hidden but retained by the split view.
     * Collapsing of a subview will not change its bounds, but may set its frame
     * to zero pixels high (in horizontal split views) or zero pixels wide
     * (vertical).
     */
    return [subview isHidden];
}

// QUIRK: a flag of its own that is kept and archived: neither the divider style nor its thickness follows it. Not
// documented. Evidence: black-box observation on macOS 10.14.4, 26.7.3 and 27.3 (tier 2).
// Test: tests/appkit-layout-controls-api.m
- (BOOL) isPaneSplitter {
    return NS_EXTRA(NSSplitView, self)->_isPaneSplitter;
}

- (void) setIsPaneSplitter: (BOOL) paneSplitter {
    NS_EXTRA(NSSplitView, self)->_isPaneSplitter = paneSplitter;
}

- (void) setDividerStyle: (NSSplitViewDividerStyle) style {
    NS_EXTRA(NSSplitView, self)->_dividerStyle = style;
    [self setNeedsUpdateConstraints: YES];
    [self setNeedsDisplay: YES];
}

- (NSSplitViewDividerStyle) dividerStyle {
    return NS_EXTRA(NSSplitView, self)->_dividerStyle;
}

// The autosaved layout is this implementation's own format; Apple does not
// document its format and applications only name the layout. A defaults array
// holds, for every divider, the leading subview's length as a fraction of the
// space not taken by dividers.
static NSString *autosaveKey(NSString *name) {
    return [@"NSSplitView Divider Fractions " stringByAppendingString: name];
}

- (CGFloat) _lengthOfSubview: (NSView *) view {
    if ([self isSubviewCollapsed: view])
        return 0;
    return [self isVertical] ? NSWidth([view frame]) : NSHeight([view frame]);
}

- (CGFloat) _spaceForSubviews {
    NSSize size = [self bounds].size;
    CGFloat length = [self isVertical] ? size.width : size.height;

    return length - [self dividerThickness] * ([[self _arrangedList] count] - 1);
}

- (NSString *) autosaveName {
    return NS_EXTRA(NSSplitView, self)->_autosaveName;
}

- (void) setAutosaveName: (NSString *) name {
    if ([name length] == 0)
        name = nil;
    name = [name copy];
    [NS_EXTRA(NSSplitView, self)->_autosaveName release];
    NS_EXTRA(NSSplitView, self)->_autosaveName = name;
    [self _restoreDividerPositions];
}

- (void) _restoreDividerPositions {
    NSUInteger i, count = [[self _arrangedList] count];
    CGFloat space = [self _spaceForSubviews], position = 0;
    NSArray *saved;

    if (NS_EXTRA(NSSplitView, self)->_autosaveName == nil || count < 2 || space <= 0)
        return;
    // Each setPosition: below saves the layout again, replacing this entry.
    saved = [[[[NSUserDefaults standardUserDefaults]
            arrayForKey: autosaveKey(NS_EXTRA(NSSplitView, self)->_autosaveName)] retain] autorelease];
    if ([saved count] != count - 1)
        return;
    for (id fraction in saved)
        if (![fraction isKindOfClass: [NSNumber class]])
            return;

    for (i = 0; i + 1 < count; i++) {
        position += [[saved objectAtIndex: i] doubleValue] * space;
        [self setPosition: position ofDividerAtIndex: i];
        position += [self dividerThickness];
    }
}

- (void) _autosaveSubviewLayoutIfNecessary {
    NSUInteger i, count = [[self _arrangedList] count];
    CGFloat space = [self _spaceForSubviews];
    NSMutableArray *saved;

    if (NS_EXTRA(NSSplitView, self)->_autosaveName == nil || count < 2 || space <= 0)
        return;
    saved = [NSMutableArray array];
    for (i = 0; i + 1 < count; i++)
        [saved addObject: [NSNumber numberWithDouble:
                        [self _lengthOfSubview: [[self _arrangedList] objectAtIndex: i]] / space]];
    [[NSUserDefaults standardUserDefaults] setObject: saved
                                              forKey: autosaveKey(NS_EXTRA(NSSplitView, self)->_autosaveName)];
}

static const char holdingPriorityKey;
static const char preferredLengthKey;

// The length the constraint-based layout keeps for a subview: its length when it
// was arranged, and after that the length the user (or the API) last gave it.
- (CGFloat) _preferredLengthOfSubview: (NSView *) subview {
    NSNumber *length = objc_getAssociatedObject(subview, &preferredLengthKey);

    if (length != nil)
        return [length doubleValue];
    return [self isVertical] ? NSWidth([subview frame]) : NSHeight([subview frame]);
}

- (void) _recordPreferredLengthOfSubview: (NSView *) subview {
    CGFloat length = [self isVertical] ? NSWidth([subview frame]) : NSHeight([subview frame]);

    objc_setAssociatedObject(subview, &preferredLengthKey, [NSNumber numberWithDouble: length], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

- (void) _recordPreferredLengths {
    CGFloat boundsLength = [self isVertical] ? NSWidth([self bounds]) : NSHeight([self bounds]);
    if (boundsLength <= 0)
        return;

    NSView *subview;

    for (subview in [self _arrangedList])
        if (![self isSubviewCollapsed: subview])
            [self _recordPreferredLengthOfSubview: subview];
}

- (NSLayoutPriority) _holdingPriorityOfSubview: (NSView *) subview {
    NSNumber *priority = objc_getAssociatedObject(subview, &holdingPriorityKey);

    return priority != nil ? [priority floatValue] : NSLayoutPriorityDefaultLow;
}

// When the split view changes size and the visible arranged subviews do not
// all hold their size equally, the subviews with the lowest holding priority
// absorb the change first (in proportion to their current lengths), up to the
// point where they are empty; what is left over passes on to the next higher
// priority (only for constraint-based layout, see below). Returns the new length of every visible arranged subview, or nil
// when all of them have the same priority (then the proportional resize
// applies).
- (NSArray *) _lengthsByHoldingPriorityForTotal: (CGFloat) total {
    NSMutableArray *visible = [NSMutableArray array];
    NSView *subview;

    for (subview in [self _arrangedList])
        if (![self isSubviewCollapsed: subview])
            [visible addObject: subview];

    NSUInteger i, count = [visible count];
    BOOL differs = NO;
    BOOL constraintBased = NO;

    // QUIRK: holding priorities only count when the split view arranges its
    // subviews by constraints; a frame-based split view resizes its subviews
    // proportionally whatever the priorities are (matching -updateConstraints).
    // Evidence: black-box observation on macOS 26.7.3 (V605) and macOS 26.1 (X41).
    // Tests: appkit-split-view-holding-priority.m, appkit-splitviewcontroller-holding-priority.m
    for (i = 0; i < count; i++)
        if (![[visible objectAtIndex: i] translatesAutoresizingMaskIntoConstraints])
            constraintBased = YES;
    if (!constraintBased)
        return nil;

    for (i = 1; i < count; i++)
        if ([self _holdingPriorityOfSubview: [visible objectAtIndex: i]] !=
            [self _holdingPriorityOfSubview: [visible objectAtIndex: 0]])
            differs = YES;
    if (!differs)
        return nil;

    CGFloat lengths[count], priorities[count], before = 0;
    BOOL done[count];

    for (i = 0; i < count; i++) {
        NSView *v = [visible objectAtIndex: i];

        lengths[i] = MAX(0, [self _preferredLengthOfSubview: v]);
        priorities[i] = [self _holdingPriorityOfSubview: v];
        done[i] = NO;
        before += lengths[i];
    }
    if (before <= 0)
        return nil;

    CGFloat remaining = total - before;

    for (NSUInteger pass = 0; pass < count && fabs(remaining) >= 1; pass++) {
        CGFloat lowest = 0, groupLength = 0;
        NSUInteger groupCount = 0;
        BOOL found = NO;

        for (i = 0; i < count; i++)
            if (!done[i] && (!found || priorities[i] < lowest)) {
                lowest = priorities[i];
                found = YES;
            }
        for (i = 0; i < count; i++)
            if (!done[i] && priorities[i] == lowest) {
                groupLength += lengths[i];
                groupCount++;
                done[i] = YES;
            }
        if (groupCount == 0 || (groupLength <= 0 && remaining < 0))
            continue;

        CGFloat newLength = MAX(0, groupLength + remaining), assigned = 0;
        NSInteger last = -1;

        for (i = 0; i < count; i++)
            if (priorities[i] == lowest) {
                lengths[i] = groupLength > 0
                                     ? floor(lengths[i] * newLength / groupLength)
                                     : floor(newLength / groupCount);
                assigned += lengths[i];
                last = i;
            }
        lengths[last] += newLength - assigned;
        remaining -= newLength - groupLength;
    }

    NSMutableArray *result = [NSMutableArray arrayWithCapacity: count];

    for (i = 0; i < count; i++)
        [result addObject: [NSNumber numberWithDouble: lengths[i]]];
    return result;
}

// A divider with only collapsed panes on one side of it takes no room when the delegate hides it.
- (BOOL) _isDividerHiddenAtIndex: (NSInteger) index {
    NSArray *arranged = [self _arrangedList];
    NSInteger count = [arranged count], i = 0, j = count - 1;
    id delegate = [self delegate];

    if (index < 0 || index + 1 >= count || ![delegate respondsToSelector: @selector(splitView:shouldHideDividerAtIndex:)])
        return NO;
    while (i <= index && [self isSubviewCollapsed: [arranged objectAtIndex: i]])
        i++;
    while (j > index && [self isSubviewCollapsed: [arranged objectAtIndex: j]])
        j--;
    return (i > index || j == index) && [delegate splitView: self shouldHideDividerAtIndex: (int) index];
}

// How many of the dividers from the one at the index on take room
- (NSUInteger) _shownDividerCountFromIndex: (NSUInteger) index {
    NSUInteger i, shown = 0, count = [[self _arrangedList] count];

    for (i = index; i + 1 < count; i++)
        if (![self _isDividerHiddenAtIndex: i])
            shown++;
    return shown;
}

// Lays the arranged subviews out along the split axis (x for vertical split
// views, y otherwise) so that they and the dividers fill the split view, and
// sizes them across it to the split view's bounds.
//
// The visible subviews keep the proportions of their lengths, as AppKit
// documents for adjustSubviews. Each subview ends where the running sum of
// the lengths before it ends, scaled to the space and rounded to the nearest
// point (half points up), so the rounding never builds up and the last subview
// ends at the far edge, or where the dividers of the collapsed subviews after
// it start (not observed on macOS: the evidence below has the first or a middle
// subview hidden). A divider follows every arranged subview but the last,
// hidden (collapsed) ones included, unless -_isDividerHiddenAtIndex: says it takes
// no room; a hidden subview takes no space and keeps its frame. When no visible
// subview has a length, they share the space equally. Constraint-based split views whose subviews hold their lengths at
// different priorities use those priorities instead
// (-_lengthsByHoldingPriorityForTotal:).
//
// QUIRK: the rounding to the nearest point of the running sum and the divider
// kept for hidden subviews are not documented. Evidence: black-box observation
// of adjustSubviews and of split view resizing on macOS 10.14.4 and 26.7.3
// (tier 2; both agree), probes mac-probes/aqua-metric-followups.m and -2.m of
// the research notes: two 40-point subviews in a 100-point split view become
// 46 and 45 points with the thick divider, 50 and 49 with the thin one.
// Test: appkit-split-view-proportional.m (test_quirk_rounding,
// test_quirk_hidden_subviews)
- (void) _adjustSubviewLengths {
    BOOL vertical = [self isVertical];
    NSArray *arranged = [self _arrangedList];
    NSRect bounds = [self bounds];
    CGFloat start = vertical ? NSMinX(bounds) : NSMinY(bounds);
    CGFloat thickness = [self dividerThickness];
    NSUInteger i, count = [arranged count], visibleCount = 0;
    CGFloat total = 0;

    for (i = 0; i < count; i++) {
        NSView *subview = [arranged objectAtIndex: i];

        if ([self isSubviewCollapsed: subview])
            continue;
        ++visibleCount;
        total += MAX(0, vertical ? NSWidth([subview frame]) : NSHeight([subview frame]));
    }
    if (visibleCount == 0)
        return;

    CGFloat space = MAX(0, (vertical ? NSWidth(bounds) : NSHeight(bounds)) - thickness * [self _shownDividerCountFromIndex: 0]);
    NSArray *held = [self _lengthsByHoldingPriorityForTotal: space];
    NSUInteger visibleIndex = 0;
    CGFloat sum = 0, end = 0, position = start;

    for (i = 0; i < count; i++) {
        NSView *subview = [arranged objectAtIndex: i];

        if (![self isSubviewCollapsed: subview]) {
            CGFloat length;

            ++visibleIndex;
            if (held != nil) {
                length = [[held objectAtIndex: visibleIndex - 1] doubleValue];
            } else {
                CGFloat newEnd;

                sum += total > 0 ? MAX(0, vertical ? NSWidth([subview frame]) : NSHeight([subview frame])) : 1;
                newEnd = visibleIndex == visibleCount
                                 ? space
                                 : floor(sum * space / (total > 0 ? total : visibleCount) + 0.5);
                length = MAX(0, newEnd - end);
                end = newEnd;
            }
            // The last visible subview ends where the dividers after it start (those of collapsed subviews)
            if (visibleIndex == visibleCount)
                length = MAX(0, start + (vertical ? NSWidth(bounds) : NSHeight(bounds)) - position -
                                        thickness * [self _shownDividerCountFromIndex: i]);

            NSRect frame = bounds;

            if (vertical) {
                frame.origin.x = position;
                frame.size.width = length;
            } else {
                frame.origin.y = position;
                frame.size.height = length;
            }
            [subview setFrame: frame];
            position += length;
        }
        if (i + 1 < count && ![self _isDividerHiddenAtIndex: i])
            position = MIN(start + (vertical ? NSWidth(bounds) : NSHeight(bounds)), position + thickness);
    }
}

/**
 * Apple says this method sets the frames of the split view's subviews so that
 * they, plus the dividers, fill the split view. The default implementation of
 * this method resizes all of the subviews proportionally so that the ratio of
 * heights (in the horizontal split view case) or widths (in the vertical split
 * view case) doesn't change, even though the absolute sizes of the subviews do
 * change. This message should be sent to split views from which subviews have
 * been added or removed, to reestablish the consistency of subview placement.
 */
- (void) adjustSubviews {

    if ([[self _arrangedList] count] == 0) {
        return;
    }

    [self _postNoteWillResize];

    [self _adjustSubviewLengths];
    [self _recordArrangement];
    [self setNeedsDisplay: YES];
    [self _postNoteDidResize];
}

// What -layout compares: the size of the split view, the divider thickness and the frame and collapsed state of every
// arranged subview.
- (NSString *) _currentArrangement {
    NSMutableString *result = [NSMutableString stringWithFormat: @"%@|%g", NSStringFromSize([self bounds].size), [self dividerThickness]];

    for (NSView *subview in [self _arrangedList])
        [result appendFormat: @"|%@%d", NSStringFromRect([subview frame]), (int) [self isSubviewCollapsed: subview]];
    return result;
}

- (void) _recordArrangement {
    NSString *current = [self _currentArrangement];

    [NS_EXTRA(NSSplitView, self)->_arrangement release];
    NS_EXTRA(NSSplitView, self)->_arrangement = [current retain];
}

// The thicknesses of the divider styles, as macOS 10.14.4 and 26.7.3 report
// them.
- (CGFloat) dividerThickness {
    switch (NS_EXTRA(NSSplitView, self)->_dividerStyle) {
    case NSSplitViewDividerStyleThin:
        return 1;
    case NSSplitViewDividerStylePaneSplitter:
        return 10;
    default:
        return 9;
    }
}

// Thin dividers are a faint line; thick and pane splitter dividers have a clear divider color, so a thick
// divider shows only its dimple unless a subclass gives it a color. A pane splitter is drawn opaque,
// whatever the divider color.
// QUIRK: the divider color of thick and pane splitter dividers is not documented. Evidence: black-box
// observation on macOS 10.14.4 (tier 2), probes mac-probes/aqua-scroller-divider.m and -mixed.m: dividerColor
// is a clear color for both, and drawDividerInRect: fills a thick divider with an overridden red dividerColor
// but not a pane splitter. Test: tests/appkit-split-view-divider-drawing.m
- (NSColor *) dividerColor {
    NSColor *override = NS_EXTRA(NSSplitView, self)->_dividerColorOverride;

    if (override != nil)
        return override;
    if (NS_EXTRA(NSSplitView, self)->_dividerStyle == NSSplitViewDividerStyleThin)
        return [NSColor separatorColor];
    return [NSColor clearColor];
}

// QUIRK: -setDividerColor: is not in the public NSSplitView.h (dividerColor is read-only there). Xcode's
// DVTSplitView sends it to a stock NSSplitView, seen as an unrecognized selector. The name is from runtime
// observation and the semantics are inferred: it stores the color -dividerColor returns, and
// -drawDividerInRect: fills with it, except for NSSplitViewDividerStylePaneSplitter, which keeps ignoring the
// color as before. The SDK declares dividerColor as a read-only, overridable property (NSSplitView.h:55).
// Test: tests/appkit-split-view-set-divider-color.m
- (void) setDividerColor: (NSColor *) color {
    NSColor *old = NS_EXTRA(NSSplitView, self)->_dividerColorOverride;

    NS_EXTRA(NSSplitView, self)->_dividerColorOverride = [color copy];
    [old release];
    [self setNeedsDisplay: YES];
}

// The dimple is a disc 6 points across in the middle of the divider, its position rounded down in window
// coordinates.
// QUIRK: same evidence as -dividerColor. Test: tests/appkit-split-view-divider-drawing.m (test_quirk_dimple)
- (NSRect) _dimpleRectInDividerRect: (NSRect) rect {
    const CGFloat size = 6;
    NSRect dimple = NSMakeRect(NSMidX(rect) - size / 2, NSMidY(rect) - size / 2, size, size);
    NSRect base = [self convertRect: dimple toView: nil];

    base.origin.x = floor(base.origin.x + 0.001);
    base.origin.y = floor(base.origin.y + 0.001);
    base.size = NSMakeSize(size, size);
    return [self convertRect: base fromView: nil];
}

- (void) drawDividerInRect: (NSRect) rect {
    NSSplitViewDividerStyle style = NS_EXTRA(NSSplitView, self)->_dividerStyle;

    if (style == NSSplitViewDividerStylePaneSplitter) {
        [[self graphicsStyle] drawSplitViewPaneSplitterInRect: rect
                                                     vertical: [self isVertical]
                                                      flipped: [self isFlipped]];
    } else {
        [[self dividerColor] setFill];
        NSRectFillUsingOperation(rect, NSCompositingOperationSourceOver);
        // A thin divider is a line, without the dimple.
        if (style == NSSplitViewDividerStyleThin)
            return;
    }

    [[self graphicsStyle] drawSplitViewDimpleInRect: [self _dimpleRectInDividerRect: rect]
                                            flipped: [self isFlipped]];
}

#pragma mark Arranged subviews

// All the subviews are arranged unless -setArrangesAllSubviews: was given NO;
// then only the views added through -addArrangedSubview: and
// -insertArrangedSubview:atIndex: (and those that were arranged when the
// flag was cleared) are laid out.
- (NSArray *) _arrangedList {
    if (NS_EXTRA(NSSplitView, self)->_arrangesOnlyExplicit) {
        NSMutableArray *list = NS_EXTRA(NSSplitView, self)->_explicitArranged;
        NSUInteger i = [list count];

        while (i-- > 0)
            if ([[list objectAtIndex: i] superview] != self)
                [list removeObjectAtIndex: i];
        return list;
    }
    return _subviews;
}

- (NSArray *) arrangedSubviews {
    return [NSArray arrayWithArray: [self _arrangedList]];
}

- (BOOL) arrangesAllSubviews {
    return !NS_EXTRA(NSSplitView, self)->_arrangesOnlyExplicit;
}

- (void) setArrangesAllSubviews: (BOOL) flag {
    if (flag == [self arrangesAllSubviews])
        return;
    if (flag) {
        NS_EXTRA(NSSplitView, self)->_arrangesOnlyExplicit = NO;
        [NS_EXTRA(NSSplitView, self)->_explicitArranged release];
        NS_EXTRA(NSSplitView, self)->_explicitArranged = nil;
    } else {
        NS_EXTRA(NSSplitView, self)->_explicitArranged = [[NSMutableArray alloc] initWithArray: _subviews];
        NS_EXTRA(NSSplitView, self)->_arrangesOnlyExplicit = YES;
    }
}

- (void) insertArrangedSubview: (NSView *) view atIndex: (NSInteger) index {
    NSMutableArray *explicit = NS_EXTRA(NSSplitView, self)->_explicitArranged;
    NSArray *arranged = [self _arrangedList];

    if (index < 0 || (NSUInteger) index > [arranged count])
        [NSException raise: NSRangeException
                    format: @"Index %ld beyond the %lu arranged subviews",
                            (long) index, (unsigned long) [arranged count]];

    // The view goes in front of the subview currently at that index
    NSView *before = (NSUInteger) index < [arranged count] ? [arranged objectAtIndex: index] : nil;

    [self _recordPreferredLengthOfSubview: view];
    if (explicit != nil)
        [explicit removeObjectIdenticalTo: view];
    if (before != nil)
        [super addSubview: view positioned: NSWindowBelow relativeTo: before];
    else
        [super addSubview: view];
    if (explicit != nil)
        [explicit insertObject: view atIndex: MIN((NSUInteger) index, [explicit count])];
    [self setNeedsUpdateConstraints: YES];
    [self adjustSubviews];
}

- (void) addArrangedSubview: (NSView *) view {
    [self insertArrangedSubview: view atIndex: [[self _arrangedList] count]];
}

// Removes the view from the arrangement. With all subviews arranged that
// takes it out of the split view; otherwise it stays a (now unmanaged) subview.
- (void) removeArrangedSubview: (NSView *) view {
    if (![self arrangesAllSubviews]) {
        [NS_EXTRA(NSSplitView, self)->_explicitArranged removeObjectIdenticalTo: view];
        [self setNeedsUpdateConstraints: YES];
        [self adjustSubviews];
    } else if ([view superview] == self) {
        [view removeFromSuperview];
        [self setNeedsUpdateConstraints: YES];
        [self adjustSubviews];
    }
}

// An index outside the arranged subviews reads as the default priority and
// is ignored when setting.
- (NSLayoutPriority) holdingPriorityForSubviewAtIndex: (NSInteger) index {
    NSArray *arranged = [self _arrangedList];

    if (index < 0 || (NSUInteger) index >= [arranged count])
        return NSLayoutPriorityDefaultLow;
    return [self _holdingPriorityOfSubview: [arranged objectAtIndex: index]];
}

- (void) _setHoldingPriority: (NSLayoutPriority) priority
                  forSubview: (NSView *) subview
            recordingLengths: (BOOL) recordLengths
{
    if (subview == nil)
        return;
    objc_setAssociatedObject(subview, &holdingPriorityKey,
                             [NSNumber numberWithFloat: priority],
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (recordLengths)
        [self _recordPreferredLengths];
    [self setNeedsUpdateConstraints: YES];
}

- (void) setHoldingPriority: (NSLayoutPriority) priority forSubviewAtIndex: (NSInteger) index {
    // macOS 26.1 (Mac probe X41): modifying holding priorities directly on a split view
    // managed by an NSSplitViewController raises NSInternalInconsistencyException.
    id delegate = [self delegate];
    if ([delegate respondsToSelector: @selector(_managesSplitView:)] &&
        [(id) delegate _managesSplitView: self]) {
        [NSException raise: NSInternalInconsistencyException
                    format: @"This split view belongs to an NSSplitViewController: set holdingPriority on its split view items"];
    }
    NSArray *arranged = [self _arrangedList];

    if (index < 0 || (NSUInteger) index >= [arranged count])
        return;
    [self _setHoldingPriority: priority
                   forSubview: [arranged objectAtIndex: index]
             recordingLengths: YES];
}

// Adding a subview leaves the frames alone; adjustSubviews (or a resize of the
// split view) lays the subviews out, as on macOS 10.14.4 and 26.7.3.
- (void) addSubview: (NSView *) view {
    [self _recordPreferredLengthOfSubview: view];
    [super addSubview: view];
    [self setNeedsUpdateConstraints: YES];
}

- (void) addSubview: (NSView *) view
         positioned: (NSWindowOrderingMode) place
         relativeTo: (NSView *) otherView
{
    [self _recordPreferredLengthOfSubview: view];
    [super addSubview: view positioned: place relativeTo: otherView];
    [self setNeedsUpdateConstraints: YES];
}

static const char arrangedConstraintsKey;

static const char forcedTranslatesKey;

static BOOL constraintNames(NSLayoutConstraint *constraint, NSView *view) {
    id items[4];
    NSUInteger count = [constraint _getItems: items];

    for (NSUInteger i = 0; i < count; i++)
        if (items[i] == view)
            return YES;
    return NO;
}

- (NSArray *) _arrangementConstraints {
    return objc_getAssociatedObject(self, &arrangedConstraintsKey);
}

// A split view takes part in Auto Layout as a sized item when it translates its autoresizing mask (the constraints
// that come from its frame), is the content view of its window, or appears in a constraint of its own or of any
// ancestor. The constraints the split view created for its subviews are removed before this is asked.
- (BOOL) _isSizedByConstraints {
    if ([self translatesAutoresizingMaskIntoConstraints] || [[self window] contentView] == self)
        return YES;
    for (NSView *view = self; view != nil; view = [view superview])
        for (NSLayoutConstraint *constraint in [view constraints])
            if (constraintNames(constraint, self))
                return YES;
    return NO;
}

// Adding or removing a constraint that names the split view can change the answer above after the split view
// updated its constraints (a container adds its constraints in its own -updateConstraints, which runs after its
// subviews').
- (void) _constraintNamingDidChange {
    [self setNeedsUpdateConstraints: YES];
}

// When every visible arranged subview is laid out by constraints, the split view
// provides the constraints that arrange them: the subviews follow one another
// along the split axis separated by the divider thickness, fill the split view
// across it, and keep their current length at their holding priority. The
// subviews with the lowest holding priority are tied to each other in proportion
// to their current lengths and take up what the others do not hold. The tie stays
// below the priority at which a window resists resizing: it shares out the room
// the split view has, and must not make the window grow or shrink to the lengths
// the panes had when they were added.
static NSLayoutConstraint *splitViewLengthConstraint(NSView *subview, NSLayoutAttribute length,
                                                     CGFloat constant, NSLayoutPriority priority,
                                                     NSString *identifier) {
    CGFloat clamped = (isfinite(constant) && constant > 0) ? constant : 0;
    NSLayoutConstraint *constraint = [NSLayoutConstraint constraintWithItem: subview
                                                                  attribute: length
                                                                  relatedBy: NSLayoutRelationEqual
                                                                     toItem: nil
                                                                  attribute: NSLayoutAttributeNotAnAttribute
                                                                 multiplier: 1
                                                                   constant: clamped];
    [constraint setPriority: priority];
    if (identifier != nil)
        [constraint setIdentifier: identifier];
    return constraint;
}

static NSLayoutPriority splitViewValidPriority(NSLayoutPriority priority) {
    if (!isfinite(priority) || priority <= 0)
        return 0;
    if (priority > NSLayoutPriorityRequired)
        return NSLayoutPriorityRequired;
    return priority;
}

// Whether a constraint of the subview's own holds it: one it keeps for itself and its subviews, or one that an ancestor
// keeps and that names it. The constraints this split view created for it are removed before this is asked.
- (BOOL) _subviewHasConstraints: (NSView *) subview {
    if ([[subview constraints] count] > 0)
        return YES;
    for (NSView *view = [subview superview]; view != nil; view = [view superview])
        for (NSLayoutConstraint *constraint in [view constraints])
            if (constraintNames(constraint, subview))
                return YES;
    return NO;
}

- (void) _didChangeHiddenStateOfSubview: (NSView *) subview {
    if ([[self _arrangedList] indexOfObjectIdenticalTo: subview] == NSNotFound)
        return;
    if (objc_getAssociatedObject(self, &arrangedConstraintsKey) != nil ||
        ![self translatesAutoresizingMaskIntoConstraints] ||
        ![subview translatesAutoresizingMaskIntoConstraints] ||
        [self _subviewHasConstraints: subview]) {
        [self setNeedsUpdateConstraints: YES];
        // A nested split view collapsing/expanding a pane changes its required width; let ancestor
        // split views re-evaluate auto-collapse/restore on the next layout pass.
        for (NSView *anc = [self superview]; anc != nil; anc = [anc superview]) {
            if ([anc isKindOfClass: [NSSplitView class]] &&
                objc_getAssociatedObject(anc, &arrangedConstraintsKey) != nil) {
                [anc setNeedsUpdateConstraints: YES];
                [anc setNeedsLayout: YES];
            }
        }
    }
}

- (void) updateConstraints {
    NSArray *old = objc_getAssociatedObject(self, &arrangedConstraintsKey);

    if (old != nil) {
        [self removeConstraints: old];
        objc_setAssociatedObject(self, &arrangedConstraintsKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }

    NSMutableArray *visible = [NSMutableArray array];
    NSView *subview;
    BOOL allConstrained = YES;

    // The split view switches its arranged subviews to constraint-based layout when it takes part in Auto Layout
    // as a sized item (see -_isSizedByConstraints) or when one of them takes part in it (it opted out of the autoresizing
    // mask, or carries constraints of its own). A split view that opted out of the autoresizing mask, that no constraint
    // names and whose subviews are plain is sized by the frame its owner gives it: it arranges its subviews by frame inside
    // that frame, because pinning them to its edges would make the subviews' own minimum sizes the split view's size.
    // QUIRK: tier 2 (black-box observation on macOS 26.1 by the contributor, and on macOS 26.7.3 with the plain pane cases
    // of the test below): a split view that translates its mask or does not, with a plain pane (mask translated, no
    // constraints on it), creates no constraints and both frames are kept, also after the app sets the split view's frame
    // again and after the window grows (0 constraints on the split view and the pane, S and P (0,0,1188,1124) at first, set
    // and grow). A pane that is itself TAMIC NO with >= 200 constraints is pinned, whatever the split view's mask: with the
    // mask translated both frames stay, without it the unnamed split view ends 200 wide and 1124 tall because macOS also
    // adds NSSplitView.PreferredSize.0 and NSSplitView.FallbackSize.0 (== 1124, priority 250) on the split axis. A pane
    // that translates its mask but carries constraints of its own in a split view that no constraint names is pinned as
    // well (macOS 26.7.3: the split view ends 200 x 200 in the three ways a host can size it,
    // appkit-split-view-no-translate-keeps-size.m, modes set-once, host-layout and host-setFrameSize).
    // Test: tests/appkit-split-view-no-translate-keeps-size.m, tests/appkit-splitview-pinned-constraints.m
    BOOL constraintBased = ![self translatesAutoresizingMaskIntoConstraints];
    BOOL subviewTakesPart = NO;

    for (subview in [self _arrangedList]) {
        if ([self isSubviewCollapsed: subview])
            continue;
        [visible addObject: subview];
        BOOL hasConstraints = [self _subviewHasConstraints: subview];
        BOOL forced = objc_getAssociatedObject(subview, &forcedTranslatesKey) != nil;
        // QUIRK: a pane that opted out of the autoresizing mask but has no constraint of its own is not arranged by
        // constraints: it is laid out by frame like a plain pane, and the split view turns its autoresizing mask back
        // on. Evidence: black-box observation on macOS 26.7.3 and 10.14.4 (tier 2), probes
        // mac-probes/r1209b-host6/h6b-sv2.m and h6b-sv3.m: after a layout pass such a pane reads
        // translatesAutoresizingMaskIntoConstraints == YES, the split view has no constraints and the panes keep their
        // frames (a split view that no constraint names). Test: tests/appkit-splitview-plain-pane.m
        if (![subview translatesAutoresizingMaskIntoConstraints] && !forced && !hasConstraints)
            [subview setTranslatesAutoresizingMaskIntoConstraints: YES];
        if ((![subview translatesAutoresizingMaskIntoConstraints] && !forced) || hasConstraints)
            subviewTakesPart = YES;
        if (![subview translatesAutoresizingMaskIntoConstraints] || hasConstraints)
            constraintBased = YES;
    }
    if (!subviewTakesPart && ![self _isSizedByConstraints])
        constraintBased = NO;
    if (constraintBased) {
        for (subview in visible) {
            if ([subview translatesAutoresizingMaskIntoConstraints])
                objc_setAssociatedObject(subview, &forcedTranslatesKey, [NSNumber numberWithBool: YES], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [subview setTranslatesAutoresizingMaskIntoConstraints: NO];
        }
    } else {
        // Subviews this split view switched earlier go back to the frame they are laid out by.
        for (subview in [self _arrangedList])
            if (objc_getAssociatedObject(subview, &forcedTranslatesKey) != nil) {
                objc_setAssociatedObject(subview, &forcedTranslatesKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                [subview setTranslatesAutoresizingMaskIntoConstraints: YES];
            }
        allConstrained = NO;
    }

    NSUInteger i, count = [visible count];

    if (count > 0 && allConstrained) {
        NSMutableArray *created = [NSMutableArray array];
        BOOL vertical = [self isVertical];
        NSLayoutAttribute startEdge = vertical ? NSLayoutAttributeLeft : NSLayoutAttributeTop;
        NSLayoutAttribute endEdge = vertical ? NSLayoutAttributeRight : NSLayoutAttributeBottom;
        NSLayoutAttribute crossStart = vertical ? NSLayoutAttributeTop : NSLayoutAttributeLeft;
        NSLayoutAttribute crossEnd = vertical ? NSLayoutAttributeBottom : NSLayoutAttributeRight;
        NSLayoutAttribute length = vertical ? NSLayoutAttributeWidth : NSLayoutAttributeHeight;
        CGFloat thickness = [self dividerThickness];
        NSLayoutPriority lowest = NSLayoutPriorityRequired;
        NSLayoutPriority tiePriority = NSLayoutPriorityWindowSizeStayPut - 100;
        NSView *tieAnchor = nil;
        CGFloat tieAnchorLength = 0;
        // Room at an edge for a thin last divider that the delegate keeps although no pane is left there
        CGFloat startGap = 0, endGap = 0;
        NSArray *arranged = [self _arrangedList];
        NSInteger last = (NSInteger) [arranged count] - 2;
        if (last >= 0 && [self dividerStyle] == NSSplitViewDividerStyleThin &&
            [[self delegate] respondsToSelector: @selector(splitView:shouldHideDividerAtIndex:)] &&
            ![self _isDividerHiddenAtIndex: last]) {
            if ([self isSubviewCollapsed: [arranged lastObject]])
                endGap = thickness;
            else if (count == 1 && [visible objectAtIndex: 0] == [arranged lastObject])
                startGap = thickness;
        }

        // A single pane keeps its holding priority on these constraints, also above the priority of the window size
        // (macOS 10.14.4 and 26.7.3); with several panes they stay below the proportional sharing.
        NSLayoutPriority maxPreferred = count > 1 ? tiePriority - 1 : NSLayoutPriorityRequired - 1;

        for (subview in visible) {
            NSLayoutPriority priority = splitViewValidPriority([self _holdingPriorityOfSubview: subview]);

            if (priority < lowest)
                lowest = priority;
        }

        for (i = 0; i < count; ++i) {
            subview = [visible objectAtIndex: i];
            CGFloat subviewLength = [self _preferredLengthOfSubview: subview];
            CGFloat clampedLength = (isfinite(subviewLength) && subviewLength > 0) ? subviewLength : 0;
            NSLayoutPriority priority = splitViewValidPriority([self _holdingPriorityOfSubview: subview]);

            [created addObject: [NSLayoutConstraint constraintWithItem: subview attribute: startEdge relatedBy: NSLayoutRelationEqual
                                                                toItem: i == 0 ? (id) self : [visible objectAtIndex: i - 1]
                                                             attribute: i == 0 ? startEdge : endEdge
                                                            multiplier: 1 constant: i == 0 ? startGap : thickness]];
            [created addObject: [NSLayoutConstraint constraintWithItem: subview attribute: crossStart relatedBy: NSLayoutRelationEqual
                                                                toItem: self attribute: crossStart multiplier: 1 constant: 0]];
            [created addObject: [NSLayoutConstraint constraintWithItem: subview attribute: crossEnd relatedBy: NSLayoutRelationEqual
                                                                toItem: self attribute: crossEnd multiplier: 1 constant: 0]];
            if (i == count - 1)
                [created addObject: [NSLayoutConstraint constraintWithItem: subview attribute: endEdge relatedBy: NSLayoutRelationEqual
                                                                    toItem: self attribute: endEdge multiplier: 1 constant: -endGap]];

            if (priority > lowest) {
                [created addObject: splitViewLengthConstraint(subview, length, clampedLength, priority, nil)];
            } else {
                if (priority > 0) {
                    NSLayoutPriority prefPriority = MIN(priority, maxPreferred);
                    NSString *prefID = [NSString stringWithFormat: @"NSSplitView.PreferredSize.%lu", (unsigned long) i];
                    NSString *fallbackID = [NSString stringWithFormat: @"NSSplitView.FallbackSize.%lu", (unsigned long) i];
                    [created addObject: splitViewLengthConstraint(subview, length, clampedLength, prefPriority, prefID)];
                    [created addObject: splitViewLengthConstraint(subview, length, clampedLength, prefPriority, fallbackID)];
                }

                if (tieAnchor == nil) {
                    tieAnchor = subview;
                    tieAnchorLength = clampedLength;
                } else {
                    // equal shares when either has no length yet
                    CGFloat ratio = tieAnchorLength > 0 && clampedLength > 0 ? clampedLength / tieAnchorLength : 1;
                    NSLayoutConstraint *tie = [NSLayoutConstraint constraintWithItem: subview attribute: length relatedBy: NSLayoutRelationEqual
                                                                              toItem: tieAnchor attribute: length
                                                                          multiplier: ratio constant: 0];
                    [tie setPriority: tiePriority];
                    [created addObject: tie];
                }
            }
        }
        id delegate = objc_loadWeak(&NS_EXTRA(NSSplitView, self)->_delegate);
        if ([delegate respondsToSelector: @selector(_splitView:addItemLimitConstraintsTo:forVisibleSubviews:lengthAttribute:)])
            [delegate _splitView: self addItemLimitConstraintsTo: created forVisibleSubviews: visible lengthAttribute: length];
        [self addConstraints: created];
        objc_setAssociatedObject(self, &arrangedConstraintsKey, created, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    [super updateConstraints];
}

// A split view that arranges its subviews by frame fits them to its size in a layout pass, in proportion to
// the lengths they have (macOS 10.14.4 and 26.7.3: panes added with other sizes fill the split view at the first pass,
// and panes whose frames the application changed are fitted again at the next one). One that arranges them by
// constraints leaves that to the solver.
//
// QUIRK: it fits only when the arrangement changed since the split view last arranged the panes itself (a pane frame
// changed from outside, or the split view resized or its divider changed thickness); a pass over an unchanged arrangement neither calls adjustSubviews nor
// posts the resize notifications, even when the panes do not fill the split view. Not documented. Evidence: black-box
// probe x35-split-layout-adjust.m on macOS 26.1 (tier 2): 5 passes over fitting panes call adjustSubviews 0 times, 5
// passes after the application set a pane width call it once each, and zero-width panes stay unfitted. The probe never
// resized the split view or changed the divider; those two are by analogy (a resize records in
// -resizeSubviewsWithOldSize:), not observed. A subclass whose
// adjustSubviews rearranges the panes (Xcode's DVTSplitView) would otherwise be called again by every pass.
// Tests: tests/appkit-splitview-plain-pane.m, tests/appkit-splitview-layout-adjusts-only-when-changed.m
- (void) layout {
    [super layout];
    if (objc_getAssociatedObject(self, &arrangedConstraintsKey) != nil) {
        id delegate = objc_loadWeak(&NS_EXTRA(NSSplitView, self)->_delegate);
        if ([delegate respondsToSelector: @selector(_splitViewDidLayoutWithConstraints:)])
            [delegate _splitViewDidLayoutWithConstraints: self];
        return;
    }
    if ([[self _currentArrangement] isEqualToString: NS_EXTRA(NSSplitView, self)->_arrangement])
        return;
    [self adjustSubviews];
    // An adjustSubviews override may arrange the panes itself, after or instead of super
    [self _recordArrangement];
}

- (void) resizeSubviewsWithOldSize: (NSSize) oldSize {
    id const delegate = objc_loadWeak(&NS_EXTRA(NSSplitView, self)->_delegate);
    NSSize size = [self bounds].size;
    NSPoint origin = [self bounds].origin;
    int i, count = [[self _arrangedList] count];

    if (size.width < 1)
        size.width = 1;
    if (size.height < 1)
        size.height = 1;
    if (oldSize.width < 1)
        oldSize.width = 1;
    if (oldSize.height < 1)
        oldSize.height = 1;

    if ([delegate respondsToSelector: @selector(splitView:
                                               resizeSubviewsWithOldSize:)]) {
        [delegate splitView: self resizeSubviewsWithOldSize: oldSize];
    } else {

        // Apple docs say just call adjustSubviews
        [self adjustSubviews];
    }
    // The delegate arranged the panes itself; -layout must not undo that
    [self _recordArrangement];
}

- (NSRect) dividerRectAtIndex: (unsigned) index {
    // The divider of a collapsed subview is not at the edge of the frame it kept
    NSView *subview = [[self _arrangedList] objectAtIndex: index];
    NSRect rect = [self isSubviewCollapsed: subview] ? [self bounds] : [subview frame];
    CGFloat edge = [self _leadingEdgeOfDividerAtIndex: index];

    if ([self isVertical]) {
        rect.origin.x = edge;
        rect.size.width = [self dividerThickness];
    } else {
        rect.origin.y = edge;
        rect.size.height = [self dividerThickness];
    }

    return rect;
}

- (void) drawRect: (NSRect) rect {
    int i, count = [[self _arrangedList] count];

    for (i = 0; i < count - 1; i++) {
        if ([self dividerThickness] > 0)
            [self drawDividerInRect: [self dividerRectAtIndex: i]];
    }
}

// The rectangle in which a press grabs the divider: the divider as drawn, which a thin divider extends by two points
// on both sides across its length; the delegate may change that (splitView:effectiveRect:forDrawnRect:ofDividerAtIndex:).
// QUIRK: that the default grab zone of a thin divider is wider than the divider is not documented. Evidence:
// black-box observation on macOS 10.14.4 and 26.7.3 (tier 2): presses 2 points beside a one point thin divider
// drag it, in side by side and stacked split views, while thick and pane splitter dividers are grabbed on the
// divider only (probe of mouse presses at offsets from a divider).
// Test: tests/appkit-split-view-divider-grab.m (test_quirk_thin_divider_grab_zone)
- (NSRect) _effectiveRectOfDividerAtIndex: (NSUInteger) index {
    NSRect drawn = [self dividerRectAtIndex: index];
    NSRect effective = drawn;

    if (NS_EXTRA(NSSplitView, self)->_dividerStyle == NSSplitViewDividerStyleThin) {
        if ([self isVertical]) {
            effective.origin.x -= 2;
            effective.size.width += 4;
        } else {
            effective.origin.y -= 2;
            effective.size.height += 4;
        }
    }

    id delegate = objc_loadWeak(&NS_EXTRA(NSSplitView, self)->_delegate);

    if ([delegate respondsToSelector: @selector(splitView:effectiveRect:forDrawnRect:ofDividerAtIndex:)])
        effective = [delegate splitView: self effectiveRect: effective forDrawnRect: drawn ofDividerAtIndex: index];
    return effective;
}

- (NSUInteger) dividerIndexAtPoint: (NSPoint) point {
    int i, count = [[self _arrangedList] count];
    id delegate = objc_loadWeak(&NS_EXTRA(NSSplitView, self)->_delegate);
    BOOL hasAdditional = [delegate respondsToSelector: @selector(splitView:additionalEffectiveRectOfDividerAtIndex:)];

    for (i = 0; i < count - 1; i++) {
        if (NSMouseInRect(point, [self _effectiveRectOfDividerAtIndex: i], [self isFlipped]))
            return i;
        if (hasAdditional && NSMouseInRect(point, [delegate splitView: self additionalEffectiveRectOfDividerAtIndex: i],
                                           [self isFlipped]))
            return i;
    }

    return NSNotFound;
}

// The grab zone of a divider reaches over the edges of the subviews beside it, which would take the press
- (NSView *) hitTest: (NSPoint) point {
    NSView *superview = [self superview];

    if (superview != nil && ![self isHidden]) {
        NSPoint local = [self convertPoint: point fromView: superview];

        if (NSMouseInRect(local, [self bounds], [self isFlipped]) && [self dividerIndexAtPoint: local] != NSNotFound)
            return self;
    }
    return [super hitTest: point];
}

static CGFloat constrainTo(CGFloat value, CGFloat min, CGFloat max) {
    if (value < min)
        value = min;
    if (value > max)
        value = max;
    return value;
}

- (void) mouseDown: (NSEvent *) event {

    NSPoint firstPoint = [self convertPoint: [event locationInWindow]
                                   fromView: nil];
    NSUInteger divider = [self dividerIndexAtPoint: firstPoint];

    if (divider == NSNotFound) {
        return;
    }

    NSEventType eventType;

    do {
        NSAutoreleasePool *pool = [NSAutoreleasePool new];
        NSPoint point;

        event = [[self window] nextEventMatchingMask: NSLeftMouseUpMask |
                                                      NSLeftMouseDraggedMask];
        eventType = [event type];

        point = [self convertPoint: [event locationInWindow] fromView: nil];

        if ([self isVertical]) {
            [self setPosition: point.x ofDividerAtIndex: divider];
        } else {
            [self setPosition: point.y ofDividerAtIndex: divider];
        }

        [pool release];
    } while (eventType != NSLeftMouseUp);

    if ([self dividerThickness] > 0)
        [[self window] invalidateCursorRectsForView: self];
}

- (void) resetCursorRects {

    if ([self dividerThickness] <= 0)
        return;

    int i, count = [[self _arrangedList] count];
    NSCursor *cursor;

    if ([self isVertical])
        cursor = [NSCursor resizeLeftRightCursor];
    else
        cursor = [NSCursor resizeUpDownCursor];

    id delegate = objc_loadWeak(&NS_EXTRA(NSSplitView, self)->_delegate);

    for (i = 0; i < count - 1; i++) {
        NSRect rect = [self _effectiveRectOfDividerAtIndex: i];

        // A divider the delegate made undraggable (an empty rectangle) shows no resize cursor either
        if (!NSIsEmptyRect(rect)) {
            // FIX
            // The cursor is activated one pixel past NSMaxY(rect) if we don't do
            // this, not sure where the problem is.
            rect.origin.y -= 1.;

            [self addCursorRect: rect cursor: cursor];
        }
        if ([delegate respondsToSelector: @selector(splitView:additionalEffectiveRectOfDividerAtIndex:)]) {
            rect = [delegate splitView: self additionalEffectiveRectOfDividerAtIndex: i];
            if (!NSIsEmptyRect(rect))
                [self addCursorRect: rect cursor: cursor];
        }
    }
}

// Private: -positionOfDividerAtIndex: is in no public header or documentation, but exists on macOS (Mac OS X 10.14.4
// and 26.7.3) and applications call it on their split views, so a missing selector aborts them.
// QUIRK: the value is the leading edge of the divider after the subview at the index, along the split axis (its x
// for a vertical divider, its y otherwise), and -1 for an index that has no divider after it (negative, or the
// last subview or beyond). Evidence: black-box observation on Mac OS X 10.14.4 and macOS 26.7.3 (tier 2; probe
// cr1201c/probe1.m "split"; every subview visible). For the divider of a collapsed subview the value is where the
// layout puts that divider, which was not observed. Test: appkit-splitview-position-of-divider.
- (CGFloat) positionOfDividerAtIndex: (NSInteger) index {
    if (index < 0 || index >= (NSInteger) [[self _arrangedList] count] - 1)
        return -1;

    NSRect rect = [self dividerRectAtIndex: (unsigned) index];

    return [self isVertical] ? NSMinX(rect) : NSMinY(rect);
}

// QUIRK: a divider that does not exist has the possible positions -1, and setting its position does nothing: the delegate
// is not asked and no notification is posted. Not documented. Evidence: black-box observation on macOS 26.7.3 (tier 2).
// Test: tests/appkit-split-view-missing-divider.m
- (BOOL) _hasDividerAtIndex: (NSInteger) index {
    return index >= 0 && index < (NSInteger) [[self _arrangedList] count] - 1;
}

// The divider can move until the subview before it is empty (minimum) or the
// subview after it is, leaving only the divider (maximum), within the room the
// two have between them (a collapsed one has none); a delegate may narrow that.
- (CGFloat) minPossiblePositionOfDividerAtIndex: (NSInteger) index {
    id const delegate = objc_loadWeak(&NS_EXTRA(NSSplitView, self)->_delegate);
    if (![self _hasDividerAtIndex: index])
        return -1;

    CGFloat start, length0, length1;
    [self _getRoomStart: &start length0: &length0 length1: &length1 aroundDividerAtIndex: index];

    CGFloat min = start;

    // QUIRK: with the subview before the divider collapsed, the minimum is the start of the room, not what the delegate
    // constrains it to. Not documented. Evidence: black-box observation on Mac OS X 10.14.4 and macOS 26.7.3 (tier 2),
    // with a delegate that let the subview collapse. Test: tests/appkit-split-view-collapse-by-position.m
    if ([self isSubviewCollapsed: [[self _arrangedList] objectAtIndex: index]])
        return min;

    if ([delegate respondsToSelector: @selector
                   (splitView:constrainMinCoordinate:ofSubviewAt:)])
        min = [delegate splitView: self
                    constrainMinCoordinate: min
                               ofSubviewAt: index];
    return min;
}

- (CGFloat) maxPossiblePositionOfDividerAtIndex: (NSInteger) index {
    id const delegate = objc_loadWeak(&NS_EXTRA(NSSplitView, self)->_delegate);
    if (![self _hasDividerAtIndex: index])
        return -1;

    CGFloat start, length0, length1;
    [self _getRoomStart: &start length0: &length0 length1: &length1 aroundDividerAtIndex: index];

    CGFloat max = start + length0 + length1;

    if ([delegate respondsToSelector: @selector
                   (splitView:constrainMaxCoordinate:ofSubviewAt:)])
        max = [delegate splitView: self
                    constrainMaxCoordinate: max
                               ofSubviewAt: index];
    return max;
}

// Where the divider after the arranged subview at the index starts along the split axis, whether the subview
// is collapsed or not. A collapsed subview takes no room but keeps its divider (-_adjustSubviewLengths), so
// its divider starts where the subview would, one divider thickness past the divider before it; the frame of a
// collapsed subview still holds the place it had and says nothing about that.
- (CGFloat) _leadingEdgeOfDividerAtIndex: (NSUInteger) index {
    NSArray *arranged = [self _arrangedList];
    BOOL vertical = [self isVertical];
    CGFloat edge = vertical ? NSMinX([self bounds]) : NSMinY([self bounds]);

    for (NSUInteger i = 0; i <= index; i++) {
        NSView *subview = [arranged objectAtIndex: i];

        if (![self isSubviewCollapsed: subview])
            edge = vertical ? NSMaxX([subview frame]) : NSMaxY([subview frame]);
        else if (i > 0 && ![self _isDividerHiddenAtIndex: i - 1])
            edge += [self dividerThickness];
    }
    return edge;
}

// The room the divider after the arranged subview at the index moves in: it starts where the subview before the
// divider starts and holds the lengths of the two subviews beside the divider. A collapsed subview has no length,
// and the room of a collapsed leading subview starts at its divider.
- (void) _getRoomStart: (CGFloat *) start
                length0: (CGFloat *) length0
                length1: (CGFloat *) length1
     aroundDividerAtIndex: (NSInteger) index {
    NSArray *arranged = [self _arrangedList];
    NSView *subview0 = [arranged objectAtIndex: index], *subview1 = [arranged objectAtIndex: index + 1];
    BOOL vertical = [self isVertical];
    NSRect frame0 = [subview0 frame], frame1 = [subview1 frame];
    BOOL expanded0 = ![self isSubviewCollapsed: subview0];

    *length0 = expanded0 ? (vertical ? NSWidth(frame0) : NSHeight(frame0)) : 0;
    *length1 = [self isSubviewCollapsed: subview1] ? 0 : (vertical ? NSWidth(frame1) : NSHeight(frame1));
    *start = expanded0 ? (vertical ? NSMinX(frame0) : NSMinY(frame0)) : [self _leadingEdgeOfDividerAtIndex: index];
    // A hidden divider needs its room back from the pane beside it when the other one returns
    if ([self _isDividerHiddenAtIndex: index]) {
        CGFloat *visible = expanded0 ? length0 : length1;
        *visible = MAX(0, *visible - [self dividerThickness]);
    }
}

/** adjusts the subviews on either side of the divider while
 * honoring the constraints imposed by the delegate (if any)
 */
- (void) setPosition: (CGFloat) position ofDividerAtIndex: (NSInteger) index {
    [self _setPosition: position ofDividerAtIndex: index recordingLengths: YES];
}

- (void) _setPosition: (CGFloat) position
     ofDividerAtIndex: (int) index
     recordingLengths: (BOOL) recordLengths
{
    if (![self _hasDividerAtIndex: index])
        return;
    [self setNeedsUpdateConstraints: YES];

    NSView *subview0 = [[self _arrangedList] objectAtIndex: index];
    NSView *subview1 = [[self _arrangedList] objectAtIndex: index + 1];

    BOOL subview0Expanded = [self isSubviewCollapsed: subview0] == NO;
    BOOL subview1Expanded = [self isSubviewCollapsed: subview1] == NO;
    BOOL vertical = [self isVertical];

    // Both neighbours collapsed (hidden by the client) must not raise: clients hide neighbouring panes independently, for
    // example while they restore a saved layout.
    // QUIRK: the two subviews come back, with no length, whatever the position: two collapsed subviews have no room
    // between them. Not documented. Evidence: black-box observation on Mac OS X 10.14.4 (tier 2); macOS 26.7.3 also
    // shows both but keeps their old frames, and the older behaviour is followed.
    // Test: tests/appkit-splitview-set-position-collapsed-neighbours.m
    if (!subview0Expanded && !subview1Expanded) {
        NSRect frame0 = [subview0 frame], frame1 = [subview1 frame];

        [self _postNoteWillResize];

        if ([self isVertical]) {
            frame0.size.width = 0;
            frame1.size.width = 0;
        } else {
            frame0.size.height = 0;
            frame1.size.height = 0;
        }
        [subview0 setFrame: frame0];
        [subview1 setFrame: frame1];
        [subview0 setHidden: NO];
        [subview1 setHidden: NO];
        if (recordLengths) {
            [self _recordPreferredLengthOfSubview: subview0];
            [self _recordPreferredLengthOfSubview: subview1];
        }
        [self _adjustSubviewLengths];
        [self _recordArrangement];
        [self setNeedsDisplay: YES];
        [self _postNoteDidResize];
        return;
    }

    // A subview that comes back spans the split view across the split axis, as -_adjustSubviewLengths lays it out
    NSRect frame0 = subview0Expanded ? [subview0 frame] : [self bounds];
    NSRect frame1 = subview1Expanded ? [subview1 frame] : [self bounds];

    // The divider moves within the room of the two subviews. A collapsed subview takes no room and its frame still
    // holds the place it had and says nothing about where the divider is.
    CGFloat roomStart, length0, length1;

    [self _getRoomStart: &roomStart length0: &length0 length1: &length1 aroundDividerAtIndex: index];
    // Not where it is drawn: a hidden divider is one thickness past the length its pane gives to the move
    CGFloat lastPosition = roomStart + length0;

    // The divider can go from the start of the room to its end, where the trailing subview is empty
    CGFloat roomEnd = roomStart + length0 + length1;
    CGFloat minPosition = roomStart;
    CGFloat maxPosition = roomEnd;

    // Check in with the delegate and see if it wants to tweak the min and max

    if ([[self delegate] respondsToSelector: @selector
                   (splitView:constrainMinCoordinate:ofSubviewAt:)] ||
        [[self delegate] respondsToSelector: @selector
                   (splitView:constrainMaxCoordinate:ofSubviewAt:)]) {
        // Use the modern API
        if ([[self delegate] respondsToSelector: @selector
                       (splitView:constrainMinCoordinate:ofSubviewAt:)]) {
            minPosition = [[self delegate] splitView: self
                        constrainMinCoordinate: minPosition
                                   ofSubviewAt: index];
        }
        if ([[self delegate] respondsToSelector: @selector
                       (splitView:constrainMaxCoordinate:ofSubviewAt:)]) {
            maxPosition = [[self delegate] splitView: self
                        constrainMaxCoordinate: maxPosition
                                   ofSubviewAt: index];
        }
    } else if ([[self delegate] respondsToSelector: @selector
                          (splitView:
                                  constrainMinCoordinate:maxCoordinate
                                                        :ofSubviewAt:)]) {
        // Use the deprecated API

        [[self delegate] splitView: self
                constrainMinCoordinate: &minPosition
                         maxCoordinate: &maxPosition
                           ofSubviewAt: index];
    }

    // And if it wants to constrain the divider position
    BOOL delegateWantsTrackConstraining = [[self delegate]
            respondsToSelector: @selector(splitView:
                                        constrainSplitPosition:ofSubviewAt:)];

    if (delegateWantsTrackConstraining) {
        position = [[self delegate] splitView: self
                 constrainSplitPosition: position
                            ofSubviewAt: index];
    }

    // A subview the delegate lets collapse is collapsed while the divider is past the midpoint of the room the subview
    // needs (its minimum, the delegate's constraint on the divider, counted from the start or the end of the two
    // subviews' room), and shown otherwise.
    // QUIRK: a collapsed neighbour that the delegate does not let collapse (or with no delegate) comes back on any
    // position, and a leading subview the delegate lets collapse comes back with the divider exactly at the midpoint.
    // Not documented. Evidence: black-box observation on Mac OS X 10.14.4 and macOS 26.7.3 (tier 2). The trailing
    // subview is treated the same way at its midpoint (not observed). Tests: tests/appkit-split-view-collapse-by-position.m,
    // tests/appkit-split-view-set-position-collapsed-leading.m
    id delegate = objc_loadWeak(&NS_EXTRA(NSSplitView, self)->_delegate);
    BOOL hide0 = NO;
    BOOL hide1 = NO;

    if ([delegate respondsToSelector: @selector(splitView:canCollapseSubview:)]) {
        if ([delegate splitView: self canCollapseSubview: subview0])
            hide0 = position < (roomStart + minPosition) / 2;
        if ([delegate splitView: self canCollapseSubview: subview1])
            hide1 = position > (maxPosition + roomEnd) / 2;
        // Neither the room nor the divider is left for a split view with both neighbours collapsed
        if (hide0 && hide1) {
            hide0 = !subview0Expanded;
            hide1 = !subview1Expanded;
        }
    }

    // The two subviews share the room: a collapsed one gives all of it to the other, otherwise the divider goes to the
    // requested position, but not outside what it may reach (the delegate may narrow that).
    CGFloat room = length0 + length1;
    CGFloat newLength0;

    if (hide0)
        newLength0 = 0;
    else if (hide1)
        newLength0 = room;
    else
        newLength0 = MAX(0, MIN(room, length0 + floor(constrainTo(position, minPosition, maxPosition) - lastPosition)));

    CGFloat newLength1 = room - newLength0;
    BOOL stateChanged = hide0 == subview0Expanded || hide1 == subview1Expanded;

    // Frames of the subviews that stay visible: the leading one starts where the room does, the trailing one follows the
    // divider.
    NSRect resize0 = frame0;
    NSRect resize1 = frame1;

    if (vertical) {
        resize0.origin.x = roomStart;
        resize0.size.width = newLength0;
        resize1.origin.x = roomStart + newLength0 + [self dividerThickness];
        resize1.size.width = newLength1;
    } else {
        resize0.origin.y = roomStart;
        resize0.size.height = newLength0;
        resize1.origin.y = roomStart + newLength0 + [self dividerThickness];
        resize1.size.height = newLength1;
    }

    // QUIRK: setPosition:ofDividerAtIndex: never calls -adjustSubviews, even in a subclass that overrides it. A subclass
    // whose -adjustSubviews calls setPosition:ofDividerAtIndex: would recurse until the stack overflows if it did.
    // Every call posts one NSSplitViewWillResizeSubviewsNotification, after the delegate queries and before the frames
    // change, and one NSSplitViewDidResizeSubviewsNotification, both from inside the call: when a subview collapses or
    // comes back, when the divider moves, and when the position is the one it already has.
    // -mouseDown: therefore posts no pair of its own: each step of the drag is a setPosition call with its pair.
    // Not documented. Evidence: black-box observation on macOS 26.1 (tier 1, probe x13c); a synthesized drag also posted
    // one pair per step (unreliable, weak support).
    // Test: tests/appkit-split-view-set-position-no-adjust.m
    [self _postNoteWillResize];

    if (stateChanged) {
        // A subview that comes back has the length it was given; the internal layout then lays everything out, dividers
        // of collapsed subviews included. The preferred lengths are recorded first, so that holding-priority layout
        // uses the newly uncollapsed size.
        [subview0 setHidden: hide0];
        [subview1 setHidden: hide1];
        if (!hide0)
            [subview0 setFrame: resize0];
        if (!hide1)
            [subview1 setFrame: resize1];
        if (recordLengths)
            [self _recordPreferredLengths];
        [self _adjustSubviewLengths];
    } else {
        if (!hide0) {
            [subview0 setFrame: resize0];
            // Tell the view to redisplay otherwise there are drawing artifacts
            [subview0 setNeedsDisplay: YES];
        }
        if (!hide1) {
            [subview1 setFrame: resize1];
            [subview1 setNeedsDisplay: YES];
        }
        // The room -_getRoomStart: kept back for a divider that stays hidden goes to the panes again
        if ([self _isDividerHiddenAtIndex: index])
            [self _adjustSubviewLengths];
    }

    [self _recordArrangement];
    if (recordLengths)
        [self _recordPreferredLengths];
    [self setNeedsDisplay: YES];
    [self _autosaveSubviewLayoutIfNecessary];
    [self _postNoteDidResize];
}

@end
