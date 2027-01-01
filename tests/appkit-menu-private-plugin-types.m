// Regression test for private -[NSMenu _setMenuPluginTypes:] and -[NSMenu _menuPluginTypes].
// Evidence: macOS 26.1 black-box probe P47 (fresh default, 3 -> 0 sequence, and 8 set values).
// Build: clang -fno-objc-arc -framework AppKit tests/appkit-menu-private-plugin-types.m -o test
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

@interface NSMenu (MenuPluginTypesTest)
- (NSUInteger) _menuPluginTypes;
- (void) _setMenuPluginTypes: (NSUInteger) types;
@end

static int failures = 0;

static void expect(BOOL cond, const char *what) {
    if (!cond) {
        fprintf(stderr, "FAIL: %s\n", what);
        failures++;
    } else {
        printf("PASS: %s\n", what);
    }
}

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];

    SEL setSel = @selector(_setMenuPluginTypes:);
    SEL getSel = @selector(_menuPluginTypes);
    SEL pubSel = sel_registerName("menuPluginTypes");

    // P47-observed class ownership and method encodings (64-bit Darwin).
    expect(![NSObject instancesRespondToSelector: setSel],
           "NSObject does not respond to -_setMenuPluginTypes:");
    expect([NSMenu instancesRespondToSelector: setSel],
           "NSMenu responds to -_setMenuPluginTypes:");
    expect([NSMenu instancesRespondToSelector: getSel],
           "NSMenu responds to -_menuPluginTypes");
    expect(![NSMenu instancesRespondToSelector: pubSel],
           "NSMenu does not respond to public -menuPluginTypes");

    Method setMethod = class_getInstanceMethod([NSMenu class], setSel);
    expect(setMethod != NULL, "NSMenu has instance method -_setMenuPluginTypes:");
    if (setMethod != NULL) {
        char *retType = method_copyReturnType(setMethod);
        unsigned int argCount = method_getNumberOfArguments(setMethod);
        char *argType = argCount >= 3 ? method_copyArgumentType(setMethod, 2) : NULL;
        expect(retType != NULL && strcmp(retType, @encode(void)) == 0,
               "-_setMenuPluginTypes: returns void");
        expect(argCount == 3,
               "-_setMenuPluginTypes: takes 1 explicit argument");
        expect(argType != NULL && strcmp(argType, @encode(NSUInteger)) == 0,
               "-_setMenuPluginTypes: argument is NSUInteger");
#if __LP64__
        const char *enc = method_getTypeEncoding(setMethod);
        expect(enc != NULL && strcmp(enc, "v24@0:8Q16") == 0,
               "-_setMenuPluginTypes: LP64 type encoding is v24@0:8Q16");
#endif
        free(retType);
        free(argType);
    }

    Method getMethod = class_getInstanceMethod([NSMenu class], getSel);
    expect(getMethod != NULL, "NSMenu has instance method -_menuPluginTypes");
    if (getMethod != NULL) {
        char *retType = method_copyReturnType(getMethod);
        unsigned int argCount = method_getNumberOfArguments(getMethod);
        expect(retType != NULL && strcmp(retType, @encode(NSUInteger)) == 0,
               "-_menuPluginTypes returns NSUInteger");
        expect(argCount == 2,
               "-_menuPluginTypes takes 0 explicit arguments");
#if __LP64__
        const char *enc = method_getTypeEncoding(getMethod);
        expect(enc != NULL && strcmp(enc, "Q16@0:8") == 0,
               "-_menuPluginTypes LP64 type encoding is Q16@0:8");
#endif
        free(retType);
    }

    // P47-observed default and 3 -> 0 transition on one menu.
    NSMenu *fresh = [[NSMenu alloc] initWithTitle: @"Fresh"];
    expect([fresh _menuPluginTypes] == NSUIntegerMax,
           "fresh NSMenu returns NSUIntegerMax");
    [fresh _setMenuPluginTypes: (NSUInteger)3];
    expect([fresh _menuPluginTypes] == NSUIntegerMax,
           "setting 3 keeps NSUIntegerMax");
    [fresh _setMenuPluginTypes: (NSUInteger)0];
    expect([fresh _menuPluginTypes] == ~(NSUInteger)3,
           "setting 0 after 3 returns ~3");
    [fresh release];

    // P47-observed 8 set inputs on fresh menus.
    const NSUInteger p47Values[] = {
        (NSUInteger)0,
        (NSUInteger)1,
        (NSUInteger)2,
        (NSUInteger)3,
        (NSUInteger)4,
        (NSUInteger)8,
        (NSUInteger)0xFF,
        NSUIntegerMax
    };
    const size_t p47Count = sizeof(p47Values) / sizeof(p47Values[0]);
    size_t i;
    for (i = 0; i < p47Count; i++) {
        NSUInteger value = p47Values[i];
        NSUInteger expected = (~(NSUInteger)3) | (value & (NSUInteger)3);
        NSMenu *perValue = [[NSMenu alloc] initWithTitle: @"PerValue"];
        [perValue _setMenuPluginTypes: value];
        expect([perValue _menuPluginTypes] == expected,
               "P47 input on fresh menu preserves low 2 bits with upper bits set");
        [perValue release];
    }

    // Darling extra checks beyond P47 (NSObject getter, ~3 input, full reused-menu
    // overwrite sequence, two-instance isolation; also compiled for 32-bit NSUInteger).
    expect(![NSObject instancesRespondToSelector: getSel],
           "NSObject does not respond to -_menuPluginTypes");

    const NSUInteger extraValues[] = {
        (NSUInteger)0,
        (NSUInteger)1,
        (NSUInteger)2,
        (NSUInteger)3,
        (NSUInteger)4,
        (NSUInteger)8,
        (NSUInteger)0xFF,
        NSUIntegerMax,
        ~(NSUInteger)3
    };
    const size_t extraCount = sizeof(extraValues) / sizeof(extraValues[0]);
    NSMenu *reused = [[NSMenu alloc] initWithTitle: @"Reused"];
    for (i = 0; i < extraCount; i++) {
        NSUInteger value = extraValues[i];
        NSUInteger expected = (~(NSUInteger)3) | (value & (NSUInteger)3);
        [reused _setMenuPluginTypes: value];
        expect([reused _menuPluginTypes] == expected,
               "reused menu preserves low 2 bits with upper bits set");
    }
    [reused release];

    NSMenu *menuA = [[NSMenu alloc] initWithTitle: @"A"];
    NSMenu *menuB = [[NSMenu alloc] initWithTitle: @"B"];
    expect([menuA _menuPluginTypes] == NSUIntegerMax &&
           [menuB _menuPluginTypes] == NSUIntegerMax,
           "two fresh menus both start at NSUIntegerMax");
    [menuA _setMenuPluginTypes: 0];
    expect([menuA _menuPluginTypes] == ~(NSUInteger)3,
           "menuA stores masked value 0");
    expect([menuB _menuPluginTypes] == NSUIntegerMax,
           "menuB remains unaffected after setting menuA");
    [menuB _setMenuPluginTypes: 1];
    expect([menuA _menuPluginTypes] == ~(NSUInteger)3,
           "menuA remains unaffected after setting menuB");
    expect([menuB _menuPluginTypes] == ((~(NSUInteger)3) | (NSUInteger)1),
           "menuB stores masked value 1");
    [menuA release];
    [menuB release];

    [pool release];

    if (failures != 0) {
        fprintf(stderr, "FAILED (%d checks)\n", failures);
        return 1;
    }
    printf("ALL PASSED\n");
    return 0;
}
