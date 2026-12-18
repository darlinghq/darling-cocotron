// Copyright (C) 2026 Cristian Magherusan-Stanciu
//
// NSTextFinder show/hide find interface (macOS 10.7): action Show Find Interface brings up a find UI and Hide Find Interface takes it
// down. macOS shows a find bar in the client's container; Darling shows NSTextView's find panel ("Find" titled), which then drives
// the finder: its Next button runs the finder's Next Match over the client. The test checks that the panel is visible after action 1,
// that its Next button selects the match in the fake client, that it is not visible after action 11, that a finder released while it
// is the panel's target leaves the panel safe to use, and that the finder's Hide does not hide a panel aimed at another finder.
// Build: clang -fobjc-arc -framework AppKit appkit-text-finder-panel.m  (needs a display)
// Not covered: the find bar, typing into the panel's field.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { \
    fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

@interface FakeClient : NSObject <NSTextFinderClient>
@property(copy) NSArray *ranges;
@end

@implementation FakeClient
- (NSString *)string { return @"alpha beta alpha"; }
- (NSRange)firstSelectedRange { return [self.ranges.firstObject rangeValue]; }
- (void)setSelectedRanges:(NSArray *)ranges { self.ranges = ranges; }
@end

static NSPanel *findPanel(void) {
    for (NSWindow *w in [NSApp windows])
        if ([w isKindOfClass:[NSPanel class]] && [[w title] isEqualToString:@"Find"])
            return (NSPanel *)w;
    return nil;
}

static NSButton *buttonTitled(NSView *view, NSString *title) {
    for (NSView *sub in [view subviews]) {
        if ([sub isKindOfClass:[NSButton class]] && [[(NSButton *)sub title] isEqualToString:title])
            return (NSButton *)sub;
    }
    return nil;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSPasteboard *pb = [NSPasteboard pasteboardWithName:NSFindPboard];
        [pb declareTypes:@[NSStringPboardType] owner:nil];
        [pb setString:@"alpha" forType:NSStringPboardType];

        FakeClient *client = [[FakeClient alloc] init];
        client.ranges = @[[NSValue valueWithRange:NSMakeRange(0, 0)]];
        NSTextFinder *finder = [[NSTextFinder alloc] init];
        [finder setClient:client];

        [finder performAction:NSTextFinderActionShowFindInterface];
        NSPanel *panel = findPanel();
        CHECK(panel != nil);
        CHECK([panel isVisible]);

        NSButton *next = buttonTitled([panel contentView], @"Next");
        CHECK(next != nil);
        [next performClick:nil];
        CHECK(NSEqualRanges([client.ranges.firstObject rangeValue], NSMakeRange(0, 5)));

        // another finder is not the target, so its Hide leaves the panel up
        NSTextFinder *other = [[NSTextFinder alloc] init];
        [other setClient:client];
        [other performAction:NSTextFinderActionHideFindInterface];
        CHECK([panel isVisible]);

        [finder performAction:NSTextFinderActionHideFindInterface];
        CHECK(![panel isVisible]);

        // the panel must survive its target: Next after the finder is gone does nothing and does not crash
        // the finder is created, used and released in its own pool, so it is really freed before the click
        @autoreleasepool {
            NSTextFinder *temporary = [[NSTextFinder alloc] init];
            [temporary setClient:client];
            [temporary performAction:NSTextFinderActionShowFindInterface];
        }
        client.ranges = @[[NSValue valueWithRange:NSMakeRange(0, 0)]];
        [buttonTitled([panel contentView], @"Next") performClick:nil];
        CHECK(NSEqualRanges([client.ranges.firstObject rangeValue], NSMakeRange(0, 0)));
    }
    printf("%s\n", failures ? "FAIL" : "PASS");
    return failures != 0;
}
