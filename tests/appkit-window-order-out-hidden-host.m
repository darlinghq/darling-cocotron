// SPDX-License-Identifier: GPL-3.0-only
// Ancillary test tooling, GPL-3.0; the patched cocotron sources keep their own licence.
/* A window that deactivation or -[NSApp hide:] took off screen comes back on activation and counts as open until
 * then. One the application took off screen in the meantime (ordered out, set invisible, or a sheet that ended)
 * stays hidden and no longer counts: Apple documents -orderOut: as removing the window from the screen list.
 * The .sh extracts the real code from AppKit/NSWindow.m. */
#include <stddef.h>
#include <stdio.h>

// declared here: not every host runtime package ships objc/runtime.h
id class_createInstance(Class cls, size_t extraBytes);
typedef signed char BOOL;
#define YES ((BOOL) 1)
#define NO ((BOOL) 0)

typedef struct { struct { double y; } origin; struct { double height; } size; } NSRect;
typedef enum { NSWindowOut } NSWindowOrderingMode;
#define NS_EXTRA(cls, obj) (obj)
#define nil ((id) 0)
#define NSWindow Mock
#define NSPopover Mock
#define NSViewController Mock
#define NSThemeFrame Mock
#define NSSheetContext Mock
#define NSMaxY(r) ((r).origin.y + (r).size.height)
#define NSNoBorder 0
#define NSWindowDidEndSheetNotification nil
typedef int NSWindowBorderType;
@class NSArray;

__attribute__((objc_root_class))
@interface Mock {
@public
    Class isa;
    BOOL _isVisible, _isClosed, _hiddenForDeactivate, _hidesOnDeactivate, _mapped;
    Mock *_parentWindow, *_sheetContext;
    NSRect _frame;
}
@end

@interface NSPanel : Mock
@end
@implementation NSPanel
@end

@implementation Mock
+ (Class) class { return self; }
+ (void) _updateMainWindowMenuStrips {}
- (BOOL) isKindOfClass: (Class) cls { return NO; }
- (BOOL) isVisible { return _isVisible; }
- (BOOL) isMiniaturized { return NO; }
- (BOOL) hidesOnDeactivate { return _hidesOnDeactivate; }
- (BOOL) isKeyWindow { return NO; }
- (id) platformWindow { return self; }
- (id) _platformWindow { return self; }
- (void) hideWindow { _mapped = NO; }
- (void) showWindowForAppActivation: (NSRect) frame { _mapped = YES; }
- (void) hideWindowForAppDeactivation: (NSRect) frame { _mapped = NO; }
- (id) retain { return self; }
- (id) autorelease { return self; }
- (void) _detachChildWindow: (id) child {}
- (void) _willOrderOnScreen: (BOOL) flag {}
- (id) _willChangeViewAppearanceForVisible: (BOOL) flag { return nil; }
- (void) _dismissToolTipOfWindow {}
- (void) _windowWasOrderedOut: (id) window {}
+ (void) _windowWasOrderedOut: (id) window {} // the popovers shown from it
- (void) removeWindowsItem: (id) window {}
- (void) _passKeyToFrontmostWindow {}
- (void) _updateOcclusionState {}
+ (void) _didPerformAppearanceTransitions: (id) transitions {}
- (void) showWindowWithoutActivation { _mapped = YES; }
- (Mock *) sheet { return self; }
- (NSRect) frame { return _frame; }
- (void) sheetOrderOutToFrame: (NSRect) frame { _mapped = NO; }
- (id) _backgroundView { return self; }
- (void) setWindowBorderType: (NSWindowBorderType) type {}
- (void) release {}
- (void) postNotificationName: (id) name {}

#include METHODS_INC

- (void) orderOutBranch {
    BOOL wasVisible = _isVisible;
    id appearance = nil;
    id NSApp = self;
    switch (NSWindowOut) {
#include ORDER_OUT_INC
    }
    (void) appearance;
}
@end

static int failures;
// open: what -_isHiddenForDeactivation answers before activation, which -_checkForTerminate counts
static void check(const char *name, Mock *w, int open, int mapped) {
    int gotOpen = [w _isHiddenForDeactivation];
    [w _showForActivation];
    int ok = gotOpen == open && w->_mapped == mapped;
    printf("%s %s: open=%d mapped=%d, want %d %d\n", ok ? "PASS" : "FAIL", name, gotOpen, w->_mapped, open, mapped);
    failures += !ok;
}

static void reset(Mock *w) {
    w->_isVisible = w->_mapped = w->_hidesOnDeactivate = YES;
    w->_hiddenForDeactivate = NO;
}

int main(void) {
    Mock *w = (Mock *) class_createInstance([Mock class], 0);
    Mock *parent = (Mock *) class_createInstance([Mock class], 0);

    reset(w);
    [w _hideForDeactivation];
    check("deactivate, activate", w, 1, 1);

    reset(w);
    [w _hideForDeactivation];
    [w orderOutBranch];
    check("deactivate, order out, activate", w, 0, 0);

    reset(w);
    [w _forcedHideForDeactivation];
    [w orderOutBranch];
    check("hide, order out, unhide", w, 0, 0);

    reset(w);
    [w _hideForDeactivation];
    [w setIsVisible: NO];
    check("deactivate, setIsVisible: NO, activate", w, 0, 0);

    reset(w);
    parent->_sheetContext = w;
    [w _forcedHideForDeactivation];
    [parent _detachSheetContextAnimateAndOrderOut];
    check("hide, end sheet, unhide", w, 0, 0);

    return failures != 0;
}
