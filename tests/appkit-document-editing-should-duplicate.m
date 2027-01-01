// CFLAGS: -fno-objc-arc -framework Foundation -framework AppKit
// Darling only: a subclass of NSDocument answers the private
// -editingShouldAutomaticallyDuplicate with NO, and a menu item whose target asks
// its document for it while validating can be validated and performed by its key.
// Needs no window server.
#import <AppKit/AppKit.h>
#include <stdio.h>

@interface NSDocument (Private)
- (BOOL) editingShouldAutomaticallyDuplicate;
@end

static int failures;

static void expect(BOOL condition, const char *what) {
    printf("%s %s\n", condition ? "PASS" : "FAIL", what);
    if (!condition)
        failures++;
}

@interface TestDocument : NSDocument
@end

@implementation TestDocument
@end

@interface Target : NSObject {
@public
    NSDocument *document;
    int validations;
    int actions;
}
- (void) act: (id) sender;
@end

@implementation Target
- (void) act: (id) sender {
    actions++;
}
- (BOOL) validateMenuItem: (NSMenuItem *) item {
    BOOL duplicates = [document editingShouldAutomaticallyDuplicate];
    validations++;
    return !duplicates;
}
@end

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    @autoreleasepool {
        [NSApplication sharedApplication];

        Target *target = [[Target alloc] init];
        target->document = [[TestDocument alloc] init];
        NSMenu *menu = [[NSMenu alloc] initWithTitle: @"Main"];
        NSMenuItem *item = [menu addItemWithTitle: @"Act" action: @selector(act:) keyEquivalent: @"r"];
        [item setTarget: target];
        NSEvent *key = [NSEvent keyEventWithType: NSKeyDown location: NSZeroPoint
                                   modifierFlags: NSCommandKeyMask timestamp: 0 windowNumber: 0
                                         context: nil characters: @"r" charactersIgnoringModifiers: @"r"
                                       isARepeat: NO keyCode: 15];
        @try {
            expect([target->document editingShouldAutomaticallyDuplicate] == NO, "a document subclass answers NO");
            [menu update];
            expect(target->validations > 0 && [item isEnabled], "the menu item is validated and enabled");
            expect([menu performKeyEquivalent: key], "the key equivalent is taken");
            expect(target->actions == 1, "the action is performed once");
        } @catch (NSException *exception) {
            expect(NO, [[exception name] UTF8String]);
        }

        [menu release];
        [target->document release];
        [target release];
    }
    printf(failures ? "FAIL (%d)\n" : "PASS\n", failures);
    return failures != 0;
}
