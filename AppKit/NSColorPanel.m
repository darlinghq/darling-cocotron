/* Copyright (c) 2006-2007 Christopher J. W. Lloyd <cjwl@objc.net>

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

#import <AppKit/AppKit.h>
#import <AppKit/NSColorPickerColorList.h>
#import <AppKit/NSColorPickerSliders.h>
#import <AppKit/NSColorPickerWheel.h>
#import <AppKit/NSRaise.h>
#import <objc/runtime.h>

NSString *const NSColorPanelColorDidChangeNotification =
        @"NSColorPanelColorDidChangeNotification";

@interface NSColorPicker (PrivateInterface)

- (void) setColor: (NSColor *) color;

@end

@implementation NSColorPanel

static NSColorPanel *_colorPanel = nil;
static NSUInteger _pickerMask = 0;
static NSColorPanelMode _initialPickerMode = NSWheelModeColorPanel;
static BOOL _hasInitialPickerMode = NO;

// The smallest content in which every control of the color pickers is whole: the grayscale swatches need the
// width and the CMYK sliders the height.
static const NSSize smallestContentSize = {214, 320};

// Where the area of the color pickers ends above the bottom of the panel: above the opacity controls, or, when
// those are hidden, just above the bottom.
static const CGFloat pickerAreaBottomWithOpacity = 47, pickerAreaBottom = 8;

+ (void) setColorPanel: (NSColorPanel *) colorPanel {
    [_colorPanel release];
    _colorPanel = [colorPanel retain];
}

+ (BOOL) sharedColorPanelExists {
    return (_colorPanel != nil) ? YES : NO;
}

+ (NSColorPanel *) sharedColorPanel {
    if (_colorPanel == nil) {
        if (![NSBundle loadNibNamed: @"NSColorPanel" owner: self])
            NSLog(@"Cannot load NSColorPanel.nib");

        if (![_colorPanel setFrameUsingName: @"NSColorPanel"])
            [_colorPanel center];

        [_colorPanel setFrameAutosaveName: @"NSColorPanel"];

        // a saved frame may be smaller than the panel can be resized to
        NSSize size = [[_colorPanel contentView] frame].size;
        NSSize least = [_colorPanel contentMinSize];
        if (size.width < least.width || size.height < least.height)
            [_colorPanel setContentSize: NSMakeSize(MAX(size.width, least.width), MAX(size.height, least.height))];
    }

    return _colorPanel;
}

+ (void) setPickerMask: (NSUInteger) mask {
    if (_colorPanel == nil) // only works if color panel is not yet created
        _pickerMask = mask;
}

+ (void) setPickerMode: (NSColorPanelMode) mode {
    if (_colorPanel == nil) {
        _initialPickerMode = mode;
        _hasInitialPickerMode = YES;
    }
}

+ (BOOL) dragColor: (NSColor *) color
         withEvent: (NSEvent *) event
          fromView: (NSView *) view
{
    NSPasteboard *pboard = [NSPasteboard pasteboardWithName: NSDragPboard];
    NSSize size = NSMakeSize(12, 12);
    NSImage *image = [[[NSImage alloc] initWithSize: size] autorelease];

    [image setCachedSeparately: YES];
    [image lockFocus];
    [color drawSwatchInRect: NSMakeRect(0, 0, 12, 12)];
    [image unlockFocus];

    [pboard declareTypes: [NSArray arrayWithObject: NSColorPboardType]
                   owner: nil];
    [color writeToPasteboard: pboard];

    [view dragImage: image
                    at: NSMakePoint(0, 0)
                offset: NSMakeSize(0, 0)
                 event: event
            pasteboard: pboard
                source: view
             slideBack: YES];
    return YES;
}

- (void) _tilePickerArea {
    NSRect frame = [colorPickerView frame];
    CGFloat bottom = [[self accessoryView] frame].size.height +
                     (_showsAlpha ? pickerAreaBottomWithOpacity : pickerAreaBottom);
    CGFloat top = NSMaxY(frame);

    frame.origin.y = bottom;
    frame.size.height = top - bottom;
    [colorPickerView setFrame: frame];
}

- (void) swapInNewView: sender {
    NSColorPicker<NSColorPickingCustom> *chosenColorPicker =
            [_colorPickers objectAtIndex: [sender selectedTag]];
    NSView *newView;

    newView = [chosenColorPicker provideNewView: YES];

    if (currentColorPickerView != newView) {
        [[sender selectedCell]
                setImage: [chosenColorPicker provideNewButtonImage]];

        if (currentColorPickerView != nil)
            [newView setFrame: [currentColorPickerView frame]];
        else
            [newView setFrame: [colorPickerView bounds]];

        [currentColorPickerView retain];
        [currentColorPickerView removeFromSuperview];

        [colorPickerView addSubview: newView];
        // [splitView adjustSubviews];
        currentColorPickerView = [newView retain];
    }

    NSColorPanelMode pickerMode = [chosenColorPicker currentMode];
    if (pickerMode != NSColorPanelModeNone)
        _mode = (int) pickerMode;
}

- (void) awakeFromNib {
    // time to load the color pickers. theoretically we should be searching all
    // the /Library/ColorPickers out there, but...
    NSArray *colorPickersClassArray =
            [NSArray arrayWithObjects: [NSColorPickerWheel class],
                                       [NSColorPickerSliders class],
#if 1
                                       // Disabled to see if it fixes a nib
                                       // instantiation issue
                                       [NSColorPickerColorList class],
#endif
                                       nil];
    NSUInteger i, count = [colorPickersClassArray count];

    [colorWell setBordered: NO];

    [self setContentMinSize: smallestContentSize];
    [self setMinSize: [self frameRectForContentRect: (NSRect) {NSZeroPoint, smallestContentSize}].size];

    // The nib makes the area of the color pickers a box, which is here a plain container: the picker views
    // take all of it, not what a box leaves inside its margins and below its title.
    if ([colorPickerView isKindOfClass: [NSBox class]]) {
        NSBox *area = (NSBox *) colorPickerView;

        [area setTitlePosition: NSNoTitle];
        [area setBorderType: NSNoBorder];
        [area setContentViewMargins: NSZeroSize];
        [area setTransparent: YES];
    }

    [self _tilePickerArea];

    _colorPickers = [[NSMutableArray alloc] init];
    [colorPickersMatrix renewRows: 1 columns: count];

    for (i = 0; i < count; i++) {
        Class colorPickerClass = [colorPickersClassArray objectAtIndex: i];
        NSColorPicker *newPicker = [[[colorPickerClass alloc]
                initWithPickerMask: _pickerMask
                        colorPanel: self] autorelease];
        NSCell *cell = [colorPickersMatrix cellAtRow: 0 column: i];

        [_colorPickers addObject: newPicker];

        [cell setImage: [newPicker provideNewButtonImage]];
        [cell setTag: i];
        [cell setTarget: self];
        [cell setAction: @selector(swapInNewView:)];
    }

    [colorPickersMatrix selectCellAtRow: 0 column: 0];
    [self swapInNewView: colorPickersMatrix];
    _mode = NSWheelModeColorPanel;
    if (_hasInitialPickerMode)
        [self setMode: _initialPickerMode];

    [opacityTitle setHidden: YES];
    [opacitySlider setHidden: YES];
    [opacityTextField setHidden: YES];
    [opacityPercentLabel setHidden: YES];
    [opacitySlider setTarget: self];
    [opacitySlider setAction: @selector(_alphaChanged:)];
    [opacityTextField setTarget: self];
    [opacityTextField setAction: @selector(_alphaChanged:)];
}

- (NSColor *) color {
    return [colorWell color];
}

- (CGFloat) alpha {
    return _showsAlpha ? MIN(MAX(0.0, [opacitySlider floatValue] / 100.0), 1.0)
                       : 1.0f;
}

- (NSColorPanelMode) mode {
    return _mode;
}

- (BOOL) showsAlpha {
    return _showsAlpha;
}

- (BOOL) isContinuous {
    return _continuous;
}

static const char accessoryViewKey;
// The minimum sizes the panel had before it got an accessory view
static const char sizeLimitsKey;

- (NSView *) accessoryView {
    return objc_getAssociatedObject(self, &accessoryViewKey);
}

- (void) setColorButtonClicked: sender {
    [NSApp sendAction: _action to: _target from: self];
}

- (NSColorPicker *) _selectedColorPicker {
    int index = [colorPickersMatrix selectedTag];
    NSColorPicker *picker = [_colorPickers objectAtIndex: index];
    return picker;
}

- (void) setColor: (NSColor *) color {
    // macOS announces no change for the color it has (hosted run 53091982784).
    NSColor *old = [colorWell color];
    BOOL changed = old != color && ![old isEqual: color];

    [colorWell setColor: color];
    [self setColorButtonClicked: nil];

    NSColorPicker *picker = [self _selectedColorPicker];
    if ([picker respondsToSelector: @selector(setColor:)]) {
        [picker setColor: color];
    }
    CGFloat alpha = [color alphaComponent];
    [opacitySlider setFloatValue: alpha * 100.f];
    [opacityTextField setFloatValue: alpha * 100.f];

    if (!changed)
        return;

    [[NSNotificationQueue defaultQueue]
            enqueueNotification:
                    [NSNotification
                            notificationWithName:
                                    NSColorPanelColorDidChangeNotification
                                          object: self]
                   postingStyle: NSPostNow
                   coalesceMask: NSNotificationCoalescingOnName
                       forModes: nil];
}

- (void) setMode: (NSColorPanelMode) mode {
    NSUInteger i, count = [_colorPickers count];
    for (i = 0; i < count; i++) {
        NSColorPicker *picker = [_colorPickers objectAtIndex: i];
        if ([picker supportsMode: mode]) {
            [colorPickersMatrix selectCellAtRow: 0 column: i];
            [self swapInNewView: colorPickersMatrix];
            [picker setMode: mode];
            _mode = (int) mode;
            break;
        }
    }
}

- (void) setShowsAlpha: (BOOL) flag {
    _showsAlpha = flag;
    [opacityTitle setHidden: _showsAlpha ? NO : YES];
    [opacitySlider setHidden: _showsAlpha ? NO : YES];
    [opacityTextField setHidden: _showsAlpha ? NO : YES];
    [opacityPercentLabel setHidden: _showsAlpha ? NO : YES];
    [self _tilePickerArea];

    if (_showsAlpha) {
        // Update the controls!
        NSColor *color = [self color];
        CGFloat alpha = [color alphaComponent];
        [opacitySlider setFloatValue: alpha * 100.f];
        [opacityTextField setFloatValue: alpha * 100.f];
    }
}

- (void) setContinuous: (BOOL) flag {
    _continuous = flag;
}

// The panel grows by the height of the view and shows it below the color pickers, at the bottom; the panel's
// top edge, and the position of what it holds, stay where they are on the screen and in the window.
- (void) _growByHeight: (CGFloat) delta excluding: (NSView *) accessory {
    NSView *content = [self contentView];
    NSRect frame = [self frame];
    BOOL resizes = [content autoresizesSubviews];

    frame.size.height += delta;
    frame.origin.y -= delta;
    [content setAutoresizesSubviews: NO];
    [self setFrame: frame display: NO];
    for (NSView *subview in [content subviews]) {
        if (subview != accessory) {
            NSPoint origin = [subview frame].origin;

            [subview setFrameOrigin: NSMakePoint(origin.x, origin.y + delta)];
        }
    }
    [content setAutoresizesSubviews: resizes];
}

- (void) setAccessoryView: (NSView *) view {
    NSView *previous = [self accessoryView];

    if (view == previous)
        return;
    if (previous != nil) {
        CGFloat height = [previous frame].size.height;

        [previous removeFromSuperview];

        NSArray *limits = objc_getAssociatedObject(self, &sizeLimitsKey);
        [self setMinSize: [[limits objectAtIndex: 0] sizeValue]];
        [self setContentMinSize: [[limits objectAtIndex: 1] sizeValue]];
        [self _growByHeight: -height excluding: nil];
    }
    objc_setAssociatedObject(self, &accessoryViewKey, view, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (view != nil) {
        NSView *content = [self contentView];
        NSRect frame = [view frame];
        NSSize minSize = [self minSize];
        NSSize contentMinSize = [self contentMinSize];
        CGFloat missing = frame.size.width - [content bounds].size.width;

        objc_setAssociatedObject(self, &sizeLimitsKey,
                                 [NSArray arrayWithObjects: [NSValue valueWithSize: minSize],
                                                            [NSValue valueWithSize: contentMinSize], nil],
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);

        // The panel is never too small for the view: not now, and not when the user resizes it.
        if (missing > 0) {
            NSRect panelFrame = [self frame];

            panelFrame.size.width += missing;
            [self setFrame: panelFrame display: NO];
        }
        [self _growByHeight: frame.size.height excluding: nil];
        [self setMinSize: NSMakeSize(MAX(minSize.width, frame.size.width), minSize.height + frame.size.height)];
        [self setContentMinSize: NSMakeSize(MAX(contentMinSize.width, frame.size.width),
                                            contentMinSize.height + frame.size.height)];
        CGFloat width = [content bounds].size.width;
        frame.origin = NSMakePoint(MAX(0.0, (width - frame.size.width) / 2.0), 0.0);
        [view setFrame: frame];
        [view setAutoresizingMask: NSViewMinXMargin | NSViewMaxXMargin | NSViewMaxYMargin];
        [content addSubview: view];
    }
    [self _tilePickerArea];
}

- (void) setAction: (SEL) action {
    _action = action;
}

- (void) setTarget: target {
    _target = target;
}

- (void) attachColorList: (NSColorList *) colorList {
    NSUInteger i, count;

    if (colorList == nil)
        return;

    count = [_colorPickers count];
    for (i = 0; i < count; i++) {
        id picker = [_colorPickers objectAtIndex: i];

        if ([picker respondsToSelector: @selector(attachColorList:)])
            [picker attachColorList: colorList];
    }
}

- (void) detachColorList: (NSColorList *) colorList {
    NSUInteger i, count;

    if (colorList == nil)
        return;

    count = [_colorPickers count];
    for (i = 0; i < count; i++) {
        id picker = [_colorPickers objectAtIndex: i];

        if ([picker respondsToSelector: @selector(detachColorList:)])
            [picker detachColorList: colorList];
    }
}

- (void) _alphaChanged: sender {
    CGFloat alpha = MIN(MAX(0.0, [sender floatValue] / 100.0), 1.0);
    NSColor *color = [[self color] colorWithAlphaComponent: alpha];

    if (sender == opacitySlider) {
        [opacityTextField setFloatValue: [sender floatValue]];
    } else {
        [opacitySlider setFloatValue: [sender floatValue]];
    }
    [self setColor: color];
}

// The color pickers stay within the standard range; the value is only kept.
// QUIRK: 0 until it is set, and a value below 1 is ignored. Not documented.
// Evidence: black-box observation on macOS 26.7.3 and 27.3 (tier 2).
// Test: tests/appkit-panel-and-print-settings.m (test_quirk_maximum_linear_exposure)
- (CGFloat) maximumLinearExposure {
    return [objc_getAssociatedObject(self, @selector(maximumLinearExposure)) doubleValue];
}

- (void) setMaximumLinearExposure: (CGFloat) value {
    if (value >= 1)
        objc_setAssociatedObject(self, @selector(maximumLinearExposure),
                [NSNumber numberWithDouble: value], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

@end
