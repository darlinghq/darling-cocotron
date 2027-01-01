// Copyright (C) 2026 Lubos Dolezel
//
// NSSavePanel.message is the text shown in the panel:
//  - a nil or empty message takes no room;
//  - a message is a centred label across the top of the panel, above the other controls, in the small system font,
//    16 points below the top and 18 from each side (the placement measured on macOS 10.14.4);
//  - a long message is wrapped to the panel's width and line breaks are kept;
//  - it can be set, changed and removed while the panel is shown.
// Needs a display.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(...) do { if (!(__VA_ARGS__)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #__VA_ARGS__); failures++; } } while (0)

static void spin(NSTimeInterval seconds) {
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: seconds]];
}

static void collect(NSView *view, Class cls, NSMutableArray *out) {
    if ([view isKindOfClass: cls])
        [out addObject: view];
    NSUInteger i;
    for (i = 0; i < [[view subviews] count]; i++)
        collect([[view subviews] objectAtIndex: i], cls, out);
}

static NSArray *viewsOf(NSWindow *window, Class cls) {
    NSMutableArray *out = [NSMutableArray array];
    collect([window contentView], cls, out);
    return out;
}

static NSRect inContent(NSView *view) {
    return [view convertRect: [view bounds] toView: [[view window] contentView]];
}

static NSTextField *labelWithText(NSWindow *window, NSString *text) {
    for (NSTextField *field in viewsOf(window, [NSTextField class]))
        if ([[field stringValue] isEqual: text] && ![field isHidden])
            return field;
    return nil;
}

// The frames of everything in the panel that has to stay clear of the message.
static NSMutableArray *controlFrames(NSWindow *window, NSTextField *message) {
    NSMutableArray *frames = [NSMutableArray array];
    NSArray *subviews = [[window contentView] subviews];
    NSUInteger i;
    for (i = 0; i < [subviews count]; i++) {
        NSView *view = [subviews objectAtIndex: i];
        if (view != message && ![view isHidden])
            [frames addObject: [NSValue valueWithRect: [view frame]]];
    }
    return frames;
}

static void checkShown(NSSavePanel *panel, NSString *text, int multiline) {
    NSTextField *label = labelWithText(panel, text);
    CHECK(label != nil);
    if (label == nil)
        return;
    NSRect bounds = [[panel contentView] bounds];
    NSRect frame = inContent(label);
    CHECK(fabs(NSMaxY(frame) - (NSHeight(bounds) - 16)) < 1.5);
    CHECK(fabs(NSMinX(frame) - 18) < 1.5);
    CHECK(fabs(NSMaxX(frame) - (NSWidth(bounds) - 18)) < 1.5);
    CHECK([label alignment] == NSCenterTextAlignment);
    CHECK([[label font] pointSize] == [NSFont smallSystemFontSize]);
    CHECK(![label isEditable] && ![label isSelectable] && ![label drawsBackground]);
    if (multiline)
        CHECK(NSHeight(frame) > 22);
    else
        CHECK(NSHeight(frame) > 10 && NSHeight(frame) < 22);
    // Nothing else reaches up into the message.
    for (NSValue *value in controlFrames(panel, label)) {
        NSRect other = [value rectValue];
        CHECK(NSMaxY(other) <= NSMinY(frame) + 0.5);
        CHECK(NSMinY(other) >= -0.5);
    }
}

static void run(NSSavePanel *panel) {
    NSString *shortText = @"Choose where to keep the marker.";
    NSString *longText = @"This message is long enough that it cannot fit on one line of a file panel, so the panel "
                         @"has to wrap it onto a second line or even a third one, whatever the width of the panel "
                         @"is, and everything below it has to move down to make room for all of its lines.";
    NSString *lines = @"First line\nSecond line\nThird line";

    __block int ended = 0;
    [panel setDirectoryURL: [NSURL fileURLWithPath: @"/usr"]];
    [panel beginWithCompletionHandler: ^(NSModalResponse response) { ended++; }];
    spin(1);

    NSArray *before = controlFrames(panel, nil);
    NSSize size = [panel frame].size;

    [panel setMessage: @""];
    spin(0.2);
    CHECK([before isEqual: controlFrames(panel, nil)]);

    [panel setMessage: shortText];
    spin(0.5);
    checkShown(panel, shortText, 0);
    CHECK(NSEqualSizes(size, [panel frame].size));

    [panel setMessage: longText];
    spin(0.5);
    checkShown(panel, longText, 1);
    CHECK(labelWithText(panel, shortText) == nil);
    CHECK(NSEqualSizes(size, [panel frame].size));

    // A wider panel gives the text a wider label.
    NSRect wider = [panel frame];
    wider.size.width += 120;
    [panel setFrame: wider display: YES];
    spin(0.5);
    checkShown(panel, longText, 1);
    wider.size.width -= 120;
    [panel setFrame: wider display: YES];
    spin(0.5);
    checkShown(panel, longText, 1);

    [panel setMessage: lines];
    spin(0.5);
    checkShown(panel, lines, 1);

    [panel setMessage: nil];
    spin(0.5);
    CHECK(labelWithText(panel, lines) == nil);
    CHECK([before isEqual: controlFrames(panel, nil)]);

    [panel setMessage: shortText];
    spin(0.3);
    [panel setMessage: @""];
    spin(0.3);
    CHECK([before isEqual: controlFrames(panel, nil)]);

    [panel cancel: nil];
    spin(0.5);
    CHECK(ended == 1);

    // Set before the panel is shown.
    [panel setMessage: shortText];
    [panel beginWithCompletionHandler: ^(NSModalResponse response) { ended++; }];
    spin(1);
    checkShown(panel, shortText, 0);
    [panel cancel: nil];
    spin(0.5);
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        run([NSSavePanel savePanel]);
        fprintf(stderr, "save panel done, %d failures\n", failures);
        run([NSOpenPanel openPanel]);
        fprintf(stderr, "%s (%d failures)\n", failures ? "FAILED" : "PASSED", failures);
    }
    return failures != 0;
}
