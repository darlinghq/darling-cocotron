// Copyright (C) 2026 Lubos Dolezel
//
// The layout sees a new size of a control's cell, also when it is the cell that was given its title, font or value and not
// the control, and that of a stack view that got another setting. Passes on macOS 27.3. No ARC.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(name, ok) do { BOOL good_ = (ok); printf("%s %s: %s\n", good_ ? "ok  " : "FAIL", name, #ok); failures += !good_; } while (0)

static CGFloat fittingWidth(NSView *view) { return [view fittingSize].width; }

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];
    NSView *host = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 600, 300)] autorelease];
    NSButton *button = [[[NSButton alloc] initWithFrame: NSZeroRect] autorelease];
    [button setBezelStyle: NSRoundedBezelStyle];
    [button setTitle: @"a"];
    NSTextField *label = [[[NSTextField alloc] initWithFrame: NSZeroRect] autorelease];
    [label setEditable: NO];
    [label setBezeled: NO];
    [label setStringValue: @"a"];
    NSArray *controls = [NSArray arrayWithObjects: button, label, nil];
    for (NSUInteger i = 0; i < 2; i++) {
        NSControl *control = [controls objectAtIndex: i];
        [host addSubview: control];
        [control setTranslatesAutoresizingMaskIntoConstraints: NO];
        [[[control leadingAnchor] constraintEqualToAnchor: [host leadingAnchor]] setActive: YES];
        [[[control topAnchor] constraintEqualToAnchor: [host topAnchor] constant: 40 * i] setActive: YES];
        CGFloat before = fittingWidth(control);
        [host layoutSubtreeIfNeeded];
        CGFloat laidOut = [control frame].size.width;
        if (i == 0)
            [(NSButtonCell *) [button cell] setTitle: @"a much longer title"];
        else
            [[label cell] setStringValue: @"a much longer value"];
        CGFloat longer = fittingWidth(control);
        CHECK(i ? "label, value" : "button, title", longer > before + 40);
        [[control cell] setFont: [NSFont systemFontOfSize: 30]];
        CHECK(i ? "label, font" : "button, font", fittingWidth(control) > longer + 40);
        [control invalidateIntrinsicContentSize];
        [host layoutSubtreeIfNeeded];
        CHECK(i ? "label, laid out" : "button, laid out", [control frame].size.width > laidOut + 80);
    }

    NSStackView *stack = [[[NSStackView alloc] initWithFrame: NSMakeRect(0, 100, 300, 50)] autorelease];
    [stack setOrientation: NSUserInterfaceLayoutOrientationHorizontal];
    [host addSubview: stack];
    for (int i = 0; i < 3; i++) {
        NSButton *view = [[[NSButton alloc] initWithFrame: NSZeroRect] autorelease];
        [view setTitle: @"b"];
        [stack addView: view inGravity: NSStackViewGravityLeading];
    }
    [stack setSpacing: 8];
    CGFloat narrow = fittingWidth(stack);
    [stack setSpacing: 20];
    CHECK("stack view, spacing", fittingWidth(stack) == narrow + 24);
    [stack setEdgeInsets: NSEdgeInsetsMake(0, 5, 0, 6)];
    CHECK("stack view, insets", fittingWidth(stack) == narrow + 35);
    [stack removeView: [[stack views] lastObject]];
    CHECK("stack view, a view less", fittingWidth(stack) < narrow + 35 - 20);
    printf(failures ? "FAIL\n" : "PASS\n");
    [pool release];
    return failures != 0;
}
