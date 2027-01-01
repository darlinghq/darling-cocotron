// CFLAGS: -framework AppKit
/*
Guest test: the formatting bar of a text view with usesInspectorBar, which Apple's TextEdit sample sets on rich text
views (src/external/TextEdit/DocumentWindowController.m:397). No bar without usesInspectorBar.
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

// A scroll view so low that the title bar of a full size content window leaves less than the bar's height.
static void testUnderTitleBar(void) {
    NSWindow *window = [[[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 600, 300)
                                                    styleMask: NSTitledWindowMask | NSFullSizeContentViewWindowMask
                                                      backing: NSBackingStoreBuffered
                                                        defer: YES] autorelease];
    [window setReleasedWhenClosed: NO];
    NSScrollView *scrollView = [[[NSScrollView alloc] initWithFrame: NSMakeRect(0, 260, 600, 40)] autorelease];
    [[window contentView] addSubview: scrollView];
    NSTextView *view = [[[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, 600, 40)] autorelease];
    [scrollView setDocumentView: view];
    [view setUsesInspectorBar: YES];
    [window layoutIfNeeded];

    CGFloat covered = [scrollView safeAreaInsets].top;
    NSRect frame = [barOf(scrollView) frame];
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

    [view setRulerVisible: NO];
    expect(barOf(scrollView) != nil, "hiding the ruler keeps the bar");
    [view setUsesInspectorBar: NO];
    expect(barOf(scrollView) == nil, "no bar once the view stops using it");
    expect(NSMinY([[scrollView contentView] frame]) == top, "and the text gets the room back");

    testUnderTitleBar();
    testNib();

    fprintf(stderr, "%d failures\n", failures);
    [pool drain];
    return failures != 0;
}
