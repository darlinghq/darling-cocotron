// Copyright (C) 2026 Lubos Dolezel
//
// NSBox gives its content view the area inside margins, border and title, when the content view is set and when the
// box changes size, also if the box does not autoresize its subviews. Frames observed on macOS 10.14.4.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expectFrame(int line, NSView *view, CGFloat x, CGFloat y, CGFloat w, CGFloat h)
{
    NSRect f = [view frame];
    if (!NSEqualRects(f, NSMakeRect(x, y, w, h))) {
        printf("FAIL line %d: %g,%g %gx%g\n", line, f.origin.x, f.origin.y, f.size.width, f.size.height);
        failures++;
    }
}
#define EXPECT_FRAME(view, x, y, w, h) expectFrame(__LINE__, view, x, y, w, h)
#define EXPECT(cond) do { if (!(cond)) { printf("FAIL line %d\n", __LINE__); failures++; } } while (0)

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        // bottom and top inset for every title position, with a border and without one, for margins of 0 and 20
        static const struct {
            NSTitlePosition position;
            CGFloat bottom[4], top[4]; // no border 0, no border 20, border 0, border 20
        } titles[] = {
            {NSNoTitle, {0, 20, 3, 23}, {0, 20, 3, 23}},
            {NSAboveTop, {0, 20, 3, 23}, {15, 35, 18, 38}},
            {NSAtTop, {0, 20, 3, 23}, {15, 15, 15, 15}},
            {NSBelowTop, {0, 20, 3, 23}, {16, 16, 19, 19}},
            {NSAboveBottom, {16, 16, 19, 19}, {0, 20, 3, 23}},
            {NSAtBottom, {15, 15, 15, 15}, {0, 20, 3, 23}},
            {NSBelowBottom, {15, 35, 18, 38}, {0, 20, 3, 23}},
        };

        for (int i = 0; i < 7; i++) {
            for (int variant = 0; variant < 4; variant++) {
                BOOL bordered = variant >= 2;
                CGFloat margin = variant % 2 ? 20 : 0, side = bordered ? 3 : 0;
                NSBox *box = [[[NSBox alloc] initWithFrame: NSMakeRect(0, 0, 400, 300)] autorelease];
                [box setBorderType: bordered ? NSGrooveBorder : NSNoBorder];
                [box setTitlePosition: titles[i].position];
                [box setContentViewMargins: NSMakeSize(0, margin)];
                NSView *view = [[[NSView alloc] initWithFrame: NSMakeRect(1, 2, 3, 4)] autorelease];
                [box setContentView: view];
                EXPECT_FRAME(view, side, titles[i].bottom[variant], 400 - 2 * side,
                             300 - titles[i].bottom[variant] - titles[i].top[variant]);
            }
        }

        NSBox *box = [[[NSBox alloc] initWithFrame: NSMakeRect(0, 0, 400, 300)] autorelease];
        [box setBoxType: NSBoxCustom];
        NSView *view = [[[NSView alloc] initWithFrame: NSZeroRect] autorelease];
        [box setContentView: view];
        EXPECT_FRAME(view, 6, 6, 388, 288);
        [box setContentViewMargins: NSMakeSize(10, 20)];
        EXPECT_FRAME(view, 11, 21, 378, 258);

        [box setBoxType: NSBoxPrimary];
        [box setTitlePosition: NSNoTitle];
        [box setContentViewMargins: NSZeroSize];
        [box setAutoresizesSubviews: NO];
        [box setFrameSize: NSMakeSize(500, 350)];
        [box layout];
        EXPECT_FRAME(view, 3, 3, 494, 344);
        [box setContentView: nil];
        view = [[[NSView alloc] initWithFrame: NSZeroRect] autorelease];
        [box setContentView: view];
        EXPECT_FRAME(view, 3, 3, 494, 344);

        // laid out in a window, without autoresizing
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 800, 600)
            styleMask: NSWindowStyleMaskTitled backing: NSBackingStoreBuffered defer: NO];
        box = [[[NSBox alloc] initWithFrame: NSMakeRect(0, 0, 400, 300)] autorelease];
        [box setTitlePosition: NSNoTitle];
        [box setContentViewMargins: NSZeroSize];
        view = [[[NSView alloc] initWithFrame: NSZeroRect] autorelease];
        [box setContentView: view];
        [view setFrame: NSMakeRect(0, 0, 38, 29)];
        [box setAutoresizesSubviews: NO];
        [box setTranslatesAutoresizingMaskIntoConstraints: NO];
        [[window contentView] addSubview: box];
        NSDictionary *views = NSDictionaryOfVariableBindings(box);
        for (NSString *format in @[@"H:|-20-[box]-20-|", @"V:|-20-[box]-20-|"])
            [[window contentView] addConstraints: [NSLayoutConstraint constraintsWithVisualFormat: format options: 0
                                                                                        metrics: nil views: views]];
        [window layoutIfNeeded];
        EXPECT_FRAME(view, 3, 3, NSWidth([box frame]) - 6, NSHeight([box frame]) - 6);
        EXPECT(NSWidth([box frame]) >= 760);
        [window setContentSize: NSMakeSize(900, 700)];
        [window layoutIfNeeded];
        EXPECT_FRAME(view, 3, 3, NSWidth([box frame]) - 6, NSHeight([box frame]) - 6);
        EXPECT(NSWidth([box frame]) >= 860);
    }
    printf(failures ? "FAILED\n" : "PASS\n");
    return failures != 0;
}
