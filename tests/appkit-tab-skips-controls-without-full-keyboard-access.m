// CFLAGS: -framework Foundation -framework AppKit
//
// With full keyboard access off (AppleKeyboardUIMode unset or 0) the key view loop skips the button-like controls,
// so Tab and Shift-Tab stop only at text boxes and lists; with it on (2) they stop at every control. The controls
// keep acceptsFirstResponder YES, so a click or makeFirstResponder: still focuses them.
// Documented: https://support.apple.com/guide/mac-help/mchlc06d1059. Only the on case was measured (macOS 26.1);
// putting the off case in canBecomeKeyView and not in acceptsFirstResponder is Darling's choice.
//
// Prints PASS or FAIL lines, then ALL PASSED or FAILED n.
#import <AppKit/AppKit.h>
#include <stdarg.h>
#include <objc/runtime.h>
#include <stdio.h>

static int failures;
static void expect(BOOL ok, const char *format, ...) __attribute__((format(printf, 2, 3)));
static void expect(BOOL ok, const char *format, ...)
{
    va_list ap;
    va_start(ap, format);
    printf("%s ", ok ? "PASS" : "FAIL");
    vprintf(format, ap);
    printf("\n");
    va_end(ap);
    if (!ok)
        failures++;
}

static void set_mode(id value)
{
    CFPreferencesSetValue(CFSTR("AppleKeyboardUIMode"), (CFPropertyListRef) value, kCFPreferencesAnyApplication,
                          kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    CFPreferencesSynchronize(kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
}

// The views of the loop in order. Indexes 1 to 10 are the button-like controls that FKA off skips; the others stay.
enum { N = 14, FIRST_SKIPPED = 1, LAST_SKIPPED = 10 };
static NSView *loop[N];
static const char *const names[N] = {"field1", "button", "checkbox", "popup", "segmented", "slider", "stepper", "colorwell",
                                     "switch", "combobutton", "radio matrix", "text matrix", "field2", "table"};
static BOOL skipped(int i) { return i >= FIRST_SKIPPED && i <= LAST_SKIPPED; }

// The view itself, or the field editor that edits it, is the first responder.
static BOOL isFocusOn(id responder, id view)
{
    return responder == view || ([responder isKindOfClass: [NSText class]] && [(NSText *) responder delegate] == view);
}

static void describe(id responder)
{
    id delegate = [responder isKindOfClass: [NSText class]] ? [(NSText *) responder delegate] : nil;
    printf("  first responder is %s, delegate %s\n", responder ? class_getName([responder class]) : "nil",
           delegate ? class_getName([delegate class]) : "none");
}

static void check_walk(BOOL full)
{
    // Expected order of the valid key views starting after field1, up to the end of the loop
    int expected[N], count = 0;
    for (int i = 1; i < N; i++)
        if (full || !skipped(i))
            expected[count++] = i;

    NSView *view = loop[0];
    for (int i = 0; i < count; i++) {
        view = [view nextValidKeyView];
        expect(view == loop[expected[i]], "FKA %s: nextValidKeyView step %d is %s", full ? "on" : "off", i, names[expected[i]]);
    }
    view = [view nextValidKeyView];
    expect(view == loop[0], "FKA %s: nextValidKeyView wraps to field1", full ? "on" : "off");

    for (int i = count - 1; i >= 0; i--) {
        view = [view previousValidKeyView];
        expect(view == loop[expected[i]], "FKA %s: previousValidKeyView step %d is %s", full ? "on" : "off", i, names[expected[i]]);
    }
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        id saved = [(id) CFPreferencesCopyValue(CFSTR("AppleKeyboardUIMode"), kCFPreferencesAnyApplication,
                                                 kCFPreferencesCurrentUser, kCFPreferencesAnyHost) autorelease];

        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 400, 400)
                                                        styleMask: NSWindowStyleMaskTitled
                                                          backing: NSBackingStoreBuffered
                                                            defer: YES];
        NSView *content = [window contentView];
        NSTextField *field1 = [[NSTextField alloc] initWithFrame: NSMakeRect(10, 360, 100, 22)];
        NSButton *button = [[NSButton alloc] initWithFrame: NSMakeRect(10, 330, 100, 24)];
        [button setButtonType: NSMomentaryPushInButton];
        NSButton *checkbox = [[NSButton alloc] initWithFrame: NSMakeRect(10, 300, 100, 24)];
        [checkbox setButtonType: NSSwitchButton];
        NSPopUpButton *popup = [[NSPopUpButton alloc] initWithFrame: NSMakeRect(10, 270, 100, 24) pullsDown: NO];
        NSSegmentedControl *segmented = [[NSSegmentedControl alloc] initWithFrame: NSMakeRect(10, 240, 100, 24)];
        NSSlider *slider = [[NSSlider alloc] initWithFrame: NSMakeRect(10, 210, 100, 24)];
        NSStepper *stepper = [[NSStepper alloc] initWithFrame: NSMakeRect(10, 180, 20, 24)];
        NSTextField *field2 = [[NSTextField alloc] initWithFrame: NSMakeRect(10, 150, 100, 22)];
        NSScrollView *scroll = [[NSScrollView alloc] initWithFrame: NSMakeRect(10, 10, 200, 130)];
        NSTableView *table = [[NSTableView alloc] initWithFrame: NSMakeRect(0, 0, 200, 130)];
        [table addTableColumn: [[[NSTableColumn alloc] initWithIdentifier: @"c"] autorelease]];
        [scroll setDocumentView: table];

        NSColorWell *colorWell = [[NSColorWell alloc] initWithFrame: NSMakeRect(120, 330, 44, 24)];
        NSSwitch *toggle = [[NSSwitch alloc] initWithFrame: NSMakeRect(120, 300, 38, 22)];
        NSComboButton *combo = [[NSComboButton alloc] initWithFrame: NSMakeRect(120, 270, 80, 24)];
        NSMatrix *radios = [[NSMatrix alloc] initWithFrame: NSMakeRect(120, 210, 80, 40) mode: NSRadioModeMatrix
                                                  cellClass: [NSButtonCell class] numberOfRows: 2 numberOfColumns: 1];
        NSMatrix *texts = [[NSMatrix alloc] initWithFrame: NSMakeRect(120, 150, 80, 40) mode: NSListModeMatrix
                                                 cellClass: [NSTextFieldCell class] numberOfRows: 2 numberOfColumns: 1];

        loop[0] = field1; loop[1] = button; loop[2] = checkbox; loop[3] = popup; loop[4] = segmented;
        loop[5] = slider; loop[6] = stepper; loop[7] = colorWell; loop[8] = toggle; loop[9] = combo;
        loop[10] = radios; loop[11] = texts; loop[12] = field2; loop[13] = table;
        [window setAutorecalculatesKeyViewLoop: NO];
        for (int i = 0; i < N - 1; i++)
            [content addSubview: loop[i]];
        [content addSubview: scroll];
        for (int i = 0; i < N; i++)
            [loop[i] setNextKeyView: loop[(i + 1) % N]];

        set_mode(nil);
        expect(![NSApp isFullKeyboardAccessEnabled], "setup: full keyboard access is off");
        for (int i = 0; i < N; i++) {
            BOOL fieldLike = !skipped(i);
            expect([loop[i] canBecomeKeyView] == fieldLike, "FKA off: %s canBecomeKeyView is %s", names[i], fieldLike ? "YES" : "NO");
            expect([loop[i] acceptsFirstResponder], "FKA off: %s still acceptsFirstResponder", names[i]);
        }
        check_walk(NO);
        expect([window makeFirstResponder: button] && [window firstResponder] == button,
               "FKA off: makeFirstResponder: on the button succeeds");
        [window selectNextKeyView: nil];
        expect(isFocusOn([window firstResponder], texts), "FKA off: Tab from the button reaches the text matrix, not field1");
        if (!isFocusOn([window firstResponder], texts))
            describe([window firstResponder]);
        [window makeFirstResponder: stepper];
        [window selectPreviousKeyView: nil];
        expect(isFocusOn([window firstResponder], field1), "FKA off: Shift-Tab from the stepper reaches field1's editor");
        [window makeFirstResponder: table];
        [window selectNextKeyView: nil];
        expect(isFocusOn([window firstResponder], field1), "FKA off: Tab from the table wraps to field1's editor");
        expect([window makeFirstResponder: slider] && [window firstResponder] == slider,
               "FKA off: makeFirstResponder: on the slider succeeds");

        set_mode(@0);
        expect(![loop[1] canBecomeKeyView], "AppleKeyboardUIMode 0: the button is skipped");

        set_mode(@2);
        expect([NSApp isFullKeyboardAccessEnabled], "setup: full keyboard access is on");
        for (int i = 0; i < N; i++)
            expect([loop[i] canBecomeKeyView], "FKA on: %s canBecomeKeyView is YES", names[i]);
        check_walk(YES);
        [window makeFirstResponder: slider];
        [window selectNextKeyView: nil];
        expect([window firstResponder] == stepper, "FKA on: Tab from the slider stops at the stepper");

        // A chain that enters a cycle without the start view, every view of it skipped, ends the walk with nil.
        set_mode(nil);
        {
            NSView *x = [[NSView alloc] initWithFrame: NSZeroRect];
            NSButton *b = [[NSButton alloc] initWithFrame: NSZeroRect];
            NSButton *c = [[NSButton alloc] initWithFrame: NSZeroRect];
            [x setNextKeyView: b];
            [b setNextKeyView: c];
            [c setNextKeyView: b];
            expect([x nextValidKeyView] == nil, "FKA off: nextValidKeyView ends at nil in a skipped cycle");

            NSView *y = [[NSView alloc] initWithFrame: NSZeroRect];
            NSButton *d = [[NSButton alloc] initWithFrame: NSZeroRect];
            NSButton *e = [[NSButton alloc] initWithFrame: NSZeroRect];
            [d setNextKeyView: y];
            [e setNextKeyView: d];
            [d setNextKeyView: e];
            expect([y previousValidKeyView] == nil, "FKA off: previousValidKeyView ends at nil in a skipped cycle");
        }

        [window makeFirstResponder: nil];
        set_mode(saved);
    }
    if (failures)
        printf("FAILED %d\n", failures);
    else
        puts("ALL PASSED");
    return failures ? 1 : 0;
}
