// CFLAGS: -framework Foundation -framework AppKit -fobjc-arc
// -[NSToolbar setItemIdentifiers:] (macOS 15): which items are kept, what the delegate is asked and which
// notifications and KVO changes come. The expectations were measured on macOS 26. No window is shown.
//
// Build: clang -fobjc-arc -framework AppKit appkit-toolbar-item-identifiers.m
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static NSMutableString *calls;

@interface MultiItem : NSToolbarItem
@end
@implementation MultiItem
- (BOOL) allowsDuplicatesInToolbar {
    return YES;
}
@end

@interface Delegate : NSObject <NSToolbarDelegate>
@end
@implementation Delegate
- (NSArray *) toolbarDefaultItemIdentifiers: (NSToolbar *) toolbar {
    return @[ @"a", @"b", @"c" ];
}
- (NSArray *) toolbarAllowedItemIdentifiers: (NSToolbar *) toolbar {
    return @[ @"a", @"b", @"c", @"d", @"m" ];
}
- (NSToolbarItem *) toolbar: (NSToolbar *) toolbar itemForItemIdentifier: (NSString *) identifier willBeInsertedIntoToolbar: (BOOL) flag {
    [calls appendFormat: @"ask:%@:%d ", identifier, flag];
    if ([identifier isEqualToString: @"unknown"])
        return nil;
    Class class = [identifier isEqualToString: @"m"] ? [MultiItem class] : [NSToolbarItem class];
    NSToolbarItem *item = [[class alloc] initWithItemIdentifier: identifier];
    if ([identifier isEqualToString: @"field"])
        item.view = [[NSTextField alloc] initWithFrame: NSMakeRect(0, 0, 100, 22)];
    return item;
}
- (void) note: (NSNotification *) note {
    NSToolbarItem *item = [note.userInfo objectForKey: NSToolbarItemKey];
    [calls appendFormat: @"%@:%@ ", [note.name isEqualToString: NSToolbarWillAddItemNotification] ? @"add" : @"remove",
                        item.itemIdentifier];
}
- (void) observeValueForKeyPath: (NSString *) path ofObject: (id) object change: (NSDictionary *) change context: (void *) context {
    [calls appendString: @"kvo "];
}
@end

static NSString *joined(NSToolbar *toolbar) {
    NSString *fromItems = [[toolbar.items valueForKey: @"itemIdentifier"] componentsJoinedByString: @","];
    CHECK([[toolbar.itemIdentifiers componentsJoinedByString: @","] isEqualToString: fromItems]);
    return fromItems;
}

// The removals, or everything else, in order. Where the removals come among the other calls is not compared:
// macOS announces them last for a toolbar in a window and first for one that is in none.
static NSArray *part(NSString *log, BOOL removals) {
    return [[log componentsSeparatedByString: @" "] filteredArrayUsingPredicate:
        [NSPredicate predicateWithBlock: ^BOOL (NSString *call, NSDictionary *bindings) {
            return [call hasPrefix: @"remove:"] == removals;
        }]];
}

// Sets the identifiers and checks the resulting items and the calls.
static void set(NSToolbar *toolbar, NSArray *identifiers, NSString *result, NSString *expectedCalls) {
    [calls setString: @""];
    toolbar.itemIdentifiers = identifiers;
    if (![joined(toolbar) isEqualToString: result] || ![part(calls, NO) isEqual: part(expectedCalls, NO)] ||
        ![part(calls, YES) isEqual: part(expectedCalls, YES)]) {
        fprintf(stderr, "FAIL: wanted %s / %s, got %s / %s\n", result.UTF8String, expectedCalls.UTF8String,
                joined(toolbar).UTF8String, calls.UTF8String);
        failures++;
    }
}

static void run(Delegate *delegate, BOOL inWindow) {
    NSToolbar *toolbar = [[NSToolbar alloc] initWithIdentifier: inWindow ? @"ids-window" : @"ids-free"];
    toolbar.delegate = delegate;
    NSArray *names = @[ NSToolbarWillAddItemNotification, NSToolbarDidRemoveItemNotification ];
    for (NSString *name in names)
        [[NSNotificationCenter defaultCenter] addObserver: delegate selector: @selector(note:) name: name object: toolbar];

    NSWindow *window = nil;
    if (inWindow) {
        window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 600, 200)
                                             styleMask: NSWindowStyleMaskTitled
                                               backing: NSBackingStoreBuffered
                                                 defer: NO];
        window.releasedWhenClosed = NO;
        window.toolbar = toolbar;
        CHECK([joined(toolbar) isEqualToString: @"a,b,c"]);
    } else {
        CHECK(toolbar.items.count == 0);
        set(toolbar, @[ @"a", @"b", @"c" ], @"a,b,c", @"ask:a:1 add:a ask:b:1 add:b ask:c:1 add:c ");
    }

    NSArray *before = [toolbar.items copy];
    set(toolbar, @[ @"a", @"b", @"c" ], @"a,b,c", @"");
    // A removed item that comes back is asked for again and is a new object.
    set(toolbar, @[ @"a", @"c" ], @"a,c", @"remove:b ");
    set(toolbar, @[ @"a", @"b", @"c" ], @"a,b,c", @"ask:b:1 add:b ");
    CHECK(toolbar.items[1] != before[1]);
    set(toolbar, @[ @"c", @"d", @"a" ], @"c,d,a", @"ask:d:1 add:d remove:b ");
    CHECK(toolbar.items[0] == before[2] && toolbar.items[2] == before[0]);
    if (inWindow)
        CHECK([[[toolbar.visibleItems valueForKey: @"itemIdentifier"] componentsJoinedByString: @","]
            isEqualToString: @"c,d,a"]);
    set(toolbar, @[ @"a", @"unknown", @"c" ], @"a,c", @"ask:unknown:1 remove:d ");
    set(toolbar, @[ @"m", @"a", @"m" ], @"m,a,m", @"ask:m:1 add:m ask:m:1 add:m remove:c ");
    CHECK(toolbar.items[0] != toolbar.items[2]);
    set(toolbar, @[ NSToolbarSpaceItemIdentifier, @"a" ],
        [NSString stringWithFormat: @"%@,a", NSToolbarSpaceItemIdentifier],
        [NSString stringWithFormat: @"add:%@ remove:m remove:m ", NSToolbarSpaceItemIdentifier]);
    NSToolbarItem *space = toolbar.items[0];
    set(toolbar, @[ @"a", NSToolbarSpaceItemIdentifier ],
        [NSString stringWithFormat: @"a,%@", NSToolbarSpaceItemIdentifier], @"");
    CHECK(toolbar.items[1] == space);
    set(toolbar, @[], @"", [NSString stringWithFormat: @"remove:a remove:%@ ", NSToolbarSpaceItemIdentifier]);

    BOOL raised = NO;
    @try {
        NSArray *none = nil;
        toolbar.itemIdentifiers = none;
    } @catch (NSException *exception) {
        raised = [exception.name isEqualToString: NSInternalInconsistencyException];
    }
    CHECK(raised);

    [toolbar addObserver: delegate forKeyPath: @"itemIdentifiers" options: 0 context: NULL];
    [calls setString: @""];
    toolbar.itemIdentifiers = @[];
    CHECK([calls isEqualToString: @"kvo "]);
    [calls setString: @""];
    [toolbar insertItemWithItemIdentifier: @"d" atIndex: 0];
    CHECK([calls containsString: @"kvo "]);
    [toolbar removeObserver: delegate forKeyPath: @"itemIdentifiers"];

    // Items set before the toolbar has a window give way to the default ones when it gets one.
    if (!inWindow) {
        window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 600, 200)
                                             styleMask: NSWindowStyleMaskTitled
                                               backing: NSBackingStoreBuffered
                                                 defer: NO];
        window.releasedWhenClosed = NO;
        window.toolbar = toolbar;
        CHECK([joined(toolbar) isEqualToString: @"a,b,c"]);
    }
    window.toolbar = nil;
    [[NSNotificationCenter defaultCenter] removeObserver: delegate];
}

// Setting the items a toolbar already has leaves a text field that is being edited in one of them alone.
static void runEditing(Delegate *delegate) {
    NSToolbar *toolbar = [[NSToolbar alloc] initWithIdentifier: @"ids-editing"];
    toolbar.delegate = delegate;
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 600, 200)
                                                   styleMask: NSWindowStyleMaskTitled
                                                     backing: NSBackingStoreBuffered
                                                       defer: NO];
    window.releasedWhenClosed = NO;
    window.toolbar = toolbar;
    toolbar.itemIdentifiers = @[ @"a", @"field" ];
    NSTextField *field = (NSTextField *) toolbar.items.lastObject.view;
    CHECK([window makeFirstResponder: field] && field.currentEditor != nil);
    toolbar.itemIdentifiers = @[ @"a", @"field" ];
    CHECK(field.window == window && field.currentEditor != nil);
    window.toolbar = nil;
}

// An autosaving toolbar in a window writes the new identifiers to the user defaults. The key's name is not public.
static void runAutosave(Delegate *delegate) {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    NSToolbar *toolbar = [[NSToolbar alloc] initWithIdentifier: NSUUID.UUID.UUIDString];
    toolbar.delegate = delegate;
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 600, 200)
                                                   styleMask: NSWindowStyleMaskTitled
                                                     backing: NSBackingStoreBuffered
                                                       defer: NO];
    window.releasedWhenClosed = NO;
    window.toolbar = toolbar;
    toolbar.autosavesConfiguration = YES;
    NSString *domain = NSBundle.mainBundle.bundleIdentifier ?: NSProcessInfo.processInfo.processName;
    NSSet *old = [NSSet setWithArray: [[defaults persistentDomainForName: domain] allKeys]];
    toolbar.itemIdentifiers = @[ @"c", @"a" ];
    BOOL saved = NO;
    NSDictionary *all = [defaults persistentDomainForName: domain];
    for (NSString *key in all) {
        id value = all[key];
        if (![old containsObject: key] && [value isKindOfClass: [NSDictionary class]] &&
            [[value allValues] containsObject: @[ @"c", @"a" ]]) {
            saved = YES;
            [defaults removeObjectForKey: key];
        }
    }
    CHECK(saved);
    window.toolbar = nil;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        calls = [NSMutableString new];
        Delegate *delegate = [Delegate new];
        run(delegate, NO);
        run(delegate, YES);
        runEditing(delegate);
        runAutosave(delegate);
    }
    printf("%s\n", failures ? "FAIL" : "PASS");
    return failures ? 1 : 0;
}
