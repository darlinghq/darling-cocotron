// CFLAGS: -framework Foundation -framework AppKit
//
// -[NSView setAppearance:]: the view and the views that inherit from it get -viewDidChangeEffectiveAppearance and are
// marked for display. A view with an appearance of its own, and everything below it, is left alone (documented for the
// callback).
// GUESS, not measured on macOS: the callback also when the effective appearance stays equal. The counts (one per view,
// before the setter returns) are Darling's; logging the callbacks of the same steps on macOS would settle both.
// Needs a window server.
#import <AppKit/AppKit.h>

static int failures;
#define CHECK(cond) do { if (!(cond)) { failures++; printf("FAIL %d: %s\n", __LINE__, #cond); } } while (0)

@interface Watcher : NSView {
  @public
    int told;
    BOOL leaves;
}
@end

@implementation Watcher
- (void) viewDidChangeEffectiveAppearance {
    told++;
    if (leaves)
        [self removeFromSuperview];
}
- (void) drawRect: (NSRect) rect {
    [[NSColor colorWithName: nil dynamicProvider: ^NSColor *(NSAppearance *appearance) {
        return [[appearance name] isEqualToString: NSAppearanceNameDarkAqua] ? [NSColor blackColor]
                                                                             : [NSColor whiteColor];
    }] setFill];
    NSRectFill(rect);
}
@end

enum { content, child, own, belowOwn, count };
static Watcher *views[count];

static Watcher *watcher(NSView *superview) {
    Watcher *view = [[[Watcher alloc] initWithFrame: NSMakeRect(0, 0, 40, 40)] autorelease];
    [superview addSubview: view];
    return view;
}

static void reset(void) {
    for (int i = 0; i < count; i++) {
        views[i]->told = 0;
        [views[i] setNeedsDisplay: NO];
    }
}

// Which views were told and marked, as a string of one digit per view in the order of the enum.
static void expect(int line, const char *told) {
    for (int i = 0; i < count; i++) {
        int want = told[i] - '0';
        if (views[i]->told != want || [views[i] needsDisplay] != (want != 0)) {
            failures++;
            printf("FAIL %d: view %d told %d needsDisplay %d, want %d\n", line, i, views[i]->told,
                   [views[i] needsDisplay], want);
        }
    }
    reset();
}
#define EXPECT(told) expect(__LINE__, told)

static CGFloat brightness(NSView *view) {
    NSBitmapImageRep *rep = [view bitmapImageRepForCachingDisplayInRect: [view bounds]];
    [view cacheDisplayInRect: [view bounds] toBitmapImageRep: rep];
    return [[[rep colorAtX: 5 y: 5] colorUsingColorSpace: [NSColorSpace sRGBColorSpace]] redComponent];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSAppearance *aqua = [NSAppearance appearanceNamed: NSAppearanceNameAqua];
        NSAppearance *dark = [NSAppearance appearanceNamed: NSAppearanceNameDarkAqua];
        [NSApp setAppearance: aqua];

        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 100, 100)
                                                       styleMask: NSWindowStyleMaskTitled
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        views[content] = watcher(nil);
        [window setContentView: views[content]];
        views[child] = watcher(views[content]);
        views[own] = watcher(views[content]);
        [views[own] setAppearance: aqua];
        views[belowOwn] = watcher(views[own]); // a grandchild below a view with its own appearance
        reset();

        [views[content] setAppearance: dark];
        EXPECT("1100");
        CHECK(brightness(views[child]) < 0.2);
        CHECK(brightness(views[belowOwn]) > 0.8);
        reset();
        [views[content] setAppearance: dark];
        EXPECT("0000");
        [views[content] setAppearance: nil];
        EXPECT("1100");
        CHECK(brightness(views[child]) > 0.8);
        reset();

        // Outside a window.
        [views[content] retain];
        [window setContentView: nil];
        reset();
        [views[content] setAppearance: dark];
        EXPECT("1100");

        // Views that leave their superview in the callback, among the view's subviews and further down.
        for (NSView *superview in @[ views[content], views[child] ]) {
            Watcher *leaver = watcher(superview), *next = watcher(superview);
            leaver->leaves = YES;
            [views[content] setAppearance: [views[content] appearance] == dark ? aqua : dark];
            CHECK([leaver superview] == nil && next->told == 1);
        }

        [views[content] release];
        [window release];
        [NSApp setAppearance: nil];
    }
    printf(failures ? "FAILED %d\n" : "OK\n", failures);
    return failures != 0;
}
