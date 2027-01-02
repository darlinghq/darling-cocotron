/*
 * Copyright (C) 2027 Darling contributors
 *
 * Licensed under the MIT license, the same as the rest of this project.
 */
// The delegates of a split view, tab view, gesture recognizer, menu and browser, and the targets of a gesture
// recognizer and browser, are zeroing weak references, as the public documentation declares them: once the object is
// deallocated they read nil and nothing is sent to it. A copy of a menu has a weak reference of its own.
//
// No display needed. No ARC. Prints PASS/FAIL lines.
// CFLAGS: -framework Foundation -framework AppKit
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#include <stdio.h>

// What the tracking of a menu does before it shows one
@interface NSMenu (TrackingUpdate)
- (void) _updateWithoutSubmenus;
@end

// The setter that a subclass of a recognizer uses
@interface NSGestureRecognizer (SettingState)
- (void) setState: (NSGestureRecognizerState) state;
@end

static int failures;
static int messagesToDead;
static int heard;

static void expect(BOOL ok, const char *what) {
    printf("%s %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok)
        failures++;
}

// A deallocated owner takes this class, so a message sent to it is counted. Seeing the message relies on the allocator
// leaving the freed object's isa word alone; without that the message crashes, which fails the test as well.
@interface DeadOwner : NSObject
@end
@implementation DeadOwner
- (BOOL) respondsToSelector: (SEL) selector {
    messagesToDead++;
    return NO;
}
- (NSInteger) browser: (NSBrowser *) browser numberOfRowsInColumn: (NSInteger) column { messagesToDead++; return 0; }
- (void) act: (id) sender { messagesToDead++; }
@end

// A controller: the delegate and target of the objects below
@interface Owner : NSObject <NSCoding>
@end
@implementation Owner
- (void) encodeWithCoder: (NSCoder *) coder {}
- (id) initWithCoder: (NSCoder *) coder { return [super init]; }
- (void) splitViewDidResizeSubviews: (NSNotification *) note { heard++; }
- (CGFloat) splitView: (NSSplitView *) view constrainMinCoordinate: (CGFloat) position ofSubviewAt: (NSInteger) index {
    return position;
}
- (void) tabViewDidChangeNumberOfTabViewItems: (NSTabView *) view {}
- (BOOL) gestureRecognizerShouldBegin: (NSGestureRecognizer *) recognizer { return YES; }
- (void) menuNeedsUpdate: (NSMenu *) menu {}
- (BOOL) menuHasKeyEquivalent: (NSMenu *) menu forEvent: (NSEvent *) event target: (id *) target action: (SEL *) action {
    return NO;
}
- (NSInteger) browser: (NSBrowser *) browser numberOfRowsInColumn: (NSInteger) column { return 1; }
- (void) browser: (NSBrowser *) browser willDisplayCell: (id) cell atRow: (NSInteger) row column: (NSInteger) column {
    [cell setStringValue: @"row"];
}
- (BOOL) browser: (NSBrowser *) browser isColumnValid: (NSInteger) column { return YES; }
- (void) browserColumnConfigurationDidChange: (NSNotification *) note { heard++; }
- (void) act: (id) sender {}
- (void) dealloc {
    object_setClass(self, [DeadOwner class]);
    [super dealloc];
}
@end

// Makes itself the delegate while it is deallocated: that may neither abort nor be recorded
@interface SetsItselfInDealloc : Owner {
  @public
    id subject;
}
@end
@implementation SetsItselfInDealloc
- (void) dealloc {
    [subject setDelegate: self];
    [super dealloc];
}
@end

// Gives subject, which has a delegate property, a delegate that replaces a first one, kills it and runs trigger
static void checkDelegate(id subject, NSString *note, void (^trigger)(void)) {
    printf("-- %s\n", class_getName([subject class]));
    Owner *first = [[Owner alloc] init], *owner = [[Owner alloc] init];

    // reading a weak reference autoreleases its object: nothing may outlive the pool
    @autoreleasepool {
        [subject setDelegate: first];
        [subject setDelegate: owner];
        expect([subject delegate] == owner, "live delegate is answered");
        trigger();
        if (note != nil) {
            heard = 0;
            [[NSNotificationCenter defaultCenter] postNotificationName: note object: subject];
            expect(heard == 1, "only the delegate that replaced the first hears notifications");
        }
    }
    [first release];
    [owner release];

    int before = messagesToDead;
    @autoreleasepool {
        expect([subject delegate] == nil, "delegate reads nil");
        trigger();
        if (note != nil)
            [[NSNotificationCenter defaultCenter] postNotificationName: note object: subject];
        [subject setDelegate: nil];
    }
    expect(messagesToDead == before, "nothing was sent to the dead delegate");

    SetsItselfInDealloc *late = [[SetsItselfInDealloc alloc] init];
    late->subject = subject;
    [late release];
    @autoreleasepool {
        expect([subject delegate] == nil, "a deallocating delegate is not recorded");
        [subject setDelegate: nil];
    }
}

// The same for the target of subject
static void checkTarget(id subject, void (^trigger)(void)) {
    Owner *owner = [[Owner alloc] init];
    @autoreleasepool {
        [subject setTarget: owner];
        [subject setAction: @selector(act:)];
        expect([subject target] == owner, "live target is answered");
        trigger();
    }
    [owner release];

    int before = messagesToDead;
    @autoreleasepool {
        expect([subject target] == nil, "target reads nil");
        trigger();
        [subject setTarget: nil];
    }
    expect(messagesToDead == before, "nothing was sent to the dead target");
}

// The object dies first. This only guards against a crash: a slot that dealloc left registered cannot be observed
static void checkSubjectDiesFirst(id subject) {
    Owner *owner = [[Owner alloc] init];
    @autoreleasepool {
        [subject setDelegate: owner];
        if ([subject respondsToSelector: @selector(setTarget:)])
            [subject setTarget: owner];
    }
    [subject release];
    [owner release];
}

static void checkSplitView(void) {
    NSSplitView *split = [[NSSplitView alloc] initWithFrame: NSMakeRect(0, 0, 200, 100)];
    for (int i = 0; i < 2; i++) {
        NSView *pane = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 200, 40)];
        [split addSubview: pane];
        [pane release];
    }
    checkDelegate(split, NSSplitViewDidResizeSubviewsNotification, ^{
        [split minPossiblePositionOfDividerAtIndex: 0];
        [split maxPossiblePositionOfDividerAtIndex: 0];
        [split setPosition: 30 ofDividerAtIndex: 0];
        [split setFrameSize: NSMakeSize(200, 120)];
    });
    checkSubjectDiesFirst(split);
}

static void checkTabView(void) {
    NSTabView *tabs = [[NSTabView alloc] initWithFrame: NSMakeRect(0, 0, 200, 100)];
    checkDelegate(tabs, nil, ^{
        NSTabViewItem *item = [[[NSTabViewItem alloc] initWithIdentifier: @"i"] autorelease];
        [tabs addTabViewItem: item];
        [tabs selectTabViewItem: item];
        [tabs removeTabViewItem: item];
    });
    checkSubjectDiesFirst(tabs);
}

// Replaces itself while it is asked about a selection
@interface Replaced : Owner {
  @public
    Owner *next;
}
@end
@implementation Replaced
- (BOOL) tabView: (NSTabView *) view shouldSelectTabViewItem: (NSTabViewItem *) item {
    [view setDelegate: (id) next];
    return YES;
}
- (void) tabView: (NSTabView *) view didSelectTabViewItem: (NSTabViewItem *) item { heard -= 100; }
@end

@interface Selected : Owner
@end
@implementation Selected
- (void) tabView: (NSTabView *) view didSelectTabViewItem: (NSTabViewItem *) item { heard++; }
@end

// The layout of a tab view in an archive without keys (see appkit-typedstream-controls)
@interface ArchivedTabView : NSTabView
@end
@implementation ArchivedTabView
- (void) encodeWithCoder: (NSCoder *) coder {
    id nothing = nil, items = [NSMutableArray array], subviews = [NSMutableArray array];
    NSRect frame = NSMakeRect(0, 0, 200, 100);
    float alpha = 0;
    short flags1 = 0, flags2 = 0x200;
    int type = NSTopTabsBezelBorder;
    char truncated = 0, draws = 1;

    // NSResponder, then NSView at version 16
    [coder encodeObject: nil];
    [coder encodeValuesOfObjCTypes: "f", &alpha];
    [coder encodeRect: frame];
    [coder encodeRect: frame];
    [coder encodeObject: nil];
    [coder encodeObject: nil];
    [coder encodeValuesOfObjCTypes: "@ss@", &subviews, &flags1, &flags2, &nothing];
    // NSTabView at version 2, the delegate last
    [coder encodeValuesOfObjCTypes: "@@@icc", &items, &nothing, &nothing, &type, &truncated, &draws];
    [coder encodeObject: [[[Owner alloc] init] autorelease]];
}
@end

static void checkArchivedTabView(void) {
    printf("-- decoded tab view\n");
    class_setVersion([NSView class], 16);
    class_setVersion([NSTabView class], 2);
    NSTabView *tabs;
    // the unarchiver holds the only reference to the delegate
    @autoreleasepool {
        ArchivedTabView *source = [[[ArchivedTabView alloc] initWithFrame: NSMakeRect(0, 0, 200, 100)] autorelease];
        tabs = [[NSUnarchiver unarchiveObjectWithData: [NSArchiver archivedDataWithRootObject: source]] retain];
        expect([[tabs delegate] isKindOfClass: [Owner class]], "the delegate is decoded");
    }
    @autoreleasepool {
        expect([tabs delegate] == nil, "a decoded delegate is weak");
    }
    [tabs release];
}

static void checkReplacedInCallback(void) {
    printf("-- delegate replaced in a callback\n");
    NSTabView *tabs = [[NSTabView alloc] initWithFrame: NSMakeRect(0, 0, 200, 100)];
    Replaced *first = [[Replaced alloc] init];
    first->next = [[Selected alloc] init];
    @autoreleasepool {
        [tabs setDelegate: (id) first];
        heard = 0;
        [tabs addTabViewItem: [[[NSTabViewItem alloc] initWithIdentifier: @"i"] autorelease]];
        expect(heard == 1, "the new delegate gets didSelect");
    }
    [tabs release];
    [first->next release];
    [first release];
}

static void checkRecognizer(void) {
    NSGestureRecognizer *recognizer = [[NSGestureRecognizer alloc] initWithTarget: nil action: NULL];
    void (^recognize)(void) = ^{
        [recognizer setState: NSGestureRecognizerStatePossible];
        [recognizer setState: NSGestureRecognizerStateEnded];
    };
    checkDelegate(recognizer, nil, recognize);
    checkTarget(recognizer, ^{
        recognize();
        [NSKeyedArchiver archivedDataWithRootObject: recognizer];
    });
    checkSubjectDiesFirst(recognizer);

    Owner *owner = [[Owner alloc] init];
    @autoreleasepool {
        recognizer = [[NSGestureRecognizer alloc] initWithTarget: owner action: @selector(act:)];
    }
    [owner release];
    @autoreleasepool {
        expect([recognizer target] == nil, "the initializer's target is weak too");
    }
    [recognizer release];
}

static void checkMenu(void) {
    NSMenu *menu = [[NSMenu alloc] initWithTitle: @"m"];
    NSEvent *key = [NSEvent keyEventWithType: NSKeyDown
                                    location: NSZeroPoint
                               modifierFlags: NSCommandKeyMask
                                   timestamp: 0
                                windowNumber: 0
                                     context: nil
                                  characters: @"k"
                 charactersIgnoringModifiers: @"k"
                                   isARepeat: NO
                                     keyCode: 0];
    checkDelegate(menu, nil, ^{
        [menu _updateWithoutSubmenus];
        [menu performKeyEquivalent: key];
    });

    Owner *owner = [[Owner alloc] init];
    NSMenu *copy, *shortLived;
    @autoreleasepool {
        [menu setDelegate: (id) owner];
        copy = [menu copy];
        shortLived = [menu copy];
        expect([copy delegate] == (id) owner, "a copy of a menu keeps the delegate");
    }
    [shortLived release];
    [owner release];
    int before = messagesToDead;
    @autoreleasepool {
        expect([copy delegate] == nil, "the copy's delegate reads nil");
        [copy _updateWithoutSubmenus];
    }
    expect(messagesToDead == before, "the copy sends nothing to the dead delegate");
    [copy release];
    checkSubjectDiesFirst(menu);
}

static void checkBrowser(void) {
    NSBrowser *browser = [[NSBrowser alloc] initWithFrame: NSMakeRect(0, 0, 200, 100)];
    checkDelegate(browser, NSBrowserColumnConfigurationDidChangeNotification, ^{
        [browser loadColumnZero];
        [browser validateVisibleColumns];
    });
    checkTarget(browser, ^{
        [browser sendAction];
    });
    checkSubjectDiesFirst(browser);
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        checkSplitView();
        checkTabView();
        checkArchivedTabView();
        checkReplacedInCallback();
        checkRecognizer();
        checkMenu();
        checkBrowser();
    }
    printf("%s weak-view-delegates\n", failures ? "FAIL" : "PASS");
    return failures != 0;
}
