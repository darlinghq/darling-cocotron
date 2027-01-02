// NSScrollView initializes its scrollerStyle from +[NSScroller preferredScrollerStyle]
// on init and decode, propagates it to its scrollers (respecting +isCompatibleWithOverlayScrollers),
// while standalone NSScroller instances start at NSScrollerStyleLegacy (macOS 26.1, P8).
// CFLAGS: -framework Foundation -framework AppKit
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expect(BOOL ok, const char *what) {
    if (!ok) {
        printf("FAIL: %s\n", what);
        failures++;
    }
}

@interface LegacyOnlyScroller : NSScroller
@end
@implementation LegacyOnlyScroller
+ (BOOL) isCompatibleWithOverlayScrollers { return NO; }
@end

static id roundTrip(id obj) {
    NSData *data = [NSKeyedArchiver archivedDataWithRootObject: obj];
    return [NSKeyedUnarchiver unarchiveObjectWithData: data];
}

static void checkStyleForSetting(NSString *setting, NSScrollerStyle want) {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    [defaults setObject: setting forKey: @"AppleShowScrollBars"];

    expect([NSScroller preferredScrollerStyle] == want, "preferredScrollerStyle matches setting");

    NSScrollView *sv = [[[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, 200, 150)] autorelease];
    [sv setHasVerticalScroller: YES];
    [sv setHasHorizontalScroller: YES];
    expect([sv scrollerStyle] == want, "new NSScrollView uses preferredScrollerStyle");
    expect([[sv verticalScroller] scrollerStyle] == want, "new vertical scroller inherits preferredScrollerStyle");
    expect([[sv horizontalScroller] scrollerStyle] == want, "new horizontal scroller inherits preferredScrollerStyle");

    // Standalone NSScroller starts at legacy
    NSScroller *standalone = [[[NSScroller alloc] initWithFrame: NSMakeRect(0, 0, 15, 100)] autorelease];
    expect([standalone scrollerStyle] == NSScrollerStyleLegacy, "standalone NSScroller starts at legacy");
    NSScroller *decodedStandalone = roundTrip(standalone);
    expect([decodedStandalone scrollerStyle] == NSScrollerStyleLegacy, "decoded standalone NSScroller stays legacy");

    // Custom plain NSScroller set on scroll view inherits scroll view's style
    NSScroller *customV = [[[NSScroller alloc] initWithFrame: NSMakeRect(0, 0, 15, 100)] autorelease];
    NSScroller *customH = [[[NSScroller alloc] initWithFrame: NSMakeRect(0, 0, 100, 15)] autorelease];
    [sv setVerticalScroller: customV];
    [sv setHorizontalScroller: customH];
    expect([customV scrollerStyle] == want, "setVerticalScroller inherits scroll view style");
    expect([customH scrollerStyle] == want, "setHorizontalScroller inherits scroll view style");

    // Subclass incompatible with overlay scrollers stays legacy even when scroll view is overlay
    LegacyOnlyScroller *legacyOnly = [[[LegacyOnlyScroller alloc] initWithFrame: NSMakeRect(0, 0, 15, 100)] autorelease];
    [sv setVerticalScroller: legacyOnly];
    expect([legacyOnly scrollerStyle] == NSScrollerStyleLegacy, "overlay-incompatible scroller stays legacy");

    // Decoded NSScrollView resets to preferredScrollerStyle (even if archived with the other style)
    NSScrollView *other = [[[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, 200, 150)] autorelease];
    [other setHasVerticalScroller: YES];
    [other setScrollerStyle: want == NSScrollerStyleOverlay ? NSScrollerStyleLegacy : NSScrollerStyleOverlay];
    NSScrollView *decodedSV = roundTrip(other);
    expect([decodedSV scrollerStyle] == want, "decoded NSScrollView uses preferredScrollerStyle");
    expect([[decodedSV verticalScroller] scrollerStyle] == want, "decoded scroll view scroller uses preferredScrollerStyle");
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
        id saved = [[defaults objectForKey: @"AppleShowScrollBars"] retain];

        checkStyleForSetting(@"WhenScrolling", NSScrollerStyleOverlay);
        checkStyleForSetting(@"Always", NSScrollerStyleLegacy);

        if (saved != nil)
            [defaults setObject: saved forKey: @"AppleShowScrollBars"];
        else
            [defaults removeObjectForKey: @"AppleShowScrollBars"];
        [saved release];
    }
    printf(failures ? "FAIL appkit-scrollview-preferred-scroller-style\n"
                    : "PASS appkit-scrollview-preferred-scroller-style\n");
    return failures != 0;
}
