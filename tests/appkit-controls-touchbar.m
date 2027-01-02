/*
 This file is part of Darling.

 Copyright (C) 2027 Lubos Dolezel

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

#import <AppKit/AppKit.h>
#include <stdio.h>

static unsigned failures;
#define CHECK(condition) \
    do { \
        if (!(condition)) { \
            printf("FAIL: %s, line %d: %s\n", __func__, __LINE__, #condition); \
            failures++; \
        } \
    } while (0)

@interface ControlsTouchBarTarget : NSObject <NSTouchBarDelegate, NSSharingServicePickerTouchBarItemDelegate,
                                             NSCandidateListTouchBarItemDelegate> {
@public
    NSInteger actions;
    NSInteger providers;
}
- (void) acted: (id) sender;
@end

@implementation ControlsTouchBarTarget
- (void) acted: (id) sender {
    ++actions;
}

- (NSTouchBarItem *) touchBar: (NSTouchBar *) bar makeItemForIdentifier: (NSTouchBarItemIdentifier) identifier {
    ++providers;
    return [[[NSCustomTouchBarItem alloc] initWithIdentifier: identifier] autorelease];
}

- (NSArray *) itemsForSharingServicePickerTouchBarItem: (NSSharingServicePickerTouchBarItem *) item {
    return [NSArray array];
}
@end

static id roundTrip(id object) {
    return [NSKeyedUnarchiver unarchiveObjectWithData: [NSKeyedArchiver archivedDataWithRootObject: object]];
}

static void testBar(ControlsTouchBarTarget *target) {
    NSTouchBar *bar = [[[NSTouchBar alloc] init] autorelease];
    NSCustomTouchBarItem *item = [[[NSCustomTouchBarItem alloc] initWithIdentifier: @"template"] autorelease];
    NSViewController *controller = [[[NSViewController alloc] init] autorelease];
    NSView *view = [[[NSView alloc] initWithFrame: NSZeroRect] autorelease];
    [controller setView: view];
    [item setViewController: controller];
    CHECK([item viewController] == controller && [item view] == view);
    [item setViewController: nil];
    [bar setDelegate: target];
    NSMutableSet *templates = [NSMutableSet setWithObject: item];
    [bar setTemplateItems: templates];
    [templates removeAllObjects];
    CHECK([[bar templateItems] containsObject: item]);
    [bar setDefaultItemIdentifiers: [NSArray arrayWithObjects: @"template", @"delegate", nil]];
    [bar setPrincipalItemIdentifier: @"template"];
    [bar setEscapeKeyReplacementItemIdentifier: @"delegate"];
    CHECK([bar itemForIdentifier: @"template"] == item && target->providers == 0);
    NSTouchBarItem *provided = [bar itemForIdentifier: @"delegate"];
    CHECK(provided != nil && [bar itemForIdentifier: @"delegate"] == provided && target->providers == 1);
    CHECK([provided viewController] == nil && ![item isVisible] && ![bar isVisible]);
    CHECK([[provided customizationLabel] length] == 0);

    BOOL enabled = [NSTouchBar isAutomaticCustomizeTouchBarMenuItemEnabled];
    [NSTouchBar setAutomaticCustomizeTouchBarMenuItemEnabled: !enabled];
    CHECK([NSTouchBar isAutomaticCustomizeTouchBarMenuItemEnabled] == !enabled);
    [NSTouchBar setAutomaticCustomizeTouchBarMenuItemEnabled: enabled];

    NSTouchBar *decoded = roundTrip(bar);
    CHECK([[decoded principalItemIdentifier] isEqualToString: @"template"]);
    CHECK([[decoded templateItems] count] == 1 && [decoded itemForIdentifier: @"template"] != nil);
    [bar setTemplateItems: nil];
    CHECK([[bar templateItems] count] == 0);
}

static void testColorAndSharing(ControlsTouchBarTarget *target) {
    NSImage *image = [[[NSImage alloc] initWithSize: NSMakeSize(12, 12)] autorelease];
    NSColorPickerTouchBarItem *items[] = {
        [NSColorPickerTouchBarItem colorPickerWithIdentifier: @"fill"],
        [NSColorPickerTouchBarItem colorPickerWithIdentifier: @"custom" buttonImage: image],
        [NSColorPickerTouchBarItem textColorPickerWithIdentifier: @"text"],
        [NSColorPickerTouchBarItem strokeColorPickerWithIdentifier: @"stroke"]
    };
    for (unsigned index = 0; index < sizeof(items) / sizeof(items[0]); ++index) {
        NSColorPickerTouchBarItem *item = items[index];
        CHECK(item != nil && [item isEnabled] && ![item isVisible]);
        [item setTarget: target];
        [item setAction: @selector(acted:)];
        [item setColor: [NSColor redColor]];
        [item setShowsAlpha: YES];
        [item setEnabled: NO];
        [item setCustomizationLabel: @"Color"];
        NSArray *spaces = [NSArray arrayWithObject: [NSColorSpace sRGBColorSpace]];
        [item setAllowedColorSpaces: spaces];
        NSColorList *list = [[[NSColorList alloc] initWithName: @"Test"] autorelease];
        [item setColorList: list];
        CHECK([item target] == target && [item action] == @selector(acted:));
        CHECK([[item color] isEqual: [NSColor redColor]]);
        CHECK([item showsAlpha] && ![item isEnabled] && [item colorList] == list);
        CHECK([[item allowedColorSpaces] isEqual: spaces] && [[item customizationLabel] isEqualToString: @"Color"]);
    }

    NSSharingServicePickerTouchBarItem *sharing = [[[NSSharingServicePickerTouchBarItem alloc]
                                                     initWithIdentifier: @"sharing"] autorelease];
    [sharing setButtonImage: image];
    [sharing setButtonTitle: @"Share"];
    [sharing setDelegate: target];
    [sharing setEnabled: NO];
    CHECK([sharing buttonImage] == image && [[sharing buttonTitle] isEqualToString: @"Share"]);
    CHECK([sharing delegate] == target && ![sharing isEnabled] && ![sharing isVisible]);
}

static void testSliderAndGroup(ControlsTouchBarTarget *target) {
    NSSliderTouchBarItem *item = [[[NSSliderTouchBarItem alloc] initWithIdentifier: @"slider"] autorelease];
    NSSlider *slider = [NSSlider sliderWithTarget: nil action: NULL];
    [slider setMaxValue: 4];
    [item setSlider: slider];
    [item setLabel: @"Level"];
    [item setCustomizationLabel: @"Adjust level"];
    [item setDoubleValue: 3];
    [item setMinimumSliderWidth: 50];
    [item setMaximumSliderWidth: 100];
    [item setValueAccessoryWidth: NSSliderAccessoryWidthWide];
    [item setTarget: target];
    [item setAction: @selector(acted:)];
    NSImage *image = [[[NSImage alloc] initWithSize: NSMakeSize(8, 8)] autorelease];
    NSSliderAccessory *low = [NSSliderAccessory accessoryWithImage: image];
    NSSliderAccessory *high = [NSSliderAccessory accessoryWithImage: image];
    [item setMinimumValueAccessory: low];
    [item setMaximumValueAccessory: high];
    CHECK([item minimumValueAccessory] == low && [item maximumValueAccessory] == high);
    CHECK([item slider] == slider && [item doubleValue] == 3 && [item view] != nil);
    CHECK([[item label] isEqualToString: @"Level"] && [[item customizationLabel] isEqualToString: @"Adjust level"]);
    CHECK([item minimumSliderWidth] == 50 && [item maximumSliderWidth] == 100);
    CHECK([item valueAccessoryWidth] == NSSliderAccessoryWidthWide && [item target] == target);
    CHECK([item action] == @selector(acted:) && ![item isVisible]);
    NSInteger previousActions = target->actions;
    [slider sendAction: [slider action] to: [slider target]];
    CHECK(target->actions == previousActions + 1);

    CHECK([low isEnabled] && [low behavior] != nil);
    [low setEnabled: NO];
    CHECK(![low isEnabled]);
    NSSliderAccessoryBehavior *behavior = [NSSliderAccessoryBehavior behaviorWithTarget: target action: @selector(acted:)];
    [high setBehavior: behavior];
    CHECK([high behavior] == behavior);
    [behavior handleAction: high];
    CHECK(target->actions == previousActions + 2);
    CHECK([NSSliderAccessoryBehavior automaticBehavior] != nil);
    CHECK([NSSliderAccessoryBehavior valueResetBehavior] != nil && [NSSliderAccessoryBehavior valueStepBehavior] != nil);
#if __BLOCKS__
    __block BOOL called = NO;
    [[NSSliderAccessoryBehavior behaviorWithHandler: ^(NSSliderAccessory *sender) {
        called = sender == high;
    }] handleAction: high];
    CHECK(called);
#endif

    NSArray *items = [NSArray arrayWithObject: item];
    NSGroupTouchBarItem *group = [NSGroupTouchBarItem groupItemWithIdentifier: @"group" items: items];
    CHECK([[group groupTouchBar] itemForIdentifier: @"slider"] == item);
    if (@available(macOS 10.13, *)) {
        NSUserInterfaceCompressionOptions *options = [NSUserInterfaceCompressionOptions hideImagesOption];
        group = [NSGroupTouchBarItem groupItemWithIdentifier: @"group" items: items allowedCompressionOptions: options];
        [group setPrioritizedCompressionOptions: [NSArray arrayWithObject: options]];
        CHECK([[group prioritizedCompressionOptions] objectAtIndex: 0] == options);
        CHECK([group effectiveCompressionOptions] != nil);
    }
    [group setCustomizationLabel: @"Group"];
    [group setGroupUserInterfaceLayoutDirection: NSUserInterfaceLayoutDirectionRightToLeft];
    [group setPreferredItemWidth: 64];
    [group setPrefersEqualWidths: YES];
    CHECK([[group customizationLabel] isEqualToString: @"Group"]);
    CHECK([group groupUserInterfaceLayoutDirection] == NSUserInterfaceLayoutDirectionRightToLeft);
    CHECK([group preferredItemWidth] == 64 && [group prefersEqualWidths]);
    CHECK(![group isVisible]);
}

static void testCandidateAndPicker(ControlsTouchBarTarget *target) {
    NSCandidateListTouchBarItem *candidate = [[[NSCandidateListTouchBarItem alloc]
                                              initWithIdentifier: @"candidate"] autorelease];
    [candidate setAllowsCollapsing: YES];
    [candidate setAllowsTextInputContextCandidates: NO];
    [candidate setCollapsed: YES];
    [candidate setCustomizationLabel: @"Words"];
    [candidate setDelegate: target];
    NSTextView *client = [[[NSTextView alloc] initWithFrame: NSZeroRect] autorelease];
    [candidate setClient: client];
    NSArray *words = [NSArray arrayWithObject: @"word"];
    [candidate setCandidates: words forSelectedRange: NSMakeRange(1, 0) inString: @"a"];
    CHECK([candidate isCollapsed] && ![candidate isCandidateListVisible]);
    [candidate setAllowsCollapsing: NO];
    [candidate updateWithInsertionPointVisibility: YES];
    CHECK([candidate isCollapsed]);
    [candidate setAllowsCollapsing: YES];
    [candidate updateWithInsertionPointVisibility: YES];
    CHECK(![candidate isCollapsed]);
    CHECK([candidate allowsCollapsing] && ![candidate allowsTextInputContextCandidates]);
    CHECK([[candidate candidates] isEqual: words] && [[candidate customizationLabel] isEqualToString: @"Words"]);
    CHECK([candidate client] == (id) client && [candidate delegate] == target);
#if __BLOCKS__
    [candidate setAttributedStringForCandidate: ^NSAttributedString *(id value, NSInteger index) {
        return [[[NSAttributedString alloc] initWithString: value] autorelease];
    }];
    CHECK([[[candidate attributedStringForCandidate](@"word", 0) string] isEqualToString: @"word"]);
    [candidate setAttributedStringForCandidate: nil];
    CHECK([candidate attributedStringForCandidate] == nil);
#endif

    if (@available(macOS 10.15, *)) {
        NSPickerTouchBarItem *picker = [NSPickerTouchBarItem pickerTouchBarItemWithIdentifier: @"picker"
            labels: [NSArray arrayWithObject: @"One"] selectionMode: NSPickerTouchBarItemSelectionModeSelectOne
            target: target action: @selector(acted:)];
        NSImage *image = [[[NSImage alloc] initWithSize: NSMakeSize(10, 10)] autorelease];
        NSPickerTouchBarItem *images = [NSPickerTouchBarItem pickerTouchBarItemWithIdentifier: @"images"
            images: [NSArray arrayWithObject: image] selectionMode: NSPickerTouchBarItemSelectionModeMomentary
            target: nil action: NULL];
        CHECK([images numberOfOptions] == 1 && [images imageAtIndex: 0] == image);
        [picker setNumberOfOptions: 2];
        [picker setLabel: @"Two" atIndex: 1];
        [picker setImage: image atIndex: 1];
        [picker setEnabled: NO atIndex: 0];
        [picker setSelectedIndex: 1];
        [picker setEnabled: NO];
        [picker setSelectionMode: NSPickerTouchBarItemSelectionModeSelectAny];
        [picker setControlRepresentation: NSPickerTouchBarItemControlRepresentationCollapsed];
        [picker setCollapsedRepresentationLabel: @"Pick"];
        [picker setCollapsedRepresentationImage: image];
        [picker setCustomizationLabel: @"Options"];
        [picker setSelectionColor: [NSColor blueColor]];
        [picker setAction: @selector(acted:)];
        [picker setTarget: target];
        CHECK([picker selectedIndex] == 1 && [picker numberOfOptions] == 2);
        CHECK([picker selectionMode] == NSPickerTouchBarItemSelectionModeSelectAny);
        CHECK(![picker isEnabled] && ![picker isEnabledAtIndex: 0] && [picker isEnabledAtIndex: 1]);
        CHECK([[picker labelAtIndex: 1] isEqualToString: @"Two"] && [picker imageAtIndex: 1] == image);
        CHECK([picker controlRepresentation] == NSPickerTouchBarItemControlRepresentationCollapsed);
        CHECK([[picker collapsedRepresentationLabel] isEqualToString: @"Pick"]);
        CHECK([picker collapsedRepresentationImage] != nil && [[picker customizationLabel] isEqualToString: @"Options"]);
        CHECK([[picker selectionColor] isEqual: [NSColor blueColor]]);
        CHECK([picker action] == @selector(acted:) && [picker target] == target);
        NSPickerTouchBarItem *decoded = roundTrip(picker);
        CHECK([decoded numberOfOptions] == 2 && ![decoded isEnabledAtIndex: 0]);
        CHECK([[decoded labelAtIndex: 1] isEqualToString: @"Two"]);
    }
}

static void test_quirk_item_defaults(void) {
    NSSliderTouchBarItem *slider = [[[NSSliderTouchBarItem alloc] initWithIdentifier: @"slider"] autorelease];
    CHECK([slider label] == nil);
    if (@available(macOS 10.15, *))
        CHECK([slider minimumSliderWidth] == 64);

    NSSharingServicePickerTouchBarItem *sharing = [[[NSSharingServicePickerTouchBarItem alloc]
                                                     initWithIdentifier: @"sharing"] autorelease];
    CHECK([[sharing customizationLabel] isEqualToString: @"Share"]);

    BOOL threw = NO;
    @try {
        [[NSColorPickerTouchBarItem colorPickerWithIdentifier: @"color"] setAllowedColorSpaces: [NSArray array]];
    } @catch (NSException *exception) {
        threw = [[exception name] isEqualToString: NSInternalInconsistencyException];
    }
    CHECK(threw);
}

static void test_quirk_picker_index(void) {
    if (@available(macOS 10.15, *)) {
        NSPickerTouchBarItem *picker = [NSPickerTouchBarItem pickerTouchBarItemWithIdentifier: @"picker"
            labels: [NSArray arrayWithObject: @"One"] selectionMode: NSPickerTouchBarItemSelectionModeSelectOne
            target: nil action: NULL];
        BOOL threw = NO;
        @try {
            (void) [picker labelAtIndex: 1];
        } @catch (NSException *exception) {
            threw = [[exception name] isEqualToString: NSRangeException];
        }
        CHECK(threw);
        [picker setEnabled: NO atIndex: 1]; // not an error
    }
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];
    ControlsTouchBarTarget *target = [[[ControlsTouchBarTarget alloc] init] autorelease];
    testBar(target);
    testColorAndSharing(target);
    testSliderAndGroup(target);
    testCandidateAndPicker(target);
    test_quirk_item_defaults();
    test_quirk_picker_index();
    [pool drain];
    if (failures != 0) {
        printf("FAIL: %u checks\n", failures);
        return 1;
    }
    puts("PASS: Touch Bar data, actions and keyed archives");
    return 0;
}
