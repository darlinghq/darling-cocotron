// Copyright (C) 2026 Lubos Dolezel
//
// The pre-10.12 NSWindow style mask names stay available (the SDKs of macOS 10.14 and earlier declare them), with the
// values the newer NSWindowStyleMask names have.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(cond, label) do { if (!(cond)) { printf("FAIL %s (line %d)\n", label, __LINE__); failures++; } } while (0)

int main(void) {
    CHECK(NSBorderlessWindowMask == NSWindowStyleMaskBorderless, "borderless");
    CHECK(NSTitledWindowMask == NSWindowStyleMaskTitled, "titled");
    CHECK(NSClosableWindowMask == NSWindowStyleMaskClosable, "closable");
    CHECK(NSMiniaturizableWindowMask == NSWindowStyleMaskMiniaturizable, "miniaturizable");
    CHECK(NSResizableWindowMask == NSWindowStyleMaskResizable, "resizable");
    CHECK(NSTexturedBackgroundWindowMask == NSWindowStyleMaskTexturedBackground, "textured");
    CHECK(NSUnifiedTitleAndToolbarWindowMask == NSWindowStyleMaskUnifiedTitleAndToolbar, "unified");
    CHECK(NSUnifiedTitleAndToolbarWindowMask == (1 << 12), "unified value");
    CHECK(NSFullScreenWindowMask == NSWindowStyleMaskFullScreen, "full screen");
    CHECK(NSFullSizeContentViewWindowMask == NSWindowStyleMaskFullSizeContentView, "full size content view");
    CHECK(NSUtilityWindowMask == NSWindowStyleMaskUtilityWindow, "utility");
    CHECK(NSDocModalWindowMask == NSWindowStyleMaskDocModalWindow, "doc modal");
    CHECK(NSNonactivatingPanelMask == NSWindowStyleMaskNonactivatingPanel, "non-activating");
    CHECK(NSHUDWindowMask == NSWindowStyleMaskHUDWindow, "HUD");
    printf(failures ? "FAIL (%d)\n" : "PASS\n", failures);
    return failures != 0;
}
