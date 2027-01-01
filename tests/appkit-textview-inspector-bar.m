// CFLAGS: -framework AppKit
/*
Guest test: the formatting bar of a text view with usesInspectorBar, which Apple's TextEdit sample sets on rich text
views (src/external/TextEdit/DocumentWindowController.m:397). Its controls change the text storage through the text view,
so undo works, and show the attributes at the selection. No bar without usesInspectorBar.
Deletion probe: drop -_updateInspectorBar from setUsesInspectorBar: and "the bar is there with usesInspectorBar"
reports FAIL and the test stops.
*/
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
static void expect(BOOL pass, const char *name) {
    fprintf(stderr, "%s %s\n", pass ? "PASS" : "FAIL", name);
    if (!pass)
        failures++;
}

@interface BarUndoDelegate : NSObject {
    NSUndoManager *undoManager;
}
- (NSUndoManager *) undoManagerForTextView: (NSTextView *) view;
@end
@implementation BarUndoDelegate
- (id) init {
    if ((self = [super init]))
        undoManager = [[NSUndoManager alloc] init];
    return self;
}
- (NSUndoManager *) undoManagerForTextView: (NSTextView *) view {
    return undoManager;
}
@end

static NSView *barOf(NSScrollView *scrollView) {
    for (NSView *view in [scrollView subviews])
        if ([view isKindOfClass: NSClassFromString(@"_NSTextInspectorBarView")])
            return view;
    return nil;
}

static id control(NSView *bar, NSString *toolTip) {
    for (NSView *view in [bar subviews])
        if ([[view toolTip] isEqualToString: toolTip])
            return view;
    return nil;
}

static void choose(NSPopUpButton *popUp, NSString *title) {
    [popUp selectItemWithTitle: title];
    [popUp sendAction: [popUp action] to: [popUp target]];
}

static void segment(NSSegmentedControl *segments, NSInteger index) {
    [segments setSelectedSegment: index];
    [segments sendAction: [segments action] to: [segments target]];
}

static id attribute(NSTextView *view, NSString *name, NSUInteger index) {
    return [[view textStorage] attribute: name atIndex: index effectiveRange: NULL];
}

static BOOL isBold(NSTextView *view, NSUInteger index) {
    return ([[NSFontManager sharedFontManager] traitsOfFont: attribute(view, NSFontAttributeName, index)] &
            NSBoldFontMask) != 0;
}

static NSInteger alignmentAt(NSTextView *view, NSUInteger index) {
    return [(NSParagraphStyle *) attribute(view, NSParagraphStyleAttributeName, index) alignment];
}

@interface BarVetoDelegate : NSObject
@end
@implementation BarVetoDelegate
- (BOOL) textView: (NSTextView *) view shouldChangeTextInRange: (NSRange) range replacementString: (NSString *) string {
    return NO;
}
@end

static NSTextView *textView(NSString *string) {
    NSTextView *view = [[[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, 600, 100)] autorelease];
    [view setString: string];
    [[view textStorage] addAttribute: NSFontAttributeName
                               value: [NSFont fontWithName: @"Helvetica" size: 12]
                               range: NSMakeRange(0, [string length])];
    return view;
}

// A scroll view whose document holds the two views.
static NSScrollView *scrollViewOfTwo(NSTextView *first, NSTextView *second) {
    NSScrollView *scrollView = [[[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, 600, 300)] autorelease];
    NSView *pages = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 600, 200)] autorelease];
    [second setFrameOrigin: NSMakePoint(0, 100)];
    [pages addSubview: first];
    [pages addSubview: second];
    [scrollView setDocumentView: pages];
    return scrollView;
}

// The pages of a document: two views of one layout manager, and only the first is told to use the bar
// (TextEdit's DocumentWindowController.m:394-397).
static void testPages(void) {
    NSTextView *first = textView(@"first\nsecond");
    NSTextContainer *container = [[[NSTextContainer alloc] initWithContainerSize: NSMakeSize(600, 100)] autorelease];
    NSTextView *second = [[[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, 600, 100)
                                              textContainer: container] autorelease];
    NSScrollView *scrollView = scrollViewOfTwo(first, second);
    [[first layoutManager] addTextContainer: container];

    [first setUsesInspectorBar: YES];
    expect([second usesInspectorBar], "the views of one layout manager share usesInspectorBar");
    [second becomeFirstResponder];
    [first setSelectedRange: NSMakeRange(0, 5)];
    [second setSelectedRange: NSMakeRange(6, 6)];
    [(NSButton *) control(barOf(scrollView), @"Bold") performClick: nil];
    expect(isBold(first, 6) && !isBold(first, 0), "the bar changes the selection of the focused page");
    [second setUsesInspectorBar: NO];
    expect(barOf(scrollView) == nil && ![first usesInspectorBar], "turning it off on a page turns it off for all");
}

// A page: the view is made first and its container added to the layout manager afterwards
// (DocumentWindowController.m:480, :490-491).
static NSTextView *pageView(NSTextContainer **container) {
    *container = [[[NSTextContainer alloc] initWithContainerSize: NSMakeSize(600, 100)] autorelease];
    return [[[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, 600, 100) textContainer: *container] autorelease];
}

// Wrap to Page on and off: the new view's container joins before the old one's goes
// (DocumentWindowController.m:540-543, :572-579). Switching on, the view is in place before its container joins.
static void testSwitchingViews(void) {
    NSTextView *first = textView(@"first");
    NSLayoutManager *layoutManager = [first layoutManager];
    NSScrollView *scrollView = [[[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, 600, 300)] autorelease];
    // In a window, as in the app: that is how a page hears that its superview has left.
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 600, 300)
                                                   styleMask: NSTitledWindowMask
                                                     backing: NSBackingStoreBuffered
                                                       defer: YES];
    [window setContentView: scrollView];
    [scrollView setDocumentView: first];
    [first setUsesInspectorBar: YES];

    NSTextContainer *container = nil;
    NSTextView *page = pageView(&container);
    NSView *pages = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 600, 200)] autorelease];
    [pages addSubview: page];
    [scrollView setDocumentView: pages];
    [layoutManager addTextContainer: container];
    [layoutManager removeTextContainerAtIndex: 0];
    expect([page usesInspectorBar] && [barOf(scrollView) performSelector: @selector(client)] == page,
           "the bar stays when the text moves to pages");

    NSTextView *whole = pageView(&container);
    [scrollView setDocumentView: whole];
    [layoutManager addTextContainer: container];
    [layoutManager removeTextContainerAtIndex: 0];
    expect([whole usesInspectorBar] && [barOf(scrollView) performSelector: @selector(client)] == whole,
           "and when it moves back to one view");

    // Back once more in the sample's own order: the container joins first, then the pages' containers go and the view
    // enters the scroll view (DocumentWindowController.m:573, :579, :595).
    page = pageView(&container);
    pages = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 600, 200)] autorelease];
    [pages addSubview: page];
    [scrollView setDocumentView: pages];
    [layoutManager addTextContainer: container];
    [layoutManager removeTextContainerAtIndex: 0];
    whole = pageView(&container);
    [layoutManager insertTextContainer: container atIndex: 0];
    [layoutManager removeTextContainerAtIndex: 1];
    [scrollView setDocumentView: whole];
    expect([whole usesInspectorBar] && [barOf(scrollView) performSelector: @selector(client)] == whole,
           "also when the container joins before the view is in the scroll view");
}

// The views already in a layout manager decide for one that moves to it.
static void testMovingView(void) {
    NSTextView *staying = textView(@"staying");
    NSTextView *moving = textView(@"moving");
    NSScrollView *scrollView = scrollViewOfTwo(staying, moving);
    [moving setUsesInspectorBar: YES];

    NSTextContainer *container = [[[moving textContainer] retain] autorelease];
    [[moving layoutManager] removeTextContainerAtIndex: 0];
    [[staying layoutManager] addTextContainer: container];
    expect(![moving usesInspectorBar] && ![staying usesInspectorBar] && barOf(scrollView) == nil,
           "a view takes the setting of the layout manager it moves to");
}

// A scroll view so low that the title bar of a full size content window leaves less than the bar's height.
static void testUnderTitleBar(void) {
    NSWindow *window = [[[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 600, 300)
                                                    styleMask: NSTitledWindowMask | NSFullSizeContentViewWindowMask
                                                      backing: NSBackingStoreBuffered
                                                        defer: YES] autorelease];
    [window setReleasedWhenClosed: NO];
    // Darling leaves an opaque title bar to the window manager, outside the frame, where it covers nothing.
    [window setTitlebarAppearsTransparent: YES];
    NSScrollView *scrollView = [[[NSScrollView alloc] initWithFrame: NSMakeRect(0, 260, 600, 40)] autorelease];
    [[window contentView] addSubview: scrollView];
    NSTextView *view = [[[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, 600, 40)] autorelease];
    [scrollView setDocumentView: view];
    [view setUsesInspectorBar: YES];
    [window layoutIfNeeded];

    CGFloat covered = [scrollView safeAreaInsets].top;
    NSRect frame = [barOf(scrollView) frame];
    fprintf(stderr, "low bar: covered %g, bar y %g height %g\n", covered, NSMinY(frame), NSHeight(frame));
    expect(covered > 0 && NSMinY(frame) >= covered && NSMaxY(frame) <= 40, "a low bar stays below the title bar");
}

// A text view from a nib has the setting from its archive (bit 31 of the shared data's flags).
static void testNib(void) {
    NSString *archive = @"<?xml version=\"1.0\" encoding=\"UTF-8\"?><plist version=\"1.0\"><dict>"
            @"<key>$archiver</key><string>NSKeyedArchiver</string><key>$version</key><integer>100000</integer>"
            @"<key>$top</key><dict><key>root</key><dict><key>CF$UID</key><integer>1</integer></dict></dict>"
            @"<key>$objects</key><array><string>$null</string>"
            @"<dict><key>$class</key><dict><key>CF$UID</key><integer>3</integer></dict>"
            @"<key>NSTVFlags</key><integer>0</integer>"
            @"<key>NSSharedData</key><dict><key>CF$UID</key><integer>2</integer></dict></dict>"
            @"<dict><key>$class</key><dict><key>CF$UID</key><integer>4</integer></dict>"
            @"<key>NSFlags</key><integer>-2147483641</integer></dict>"
            @"<dict><key>$classname</key><string>NSTextView</string><key>$classes</key><array>"
            @"<string>NSTextView</string><string>NSText</string><string>NSView</string>"
            @"<string>NSResponder</string><string>NSObject</string></array></dict>"
            @"<dict><key>$classname</key><string>NSTextViewSharedData</string><key>$classes</key><array>"
            @"<string>NSTextViewSharedData</string><string>NSObject</string></array></dict>"
            @"</array></dict></plist>";
    NSTextView *view = [NSKeyedUnarchiver unarchiveObjectWithData: [archive dataUsingEncoding: NSUTF8StringEncoding]];
    NSScrollView *scrollView = [[[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, 600, 300)] autorelease];
    [scrollView setDocumentView: view];
    expect(view != nil && [view usesInspectorBar] && barOf(scrollView) != nil, "a text view from a nib gets its bar");
}

// Two texts in one scroll view: the bar passes on when its view leaves or stops using it.
static void testHandOver(void) {
    NSTextView *first = textView(@"first");
    NSTextView *second = textView(@"second");
    NSScrollView *scrollView = scrollViewOfTwo(first, second);
    [first setUsesInspectorBar: YES];
    [second setUsesInspectorBar: YES];
    [first setUsesInspectorBar: NO];
    expect(barOf(scrollView) != nil, "the bar stays for the other view");
    [second setSelectedRange: NSMakeRange(0, 6)];
    [(NSButton *) control(barOf(scrollView), @"Bold") performClick: nil];
    expect(isBold(second, 0) && !isBold(first, 0), "and drives it");
    [first setUsesInspectorBar: YES];
    [second removeFromSuperview];
    expect(barOf(scrollView) != nil, "the bar stays when its view leaves");
    [first setSelectedRange: NSMakeRange(0, 5)];
    [(NSButton *) control(barOf(scrollView), @"Bold") performClick: nil];
    expect(isBold(first, 0), "and drives the one that is left");
    [first removeFromSuperview];
    expect(barOf(scrollView) == nil, "and goes with the last one");
}

// Outside a window the bar passes on without an update: seen as in testLeavingWindow. A low scroll view holds its bar.
static void testHandOverOutsideWindow(void) {
    NSTextView *first = textView(@"first");
    NSTextView *second = textView(@"second");
    NSScrollView *scrollView = scrollViewOfTwo(first, second);
    [first setUsesInspectorBar: YES];
    [second setUsesInspectorBar: YES];
    [second setSelectedRange: NSMakeRange(0, 6)];
    [[second textStorage] addAttribute: NSFontAttributeName
                                 value: [NSFont fontWithName: @"Helvetica-Bold" size: 12]
                                 range: NSMakeRange(0, 6)];
    [first removeFromSuperview];
    expect([barOf(scrollView) performSelector: @selector(client)] == second &&
                   [(NSButton *) control(barOf(scrollView), @"Bold") state] == NSOffState,
           "no update of a bar handed over outside a window");

    [scrollView setFrameSize: NSMakeSize(600, 20)];
    NSRect frame = [barOf(scrollView) frame];
    expect(NSMinY(frame) >= 0 && NSMaxY(frame) <= 20, "the bar stays inside a low scroll view");
}

// Both views leave the window together with the view that holds them. The bar passes from the first to the second on the
// way, which has its window still but no scroll view, and must not update from it.
static void testViewsLeaveWindow(void) {
    NSTextView *first = textView(@"first");
    NSTextView *second = textView(@"second");
    NSScrollView *scrollView = scrollViewOfTwo(first, second);
    NSWindow *window = [[[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 600, 300)
                                                    styleMask: NSTitledWindowMask
                                                      backing: NSBackingStoreBuffered
                                                        defer: YES] autorelease];
    [window setReleasedWhenClosed: NO];
    [window setContentView: scrollView];
    [first setUsesInspectorBar: YES];
    [second setUsesInspectorBar: YES];
    [second setSelectedRange: NSMakeRange(0, 6)];
    [[second textStorage] addAttribute: NSFontAttributeName
                                 value: [NSFont fontWithName: @"Helvetica-Bold" size: 12]
                                 range: NSMakeRange(0, 6)];
    NSView *bar = [[barOf(scrollView) retain] autorelease];
    NSButton *bold = control(bar, @"Bold");

    [scrollView setDocumentView: [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 600, 200)] autorelease]];
    expect(barOf(scrollView) == nil && [bold state] == NSOffState,
           "no update from a view that is leaving the scroll view");
}

// A view deallocated inside its clip view, without leaving it first: the bar must forget it.
static void testViewGoesFirst(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    NSScrollView *scrollView = [[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, 600, 300)];
    NSTextView *view = textView(@"first");
    [scrollView setDocumentView: view];
    [view setUsesInspectorBar: YES];
    [scrollView setContentView: [[[NSClipView alloc] initWithFrame: NSMakeRect(0, 0, 600, 300)] autorelease]];
    [pool drain];

    NSView *bar = barOf(scrollView);
    expect(bar != nil, "the scroll view still has the bar");
    expect([bar performSelector: @selector(client)] == nil, "and the bar has forgotten the view that is gone");
    [(NSButton *) control(bar, @"Bold") performClick: nil];
    [scrollView release];
}

// Storage that arrives after two views joined a layout manager keeps the setting of the first.
static void testLateStorage(void) {
    NSLayoutManager *layoutManager = [[[NSLayoutManager alloc] init] autorelease];
    NSTextContainer *container = nil;
    NSTextView *first = pageView(&container);
    [layoutManager addTextContainer: container];
    [first setUsesInspectorBar: YES];
    NSTextView *second = pageView(&container);
    [layoutManager addTextContainer: container];
    expect([second usesInspectorBar], "a view takes the setting of a layout manager without storage");

    NSTextStorage *storage = [[[NSTextStorage alloc] initWithString: @"late"] autorelease];
    [layoutManager replaceTextStorage: storage];
    expect([first usesInspectorBar] && [second usesInspectorBar], "and the setting stays when the storage arrives");
}

// A window that goes takes its views out while their storage may be gone, so the bar is not updated then. Seen here
// through a change of the storage that sends no notification: the button must not follow it yet.
static void testLeavingWindow(void) {
    NSTextView *view = textView(@"first");
    NSScrollView *scrollView = [[[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, 600, 300)] autorelease];
    NSWindow *window = [[[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 600, 300)
                                                    styleMask: NSTitledWindowMask
                                                      backing: NSBackingStoreBuffered
                                                        defer: YES] autorelease];
    [window setReleasedWhenClosed: NO];
    [window setContentView: scrollView];
    [scrollView setDocumentView: view];
    [view setUsesInspectorBar: YES];
    [view setSelectedRange: NSMakeRange(0, 5)];
    NSButton *bold = control(barOf(scrollView), @"Bold");

    [[view textStorage] addAttribute: NSFontAttributeName
                               value: [NSFont fontWithName: @"Helvetica-Bold" size: 12]
                               range: NSMakeRange(0, 5)];
    [window setContentView: [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 600, 300)] autorelease]];
    expect([bold state] == NSOffState, "no update of the bar when the window goes away");
    [window setContentView: scrollView];
    expect([bold state] == NSOnState, "and one when there is a window again");
}

// A delegate that refuses, and a paragraph that is in no list.
static void testRefusedAndNoList(void) {
    NSTextView *view = textView(@"first");
    NSScrollView *scrollView = [[[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, 600, 300)] autorelease];
    NSMutableParagraphStyle *indented = [[[NSMutableParagraphStyle alloc] init] autorelease];
    [indented setHeadIndent: 20];
    [[view textStorage] addAttribute: NSParagraphStyleAttributeName value: indented range: NSMakeRange(0, 5)];
    [scrollView setDocumentView: view];
    [view setUsesInspectorBar: YES];
    [view setSelectedRange: NSMakeRange(0, 5)];
    NSView *bar = barOf(scrollView);

    choose(control(bar, @"List"), @"No list");
    expect([(NSParagraphStyle *) attribute(view, NSParagraphStyleAttributeName, 0) headIndent] == 20 &&
                   [[view string] isEqualToString: @"first"],
           "No list leaves an indented paragraph alone");

    BarVetoDelegate *veto = [[[BarVetoDelegate alloc] init] autorelease];
    [view setDelegate: (id) veto];
    choose(control(bar, @"List"), @"Bullets");
    expect([[view string] isEqualToString: @"first"] &&
                   [[(NSPopUpButton *) control(bar, @"List") titleOfSelectedItem] isEqualToString: @"No list"],
           "a refused list changes nothing");
    choose(control(bar, @"Line spacing"), @"2.0");
    expect([[(NSPopUpButton *) control(bar, @"Line spacing") titleOfSelectedItem] isEqualToString: @"1.0"],
           "a refused line spacing is not shown");
    [view setDelegate: nil];
}

// Return does not add a marker: what is typed then is no marker, and changing the list keeps it.
static void testTypedTextStays(void) {
    NSTextView *view = textView(@"item");
    NSScrollView *scrollView = [[[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, 600, 300)] autorelease];
    [scrollView setDocumentView: view];
    [view setUsesInspectorBar: YES];
    [view setSelectedRange: NSMakeRange(0, 4)];
    NSView *list = control(barOf(scrollView), @"List");
    NSString *disc = [NSString stringWithFormat: @"%C\t", (unichar) 0x2022];

    choose((NSPopUpButton *) list, @"Bullets");
    NSParagraphStyle *style = attribute(view, NSParagraphStyleAttributeName, 0);
    expect([style firstLineHeadIndent] == 12 && [style headIndent] == 40 && [[style tabStops] count] == 1 &&
                   [(NSTextTab *) [[style tabStops] objectAtIndex: 0] location] == 40,
           "the list layout");
    [view setSelectedRange: NSMakeRange([[view string] length], 0)];
    [view insertNewline: nil];
    [view insertText: @"name\tvalue\tmore"];
    [view setSelectedRange: NSMakeRange(0, [[view string] length])];
    choose((NSPopUpButton *) list, @"No list");
    expect([[view string] isEqualToString: @"item\nname\tvalue\tmore"], "No list removes markers, nothing typed");

    [view setSelectedRange: NSMakeRange(0, 4)];
    choose((NSPopUpButton *) list, @"Bullets");
    expect([[view string] isEqualToString: [disc stringByAppendingString: @"item\nname\tvalue\tmore"]],
           "Bullets again");
    [view setSelectedRange: NSMakeRange([disc length] + 4, 0)];
    [view insertNewline: nil];
    [view insertText: @"\ta\tb"];
    [view setSelectedRange: NSMakeRange(0, [[view string] length])];
    choose((NSPopUpButton *) list, @"Numbers");
    expect([[view string] isEqualToString: @"1.\titem\n2.\t\ta\tb\n3.\tname\tvalue\tmore"],
           "Numbers replaces the markers and keeps what was typed");

    // A typed word with a period is no letter of a short list.
    choose((NSPopUpButton *) list, @"Letters");
    [view setSelectedRange: NSMakeRange([[view string] length], 0)];
    [view insertNewline: nil];
    [view insertText: @"no.\tmay"];
    [view setSelectedRange: NSMakeRange(0, [[view string] length])];
    choose((NSPopUpButton *) list, @"No list");
    expect([[view string] isEqualToString: @"item\n\ta\tb\nname\tvalue\tmore\nno.\tmay"], "a typed word stays");

    // A list of more than 26 items has markers of two letters.
    NSMutableString *lines = [NSMutableString stringWithString: @"line"];
    for (int i = 1; i < 28; i++)
        [lines appendString: @"\nline"];
    [view setString: lines];
    [view setSelectedRange: NSMakeRange(0, [lines length])];
    choose((NSPopUpButton *) list, @"Letters");
    [view setSelectedRange: NSMakeRange(0, [[view string] length])];
    choose((NSPopUpButton *) list, @"No list");
    expect([[view string] isEqualToString: lines], "a long list loses all its markers");

    // Finding the markers must not take a search of the whole list for each item.
    for (int i = 28; i < 2000; i++)
        [lines appendString: @"\nline"];
    [view setString: lines];
    [view setSelectedRange: NSMakeRange(0, [lines length])];
    choose((NSPopUpButton *) list, @"Numbers");
    [view setSelectedRange: NSMakeRange(0, [[view string] length])];
    NSDate *start = [NSDate date];
    choose((NSPopUpButton *) list, @"No list");
    expect([[view string] isEqualToString: lines] && -[start timeIntervalSinceNow] < 5,
           "2000 items lose their list in a few seconds");

    // A marker format that gives nothing must not take a typed tab with it.
    NSMutableParagraphStyle *empty = [[[NSMutableParagraphStyle alloc] init] autorelease];
    [empty setTextLists:
                    [NSArray arrayWithObject: [[[NSTextList alloc] initWithMarkerFormat: @"" options: 0] autorelease]]];
    [view setString: @"\tx"];
    [[view textStorage] addAttribute: NSParagraphStyleAttributeName value: empty range: NSMakeRange(0, 2)];
    [view setSelectedRange: NSMakeRange(0, 2)];
    choose((NSPopUpButton *) list, @"No list");
    expect([[view string] isEqualToString: @"\tx"], "an empty marker removes nothing");
}

static NSString *marker(NSString *format) {
    return [[[[NSTextList alloc] initWithMarkerFormat: format options: 0] autorelease] markerForItemNumber: 1];
}

// The controls the checks above leave out. Which fonts there are is the system's matter, so they are looked up.
static void testOtherControls(void) {
    NSTextView *view = textView(@"item");
    NSScrollView *scrollView = [[[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, 600, 300)] autorelease];
    BarUndoDelegate *delegate = [[[BarUndoDelegate alloc] init] autorelease];
    [view setDelegate: (id) delegate];
    [view setAllowsUndo: YES];
    [scrollView setDocumentView: view];
    [view setUsesInspectorBar: YES];
    NSView *bar = barOf(scrollView);

    [view setSelectedRange: NSMakeRange(0, 4)];
    choose(control(bar, @"List"), @"Bullets");
    [[delegate undoManagerForTextView: view] undo];
    expect([[view string] isEqualToString: @"item"], "undo takes a list away");

    [view setSelectedRange: NSMakeRange(0, 4)];
    NSPopUpButton *faces = control(bar, @"Typeface");
    NSString *face = nil;
    for (NSInteger i = 0; i < [faces numberOfItems] && face == nil; i++) {
        NSString *name = [[faces itemAtIndex: i] representedObject];
        if (i != [faces indexOfSelectedItem] && [[[NSFont fontWithName: name size: 12] fontName] isEqualToString: name]) {
            face = name;
            [faces selectItemAtIndex: i];
            [faces sendAction: [faces action] to: [faces target]];
        }
    }
    expect(face != nil && [[attribute(view, NSFontAttributeName, 0) fontName] isEqualToString: face],
           "Typeface changes the selection");

    NSPopUpButton *fonts = control(bar, @"Font");
    NSString *current = [attribute(view, NSFontAttributeName, 0) familyName];
    NSString *family = nil;
    for (NSString *title in [fonts itemTitles]) {
        NSFont *other = [[NSFontManager sharedFontManager] convertFont: attribute(view, NSFontAttributeName, 0)
                                                              toFamily: title];
        if (![title isEqualToString: current] && [[other familyName] isEqualToString: title]) {
            family = title;
            break;
        }
    }
    if (family != nil)
        choose(fonts, family);
    expect(family != nil && [[attribute(view, NSFontAttributeName, 0) familyName] isEqualToString: family],
           "Font changes the family");

    [[view textStorage] addAttribute: NSFontAttributeName value: [NSFont fontWithName: @"Helvetica" size: 12]
                               range: NSMakeRange(0, 4)];
    [view setSelectedRange: NSMakeRange(0, 4)];
    [(NSButton *) control(bar, @"Italic") performClick: nil];
    expect(([[NSFontManager sharedFontManager] traitsOfFont: attribute(view, NSFontAttributeName, 0)] &
            NSItalicFontMask) != 0,
           "Italic makes the selection italic");
    [(NSButton *) control(bar, @"Underline") performClick: nil];
    expect([attribute(view, NSUnderlineStyleAttributeName, 0) integerValue] != 0, "Underline underlines it");

    choose(control(bar, @"List"), @"Dashes");
    expect([[view string] isEqualToString: [marker(NSTextListMarkerHyphen) stringByAppendingString: @"\titem"]],
           "Dashes marks the paragraph");
    [view setSelectedRange: NSMakeRange(0, [[view string] length])];
    choose(control(bar, @"List"), @"Letters");
    expect([[view string] isEqualToString: @"a.\titem"], "Letters replaces the dash");

    [view setSelectedRange: NSMakeRange([[view string] length], 0)];
    choose(control(bar, @"Line spacing"), @"1.5");
    expect([(NSParagraphStyle *) [[view typingAttributes] objectForKey: NSParagraphStyleAttributeName]
                           lineHeightMultiple] == 1.5,
           "a spacing chosen at a caret is the typing style");

    [[view textStorage] addAttribute: NSForegroundColorAttributeName value: [NSColor blueColor]
                               range: NSMakeRange(0, 2)];
    [view setSelectedRange: NSMakeRange(0, 2)];
    NSColorWell *well = control(bar, @"Text colour");
    [well activate: YES];
    [view setSelectedRange: NSMakeRange(3, 2)];
    expect(![well isActive] && [attribute(view, NSForegroundColorAttributeName, 0) isEqual: [NSColor blueColor]] &&
                   ![attribute(view, NSForegroundColorAttributeName, 3) isEqual: [NSColor blueColor]],
           "a new selection closes an open well and keeps its colours");
    [[NSColorPanel sharedColorPanel] orderOut: nil];

    [[view textStorage] addAttribute: NSBackgroundColorAttributeName value: [NSColor yellowColor]
                               range: NSMakeRange(0, 2)];
    [view setSelectedRange: NSMakeRange(0, 2)];
    NSColorWell *highlight = control(bar, @"Highlight colour");
    [highlight setColor: [NSColor colorWithDeviceRed: 0 green: 0 blue: 0 alpha: 0]];
    [highlight sendAction: [highlight action] to: [highlight target]];
    expect(attribute(view, NSBackgroundColorAttributeName, 0) == nil, "a transparent colour takes the highlight away");
}

// Opening a colour well is no choice of a colour.
static void testColorWells(void) {
    NSTextView *view = textView(@"abcdef");
    NSScrollView *scrollView = [[[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, 600, 300)] autorelease];
    [[view textStorage] addAttribute: NSForegroundColorAttributeName value: [NSColor blueColor]
                               range: NSMakeRange(0, 2)];
    [[view textStorage] addAttribute: NSBackgroundColorAttributeName value: [NSColor yellowColor]
                               range: NSMakeRange(4, 2)];
    [scrollView setDocumentView: view];
    [view setUsesInspectorBar: YES];
    [view setSelectedRange: NSMakeRange(0, 6)];
    NSColorWell *text = control(barOf(scrollView), @"Text colour");
    NSColorWell *highlight = control(barOf(scrollView), @"Highlight colour");
    expect(![text needsPanelToBecomeKey] && ![highlight needsPanelToBecomeKey], "a click on a well keeps the focus");
    expect([[highlight color] alphaComponent] == 1, "the highlight well is opaque without a highlight");

    id before = attribute(view, NSForegroundColorAttributeName, 3);
    [text activate: YES];
    [text deactivate];
    id after = attribute(view, NSForegroundColorAttributeName, 3);
    expect(after == before || [after isEqual: before], "opening the text colour well changes nothing");
    [highlight activate: YES];
    [highlight deactivate];
    expect(attribute(view, NSBackgroundColorAttributeName, 0) == nil &&
                   attribute(view, NSBackgroundColorAttributeName, 4) != nil,
           "opening the highlight well changes nothing");
    [[NSColorPanel sharedColorPanel] orderOut: nil];

    [highlight setColor: [NSColor redColor]];
    [highlight sendAction: [highlight action] to: [highlight target]];
    expect([attribute(view, NSBackgroundColorAttributeName, 0) isEqual: [NSColor redColor]],
           "a picked highlight is applied");
    [text setColor: [NSColor greenColor]];
    [text sendAction: [text action] to: [text target]];
    expect([attribute(view, NSForegroundColorAttributeName, 3) isEqual: [NSColor greenColor]],
           "a picked text colour is applied");
}

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];

    NSScrollView *scrollView = [[[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, 600, 300)] autorelease];
    NSTextView *view = [[[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, 600, 300)] autorelease];
    BarUndoDelegate *delegate = [[[BarUndoDelegate alloc] init] autorelease];
    [view setDelegate: (id) delegate];
    [view setAllowsUndo: YES];
    [view setString: @"first\nsecond"];
    [[view textStorage] addAttribute: NSFontAttributeName
                               value: [NSFont fontWithName: @"Helvetica" size: 12]
                               range: NSMakeRange(0, 12)];
    [scrollView setDocumentView: view];
    expect(barOf(scrollView) == nil, "no bar unless the view uses one");

    CGFloat top = NSMinY([[scrollView contentView] frame]);
    [view setUsesInspectorBar: YES];
    NSView *bar = barOf(scrollView);
    expect(bar != nil, "the bar is there with usesInspectorBar");
    if (bar == nil) {
        [pool drain];
        return 1;
    }
    expect(NSMinY([[scrollView contentView] frame]) >= top + NSHeight([bar frame]), "the text starts below the bar");

    NSView *lists = control(bar, @"List");
    expect(![lists isHidden] && NSMaxX([lists frame]) <= NSWidth([bar bounds]), "all controls fit a 600 point bar");
    [scrollView setFrameSize: NSMakeSize(300, 300)];
    expect([lists isHidden] && ![control(bar, @"Bold") isHidden], "a narrow bar drops its last controls");
    [scrollView setFrameSize: NSMakeSize(600, 300)];

    NSButton *bold = control(bar, @"Bold");
    [view setSelectedRange: NSMakeRange(0, 5)];
    expect([bold state] == NSOffState, "Bold is off on plain text");
    [bold performClick: nil];
    expect(isBold(view, 0) && isBold(view, 4) && !isBold(view, 6), "Bold makes the selection bold, and nothing else");
    [view setSelectedRange: NSMakeRange(6, 6)];
    expect([bold state] == NSOffState, "Bold follows the selection off");
    [view setSelectedRange: NSMakeRange(0, 5)];
    expect([bold state] == NSOnState, "Bold follows the selection on");
    [[delegate undoManagerForTextView: view] undo];
    expect(!isBold(view, 0), "undo takes the bold away");
    expect([bold state] == NSOffState, "Bold follows undo");

    [view setSelectedRange: NSMakeRange(2, 0)];
    [bold performClick: nil];
    expect(([[NSFontManager sharedFontManager]
                   traitsOfFont: [[view typingAttributes] objectForKey: NSFontAttributeName]] & NSBoldFontMask) != 0,
           "Bold at a caret changes the typing attributes");

    [view setSelectedRange: NSMakeRange(0, 5)];
    choose(control(bar, @"Size"), @"24");
    expect([attribute(view, NSFontAttributeName, 0) pointSize] == 24, "Size changes the selection");

    NSSegmentedControl *alignment = control(bar, @"Alignment");
    [view setSelectedRange: NSMakeRange(7, 1)];
    segment(alignment, 1);
    expect(alignmentAt(view, 6) == NSCenterTextAlignment, "Alignment centres the selected paragraph");
    expect(attribute(view, NSParagraphStyleAttributeName, 0) == nil || alignmentAt(view, 0) != NSCenterTextAlignment,
           "and not the other one");
    [view setSelectedRange: NSMakeRange(1, 1)];
    expect([alignment selectedSegment] == 0, "Alignment follows the selection");
    [view setSelectedRange: NSMakeRange(8, 1)];
    expect([alignment selectedSegment] == 1, "Alignment follows it back");

    choose(control(bar, @"Line spacing"), @"2.0");
    expect([(NSParagraphStyle *) attribute(view, NSParagraphStyleAttributeName, 6) lineHeightMultiple] == 2.0,
           "Line spacing changes the paragraph");

    NSString *disc = [NSString stringWithFormat: @"%C\t", (unichar) 0x2022];
    choose(control(bar, @"List"), @"Bullets");
    expect([[view string] isEqualToString: [NSString stringWithFormat: @"first\n%@second", disc]],
           "Bullets marks the paragraph");
    choose(control(bar, @"List"), @"No list");
    expect([[view string] isEqualToString: @"first\nsecond"], "No list takes the marker away");

    [view setEditable: NO];
    expect(![bold isEnabled], "the controls are off for a view that cannot be edited");

    [view setRulerVisible: NO];
    expect(barOf(scrollView) != nil, "hiding the ruler keeps the bar");
    [view setUsesInspectorBar: NO];
    expect(barOf(scrollView) == nil, "no bar once the view stops using it");
    expect(NSMinY([[scrollView contentView] frame]) == top, "and the text gets the room back");

    testPages();
    testSwitchingViews();
    testMovingView();
    testLateStorage();
    testLeavingWindow();
    testUnderTitleBar();
    testNib();
    testHandOver();
    testHandOverOutsideWindow();
    testViewsLeaveWindow();
    testViewGoesFirst();
    testRefusedAndNoList();
    testTypedTextStays();
    testOtherControls();
    testColorWells();

    fprintf(stderr, "%d failures\n", failures);
    [pool drain];
    return failures != 0;
}
