// Copyright (C) 2026 Lubos Dolezel
//
// QUIRK test: AppKit's private class NSCarbonMenuImpl has an instance method
// -_carbonTargetItemEvent:handlerCallRef: (an application that replaces its implementation at start-up aborts
// when the class has no such method). The method reports that a Carbon event was not handled, which is
// eventNotHandledErr (-9874) in Carbon's Events.h. See the QUIRK comment in NSCarbonMenuImpl.m for the evidence.
// Build: clang -framework AppKit appkit-carbon-menu-impl-target-item-event.m (no ARC)
#import <AppKit/AppKit.h>
#import <objc/message.h>
#import <objc/runtime.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

int main(void)
{
    @autoreleasepool {
        Class cls = NSClassFromString(@"NSCarbonMenuImpl");
        SEL sel = NSSelectorFromString(@"_carbonTargetItemEvent:handlerCallRef:");
        CHECK(cls != Nil);
        CHECK(class_getInstanceMethod(cls, sel) != NULL);
        CHECK([cls instancesRespondToSelector:sel]);

        // The lookup finds a method that belongs to the class itself, so replacing it (exchanging
        // implementations) works and is undone by exchanging again.
        Method method = class_getInstanceMethod(cls, sel);
        IMP original = method_getImplementation(method);
        IMP replaced = method_setImplementation(method, original);
        CHECK(replaced == original);

        id impl = [[cls alloc] init];
        int result = ((int (*)(id, SEL, void *, void *))objc_msgSend)(impl, sel, NULL, NULL);
        CHECK(result == -9874);
        [impl release];
    }
    if (failures == 0)
        printf("PASS\n");
    return failures ? 1 : 0;
}
