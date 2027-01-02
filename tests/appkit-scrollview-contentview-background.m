// Copyright (C) 2027 Cristian Magherusan-Stanciu
//
// Replacing an NSScrollView's contentView preserves the new clip view's
// backgroundColor and drawsBackground and reflects them on the scroll view,
// invalidating display when either changes. Verified against macOS 26.1 (25B78).
// CFLAGS: -framework Foundation -framework AppKit -framework CoreGraphics -framework CoreFoundation
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures = 0;

#define CHECK(cond, msg) do { \
    if (!(cond)) { \
        fprintf(stderr, "FAIL line %d: %s\n", __LINE__, msg); \
        failures++; \
    } \
} while (0)

@interface TrackingScrollView : NSScrollView {
    int _needsDisplayYesCount;
}
- (int) needsDisplayYesCount;
- (void) resetNeedsDisplayYesCount;
@end

@implementation TrackingScrollView
- (void) setNeedsDisplay: (BOOL) flag {
    if (flag)
        _needsDisplayYesCount++;
    [super setNeedsDisplay: flag];
}

- (int) needsDisplayYesCount {
    return _needsDisplayYesCount;
}

- (void) resetNeedsDisplayYesCount {
    _needsDisplayYesCount = 0;
}
@end

static void checkSwapCase(const char *name, BOOL setScroll, BOOL setClip,
                          BOOL scrollDraws, BOOL clipDraws,
                          BOOL expectClipColor, BOOL expectDraws) {
    NSRect frame = NSMakeRect(0, 0, 100, 100);
    NSColor *red = [NSColor colorWithSRGBRed: 1 green: 0 blue: 0 alpha: 1];
    NSColor *blue = [NSColor colorWithSRGBRed: 0 green: 0 blue: 1 alpha: 1];

    NSScrollView *scroll = [[[NSScrollView alloc] initWithFrame: frame] autorelease];
    NSClipView *clip = [[[NSClipView alloc] initWithFrame: frame] autorelease];
    NSColor *defaultClipColor = [[[clip backgroundColor] copy] autorelease];

    if (setScroll)
        [scroll setBackgroundColor: red];
    [scroll setDrawsBackground: scrollDraws];

    if (setClip)
        [clip setBackgroundColor: blue];
    [clip setDrawsBackground: clipDraws];

    [scroll setContentView: clip];

    NSColor *expectedColor = expectClipColor ? blue : defaultClipColor;
    CHECK([[scroll backgroundColor] isEqual: expectedColor], name);
    CHECK([[clip backgroundColor] isEqual: expectedColor], name);
    CHECK([scroll drawsBackground] == expectDraws, name);
    CHECK([clip drawsBackground] == expectDraws, name);
    CHECK([scroll isOpaque] == expectDraws, name);
}

static void checkNilClipView(void) {
    NSRect frame = NSMakeRect(0, 0, 100, 100);
    NSColor *red = [NSColor colorWithSRGBRed: 1 green: 0 blue: 0 alpha: 1];
    NSColor *blue = [NSColor colorWithSRGBRed: 0 green: 0 blue: 1 alpha: 1];

    TrackingScrollView *scroll = [[[TrackingScrollView alloc] initWithFrame: frame] autorelease];
    [scroll setBackgroundColor: red];
    [scroll setDrawsBackground: YES];
    [scroll setNeedsDisplay: NO];
    [scroll resetNeedsDisplayYesCount];

    [scroll setContentView: nil];
    CHECK([scroll contentView] == nil, "nil contentView stored");
    CHECK([scroll backgroundColor] == nil, "nil contentView backgroundColor is nil");
    CHECK(![scroll drawsBackground], "nil contentView drawsBackground is NO");
    CHECK(![scroll isOpaque], "nil contentView isOpaque is NO");
    CHECK([scroll needsDisplayYesCount] > 0, "nil contentView invalidates display");

    [scroll setNeedsDisplay: NO];
    [scroll resetNeedsDisplayYesCount];
    NSClipView *clip = [[[NSClipView alloc] initWithFrame: frame] autorelease];
    [clip setBackgroundColor: blue];
    [clip setDrawsBackground: YES];

    [scroll setContentView: clip];
    CHECK([scroll contentView] == clip, "restored contentView stored");
    CHECK([[scroll backgroundColor] isEqual: blue], "restored contentView backgroundColor");
    CHECK([scroll drawsBackground], "restored contentView drawsBackground");
    CHECK([scroll isOpaque], "restored contentView isOpaque");
    CHECK([scroll needsDisplayYesCount] > 0, "restoring contentView invalidates display");
}

static void checkRedrawInvalidation(void) {
    NSRect frame = NSMakeRect(0, 0, 100, 100);
    NSColor *red = [NSColor colorWithSRGBRed: 1 green: 0 blue: 0 alpha: 1];
    NSColor *blue = [NSColor colorWithSRGBRed: 0 green: 0 blue: 1 alpha: 1];

    TrackingScrollView *scroll = [[[TrackingScrollView alloc] initWithFrame: frame] autorelease];
    [scroll setBackgroundColor: red];
    [scroll setDrawsBackground: YES];

    // Different backgroundColor, same drawsBackground -> must invalidate.
    [scroll setNeedsDisplay: NO];
    [scroll resetNeedsDisplayYesCount];
    NSClipView *clipDiffColor = [[[NSClipView alloc] initWithFrame: frame] autorelease];
    [clipDiffColor setBackgroundColor: blue];
    [clipDiffColor setDrawsBackground: YES];
    [scroll setContentView: clipDiffColor];
    CHECK([scroll needsDisplayYesCount] > 0 && [scroll needsDisplay],
          "color change triggers setNeedsDisplay:YES");

    // Same backgroundColor, different drawsBackground -> must invalidate.
    [scroll setNeedsDisplay: NO];
    [scroll resetNeedsDisplayYesCount];
    NSClipView *clipDiffDraws = [[[NSClipView alloc] initWithFrame: frame] autorelease];
    [clipDiffDraws setBackgroundColor: blue];
    [clipDiffDraws setDrawsBackground: NO];
    [scroll setContentView: clipDiffDraws];
    CHECK([scroll needsDisplayYesCount] > 0 && [scroll needsDisplay],
          "drawsBackground change triggers setNeedsDisplay:YES");

    // Same backgroundColor and same drawsBackground -> no redundant full invalidation.
    [scroll setNeedsDisplay: NO];
    [scroll resetNeedsDisplayYesCount];
    NSClipView *clipSame = [[[NSClipView alloc] initWithFrame: frame] autorelease];
    [clipSame setBackgroundColor: blue];
    [clipSame setDrawsBackground: NO];
    [scroll setContentView: clipSame];
    CHECK([scroll needsDisplayYesCount] == 0,
          "unchanged background does not trigger redundant setNeedsDisplay:YES");

    // Re-setting the same clipView preserves state and does not invalidate.
    [scroll setNeedsDisplay: NO];
    [scroll resetNeedsDisplayYesCount];
    [scroll setContentView: clipSame];
    CHECK([scroll contentView] == clipSame, "same contentView kept");
    CHECK([[scroll backgroundColor] isEqual: blue], "same contentView keeps color");
    CHECK(![scroll drawsBackground], "same contentView keeps drawsBackground");
    CHECK([scroll needsDisplayYesCount] == 0, "same contentView does not invalidate");
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];

        checkSwapCase("only scroll set", YES, NO, YES, YES, NO, YES);
        checkSwapCase("only clip set", NO, YES, YES, YES, YES, YES);
        checkSwapCase("both set", YES, YES, YES, YES, YES, YES);
        checkSwapCase("none set", NO, NO, YES, YES, NO, YES);
        checkSwapCase("scroll draws, clip not", YES, YES, YES, NO, YES, NO);
        checkSwapCase("clip draws, scroll not", YES, YES, NO, YES, YES, YES);

        checkNilClipView();
        checkRedrawInvalidation();
    }
    puts(failures ? "FAIL" : "PASS");
    return failures != 0;
}
