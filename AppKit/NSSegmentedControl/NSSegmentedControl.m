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

#import <AppKit/NSSegmentedCell.h>
#import <AppKit/NSSegmentedControl.h>
#import <AppKit/NSApplication.h>
#import <AppKit/NSColor.h>
#import <AppKit/NSEvent.h>

@interface NSSegmentedCell (PrivateToControlView)
- (void) _wasDrawnWithFrame: (NSRect) cellFrame inView: (NSView *) controlView;
@end

#import <AppKit/NSUserInterfaceCompressionOptions.h>

@interface NSSegmentedCell (SegmentCompression)
- (void) _setCompressionOptions: (NSUserInterfaceCompressionOptions *) options;
- (NSUserInterfaceCompressionOptions *) _compressionOptions;
@end

@implementation NSSegmentedControl

// springLoaded and its accessors (at the end of this file) keep their state in the extra ivars of NSControl; the ivar the
// compiler would synthesize, _springLoaded, would clash with the one there.
@dynamic springLoaded;

// See -[NSControl canBecomeKeyView].
- (BOOL) _tabsOnlyWithFullKeyboardAccess {
    return YES;
}

- (NSControlBorderShape) borderShape
{
    @synchronized(self) {
        return NS_EXTRA(NSControl, self)->_borderShape;
    }
}

- (void) setBorderShape: (NSControlBorderShape) value
{
    @synchronized(self) {
        NS_EXTRA(NSControl, self)->_borderShape = value;
    }
}

// The distribution is stored and read back; it does not change how the segments are laid out yet (every value
// draws like the default). The public header documents the default as NSSegmentDistributionFill on 10.13 (a new
// control answers it on macOS 26.7.3 and 10.14.4), so the stored number is the distribution minus Fill: a control
// whose extra state was never written answers the default.
// Test: tests/appkit-segmented-control-distribution.m
- (NSSegmentDistribution) segmentDistribution
{
    @synchronized(self) {
        return (NSSegmentDistribution) (NS_EXTRA(NSControl, self)->_segmentDistributionFromFill + NSSegmentDistributionFill);
    }
}

- (void) setSegmentDistribution: (NSSegmentDistribution) value
{
    @synchronized(self) {
        NS_EXTRA(NSControl, self)->_segmentDistributionFromFill = value - NSSegmentDistributionFill;
    }
}

// GUESS from the selector name (observed at run time on NSSegmentedControl): private toolbar
// appearance scalar, stored and read back in NSControl's extra state; default 0.
- (NSInteger) toolbarAppearance
{
    @synchronized(self) {
        return NS_EXTRA(NSControl, self)->_toolbarAppearance;
    }
}

- (void) setToolbarAppearance: (NSInteger) value
{
    @synchronized(self) {
        NS_EXTRA(NSControl, self)->_toolbarAppearance = value;
    }
}

// Operated at once: the click that activates the window is delivered to it
// (see -[NSWindow sendEvent:]).
- (BOOL) acceptsFirstMouse: (NSEvent *) event {
    return YES;
}
// With full keyboard access on, the left and right arrows select a segment of a focused control that selects one, and
// send the action; otherwise they go up the responder chain. The NSSegmentedControl reference page says that with Full
// Keyboard Access the keyboard moves between and selects segments; which keys do it is Darling's choice.
// Limit: momentary and select-any controls need a key segment apart from the selection, which is not kept yet.
- (void) keyDown: (NSEvent *) event {
    NSString *characters = [event charactersIgnoringModifiers];
    unichar key = [characters length] == 1 ? [characters characterAtIndex: 0] : 0;
    NSUInteger modifiers = NSShiftKeyMask | NSControlKeyMask | NSAlternateKeyMask | NSCommandKeyMask;

    if ((key != NSLeftArrowFunctionKey && key != NSRightArrowFunctionKey) || ([event modifierFlags] & modifiers) != 0 ||
        [self trackingMode] != NSSegmentSwitchTrackingSelectOne || ![self isEnabled] ||
        ![NSApp isFullKeyboardAccessEnabled]) {
        [super keyDown: event];
        return;
    }

    NSInteger before = [self selectedSegment];

    if (key == NSRightArrowFunctionKey)
        [_cell makeNextSegmentKey];
    else
        [_cell makePreviousSegmentKey];
    if ([self selectedSegment] != before)
        [self sendAction: [self action] to: [self target]];
}

+ (Class) cellClass {
    Class registered = [self _registeredCellClassUpTo: [NSSegmentedControl class]];
    return registered != Nil ? registered : [NSSegmentedCell class];
}

// Segmented controls are flipped views on macOS 10.14.4 and 26.7.3.
- (BOOL) isFlipped {
    return YES;
}

// The new control of the two constructors: one segment per item, tagged with its index. The caller fills the segments
// and sizes the control to fit them. Observed on macOS 10.14.4 and 27.3.
// Test: tests/appkit-segmented-control-constructors.m
+ (instancetype) _controlWithSegmentCount: (NSInteger) count
                             trackingMode: (NSSegmentSwitchTracking) trackingMode
                                   target: (id) target
                                   action: (SEL) action {
    NSSegmentedControl *control = [[[self alloc] initWithFrame: NSZeroRect] autorelease];

    [control setSegmentCount: count];
    [control setTrackingMode: trackingMode];
    [control setTarget: target];
    [control setAction: action];
    for (NSInteger i = 0; i < count; i++)
        [control setTag: i forSegment: i];
    return control;
}

+ (instancetype) segmentedControlWithLabels: (NSArray *) labels
                               trackingMode: (NSSegmentSwitchTracking) trackingMode
                                     target: (id) target
                                     action: (SEL) action {
    NSInteger count = [labels count];
    NSSegmentedControl *control = [self _controlWithSegmentCount: count
                                                    trackingMode: trackingMode
                                                          target: target
                                                          action: action];

    for (NSInteger i = 0; i < count; i++) {
        [control setLabel: [[[labels objectAtIndex: i] copy] autorelease] forSegment: i];
        [control setImageScaling: NSImageScaleNone forSegment: i];
    }
    if (count > 0)
        [control sizeToFit];
    return control;
}

+ (instancetype) segmentedControlWithImages: (NSArray *) images
                               trackingMode: (NSSegmentSwitchTracking) trackingMode
                                     target: (id) target
                                     action: (SEL) action {
    NSInteger count = [images count];
    NSSegmentedControl *control = [self _controlWithSegmentCount: count
                                                    trackingMode: trackingMode
                                                          target: target
                                                          action: action];

    for (NSInteger i = 0; i < count; i++) {
        [control setImage: [images objectAtIndex: i] forSegment: i];
        [control setImageScaling: NSImageScaleProportionallyDown forSegment: i];
    }
    if (count > 0)
        [control sizeToFit];
    return control;
}

// An NSArchiver archive of a segmented control has four more ints after the control part (unused).
- initWithCoder: (NSCoder *) coder {
    if ((self = [super initWithCoder: coder]) != nil && ![coder allowsKeyedCoding]) {
        int unused[4];

        [coder decodeValuesOfObjCTypes: "iiii", &unused[0], &unused[1], &unused[2], &unused[3]];
    }
    return self;
}

- (NSInteger) segmentCount {
    return [_cell segmentCount];
}

- (NSSegmentStyle) segmentStyle {
    return [_cell segmentStyle];
}

- (NSSegmentSwitchTracking) trackingMode {
    return [_cell trackingMode];
}

- (NSInteger) tagForSegment: (NSInteger) segment {
    return [_cell tagForSegment: segment];
}

- (NSImage *) imageForSegment: (NSInteger) segment {
    return [_cell imageForSegment: segment];
}

- (BOOL) isEnabledForSegment: (NSInteger) segment {
    return [_cell isEnabledForSegment: segment];
}

- (NSString *) labelForSegment: (NSInteger) segment {
    return [_cell labelForSegment: segment];
}

- (NSMenu *) menuForSegment: (NSInteger) segment {
    return [_cell menuForSegment: segment];
}

// The documentation gives the two methods (macOS 10.13) a signature and nothing more. Observed on macOS 26.7.3 and
// 10.14.4 (x86_64 and i386), probe p769.m of batch 12a in mac-probes/cristim: the default is NO, a segment index out
// of range raises NSRangeException, a menu on the segment neither sets nor clears it, a segment added later starts
// from NO, and the archive carries it (NSSegmentItemShowMenuIndicator, see NSSegmentItem). The indicator is only
// stored, nothing is drawn.
- (BOOL) showsMenuIndicatorForSegment: (NSInteger) segment {
    return [_cell showsMenuIndicatorForSegment: segment];
}

- (void) setShowsMenuIndicator: (BOOL) showsMenuIndicator forSegment: (NSInteger) segment {
    [_cell setShowsMenuIndicator: showsMenuIndicator forSegment: segment];
}

- (NSTextAlignment) alignmentForSegment: (NSInteger) segment {
    return [_cell alignmentForSegment: segment];
}

- (NSString *) toolTipForSegment: (NSInteger) segment {
    return [_cell toolTipForSegment: segment];
}

- (CGFloat) widthForSegment: (NSInteger) segment {
    return [_cell widthForSegment: segment];
}

- (NSImageScaling) imageScalingForSegment: (NSInteger) segment {
    return [_cell imageScalingForSegment: segment];
}

- (NSInteger) indexOfSelectedItem {
    return [self selectedSegment];
}

- (double) doubleValueForSelectedSegment {
    if ([self trackingMode] != NSSegmentSwitchTrackingMomentaryAccelerator)
        [NSException raise: NSGenericException
                    format: @"The tracking mode of %@ is not NSSegmentSwitchTrackingMomentaryAccelerator", self];
    // No pointing device here reports a pressure.
    return 0;
}

- (NSUserInterfaceCompressionOptions *) activeCompressionOptions {
    return [(NSSegmentedCell *) [self cell] _compressionOptions];
}

static NSUserInterfaceCompressionOptions *supportedCompressionOptions(void) {
    return [[NSUserInterfaceCompressionOptions hideImagesOption]
                optionsByAddingOptions: [NSUserInterfaceCompressionOptions hideTextOption]];
}

- (void) compressWithPrioritizedCompressionOptions: (NSArray *) options {
    NSUserInterfaceCompressionOptions *active = [[[NSUserInterfaceCompressionOptions alloc] init] autorelease];
    NSSegmentedCell *cell = [self cell];
    NSUserInterfaceCompressionOptions *supported = supportedCompressionOptions();
    // An empty set after this call, also when everything fits; nil before the first one.
    [cell _setCompressionOptions: active];
    CGFloat available = NSWidth([self bounds]);

    for (NSUserInterfaceCompressionOptions *option in options) {
        if ([cell cellSize].width <= available)
            break;

        // The strip can hide images and labels. It does not expose a parallel set of reduced bezel metrics.
        if ([supported containsOptions: option]) {
            active = [active optionsByAddingOptions: option];
            [cell _setCompressionOptions: active];
        }
    }
    [self invalidateIntrinsicContentSize];
    [self setNeedsDisplay: YES];
}

- (NSSize) minimumSizeWithPrioritizedCompressionOptions: (NSArray *) options {
    NSSegmentedCell *cell = [self cell];
    NSUserInterfaceCompressionOptions *active = [[[NSUserInterfaceCompressionOptions alloc] init] autorelease];
    NSUserInterfaceCompressionOptions *supported = supportedCompressionOptions();
    for (NSUserInterfaceCompressionOptions *option in options) {
        if ([supported containsOptions: option])
            active = [active optionsByAddingOptions: option];
    }

    NSUserInterfaceCompressionOptions *previous = [[cell _compressionOptions] retain];
    NSSize size;
    @try {
        [cell _setCompressionOptions: active];
        size = [cell cellSize];
    } @finally {
        [cell _setCompressionOptions: previous];
        [previous release];
    }
    return size;
}

- (NSInteger) selectedSegment {
    return [_cell selectedSegment];
}

- (BOOL) isSelectedForSegment: (NSInteger) segment {
    return [_cell isSelectedForSegment: segment];
}

- (void) setSegmentCount: (NSInteger) count {
    [_cell setSegmentCount: count];
}

- (void) setSegmentStyle: (NSSegmentStyle) value {
    [_cell setSegmentStyle: value];
    [self setNeedsDisplay: YES];
}

- (void) setTrackingMode: (NSSegmentSwitchTracking) trackingMode {
    [_cell setTrackingMode: trackingMode];
}

- (void) setTag: (NSInteger) tag forSegment: (NSInteger) segment {
    [_cell setTag: tag forSegment: segment];
}

- (void) setImage: (NSImage *) image forSegment: (NSInteger) segment {
    [_cell setImage: image forSegment: segment];
    [self setNeedsDisplay: YES];
}

- (void) setEnabled: (BOOL) enabled forSegment: (NSInteger) segment {
    [_cell setEnabled: enabled forSegment: segment];
    [self setNeedsDisplay: YES];
}

- (void) setLabel: (NSString *) label forSegment: (NSInteger) segment {
    [_cell setLabel: label forSegment: segment];
    [self setNeedsDisplay: YES];
}

- (void) setMenu: (NSMenu *) menu forSegment: (NSInteger) segment {
    [_cell setMenu: menu forSegment: segment];
}

- (void) setToolTip: (NSString *) string forSegment: (NSInteger) segment {
    [_cell setToolTip: string forSegment: segment];
}

// Not in the public headers or documentation: Mail sends the setter to a control in the toolbar of a new message.
// Inferred from the name: one accessibility identifier for each segment. It is only stored.
- (void) setAccessibilityIdentifier: (NSString *) identifier forSegment: (NSInteger) segment {
    [(id) _cell setAccessibilityIdentifier: identifier forSegment: segment];
}

- (NSString *) accessibilityIdentifierForSegment: (NSInteger) segment {
    return [(id) _cell accessibilityIdentifierForSegment: segment];
}

// GUESS from the selector name (observed at run time on NSSegmentedControl): one array of
// accessibility user input labels per segment; stored only.
- (void) setAccessibilityUserInputLabels: (NSArray *) labels forSegment: (NSInteger) segment {
    [(id) _cell setAccessibilityUserInputLabels: labels forSegment: segment];
}

- (NSArray *) accessibilityUserInputLabelsForSegment: (NSInteger) segment {
    return [(id) _cell accessibilityUserInputLabelsForSegment: segment];
}

- (void) setWidth: (CGFloat) width forSegment: (NSInteger) segment {
    [_cell setWidth: width forSegment: segment];
    [self setNeedsDisplay: YES];
}

- (void) setAlignment: (NSTextAlignment) alignment forSegment: (NSInteger) segment {
    [_cell setAlignment: alignment forSegment: segment];
    [self setNeedsDisplay: YES];
}

- (void) setImageScaling: (NSImageScaling) value
              forSegment: (NSInteger) segment
{
    [_cell setImageScaling: value forSegment: segment];
    [self setNeedsDisplay: YES];
}

- (BOOL) selectSegmentWithTag: (NSInteger) tag {
    BOOL result = [_cell selectSegmentWithTag: tag];

    [self setNeedsDisplay: YES];

    return result;
}

- (void) setSelected: (BOOL) flag forSegment: (NSInteger) segment {
    [_cell setSelected: flag forSegment: segment];
    [self setNeedsDisplay: YES];
}

- (void) setSelectedSegment: (NSInteger) segment {
    [_cell setSelectedSegment: segment];
    [self setNeedsDisplay: YES];
}

- (void) drawRect: (NSRect) rect {
    [super drawRect: rect];
    [_cell _wasDrawnWithFrame: [self bounds] inView: self];
}

@end

@implementation NSSegmentedControl (Bindings)
- (id) _cell {
    return _cell;
}

- (id) _selectedLabel {
    NSInteger selected = [_cell selectedSegment];

    return selected < 0 ? nil : [_cell labelForSegment: selected];
}

- (void) _setSelectedLabel: (id) label {
    int idx = [[_cell valueForKeyPath: @"segments.label"] indexOfObject: label];
    [_cell setSelectedSegment: idx];
    [self setNeedsDisplay: YES];
}

+ (NSSet *) keyPathsForValuesAffectingSelectedLabel {
    return [NSSet setWithObject: @"cell.selectedSegment"];
}

// selectedTag is implemented by NSControl - so no need for a fancy bindings
// version
- (NSInteger) selectedTag {
    NSInteger selectedSegment = [_cell selectedSegment];
    NSInteger tag = -1;
    if (selectedSegment != -1) {
        tag = [_cell tagForSegment: selectedSegment];
    }
    return tag;
}

- (void) _setSelectedTag: (NSInteger) tag {
    [_cell selectSegmentWithTag: tag];
    [self setNeedsDisplay: YES];
}

+ (NSSet *) keyPathsForValuesAffectingSelectedTag {
    return [NSSet setWithObject: @"cell.selectedSegment"];
}

- (NSInteger) _selectedIndex {
    return [_cell selectedSegment];
}

- (void) _setSelectedIndex: (NSInteger) idx {
    [_cell setSelectedSegment: idx];
    [self setNeedsDisplay: YES];
}

+ (NSSet *) keyPathsForValuesAffectingSelectedIndex {
    return [NSSet setWithObject: @"cell.selectedSegment"];
}

// QUIRK: spring loading is stored only; nothing highlights or activates a segment during a drag.
- (BOOL) isSpringLoaded
{
    @synchronized(self) {
        return NS_EXTRA(NSControl, self)->_springLoaded;
    }
}

- (void) setSpringLoaded: (BOOL) springLoaded
{
    @synchronized(self) {
        NS_EXTRA(NSControl, self)->_springLoaded = springLoaded;
    }
}

// QUIRK: the color is stored and read back (copied, nil by default as the documented optional type suggests); the
// selected segment's bezel is not drawn with it yet.
- (NSColor *) selectedSegmentBezelColor
{
    @synchronized(self) {
        return [[NS_EXTRA(NSControl, self)->_bezelColorOfSelectedSegment retain] autorelease];
    }
}

- (void) setSelectedSegmentBezelColor: (NSColor *) color
{
    color = [color copy];
    NSColor *old;
    @synchronized(self) {
        old = NS_EXTRA(NSControl, self)->_bezelColorOfSelectedSegment;
        NS_EXTRA(NSControl, self)->_bezelColorOfSelectedSegment = color;
    }
    [old release];
}

@end
