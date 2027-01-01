// Copyright (C) 2026 Cristian Magherusan-Stanciu
//
// NSTextFinder (macOS 10.7) searches its client: action Next/Previous select the next/previous case-insensitive match of the string
// on NSFindPboard after/before the client's first selected range and wrap around; Set Search String puts the selection on the find
// pasteboard. The client is any object answering the optional NSTextFinderClient methods; one answering only -string works, a
// finder without a client validates nothing, and a search without a match leaves the selection alone. Checked with a fake client.
// Build: clang -fobjc-arc -framework AppKit appkit-text-finder-client.m
// Not covered: the find interface (see appkit-text-finder-panel.m), replace actions, incremental search, a real text view as the client.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { \
    fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

@interface FakeClient : NSObject <NSTextFinderClient>
{
	NSString *_text;
	NSArray *_ranges;
	NSUInteger _setCalls;
	NSUInteger _scrollCalls;
	NSRange _scrolledTo;
}
@property(copy) NSString *text;
@property(copy) NSArray *ranges;
@property NSUInteger setCalls;
@property NSUInteger scrollCalls;
@property NSRange scrolledTo;
@end

@implementation FakeClient
@synthesize text = _text, ranges = _ranges, setCalls = _setCalls, scrollCalls = _scrollCalls, scrolledTo = _scrolledTo;
- (NSString *)string { return self.text; }
- (NSRange)firstSelectedRange { return [self.ranges.firstObject rangeValue]; }
- (NSArray *)selectedRanges { return self.ranges; }
- (void)setSelectedRanges:(NSArray *)ranges { self.ranges = ranges; self.setCalls++; }
- (void)scrollRangeToVisible:(NSRange)range { self.scrolledTo = range; self.scrollCalls++; }
@end

@interface UnselectableClient : FakeClient
@end
@implementation UnselectableClient
- (BOOL)isSelectable { return NO; }
@end

// answers nothing but -string, as a minimal client may
static int bareStringCalls;
@interface StringOnlyClient : NSObject
- (NSString *)string;
@end
@implementation StringOnlyClient
- (NSString *)string { bareStringCalls++; return @"one two one"; }
@end

static void setFindString(NSString *s) {
    NSPasteboard *pb = [NSPasteboard pasteboardWithName:NSFindPboard];
    [pb declareTypes:@[NSStringPboardType] owner:nil];
    [pb setString:s forType:NSStringPboardType];
}

static FakeClient *clientWith(NSString *text, NSRange selection) {
    FakeClient *c = [[FakeClient alloc] init];
    c.text = text;
    c.ranges = @[[NSValue valueWithRange:selection]];
    return c;
}

int main(void) {
    @autoreleasepool {
        NSTextFinder *finder = [[NSTextFinder alloc] init];
        CHECK(![finder validateAction:NSTextFinderActionNextMatch]);
        [finder performAction:NSTextFinderActionNextMatch]; // no client: must not raise

        // next, case-insensitive ("Apple" found by "apple"), wrap, previous
        FakeClient *c = clientWith(@"Apple pie, apple tart, APPLE jam", NSMakeRange(0, 0));
        [finder setClient:c];
        CHECK([finder client] == c);
        // no container: the find interface is the shared find panel, so showing it is always possible
        CHECK([finder validateAction:NSTextFinderActionShowFindInterface]);
        CHECK([finder validateAction:NSTextFinderActionHideFindInterface]);
        CHECK(![finder validateAction:NSTextFinderActionShowReplaceInterface]);
        setFindString(@"apple");
        [finder performAction:NSTextFinderActionNextMatch];
        CHECK(NSEqualRanges([c.ranges.firstObject rangeValue], NSMakeRange(0, 5)));
        CHECK(NSEqualRanges(c.scrolledTo, NSMakeRange(0, 5)));
        [finder performAction:NSTextFinderActionNextMatch];
        CHECK(NSEqualRanges([c.ranges.firstObject rangeValue], NSMakeRange(11, 5)));
        [finder performAction:NSTextFinderActionNextMatch];
        CHECK(NSEqualRanges([c.ranges.firstObject rangeValue], NSMakeRange(23, 5)));
        [finder performAction:NSTextFinderActionNextMatch]; // wraps to the first
        CHECK(NSEqualRanges([c.ranges.firstObject rangeValue], NSMakeRange(0, 5)));
        [finder performAction:NSTextFinderActionPreviousMatch]; // wraps to the last
        CHECK(NSEqualRanges([c.ranges.firstObject rangeValue], NSMakeRange(23, 5)));
        [finder performAction:NSTextFinderActionPreviousMatch];
        CHECK(NSEqualRanges([c.ranges.firstObject rangeValue], NSMakeRange(11, 5)));

        // no match keeps the selection and changes nothing
        setFindString(@"banana");
        NSUInteger sets = c.setCalls;
        [finder performAction:NSTextFinderActionNextMatch];
        CHECK(c.setCalls == sets);
        CHECK(NSEqualRanges([c.ranges.firstObject rangeValue], NSMakeRange(11, 5)));

        // set search string from the selection, then search for it
        c.ranges = @[[NSValue valueWithRange:NSMakeRange(6, 3)]]; // "pie"
        [finder performAction:NSTextFinderActionSetSearchString];
        CHECK([[[NSPasteboard pasteboardWithName:NSFindPboard] stringForType:NSStringPboardType] isEqualToString:@"pie"]);
        c.ranges = @[[NSValue valueWithRange:NSMakeRange(20, 0)]];
        [finder performAction:NSTextFinderActionNextMatch];
        CHECK(NSEqualRanges([c.ranges.firstObject rangeValue], NSMakeRange(6, 3)));

        // an empty selection leaves the find string alone
        c.ranges = @[[NSValue valueWithRange:NSMakeRange(2, 0)]];
        [finder performAction:NSTextFinderActionSetSearchString];
        CHECK([[[NSPasteboard pasteboardWithName:NSFindPboard] stringForType:NSStringPboardType] isEqualToString:@"pie"]);

        // a selection past the end of the string (stale) does not raise and searches from the end
        setFindString(@"apple");
        c.ranges = @[[NSValue valueWithRange:NSMakeRange(100, 5)]];
        [finder performAction:NSTextFinderActionNextMatch];
        CHECK(NSEqualRanges([c.ranges.firstObject rangeValue], NSMakeRange(0, 5)));
        c.ranges = @[[NSValue valueWithRange:NSMakeRange(100, 5)]];
        [finder performAction:NSTextFinderActionPreviousMatch]; // from the end: the last match
        CHECK(NSEqualRanges([c.ranges.firstObject rangeValue], NSMakeRange(23, 5)));
        c.ranges = @[[NSValue valueWithRange:NSMakeRange(100, 5)]];
        [finder performAction:NSTextFinderActionSetSearchString]; // nothing selected after clamping: string unchanged
        CHECK([[[NSPasteboard pasteboardWithName:NSFindPboard] stringForType:NSStringPboardType] isEqualToString:@"apple"]);

        // an unselectable client keeps its selection
        UnselectableClient *locked = [[UnselectableClient alloc] init];
        locked.text = @"Apple pie, apple";
        locked.ranges = @[[NSValue valueWithRange:NSMakeRange(0, 0)]];
        [finder setClient:locked];
        [finder performAction:NSTextFinderActionNextMatch];
        CHECK(locked.setCalls == 0);
        CHECK(NSEqualRanges([locked.ranges.firstObject rangeValue], NSMakeRange(0, 0)));

        // a client answering only -string: the search runs on its string, nothing else is touched, no raise
        StringOnlyClient *bare = [[StringOnlyClient alloc] init];
        [finder setClient:(id<NSTextFinderClient>)bare];
        setFindString(@"two");
        bareStringCalls = 0;
        [finder performAction:NSTextFinderActionNextMatch];
        CHECK(bareStringCalls > 0);
        [finder performAction:NSTextFinderActionPreviousMatch];
        CHECK([finder validateAction:NSTextFinderActionNextMatch]);

        // public stubs a caller may use: the indicator flag is only remembered, there are no incremental matches
        CHECK(![finder findIndicatorNeedsUpdate]);
        [finder setFindIndicatorNeedsUpdate:YES];
        CHECK([finder findIndicatorNeedsUpdate]);
        CHECK([[finder incrementalMatchRanges] count] == 0);
        [NSTextFinder drawIncrementalMatchHighlightInRect:NSMakeRect(0, 0, 1, 1)];
        // coding makes a plain finder
        CHECK([finder conformsToProtocol:@protocol(NSCoding)]);
        CHECK([finder respondsToSelector:@selector(encodeWithCoder:)]);
        NSTextFinder *decoded = [[NSTextFinder alloc] initWithCoder:nil];
        CHECK(decoded != nil && ![decoded findIndicatorNeedsUpdate]);

        [finder setClient:nil];
        CHECK(![finder validateAction:NSTextFinderActionNextMatch]);
    }
    printf("%s\n", failures ? "FAIL" : "PASS");
    return failures != 0;
}
