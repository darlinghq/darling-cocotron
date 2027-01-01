/*
 This file is part of Darling.

 Copyright (C) 2026 Darling developers

 Darling is free software: you can redistribute it and/or modify
 it under the terms of the GNU General Public License as published by
 the Free Software Foundation, either version 3 of the License, or
 (at your option) any later version.

 Darling is distributed in the hope that it will be useful,
 but WITHOUT ANY WARRANTY; without even the implied warranty of
 MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 GNU General Public License for more details.

 You should have received a copy of the GNU General Public License
 along with Darling.  If not, see <http://www.gnu.org/licenses/>.
*/

// Standalone guest test for CGSSetWindowBackgroundBlurRadiusWithOpacityHint SPI.
// CFLAGS: -DDARLING=1 -fno-objc-arc -framework Foundation -framework AppKit -framework CoreGraphics
// Needs a window server for the NSWindow case.
#import <AppKit/AppKit.h>
#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>
#include <dlfcn.h>
#include <stdio.h>
#ifdef DARLING
#include <stdint.h>
#include <string.h>

typedef uint32_t TestCGSConnectionID;
typedef uint32_t TestCGSWindowID;
typedef TestCGSConnectionID (*TestCGSMainConnectionIDFn)(void);
typedef CGError (*TestCGSBlurOpacityHintFn)(TestCGSConnectionID, TestCGSWindowID, int, double);
#endif

static int failures;

static void report(const char *name, BOOL ok)
{
    printf("%s: %s\n", ok ? "PASS" : "FAIL", name);
    if (!ok)
        failures++;
}

int main(void)
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];

    void *mainConnSym = dlsym(RTLD_DEFAULT, "CGSMainConnectionID");
    void *blurSym = dlsym(RTLD_DEFAULT, "CGSSetWindowBackgroundBlurRadiusWithOpacityHint");
    report("CGSMainConnectionID resolves", mainConnSym != NULL);
    report("CGSSetWindowBackgroundBlurRadiusWithOpacityHint resolves", blurSym != NULL);

#ifdef DARLING
    // Unmeasured on real macOS: CoreGraphics residency, opacityHint parameter
    // type/acceptance, and exact error code for unknown windows.
    if (mainConnSym != NULL && blurSym != NULL) {
        TestCGSMainConnectionIDFn mainConnFn = (TestCGSMainConnectionIDFn) mainConnSym;
        TestCGSBlurOpacityHintFn blurFn = (TestCGSBlurOpacityHintFn) blurSym;

        Dl_info info;
        BOOL inCG = dladdr(blurSym, &info) != 0 &&
                    info.dli_fname != NULL && strstr(info.dli_fname, "CoreGraphics") != NULL;
        report("symbol lives in CoreGraphics", inCG);

        TestCGSConnectionID cid = mainConnFn();
        CGError badErr = blurFn(cid, UINT32_MAX, 20, 0.5);
        report("unknown window returns kCGErrorIllegalArgument without aborting",
               badErr == kCGErrorIllegalArgument);
        report("zero connection with unknown window returns kCGErrorIllegalArgument",
               blurFn(0, UINT32_MAX, 20, 0.5) == kCGErrorIllegalArgument);

        [NSApplication sharedApplication];
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 240, 160)
                                                       styleMask: NSWindowStyleMaskTitled
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        [window setReleasedWhenClosed: NO];
        [window orderFront: nil];
        TestCGSWindowID wid = (TestCGSWindowID) [window windowNumber];
        report("window has positive windowNumber", [window windowNumber] > 0);
        report("valid window radius=20 opacityHint=0.5 succeeds",
               blurFn(cid, wid, 20, 0.5) == kCGErrorSuccess);
        report("valid window radius=0 opacityHint=0.0 succeeds",
               blurFn(cid, wid, 0, 0.0) == kCGErrorSuccess);
        report("valid window radius=80 opacityHint=1.0 succeeds",
               blurFn(cid, wid, 80, 1.0) == kCGErrorSuccess);
        [window close];
        [window release];
    }
#endif

    [pool release];
    return failures != 0;
}
