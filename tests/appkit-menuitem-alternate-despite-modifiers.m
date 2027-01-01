// Copyright (C) 2026 Lubos Dolezel
//
// The private methods -[NSMenuItem _setIsAlternateDespiteNonmatchingModifiers:] and -_isAlternateDespiteNonmatchingModifiers.
// SwiftUI's NSMenuItem subclass sends the setter while it sizes a Picker pop-up; without it the message raised unrecognized
// selector and aborted Xcode's New File. The test needs no window server and no NSApplication: it checks that an item responds,
// that the flag is NO at first, can be set to YES and back to NO, and that a copy keeps it. Prints PASS or FAIL lines.
#import <AppKit/AppKit.h>
#include <stdio.h>

@interface NSMenuItem (AlternateDespiteModifiersTest)
- (BOOL) _isAlternateDespiteNonmatchingModifiers;
- (void) _setIsAlternateDespiteNonmatchingModifiers: (BOOL) flag;
@end

static int failures;

static void report(BOOL ok, const char *label) {
    printf("%s %s\n", ok ? "PASS" : "FAIL", label);
    failures += !ok;
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    @autoreleasepool {
        NSMenuItem *item = [[[NSMenuItem alloc] initWithTitle: @"Item" action: NULL keyEquivalent: @""] autorelease];
        BOOL hasSetter = [item respondsToSelector: @selector(_setIsAlternateDespiteNonmatchingModifiers:)];
        BOOL hasGetter = [item respondsToSelector: @selector(_isAlternateDespiteNonmatchingModifiers)];
        report(hasSetter, "NSMenuItem responds to _setIsAlternateDespiteNonmatchingModifiers:");
        report(hasGetter, "NSMenuItem responds to _isAlternateDespiteNonmatchingModifiers");
        if (!hasSetter || !hasGetter) return 1;
        @try {
            report(![item _isAlternateDespiteNonmatchingModifiers], "flag is NO at first");
            [item _setIsAlternateDespiteNonmatchingModifiers: YES];
            report([item _isAlternateDespiteNonmatchingModifiers], "flag reads YES after setting YES");
            NSMenuItem *copy = [[item copy] autorelease];
            report([copy _isAlternateDespiteNonmatchingModifiers], "a copy keeps the flag");
            [item _setIsAlternateDespiteNonmatchingModifiers: NO];
            report(![item _isAlternateDespiteNonmatchingModifiers], "flag reads NO after setting NO");
            report([copy _isAlternateDespiteNonmatchingModifiers], "the copy is independent of the original");
        } @catch (NSException *e) {
            printf("FAIL exception: %s\n", [[e description] UTF8String]);
            return 1;
        }
    }
    if (failures) return 1;
    printf("PASS\n");
    return 0;
}
