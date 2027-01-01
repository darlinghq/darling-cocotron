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

// Behavior of view, control and Auto Layout debugging methods of AppKit. Passes on Mac OS X 10.14.4, macOS 26.7.3 and 27.3
// too: methods those do not have are left out there.

#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>

@interface NSCell (MaskedTextForTesting)
+ (NSString *) _bulletStringForString: (NSString *) string bulletCharacter: (unichar) character;
@end

static int failures;

#define expect(condition) do { \
    if (!(condition)) { printf("FAIL line %d: %s\n", __LINE__, #condition); ++failures; } \
} while (0)
#define has(object, name) [(id) (object) respondsToSelector: @selector(name)]

static id roundTrip(id value) {
    return [NSKeyedUnarchiver unarchiveObjectWithData: [NSKeyedArchiver archivedDataWithRootObject: value]];
}

static NSWindow *makeWindow(void) {
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 320, 220)
            styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable
              backing: NSBackingStoreBuffered defer: NO];
    [window setReleasedWhenClosed: NO];
    return [window autorelease];
}

static void runFor(NSTimeInterval time) {
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: time]];
}

static NSLayoutConstraint *activate(NSLayoutConstraint *constraint, float priority) {
    [constraint setPriority: priority];
    [constraint setActive: YES];
    return constraint;
}

static void testAmbiguity(void) {
    NSWindow *window = makeWindow();
    NSView *root = [window contentView];
    NSView *view = [[[NSView alloc] initWithFrame: NSMakeRect(15, 20, 40, 30)] autorelease];
    [view setTranslatesAutoresizingMaskIntoConstraints: NO];
    [root addSubview: view];
    // No constraint yet, so there is nothing to solve.
    expect(![view hasAmbiguousLayout]);
    expect([[view constraintsAffectingLayoutForOrientation: NSLayoutConstraintOrientationHorizontal] count] == 0);

    NSLayoutConstraint *left = activate([[view leftAnchor] constraintEqualToAnchor: [root leftAnchor] constant: 15], 1000);
    activate([[view topAnchor] constraintEqualToAnchor: [root topAnchor] constant: 20], 1000);
    NSLayoutConstraint *height = activate([[view heightAnchor] constraintEqualToConstant: 30], 1000);
    expect([view hasAmbiguousLayout]); // before any layout
    [window layoutIfNeeded];
    expect([view hasAmbiguousLayout]);
    expect([[view widthAnchor] hasAmbiguousLayout]);
    expect(![[view leftAnchor] hasAmbiguousLayout]);
    expect([[[view leftAnchor] constraintsAffectingLayout] containsObject: left]);
    NSArray *horizontal = [view constraintsAffectingLayoutForOrientation: NSLayoutConstraintOrientationHorizontal];
    NSArray *vertical = [view constraintsAffectingLayoutForOrientation: NSLayoutConstraintOrientationVertical];
    expect([horizontal containsObject: left] && ![horizontal containsObject: height]);
    expect([vertical containsObject: height] && ![vertical containsObject: left]);

    NSRect before = [view frame];
    [view exerciseAmbiguityInLayout];
    expect(NSWidth([view frame]) != NSWidth(before));
    expect(NSMinY([view frame]) == NSMinY(before) && NSHeight([view frame]) == NSHeight(before));

    // A lower priority decides what the higher ones leave open. Two of one priority that disagree do not.
    NSLayoutConstraint *width = activate([[view widthAnchor] constraintEqualToConstant: 25], 500);
    expect(![view hasAmbiguousLayout]);
    expect([[[view widthAnchor] constraintsAffectingLayout] containsObject: width]);
    before = [view frame];
    [window layoutIfNeeded];
    before = [view frame];
    [view exerciseAmbiguityInLayout]; // harmless
    expect(NSEqualRects([view frame], before));
    NSLayoutConstraint *tie = activate([[view widthAnchor] constraintEqualToConstant: 45], 500);
    expect([view hasAmbiguousLayout]);
    NSLayoutConstraint *settled = activate([[view widthAnchor] constraintEqualToConstant: 30], 400);
    expect(![view hasAmbiguousLayout]);
    [settled setActive: NO];
    [tie setActive: NO];

    // A limit that is not reached, and one that says what another says, affect nothing.
    NSLayoutConstraint *loose = activate([[view widthAnchor] constraintLessThanOrEqualToConstant: 90], 1000);
    NSLayoutConstraint *tight = activate([[view widthAnchor] constraintLessThanOrEqualToConstant: 25], 1000);
    NSArray *affecting = [[view widthAnchor] constraintsAffectingLayout];
    expect([affecting containsObject: width] && ![affecting containsObject: loose] && ![affecting containsObject: tight]);

    // A neighbour's constraints count for the view placed after it, not the reverse.
    NSView *next = [[[NSView alloc] initWithFrame: NSZeroRect] autorelease];
    [next setTranslatesAutoresizingMaskIntoConstraints: NO];
    [root addSubview: next];
    NSLayoutConstraint *gap = activate([[next leftAnchor] constraintEqualToAnchor: [view rightAnchor] constant: 8], 1000);
    affecting = [[next leftAnchor] constraintsAffectingLayout];
    expect([affecting containsObject: gap] && [affecting containsObject: width] && [affecting containsObject: left]);
    expect(![[[view widthAnchor] constraintsAffectingLayout] containsObject: gap]);
    expect(![root hasAmbiguousLayout]);

    NSLayoutGuide *guide = [[[NSLayoutGuide alloc] init] autorelease];
    expect(![guide hasAmbiguousLayout]);
    [root addLayoutGuide: guide];
    NSLayoutConstraint *guideWidth = activate([[guide widthAnchor] constraintEqualToConstant: 55], 1000);
    expect([guide hasAmbiguousLayout]);
    expect([[guide constraintsAffectingLayoutForOrientation: NSLayoutConstraintOrientationHorizontal] containsObject: guideWidth]);

    // Out of its window the view has no layout to ask about.
    [[view retain] autorelease];
    [view removeFromSuperview];
    expect(![view hasAmbiguousLayout]);
}

static void testVisualization(void) {
    NSWindow *window = makeWindow();
    NSView *view = [[[NSView alloc] initWithFrame: NSMakeRect(15, 20, 40, 30)] autorelease];
    [view setTranslatesAutoresizingMaskIntoConstraints: NO];
    [[window contentView] addSubview: view];
    NSLayoutConstraint *width = activate([[view widthAnchor] constraintEqualToConstant: 25], 1000);
    [window visualizeConstraints: [NSArray arrayWithObject: width]];
    [window layoutIfNeeded];
    expect(NSWidth([view frame]) == 25);
    [window visualizeConstraints: nil];
    [window retain]; // Mac OS X 10.14 still looks at the view later
}

static void testContentSizeConstraints(void) {
    NSWindow *window = makeWindow();
    NSView *root = [window contentView];
    NSTextField *label = [[[NSTextField alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)] autorelease];
    [label setStringValue: @"Some text"];
    [label setEditable: NO];
    [label setTranslatesAutoresizingMaskIntoConstraints: NO];
    [root addSubview: label];
    activate([[label leftAnchor] constraintEqualToAnchor: [root leftAnchor] constant: 10], 1000);
    activate([[label topAnchor] constraintEqualToAnchor: [root topAnchor] constant: 10], 1000);
    activate([[label widthAnchor] constraintEqualToConstant: 3], 100);
    activate([[label heightAnchor] constraintEqualToConstant: 4], 100);
    [window layoutIfNeeded];
    expect(NSWidth([label frame]) > 3 && NSHeight([label frame]) > 4);
    if (!has(label, setHorizontalContentSizeConstraintActive:))
        return;
    expect([label isHorizontalContentSizeConstraintActive] && [label isVerticalContentSizeConstraintActive]);
    [label setHorizontalContentSizeConstraintActive: NO];
    [window layoutIfNeeded];
    expect(NSWidth([label frame]) == 3 && NSHeight([label frame]) > 4);
    [label setHorizontalContentSizeConstraintActive: YES];
    [label setVerticalContentSizeConstraintActive: NO];
    [window layoutIfNeeded];
    expect(NSWidth([label frame]) > 3 && NSHeight([label frame]) == 4);
}

static BOOL isInset(NSRect rect, NSRect from, NSEdgeInsets insets) {
    return NSEqualRects(rect, NSMakeRect(NSMinX(from) + insets.left, NSMinY(from) + insets.bottom,
            NSWidth(from) - insets.left - insets.right, NSHeight(from) - insets.top - insets.bottom));
}

static void testMargins(void) {
    NSWindow *window = makeWindow();
    NSView *root = [window contentView];
    NSView *view = [[[NSView alloc] initWithFrame: NSMakeRect(10, 20, 200, 100)] autorelease];
    [root addSubview: view];
    if (!has(view, layoutMarginsGuide))
        return;
    NSLayoutGuide *guide = [view layoutMarginsGuide], *rootGuide = [root layoutMarginsGuide];
    expect([view layoutMarginsGuide] == guide && [[view layoutGuides] containsObject: guide]);
    expect([[guide identifier] isEqualToString: @"NSViewLayoutMarginsGuide"]);
    [view setAdditionalSafeAreaInsets: NSEdgeInsetsMake(5, 6, 7, 8)];
    [window layoutIfNeeded];
    expect(isInset([guide frame], [view bounds], NSEdgeInsetsMake(25, 26, 27, 28)));
    expect(isInset([rootGuide frame], [root bounds], NSEdgeInsetsMake(10, 20, 20, 20)));
    [view setFrameSize: NSMakeSize(30, 30)];
    [window layoutIfNeeded];
    expect(NSWidth([guide frame]) == -24);

    // The margins follow a view that becomes the content view.
    NSView *content = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 50, 50)] autorelease];
    NSLayoutGuide *contentGuide = [content layoutMarginsGuide];
    [window setContentView: content];
    [window layoutIfNeeded];
    expect(isInset([contentGuide frame], [content bounds], NSEdgeInsetsMake(10, 20, 20, 20)));

    Class regions = NSClassFromString(@"NSViewLayoutRegion");
    if (regions == Nil)
        return;
    id safe = [regions safeAreaLayoutRegionWithCornerAdaptation: 0], margins = [regions marginsLayoutRegionWithCornerAdaptation: 0];
    expect([view layoutGuideForLayoutRegion: safe] == [view safeAreaLayoutGuide]);
    expect(NSEqualRects([view rectForLayoutRegion: safe], [view safeAreaRect]));
    NSEdgeInsets insets = [view edgeInsetsForLayoutRegion: margins];
    expect(insets.top == 25 && insets.left == 26 && insets.bottom == 27 && insets.right == 28);
    expect(NSWidth([view rectForLayoutRegion: margins]) == 0);
}

static NSEvent *eventAt(CGFloat x, CGFloat y) {
    return [NSEvent mouseEventWithType: NSEventTypeLeftMouseDown location: NSMakePoint(x, y) modifierFlags: 0
            timestamp: 0 windowNumber: 0 context: nil eventNumber: 0 clickCount: 1 pressure: 0];
}

static NSUInteger hit(NSCell *cell, CGFloat x, CGFloat y, NSView *view) {
    return [cell hitTestForEvent: eventAt(x, y) inRect: NSMakeRect(0, 0, 200, 40) ofView: view];
}

static void testHits(void) {
    NSView *view = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 300, 100)] autorelease];
    enum { Content = NSCellHitContentArea, Editable = NSCellHitEditableTextArea, Trackable = NSCellHitTrackableArea };

    NSCell *none = [[[NSCell alloc] initImageCell: nil] autorelease];
    expect(hit(none, 100, 20, view) == (Content | Trackable));
    [none setEnabled: NO];
    expect(hit(none, 100, 20, view) == Content);

    NSTextFieldCell *text = [[[NSTextFieldCell alloc] initTextCell: @"Text"] autorelease];
    expect(hit(text, 10, 33, view) == Content || hit(text, 10, 7, view) == Content);
    expect(hit(text, 150, 20, view) == NSCellHitNone);
    expect(![text acceptsFirstResponder]);
    [text setEditable: YES];
    expect(hit(text, 10, 33, view) == (Content | Editable) || hit(text, 10, 7, view) == (Content | Editable));

    NSImage *image = [[[NSImage alloc] initWithSize: NSMakeSize(20, 20)] autorelease];
    NSImageCell *picture = [[[NSImageCell alloc] initImageCell: image] autorelease];
    expect(hit(picture, 100, 20, view) == Content);
    expect(hit(picture, 10, 20, view) == NSCellHitNone);

    NSSliderCell *slider = [[[NSSliderCell alloc] init] autorelease];
    expect(hit(slider, 100, 20, view) == (Content | Trackable));
    expect(hit(slider, 250, 20, view) == NSCellHitNone);
    NSButtonCell *push = [[[NSButtonCell alloc] initTextCell: @"Push"] autorelease];
    expect(hit(push, 100, 20, view) == (Content | Trackable));
    NSButtonCell *check = [[[NSButtonCell alloc] initTextCell: @"Check"] autorelease];
    [check setButtonType: NSButtonTypeSwitch];
    expect(hit(check, 8, 20, view) == (Content | Trackable));
    expect(hit(check, 180, 20, view) == NSCellHitNone);

    NSSegmentedCell *segments = [[[NSSegmentedCell alloc] init] autorelease];
    [segments setSegmentCount: 2];
    [segments setWidth: 90 forSegment: 0];
    [segments setWidth: 90 forSegment: 1];
    [segments setEnabled: NO forSegment: 0];
    expect(hit(segments, 60, 20, view) == Content);
    expect(hit(segments, 130, 20, view) == (Content | Trackable));
}

static void testCells(void) {
    expect(!has([NSCell class], _bulletStringForString:bulletCharacter:)
           || [[NSCell _bulletStringForString: @"123" bulletCharacter: '*'] isEqualToString: @"***"]);
    NSView *view = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 300, 100)] autorelease];
    NSCell *cell = [[[NSCell alloc] initTextCell: @"text"] autorelease];
    static NSString *const titles[][2] = {
        {@"&File", @"File"}, {@"A&&B &C", @"A&B &C"}, {@"End&", @"End"}, {@"x&y&z", @"xy&z"}, {@"&&", @"&"}, {@"no", @"no"}};
    NSButtonCell *button = [[[NSButtonCell alloc] initTextCell: @"A"] autorelease];
    for (unsigned i = 0; i < sizeof(titles) / sizeof(*titles); ++i) {
        [button setTitleWithMnemonic: titles[i][0]];
        [button setAlternateTitleWithMnemonic: titles[i][0]];
        expect([[button title] isEqualToString: titles[i][1]] && [[button alternateTitle] isEqualToString: titles[i][1]]);
        expect([[button mnemonic] length] == 0 && [button mnemonicLocation] == NSNotFound);
    }
    [button setMnemonicLocation: 0];
    [button setAlternateMnemonicLocation: 0];
    expect([button mnemonicLocation] == NSNotFound && [button alternateMnemonicLocation] == NSNotFound);
    expect([[button alternateMnemonic] length] == 0);

    float delay = 0, interval = 0;
    [cell getPeriodicDelay: &delay interval: &interval];
    expect(delay == 0.2f && interval == 0.025f);
    [button getPeriodicDelay: &delay interval: &interval];
    expect(fabsf(delay - 0.4f) < 0.001 && fabsf(interval - 0.075f) < 0.001);
    [[[[NSStepperCell alloc] init] autorelease] getPeriodicDelay: &delay interval: &interval];
    expect(delay == 0.5f && interval == 0.1f);

    expect([cell acceptsFirstResponder]);
    [cell setRefusesFirstResponder: YES];
    expect(![cell acceptsFirstResponder]);
    expect(![[[[NSSegmentedCell alloc] init] autorelease] acceptsFirstResponder]);
    expect(![[[[NSImageCell alloc] initImageCell: nil] autorelease] acceptsFirstResponder]);
    expect(![cell isOpaque] && [[cell keyEquivalent] length] == 0 && [cell mouseDownFlags] == 0);
    expect(![cell wantsNotificationForMarkedText] && [cell fieldEditorForView: view] == nil);
    expect([[cell highlightColorWithFrame: [view bounds] inView: view] isEqual: [NSColor secondarySelectedControlColor]]);

    expect([cell compare: [[[NSCell alloc] initTextCell: @"uncle"] autorelease]] == NSOrderedAscending);
    BOOL raised = NO;
    @try {
        [cell compare: (id _Nonnull) nil];
    } @catch (NSException *exception) {
        raised = [[exception name] isEqualToString: NSBadComparisonException];
    }
    expect(raised);

    [cell setImportsGraphics: YES];
    expect([cell allowsEditingTextAttributes] && [[[cell copy] autorelease] importsGraphics] && [roundTrip(cell) importsGraphics]);

    [cell setEntryType: NSIntType];
    expect([cell isEntryAcceptable: @""] && [cell isEntryAcceptable: @"12"] && [cell isEntryAcceptable: @"-5"]);
    expect(![cell isEntryAcceptable: @"12x"] && ![cell isEntryAcceptable: @"99999999999999"]);
    [cell setEntryType: NSPositiveDoubleType];
    expect([cell isEntryAcceptable: @"1e3"] && ![cell isEntryAcceptable: @"0"]);
    NSCell *number = [[[NSCell alloc] initTextCell: @""] autorelease];
    [number setFormatter: [[[NSNumberFormatter alloc] init] autorelease]];
    expect([number isEntryAcceptable: @""] && [number isEntryAcceptable: @"3"] && ![number isEntryAcceptable: @"ab"]);

    NSTextFieldCell *label = [[[NSTextFieldCell alloc] initTextCell: @"A title that is too long for its place"] autorelease];
    [label setLineBreakMode: NSLineBreakByTruncatingTail];
    NSSize size = [label cellSize];
    NSRect expanded = [label expansionFrameWithFrame: NSMakeRect(3, 4, 60, 17) inView: view];
    expect(NSMinX(expanded) == 3 && NSMinY(expanded) == 4);
    expect(NSWidth(expanded) == size.width + 1 && NSHeight(expanded) == size.height + 1);
    expect(NSIsEmptyRect([label expansionFrameWithFrame: NSMakeRect(3, 4, 400, 17) inView: view]));
    [label setLineBreakMode: NSLineBreakByWordWrapping];
    expanded = [label expansionFrameWithFrame: NSMakeRect(0, 0, 60, 17) inView: view];
    expect(NSWidth(expanded) == 60 && NSHeight(expanded) > 30);

    NSArray *components = [label draggingImageComponentsWithFrame: NSMakeRect(5, 6, 100, 25) inView: view];
    expect([components count] == 1);
    expect([[[components lastObject] key] isEqualToString: NSDraggingImageComponentLabelKey]);
    expect(NSEqualRects([[components lastObject] frame], NSMakeRect(5, 6, 100, 25)));
}

@interface MarkedTextObserver : NSObject {
    NSUInteger _count;
}
- (NSUInteger) count;
- (void) textChanged: (NSNotification *) note;
@end

@implementation MarkedTextObserver
- (NSUInteger) count { return _count; }
- (void) textChanged: (NSNotification *) note { ++_count; }
@end

// A cell with a field editor of its own, and a delegate that has another.
@interface OwnEditorCell : NSTextFieldCell {
@public
    NSTextView *_editor;
}
@end
@implementation OwnEditorCell
- (NSTextView *) fieldEditorForView: (NSView *) view { return _editor; }
@end

@interface EditorDelegate : NSObject <NSWindowDelegate, NSTextFieldDelegate> {
@public
    NSTextView *_editor;
    int _asked;
    BOOL _refuses;
    id _proposed;
}
@end
@implementation EditorDelegate
- (id) windowWillReturnFieldEditor: (NSWindow *) window toObject: (id) client { ++_asked; return _editor; }
- (BOOL) control: (NSControl *) control isValidObject: (id) object { _proposed = [[object copy] autorelease]; return !_refuses; }
@end

static void testTextFields(void) {
    NSWindow *window = makeWindow();
    NSTextField *field = [[[NSTextField alloc] initWithFrame: NSMakeRect(10, 10, 100, 22)] autorelease];
    [[window contentView] addSubview: field];

    if (has(field, placeholderStrings)) {
        expect([[field placeholderStrings] count] == 0);
        [field setPlaceholderStrings: [NSArray arrayWithObjects: @"Search everywhere", @"Search", nil]];
        expect([[field placeholderString] isEqualToString: @"Search everywhere"] && [[field placeholderStrings] count] == 2);
        expect([[roundTrip(field) placeholderString] isEqualToString: @"Search everywhere"]);
        [field setPlaceholderString: @"Find"];
        expect([[field placeholderStrings] isEqual: [NSArray arrayWithObject: @"Find"]]);
        [field setPlaceholderAttributedStrings: [NSArray arrayWithObject:
                [[[NSAttributedString alloc] initWithString: @"Look"] autorelease]]];
        expect([[[field placeholderAttributedString] string] isEqualToString: @"Look"]);
        expect([[field placeholderStrings] count] == 0);
        [field setPlaceholderStrings: nil];
        expect([field placeholderString] == nil);
    }
    if (has(field, setLineBreakStrategy:)) {
        expect([field lineBreakStrategy] == 0);
        [field setLineBreakStrategy: NSLineBreakStrategyPushOut];
        expect([roundTrip(field) lineBreakStrategy] == NSLineBreakStrategyPushOut);
    }
    if (has(field, setResolvesNaturalAlignmentWithBaseWritingDirection:)) {
        [field setResolvesNaturalAlignmentWithBaseWritingDirection: YES];
        expect([roundTrip(field) resolvesNaturalAlignmentWithBaseWritingDirection]);
    }
    [field setImportsGraphics: YES];
    expect([field importsGraphics] && [field allowsEditingTextAttributes]);
    [field setImportsGraphics: NO];
    [field setTitleWithMnemonic: @"&File"];
    expect([[field stringValue] isEqualToString: @"&File"]);

    NSTextView *editor = [[[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, 100, 20)] autorelease];
    [field selectWithFrame: [field bounds] editor: editor delegate: nil start: 2 length: 2];
    expect([[editor string] isEqualToString: @"&File"] && NSEqualRanges([editor selectedRange], NSMakeRange(2, 2)));
    [field endEditing: editor];

    // The cell's own editor comes before the delegate's.
    EditorDelegate *delegate = [[[EditorDelegate alloc] init] autorelease];
    delegate->_editor = [[[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, 9, 9)] autorelease];
    [window setDelegate: delegate];
    expect([window fieldEditor: YES forObject: field] == delegate->_editor && delegate->_asked == 1);
    OwnEditorCell *cell = [[[OwnEditorCell alloc] initTextCell: @"own"] autorelease];
    cell->_editor = [[[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, 9, 9)] autorelease];
    NSTextField *own = [[[NSTextField alloc] initWithFrame: NSMakeRect(10, 40, 100, 22)] autorelease];
    [own setCell: cell];
    [[window contentView] addSubview: own];
    expect([window fieldEditor: YES forObject: own] == cell->_editor && delegate->_asked == 1);
    [window setDelegate: nil];

    // The delegate of a field can refuse what was typed.
    [field setStringValue: @"old"];
    [field setDelegate: delegate];
    [window makeKeyAndOrderFront: nil];
    [window makeFirstResponder: field];
    NSTextView *typing = (NSTextView *) [field currentEditor];
    [typing insertText: @"new" replacementRange: NSMakeRange(0, [[typing string] length])];
    delegate->_refuses = YES;
    expect(![window makeFirstResponder: nil] && [delegate->_proposed isEqual: @"new"]);
    delegate->_refuses = NO;
    expect([window makeFirstResponder: nil] && [[field stringValue] isEqualToString: @"new"]);
    [field setDelegate: nil];

    // Marked text is no change of the text, unless the cell asks to be told.
    MarkedTextObserver *observer = [[[MarkedTextObserver alloc] init] autorelease];
    NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
    for (int wanted = 0; wanted < 2; ++wanted) {
        [(NSTextFieldCell *) [field cell] setWantsNotificationForMarkedText: wanted];
        [window makeFirstResponder: field];
        typing = (NSTextView *) [field currentEditor];
        NSUInteger count = [observer count];
        [center addObserver: observer selector: @selector(textChanged:) name: NSTextDidChangeNotification object: typing];
        [typing setMarkedText: @"a" selectedRange: NSMakeRange(1, 0) replacementRange: NSMakeRange(NSNotFound, 0)];
        expect([typing hasMarkedText] && [observer count] - count == (NSUInteger) wanted);
        [center removeObserver: observer];
        [window makeFirstResponder: nil];
    }
    [window orderOut: nil];
}

static void testButtons(void) {
    NSButton *button = [NSButton buttonWithTitle: @"A longer title" target: nil action: NULL];
    NSImage *image = [[[NSImage alloc] initWithSize: NSMakeSize(16, 16)] autorelease];
    [button setImage: image];
    [button setImagePosition: NSImageLeft];
    NSUserInterfaceCompressionOptions *hideImages = [NSUserInterfaceCompressionOptions hideImagesOption];
    NSUserInterfaceCompressionOptions *hideText = [NSUserInterfaceCompressionOptions hideTextOption];
    NSSize whole = [button minimumSizeWithPrioritizedCompressionOptions: [NSArray array]];
    NSSize withoutImage = [button minimumSizeWithPrioritizedCompressionOptions: [NSArray arrayWithObject: hideImages]];
    NSSize withoutText = [button minimumSizeWithPrioritizedCompressionOptions: [NSArray arrayWithObject: hideText]];
    // macOS 26 takes nothing off for either.
    if (whole.width != withoutText.width || NSAppKitVersionNumber < 2000)
        expect(whole.width > withoutImage.width && withoutImage.width > withoutText.width);
    expect([[button activeCompressionOptions] isEmpty]);
    CGFloat width = [button intrinsicContentSize].width;
    [button compressWithPrioritizedCompressionOptions: [NSArray arrayWithObject: hideText]];
    expect([[button activeCompressionOptions] isEqual: hideText]);
    // macOS 26 reports the option and keeps the intrinsic size.
    expect([button intrinsicContentSize].width <= width);
    [button compressWithPrioritizedCompressionOptions: [NSArray array]];
    expect([[button activeCompressionOptions] isEmpty] && [button intrinsicContentSize].width == width);

    [button setMaxAcceleratorLevel: 3];
    expect([button maxAcceleratorLevel] == 1);
    [button setButtonType: NSButtonTypeMultiLevelAccelerator];
    [button setMaxAcceleratorLevel: 3];
    expect([button maxAcceleratorLevel] == 3 && [roundTrip(button) maxAcceleratorLevel] == 3);
    NSButton *other = [NSButton buttonWithTitle: @"B" target: nil action: NULL];
    [other setButtonType: NSButtonTypeMultiLevelAccelerator];
    expect([other maxAcceleratorLevel] == 2);
}

@interface TellingController : NSViewController {
@public
    NSViewController *_told;
    int _times, _transitions;
}
@end
@implementation TellingController
- (void) preferredContentSizeDidChangeForViewController: (NSViewController *) controller { _told = controller; ++_times; }
- (void) viewWillTransitionToSize: (NSSize) size { ++_transitions; }
@end

static TellingController *makeController(void) {
    TellingController *controller = [[[TellingController alloc] init] autorelease];
    [controller setView: [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 200, 100)] autorelease]];
    return controller;
}

static void testControllers(void) {
    NSViewController *empty = [[[NSViewController alloc] init] autorelease];
    expect(!has(empty, viewIfLoaded) || [empty viewIfLoaded] == nil);
    expect([empty extensionContext] == nil);
    expect(NSEqualSizes([empty preferredMinimumSize], NSMakeSize(20, 20)));
    expect([empty preferredMaximumSize].width == CGFLOAT_MAX && [empty preferredMaximumSize].height == CGFLOAT_MAX);

    TellingController *parent = makeController(), *child = makeController();
    NSWindow *window = makeWindow();
    [window setContentViewController: parent];
    [parent addChildViewController: child];
    [[parent view] addSubview: [child view]];
    runFor(0.05);
    parent->_times = 0;
    [child setPreferredContentSize: NSMakeSize(80, 40)];
    [child setPreferredContentSize: NSMakeSize(90, 40)];
    expect(parent->_times == 0);
    runFor(0.05);
    expect(parent->_times == 1 && parent->_told == child);
    [child setPreferredContentSize: NSMakeSize(90, 40)];
    runFor(0.05);
    expect(parent->_times == 1);
    [window setContentSize: NSMakeSize(500, 300)];
    [[child view] setFrameSize: NSMakeSize(20, 20)];
    expect(parent->_transitions == 0 && child->_transitions == 0);

    // A window that is not presented stays.
    NSWindowController *controller = [[[NSWindowController alloc] initWithWindow: window] autorelease];
    [window orderFront: nil];
    [controller dismissController: nil];
    expect([window isVisible]);
    [window orderOut: nil];
    if (has(controller, previewRepresentableActivityItems)) {
        expect([controller previewRepresentableActivityItems] == nil);
        [controller setPreviewRepresentableActivityItems: [NSArray arrayWithObject: @"Preview"]];
        expect([[controller previewRepresentableActivityItems] count] == 1);
    }
}

static void testSplitViews(void) {
    NSSplitView *split = [[[NSSplitView alloc] initWithFrame: NSMakeRect(0, 0, 400, 100)] autorelease];
    NSSplitViewDividerStyle style = [split dividerStyle];
    expect(![split isPaneSplitter]);
    [split setIsPaneSplitter: YES];
    expect([split isPaneSplitter] && [split dividerStyle] == style && [roundTrip(split) isPaneSplitter]);

    NSSplitViewItem *plain = [NSSplitViewItem splitViewItemWithViewController: makeController()];
    NSSplitViewItem *sidebar = [NSSplitViewItem sidebarWithViewController: makeController()];
    NSSplitViewItem *list = [NSSplitViewItem contentListWithViewController: makeController()];
    CGFloat unspecified = NSSplitViewItemUnspecifiedDimension;
    expect([plain automaticMaximumThickness] == unspecified && [plain preferredThicknessFraction] == unspecified);
    expect([sidebar automaticMaximumThickness] == 250 && fabs([sidebar preferredThicknessFraction] - 0.15) < 0.001);
    expect([list automaticMaximumThickness] == 576 && fabs([list preferredThicknessFraction] - 0.33) < 0.001);
    expect(![plain canCollapseFromWindowResize] && [sidebar canCollapseFromWindowResize]);
    [sidebar setCanCollapse: NO];
    expect(![sidebar canCollapseFromWindowResize]);
    [sidebar setCanCollapse: YES];
    expect([sidebar canCollapseFromWindowResize]);
    [list setAutomaticMaximumThickness: 330];
    expect([roundTrip(list) automaticMaximumThickness] == 330);

    NSSplitViewController *controller = [[[NSSplitViewController alloc] init] autorelease];
    expect([controller minimumThicknessForInlineSidebars] == NSSplitViewControllerAutomaticDimension);
    [controller addSplitViewItem: sidebar];
    [controller addSplitViewItem: plain];
    [controller view];
    expect(![controller splitView: [controller splitView] shouldCollapseSubview: [[[controller splitView] subviews] objectAtIndex: 0]
            forDoubleClickOnDividerAtIndex: 0]);
    NSMenuItem *item = [[[NSMenuItem alloc] initWithTitle: @"x" action: @selector(toggleSidebar:) keyEquivalent: @""] autorelease];
    expect([controller validateUserInterfaceItem: item] && [[item title] isEqualToString: @"Hide Sidebar"]);
    [sidebar setCanCollapse: NO];
    expect(![controller validateUserInterfaceItem: item]);
    [item setAction: @selector(orderFrontFontPanel:)];
    expect([controller validateUserInterfaceItem: item]);
    if (has(controller, toggleInspector:)) {
        [item setAction: @selector(toggleInspector:)];
        expect(![controller validateUserInterfaceItem: item]);
        NSSplitViewItem *inspector = [NSSplitViewItem inspectorWithViewController: makeController()];
        expect(![inspector canCollapseFromWindowResize]);
        [controller addSplitViewItem: inspector];
        expect([controller validateUserInterfaceItem: item]);
        BOOL collapsed = [inspector isCollapsed];
        [controller toggleInspector: nil];
        expect([inspector isCollapsed] != collapsed);
    }
}

@interface TabCounter : NSObject <NSTabViewDelegate> {
@public
    int _changes;
}
@end
@implementation TabCounter
- (void) tabViewDidChangeNumberOfTabViewItems: (NSTabView *) tabView { ++_changes; }
@end

static void testContainers(void) {
    NSStackView *stack = [[[NSStackView alloc] initWithFrame: NSMakeRect(0, 0, 200, 100)] autorelease];
    [stack setHasEqualSpacing: YES];
    expect([stack hasEqualSpacing] && [stack distribution] == NSStackViewDistributionEqualSpacing);
    [stack setHasEqualSpacing: NO];
    expect(![stack hasEqualSpacing] && [stack distribution] == NSStackViewDistributionGravityAreas);

    NSTabView *tabs = [[[NSTabView alloc] initWithFrame: NSMakeRect(0, 0, 200, 100)] autorelease];
    TabCounter *counter = [[[TabCounter alloc] init] autorelease];
    [tabs setDelegate: counter];
    [tabs selectNextTabViewItem: nil];
    expect([tabs selectedTabViewItem] == nil);
    NSTabViewItem *first = [[[NSTabViewItem alloc] initWithIdentifier: @"first"] autorelease];
    NSTabViewItem *last = [[[NSTabViewItem alloc] initWithIdentifier: @"last"] autorelease];
    NSArray *items = [NSArray arrayWithObjects: first, last, nil];
    [tabs setTabViewItems: items];
    expect(counter->_changes > 0 && [tabs selectedTabViewItem] == first);
    int changes = counter->_changes;
    [tabs setTabViewItems: items];
    expect(counter->_changes == changes);
    [tabs selectPreviousTabViewItem: nil];
    expect([tabs selectedTabViewItem] == first);
    [tabs selectNextTabViewItem: nil];
    expect([tabs selectedTabViewItem] == last);
    [tabs selectNextTabViewItem: nil];
    expect([tabs selectedTabViewItem] == last);
    [tabs setControlTint: NSGraphiteControlTint];
    NSTabView *decoded = roundTrip(tabs);
    expect([decoded controlTint] == NSGraphiteControlTint && [decoded numberOfTabViewItems] == 2);
    expect([[[decoded selectedTabViewItem] identifier] isEqual: @"last"]);
    [tabs setTabViewItems: [NSArray arrayWithObject: last]];
    expect([tabs selectedTabViewItem] == last && [first tabView] == nil);
    [tabs setDelegate: nil];
}

static void testViews(void) {
    NSView *view = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 30, 30)] autorelease];
    expect([view pressureConfiguration] == nil && [view candidateListTouchBarItem] == nil);
    NSPressureConfiguration *pressure = [[[NSPressureConfiguration alloc] initWithPressureBehavior:
            NSPressureBehaviorPrimaryClick] autorelease];
    [view setPressureConfiguration: pressure];
    expect([view pressureConfiguration] == pressure);

    NSVisualEffectView *effect = [[[NSVisualEffectView alloc] initWithFrame: NSMakeRect(0, 0, 30, 30)] autorelease];
    [effect setAppearance: [NSAppearance appearanceNamed: NSAppearanceNameVibrantDark]];
    expect([effect interiorBackgroundStyle] == NSBackgroundStyleLight);
    [effect setMaterial: NSVisualEffectMaterialSelection];
    [effect setEmphasized: YES];
    expect([effect interiorBackgroundStyle] == NSBackgroundStyleDark);

    expect([NSScroller isCompatibleWithOverlayScrollers]);
    expect([NSScroller scrollerWidthForControlSize: NSControlSizeSmall] ==
           [NSScroller scrollerWidthForControlSize: NSControlSizeSmall scrollerStyle: NSScrollerStyleLegacy]);

    NSImageView *imageView = [[[NSImageView alloc] initWithFrame: NSMakeRect(0, 0, 30, 30)] autorelease];
    if (has(imageView, removeAllSymbolEffects)) {
        NSImage *image = [[[NSImage alloc] initWithSize: NSMakeSize(10, 10)] autorelease];
        [imageView setImage: image];
        [imageView removeAllSymbolEffects];
        expect([imageView image] == image);
    }

    NSResponder *responder = [[[NSResponder alloc] init] autorelease];
    expect(![responder performMnemonic: @"a"] && [responder validateProposedFirstResponder: responder forEvent: nil]);
    expect(![responder wantsForwardedScrollEventsForAxis: NSEventGestureAxisVertical]);
    expect(![responder wantsScrollEventsForSwipeTrackingOnAxis: NSEventGestureAxisHorizontal]);
    // Declared, for programs to implement.
    expect(!has(responder, performTextFinderAction:) && !has(view, rulerView:shouldAddMarker:));
}

#if __BLOCKS__
static void testSharing(NSWindow *window) {
    if (!has(window, transferWindowSharingToWindow:completionHandler:))
        return;
    expect(![window hasActiveWindowSharingSession]);
    __block NSInteger code = 0;
    [window transferWindowSharingToWindow: window completionHandler: ^(NSError *error) { code = [error code]; }];
    expect(code == NSWindowSharingRequestNoEligibleSession);
}
#endif

static void testWindow(void) {
    NSWindow *window = makeWindow();
    expect(![window isFloatingPanel] && ![window isModalPanel] && [window isZoomable]);
    [window setStyleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskResizable];
    expect(![window isZoomable]);
    [window setStyleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskMiniaturizable];
    expect(![window isZoomable]);
    NSModalSession session = [NSApp beginModalSessionForWindow: window];
    expect([window isModalPanel]);
    [NSApp endModalSession: session];
    [window orderOut: nil];

    NSWindow *windows[3];
    for (int i = 0; i < 3; ++i) {
        windows[i] = makeWindow();
        [windows[i] orderFront: nil];
        runFor(0.3);
    }
    // Counted from one.
    [windows[2] setOrderedIndex: 3];
    runFor(0.1);
    NSArray *ordered = [NSApp orderedWindows];
    expect([ordered indexOfObject: windows[2]] >= 1);
    [windows[2] setOrderedIndex: 1];
    runFor(0.1);
    expect([[NSApp orderedWindows] objectAtIndex: 0] == windows[2] && [windows[2] orderedIndex] == 1);
    [windows[2] setOrderedIndex: 2];
    runFor(0.1);
    expect([[NSApp orderedWindows] indexOfObject: windows[2]] <= 1);
    for (int i = 0; i < 3; ++i)
        [windows[i] orderOut: nil];
#if __BLOCKS__
    testSharing(window);
#endif
}

int main(void) {
    static void (*const tests[])(void) = {
        testAmbiguity,
        testContentSizeConstraints,
        testMargins,
        testHits,
        testCells,
        testTextFields,
        testButtons,
        testControllers,
        testSplitViews,
        testContainers,
        testViews,
        testWindow,
        testVisualization,
    };
    [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];
    [NSApp setActivationPolicy: NSApplicationActivationPolicyAccessory];
    for (unsigned i = 0; i < sizeof(tests) / sizeof(*tests); ++i) {
        NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
        tests[i]();
        [pool drain];
    }
    puts(failures ? "FAIL" : "PASS");
    return failures != 0;
}
