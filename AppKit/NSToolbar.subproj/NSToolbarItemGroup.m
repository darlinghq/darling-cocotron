/* Copyright (c) 2009 Christopher J. W. Lloyd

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
#import <AppKit/NSToolbarItemGroup.h>
#import <AppKit/NSApplication.h>
#import <AppKit/NSImage.h>
#import <AppKit/NSSegmentedCell.h>
#import <Foundation/NSArray.h>
#import <Foundation/NSString.h>
#import <Foundation/NSUUID.h>

@interface NSToolbarItem (NSToolbarItemGroupSupport)
- (void) _contentViewDidChange;
@end

@implementation NSToolbarItemGroup

- initWithItemIdentifier: (NSString *) identifier {
    [super initWithItemIdentifier: identifier];
    _subitems = [[NSArray alloc] init];
    return self;
}

+ (NSToolbarItemGroup *) _groupWithItemIdentifier: (NSToolbarItemIdentifier) itemIdentifier
                                         subitems: (NSArray<NSToolbarItem *> *) subitems
                                    selectionMode: (NSToolbarItemGroupSelectionMode) selectionMode
                                           target: (id) target
                                           action: (SEL) action
{
    NSToolbarItemGroup *group = [[[NSToolbarItemGroup alloc] initWithItemIdentifier: itemIdentifier] autorelease];

    NS_EXTRA(NSToolbarItemGroup, group)->_hasSegmentedControl = YES;
    [group setSelectionMode: selectionMode];
    [group setSubitems: subitems];
    [group setTarget: target];
    [group setAction: action];
    return group;
}

// The documentation does not say how the subitems are identified, what happens when there are fewer labels than
// images or more, or where the target and action go.
// QUIRK: the subitems get unique identifiers of their own (UUID strings, not derived from the group's),
// a label is also the subitem's palette label, labels beyond the images are ignored and images beyond the
// labels have none, the target and action are those of the group (the subitems get none), and the group is
// always an NSToolbarItemGroup, also when the factory is sent to a subclass. Not documented. Evidence:
// black-box observation of the factory on macOS 26.7.3 (tier 2; the API is new in macOS 10.15, Mac OS X
// 10.14.4 has no factory; probe tig.m). Test: appkit-toolbaritemgroup-factory.
+ (instancetype) groupWithItemIdentifier: (NSToolbarItemIdentifier) itemIdentifier
                                  images: (NSArray<NSImage *> *) images
                           selectionMode: (NSToolbarItemGroupSelectionMode) selectionMode
                                  labels: (NSArray<NSString *> *) labels
                                  target: (id) target
                                  action: (SEL) action
{
    NSMutableArray *subitems = [NSMutableArray arrayWithCapacity: [images count]];
    NSUInteger index;

    for (index = 0; index < [images count]; index++) {
        NSString *identifier = [[NSUUID UUID] UUIDString];
        NSToolbarItem *subitem = [[[NSToolbarItem alloc] initWithItemIdentifier: identifier] autorelease];

        [subitem setImage: [images objectAtIndex: index]];
        if (index < [labels count]) {
            [subitem setLabel: [labels objectAtIndex: index]];
            [subitem setPaletteLabel: [labels objectAtIndex: index]];
        }
        [subitems addObject: subitem];
    }
    return [self _groupWithItemIdentifier: itemIdentifier
                                 subitems: subitems
                            selectionMode: selectionMode
                                   target: target
                                   action: action];
}

// Mirrors the images: factory quirks (UUID identifiers, paletteLabel, mismatched labels, plain group class);
// those edge cases are unmeasured on macOS for the titles: overload. Test: appkit-toolbaritemgroup-titles.
+ (instancetype) groupWithItemIdentifier: (NSToolbarItemIdentifier) itemIdentifier
                                  titles: (NSArray<NSString *> *) titles
                           selectionMode: (NSToolbarItemGroupSelectionMode) selectionMode
                                  labels: (NSArray<NSString *> *) labels
                                  target: (id) target
                                  action: (SEL) action
{
    NSMutableArray *subitems = [NSMutableArray arrayWithCapacity: [titles count]];
    NSUInteger index;

    for (index = 0; index < [titles count]; index++) {
        NSString *identifier = [[NSUUID UUID] UUIDString];
        NSToolbarItem *subitem = [[[NSToolbarItem alloc] initWithItemIdentifier: identifier] autorelease];

        [subitem setTitle: [titles objectAtIndex: index]];
        if (index < [labels count]) {
            [subitem setLabel: [labels objectAtIndex: index]];
            [subitem setPaletteLabel: [labels objectAtIndex: index]];
        }
        [subitems addObject: subitem];
    }
    return [self _groupWithItemIdentifier: itemIdentifier
                                 subitems: subitems
                            selectionMode: selectionMode
                                   target: target
                                   action: action];
}

- (NSToolbarItemGroupSelectionMode) selectionMode {
    return NS_EXTRA(NSToolbarItemGroup, self)->_selectionMode;
}

- (void) setSelectionMode: (NSToolbarItemGroupSelectionMode) mode {
    NS_EXTRA(NSToolbarItemGroup, self)->_selectionMode = mode;
    [NS_EXTRA(NSToolbarItemGroup, self)->_segments setTrackingMode: [self _trackingMode]];
    [self _showSelectedIndex];
}

// What the toolbar shows for the group: the view the application set, else the control the group made.
// Black-box observation on macOS 26.1 and 26.7.3 (tier 2, a factory group of two images): the -view is nil, also after
// -setSubitems: and -copy, and it does not respond to image, tag or isEnabled; so the control is the toolbar's own,
// never the group's -view. Test: appkit-toolbaritemgroup-segments.
- (NSView *) _contentView {
    NSView *view = [self view];

    return view != nil ? view : (NSView *) NS_EXTRA(NSToolbarItemGroup, self)->_segments;
}

// QUIRK: a factory group answers tag -1 whatever -setTag: was sent; its image and enabled state are its own, and
// -setEnabled: does not reach its subitems. Not documented. Evidence: black-box observation on macOS 26.1 and 26.7.3
// (tier 2): initial tag -1, enabled 1; after setEnabled:NO setTag:7 setImage: tag -1, enabled 0, image
// not nil, subitem 0 still enabled; enabled stays 0 after setSubitems:; a copy is enabled again with tag -1.
// Not observed: the same for a plain group or a plain item. Test: appkit-toolbaritemgroup-segments.
- (NSInteger) tag {
    return NS_EXTRA(NSToolbarItemGroup, self)->_hasSegmentedControl ? -1 : [super tag];
}

- (void) setEnabled: (BOOL) enabled {
    [super setEnabled: enabled];
    [NS_EXTRA(NSToolbarItemGroup, self)->_segments setEnabled: enabled];
}

// How the segments track the mouse: select-one, select-any and momentary, as the selection mode names them
// (NSToolbarItemGroupSelectionMode documentation).
- (NSSegmentSwitchTracking) _trackingMode {
    switch (NS_EXTRA(NSToolbarItemGroup, self)->_selectionMode) {
    case NSToolbarItemGroupSelectionModeSelectAny:
        return NSSegmentSwitchTrackingSelectAny;
    case NSToolbarItemGroupSelectionModeMomentary:
        return NSSegmentSwitchTrackingMomentary;
    case NSToolbarItemGroupSelectionModeSelectOne:
    default:
        return NSSegmentSwitchTrackingSelectOne;
    }
}

// A group made by a factory is shown as a segmented control with a segment for each subitem, as the
// NSToolbarItemGroup documentation describes a group of subitems; with no subitems it has none. The segment shows the
// subitem's image, else its title when non-empty, else its label, and is disabled with the subitem. The control is dimmed with
// the group (not with the subitems). It sends -_segmentClicked: to the group, which sends the group's action.
- (void) _rebuildSegments {
    NSUInteger count = [_subitems count];
    NSSegmentedControl *control = nil;
    NSSegmentedControl *old = NS_EXTRA(NSToolbarItemGroup, self)->_segments;

    if (!NS_EXTRA(NSToolbarItemGroup, self)->_hasSegmentedControl)
        return;
    if (count > 0) {
        control = [[NSSegmentedControl alloc] initWithFrame: NSMakeRect(0, 0, 40 * count, 24)];
        [control setSegmentCount: count];
        [control setTrackingMode: [self _trackingMode]];
        for (NSUInteger index = 0; index < count; index++) {
            NSToolbarItem *subitem = [_subitems objectAtIndex: index];

            if ([subitem image] != nil)
                [control setImage: [subitem image] forSegment: index];
            else if ([[subitem title] length] > 0)
                [control setLabel: [subitem title] forSegment: index];
            else
                [control setLabel: [subitem label] forSegment: index];
            [control setEnabled: [subitem isEnabled] forSegment: index];
        }
        [control setTarget: self];
        [control setAction: @selector(_segmentClicked:)];
        [control setEnabled: NS_EXTRA(NSToolbarItem, self)->_isEnabled];
    }
    NS_EXTRA(NSToolbarItemGroup, self)->_segments = control;
    [old setTarget: nil];
    [old release];
    [self _contentViewDidChange];
    [self _showSelectedIndex];
}

- (void) _showSelectedIndex {
    NSSegmentedControl *control = NS_EXTRA(NSToolbarItemGroup, self)->_segments;
    NSInteger index = [self selectedIndex];

    if (NS_EXTRA(NSToolbarItemGroup, self)->_selectionMode == NSToolbarItemGroupSelectionModeSelectOne)
        [control setSelectedSegment: index < (NSInteger) [control segmentCount] ? index : -1];
}

- (void) _segmentClicked: (NSSegmentedControl *) control {
    NSInteger index = [control selectedSegment];

    if (index >= 0)
        NS_EXTRA(NSToolbarItemGroup, self)->_selectedIndexPlusOne = index + 1;
    [NSApp sendAction: [self action] to: [self target] from: self];
}

// The documentation gives no default; macOS 26.7.3 starts at automatic, the first case (probe tig.m). The value is
// only stored: a factory-made group is always shown as a segmented control.
- (NSToolbarItemGroupControlRepresentation) controlRepresentation {
    return NS_EXTRA(NSToolbarItemGroup, self)->_controlRepresentation;
}

- (void) setControlRepresentation: (NSToolbarItemGroupControlRepresentation) representation {
    NS_EXTRA(NSToolbarItemGroup, self)->_controlRepresentation = representation;
}

// QUIRK: the default is -1 (nothing selected), as the header says. The setter leaves the value alone for a negative
// index and raises NSRangeException for an index past the subitems, but only for a group made by one of the
// factories (the ones that make the control); on a group made with -initWithItemIdentifier: it does nothing, also
// when subitems were set, and the value stays -1. Not documented beyond "-1 if nothing is selected". Evidence:
// black-box observation on macOS 26.7.3 (tier 2; probes cr1201c/probe2.m and probe3.m). Mac OS X 10.14.4 has no
// NSToolbarItemGroup selectedIndex. Test: appkit-toolbaritemgroup-selected-index.
- (NSInteger) selectedIndex {
    return NS_EXTRA(NSToolbarItemGroup, self)->_selectedIndexPlusOne - 1;
}

- (void) setSelectedIndex: (NSInteger) index {
    if (!NS_EXTRA(NSToolbarItemGroup, self)->_hasSegmentedControl || index < 0)
        return;
    if (index >= (NSInteger) [_subitems count])
        [NSException raise: NSRangeException
                    format: @"*** -[NSToolbarItemGroup setSelectedIndex:]: index %ld beyond bounds [0 .. %ld]",
                            (long) index, (long) [_subitems count] - 1];
    NS_EXTRA(NSToolbarItemGroup, self)->_selectedIndexPlusOne = index + 1;
    [self _showSelectedIndex];
}

// NSToolbarItem copies with NSCopyObject, which shares _subitems without retaining it and does not copy
// side storage.
// QUIRK: the copy has copies of the subitems, and neither the selection mode nor the control representation of
// the original: they have their defaults. Not documented. Evidence: black-box observation of -copy on
// macOS 26.7.3 (tier 2; probe tig.m). Test: appkit-toolbaritemgroup-factory, -control-representation.
- (id) copyWithZone: (NSZone *) zone {
    NSToolbarItemGroup *copy = [super copyWithZone: zone];

    copy->_subitems = [[NSArray alloc] initWithArray: _subitems copyItems: YES];
    NS_EXTRA_COPY(NSToolbarItemGroup, copy, self);
    NS_EXTRA(NSToolbarItemGroup, copy)->_selectionMode = NSToolbarItemGroupSelectionModeSelectOne;
    NS_EXTRA(NSToolbarItemGroup, copy)->_controlRepresentation = NSToolbarItemGroupControlRepresentationAutomatic;
    NS_EXTRA(NSToolbarItemGroup, copy)->_selectedIndexPlusOne = 0;
    // the copy has a control of its own, not the original's
    NS_EXTRA(NSToolbarItemGroup, copy)->_segments = nil;
    if (NS_EXTRA(NSToolbarItemGroup, self)->_hasSegmentedControl)
        NS_EXTRA(NSToolbarItem, copy)->_isEnabled = YES;
    [copy _rebuildSegments];
    return copy;
}

- (void) dealloc {
    [NS_EXTRA(NSToolbarItemGroup, self)->_segments setTarget: nil];
    [NS_EXTRA(NSToolbarItemGroup, self)->_segments release];
    NS_EXTRA(NSToolbarItemGroup, self)->_segments = nil;
    [_subitems release];
    [super dealloc];
}

- (NSArray *) subitems {
    return _subitems;
}

- (void) setSubitems: (NSArray *) subitems {
    subitems = [subitems retain];
    [_subitems release];
    _subitems = subitems;
    [self _rebuildSegments];
}

// An index that is not one of the subitems raises NSRangeException.
- (BOOL) isSelectedAtIndex: (NSInteger) index {
    [_subitems objectAtIndex: index];
    if ([self selectionMode] == NSToolbarItemGroupSelectionModeSelectOne)
        return index == [self selectedIndex];
    if ([self selectionMode] == NSToolbarItemGroupSelectionModeSelectAny)
        return [NS_EXTRA(NSToolbarItemGroup, self)->_segments isSelectedForSegment: index];
    return NO;
}

// QUIRK: with one selected subitem, NO does not take the selection away, and
// with any number of them the selected index stays the one that was selected
// last. Not documented. Evidence: black-box observation on macOS 26.7.3 and
// 27.3 (tier 2).
// Test: tests/appkit-panel-and-print-settings.m (test_quirk_toolbar_group_selection)
- (void) setSelected: (BOOL) selected atIndex: (NSInteger) index {
    [_subitems objectAtIndex: index];
    if ([self selectionMode] == NSToolbarItemGroupSelectionModeSelectOne) {
        if (selected)
            [self setSelectedIndex: index];
    } else if ([self selectionMode] == NSToolbarItemGroupSelectionModeSelectAny) {
        [NS_EXTRA(NSToolbarItemGroup, self)->_segments setSelected: selected forSegment: index];
        if (selected)
            NS_EXTRA(NSToolbarItemGroup, self)->_selectedIndexPlusOne = index + 1;
    }
}

@end
