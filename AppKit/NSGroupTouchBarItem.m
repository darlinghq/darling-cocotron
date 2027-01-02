/*
 This file is part of Darling.

 Copyright (C) 2019 Lubos Dolezel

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

#import <AppKit/NSApplication.h>
#import <AppKit/NSGroupTouchBarItem.h>
#import <AppKit/NSTouchBar.h>
#import <AppKit/NSStackView.h>
#import <AppKit/NSUserInterfaceCompressionOptions.h>
#import "NSStubForwarding-Private.h"

@implementation NSGroupTouchBarItem

@synthesize groupTouchBar = _groupTouchBar;


- (NSString *) customizationLabel {
    NSString *label = NS_EXTRA(NSGroupTouchBarItem, self)->_customizationLabel;
    return label != nil ? label : @"";
}

- (void) setCustomizationLabel: (NSString *) label {
    NSString *copy = [label copy];
    [NS_EXTRA(NSGroupTouchBarItem, self)->_customizationLabel release];
    NS_EXTRA(NSGroupTouchBarItem, self)->_customizationLabel = copy;
}

NS_EXTRA_SYNTHESIZE_ASSIGN(NSGroupTouchBarItem, preferredItemWidth, _preferredItemWidth, CGFloat, preferredItemWidth, setPreferredItemWidth:)
NS_EXTRA_SYNTHESIZE_ASSIGN(NSGroupTouchBarItem, prefersEqualWidths, _prefersEqualWidths, BOOL, prefersEqualWidths, setPrefersEqualWidths:)
NS_EXTRA_SYNTHESIZE_ASSIGN(NSGroupTouchBarItem, groupUserInterfaceLayoutDirection, _groupUserInterfaceLayoutDirection, NSUserInterfaceLayoutDirection, groupUserInterfaceLayoutDirection, setGroupUserInterfaceLayoutDirection:)
NS_EXTRA_SYNTHESIZE_COPY(NSGroupTouchBarItem, prioritizedCompressionOptions, _prioritizedCompressionOptions,
                         NSArray *, prioritizedCompressionOptions, setPrioritizedCompressionOptions:)

NS_STUB_FORWARDING

// Documented as the order in which the options apply
static NSArray *defaultCompressionOptions(void) {
    return [NSArray arrayWithObjects: [NSUserInterfaceCompressionOptions breakEqualWidthsOption],
                                      [NSUserInterfaceCompressionOptions reduceMetricsOption],
                                      [NSUserInterfaceCompressionOptions hideTextOption],
                                      [NSUserInterfaceCompressionOptions hideImagesOption], nil];
}

+ (instancetype) groupItemWithIdentifier: (NSTouchBarItemIdentifier) identifier items: (NSArray *) items {
    NSGroupTouchBarItem *item = [[[self alloc] initWithIdentifier: identifier] autorelease];
    NSMutableArray *identifiers = [NSMutableArray arrayWithCapacity: [items count]];

    for (NSTouchBarItem *child in items)
        [identifiers addObject: [child identifier]];
    [[item groupTouchBar] setTemplateItems: [NSSet setWithArray: items]];
    [[item groupTouchBar] setDefaultItemIdentifiers: identifiers];
    return item;
}

+ (instancetype) groupItemWithIdentifier: (NSTouchBarItemIdentifier) identifier
                                  items: (NSArray *) items
              allowedCompressionOptions: (NSUserInterfaceCompressionOptions *) options {
    NSGroupTouchBarItem *item = [self groupItemWithIdentifier: identifier items: items];
    NSMutableArray *allowed = [NSMutableArray array];

    for (NSUserInterfaceCompressionOptions *option in defaultCompressionOptions()) {
        if ([options containsOptions: option])
            [allowed addObject: option];
    }
    [item setPrioritizedCompressionOptions: allowed];
    return item;
}

- (NSUserInterfaceCompressionOptions *) effectiveCompressionOptions {
    // No Touch Bar layout applies compression to the group.
    return [[[NSUserInterfaceCompressionOptions alloc] init] autorelease];
}

- (NSView *) view {
    NSStackView *stack = NS_EXTRA(NSGroupTouchBarItem, self)->_groupView;
    if (stack == nil) {
        stack = [[NSStackView alloc] initWithFrame: NSZeroRect];
        NS_EXTRA(NSGroupTouchBarItem, self)->_groupView = stack;
    }

    NSMutableArray *views = [NSMutableArray array];
    for (NSTouchBarItemIdentifier identifier in [_groupTouchBar itemIdentifiers]) {
        NSTouchBarItem *item = [_groupTouchBar itemForIdentifier: identifier];
        if (item != self) {
            NSView *view = [item view];
            if (view != nil && (view.superview == nil || view.superview == stack)) {
                if ([self prefersEqualWidths] && [self preferredItemWidth] > 0) {
                    NSSize size = [view frame].size;
                    size.width = [self preferredItemWidth];
                    [view setFrameSize: size];
                }
                [views addObject: view];
            }
        }
    }
    [stack setViews: views inGravity: NSStackViewGravityLeading];
    [stack setUserInterfaceLayoutDirection: [self groupUserInterfaceLayoutDirection]];
    [stack setDistribution: [self prefersEqualWidths] ? NSStackViewDistributionFillEqually : NSStackViewDistributionFill];
    return stack;
}

// The alert style only affects Touch Bar layout, which nothing draws here.
+ (instancetype) alertStyleGroupItemWithIdentifier: (NSTouchBarItemIdentifier) identifier {
    NSGroupTouchBarItem *item = [[[self alloc] initWithIdentifier: identifier] autorelease];
    [item setGroupUserInterfaceLayoutDirection: [NSApp userInterfaceLayoutDirection]];
    return item;
}

- (instancetype) initWithIdentifier: (NSTouchBarItemIdentifier) identifier {
    if ((self = [super initWithIdentifier: identifier]) != nil) {
        _groupTouchBar = [[NSTouchBar alloc] init];
        [self setPreferredItemWidth: -1];
        [self setPrioritizedCompressionOptions: defaultCompressionOptions()];
    }
    return self;
}

- (instancetype) initWithCoder: (NSCoder *) coder {
    if ((self = [super initWithCoder: coder]) != nil) {
        _groupTouchBar = [[coder decodeObjectForKey: @"NSGroupTouchBarItemGroupTouchBar"] retain];
        if (_groupTouchBar == nil)
            _groupTouchBar = [[NSTouchBar alloc] init];
        [self setCustomizationLabel: [coder decodeObjectForKey: @"NSTouchBarItemCustomizationLabel"] ?: @""];
        [self setPreferredItemWidth: [coder containsValueForKey: @"NSGroupItemPreferredItemWidth"]
                  ? [coder decodeDoubleForKey: @"NSGroupItemPreferredItemWidth"] : -1];
        [self setPrefersEqualWidths: [coder decodeBoolForKey: @"NSGroupItemPrefersEqualWidths"]];
        [self setGroupUserInterfaceLayoutDirection: [coder decodeIntegerForKey: @"NSTouchBarGroupUserInterfaceLayoutDirection"]];
        [self setPrioritizedCompressionOptions: [coder decodeObjectForKey: @"NSGroupItemPrioritizedCompressionOptions"] ?: defaultCompressionOptions()];
    }
    return self;
}

- (void) encodeWithCoder: (NSCoder *) coder {
    [super encodeWithCoder: coder];
    [coder encodeObject: _groupTouchBar forKey: @"NSGroupTouchBarItemGroupTouchBar"];
    [coder encodeObject: [self customizationLabel] forKey: @"NSTouchBarItemCustomizationLabel"];
    [coder encodeDouble: [self preferredItemWidth] forKey: @"NSGroupItemPreferredItemWidth"];
    [coder encodeBool: [self prefersEqualWidths] forKey: @"NSGroupItemPrefersEqualWidths"];
    [coder encodeInteger: [self groupUserInterfaceLayoutDirection] forKey: @"NSTouchBarGroupUserInterfaceLayoutDirection"];
    [coder encodeObject: [self prioritizedCompressionOptions] forKey: @"NSGroupItemPrioritizedCompressionOptions"];
}

- (void) dealloc {
    [_groupTouchBar release];
    if (NS_EXTRA_ALLOCATED(NSGroupTouchBarItem, self)) {
        [NS_EXTRA(NSGroupTouchBarItem, self)->_customizationLabel release];
        [NS_EXTRA(NSGroupTouchBarItem, self)->_prioritizedCompressionOptions release];
        [NS_EXTRA(NSGroupTouchBarItem, self)->_groupView release];
    }
    NS_EXTRA_FREE(NSGroupTouchBarItem, self);
    [super dealloc];
}

@end
