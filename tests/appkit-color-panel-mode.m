// Link with AppKit and Foundation. Run with no arguments.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int g_failures = 0;

static void check(BOOL cond, const char *msg) {
    if (!cond) {
        fprintf(stderr, "FAIL: %s\n", msg);
        g_failures++;
    } else {
        printf("PASS: %s\n", msg);
    }
}

@interface ModeActionSpy : NSObject {
    int _count;
}
- (int) count;
- (void) onColorAction: (id) sender;
@end

@implementation ModeActionSpy
- (int) count { return _count; }
- (void) onColorAction: (id) sender { _count++; }
@end

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];

    // 1. +setPickerMode: before sharedColorPanel creation sets initial mode & active picker
    check(![NSColorPanel sharedColorPanelExists], "sharedColorPanel does not exist initially");
    [NSColorPanel setPickerMode: NSColorPanelModeCMYK];

    NSColorPanel *panel = [NSColorPanel sharedColorPanel];
    check(panel != nil && [NSColorPanel sharedColorPanelExists], "sharedColorPanel created");
    check([panel mode] == NSColorPanelModeCMYK, "initial mode matches +setPickerMode: (CMYK)");

    NSMatrix *matrix = [panel valueForKey: @"colorPickersMatrix"];
    NSView *slidersView = [panel valueForKey: @"currentColorPickerView"];
    check([matrix selectedTag] == 1, "initial picker matrix selects sliders picker (tag 1) for CMYK");
    check(slidersView != nil, "initial picker view is installed");

    // +setPickerMode: after creation is a no-op
    [NSColorPanel setPickerMode: NSColorPanelModeWheel];
    check([panel mode] == NSColorPanelModeCMYK, "+setPickerMode: after creation does not change mode");

    // 2. -setMode: switches pickers and views without firing target/action
    ModeActionSpy *spy = [[ModeActionSpy alloc] init];
    [panel setTarget: spy];
    [panel setAction: @selector(onColorAction:)];

    [panel setMode: NSColorPanelModeColorList];
    NSView *listView = [panel valueForKey: @"currentColorPickerView"];
    check([panel mode] == NSColorPanelModeColorList, "setMode: switches to ColorList");
    check([matrix selectedTag] == 2, "setMode:ColorList selects color list picker (tag 2)");
    check(listView != nil && listView != slidersView, "setMode:ColorList swaps picker view");

    [panel setMode: NSColorPanelModeWheel];
    NSView *wheelView = [panel valueForKey: @"currentColorPickerView"];
    check([panel mode] == NSColorPanelModeWheel, "setMode: switches to Wheel");
    check([matrix selectedTag] == 0, "setMode:Wheel selects wheel picker (tag 0)");
    check(wheelView != nil && wheelView != listView, "setMode:Wheel swaps picker view");

    [panel setMode: NSColorPanelModeGray];
    check([panel mode] == NSColorPanelModeGray, "setMode: switches to Gray");
    check([matrix selectedTag] == 1, "setMode:Gray selects sliders picker (tag 1)");
    check([spy count] == 0, "setMode: does not spuriously fire color action");

    // 3. Unsupported modes leave mode and active picker unchanged
    [panel setMode: NSColorPanelModeCrayon];
    check([panel mode] == NSColorPanelModeGray && [matrix selectedTag] == 1,
          "setMode: with unsupported Crayon mode keeps mode and picker unchanged");
    [panel setMode: NSColorPanelModeNone];
    check([panel mode] == NSColorPanelModeGray && [matrix selectedTag] == 1,
          "setMode: with NSColorPanelModeNone keeps mode and picker unchanged");

    // 4. User clicking picker tab (swapInNewView:) updates [panel mode]
    [matrix selectCellAtRow: 0 column: 0];
    [panel performSelector: @selector(swapInNewView:) withObject: matrix];
    check([panel mode] == NSColorPanelModeWheel, "swapInNewView: to Wheel tab updates mode to Wheel");

    [matrix selectCellAtRow: 0 column: 2];
    [panel performSelector: @selector(swapInNewView:) withObject: matrix];
    check([panel mode] == NSColorPanelModeColorList, "swapInNewView: to ColorList tab updates mode to ColorList");

    [panel setTarget: nil];
    [panel setAction: NULL];
    [spy release];

    [pool drain];
    if (g_failures == 0) {
        puts("ALL PASSED");
        return 0;
    }
    fprintf(stderr, "TOTAL FAILURES: %d\n", g_failures);
    return 1;
}
