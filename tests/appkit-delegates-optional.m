// CFLAGS: -framework Foundation -framework AppKit
// The methods of these delegate protocols are optional, as their documentation says, and NSSplitView hands over the
// index of a divider as an NSInteger. A protocol of AppKit replaces the one in a program, so what it says at run time
// is what a program that forwards delegate methods sees.
// Prints PASS, or the failures with a non-zero exit status.
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int failures = 0;

#define CHECK(cond, name) do { if (!(cond)) { printf("FAIL %s: %s\n", name, #cond); failures++; } } while (0)

static const struct { const char *protocol, *method; } cases[] = {
    { "NSAlertDelegate", "alertShowHelp:" },
    { "NSAnimationDelegate", "animationDidEnd:" },
    { "NSDatePickerCellDelegate", "datePickerCell:validateProposedDateValue:timeInterval:" },
    { "NSDrawerDelegate", "drawerShouldOpen:" },
    { "NSPathControlDelegate", "pathControl:validateDrop:" },
    { "NSSplitViewDelegate", "splitView:shouldHideDividerAtIndex:" },
};

static BOOL indexIsInteger(NSMethodSignature *signature) {
    return strcmp([signature getArgumentTypeAtIndex: [signature numberOfArguments] - 1], @encode(NSInteger)) == 0;
}

int main(void) {
    @autoreleasepool {
        for (size_t i = 0; i < sizeof(cases) / sizeof(cases[0]); i++) {
            Protocol *protocol = objc_getProtocol(cases[i].protocol);
            SEL method = sel_registerName(cases[i].method);
            CHECK(protocol != NULL, cases[i].protocol);
            if (protocol == NULL)
                continue;
            unsigned int required = 0;
            free(protocol_copyMethodDescriptionList(protocol, YES, YES, &required));
            CHECK(required == 0, cases[i].protocol);
            CHECK(protocol_conformsToProtocol(protocol, @protocol(NSObject)), cases[i].protocol);
            CHECK(protocol_getMethodDescription(protocol, method, NO, YES).name != NULL, cases[i].protocol);
        }

        // The type of the last argument, the index of a divider
        static const char *const indexed[] = {
            "splitView:shouldCollapseSubview:forDoubleClickOnDividerAtIndex:",
            "splitView:constrainMinCoordinate:ofSubviewAt:",
            "splitView:constrainMaxCoordinate:ofSubviewAt:",
            "splitView:constrainSplitPosition:ofSubviewAt:",
            "splitView:shouldHideDividerAtIndex:",
            "splitView:effectiveRect:forDrawnRect:ofDividerAtIndex:",
            "splitView:additionalEffectiveRectOfDividerAtIndex:",
        };
        Protocol *protocol = objc_getProtocol("NSSplitViewDelegate");
        for (size_t i = 0; protocol != NULL && i < sizeof(indexed) / sizeof(indexed[0]); i++) {
            const char *types = protocol_getMethodDescription(protocol, sel_registerName(indexed[i]), NO, YES).types;
            CHECK(types != NULL && indexIsInteger([NSMethodSignature signatureWithObjCTypes: types]), indexed[i]);
        }
        CHECK(indexIsInteger([NSSplitView instanceMethodSignatureForSelector: @selector(setPosition:ofDividerAtIndex:)]), "setPosition:");
        CHECK(indexIsInteger([NSSplitView instanceMethodSignatureForSelector: @selector(minPossiblePositionOfDividerAtIndex:)]), "min");
        CHECK(indexIsInteger([NSSplitView instanceMethodSignatureForSelector: @selector(maxPossiblePositionOfDividerAtIndex:)]), "max");
    }
    puts(failures ? "FAILED" : "PASS");
    return failures != 0;
}
