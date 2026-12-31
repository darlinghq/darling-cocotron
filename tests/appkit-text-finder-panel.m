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
{
	NSArray *_ranges;
}
@property(copy) NSArray *ranges;
@end

@implementation FakeClient
@synthesize ranges = _ranges;
- (NSString *)string { return @"alpha beta alpha"; }
- (NSRange)firstSelectedRange { return [self.ranges.firstObject rangeValue]; }
- (void)setSelectedRanges:(NSArray *)ranges { self.ranges = ranges; }
@end

// Counts the panel's messages, so a message to a released target shows up as a count (or a crash) instead of silence.
static int finderPanelCalls, viewPanelCalls;
// NSTextFinder answers the find panel as its target when it has no find bar container; not in its public header.
@interface NSTextFinder (FindPanelTarget)
- (void)performFindPanelAction:(id)sender;
@end
@interface CountingFinder : NSTextFinder
@end
@implementation CountingFinder
- (void)performFindPanelAction:(id)sender { finderPanelCalls++; [super performFindPanelAction:sender]; }
@end
@interface CountingView : NSTextView
@end
@implementation CountingView
- (void)performFindPanelAction:(id)sender { viewPanelCalls++; [super performFindPanelAction:sender]; }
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

        // the panel must survive its target: once the finder is freed (the weak reference clears, so -dealloc ran and
        // forgot it) Next must not message it again. A message to freed memory is undefined, so this can only show up as a
        // count or a crash, not be proved; the weak check makes the release itself certain.
        __weak NSTextFinder *weakFinder = nil;
        @autoreleasepool {
            NSTextFinder *temporary = [[CountingFinder alloc] init];
            weakFinder = temporary;
            [temporary setClient:client];
            [temporary performAction:NSTextFinderActionShowFindInterface];
        }
        CHECK(weakFinder == nil);
        int before = finderPanelCalls;
        client.ranges = @[[NSValue valueWithRange:NSMakeRange(0, 0)]];
        [buttonTitled([panel contentView], @"Next") performClick:nil];
        CHECK(finderPanelCalls == before);
        CHECK(NSEqualRanges([client.ranges.firstObject rangeValue], NSMakeRange(0, 0)));

        // the same for a text view that is the panel's target
        __weak NSTextView *weakView = nil;
        @autoreleasepool {
            NSTextView *view = [[CountingView alloc] initWithFrame:NSMakeRect(0, 0, 200, 100)];
            weakView = view;
            [view setString:@"alpha beta alpha"];
            NSMenuItem *show = [[NSMenuItem alloc] initWithTitle:@"" action:NULL keyEquivalent:@""];
            [show setTag:NSFindPanelActionShowFindPanel];
            [view performFindPanelAction:show];
        }
        CHECK(weakView == nil);
        int viewBefore = viewPanelCalls;
        [buttonTitled([panel contentView], @"Next") performClick:nil];
        CHECK(viewPanelCalls == viewBefore);
    }
    printf("%s\n", failures ? "FAIL" : "PASS");
    return failures != 0;
}
