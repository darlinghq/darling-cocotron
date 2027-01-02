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
#import <QuartzCore/CALayer.h>
#import <QuartzCore/CAOpenGLLayer.h>
#import <QuartzCore/CATransformLayer.h>
#import <AppKit/NSOpenGLLayer.h>
#include <math.h>
#include <stdio.h>

static unsigned failures;
#define CHECK(condition) \
    do { \
        if (!(condition)) { \
            printf("FAIL: %s, line %d: %s\n", __func__, __LINE__, #condition); \
            failures++; \
        } \
    } while (0)

static id roundTrip(id object) {
    return [NSKeyedUnarchiver unarchiveObjectWithData: [NSKeyedArchiver archivedDataWithRootObject: object]];
}

// Calls that older releases do not have are made only where they exist.
#define HAS(object, name) [(object) respondsToSelector: @selector(name)]

static BOOL raises(NSString *name, void (*call)(id), id object) {
    @try {
        call(object);
    } @catch (NSException *exception) {
        return [[exception name] isEqualToString: name];
    }
    return NO;
}

static void testSlider(void) {
    NSSlider *slider = [NSSlider sliderWithTarget: nil action: NULL];
    [slider setDoubleValue: 0.3];
    CHECK(fabs([slider doubleValue] - 0.3) < 0.001);

    // Documented: the title of a slider is not displayed, and there is no title cell.
    [slider setTitle: @"Slider"];
    CHECK([[slider title] length] == 0 && [slider titleCell] == nil);

    if (HAS(slider, setNeutralValue:)) {
        [slider setNeutralValue: 0.5];
        CHECK([slider neutralValue] == 0.5);
    }

    if (@available(macOS 10.12.2, *)) {
        [slider setSliderType: NSSliderTypeCircular];
        CHECK([slider sliderType] == NSSliderTypeCircular);
        [slider setSliderType: NSSliderTypeLinear];
        [slider setTrackFillColor: [NSColor redColor]];
        CHECK([[slider trackFillColor] isEqual: [NSColor redColor]]);
        NSSliderCell *cell = [slider cell];
        NSSliderCell *copy = [[cell copy] autorelease];
        CHECK([[copy trackFillColor] isEqual: [NSColor redColor]]);
        [slider setTrackFillColor: nil];
        CHECK([slider trackFillColor] == nil);
    }
}

static void test_quirk_level_indicator_default_colors(void) {
    if (@available(macOS 10.14, *)) {
        NSLevelIndicator *indicator = [[[NSLevelIndicator alloc] initWithFrame: NSMakeRect(0, 0, 100, 20)] autorelease];
        [indicator setLevelIndicatorStyle: NSLevelIndicatorStyleContinuousCapacity];
        CHECK([[indicator fillColor] isEqual: [NSColor systemGreenColor]]);
        CHECK([[indicator warningFillColor] isEqual: [NSColor systemYellowColor]]);
        CHECK([[indicator criticalFillColor] isEqual: [NSColor systemRedColor]]);
        [indicator setFillColor: [NSColor blueColor]];
        [indicator setFillColor: nil];
        CHECK([[indicator fillColor] isEqual: [NSColor systemGreenColor]]);
    }
}

static void testLevelIndicator(void) {
    if (@available(macOS 10.13, *)) {
        NSLevelIndicator *indicator = [[[NSLevelIndicator alloc] initWithFrame: NSMakeRect(0, 0, 100, 20)] autorelease];
        [indicator setPlaceholderVisibility: NSLevelIndicatorPlaceholderVisibilityWhileEditing];
        [indicator setDrawsTieredCapacityLevels: YES];
        [indicator setFillColor: [NSColor greenColor]];
        [indicator setWarningFillColor: [NSColor orangeColor]];
        [indicator setCriticalFillColor: [NSColor redColor]];
        CHECK([indicator placeholderVisibility] == NSLevelIndicatorPlaceholderVisibilityWhileEditing);
        CHECK([indicator drawsTieredCapacityLevels]);
        CHECK([[indicator fillColor] isEqual: [NSColor greenColor]]);
        CHECK([[indicator warningFillColor] isEqual: [NSColor orangeColor]]);
        CHECK([[indicator criticalFillColor] isEqual: [NSColor redColor]]);
        NSLevelIndicator *decoded = roundTrip(indicator);
        CHECK([decoded drawsTieredCapacityLevels]);
        CHECK([[decoded criticalFillColor] isEqual: [NSColor redColor]]);
    }
}

static void testPathAndSearch(void) {
    NSPathControl *path = [[[NSPathControl alloc] initWithFrame: NSMakeRect(0, 0, 200, 22)] autorelease];
    NSArray *types = [NSArray arrayWithObject: @"public.plain-text"];
    [path setAllowedTypes: types];
    [path setPlaceholderString: @"No file"];
    CHECK([[path allowedTypes] isEqual: types] && [[path placeholderString] isEqualToString: @"No file"]);
    NSAttributedString *placeholder = [[[NSAttributedString alloc] initWithString: @"No selection"] autorelease];
    [path setPlaceholderAttributedString: placeholder];
    CHECK([[path placeholderAttributedString] isEqual: placeholder]);
    [path setPlaceholderAttributedString: nil];
    CHECK([path placeholderAttributedString] == nil);
    NSPathControlItem *item = [[[NSPathControlItem alloc] init] autorelease];
    [item setTitle: @"Root"];
    CHECK([path isEditable] && [path menu] == nil);
    CHECK([path draggingSourceOperationMaskForLocal: YES] == NSDragOperationEvery);
    CHECK([path draggingSourceOperationMaskForLocal: NO] == NSDragOperationNone);
    [path setDraggingSourceOperationMask: NSDragOperationCopy forLocal: NO];
    CHECK([path draggingSourceOperationMaskForLocal: NO] == NSDragOperationCopy);
    [path setPathItems: [NSArray arrayWithObject: item]];
    CHECK([[path pathItems] objectAtIndex: 0] == item && [path clickedPathItem] == nil);
    [path setPathItems: [NSArray array]];
    CHECK([[path pathItems] count] == 0);
    [path setAllowedTypes: nil];

    NSSearchField *search = [[[NSSearchField alloc] initWithFrame: NSMakeRect(0, 0, 180, 22)] autorelease];
    [search setStringValue: @"query"];
    if (@available(macOS 10.11, *)) {
        CHECK(NSEqualRects([search searchTextBounds],
                            [[search cell] searchTextRectForBounds: [search bounds]]));
        CHECK(NSEqualRects([search searchButtonBounds],
                            [[search cell] searchButtonRectForBounds: [search bounds]]));
        CHECK(NSEqualRects([search cancelButtonBounds],
                            [[search cell] cancelButtonRectForBounds: [search bounds]]));
    }
}

static void test_quirk_path_items(void) {
    if (@available(macOS 11.0, *)) {
        NSPathControl *path = [[[NSPathControl alloc] initWithFrame: NSMakeRect(0, 0, 200, 22)] autorelease];
        NSURL *url = [NSURL fileURLWithPath: @"/usr/bin"];
        [path setURL: url];
        NSArray *items = [path pathItems];
        CHECK([items count] >= 2 && [[path pathItems] lastObject] == [items lastObject]);
        CHECK([[[[items lastObject] URL] path] isEqualToString: @"/usr/bin"]);

        NSPathControlItem *item = [[[NSPathControlItem alloc] init] autorelease];
        [item setTitle: @"First"];
        [path setPathItems: [NSArray arrayWithObject: item]];
        CHECK([[path pathItems] lastObject] == item && [[path URL] isEqual: url]);
        [item setTitle: @"Second"];
        CHECK([[[[path pathComponentCells] lastObject] stringValue] isEqualToString: @"Second"]);
    }
}

static void test_quirk_color_well_sizes(void) {
    if ([NSColorWell respondsToSelector: @selector(colorWellWithStyle:)]) {
        CHECK(NSEqualSizes([[NSColorWell colorWellWithStyle: NSColorWellStyleMinimal] frame].size, NSMakeSize(48, 24)));
        CHECK(NSEqualSizes([[NSColorWell colorWellWithStyle: NSColorWellStyleExpanded] frame].size, NSMakeSize(72, 24)));
    }
}

static void askAccelerator(id control) {
    (void) [(NSSegmentedControl *) control doubleValueForSelectedSegment];
}

@interface ControlsProgressThread : NSObject {
@public
    volatile BOOL finished;
}
- (void) advance: (NSProgress *) progress;
@end

@implementation ControlsProgressThread
- (void) advance: (NSProgress *) progress {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    for (int i = 0; i <= 2000; i++)
        [progress setCompletedUnitCount: i];
    [pool drain];
    finished = YES;
}
@end

// A progress that runs on another thread, while indicators come and go
static void testProgressThread(void) {
    ControlsProgressThread *thread = [[[ControlsProgressThread alloc] init] autorelease];
    NSProgress *progress = [NSProgress progressWithTotalUnitCount: 2000];
    NSProgressIndicator *stays = [[[NSProgressIndicator alloc] initWithFrame: NSMakeRect(0, 0, 100, 18)] autorelease];
    [stays setObservedProgress: progress];
    [NSThread detachNewThreadSelector: @selector(advance:) toTarget: thread withObject: progress];
    while (!thread->finished) {
        NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
        NSProgressIndicator *goes = [[NSProgressIndicator alloc] initWithFrame: NSMakeRect(0, 0, 100, 18)];
        [goes setObservedProgress: progress];
        [goes release];
        [pool drain];
    }
    NSDate *limit = [NSDate dateWithTimeIntervalSinceNow: 5];
    while ([stays doubleValue] < 100 && [limit timeIntervalSinceNow] > 0)
        [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]];
    CHECK([stays minValue] == 0 && [stays maxValue] == 100 && [stays doubleValue] == 100);
    [stays setObservedProgress: nil];
}

static void testColorProgressAndSegmented(void) {
    if ([NSColorWell respondsToSelector: @selector(colorWellWithStyle:)]) {
        NSColorWell *well = [NSColorWell colorWellWithStyle: NSColorWellStyleExpanded];
        [well setPulldownTarget: well];
        [well setPulldownAction: @selector(deactivate)];
        CHECK([well pulldownTarget] == well && [well pulldownAction] == @selector(deactivate));
        if (HAS(well, setMaximumLinearExposure:)) {
            [well setMaximumLinearExposure: 2];
            CHECK([well maximumLinearExposure] == 2);
        }
    }

    NSProgressIndicator *indicator = [[[NSProgressIndicator alloc] initWithFrame: NSMakeRect(0, 0, 100, 18)] autorelease];
    NSProgress *progress = [NSProgress progressWithTotalUnitCount: 20];
    [indicator setObservedProgress: progress];
    [progress setCompletedUnitCount: 5];
    CHECK([indicator observedProgress] == progress && ![indicator isIndeterminate]);
    CHECK(fabs([indicator doubleValue] - 25) < 0.001);
    [indicator setObservedProgress: nil];
    [progress setCompletedUnitCount: 20];
    CHECK([indicator observedProgress] == nil && fabs([indicator doubleValue] - 25) < 0.001);

    NSSegmentedControl *segments = [NSSegmentedControl segmentedControlWithLabels:
            [NSArray arrayWithObjects: @"First", @"Second", nil] trackingMode: NSSegmentSwitchTrackingSelectOne
                                                               target: nil action: NULL];
    [segments setSelectedSegment: 1];
    CHECK([segments indexOfSelectedItem] == 1);
    // Documented for the momentary accelerator mode only
    CHECK(raises(NSGenericException, askAccelerator, segments));
    [segments setTrackingMode: NSSegmentSwitchTrackingMomentaryAccelerator];
    CHECK([segments doubleValueForSelectedSegment] == 0);
    [segments setTrackingMode: NSSegmentSwitchTrackingSelectOne];
    (void) [[segments cell] interiorBackgroundStyleForSegment: 1];
    if (@available(macOS 10.13, *)) {
        NSArray *compression = [NSArray arrayWithObject: [NSUserInterfaceCompressionOptions hideTextOption]];
        NSSize initial = [segments minimumSizeWithPrioritizedCompressionOptions: [NSArray array]];
        NSSize small = [segments minimumSizeWithPrioritizedCompressionOptions: compression];
        CHECK(small.width <= initial.width);
        [segments compressWithPrioritizedCompressionOptions: compression];
        CHECK([segments activeCompressionOptions] != nil);
    }
}

static void test_quirk_gesture_defaults(void) {
    NSPressGestureRecognizer *press = [[[NSPressGestureRecognizer alloc] init] autorelease];
    CHECK([press buttonMask] == 1 && [press allowableMovement] > 0 && [press minimumPressDuration] > 0);
    if (HAS(press, numberOfTouchesRequired)) {
        NSClickGestureRecognizer *click = [[[NSClickGestureRecognizer alloc] init] autorelease];
        CHECK([press numberOfTouchesRequired] == 1 && [click numberOfTouchesRequired] == 1);
        CHECK([press allowableMovement] == 5);
    }
}

static void askPressure(id event) {
    (void) [(NSEvent *) event pressureBehavior];
}

static void test_quirk_alignment_filter(void) {
    NSAlignmentFeedbackFilter *filter = [[[NSAlignmentFeedbackFilter alloc] init] autorelease];
    CHECK([NSAlignmentFeedbackFilter inputEventMask] == 0x11046);
    CHECK([filter alignmentFeedbackTokenForHorizontalMovementInView: nil previousX: 0 alignedX: 5 defaultX: 4] != nil);
    CHECK([filter alignmentFeedbackTokenForHorizontalMovementInView: nil previousX: 5 alignedX: 5 defaultX: 4] != nil);
}

static void testEventsAndGestures(void) {
    NSClickGestureRecognizer *click = [[[NSClickGestureRecognizer alloc] init] autorelease];
    NSPressGestureRecognizer *press = [[[NSPressGestureRecognizer alloc] init] autorelease];
    [click setNumberOfTouchesRequired: 3];
    [press setNumberOfTouchesRequired: 2];
    [press setButtonMask: 2];
    [press setAllowableMovement: 6];
    CHECK([click numberOfTouchesRequired] == 3 && [press numberOfTouchesRequired] == 2);
    CHECK([press buttonMask] == 2 && [press allowableMovement] == 6);

    NSRotationGestureRecognizer *rotate = [[[NSRotationGestureRecognizer alloc] init] autorelease];
    [rotate setRotation: M_PI];
    CHECK(fabs([rotate rotationInDegrees] - 180) < 0.001);
    [rotate setRotationInDegrees: 90];
    CHECK(fabs([rotate rotation] - M_PI_2) < 0.001);
    NSMagnificationGestureRecognizer *magnify = [[[NSMagnificationGestureRecognizer alloc] init] autorelease];
    [magnify setMagnification: 0.25];
    CHECK([magnify magnification] == 0.25);

    CHECK([NSEvent keyRepeatDelay] > 0 && [NSEvent keyRepeatInterval] > 0);
    NSEvent *event = [NSEvent mouseEventWithType: NSEventTypeLeftMouseDown location: NSZeroPoint modifierFlags: 0
                                       timestamp: 0 windowNumber: 0 context: nil eventNumber: 1 clickCount: 1 pressure: 1];
    CHECK([event associatedEventsMask] == (NSEventMaskLeftMouseDown | NSEventMaskLeftMouseUp | NSEventMaskLeftMouseDragged));
    CHECK(raises(NSInternalInconsistencyException, askPressure, event)); // documented for pressure events only

    NSAlignmentFeedbackFilter *filter = [[[NSAlignmentFeedbackFilter alloc] init] autorelease];
    NSPanGestureRecognizer *pan = [[[NSPanGestureRecognizer alloc] init] autorelease];
    [filter updateWithEvent: event];
    [filter updateWithPanRecognizer: pan];
    (void) [filter alignmentFeedbackTokenForVerticalMovementInView: nil previousY: 0 alignedY: 5 defaultY: 4];
    (void) [filter alignmentFeedbackTokenForMovementInView: nil previousPoint: NSZeroPoint
                                          alignedPoint: NSMakePoint(5, 5) defaultPoint: NSMakePoint(4, 4)];
    [filter performFeedback: [NSArray array] performanceTime: NSHapticFeedbackPerformanceTimeNow];
}

static void test_quirk_corner_curve_factor(void) {
    if (@available(macOS 10.15, *)) {
        CHECK([CALayer cornerCurveExpansionFactor: kCACornerCurveCircular] == 1);
        CHECK(fabs([CALayer cornerCurveExpansionFactor: kCACornerCurveContinuous] - 1.528665) < 0.0001);
    }
}

static CALayer *layerAt(CGFloat x, CGFloat y, CGFloat width, CGFloat height) {
    CALayer *layer = [CALayer layer];
    [layer setFrame: CGRectMake(x, y, width, height)];
    return layer;
}

static void test_quirk_layer_hit_test(void) {
    CALayer *root = layerAt(0, 0, 100, 100), *outside = layerAt(90, 90, 40, 40);
    CGPoint beyond = CGPointMake(120, 120);
    [root addSublayer: outside];
    CHECK([root hitTest: beyond] == outside);
    [root setMasksToBounds: YES];
    CHECK([root hitTest: beyond] == nil);

    root = layerAt(0, 0, 100, 100);
    CALayer *lower = layerAt(10, 10, 50, 50), *upper = layerAt(10, 10, 50, 50);
    CGPoint both = CGPointMake(20, 20);
    [root addSublayer: lower];
    [root addSublayer: upper];
    CHECK([root hitTest: both] == upper);
    [lower setZPosition: 1];
    CHECK([root hitTest: both] == lower);
    [lower setOpacity: 0];
    CHECK([root hitTest: both] == upper);
    [lower setOpacity: 0.005];
    CHECK([root hitTest: both] == lower);

    [root setMask: layerAt(0, 0, 15, 15)];
    CHECK([root hitTest: both] == nil);

    root = layerAt(0, 0, 100, 100);
    CATransformLayer *transform = [CATransformLayer layer];
    CALayer *child = layerAt(0, 0, 10, 10);
    [transform setFrame: CGRectMake(10, 10, 50, 50)];
    [transform addSublayer: child];
    [root addSublayer: transform];
    CHECK([root hitTest: CGPointMake(15, 15)] == child);
    CHECK([root hitTest: CGPointMake(40, 40)] == root);
}

static void test_quirk_pixel_format_attributes(void) {
    NSOpenGLPixelFormatAttribute list[] = { NSOpenGLPFAColorSize, 24, 0 };
    NSOpenGLPixelFormat *format = [[[NSOpenGLPixelFormat alloc] initWithAttributes: list] autorelease];
    CHECK([format attributes] == nil);
}

static void testLayerAndGL(void) {
    CALayer *layer = [CALayer layer];
    [layer setFrame: CGRectMake(0, 0, 100, 100)];
    CALayer *child = [CALayer layer];
    [child setFrame: CGRectMake(20, 20, 15, 15)];
    [layer addSublayer: child];
    CHECK([layer hitTest: CGPointMake(25, 25)] == child);
    [child setHidden: YES];
    CHECK([layer hitTest: CGPointMake(25, 25)] == layer);
    CHECK([layer hitTest: CGPointMake(110, 110)] == nil);
    (void) [layer shouldArchiveValueForKey: @"bounds"];

    CAOpenGLLayer *glLayer = [CAOpenGLLayer layer];
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    [glLayer setColorspace: space];
    CHECK([glLayer colorspace] == space);
    CGColorSpaceRelease(space);
    [glLayer setColorspace: NULL];
    CHECK([glLayer colorspace] == NULL);

    unsigned char attributes[] = { 0, 0, 0, NSOpenGLPFAColorSize, 0, 0, 0, 24, 0, 0, 0, 0 };
    NSData *data = [NSData dataWithBytes: attributes length: sizeof(attributes)];
    NSOpenGLPixelFormat *format = [[[NSOpenGLPixelFormat alloc] initWithData: data] autorelease];
    if (format != nil) {
        CGLPixelFormatObj raw = [format CGLPixelFormatObj];
        NSOpenGLPixelFormat *wrapper = [[[NSOpenGLPixelFormat alloc] initWithCGLPixelFormatObj: raw] autorelease];
        CHECK([wrapper CGLPixelFormatObj] == raw);

        NSOpenGLContext *context = [[[NSOpenGLContext alloc] initWithFormat: format shareContext: nil] autorelease];
        if ([context CGLContextObj] != NULL) {
            CHECK([context pixelFormat] == format);
            [context setOffScreen: NULL width: 0 height: 0 rowbytes: 0];
        }
    }
}

static void test_quirk_text_checking_menu(NSTextCheckingController *checking) {
    NSRange range = NSMakeRange(77, 7);
    CHECK([[checking menuAtIndex: 11 clickedOnSelection: NO effectiveRange: &range] numberOfItems] == 0);
    CHECK(NSEqualRanges(range, NSMakeRange(10, 4)));
}

static void test_quirk_annotated_substring(NSTextView *text) {
    id<NSTextCheckingClient> client = (id<NSTextCheckingClient>) text;
    NSRange range = NSMakeRange(77, 7);
    [text setString: @"one two\nthree four"];
    CHECK([[[client annotatedSubstringForProposedRange: NSMakeRange(1, 1) actualRange: &range] string] isEqualToString: @"one two\n"]);
    CHECK(NSEqualRanges(range, NSMakeRange(0, 8)));
    CHECK([client annotatedSubstringForProposedRange: NSMakeRange(50, 1) actualRange: &range] == nil &&
          range.location == NSNotFound);
    (void) [client annotatedSubstringForProposedRange: NSMakeRange(NSNotFound, 0) actualRange: &range];
    CHECK(NSEqualRanges(range, NSMakeRange(0, 18)));
}

static void test_quirk_preview_item_providers(void) {
#if __OBJC2__ // NSItemProvider is a class of the 64-bit runtime
    if (NSClassFromString(@"NSPreviewRepresentingActivityItem") != nil) {
        NSPreviewRepresentingActivityItem *item = [[[NSPreviewRepresentingActivityItem alloc] initWithItem: @"item" title: @"title"
                                                                                                     image: nil icon: nil] autorelease];
        CHECK([[item title] isEqualToString: @"title"] && [item imageProvider] != nil && [item iconProvider] != nil);
    }
#endif
}

static void showBelowStrayItem(id popover) {
    NSToolbarItem *item = [[[NSToolbarItem alloc] initWithItemIdentifier: @"stray"] autorelease];
    if ([popover respondsToSelector: @selector(showRelativeToToolbarItem:)])
        [(NSPopover *) popover showRelativeToToolbarItem: item];
}

static void testWindowTab(void) {
    if (@available(macOS 10.13, *)) {
        NSWindow *window = [[[NSWindow alloc] initWithContentRect: NSMakeRect(10, 10, 200, 100) styleMask: NSWindowStyleMaskTitled
                                                          backing: NSBackingStoreBuffered defer: YES] autorelease];
        [window setReleasedWhenClosed: NO];
        [window setTitle: @"Window"];
        NSWindowTab *tab = [window tab];
        CHECK(tab == [window tab] && [[tab title] isEqualToString: @"Window"] && [[tab toolTip] isEqualToString: @"Window"]);
        [tab setTitle: @"Tab"];
        CHECK([[tab title] isEqualToString: @"Tab"] && [[tab toolTip] isEqualToString: @"Tab"]);
        [tab setTitle: nil];
        [window setTitle: @"Renamed"];
        CHECK([[tab title] isEqualToString: @"Renamed"]);
    }
}

static void testTextAndWindows(void) {
    NSAppearance *appearance = [[[NSAppearance alloc] initWithAppearanceNamed: NSAppearanceNameAqua bundle: nil] autorelease];
    CHECK([[appearance name] isEqualToString: NSAppearanceNameAqua]);

    NSAnimation *animation = [[[NSAnimation alloc] initWithDuration: 1.25 animationCurve: NSAnimationLinear] autorelease];
    [animation setFrameRate: 19];
    NSAnimation *decoded = roundTrip(animation);
    CHECK([decoded duration] == 1.25 && [decoded frameRate] == 19 && [decoded animationCurve] == NSAnimationLinear);

    NSTextView *text = [[[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)] autorelease];
    NSTextInputContext *input = [[[NSTextInputContext alloc] initWithClient: (id<NSTextInputClient>) text] autorelease];
    [input setAcceptsGlyphInfo: YES];
    CHECK([input acceptsGlyphInfo]);
    if (@available(macOS 10.15, *)) {
        [input textInputClientDidUpdateSelection];
        [input textInputClientWillStartScrollingOrZooming];
        [input textInputClientDidScroll];
        [input textInputClientDidEndScrollingOrZooming];
        NSTextCheckingController *checking = [text textCheckingController];
        [checking setSpellCheckerDocumentTag: 37];
        CHECK([checking spellCheckerDocumentTag] == 37);
        [checking checkTextInRange: NSMakeRange(0, 0) types: (NSTextCheckingTypes) NSTextCheckingTypeSpelling options: nil];
        [checking checkTextInDocument: nil];
        [checking checkTextInSelection: nil];
        [checking insertedTextInRange: NSMakeRange(0, 0)];
        [checking didChangeTextInRange: NSMakeRange(0, 0)];
        [checking considerTextCheckingForRange: NSMakeRange(NSNotFound, 1)];
        [checking didChangeSelectedRange];
        [checking updateCandidates];
        [text setString: @"Helo wrld good"];
        test_quirk_text_checking_menu(checking);
        test_quirk_annotated_substring(text);
        CHECK([checking validAnnotations] != nil);
    }

    NSPopover *popover = [[[NSPopover alloc] init] autorelease];
    CHECK(![popover isDetached]);
    if ([popover respondsToSelector: @selector(setHasFullSizeContent:)]) {
        [popover setHasFullSizeContent: YES];
        CHECK([popover hasFullSizeContent] && ![popover isShown]);
        NSViewController *controller = [[[NSViewController alloc] init] autorelease];
        [controller setView: [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 50, 50)] autorelease]];
        [popover setContentViewController: controller];
        CHECK(raises(NSInvalidArgumentException, showBelowStrayItem, popover)); // documented
    }

    NSWindowTab *tab = [[[NSWindowTab alloc] init] autorelease];
    [tab setTitle: @"Tab"];
    NSAttributedString *richTitle = [[[NSAttributedString alloc] initWithString: @"Rich"] autorelease];
    [tab setAttributedTitle: richTitle];
    [tab setToolTip: @"Help"];
    NSView *accessory = [[[NSView alloc] initWithFrame: NSZeroRect] autorelease];
    [tab setAccessoryView: accessory];
    CHECK([[tab title] length] && [[tab attributedTitle] isEqual: richTitle]);
    CHECK([[tab toolTip] isEqualToString: @"Help"] && [tab accessoryView] == accessory);
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];
    testSlider();
    testLevelIndicator();
    testPathAndSearch();
    testColorProgressAndSegmented();
    testEventsAndGestures();
    testLayerAndGL();
    testTextAndWindows();
    testWindowTab();
    testProgressThread();
    test_quirk_level_indicator_default_colors();
    test_quirk_path_items();
    test_quirk_color_well_sizes();
    test_quirk_gesture_defaults();
    test_quirk_alignment_filter();
    test_quirk_corner_curve_factor();
    test_quirk_layer_hit_test();
    test_quirk_pixel_format_attributes();
    test_quirk_preview_item_providers();
    [pool drain];
    if (failures != 0) {
        printf("FAIL: %u checks\n", failures);
        return 1;
    }
    puts("PASS: AppKit controls and QuartzCore properties");
    return 0;
}
