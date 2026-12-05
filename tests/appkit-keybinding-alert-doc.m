// Copyright (C) 2026 Cristian Magherusan-Stanciu
//
// Regression tests for:
// - NSAlert button NSRoundedBezelStyle
// - NSTextField allowsDefaultTighteningForTruncation
// - NSMenuItem _keyEquivalentDisplayOverride (storage, copy, dealloc, menu notification)
// - NSKeyBindingManager singleton, dictionary copy/clear, stub methods, zero ivars (macOS has no -flushQuote)
// - NSTextInputContext _currentKeyboardType / _currentKeyboardLayoutName
// - NSDocumentController _resolveRecentDocumentsForKey:asynchronousUpdater:
//
// Build without ARC.

#import <AppKit/AppKit.h>
#import <objc/message.h>
#import <objc/runtime.h>
#include <stdint.h>
#include <stdio.h>

static int failures = 0;

#define CHECK(cond)                                                            \
    do {                                                                       \
        if (!(cond)) {                                                         \
            fprintf(stderr, "FAIL %s:%d: %s\n", __func__, __LINE__, #cond);    \
            failures++;                                                        \
        }                                                                      \
    } while (0)

@interface NSKeyBindingManager (TestSPI)
+ (NSKeyBindingManager *) sharedKeyBindingManager;
+ (void) interpretKeyEvents: (NSArray *) eventArray sender: (id) sender;
- (NSDictionary *) dictionary;
- (void) setDictionary: (NSDictionary *) dictionary;
- (void) interpretKeyEvents: (NSArray *) eventArray forClient: (id) client;
- (BOOL) interpretEventAsCommand: (id) event forClient: (id) client;
@end

@interface NSMenuItem (TestSPI)
- (NSString *) _keyEquivalentDisplayOverride;
- (void) _setKeyEquivalentDisplayOverride: (NSString *) overrideString;
@end

@interface NSTextInputContext (TestSPI)
+ (uint32_t) _currentKeyboardType;
+ (NSString *) _currentKeyboardLayoutName;
@end

@interface NSDocumentController (TestSPI)
- (NSArray *) _resolveRecentDocumentsForKey: (NSString *) key
                        asynchronousUpdater: (void (^)(NSArray *)) updater;
@end

@interface TighteningTextFieldSubclass : NSTextField {
  @public
    NSInteger _subMarker;
}
@end

@implementation TighteningTextFieldSubclass
@end

static void testAlertButtonBezelStyle(void) {
    NSAlert *alert = [[NSAlert alloc] init];
    NSButton *first = [alert addButtonWithTitle: @"OK"];
    NSButton *second = [alert addButtonWithTitle: @"Cancel"];
    CHECK(first != nil && second != nil);
    CHECK([first bezelStyle] == NSRoundedBezelStyle);
    CHECK([second bezelStyle] == NSRoundedBezelStyle);

    [alert setShowsSuppressionButton: YES];
    CHECK([[alert suppressionButton] bezelStyle] != NSRoundedBezelStyle);
    [alert layout];
    NSEdgeInsets firstInsets = [first alignmentRectInsets];
    CHECK([first frame].size.height >= 32.0);
    CHECK([first frame].size.height - firstInsets.top - firstInsets.bottom >= 21.0);
    [alert release];

    NSAlert *formatted = [NSAlert alertWithMessageText: @"Msg"
                                         defaultButton: @"Save"
                                       alternateButton: @"Discard"
                                           otherButton: @"Help"
                             informativeTextWithFormat: @"Info"];
    CHECK([[formatted buttons] count] == 3);
    [formatted layout];
    for (NSButton *button in [formatted buttons]) {
        CHECK([button bezelStyle] == NSRoundedBezelStyle);
        CHECK([button frame].size.height >= 32.0);
    }

    NSError *err = [NSError errorWithDomain: NSCocoaErrorDomain
                                       code: 1
                                   userInfo: @{
                                       NSLocalizedDescriptionKey: @"Err",
                                       NSLocalizedRecoveryOptionsErrorKey: @[ @"Retry", @"Ignore" ]
                                   }];
    NSAlert *errAlert = [NSAlert alertWithError: err];
    CHECK([[errAlert buttons] count] == 2);
    for (NSButton *button in [errAlert buttons])
        CHECK([button bezelStyle] == NSRoundedBezelStyle);

    NSAlert *defaultOk = [[NSAlert alloc] init];
    SEL layoutIfNeededSel = NSSelectorFromString(@"layoutIfNeeded");
    CHECK([defaultOk respondsToSelector: layoutIfNeededSel]);
    ((void (*)(id, SEL)) objc_msgSend)(defaultOk, layoutIfNeededSel);
    CHECK([[defaultOk buttons] count] == 1);
    NSButton *okBtn = [[defaultOk buttons] objectAtIndex: 0];
    CHECK([okBtn bezelStyle] == NSRoundedBezelStyle);
    CHECK([okBtn frame].size.height >= 32.0);
    [defaultOk release];
}

static void testTextFieldTightening(void) {
#if !__OBJC2__
    CHECK(class_getInstanceSize([NSTextField class]) == 0x64);
    CHECK(class_getInstanceSize([NSMenuItem class]) == 0x40);
#endif
    NSTextField *field = [[NSTextField alloc] initWithFrame: NSMakeRect(0, 0, 100, 22)];
    NSTextField *other = [[NSTextField alloc] initWithFrame: NSMakeRect(0, 0, 100, 22)];
    CHECK(![field allowsDefaultTighteningForTruncation]);
    CHECK(![other allowsDefaultTighteningForTruncation]);

    [field setAllowsDefaultTighteningForTruncation: YES];
    CHECK([field allowsDefaultTighteningForTruncation]);
    CHECK(![other allowsDefaultTighteningForTruncation]);

    [field setAllowsDefaultTighteningForTruncation: NO];
    CHECK(![field allowsDefaultTighteningForTruncation]);
    [field release];
    [other release];

    NSTextField *label = [NSTextField labelWithString: @"Hello"];
    NSTextField *wrapping = [NSTextField wrappingLabelWithString: @"World"];
    NSTextField *editable = [NSTextField textFieldWithString: @"Edit"];
    NSAttributedString *attr = [[[NSAttributedString alloc] initWithString: @"Attr"] autorelease];
    NSTextField *attrLabel = [NSTextField labelWithAttributedString: attr];
    CHECK(![label allowsDefaultTighteningForTruncation]);
    CHECK(![wrapping allowsDefaultTighteningForTruncation]);
    CHECK(![editable allowsDefaultTighteningForTruncation]);
    CHECK(![attrLabel allowsDefaultTighteningForTruncation]);

    [label setAllowsDefaultTighteningForTruncation: YES];
    CHECK([label allowsDefaultTighteningForTruncation]);

    TighteningTextFieldSubclass *sub = [[TighteningTextFieldSubclass alloc] initWithFrame: NSMakeRect(0, 0, 80, 20)];
    sub->_subMarker = 0x12345678;
    CHECK(![sub allowsDefaultTighteningForTruncation]);
    [sub setAllowsDefaultTighteningForTruncation: YES];
    CHECK([sub allowsDefaultTighteningForTruncation]);
    CHECK(sub->_subMarker == 0x12345678);
    [sub release];
}

static void testMenuItemKeyEquivalentDisplayOverride(void) {
    NSMenu *menu = [[NSMenu alloc] initWithTitle: @"Test"];
    NSMenuItem *item = [menu addItemWithTitle: @"Run" action: NULL keyEquivalent: @"r"];

    CHECK([item _keyEquivalentDisplayOverride] == nil);

    __block NSInteger changeCount = 0;
    id observer = [[NSNotificationCenter defaultCenter]
        addObserverForName: NSMenuDidChangeItemNotification
                    object: menu
                     queue: nil
                usingBlock: ^(NSNotification *note) {
                    changeCount++;
                }];

    NSMutableString *mutableOverride = [NSMutableString stringWithString: @"Cmd-R"];
    [item _setKeyEquivalentDisplayOverride: mutableOverride];
    [mutableOverride appendString: @"-Mutated"];
    CHECK([[item _keyEquivalentDisplayOverride] isEqualToString: @"Cmd-R"]);
    CHECK(changeCount == 1);

    NSMenuItem *copy = [item copy];
    CHECK([[copy _keyEquivalentDisplayOverride] isEqualToString: @"Cmd-R"]);

    [item _setKeyEquivalentDisplayOverride: @"Alt-R"];
    CHECK([[item _keyEquivalentDisplayOverride] isEqualToString: @"Alt-R"]);
    CHECK([[copy _keyEquivalentDisplayOverride] isEqualToString: @"Cmd-R"]);
    CHECK(changeCount == 2);

    [item _setKeyEquivalentDisplayOverride: nil];
    CHECK([item _keyEquivalentDisplayOverride] == nil);
    CHECK([[copy _keyEquivalentDisplayOverride] isEqualToString: @"Cmd-R"]);
    CHECK(changeCount == 3);

    [copy release];
    [[NSNotificationCenter defaultCenter] removeObserver: observer];
    [menu release];

    @autoreleasepool {
        NSMenuItem *ephemeral = [[NSMenuItem alloc] initWithTitle: @"Temp"
                                                           action: NULL
                                                    keyEquivalent: @""];
        [ephemeral _setKeyEquivalentDisplayOverride: [NSMutableString stringWithString: @"Esc"]];
        CHECK([[ephemeral _keyEquivalentDisplayOverride] isEqualToString: @"Esc"]);
        [ephemeral release];
    }
}

static void testKeyBindingManager(void) {
    Class cls = [NSKeyBindingManager class];
    CHECK(cls != Nil);
    CHECK(class_getInstanceSize(cls) == sizeof(id));

    NSKeyBindingManager *mgr = [NSKeyBindingManager sharedKeyBindingManager];
    CHECK(mgr != nil);
    CHECK([NSKeyBindingManager sharedKeyBindingManager] == mgr);

    NSDictionary *initial = [mgr dictionary];
    CHECK(initial != nil && [initial count] == 0);

    NSMutableDictionary *bindings = [NSMutableDictionary dictionaryWithObject: @"insertNewline:"
                                                                       forKey: @"\r"];
    [mgr setDictionary: bindings];
    [bindings setObject: @"cancelOperation:" forKey: @"\x1b"];
    CHECK([[mgr dictionary] count] == 1);
    CHECK([[[mgr dictionary] objectForKey: @"\r"] isEqualToString: @"insertNewline:"]);

    [NSKeyBindingManager interpretKeyEvents: @[] sender: nil];
    [mgr interpretKeyEvents: @[] forClient: nil];
    CHECK(![mgr interpretEventAsCommand: nil forClient: nil]);

    [mgr setDictionary: nil];
    NSDictionary *cleared = [mgr dictionary];
    CHECK(cleared != nil && [cleared count] == 0);
}

static void testTextInputContextKeyboardQueries(void) {
    // QUIRK (black-box observation on macOS 26.7.3): the keyboard type is 0 here, as LMGetKbdType gives.
    CHECK([NSTextInputContext _currentKeyboardType] == 0);
    CHECK([[NSTextInputContext _currentKeyboardLayoutName] isEqualToString: @"U.S."]);
}

static void testDocumentControllerResolveRecentDocuments(void) {
    NSDocumentController *controller = [NSDocumentController sharedDocumentController];
    CHECK(controller != nil);

    NSString *key = @"TestRecentDocumentURLsKey";
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    [defaults setObject: @[ @"/tmp/doc-one.txt", @"/tmp/doc-two.txt" ] forKey: key];

    __block BOOL called = NO;
    __block NSArray *resolved = nil;
    __block BOOL calledOnMainThread = NO;
    NSArray *returned = [controller _resolveRecentDocumentsForKey: key
                                              asynchronousUpdater: ^(NSArray *urls) {
                                                  called = YES;
                                                  calledOnMainThread = [NSThread isMainThread];
                                                  resolved = [urls copy];
                                              }];
    // QUIRK (black-box observation on macOS 26.1): the method returns an empty array immediately and the updater has
    // not run yet. That a custom key of path strings later calls the updater with URLs is our design: 26.1 never
    // called it for such a key (the unset-key case below pins the observed call).
    CHECK(returned != nil && [returned isKindOfClass: [NSArray class]] && [returned count] == 0);
    CHECK(!called);
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.3]];
    CHECK(called);
    CHECK(calledOnMainThread);
    CHECK([resolved count] == 2);
    CHECK([[resolved objectAtIndex: 0] isKindOfClass: [NSURL class]]);
    CHECK([[[resolved objectAtIndex: 0] path] isEqualToString: @"/tmp/doc-one.txt"]);
    CHECK([[[resolved objectAtIndex: 1] path] isEqualToString: @"/tmp/doc-two.txt"]);
    [resolved release];

    // QUIRK (black-box observation on macOS 26.1, unset key): empty array returned at once, then one updater call on
    // the main thread.
    __block int missingCalls = 0;
    __block BOOL missingOnMain = NO;
    NSArray *missingReturn = [controller _resolveRecentDocumentsForKey: @"TestRecentDocumentsMissingKey"
                                                  asynchronousUpdater: ^(NSArray *urls) {
                                                      missingCalls++;
                                                      missingOnMain = [NSThread isMainThread];
                                                  }];
    CHECK(missingReturn != nil && [missingReturn isKindOfClass: [NSArray class]] && [missingReturn count] == 0);
    CHECK(missingCalls == 0);
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.3]];
    CHECK(missingCalls == 1 && missingOnMain);

    // A nil updater is ignored (not observed on macOS; a nil key is not exercised).
    NSArray *nilUpdaterReturn = [controller _resolveRecentDocumentsForKey: key asynchronousUpdater: nil];
    CHECK(nilUpdaterReturn != nil && [nilUpdaterReturn isKindOfClass: [NSArray class]] && [nilUpdaterReturn count] == 0);

    [defaults removeObjectForKey: key];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        testAlertButtonBezelStyle();
        testTextFieldTightening();
        testMenuItemKeyEquivalentDisplayOverride();
        testKeyBindingManager();
        testTextInputContextKeyboardQueries();
        testDocumentControllerResolveRecentDocuments();
    }
    printf("%s: appkit-keybinding-alert-doc (%d failure(s))\n",
           failures == 0 ? "PASS" : "FAIL", failures);
    return failures != 0 ? 1 : 0;
}
