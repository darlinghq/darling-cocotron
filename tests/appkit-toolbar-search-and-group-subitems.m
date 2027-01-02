// Regression test for NSSearchToolbarItem zero-width fields and plain NSToolbarItemGroup
// subitem rendering in NSToolbar.
// Needs a display (X11 or Wayland). No ARC. Prints PASS/FAIL lines.
#import <AppKit/AppKit.h>
#import <AppKit/NSSearchToolbarItem.h>
#include <math.h>
#include <stdio.h>

#pragma clang diagnostic ignored "-Wunguarded-availability-new"

static int failures;

static void expect(BOOL ok, const char *what) {
    printf("%s: %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok)
        failures++;
}

@interface NSToolbarItem (TestPrivate)
- (NSView *) _enclosingView;
@end

@interface SubitemTarget : NSObject {
@public
    int clicks;
    id lastSender;
    BOOL allowAction;
}
- (void) subAction: (id) sender;
@end

@implementation SubitemTarget
- (void) subAction: (id) sender {
    clicks++;
    lastSender = sender;
}
- (BOOL) validateToolbarItem: (NSToolbarItem *) item {
    return allowAction;
}
@end

@interface ZeroWidthArchivedSearchItem : NSObject <NSCoding> {
    id _view;
}
- (instancetype) initWithView: (id) view;
@end

@implementation ZeroWidthArchivedSearchItem
- (instancetype) initWithView: (id) view {
    if ((self = [super init]))
        _view = [view retain];
    return self;
}
- (void) dealloc {
    [_view release];
    [super dealloc];
}
- (void) encodeWithCoder: (NSCoder *) coder {
    [coder encodeObject: @"searchArchived" forKey: @"NSToolbarItemIdentifier"];
    [coder encodeObject: _view forKey: @"NSToolbarItemView"];
    [coder encodeObject: @"" forKey: @"NSToolbarItemLabel"];
    [coder encodeSize: NSMakeSize(0, 22) forKey: @"NSToolbarItemMinSize"];
    [coder encodeSize: NSMakeSize(0, 22) forKey: @"NSToolbarItemMaxSize"];
    [coder encodeBool: YES forKey: @"NSToolbarItemIgnoreMinMaxSizes"];
    [coder encodeBool: YES forKey: @"NSToolbarItemEnabled"];
}
- (id) initWithCoder: (NSCoder *) coder { return nil; }
@end

@interface ZeroWidthArchivedSearchField : NSObject <NSCoding>
@end
@implementation ZeroWidthArchivedSearchField
- (void) encodeWithCoder: (NSCoder *) coder {}
- (id) initWithCoder: (NSCoder *) coder { return nil; }
@end

@interface ZeroWidthDecodedSearchField : NSSearchField
@end
@implementation ZeroWidthDecodedSearchField
- (id) initWithCoder: (NSCoder *) coder {
    return [self initWithFrame: NSMakeRect(0, 0, 0, 22)];
}
@end

static NSSearchToolbarItem *decodeZeroWidthSearchItem(void) {
    ZeroWidthArchivedSearchField *v = [[[ZeroWidthArchivedSearchField alloc] init] autorelease];
    ZeroWidthArchivedSearchItem *it = [[[ZeroWidthArchivedSearchItem alloc] initWithView: v] autorelease];
    NSMutableData *data = [NSMutableData data];
    NSKeyedArchiver *archiver = [[NSKeyedArchiver alloc] initForWritingWithMutableData: data];
    [archiver encodeObject: it forKey: @"root"];
    [archiver finishEncoding];
    [archiver release];

    NSKeyedUnarchiver *unarchiver = [[NSKeyedUnarchiver alloc] initForReadingWithData: data];
    [unarchiver setClass: [NSSearchToolbarItem class] forClassName: @"ZeroWidthArchivedSearchItem"];
    [unarchiver setClass: [ZeroWidthDecodedSearchField class] forClassName: @"ZeroWidthArchivedSearchField"];
    NSSearchToolbarItem *res = [unarchiver decodeObjectForKey: @"root"];
    [unarchiver release];
    return res;
}

@interface ToolbarTestDelegate : NSObject <NSToolbarDelegate> {
@public
    SubitemTarget *target;
    NSToolbarItem *subBtn;
    NSToolbarItem *subImg;
    NSToolbarItem *subHidden;
    NSToolbarItem *loneBtn;
}
@end

@implementation ToolbarTestDelegate
- (NSArray *) toolbarAllowedItemIdentifiers: (NSToolbar *) toolbar {
    return [NSArray arrayWithObjects: @"group", @"lone", @"searchSetField", @"searchSetView", @"searchPositive", @"searchArchived", nil];
}
- (NSArray *) toolbarDefaultItemIdentifiers: (NSToolbar *) toolbar {
    return [self toolbarAllowedItemIdentifiers: toolbar];
}
- (NSToolbarItem *) toolbar: (NSToolbar *) toolbar
      itemForItemIdentifier: (NSString *) identifier
  willBeInsertedIntoToolbar: (BOOL) flag
{
    if ([identifier isEqualToString: @"group"]) {
        NSToolbarItemGroup *group = [[[NSToolbarItemGroup alloc] initWithItemIdentifier: identifier] autorelease];
        [subBtn release];
        subBtn = [[NSToolbarItem alloc] initWithItemIdentifier: @"subBtn"];
        [subBtn setLabel: @"Share"];
        NSButton *btn = [[[NSButton alloc] initWithFrame: NSMakeRect(0, 0, 32, 24)] autorelease];
        [btn setTitle: @"S"];
        [subBtn setView: btn];

        [subImg release];
        subImg = [[NSToolbarItem alloc] initWithItemIdentifier: @"subImg"];
        [subImg setLabel: @"Actions"];
        [subImg setImage: [[[NSImage alloc] initWithSize: NSMakeSize(16, 16)] autorelease]];
        [subImg setTarget: target];
        [subImg setAction: @selector(subAction:)];

        [subHidden release];
        subHidden = [[NSToolbarItem alloc] initWithItemIdentifier: @"subHidden"];
        [subHidden setLabel: @"Hidden"];
        [subHidden setImage: [[[NSImage alloc] initWithSize: NSMakeSize(16, 16)] autorelease]];
        [subHidden setHidden: YES];

        [group setSubitems: [NSArray arrayWithObjects: subBtn, subImg, subHidden, nil]];
        return group;
    }
    if ([identifier isEqualToString: @"lone"]) {
        // the same item as subBtn, outside a group
        [loneBtn release];
        loneBtn = [[NSToolbarItem alloc] initWithItemIdentifier: identifier];
        [loneBtn setLabel: @"Share"];
        NSButton *btn = [[[NSButton alloc] initWithFrame: NSMakeRect(0, 0, 32, 24)] autorelease];
        [btn setTitle: @"S"];
        [loneBtn setView: btn];
        return [[loneBtn retain] autorelease];
    }
    if ([identifier isEqualToString: @"searchSetField"]) {
        NSSearchToolbarItem *item = [[[NSSearchToolbarItem alloc] initWithItemIdentifier: identifier] autorelease];
        NSSearchField *zero = [[[NSSearchField alloc] initWithFrame: NSMakeRect(0, 0, 0, 22)] autorelease];
        [item setSearchField: zero];
        return item;
    }
    if ([identifier isEqualToString: @"searchSetView"]) {
        NSSearchToolbarItem *item = [[[NSSearchToolbarItem alloc] initWithItemIdentifier: identifier] autorelease];
        NSSearchField *zero = [[[NSSearchField alloc] initWithFrame: NSZeroRect] autorelease];
        [item setView: zero];
        return item;
    }
    if ([identifier isEqualToString: @"searchPositive"]) {
        NSSearchToolbarItem *item = [[[NSSearchToolbarItem alloc] initWithItemIdentifier: identifier] autorelease];
        NSSearchField *sized = [[[NSSearchField alloc] initWithFrame: NSMakeRect(0, 0, 120, 22)] autorelease];
        [item setSearchField: sized];
        return item;
    }
    if ([identifier isEqualToString: @"searchArchived"]) {
        return decodeZeroWidthSearchItem();
    }
    return nil;
}
- (void) dealloc {
    [subBtn release];
    [subImg release];
    [subHidden release];
    [loneBtn release];
    [super dealloc];
}
@end

static NSToolbarItem *findItem(NSToolbar *tb, NSString *ident) {
    for (NSToolbarItem *it in [tb items])
        if ([[it itemIdentifier] isEqualToString: ident])
            return it;
    return nil;
}

static void clickViewCenter(NSView *view) {
    NSRect b = [view bounds];
    NSPoint p = [view convertPoint: NSMakePoint(NSMidX(b), NSMidY(b)) toView: nil];
    NSWindow *w = [view window];
    NSTimeInterval ts = [[NSProcessInfo processInfo] systemUptime];
    [NSApp postEvent: [NSEvent mouseEventWithType: NSEventTypeLeftMouseUp
                                         location: p
                                    modifierFlags: 0
                                        timestamp: ts
                                     windowNumber: [w windowNumber]
                                          context: nil
                                      eventNumber: 0
                                       clickCount: 1
                                         pressure: 1]
             atStart: NO];
    [w sendEvent: [NSEvent mouseEventWithType: NSEventTypeLeftMouseDown
                                     location: p
                                modifierFlags: 0
                                    timestamp: ts
                                 windowNumber: [w windowNumber]
                                      context: nil
                                  eventNumber: 0
                                   clickCount: 1
                                     pressure: 1]];
    NSEvent *ev;
    while ((ev = [NSApp nextEventMatchingMask: NSEventMaskAny untilDate: nil inMode: NSDefaultRunLoopMode dequeue: YES]))
        [NSApp sendEvent: ev];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy: NSApplicationActivationPolicyAccessory];

        SubitemTarget *target = [[[SubitemTarget alloc] init] autorelease];
        target->allowAction = YES;

        ToolbarTestDelegate *del = [[[ToolbarTestDelegate alloc] init] autorelease];
        del->target = target;

        NSWindow *win = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 200, 1200, 200)
                                                    styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                                      backing: NSBackingStoreBuffered
                                                        defer: NO];
        NSToolbar *tb = [[NSToolbar alloc] initWithIdentifier: @"r3-toolbar-test"];
        [tb setDelegate: del];
        [win setToolbar: tb];
        [win orderFrontRegardless];
        [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.3]];

        // 1. NSSearchToolbarItem zero-width field cases
        NSSearchToolbarItem *sField = (NSSearchToolbarItem *) findItem(tb, @"searchSetField");
        expect(sField != nil && NSWidth([[sField searchField] frame]) == 180 && NSHeight([[sField searchField] frame]) == 22,
               "setSearchField: with 0x22 field gets 180x22");
        expect(NSWidth([[sField _enclosingView] frame]) >= 180 && [[sField searchField] window] == win,
               "searchSetField is laid out in window at >= 180 width");

        NSSearchToolbarItem *sView = (NSSearchToolbarItem *) findItem(tb, @"searchSetView");
        expect(sView != nil && [sView searchField] == [sView view] &&
               NSWidth([[sView searchField] frame]) == 180 && NSHeight([[sView searchField] frame]) == 26 &&
               NSWidth([[sView _enclosingView] frame]) >= 180,
               "setView: with NSZeroRect NSSearchField syncs searchField and lays out at 180x26");

        NSSearchToolbarItem *sPos = (NSSearchToolbarItem *) findItem(tb, @"searchPositive");
        expect(sPos != nil && [sPos preferredWidthForSearchField] == 120 &&
               NSWidth([[sPos searchField] frame]) == 120 && NSHeight([[sPos searchField] frame]) == 22 &&
               NSWidth([[sPos _enclosingView] frame]) == 120,
               "setSearchField: with positive 120x22 frame syncs preferredWidth and lays out at 120x22");

        NSSearchToolbarItem *sArch = (NSSearchToolbarItem *) findItem(tb, @"searchArchived");
        expect(sArch != nil && [sArch preferredWidthForSearchField] == 180 &&
               NSWidth([[sArch searchField] frame]) == 180 && NSHeight([[sArch searchField] frame]) == 22 &&
               NSWidth([[sArch _enclosingView] frame]) >= 180,
               "initWithCoder: with 0x22 search field defaults preferredWidth and lays out at 180x22");

        // setView: nil clears searchField and allows reattaching the same searchField;
        // shrinking a field's frame later still falls back to preferredWidth in minSize/maxSize.
        NSSearchField *savedField = [[[sPos searchField] retain] autorelease];
        [sPos setView: nil];
        expect([sPos searchField] == nil && [sPos view] == nil, "setView: nil clears searchField");
        [sPos setSearchField: savedField];
        expect([sPos searchField] == savedField && [sPos view] == savedField,
               "setSearchField: reattaches field after setView: nil");
        [savedField setFrame: NSZeroRect];
        expect([sPos minSize].width == 120 && [sPos minSize].height == 22 &&
               [sPos maxSize].width == 120,
               "shrunk searchField still reports preferredWidth and intrinsic height in minSize/maxSize");

        // 2. Plain NSToolbarItemGroup subitems rendering, validation, clicks, copy
        NSToolbarItemGroup *group = (NSToolbarItemGroup *) findItem(tb, @"group");
        expect(group != nil && [group view] == nil, "plain group keeps nil -view");
        expect([group selectedIndex] == -1, "plain group selectedIndex stays -1");
        [group setTag: 42];
        expect([group tag] == 42, "plain group keeps its tag");

        NSView *groupEnclosing = [group _enclosingView];
        NSView *container = [[groupEnclosing subviews] lastObject];
        expect(container != nil && ![container isKindOfClass: [NSSegmentedControl class]],
               "plain group hosts subitems in non-segmented container view");

        NSView *btnEnc = [del->subBtn _enclosingView];
        NSView *imgEnc = [del->subImg _enclosingView];
        NSView *hidEnc = [del->subHidden _enclosingView];
        expect([btnEnc window] == win && [imgEnc window] == win && [hidEnc superview] == nil,
               "visible subitems are in window; hidden subitem is excluded");
        expect(NSWidth([btnEnc frame]) > 0 && NSWidth([imgEnc frame]) > 0 &&
               NSMinX([imgEnc frame]) >= NSMaxX([btnEnc frame]),
               "visible subitems have positive width and sit side by side");
        expect([del->subBtn toolbar] == tb && [del->subImg toolbar] == tb,
               "subitems inherit group toolbar");

        // A view item sits at the same height in a group as on its own, and the group's labels stay level.
        // Labels are drawn at the bottom of the enclosing view.
        NSView *grouped = [del->subBtn view];
        NSView *lone = [del->loneBtn view];
        NSRect groupedRect = [grouped convertRect: [grouped bounds] toView: nil];
        NSRect loneRect = [lone convertRect: [lone bounds] toView: nil];
        expect([lone window] == win && NSHeight(groupedRect) == NSHeight(loneRect) &&
               fabs(NSMidY(groupedRect) - NSMidY(loneRect)) <= 1,
               "view subitem is as high up as the same item outside a group");
        expect(NSMinY([btnEnc convertRect: [btnEnc bounds] toView: nil]) ==
               NSMinY([imgEnc convertRect: [imgEnc bounds] toView: nil]),
               "subitem labels share a baseline");

        // Dynamic hidden toggle updates container and toolbar layout via _viewSizeAllowingWidthExpansion:
        CGFloat widthTwo = NSWidth([groupEnclosing frame]);
        [del->subHidden setHidden: NO];
        expect([hidEnc superview] == container && NSWidth([groupEnclosing frame]) > widthTwo,
               "unhiding subitem adds it to container and widens group");
        [del->subHidden setHidden: YES];
        expect([hidEnc superview] == nil && NSWidth([groupEnclosing frame]) == widthTwo,
               "re-hiding subitem removes it from container");

        // All subitems hidden collapses group constrainedSize to 0x0
        [del->subBtn setHidden: YES];
        [del->subImg setHidden: YES];
        expect(NSWidth([groupEnclosing frame]) == 0 && NSHeight([groupEnclosing frame]) == 0,
               "all-hidden subitems collapse group size to zero");
        [del->subBtn setHidden: NO];
        [del->subImg setHidden: NO];
        expect(NSWidth([groupEnclosing frame]) == widthTwo, "restoring subitems restores width");

        // Display mode change updates subitem layout
        CGFloat iconLabelH = NSHeight([groupEnclosing frame]);
        [tb setDisplayMode: NSToolbarDisplayModeIconOnly];
        expect(NSHeight([groupEnclosing frame]) < iconLabelH,
               "displayMode IconOnly updates plain group subitem height");
        [tb setDisplayMode: NSToolbarDisplayModeIconAndLabel];

        // Validation delegates to subitems
        target->allowAction = NO;
        [group validate];
        expect(![del->subImg isEnabled] && [group isEnabled],
               "group validate disables unvalidated subitem without disabling group");
        target->allowAction = YES;
        [group validate];
        expect([del->subImg isEnabled], "group validate re-enables subitem");

        // Clicking image subitem triggers its action
        clickViewCenter(imgEnc);
        expect(target->clicks == 1 && target->lastSender == del->subImg,
               "clicking subitem enclosing view triggers subitem action");

        // Custom view overrides subitems container and nil restores it
        NSView *custom = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 50, 24)] autorelease];
        [group setView: custom];
        expect([[groupEnclosing subviews] lastObject] == custom, "custom view replaces subitems container");
        [group setView: nil];
        expect([[groupEnclosing subviews] lastObject] != nil && [imgEnc window] == win,
               "clearing custom view restores subitems container");

        // Empty-label plain group does not add redundant label padding height
        expect(NSHeight([groupEnclosing frame]) == NSHeight([imgEnc frame]),
               "empty-label plain group height matches its tallest subitem");

        // Copy has independent subitems container (image-based plain group)
        NSToolbarItemGroup *copySrc = [[[NSToolbarItemGroup alloc] initWithItemIdentifier: @"copySrc"] autorelease];
        NSToolbarItem *cSub1 = [[[NSToolbarItem alloc] initWithItemIdentifier: @"c1"] autorelease];
        [cSub1 setLabel: @"One"];
        [cSub1 setImage: [[[NSImage alloc] initWithSize: NSMakeSize(16, 16)] autorelease]];
        NSToolbarItem *cSub2 = [[[NSToolbarItem alloc] initWithItemIdentifier: @"c2"] autorelease];
        [cSub2 setLabel: @"Two"];
        [cSub2 setImage: [[[NSImage alloc] initWithSize: NSMakeSize(16, 16)] autorelease]];
        [copySrc setSubitems: [NSArray arrayWithObjects: cSub1, cSub2, nil]];
        NSToolbarItemGroup *copy = [[copySrc copy] autorelease];
        NSView *copyContainer = [[[copy _enclosingView] subviews] lastObject];
        expect(copyContainer != nil && copyContainer != [[[copySrc _enclosingView] subviews] lastObject] &&
               [[copy subitems] count] == 2,
               "copy of plain group creates independent subitems container");

        // Clearing subitems removes container and clears removed subitems' toolbar pointer
        [group setSubitems: (id) nil];
        expect([[groupEnclosing subviews] count] == 0 && [del->subImg toolbar] == nil,
               "setSubitems: nil removes container and clears removed subitems' toolbar");

        [win close];
        [tb release];
    }
    printf("%s\n", failures ? "FAILED" : "ALL PASSED");
    return failures != 0;
}
