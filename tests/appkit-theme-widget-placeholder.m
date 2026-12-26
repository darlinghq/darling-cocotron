// CFLAGS: -fno-objc-arc -framework AppKit
// Copyright (C) 2026 Darling developers
//
// _NSThemeWidget is a private AppKit class weak-linked by Electron/Chromium.
// Observed via black-box runtime probe (07r / in6-probe2-20261226 / p-themewidget) on macOS 26.1 arm64:
// its superclass chain is _NSThemeWidget -> NSButton -> NSControl -> NSView -> NSResponder -> NSObject.
// Subclassing it below forces a direct link against _OBJC_CLASS_$__NSThemeWidget so the test fails
// when AppKit does not export it.
// Not covered: private macOS methods of _NSThemeWidget, which Darling does not implement.
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#include <stdio.h>

@interface _NSThemeWidget : NSButton
@end

@interface TestThemeWidget : _NSThemeWidget
@end

@implementation TestThemeWidget
@end

static int checks, failures;
#define CHECK(c) do { checks++; if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        Class cls = NSClassFromString(@"_NSThemeWidget");
        CHECK(cls != Nil);
        CHECK(class_getSuperclass(cls) == [NSButton class]);
        CHECK([cls isSubclassOfClass:[NSControl class]]);
        CHECK([cls isSubclassOfClass:[NSView class]]);
        CHECK(class_getSuperclass([TestThemeWidget class]) == cls);

        TestThemeWidget *widget = [[TestThemeWidget alloc] initWithFrame:NSMakeRect(0, 0, 14, 14)];
        CHECK(widget != nil);
        CHECK([widget isKindOfClass:[NSButton class]]);
        CHECK(NSEqualRects([widget frame], NSMakeRect(0, 0, 14, 14)));
        [widget release];

        NSButton *closeBtn = [NSWindow standardWindowButton:NSWindowCloseButton
                                               forStyleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable];
        CHECK(closeBtn != nil);
        CHECK(![closeBtn isKindOfClass:cls]);

        printf("theme widget checks=%d failures=%d\n", checks, failures);
        if (failures == 0)
            printf("PASS\n");
    }
    return failures != 0;
}
