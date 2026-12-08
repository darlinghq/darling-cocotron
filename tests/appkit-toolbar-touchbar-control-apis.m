#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#include <limits.h>
#include <stdio.h>

static int failures = 0;

#define CHECK(cond)                                                            \
    do {                                                                       \
        if (!(cond)) {                                                         \
            fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #cond);            \
            failures++;                                                        \
        }                                                                      \
    } while (0)

@interface NSToolbar (PrivateTestAPI)
- (BOOL) _wantsToolbarContextMenu;
- (void) _setWantsToolbarContextMenu: (BOOL) flag;
- (NSWindow *) _window;
- (NSWindow *) _containingWindow;
- (BOOL) _fullScreenAutohidingEnabled;
- (void) _setFullScreenAutohidingEnabled: (BOOL) enabled;
- (void) _disableFullScreenAutohiding;
- (void) _enableFullScreenAutohiding;
@end
@interface NSToolbarItem (PrivateTestAPI)
- (NSView *) _enclosingView;
@end
@interface NSView (ToolbarViewTestAPI)
- (void) layoutViewsWithWidth: (CGFloat) width setFrame: (BOOL) setFrame;
@end
@interface NSTouchBar (SystemModalTestAPI)
+ (void) presentSystemModalTouchBar: (NSTouchBar *) tb systemTrayItemIdentifier: (NSTouchBarItemIdentifier) ident;
+ (void) presentSystemModalTouchBar: (NSTouchBar *) tb placement: (long long) p systemTrayItemIdentifier: (NSTouchBarItemIdentifier) ident;
+ (void) minimizeSystemModalTouchBar: (NSTouchBar *) tb;
+ (void) dismissSystemModalTouchBar: (NSTouchBar *) tb;
+ (void) presentSystemModalFunctionBar: (NSTouchBar *) tb systemTrayItemIdentifier: (NSTouchBarItemIdentifier) ident;
+ (void) presentSystemModalFunctionBar: (NSTouchBar *) tb placement: (long long) p systemTrayItemIdentifier: (NSTouchBarItemIdentifier) ident;
+ (void) minimizeSystemModalFunctionBar: (NSTouchBar *) tb;
+ (void) dismissSystemModalFunctionBar: (NSTouchBar *) tb;
@end
@interface NSPopUpButtonCell (PrivateDelegateTestAPI)
- (id) delegate;
- (void) setDelegate: (id) delegate;
@end
@interface NSWindow (ContentLayoutGuideTestAPI)
- (id) contentLayoutGuide;
@end
@interface NSObject (AccessibilityPrivateTestAPI)
- (BOOL) _accessibilitySetOverrideValue: (id) value forAttribute: (NSString *) attribute;
@end
@interface NSMenuItem (PrivateTestAPI)
- (void) setSectionHeader: (BOOL) flag;
- (BOOL) _hasActionImage;
- (void) _setActionImage: (NSImage *) image;
- (BOOL) _matchImageToControlSize;
- (void) _setMatchImageToControlSize: (BOOL) flag;
@end

@interface TestDeallocTracker : NSObject { @public BOOL *_flag; }
@end
@implementation TestDeallocTracker
- (void) dealloc { if (_flag) *_flag = YES; [super dealloc]; }
@end
@interface TestControl : NSControl {
    NSInteger _invalidateCount;
}
@property(nonatomic, assign) NSInteger invalidateCount;
@end
@implementation TestControl
@synthesize invalidateCount = _invalidateCount;
- (void) invalidateIntrinsicContentSize { _invalidateCount++; [super invalidateIntrinsicContentSize]; }
@end
@interface TestAccessObj : NSObject {
    NSString *_lastAttr;
    id _lastVal;
}
@property(nonatomic, copy) NSString *lastAttr;
@property(nonatomic, retain) id lastVal;
@end
@implementation TestAccessObj
@synthesize lastAttr = _lastAttr;
@synthesize lastVal = _lastVal;
- (void) dealloc { [_lastAttr release]; [_lastVal release]; [super dealloc]; }
- (BOOL) accessibilitySetOverrideValue: (id) v forAttribute: (NSString *) a {
    self.lastVal = v; self.lastAttr = a;
    return [a isEqualToString: @"accept"];
}
@end
@interface TestMenu : NSMenu {
    NSInteger _itemChangedCount;
}
@property(nonatomic, assign) NSInteger itemChangedCount;
@end
@implementation TestMenu
@synthesize itemChangedCount = _itemChangedCount;
- (void) itemChanged: (NSMenuItem *) item { _itemChangedCount++; [super itemChanged: item]; }
@end

static void testToolbarAndItem(NSWindow *window) {
    NSToolbar *tb = [[[NSToolbar alloc] initWithIdentifier: @"tb.test"] autorelease];
    CHECK([tb _wantsToolbarContextMenu] == YES);
    [tb _setWantsToolbarContextMenu: NO];
    CHECK([tb _wantsToolbarContextMenu] == NO);
    [tb _setWantsToolbarContextMenu: YES];
    CHECK([tb _wantsToolbarContextMenu] == YES);

    CHECK(tb.preferredPrincipalItemWidthRatio == 0.0);
    tb.preferredPrincipalItemWidthRatio = 0.42;
    CHECK(tb.preferredPrincipalItemWidthRatio > 0.41 &&
          tb.preferredPrincipalItemWidthRatio < 0.43);

    NSMutableString *cid = [NSMutableString stringWithString: @"centerA"];
    tb.centeredItemIdentifier = cid;
    [cid appendString: @"Mutated"];
    CHECK([tb.centeredItemIdentifier isEqualToString: @"centerA"]);
    tb.centeredItemIdentifier = nil;
    CHECK(tb.centeredItemIdentifier == nil);

    CHECK(tb.centeredItemIdentifiers != nil && [tb.centeredItemIdentifiers count] == 0);
    NSMutableSet *cset = [NSMutableSet setWithObjects: @"a", @"b", nil];
    tb.centeredItemIdentifiers = cset;
    [cset addObject: @"c"];
    CHECK([tb.centeredItemIdentifiers count] == 2);

    [tb insertItemWithItemIdentifier: @"first" atIndex: 0];
    [tb insertItemWithItemIdentifier: NSToolbarSpaceItemIdentifier atIndex: 1];
    [tb insertItemWithItemIdentifier: @"second" atIndex: 2];
    [tb insertItemWithItemIdentifier: NSToolbarSpaceItemIdentifier atIndex: 3];
    CHECK([[tb items] count] == 4);
    [tb removeItemWithItemIdentifier: @"missing"];
    [tb removeItemWithItemIdentifier: nil];
    [tb removeItemWithItemIdentifier: NSToolbarSpaceItemIdentifier];
    CHECK([[tb items] count] == 2);
    [tb removeItemWithItemIdentifier: @"first"];
    CHECK([[tb items] count] == 1);
    CHECK([[[[tb items] objectAtIndex: 0] itemIdentifier] isEqualToString: @"second"]);
    CHECK([tb _window] == nil && [tb _containingWindow] == nil);
    [window setToolbar: tb];
    CHECK([tb _window] == window && [tb _containingWindow] == window);
    [tb insertItemWithItemIdentifier: @"vis" atIndex: 0];
    NSToolbarItem *visItem = [[tb items] objectAtIndex: 0];
    [(NSView *) [tb valueForKey: @"_view"] layoutViewsWithWidth: 300.0 setFrame: YES];
    CHECK([[tb visibleItems] containsObject: visItem]);
    visItem.hidden = YES;
    CHECK(![[tb visibleItems] containsObject: visItem]);
    visItem.hidden = NO;
    CHECK([[tb visibleItems] containsObject: visItem]);
    [window setToolbar: nil];
    CHECK([tb _fullScreenAutohidingEnabled] == NO);
    [tb _enableFullScreenAutohiding];
    CHECK([tb _fullScreenAutohidingEnabled] == YES);
    [tb _disableFullScreenAutohiding];
    CHECK([tb _fullScreenAutohidingEnabled] == NO);
    [tb _setFullScreenAutohidingEnabled: YES];
    CHECK([tb _fullScreenAutohidingEnabled] == YES);

    NSToolbarItem *item = [[[NSToolbarItem alloc] initWithItemIdentifier: @"item1"] autorelease];
    NSButton *btn = [[[NSButton alloc] initWithFrame: NSMakeRect(0, 0, 40, 24)] autorelease];
    [item setView: btn];
    CHECK(!item.isHidden);
    item.hidden = YES;
    CHECK(item.isHidden && [[item _enclosingView] isHidden]);
    CHECK(!item.isNavigational);
    item.navigational = YES;
    CHECK(item.isNavigational);
    CHECK([item.title isEqualToString: @""]);
    NSMutableString *t = [NSMutableString stringWithString: @"Go"];
    item.title = t;
    [t appendString: @"Now"];
    CHECK([item.title isEqualToString: @"Go"] && [[btn title] isEqualToString: @"Go"]);
    NSMutableSet *labels = [NSMutableSet setWithObjects: @"L1", @"L2", nil];
    item.possibleLabels = labels;
    [labels addObject: @"L3"];
    CHECK([item.possibleLabels count] == 2);
    item.backgroundTintColor = [NSColor redColor];
    CHECK(item.backgroundTintColor != nil);
    CHECK(item.style == NSToolbarItemStylePlain);
    item.style = NSToolbarItemStyleProminent;
    CHECK(item.style == NSToolbarItemStyleProminent);

    NSToolbarItem *itemCopy = [[item copy] autorelease];
    CHECK(itemCopy.isHidden);
    CHECK([[itemCopy _enclosingView] isHidden]);
    CHECK(itemCopy.isNavigational);
    CHECK([itemCopy.title isEqualToString: @"Go"]);
    CHECK([itemCopy.possibleLabels count] == 2);
    CHECK(itemCopy.backgroundTintColor != nil);
    CHECK(itemCopy.style == NSToolbarItemStyleProminent);
    itemCopy.hidden = NO;
    itemCopy.title = @"Other";
    CHECK(item.isHidden);
    CHECK([item.title isEqualToString: @"Go"]);
}

static void testTouchBar(void) {
    NSTouchBar *bar = [[[NSTouchBar alloc] init] autorelease];
    [NSTouchBar presentSystemModalTouchBar: bar systemTrayItemIdentifier: @"tray"];
    [NSTouchBar presentSystemModalTouchBar: bar placement: 1 systemTrayItemIdentifier: @"tray"];
    [NSTouchBar minimizeSystemModalTouchBar: bar];
    [NSTouchBar dismissSystemModalTouchBar: bar];
    [NSTouchBar presentSystemModalFunctionBar: bar systemTrayItemIdentifier: @"tray"];
    [NSTouchBar presentSystemModalFunctionBar: bar placement: 0 systemTrayItemIdentifier: @"tray"];
    [NSTouchBar minimizeSystemModalFunctionBar: bar];
    [NSTouchBar dismissSystemModalFunctionBar: bar];
    [NSTouchBar dismissSystemModalTouchBar: nil];
}

static void testViewsAndControls(NSWindow *window) {
    NSView *parent = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)] autorelease];
    NSView *child = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)] autorelease];
    [parent addSubview: nil positioned: NSWindowAbove relativeTo: nil];
    [parent addSubview: child];
    [parent addSubview: nil positioned: NSWindowBelow relativeTo: child];
    CHECK([[parent subviews] count] == 1);
    [parent replaceSubview: child with: nil];
    CHECK([[parent subviews] count] == 0);

#if __OBJC2__
    Ivar iv = class_getInstanceVariable([NSViewController class], "_autounbinder");
    CHECK(iv != NULL);
    BOOL trackerDealloc = NO;
    @autoreleasepool {
        NSViewController *vc = [[NSViewController alloc] init];
        TestDeallocTracker *tr = [[TestDeallocTracker alloc] init];
        tr->_flag = &trackerDealloc;
        [vc setValue: tr forKey: @"_autounbinder"];
        [tr release];
        [vc release];
    }
    CHECK(trackerDealloc);
#endif

    [[NSPopUpButton alloc] release];
    NSPopUpButton *pop = [[NSPopUpButton alloc] initWithFrame: NSMakeRect(0, 0, 80, 24) pullsDown: NO];
    [pop release];

    [[NSPopUpButtonCell alloc] release];
    NSPopUpButtonCell *cell = [[NSPopUpButtonCell alloc] initTextCell: @"A" pullsDown: NO];
    NSPopUpButtonCell *cellCopy = nil;
    NSObject *other = [[NSObject alloc] init];
    @autoreleasepool {
        NSObject *del = [[NSObject alloc] init];
        @autoreleasepool {
            [cell setDelegate: del];
            CHECK([cell delegate] == del);
            cellCopy = [cell copy];
            CHECK([cellCopy delegate] == del);
            [cellCopy setDelegate: other];
            CHECK([cell delegate] == del && [cellCopy delegate] == other);
        }
        [del release];
        CHECK([cell delegate] == nil && [cellCopy delegate] == other);
    }
    [cellCopy release];
    [other release];
    @autoreleasepool {
        NSObject *surviving = [[NSObject alloc] init];
        NSPopUpButtonCell *ephem = [[NSPopUpButtonCell alloc] initTextCell: @"B" pullsDown: NO];
        [ephem setDelegate: surviving];
        NSPopUpButtonCell *ephemCopy = [ephem copy];
        [ephem release];
        [ephemCopy release];
        [surviving release];
    }
    [cell release];

    TestControl *ctrl = [[[TestControl alloc] initWithFrame: NSMakeRect(0, 0, 40, 20)] autorelease];
    NSCell *c = [[[NSCell alloc] initTextCell: @"x"] autorelease];
    [ctrl setCell: c];
    ctrl.invalidateCount = 0;
    [ctrl invalidateIntrinsicContentSizeForCell: [[[NSCell alloc] init] autorelease]];
    [ctrl invalidateIntrinsicContentSizeForCell: nil];
    CHECK(ctrl.invalidateCount == 0);
    [ctrl invalidateIntrinsicContentSizeForCell: c];
    CHECK(ctrl.invalidateCount == 1);

    NSImageView *ivView = [[[NSImageView alloc] initWithFrame: NSMakeRect(0, 0, 20, 20)] autorelease];
    CHECK(ivView.contentTintColor == nil);
    ivView.contentTintColor = [NSColor blueColor];
    CHECK(ivView.contentTintColor != nil);
    ivView.contentTintColor = nil;
    CHECK(ivView.contentTintColor == nil);

    NSScrollView *sv = [[[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)] autorelease];
    NSUInteger baseCount = [[sv subviews] count];
    [sv addFloatingSubview: nil forAxis: NSEventGestureAxisHorizontal];
    CHECK([[sv subviews] count] == baseCount);
    NSView *floater = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 20, 20)] autorelease];
    [sv addFloatingSubview: floater forAxis: NSEventGestureAxisVertical];
    CHECK([[sv subviews] count] == baseCount + 1);
    CHECK([floater superview] != nil && [[floater superview] superview] == sv);

    NSLayoutGuide *guide = [window contentLayoutGuide];
    CHECK(guide != nil && [guide owningView] == [window contentView]);
    CHECK([window contentLayoutGuide] == guide);
    NSView *newContent = nil;
    @autoreleasepool {
        newContent = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 200, 150)];
        [window setContentView: newContent];
    }
    CHECK([window contentLayoutGuide] == guide && [guide owningView] == newContent);
    [newContent release];
}

static void testAttributedStringAndMenuAndAccessibility(void) {
    NSMutableParagraphStyle *ps = [[[NSParagraphStyle defaultParagraphStyle] mutableCopy] autorelease];
    [ps setLineSpacing: 7.0];
    [ps setAlignment: NSTextAlignmentLeft];
    NSMutableAttributedString *as = [[[NSMutableAttributedString alloc]
            initWithString: @"HelloWorld"] autorelease];
    [as addAttribute: NSParagraphStyleAttributeName value: ps range: NSMakeRange(0, 5)];
    [as setAlignment: NSTextAlignmentCenter range: NSMakeRange(0, 0)];
    [as setAlignment: NSTextAlignmentCenter range: NSMakeRange(10, 0)];
    [as setAlignment: NSTextAlignmentRight range: NSMakeRange(2, 6)];
    NSParagraphStyle *p0 = [as attribute: NSParagraphStyleAttributeName atIndex: 0 effectiveRange: NULL];
    NSParagraphStyle *p3 = [as attribute: NSParagraphStyleAttributeName atIndex: 3 effectiveRange: NULL];
    NSParagraphStyle *p6 = [as attribute: NSParagraphStyleAttributeName atIndex: 6 effectiveRange: NULL];
    NSParagraphStyle *p9 = [as attribute: NSParagraphStyleAttributeName atIndex: 9 effectiveRange: NULL];
    CHECK([p0 alignment] == NSTextAlignmentLeft);
    CHECK([p3 alignment] == NSTextAlignmentRight && [p3 lineSpacing] == 7.0);
    CHECK([p6 alignment] == NSTextAlignmentRight && [p9 alignment] == 0);

    NSRange badRanges[] = {
        NSMakeRange(11, 0),
        NSMakeRange(10, 1),
        NSMakeRange(NSUIntegerMax, 1),
        NSMakeRange(2, NSUIntegerMax),
    };
    for (size_t i = 0; i < sizeof(badRanges) / sizeof(badRanges[0]); i++) {
        BOOL raised = NO;
        @try {
            [as setAlignment: NSTextAlignmentCenter range: badRanges[i]];
        } @catch (NSException *e) {
            raised = [[e name] isEqualToString: NSRangeException];
        }
        CHECK(raised);
    }

    NSObject *plainObj = [[[NSObject alloc] init] autorelease];
    CHECK(![plainObj _accessibilitySetOverrideValue: @"v" forAttribute: @"accept"]);
    TestAccessObj *accObj = [[[TestAccessObj alloc] init] autorelease];
    CHECK([accObj _accessibilitySetOverrideValue: @"hello" forAttribute: @"accept"]);
    CHECK([accObj.lastAttr isEqualToString: @"accept"] && [accObj.lastVal isEqual: @"hello"]);
    CHECK(![accObj _accessibilitySetOverrideValue: @"hello" forAttribute: @"reject"]);

    TestMenu *menu = [[[TestMenu alloc] initWithTitle: @"M"] autorelease];
    NSMenuItem *mi = [[[NSMenuItem alloc] initWithTitle: @"T" action: NULL keyEquivalent: @""] autorelease];
    [menu addItem: mi];
    menu.itemChangedCount = 0;
    NSMutableString *sub = [NSMutableString stringWithString: @"Sub"];
    mi.subtitle = sub;
    [sub appendString: @"X"];
    CHECK([mi.subtitle isEqualToString: @"Sub"]);
    CHECK(menu.itemChangedCount == 1);

    [mi setSectionHeader: YES];
    CHECK([mi isSectionHeader]);
    CHECK(menu.itemChangedCount == 2);

    CHECK(![mi _hasActionImage]);
    [mi _setActionImage: [[[NSImage alloc] initWithSize: NSMakeSize(16, 16)] autorelease]];
    CHECK([mi _hasActionImage]);
    [mi _setActionImage: nil];
    CHECK(![mi _hasActionImage]);

    CHECK(![mi _matchImageToControlSize]);
    [mi _setMatchImageToControlSize: YES];
    CHECK([mi _matchImageToControlSize]);

    CHECK(mi.allowsAutomaticKeyEquivalentLocalization);
    CHECK(mi.allowsAutomaticKeyEquivalentMirroring);
    mi.allowsAutomaticKeyEquivalentLocalization = NO;
    mi.allowsAutomaticKeyEquivalentMirroring = NO;
    CHECK(!mi.allowsAutomaticKeyEquivalentLocalization);
    CHECK(!mi.allowsAutomaticKeyEquivalentMirroring);

    NSMenuItem *miCopy = [[mi copy] autorelease];
    CHECK([miCopy.subtitle isEqualToString: @"Sub"] && [miCopy isSectionHeader]);
    CHECK([miCopy _matchImageToControlSize]);
    CHECK(!miCopy.allowsAutomaticKeyEquivalentLocalization);
    CHECK(!miCopy.allowsAutomaticKeyEquivalentMirroring);
    mi.subtitle = nil;
    CHECK(mi.subtitle == nil && menu.itemChangedCount == 3);
    NSMenuItem *freshCopy = [[[[NSMenuItem alloc] initWithTitle: @"F" action: NULL keyEquivalent: @""] autorelease] copy];
    CHECK(freshCopy.subtitle == nil && freshCopy.allowsAutomaticKeyEquivalentLocalization);
    [freshCopy release];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *window = [[[NSWindow alloc]
                initWithContentRect: NSMakeRect(0, 0, 320, 200)
                          styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskClosable
                            backing: NSBackingStoreBuffered
                              defer: NO] autorelease];
        testToolbarAndItem(window);
        testTouchBar();
        testViewsAndControls(window);
        testAttributedStringAndMenuAndAccessibility();
    }
    if (failures == 0)
        printf("PASS: appkit-toolbar-touchbar-control-apis\n");
    return failures ? 1 : 0;
}
