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

#import <AppKit/NSApplication.h>
#import <AppKit/NSBox.h>
#import <AppKit/NSButton.h>
#import <AppKit/NSFont.h>
#import <AppKit/NSFontManager.h>
#import <AppKit/NSFontPanel.h>
#import <AppKit/NSFontPanelCell.h>
#import <AppKit/NSMatrix.h>
#import <AppKit/NSNibLoading.h>
#import <AppKit/NSRaise.h>
#import <AppKit/NSTextField.h>

#import <AppKit/NSFontFamily.h>
#import <AppKit/NSFontTypeface.h>
#import <objc/runtime.h>

static const char kSavedContentMinSizeKey;

@implementation NSFontPanel

- (NSArray *) availableFontFamilies {
    return [[NSFontManager sharedFontManager] availableFontFamilies];
}

- (NSArray *) availableTraitsInFamily: (NSString *) familyName {
    NSMutableArray *result = [NSMutableArray array];
    if (familyName == nil)
        return result;
    NSArray *members = [[NSFontManager sharedFontManager]
            availableMembersOfFontFamily: familyName];
    int i, count = [members count];

    // (fullName,traitName,size,traits)
    for (i = 0; i < count; i++) {
        NSArray *item = [members objectAtIndex: i];
        if ([item count] > 1) {
            id trait = [item objectAtIndex: 1];
            if (trait != nil)
                [result addObject: trait];
        }
    }

    return result;
}

- (NSArray *) availablePointSizes {
    return [NSArray arrayWithObjects: @"8", @"9", @"10", @"11", @"12", @"14",
                                      @"16", @"18", @"24", @"36", @"48", @"64",
                                      @"72", nil];
}

- (void) buildFamilyMatrix {
    NSArray *names = [self availableFontFamilies];
    int i, count = [names count];

    [_familyMatrix renewRows: count columns: 1];
    for (i = 0; i < count; i++) {
        NSFontPanelCell *cell = [_familyMatrix cellAtRow: i column: 0];
        [cell setStringValue: [names objectAtIndex: i]];
    }
    [_familyMatrix sizeToFit];
    [_familyMatrix setNeedsDisplay: YES];
}

- (void) awakeFromNib {
    [_familyMatrix setPrototype: [[NSFontPanelCell new] autorelease]];
    [_familyMatrix renewRows: 0 columns: 1];
    [_familyMatrix setDoubleAction: @selector(set:)];
    [_typefaceMatrix setPrototype: [[NSFontPanelCell new] autorelease]];
    [_typefaceMatrix renewRows: 0 columns: 1];
    [_typefaceMatrix setDoubleAction: @selector(set:)];
    [_sizeMatrix setPrototype: [[NSFontPanelCell new] autorelease]];
    [_sizeMatrix renewRows: 0 columns: 1];
    [_sizeMatrix setDoubleAction: @selector(set:)];
    [self buildFamilyMatrix];
    [[self fieldEditor: YES forObject: self] setUsesFontPanel: NO];
}

+ (BOOL) sharedFontPanelExists {
    return ([[NSFontManager sharedFontManager] fontPanel: NO] != nil) ? YES
                                                                      : NO;
}

+ (NSFontPanel *) sharedFontPanel {
    return [[NSFontManager sharedFontManager] fontPanel: YES];
}

- (BOOL) isEnabled {
    return [_setButton isEnabled];
}

- (NSView *) accessoryView {
    return _accessoryView;
}

- (void) setEnabled: (BOOL) value {
    [_setButton setEnabled: value];
}

- (void) dealloc {
    [_accessoryView release];
    [super dealloc];
}

- (void) _growByHeight: (CGFloat) delta {
    NSView *content = [self contentView];
    NSRect frame = [self frame];
    BOOL resizes = [content autoresizesSubviews];

    frame.size.height += delta;
    frame.origin.y -= delta;
    [content setAutoresizesSubviews: NO];
    [self setFrame: frame display: NO];
    for (NSView *subview in [content subviews]) {
        NSPoint origin = [subview frame].origin;
        [subview setFrameOrigin: NSMakePoint(origin.x, origin.y + delta)];
    }
    [content setAutoresizesSubviews: resizes];
}

- (void) setAccessoryView: (NSView *) view {
    if (view == _accessoryView)
        return;

    if (_accessoryView != nil) {
        CGFloat height = [_accessoryView frame].size.height;
        [_accessoryView removeFromSuperview];
        NSValue *savedMin = objc_getAssociatedObject(self, &kSavedContentMinSizeKey);
        if (savedMin != nil) {
            [self setContentMinSize: [savedMin sizeValue]];
            objc_setAssociatedObject(self, &kSavedContentMinSizeKey, nil,
                                     OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        [self _growByHeight: -height];
    }

    view = [view retain];
    [_accessoryView release];
    _accessoryView = view;

    if (view != nil) {
        NSView *content = [self contentView];
        NSRect frame = [view frame];
        NSSize origMin = [self contentMinSize];
        objc_setAssociatedObject(self, &kSavedContentMinSizeKey,
                                 [NSValue valueWithSize: origMin],
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);

        if (frame.size.width > [content bounds].size.width) {
            NSRect winFrame = [self frame];
            winFrame.size.width += frame.size.width - [content bounds].size.width;
            [self setFrame: winFrame display: NO];
        }

        [self _growByHeight: frame.size.height];
        [self setContentMinSize: NSMakeSize(MAX(origMin.width, frame.size.width),
                                            origMin.height + frame.size.height)];

        CGFloat width = [content bounds].size.width;
        frame.origin = NSMakePoint(MAX(0.0, (width - frame.size.width) / 2.0), 0.0);
        [view setFrame: frame];
        [view setAutoresizingMask: NSViewMinXMargin | NSViewMaxXMargin | NSViewMaxYMargin];
        [content addSubview: view];
    }
}

- (BOOL) worksWhenModal {
    return YES;
}

- (void) reloadDefaultFontFamilies {
    NSString *oldFamily =
            [[[[_familyMatrix selectedCell] stringValue] retain] autorelease];

    [self buildFamilyMatrix];

    NSArray *names = [self availableFontFamilies];
    NSUInteger count = [names count];
    if (count > 0) {
        NSInteger selectRow = 0;
        if (oldFamily != nil) {
            NSUInteger idx = [names indexOfObject: oldFamily];
            if (idx != NSNotFound)
                selectRow = (NSInteger) idx;
        }
        [_familyMatrix selectCellAtRow: selectRow column: 0];
        [self buildTypefaceMatrix];
    } else {
        [_typefaceMatrix renewRows: 0 columns: 1];
        [_typefaceMatrix sizeToFit];
        [_typefaceMatrix setNeedsDisplay: YES];
    }
}

- (NSString *) selectedFamilyName {
    NSArray *names = [[NSFontManager sharedFontManager] availableFontFamilies];
    int row = [_familyMatrix selectedRow];

    if (row < 0)
        row = 0;

    return [names objectAtIndex: row];
}

- (NSString *) selectedFontName {
    NSArray *members = [[NSFontManager sharedFontManager]
            availableMembersOfFontFamily: [self selectedFamilyName]];
    int row = [_typefaceMatrix selectedRow];

    if (row < 0)
        row = 0;

    return [[members objectAtIndex: row] objectAtIndex: 0];
}

- (CGFloat) selectedPointSize {
    CGFloat result = [_sizeTextField doubleValue];

    if (result == 0)
        return 12.0;

    return result;
}

- (NSFont *) selectedFont {
    return [NSFont fontWithName: [self selectedFontName]
                           size: [self selectedPointSize]];
}

- (void) buildTypefaceMatrix {
    NSArray *traits = [self availableTraitsInFamily: [self selectedFamilyName]];
    int i, count = [traits count];
    int selectRow = 0;
    NSString *oldTrait =
            [[[[_typefaceMatrix selectedCell] stringValue] retain] autorelease];

    [_typefaceMatrix renewRows: count columns: 1];
    for (i = 0; i < count; i++) {
        NSFontPanelCell *cell = [_typefaceMatrix cellAtRow: i column: 0];
        NSString *trait = [traits objectAtIndex: i];

        if ([trait isEqualToString: oldTrait])
            selectRow = i;

        [cell setStringValue: trait];
    }
    [_typefaceMatrix selectCellAtRow: selectRow column: 0];
    [_typefaceMatrix sizeToFit];
    [_typefaceMatrix setNeedsDisplay: YES];
}

- (void) buildSizeMatrix {
    NSArray *sizes = [self availablePointSizes];
    int i, count = [sizes count];

    // The size in the text field need not be one of these.
    [_sizeMatrix setAllowsEmptySelection: YES];
    [_sizeMatrix renewRows: count columns: 1];
    for (i = 0; i < count; i++) {
        NSFontPanelCell *cell = [_sizeMatrix cellAtRow: i column: 0];
        [cell setStringValue: [sizes objectAtIndex: i]];
    }
    [_sizeMatrix sizeToFit];
    [_sizeMatrix setNeedsDisplay: YES];
}

- (void) buildSampleTextField {
    NSFont *font = [self selectedFont];
    CGFloat pointSize = [self selectedPointSize];

    [_sampleTextField
            setStringValue: [[font displayName]
                                    stringByAppendingFormat: @" %g pt",
                                                             pointSize]];
    [_sampleTextField setFont: font];
}

- (void) setPanelFont: (NSFont *) font isMultiple: (BOOL) isMultiple {
    if (font == nil)
        return;
    NSFontFamily *family =
            [NSFontFamily fontFamilyForFontName: [font fontName]];
    NSFontTypeface *typeface = [family typefaceWithName: [font fontName]]; {
        NSArray *families = [self availableFontFamilies];
        NSString *familyName = [family name];
        NSUInteger familyIndex = [families indexOfObject: familyName];
        if (familyIndex == NSNotFound)
            familyIndex = 0;

        NSArray *traits = [self availableTraitsInFamily: familyName];
        NSUInteger traitIndex = [traits indexOfObject: [typeface traitName]];
        if (traitIndex == NSNotFound)
            traitIndex = 0;

        NSArray *sizes = [self availablePointSizes];
        NSUInteger sizeIndex = [sizes
                indexOfObject: [NSString stringWithFormat: @"%g",
                                                           [font pointSize]]];
        if (sizeIndex == NSNotFound)
            sizeIndex = 0;

        [self buildFamilyMatrix];
        if ([_familyMatrix numberOfRows] > familyIndex)
            [_familyMatrix selectCellAtRow: familyIndex column: 0];
        [self buildTypefaceMatrix];
        if ([_typefaceMatrix numberOfRows] > traitIndex)
            [_typefaceMatrix selectCellAtRow: traitIndex column: 0];
        [self buildSizeMatrix];
        if ([_sizeMatrix numberOfRows] > sizeIndex)
            [_sizeMatrix selectCellAtRow: sizeIndex column: 0];
        [_sizeTextField setFloatValue: [font pointSize]];
        [self buildSampleTextField];
    }
}

- (NSFont *) panelConvertFont: (NSFont *) font {
    return [self selectedFont];
}

- (void) set: sender {
    [[NSFontManager sharedFontManager] modifyFontViaPanel: self];
}

- (void) revert: sender {
    NSFontManager *manager = [NSFontManager sharedFontManager];

    [self setPanelFont: [manager selectedFont]
            isMultiple: [manager isMultiple]];
}

- (void) clickFamilyMatrix: sender {
    [self buildTypefaceMatrix];
    [self buildSizeMatrix];
    [self buildSampleTextField];
}

- (void) clickTypefaceMatrix: sender {
    [self buildSizeMatrix];
    [self buildSampleTextField];
}

- (void) clickSizeText: sender {
    [self buildSampleTextField];
}

- (void) clickSizeMatrix: sender {
    NSArray *sizes = [self availablePointSizes];
    int row = [_sizeMatrix selectedRow];

    if (row >= 0) {
        [_sizeTextField
                setStringValue:
                        [NSString stringWithFormat: @"%g",
                                                    [[sizes objectAtIndex: row]
                                                            floatValue]]];
    }

    [self buildSampleTextField];
}

@end

// NSFontEffectsBox is the NSBox subclass that nibs use for the font panel's
// text effects area (colours, shadow, strike-through). Nib files reference it by
// class name, so the class has to exist for them to decode. Cocotron's font panel
// has no effects controls yet, so it behaves like a plain NSBox: NSBox's
// initWithCoder: decodes the box keys (NSBoxType, NSTitleCell, NSOffsets, ...)
// and the subviews.
//
// The class is private: nibs and the run time find it by name, but its class
// symbol is not exported.
__attribute__((visibility("hidden")))
@interface NSFontEffectsBox : NSBox
@end

@implementation NSFontEffectsBox
@end
