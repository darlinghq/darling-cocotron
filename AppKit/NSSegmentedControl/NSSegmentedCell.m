/* Copyright (c) 2006-2007 Christopher J. W. Lloyd, 2008 Johannes Fortmann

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

#import <objc/runtime.h>
#import "../NSImage+TemplateDrawing.h"
#import "NSSegmentItem.h"
#import <AppKit/NSButtonCell.h>
#import <AppKit/NSGraphicsStyle.h>
#import <AppKit/NSPopUpWindow.h>
#import <AppKit/NSGraphics.h>
#import <AppKit/NSAppearance.h>
#import <AppKit/NSWindow.h>
#import <AppKit/NSRaise.h>
#import <AppKit/NSSegmentedCell.h>
#import <AppKit/NSUserInterfaceCompressionOptions.h>
#import <AppKit/NSAccessibility.h>
#import <AppKit/NSAccessibilityElement.h>

@interface NSSegmentedCell (Private)
- (NSInteger) _segmentForPoint: (NSPoint) point inFrame: (NSRect) frame;
- (void) _recomputeSegmentWidths;
- (NSButtonCell *) _cellForSegment: (NSInteger) segment;
- (void) _updateAccessibilityLabelForSegment: (NSInteger) segment;
// Used before its definition: GCC, which builds the PowerPC slice, has to know the return type.
- (NSRect) rectForSegment: (NSInteger) segment inFrame: (NSRect) frame;
@end

@implementation NSSegmentedCell

// The accelerator is a momentary segment that also tells how hard it is pressed.
static BOOL isMomentary(NSSegmentSwitchTracking mode) {
    return mode == NSSegmentSwitchTrackingMomentary || mode == NSSegmentSwitchTrackingMomentaryAccelerator;
}

static void initSegmentedCellState(NSSegmentedCell *self) {
    self->_segments = [[NSMutableArray arrayWithCapacity: 5] retain];
    self->_selectedSegment = NSNotFound;                    // initially empty
    self->_trackingMode = NSSegmentSwitchTrackingSelectOne; // default
}

// Keyed only: NSCell raises for any other coder.
- (void) encodeWithCoder: (NSCoder *) coder {
    [super encodeWithCoder: coder];
    [coder encodeObject: _segments forKey: @"NSSegmentImages"];
    if (_selectedSegment != NSNotFound)
        [coder encodeInt: (int) _selectedSegment forKey: @"NSSelectedSegment"];
    [coder encodeInt: (int) _trackingMode forKey: @"NSTrackingMode"];
    [coder encodeInt: (int) _style forKey: @"DarlingSegmentStyle"];
}

// For manually created segment cells. Like -[NSCell init], this does not go through
// -initImageCell: or -initTextCell:.
- (id) init {
    if ((self = [super init]))
        initSegmentedCellState(self);
    return self;
}

- (id) initImageCell: (NSImage *) image {
    if ((self = [super initImageCell: image]))
        initSegmentedCellState(self);
    return self;
}

- (id) initTextCell: (NSString *) str {
    return [self initImageCell: nil];
}

// For nib created segment cells
- (id) initWithCoder: (NSCoder *) coder {
    [super initWithCoder: coder];

    if (![coder allowsKeyedCoding]) {
        // The segment items, the selected segment (-1 for none), a flag word whose bit 30
        // means momentary and bit 29 select-any tracking, and four unused ints.
        id items = nil;
        int selected, flags, unused[4];

        [coder decodeValuesOfObjCTypes: "@iiiiii", &items, &selected, &flags, &unused[0], &unused[1], &unused[2],
                                        &unused[3]];
        _segments = [items isKindOfClass: [NSArray class]] ? [items mutableCopy] : [[NSMutableArray alloc] init];
        [items release];
        _selectedSegment = selected < 0 ? NSNotFound : selected;
        if ((unsigned) flags & 0x40000000u)
            _trackingMode = NSSegmentSwitchTrackingMomentary;
        else if ((unsigned) flags & 0x20000000u)
            _trackingMode = NSSegmentSwitchTrackingSelectAny;
        else
            _trackingMode = NSSegmentSwitchTrackingSelectOne;

        [self _recomputeSegmentWidths];
        return self;
    }

    _segments = [[coder decodeObjectForKey: @"NSSegmentImages"] retain];
    if (!_segments)
        _segments = [[NSMutableArray arrayWithCapacity: 5] retain];

    if ([coder containsValueForKey: @"NSSelectedSegment"])
        _selectedSegment = [coder decodeIntForKey: @"NSSelectedSegment"];
    else
        _selectedSegment = NSNotFound;

    _trackingMode = [coder decodeIntForKey: @"NSTrackingMode"];
    _style = [coder decodeIntForKey: @"DarlingSegmentStyle"];

    [self _recomputeSegmentWidths];

    return self;
}

// NSCell copies the ivars as they are; the copy needs arrays and segments of its own.
- (id) copyWithZone: (NSZone *) zone {
    NSSegmentedCell *copy = [super copyWithZone: zone];

    copy->_segments = [[NSMutableArray alloc] initWithCapacity: [_segments count]];
    for (NSSegmentItem *item in _segments) {
        NSSegmentItem *itemCopy = [item copyWithZone: zone];
        [copy->_segments addObject: itemCopy];
        [itemCopy release];
    }
    copy->_segmentComputedWidths = [_segmentComputedWidths mutableCopy];
    return copy;
}

- (void) dealloc {
    [_segments release];
    [_segmentComputedWidths release];
    [super dealloc];
}

- (NSInteger) segmentCount {
    return [_segments count];
}

- (NSSegmentStyle) segmentStyle {
    return _style;
}

- (NSSegmentSwitchTracking) trackingMode {
    return _trackingMode;
}

- (NSInteger) tagForSegment: (NSInteger) segment {
    return [[_segments objectAtIndex: segment] tag];
}

- (NSImage *) imageForSegment: (NSInteger) segment {
    return [[_segments objectAtIndex: segment] image];
}

- (BOOL) isEnabledForSegment: (NSInteger) segment {
    return [[_segments objectAtIndex: segment] isEnabled];
}

- (NSString *) labelForSegment: (NSInteger) segment {
    return [[_segments objectAtIndex: segment] label];
}

- (NSMenu *) menuForSegment: (NSInteger) segment {
    return [[_segments objectAtIndex: segment] menu];
}

- (BOOL) showsMenuIndicatorForSegment: (NSInteger) segment {
    return [[_segments objectAtIndex: segment] showsMenuIndicator];
}

// QUIRK: an index out of range reads as centered and setting it does nothing, without an exception. Evidence:
// black-box observation on macOS 26.7.3 (tier 2). Test: tests/appkit-segmented-control-alignment.m
- (NSTextAlignment) alignmentForSegment: (NSInteger) segment {
    if (segment < 0 || segment >= (NSInteger) [_segments count])
        return NSCenterTextAlignment;
    return [[_segments objectAtIndex: segment] alignment];
}

- (NSString *) toolTipForSegment: (NSInteger) segment {
    return [[_segments objectAtIndex: segment] toolTip];
}

- (CGFloat) widthForSegment: (NSInteger) segment {
    return [[_segments objectAtIndex: segment] width];
}

- (NSImageScaling) imageScalingForSegment: (NSInteger) segment {
    return [[_segments objectAtIndex: segment] imageScaling];
}

- (NSInteger) selectedSegment {

    if (_selectedSegment == NSNotFound) {
        int i, count = [_segments count];

        for (i = 0; i < count; i++)
            if ([[_segments objectAtIndex: i] isSelected])
                return i;
        return -1;
    }

    return _selectedSegment;
}

static char segmentCompressionKey;

- (NSUserInterfaceCompressionOptions *) _compressionOptions {
    return objc_getAssociatedObject(self, &segmentCompressionKey);
}

- (void) _setCompressionOptions: (NSUserInterfaceCompressionOptions *) options {
    objc_setAssociatedObject(self, &segmentCompressionKey, options, OBJC_ASSOCIATION_COPY_NONATOMIC);
    [self _recomputeSegmentWidths];
}

- (NSString *) _displayLabelForSegment: (NSSegmentItem *) segment {
    NSUserInterfaceCompressionOptions *options = [self _compressionOptions];
    return options != nil && [options containsOptions: [NSUserInterfaceCompressionOptions hideTextOption]]
            ? @"" : [segment label];
}

- (NSImage *) _displayImageForSegment: (NSSegmentItem *) segment {
    NSUserInterfaceCompressionOptions *options = [self _compressionOptions];
    return options != nil && [options containsOptions: [NSUserInterfaceCompressionOptions hideImagesOption]]
            ? nil : [segment image];
}

- (NSBackgroundStyle) interiorBackgroundStyleForSegment: (NSInteger) segment {
    if (segment < 0 || segment >= [self segmentCount])
        return NSBackgroundStyleNormal;
    return [[self _cellForSegment: segment] interiorBackgroundStyle];
}

- (BOOL) isSelectedForSegment: (NSInteger) segment {
    return [[_segments objectAtIndex: segment] isSelected];
}

// QUIRK: a momentary control draws no selected segment at rest. Evidence: black-box draw on macOS 26.1 (probe X5):
// momentary with selectedSegment 1 has the unselected fill in all styles and appearances. While pressed, the segment
// under the pointer that the press began on draws highlighted: inferred, not probed on macOS. isSelected toggles
// during tracking, so the momentary rule must not depend on it. Test: appkit-segment-momentary-highlight
- (BOOL) _drawsSegmentSelected: (NSInteger) segment {
    if (isMomentary(_trackingMode))
        return segment == [self _trackingSegment] && segment == _firstTrackingSegmentIndex;
    return [self isSelectedForSegment: segment];
}

- (void) setSegmentCount: (NSInteger) count {
    int currentCount = [_segments count];
    if (count == currentCount)
        return;
    if (count > currentCount) {
        while ([_segments count] < count) {
            NSSegmentItem *item = [[[NSSegmentItem alloc] init] autorelease];
            [_segments addObject: item];
        }
    } else {
        while ([_segments count] > count) {
            [_segments removeLastObject];
        }
        // A selection past the new end is gone, so that -selectedSegment answers -1 as documented.
        // No change notification: a bound model keeps its selection when an app empties and refills the control.
        if (_selectedSegment != NSNotFound && _selectedSegment >= count)
            _selectedSegment = NSNotFound;
    }
    [self _recomputeSegmentWidths];
}

- (void) setSegmentStyle: (NSSegmentStyle) value {
    _style = value;
    [self _recomputeSegmentWidths];
}

- (void) setTrackingMode: (NSSegmentSwitchTracking) trackingMode {
    _trackingMode = trackingMode;
}

- (void) setTag: (NSInteger) tag forSegment: (NSInteger) segment {
    [[_segments objectAtIndex: segment] setTag: tag];
}

- (void) setImage: (NSImage *) image forSegment: (NSInteger) segment {
    [[_segments objectAtIndex: segment] setImage: image];
    [self _recomputeSegmentWidths];
}

- (void) setEnabled: (BOOL) enabled forSegment: (NSInteger) segment {
    [[_segments objectAtIndex: segment] setEnabled: enabled];
}

- (void) setLabel: (NSString *) label forSegment: (NSInteger) segment {
    [[_segments objectAtIndex: segment] setLabel: label];
    [self _updateAccessibilityLabelForSegment: segment];
    [self _recomputeSegmentWidths];
}

- (void) setMenu: (NSMenu *) menu forSegment: (NSInteger) segment {
    [[_segments objectAtIndex: segment] setMenu: menu];
}

- (void) setShowsMenuIndicator: (BOOL) flag forSegment: (NSInteger) segment {
    [[_segments objectAtIndex: segment] setShowsMenuIndicator: flag];
}

// QUIRK: not in the public headers or documentation. -setAccessibilityLabel:forSegment: was observed at run time, sent to
// the cell of the segmented control that a SwiftUI segmented Picker creates (see
// tests/appkit-segmented-cell-accessibility-label.m); its meaning is inferred from the name. NSSegmentedCell answers it,
// and its getter -accessibilityLabelForSegment:, on macOS 26.7.3 and 10.14.4 (class method lists, tier 2). The label is
// only stored, per segment; nothing reads it for accessibility yet. A segment without a label answers nil, as on
// 10.14.4 (macOS 26.7.3 answers the segment's visible label then, and an index out of range raises nothing there; 10.14.4
// crashes for it); the older behaviour is followed.
- (void) setAccessibilityLabel: (NSString *) label forSegment: (NSInteger) segment {
    [[_segments objectAtIndex: segment] setAccessibilityLabel: label];
    [self _updateAccessibilityLabelForSegment: segment];
}

- (void) _updateAccessibilityLabelForSegment: (NSInteger) segment {
    NSSegmentItem *item = [_segments objectAtIndex: segment];
    NSString *label = [item accessibilityLabel];
    [[item accessibilityElement] setAccessibilityLabel: label != nil ? label : [item label]];
}

// One element for each segment, which assistive code (Xcode among it) walks and annotates. The element is kept with the
// segment so that what is set on it stays. Roles (by tracking mode) and subrole observed on macOS 27.3; macOS answers a
// new object each time there, which keeps what was set.
- (NSArray *) accessibilityChildren {
    NSInteger count = [self segmentCount];
    NSMutableArray *children = [NSMutableArray arrayWithCapacity: count];
    NSView *view = [self controlView];
    NSString *role = NSAccessibilityRadioButtonRole;
    if (_trackingMode == NSSegmentSwitchTrackingSelectAny)
        role = NSAccessibilityCheckBoxRole;
    else if (isMomentary(_trackingMode))
        role = NSAccessibilityButtonRole;

    for (NSInteger i = 0; i < count; i++) {
        NSSegmentItem *item = [_segments objectAtIndex: i];
        NSAccessibilityElement *element = [item accessibilityElement];
        if (element == nil) {
            element = [[[NSAccessibilityElement alloc] init] autorelease];
            [element setAccessibilityParent: self];
            [element setAccessibilitySubrole: @"AXSegment"];
            [item setAccessibilityElement: element];
            [self _updateAccessibilityLabelForSegment: i];
        }
        [element setAccessibilityRole: role];
        if (view != nil)
            [element setAccessibilityFrameInParentSpace: [self rectForSegment: i inFrame: [view bounds]]];
        [children addObject: element];
    }
    return children;
}

- (NSString *) accessibilityLabelForSegment: (NSInteger) segment {
    return [[_segments objectAtIndex: segment] accessibilityLabel];
}

// GUESS from the names (observed at run time on NSSegmentedControl): stored per segment, copied,
// raising NSRangeException when segment is out of range, matching -setAccessibilityLabel:forSegment:.
- (void) setAccessibilityUserInputLabels: (NSArray *) labels forSegment: (NSInteger) segment {
    [[_segments objectAtIndex: segment] setAccessibilityUserInputLabels: labels];
}

- (NSArray *) accessibilityUserInputLabelsForSegment: (NSInteger) segment {
    return [[_segments objectAtIndex: segment] accessibilityUserInputLabels];
}

// Kept for the same messages of NSSegmentedControl; nothing reads it for accessibility yet.
- (void) setAccessibilityIdentifier: (NSString *) identifier forSegment: (NSInteger) segment {
    [[_segments objectAtIndex: segment] setAccessibilityIdentifier: identifier];
}

- (NSString *) accessibilityIdentifierForSegment: (NSInteger) segment {
    return [[_segments objectAtIndex: segment] accessibilityIdentifier];
}

- (void) setToolTip: (NSString *) string forSegment: (NSInteger) segment {
    [[_segments objectAtIndex: segment] setToolTip: string];
}

- (void) setWidth: (CGFloat) width forSegment: (NSInteger) segment {
    [[_segments objectAtIndex: segment] setWidth: width];
    [self _recomputeSegmentWidths];
}

- (void) setAlignment: (NSTextAlignment) alignment forSegment: (NSInteger) segment {
    if (segment >= 0 && segment < (NSInteger) [_segments count])
        [[_segments objectAtIndex: segment] setAlignment: alignment];
}

- (void) setImageScaling: (NSImageScaling) value
              forSegment: (NSInteger) segment
{
    [[_segments objectAtIndex: segment] setImageScaling: value];
}

- (BOOL) selectSegmentWithTag: (NSInteger) tag {
    int i, count = [_segments count];
    for (i = 0; i < count; i++)
        if ([[_segments objectAtIndex: i] tag] == tag) {
            [self setSelectedSegment: i];
            return YES;
        }
    return NO;
}

- (void) setSelected: (BOOL) flag forSegment: (NSInteger) segment {
    [self willChangeValueForKey: @"selectedSegment"];
    _selectedSegment = NSNotFound; // will be recomputed in -selectedSegment
    [[_segments objectAtIndex: segment] setSelected: flag];
    [self didChangeValueForKey: @"selectedSegment"];
}

- (void) setSelectedSegment: (NSInteger) segment {
    // -1 clears selection. Reject other invalid indices before changing either
    // the item flags or the cached selected segment.
    if (segment != -1 && (segment < 0 || (NSUInteger) segment >= [_segments count]))
        [NSException raise: NSRangeException
                    format: @"Segment index %ld is out of bounds", (long) segment];

    for (NSSegmentItem *item in _segments)
        [item setSelected: NO];

    _selectedSegment = segment;
    if (segment != -1)
        [[_segments objectAtIndex: segment] setSelected: YES];
}

// Documented: both select the neighbouring segment, to the right or to the left, and wrap at the ends. Passing over
// disabled segments, and starting at the first or last one when nothing is selected, is Darling's choice.
// GUESS: select-any and momentary controls are left alone, not measured on macOS: selecting here would clear the
// other selections of a select-any control.
- (void) _selectEnabledSegmentByStep: (NSInteger) step {
    if (_trackingMode != NSSegmentSwitchTrackingSelectOne)
        return;

    NSInteger count = [self segmentCount];
    NSInteger segment = [self selectedSegment];

    if (segment < 0)
        segment = step > 0 ? -1 : count;

    for (NSInteger tried = 0; tried < count; tried++) {
        segment = (segment + step + count) % count;
        if ([self isEnabledForSegment: segment]) {
            [self setSelectedSegment: segment];
            [[self controlView] setNeedsDisplay: YES];
            return;
        }
    }
}

- (void) makeNextSegmentKey {
    [self _selectEnabledSegmentByStep: 1];
}

- (void) makePreviousSegmentKey {
    [self _selectEnabledSegmentByStep: -1];
}

- (void) setFont: (NSFont *) font {
    [super setFont: font];
    [self _recomputeSegmentWidths];
}

- (NSFont *) _aquaFont {
    NSFont *font = [self font];

    return font != nil ? font : [NSFont systemFontOfSize: [NSFont systemFontSizeForControlSize: [self controlSize]]];
}

- (NSButtonCell *) _cellForSegment: (NSInteger) idx {
    NSSegmentItem *segment = [_segments objectAtIndex: idx];
    NSButtonCell *cell = [[NSButtonCell new] autorelease];
    NSString *label = [self _displayLabelForSegment: segment];
    [cell setTitle: label];
    [cell setControlSize: [self controlSize]];
    [cell setFont: [self _aquaFont]];
    // QUIRK: an image and its label are placed as one group by the segment's alignment. Evidence: black-box renders on
    // macOS 26.7.3 (tier 2). Test: tests/appkit-segmented-control-alignment.m
    [cell setAlignment: [segment alignment]];
    [cell setImageHugsTitle: YES];

    [cell setHighlighted: [self _drawsSegmentSelected: idx]];

    // The control is enabled/disabled as a whole
    [cell setEnabled: [self isEnabled]];

    NSImage *image = [self _displayImageForSegment: segment];
    // QUIRK: a selected segment of a textured control that selects any number of segments and shows a template
    // image keeps the bezel of the other segments and shows its image in the accent colour instead. Evidence:
    // black-box renders of a textured rounded control with a template image on macOS 10.14.4 (tier 2): the
    // selected segment's bezel is the same as an unselected one's, its glyph blue. Test:
    // tests/appkit-template-image-tint.m (test_quirk_textured_segment_selected_template). Textured controls are
    // drawn by -_drawTexturedWithFrame:inView:, which follows the same rule for labels.
    if ([image isTemplate] && [segment isSelected] && [self isEnabled] &&
        [self trackingMode] == NSSegmentSwitchTrackingSelectAny &&
        (_style == NSSegmentStyleTexturedRounded || _style == NSSegmentStyleTexturedSquare)) {
        [cell setHighlighted: NO];
        image = [image _imageTintedWithColor: [NSColor controlAccentColor]];
    }
    if (image) {
        [cell setImage: image];
        if ([label length]) {
            [cell setImagePosition: NSImageLeft];
        } else {
            // center if no label
            [cell setImagePosition: NSImageOnly];
        }
        [cell setImageScaling: [segment imageScaling]];
    } else {
        [cell setImagePosition: NSNoImage];
    }

    [cell setLineBreakMode: NSLineBreakByTruncatingTail];

    return cell;
}

- (void) _recomputeSegmentWidths {
    if (!_segmentComputedWidths)
        _segmentComputedWidths = [[NSMutableArray arrayWithCapacity: 5] retain];
    else
        [_segmentComputedWidths removeAllObjects];

    CGFloat x = 0;
    NSDictionary *textAttrs = nil;

    int i, count = [_segments count];
    for (i = 0; i < count; i++) {
        NSSegmentItem *segment = [_segments objectAtIndex: i];
        double w = [segment width];
        if (w <= 0.0) {
            NSCell *cell = [self _cellForSegment: i];
            w = [cell cellSize].width;
            if ((_style == NSSegmentStyleAutomatic || _style == NSSegmentStyleRounded || [self _isTextured]) &&
                [self _displayImageForSegment: segment] == nil) {
                // QUIRK: the automatic width of a text segment of a rounded control is the width of the
                // label plus 30.5, 27 or 22.5 points (regular, small, mini). Not documented. Evidence:
                // black-box renders on macOS 10.14.4 (tier 2): total widths of 162, 139 and 116 points for
                // the labels One, Two and Three. Test: appkit-segmented-aqua.m
                // QUIRK: the first and last segments of a textured control are 1 point narrower at the mini size,
                // and those of a textured rounded control 2 points wider at the regular size (textured rounded: 166,
                // 139 and 114 points for the same labels; textured square: 162, 139 and 114). Evidence: black-box
                // renders on macOS 10.14.4 (tier 2), probe mac-probes/aqua-toolbar.m of the research notes.
                // Test: appkit-toolbar-controls-aqua.m (test_quirk_textured_segments)
                static const CGFloat padding[3] = {30.5, 27, 22.5};
                CGFloat texturedEnds[3] = {_style == NSSegmentStyleTexturedRounded ? 2 : 0, 0, -1};
                NSDictionary *attributes = [NSDictionary dictionaryWithObject: [self _aquaFont] forKey: NSFontAttributeName];
                int index = [self controlSize] == NSSmallControlSize ? 1 : ([self controlSize] == NSMiniControlSize ? 2 : 0);

                w = ceil([[self _displayLabelForSegment: segment] sizeWithAttributes: attributes].width + padding[index]);
                if ([self _isTextured] && (i == 0 || i == count - 1))
                    w += texturedEnds[index];
            }
        }
        [_segmentComputedWidths addObject: [NSNumber numberWithDouble: w]];
    }
}

- (CGFloat) _fittedSegmentWidthsForWidth: (CGFloat) availableWidth into: (CGFloat *) widths {
    NSInteger count = [self segmentCount];
    if ([_segmentComputedWidths count] != count)
        [self _recomputeSegmentWidths];

    CGFloat total = 0;
    for (NSInteger i = 0; i < count; i++) {
        widths[i] = [[_segmentComputedWidths objectAtIndex: i] doubleValue];
        total += widths[i];
    }
    if (count == 0 || availableWidth <= 0 || total <= availableWidth)
        return total;

    CGFloat deficit = total - availableWidth;
    NSDictionary *attrs = [NSDictionary dictionaryWithObject: [self _aquaFont] forKey: NSFontAttributeName];
    CGFloat stackSlack[32];
    CGFloat *slack = count <= 32 ? stackSlack : malloc(sizeof(CGFloat) * count);
    CGFloat totalSlack = 0;
    for (NSInteger i = 0; i < count; i++) {
        NSSegmentItem *seg = [_segments objectAtIndex: i];
        CGFloat minW = 6.0;
        if ([[self _displayLabelForSegment: seg] length] > 0)
            minW += ceil([[self _displayLabelForSegment: seg] sizeWithAttributes: attrs].width);
        if ([self _displayImageForSegment: seg] != nil)
            minW += [[self _displayImageForSegment: seg] size].width;
        slack[i] = MAX(0.0, widths[i] - minW);
        totalSlack += slack[i];
    }

    if (totalSlack > 0) {
        CGFloat take = MIN(deficit, totalSlack);
        CGFloat taken = 0;
        for (NSInteger i = 0; i < count; i++) {
            CGFloat d = floor(slack[i] * (take / totalSlack));
            widths[i] -= d;
            slack[i] -= d;
            taken += d;
        }
        NSInteger remSlack = (NSInteger) floor(take - taken);
        for (NSInteger i = 0; i < count && remSlack > 0; i++) {
            if (slack[i] >= 1.0 && widths[i] > 1.0) {
                widths[i] -= 1.0;
                slack[i] -= 1.0;
                taken += 1.0;
                remSlack--;
            }
        }
        total -= taken;
    }
    if (slack != stackSlack)
        free(slack);

    if (total > availableWidth && total > 0) {
        CGFloat scale = availableWidth / total;
        CGFloat used = 0;
        for (NSInteger i = 0; i < count; i++) {
            widths[i] = floor(widths[i] * scale);
            used += widths[i];
        }
        NSInteger rem = (NSInteger) floor(availableWidth - used);
        for (NSInteger i = 0; i < count && rem > 0; i++, rem--)
            widths[i] += 1.0;
    }
    return availableWidth;
}

- (NSRect) rectForSegment: (NSInteger) segment inFrame: (NSRect) frame {
    NSInteger count = [self segmentCount];
    if (segment < 0 || segment >= count)
        return NSZeroRect;

    CGFloat stackWidths[32];
    CGFloat *widths = count <= 32 ? stackWidths : malloc(sizeof(CGFloat) * count);
    [self _fittedSegmentWidthsForWidth: NSWidth(frame) into: widths];

    CGFloat x = NSMinX(frame);
    for (NSInteger i = 0; i < segment; i++)
        x += widths[i];
    CGFloat w = widths[segment];
    if (widths != stackWidths)
        free(widths);

    if (_style == NSSegmentStyleAutomatic || _style == NSSegmentStyleRounded) {
        static const CGFloat heights[3] = {20, 17, 14};
        int index = [self controlSize] == NSSmallControlSize ? 1 : ([self controlSize] == NSMiniControlSize ? 2 : 0);
        return NSMakeRect(x, floor(NSMidY(frame) - heights[index] / 2.0), w, heights[index]);
    }
    return NSMakeRect(x, NSMinY(frame), w, NSHeight(frame));
}

- (void) drawSegment: (NSInteger) idx
             inFrame: (NSRect) frame
            withView: (NSView *) view
{
    NSButtonCell *cell = [self _cellForSegment: idx];

    [cell setControlView: view];
    [cell drawWithFrame: frame inView: view];
}

/* QUIRK: a rounded (or automatic) segmented control is drawn like the tab strip of a tab view: one white
   rounded strip 20, 17 or 14 points high (regular, small, mini), a blue segment for the selected one (gray in a
   window that is not active, and when the control is disabled), light dividers between segments that do not
   touch the selected one, and the selected label in white on blue. Not documented. Evidence: black-box
   renders of NSSegmentedControl on macOS 10.14.4 at 1x (tier 2), the same metrics as the tab strip. The other
   styles keep drawing button bezels. Test: appkit-segmented-aqua.m */
- (void) _drawAquaWithFrame: (NSRect) cellFrame inView: (NSView *) controlView {
    static const CGFloat heights[3] = {20, 17, 14};
    int index = [self controlSize] == NSSmallControlSize ? 1 : ([self controlSize] == NSMiniControlSize ? 2 : 0);
    int i, count = [self segmentCount];
    if (count == 0)
        return;
    CGFloat stackWidths[32];
    CGFloat *widths = count <= 32 ? stackWidths : malloc(sizeof(CGFloat) * count);
    CGFloat total = [self _fittedSegmentWidthsForWidth: NSWidth(cellFrame) into: widths];
    NSGraphicsStyle *style = [controlView graphicsStyle];
    BOOL active = [[controlView window] isKeyWindow] && [self isEnabled];
    NSRect strip = NSMakeRect(NSMinX(cellFrame), floor(NSMidY(cellFrame) - heights[index] / 2), total, heights[index]);
    CGFloat x;
    BOOL stackSelected[32];
    BOOL *drawnSelected = count <= 32 ? stackSelected : malloc(sizeof(BOOL) * count);
    NSInteger selected = -1;

    for (i = 0; i < count; i++)
        if ((drawnSelected[i] = [self _drawsSegmentSelected: i]))
            selected = i;
    [style drawSegmentsInRect: strip widths: widths selected: drawnSelected count: count active: active enabled: [self isEnabled]];
    if (drawnSelected != stackSelected)
        free(drawnSelected);
    x = NSMinX(strip);
    for (i = 0; i < count; i++) {
        NSRect segmentFrame = NSMakeRect(x, NSMinY(strip), widths[i], NSHeight(strip));

        NSButtonCell *cell = [self _cellForSegment: i];
        NSString *label = [self _displayLabelForSegment: [_segments objectAtIndex: i]];

        if ([label length] > 0) {
            NSMutableAttributedString *title = [[[NSMutableAttributedString alloc] initWithString: label] autorelease];
            NSMutableParagraphStyle *paragraph = [[[NSParagraphStyle defaultParagraphStyle] mutableCopy] autorelease];

            [paragraph setAlignment: [[_segments objectAtIndex: i] alignment]];
            [paragraph setLineBreakMode: NSLineBreakByTruncatingTail];
            [title addAttribute: NSParagraphStyleAttributeName value: paragraph range: NSMakeRange(0, [label length])];
            [title addAttribute: NSFontAttributeName value: [self _aquaFont] range: NSMakeRange(0, [label length])];
            [title addAttribute: NSForegroundColorAttributeName
                          value: [style segmentColorWhenSelected: i == selected
                                                          active: active
                                                         enabled: [self isEnabled]
                                                        forImage: NO]
                          range: NSMakeRange(0, [label length])];
            [cell setAttributedTitle: title];
        }
        NSImage *image = [self _displayImageForSegment: [_segments objectAtIndex: i]];
        if ([image isTemplate])
            [cell setImage: [image _imageTintedWithColor: [style segmentColorWhenSelected: i == selected
                                                                                   active: active
                                                                                  enabled: [self isEnabled]
                                                                                 forImage: YES]]];
        [cell setHighlighted: NO];
        [cell setBordered: NO];
        [cell setControlView: controlView];
        [NSGraphicsContext saveGraphicsState];
        NSRect interior = ([label length] > 0 && NSWidth(segmentFrame) > 4.0) ? NSInsetRect(segmentFrame, 2, 0) : segmentFrame;
        NSRectClip(interior);
        [cell drawInteriorWithFrame: interior inView: controlView];
        [NSGraphicsContext restoreGraphicsState];
        x += NSWidth(segmentFrame);
    }
    if (widths != stackWidths)
        free(widths);
}

- (BOOL) _isTextured {
    return _style == NSSegmentStyleTexturedRounded || _style == NSSegmentStyleTexturedSquare;
}

// QUIRK: a textured segmented control draws its bezel 23, 19 or 16 points high (regular, small, mini, with the
// point below the bezel) and centres it vertically in a taller frame, the odd point going below. Not documented.
// Evidence: black-box renders on macOS 10.14.4 (tier 2) in frames 14 to 32 points high, probes
// mac-probes/aqua-toolbar.m and aqua-toolbar-2.m of the research notes.
// Test: appkit-toolbar-controls-aqua.m (test_quirk_textured_segments)
- (CGFloat) _texturedArtworkHeight {
    static const CGFloat heights[3] = {23, 19, 16};

    return heights[[self controlSize] == NSSmallControlSize ? 1 : ([self controlSize] == NSMiniControlSize ? 2 : 0)];
}

/* QUIRK: a textured segmented control draws one textured bezel across its segments, with separators between them.
   In a control that selects one segment the selected segment shows the dark on look of a textured button and a white
   label; in a control that selects any number of segments a selected segment keeps the light bezel and shows its
   label in the accent colour; a momentary control shows no selection. Other labels are black at 65% (25% when the
   control is disabled; a selected label is then white at 60%). Not documented. Evidence: black-box renders of
   NSSegmentedControl on macOS 10.14.4 at 1x (tier 2), probes mac-probes/aqua-toolbar.m and aqua-toolbar-2.m of the
   research notes. Test: appkit-toolbar-controls-aqua.m (test_quirk_textured_segments) */
- (void) _drawTexturedWithFrame: (NSRect) cellFrame inView: (NSView *) controlView {
    BOOL square = _style == NSSegmentStyleTexturedSquare;
    BOOL flipped = [controlView isFlipped];
    BOOL enabled = [self isEnabled];
    NSSegmentSwitchTracking tracking = [self trackingMode];
    NSGraphicsStyle *style = [controlView graphicsStyle];
    int i, count = [self segmentCount];
    if (count == 0)
        return;
    CGFloat stackWidths[32];
    CGFloat *widths = count <= 32 ? stackWidths : malloc(sizeof(CGFloat) * count);
    CGFloat total = [self _fittedSegmentWidthsForWidth: NSWidth(cellFrame) into: widths];

    NSRect art = NSMakeRect(NSMinX(cellFrame), NSMinY(cellFrame), total, NSHeight(cellFrame));
    if (!square) {
        CGFloat height = [self _texturedArtworkHeight];
        CGFloat above = floor((NSHeight(cellFrame) - height) / 2);

        art.origin.y += flipped ? above : NSHeight(cellFrame) - height - above;
        art.size.height = height;
    }

    BOOL stackSelected[32];
    BOOL *drawnSelected = count <= 32 ? stackSelected : malloc(sizeof(BOOL) * count);

    for (i = 0; i < count; i++)
        drawnSelected[i] = tracking == NSSegmentSwitchTrackingSelectOne && [self isSelectedForSegment: i];
    [style drawTexturedSegmentsInRect: art
                               square: square
                               widths: widths
                             selected: drawnSelected
                                count: count
                              enabled: enabled
                              flipped: flipped
                          controlSize: [self controlSize]];
    if (drawnSelected != stackSelected)
        free(drawnSelected);

    // the labels and images, centred on the bezel
    NSRect body = [style texturedSegmentLabelRectForRect: art flipped: flipped];
    CGFloat x;
    x = NSMinX(art);
    for (i = 0; i < count; i++) {
        NSSegmentItem *segment = [_segments objectAtIndex: i];
        NSRect segmentFrame = NSMakeRect(x, NSMinY(body), widths[i], NSHeight(body));
        BOOL selected = [self isSelectedForSegment: i];
        NSColor *color;

        if (selected && tracking == NSSegmentSwitchTrackingSelectAny && enabled)
            color = [NSColor controlAccentColor];
        else
            color = [style texturedSegmentColorWhenSelected: selected && tracking == NSSegmentSwitchTrackingSelectOne
                                                    enabled: enabled];

        NSButtonCell *cell = [self _cellForSegment: i];
        NSString *label = [self _displayLabelForSegment: segment];

        if ([label length] > 0) {
            NSMutableAttributedString *title = [[[NSMutableAttributedString alloc] initWithString: label] autorelease];
            NSMutableParagraphStyle *paragraph = [[[NSParagraphStyle defaultParagraphStyle] mutableCopy] autorelease];

            [paragraph setAlignment: [segment alignment]];
            [paragraph setLineBreakMode: NSLineBreakByTruncatingTail];
            [title addAttribute: NSParagraphStyleAttributeName value: paragraph range: NSMakeRange(0, [label length])];
            [title addAttribute: NSFontAttributeName value: [self _aquaFont] range: NSMakeRange(0, [label length])];
            [title addAttribute: NSForegroundColorAttributeName value: color range: NSMakeRange(0, [label length])];
            [cell setAttributedTitle: title];
        }
        NSImage *image = [self _displayImageForSegment: segment];
        if ([image isTemplate])
            [cell setImage: [image _imageTintedWithColor: color]];
        [cell setHighlighted: NO];
        [cell setBordered: NO];
        [cell setEnabled: YES];
        [cell setControlView: controlView];
        [NSGraphicsContext saveGraphicsState];
        NSRect interior = ([label length] > 0 && NSWidth(segmentFrame) > 4.0) ? NSInsetRect(segmentFrame, 2, 0) : segmentFrame;
        NSRectClip(interior);
        [cell drawInteriorWithFrame: interior inView: controlView];
        [NSGraphicsContext restoreGraphicsState];
        x += NSWidth(segmentFrame);
    }
    if (widths != stackWidths)
        free(widths);
}

- (void) drawWithFrame: (NSRect) cellFrame inView: (NSView *) controlView {

    int i = 0, count = [self segmentCount];
    if (count == 0)
        return;
    NSRect segmentFrame = cellFrame;

    if ([_segmentComputedWidths count] != count)
        [self _recomputeSegmentWidths];

    if (_style == NSSegmentStyleAutomatic || _style == NSSegmentStyleRounded) {
        [self _drawAquaWithFrame: cellFrame inView: controlView];
        _lastDrawRect = cellFrame;
        return;
    }
    if ([self _isTextured]) {
        [self _drawTexturedWithFrame: cellFrame inView: controlView];
        _lastDrawRect = cellFrame;
        return;
    }

    CGFloat stackWidths[32];
    CGFloat *widths = count <= 32 ? stackWidths : malloc(sizeof(CGFloat) * count);
    [self _fittedSegmentWidthsForWidth: NSWidth(cellFrame) into: widths];

    for (i = 0; i < count; i++) {
        segmentFrame.size.width = widths[i];
        [NSGraphicsContext saveGraphicsState];
        // Make sure that segment drawing is not allowed to spill out into other
        // segments
        NSBezierPath *clipPath =
                [NSBezierPath bezierPathWithRect: segmentFrame];
        [clipPath addClip];
        [self drawSegment: i inFrame: segmentFrame withView: controlView];
        [NSGraphicsContext restoreGraphicsState];
        segmentFrame.origin.x += segmentFrame.size.width;
    }
    if (widths != stackWidths)
        free(widths);

    _lastDrawRect = cellFrame;
}

- (NSSize) cellSize {
    NSSize cellSize = NSMakeSize(0., 0.);

    if ((_style == NSSegmentStyleAutomatic || _style == NSSegmentStyleRounded) &&
        [_segmentComputedWidths count] == [self segmentCount]) {
        // the segments' widths are those of the strip, and it is as high as the control size says
        static const CGFloat heights[3] = {21, 18, 15};
        int index = [self controlSize] == NSSmallControlSize ? 1 : ([self controlSize] == NSMiniControlSize ? 2 : 0);

        for (NSNumber *width in _segmentComputedWidths)
            cellSize.width += [width doubleValue];
        cellSize.height = heights[index] + 1;
        return cellSize;
    }
    if ([self _isTextured] && [_segmentComputedWidths count] == [self segmentCount]) {
        // as high as the textured bezel, see -_texturedArtworkHeight
        for (NSNumber *width in _segmentComputedWidths)
            cellSize.width += [width doubleValue];
        cellSize.height = [self _texturedArtworkHeight];
        return cellSize;
    }
    for (int i = 0; i < [self segmentCount]; ++i) {
        NSCell *cell = [self _cellForSegment: i];
        NSSize size = [cell cellSize];
        cellSize.width += size.width;
        cellSize.height = MAX(size.height, cellSize.height);
    }
    return cellSize;
}

// updating this value in -drawWithFrame is not enough, because a subclass might
// have replaced it entirely. hence NSSegmentedControl will call this private
// method as well.
- (void) _wasDrawnWithFrame: (NSRect) cellFrame inView: (NSView *) controlView {
    _lastDrawRect = cellFrame;
}

// QUIRK: an enabled segment is trackable while the cell is disabled. Not documented. Evidence: black-box observation on
// macOS 10.14.4 (tier 2). Test: tests/appkit-layout-controls-api.m
- (NSCellHitResult) hitTestForEvent: (NSEvent *) event inRect: (NSRect) frame ofView: (NSView *) view {
    if (event == nil)
        return NSCellHitNone;
    NSPoint point = [view convertPoint: [event locationInWindow] fromView: nil];
    if (!NSMouseInRect(point, frame, [view isFlipped]))
        return NSCellHitNone;
    NSInteger segment = [self _segmentForPoint: point inFrame: frame];
    return segment != NSNotFound && [self isEnabledForSegment: segment] ? NSCellHitContentArea | NSCellHitTrackableArea
                                                                        : NSCellHitContentArea;
}

// The control takes the keys, not its cell.
- (BOOL) acceptsFirstResponder {
    return NO;
}

- (NSInteger) _segmentForPoint: (NSPoint) point {
    NSRect frame = _lastDrawRect;
    if (frame.size.height <= 0.0)
        frame.size.height = 100;
    return [self _segmentForPoint: point inFrame: frame];
}

- (NSInteger) _segmentForPoint: (NSPoint) point inFrame: (NSRect) segmentFrame {
    int i = 0, count = [self segmentCount];
    if (count == 0)
        return NSNotFound;
    CGFloat stackWidths[32];
    CGFloat *widths = count <= 32 ? stackWidths : malloc(sizeof(CGFloat) * count);
    [self _fittedSegmentWidthsForWidth: NSWidth(segmentFrame) into: widths];

    NSInteger hit = NSNotFound;
    for (i = 0; i < count; i++) {
        segmentFrame.size.width = widths[i];
        if (NSPointInRect(point, segmentFrame)) {
            hit = i;
            break;
        }
        segmentFrame.origin.x += segmentFrame.size.width;
    }
    if (widths != stackWidths)
        free(widths);
    return hit;
}

// The segment under the pointer while the mouse is being tracked, -1 when no tracking is going on or the pointer is outside every
// segment. A method that is not in the public headers; observed on macOS 26.7.3 and Mac OS X 10.14.4 (type q16@0:8): it answers -1
// at rest, the segment of the press while tracking starts, follows the pointer while it is dragged (-1 outside the control) and is
// -1 again once tracking has ended. Test: appkit-segmented-cell-tracking-segment.
// The value is kept as an associated object because the layout of the cell's instance variables is fixed for 32-bit macOS.
static const char trackingSegmentKey;

- (NSInteger) _trackingSegment {
    NSNumber *segment = objc_getAssociatedObject(self, &trackingSegmentKey);

    return segment != nil ? [segment integerValue] : -1;
}

static void setTrackingSegment(NSSegmentedCell *self, NSInteger segment) {
    objc_setAssociatedObject(self, &trackingSegmentKey,
                             segment >= 0 ? [NSNumber numberWithInteger: segment] : nil,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

- (BOOL) startTrackingAt: (NSPoint) startPoint inView: (NSView *) controlView {
    // save the segment clicked on and its state
    _firstTrackingSegmentIndex =
            [self _segmentForPoint: [controlView convertPoint: startPoint
                                                     fromView: nil]];
    setTrackingSegment(self, _firstTrackingSegmentIndex == NSNotFound ? -1 : _firstTrackingSegmentIndex);
    NSSegmentItem *trackingItem =
            [_segments objectAtIndex: _firstTrackingSegmentIndex];
    if (![trackingItem isEnabled])
        return YES;

    _firstTrackingSegmentInitialState = [trackingItem isSelected];
    [trackingItem setSelected: !_firstTrackingSegmentInitialState];

    [self continueTracking: startPoint at: startPoint inView: controlView];
    return YES;
}

- (BOOL) continueTracking: (NSPoint) lastPoint
                       at: (NSPoint) currentPoint
                   inView: (NSView *) controlView
{
    currentPoint = [controlView convertPoint: currentPoint fromView: nil];
    lastPoint = [controlView convertPoint: lastPoint fromView: nil];

    NSInteger segmentUnderPointer = [self _segmentForPoint: currentPoint];

    setTrackingSegment(self, segmentUnderPointer == NSNotFound ? -1 : segmentUnderPointer);

    NSSegmentItem *trackingItem =
            [_segments objectAtIndex: _firstTrackingSegmentIndex];
    if (![trackingItem isEnabled])
        return YES;

    int currentSegmentIdx = [self _segmentForPoint: currentPoint];

    // change segments state depending on if inside or outside
    if (currentSegmentIdx ==
        _firstTrackingSegmentIndex) // we're inside, so switch state relative to
                                    // initial state
    {
        [trackingItem setSelected: !_firstTrackingSegmentInitialState];
    } else // we're outside, so state is initial state
    {
        [trackingItem setSelected: _firstTrackingSegmentInitialState];
    }

    [controlView setNeedsDisplayInRect: _lastDrawRect];

    return YES;
}

- (void) stopTracking: (NSPoint) lastPoint
                   at: (NSPoint) stopPoint
               inView: (NSView *) controlView
            mouseIsUp: (BOOL) flag
{
    [self continueTracking: lastPoint at: stopPoint inView: controlView];

    NSSegmentItem *trackingItem =
            [_segments objectAtIndex: _firstTrackingSegmentIndex];
    if (![trackingItem isEnabled])
        return;

    [self willChangeValueForKey: @"selectedSegment"];
    _selectedSegment = NSNotFound;
    // if segment is still switched, it'll be the new "selected segment"
    if ([trackingItem isSelected] != _firstTrackingSegmentInitialState) {
        _selectedSegment = _firstTrackingSegmentIndex;
    }

    // adapt other segments to fit tracking model
    switch (_trackingMode) {
    case NSSegmentSwitchTrackingMomentaryAccelerator:
    case NSSegmentSwitchTrackingMomentary: {
        // deactivate all segments
        for (NSSegmentItem *item in _segments) {
            [item setSelected: NO];
        }
        break;
    }
    case NSSegmentSwitchTrackingSelectAny: {
        // nothing
        break;
    }
    case NSSegmentSwitchTrackingSelectOne: {
        if (_selectedSegment != NSNotFound) {
            for (NSSegmentItem *item in _segments) {
                [item setSelected: NO];
            }
            // select only the selected item
            [[_segments objectAtIndex: _selectedSegment] setSelected: YES];
        }
        break;
    }
    }
    [self didChangeValueForKey: @"selectedSegment"];
}

- (BOOL) trackMouse: (NSEvent *) event
              inRect: (NSRect) cellFrame
              ofView: (NSView *) controlView
        untilMouseUp: (BOOL) flag
{
    if (!NSIsEmptyRect(cellFrame))
        _lastDrawRect = cellFrame;
    NSPoint startPoint = [event locationInWindow];
    NSInteger segmentUnderMouse =
            [self _segmentForPoint: [controlView convertPoint: startPoint
                                                     fromView: nil]];

    if (segmentUnderMouse == NSNotFound)
        return YES;

    NSSegmentItem *trackingItem = [_segments objectAtIndex: segmentUnderMouse];

    if (![trackingItem isEnabled])
        return YES;

    NSMenu *menu = [trackingItem menu];

    if (menu == nil) {
        BOOL result = [super trackMouse: event
                                 inRect: cellFrame
                                 ofView: controlView
                           untilMouseUp: flag];

        setTrackingSegment(self, -1);
        return result;
    }

    [self setSelectedSegment: segmentUnderMouse];

    [NSMenu popUpContextMenu: menu withEvent: event forView: controlView];

    return YES;
}

@end

@implementation NSSegmentedCell (Bindings)

- (id) _replacementKeyPathForBinding: (id) binding {
    if ([binding isEqual: @"selectedIndex"])
        return @"selectedSegment";
    return [super _replacementKeyPathForBinding: binding];
}

@end
