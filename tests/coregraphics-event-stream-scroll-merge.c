// Scroll wheel events that wait in the process' event stream together are one larger scroll.
//
// A wheel that sends events faster than the reader applies them must not leave a queue of scrolls
// behind: consecutive unread scroll events of one window, with the same modifiers, unit and phase,
// are merged into one that has the sum of their amounts. Events that start, end or cancel a gesture
// are never merged, nor are events of another window, other modifiers or other units, and no event
// moves past another. The events are posted at the annotated session location, where they stay in this process and
// the window system does not take them. The stream functions are Darling's own and private.
#include <ApplicationServices/ApplicationServices.h>
#include <CoreGraphics/CoreGraphicsPrivate.h>
#include <stdbool.h>
#include <stdio.h>
#include <string.h>

extern CGEventRef _CGSEventStreamCopyNextEvent(void);
extern void _CGSEventStreamSetReadySource(CFRunLoopSourceRef source, CFRunLoopRef runLoop);

static int g_failed;

#define CHECK(cond, ...) do { if (!(cond)) { g_failed++; printf("FAIL line %d: ", __LINE__); printf(__VA_ARGS__); printf("\n"); } } while (0)

static void readerPerform(void* info) {}

// What a posted scroll looks like
typedef struct {
    int lines;           // vertical lines (a line unit), or pixels with continuous
    bool continuous;
    int64_t phase;
    int64_t momentum;
    CGEventFlags flags;
    int64_t window;
    int x;               // where the pointer is, to tell the events apart
} Scroll;

static void postScroll(Scroll s)
{
    CGEventRef e = CGEventCreateScrollWheelEvent2(NULL, s.continuous ? kCGScrollEventUnitPixel : kCGScrollEventUnitLine,
                                                  1, s.lines, 0, 0);

    CGEventSetFlags(e, s.flags);
    CGEventSetLocation(e, CGPointMake(s.x, 5));
    CGEventSetIntegerValueField(e, kCGScrollWheelEventScrollPhase, s.phase);
    CGEventSetIntegerValueField(e, kCGScrollWheelEventMomentumPhase, s.momentum);
    CGEventSetIntegerValueField(e, kCGSEventNativeWindow, s.window);
    CGEventPost(kCGAnnotatedSessionEventTap, e);
    CFRelease(e);
}

static Scroll wheel(int lines, int x)
{
    Scroll s = { .lines = lines, .x = x, .window = 1 };

    return s;
}

static void postMove(int x)
{
    CGEventRef e = CGEventCreateMouseEvent(NULL, kCGEventMouseMoved, CGPointMake(x, 5), kCGMouseButtonLeft);

    CGEventPost(kCGAnnotatedSessionEventTap, e);
    CFRelease(e);
}

// Reads the stream empty into text: S<lines>@<x> for a scroll, M<x> for a move.
static void drain(char* out, size_t size)
{
    CGEventRef e;

    out[0] = 0;
    while ((e = _CGSEventStreamCopyNextEvent()) != NULL)
    {
        char one[48];

        if (CGEventGetType(e) == kCGEventScrollWheel)
            snprintf(one, sizeof one, "S%d@%d ", (int) CGEventGetIntegerValueField(e, kCGScrollWheelEventDeltaAxis1),
                     (int) CGEventGetLocation(e).x);
        else
            snprintf(one, sizeof one, "M%d ", (int) CGEventGetLocation(e).x);
        if (strlen(out) + strlen(one) < size)
            strcat(out, one);
        CFRelease(e);
    }
}

#define EXPECT_STREAM(want, what) do { char got[256]; drain(got, sizeof got); \
    if (strcmp(got, (want)) != 0) { g_failed++; printf("FAIL line %d: %s: got \"%s\", want \"%s\"\n", __LINE__, what, got, (want)); } } while (0)

static void test_wheel_events_merge(void)
{
    postScroll(wheel(1, 10));
    postScroll(wheel(2, 20));
    postScroll(wheel(-1, 30));
    EXPECT_STREAM("S2@30 ", "three wheel events are one, with the sum and the place of the last");
}

static void test_amounts_add_in_every_form(void)
{
    CGEventRef e;

    postScroll(wheel(3, 10));
    postScroll(wheel(4, 20));
    e = _CGSEventStreamCopyNextEvent();
    CHECK(e != NULL, "the merged event is in the stream");
    if (e)
    {
        CHECK(CGEventGetIntegerValueField(e, kCGScrollWheelEventDeltaAxis1) == 7, "lines");
        CHECK(CGEventGetDoubleValueField(e, kCGScrollWheelEventFixedPtDeltaAxis1) == 7.0, "fixed point lines");
        CHECK(CGEventGetIntegerValueField(e, kCGScrollWheelEventPointDeltaAxis1) == 7 * 10 ||
              CGEventGetIntegerValueField(e, kCGScrollWheelEventPointDeltaAxis1) == 7 * 8, "points");
        CFRelease(e);
    }
    EXPECT_STREAM("", "nothing else");
}

static void test_posted_event_is_not_changed(void)
{
    CGEventRef first = CGEventCreateScrollWheelEvent2(NULL, kCGScrollEventUnitLine, 1, 1, 0, 0);
    CGEventRef second = CGEventCreateScrollWheelEvent2(NULL, kCGScrollEventUnitLine, 1, 2, 0, 0);

    CGEventPost(kCGAnnotatedSessionEventTap, first);
    CGEventPost(kCGAnnotatedSessionEventTap, second);
    CHECK(CGEventGetIntegerValueField(first, kCGScrollWheelEventDeltaAxis1) == 1, "the first event of the poster keeps its amount");
    CHECK(CGEventGetIntegerValueField(second, kCGScrollWheelEventDeltaAxis1) == 2, "so does the second");
    CFRelease(first);
    CFRelease(second);

    CGEventRef merged = _CGSEventStreamCopyNextEvent();

    CHECK(merged != NULL && CGEventGetIntegerValueField(merged, kCGScrollWheelEventDeltaAxis1) == 3, "they are merged");
    if (merged)
        CFRelease(merged);
    EXPECT_STREAM("", "into one event");
}

static void test_other_events_keep_their_place(void)
{
    postScroll(wheel(1, 10));
    postMove(11);
    postScroll(wheel(1, 12));
    postScroll(wheel(1, 13));
    EXPECT_STREAM("S1@10 M11 S2@13 ", "a move between scrolls separates them, and nothing moves past it");
}

static void test_different_scrolls_do_not_merge(void)
{
    Scroll a = wheel(1, 10), b = wheel(1, 20);

    b.flags = kCGEventFlagMaskShift;
    postScroll(a);
    postScroll(b);
    EXPECT_STREAM("S1@10 S1@20 ", "other modifiers");

    b = wheel(1, 20);
    b.window = 2;
    postScroll(a);
    postScroll(b);
    EXPECT_STREAM("S1@10 S1@20 ", "another window");

    b = wheel(1, 20);
    b.continuous = true;
    postScroll(a);
    postScroll(b);
    EXPECT_STREAM("S1@10 S1@20 ", "another unit");
}

static void test_phases(void)
{
    // 10 pixels are one line
    Scroll began = wheel(10, 1), changed = wheel(10, 2), ended = wheel(10, 3);

    began.continuous = changed.continuous = ended.continuous = true;
    began.phase = kCGScrollPhaseBegan;
    changed.phase = kCGScrollPhaseChanged;
    ended.phase = kCGScrollPhaseEnded;

    postScroll(began);
    postScroll(changed);
    postScroll(changed);
    postScroll(ended);
    postScroll(ended);
    EXPECT_STREAM("S1@1 S2@2 S1@3 S1@3 ",
                  "began, the two changed (merged), ended and ended each stay");

    Scroll cancelled = changed, mayBegin = changed;

    cancelled.phase = kCGScrollPhaseCancelled;
    mayBegin.phase = kCGScrollPhaseMayBegin;
    postScroll(cancelled);
    postScroll(cancelled);
    postScroll(mayBegin);
    postScroll(mayBegin);
    EXPECT_STREAM("S1@2 S1@2 S1@2 S1@2 ", "cancelled and may begin are not merged");
}

static void test_momentum(void)
{
    Scroll begin = wheel(1, 1), cont = wheel(1, 2), end = wheel(1, 3);

    begin.momentum = kCGMomentumScrollPhaseBegin;
    cont.momentum = kCGMomentumScrollPhaseContinue;
    end.momentum = kCGMomentumScrollPhaseEnd;
    postScroll(begin);
    postScroll(cont);
    postScroll(cont);
    postScroll(end);
    EXPECT_STREAM("S1@1 S2@2 S1@3 ", "the continuing momentum merges, its begin and end do not");

    postScroll(wheel(1, 4));
    postScroll(cont);
    EXPECT_STREAM("S1@4 S1@2 ", "momentum and no momentum do not merge");
}

static void test_a_read_event_is_not_merged(void)
{
    char got[64];

    postScroll(wheel(1, 10));
    drain(got, sizeof got);
    postScroll(wheel(1, 20));
    EXPECT_STREAM("S1@20 ", "an event that was read is not changed by a later one");
}

int main(void)
{
    CFRunLoopSourceContext ctx;
    CFRunLoopSourceRef source;

    memset(&ctx, 0, sizeof ctx);
    ctx.perform = readerPerform;
    source = CFRunLoopSourceCreate(NULL, 0, &ctx);
    CFRunLoopAddSource(CFRunLoopGetCurrent(), source, kCFRunLoopDefaultMode);
    _CGSEventStreamSetReadySource(source, CFRunLoopGetCurrent());

    test_wheel_events_merge();
    test_amounts_add_in_every_form();
    test_posted_event_is_not_changed();
    test_other_events_keep_their_place();
    test_different_scrolls_do_not_merge();
    test_phases();
    test_momentum();
    test_a_read_event_is_not_merged();

    _CGSEventStreamSetReadySource(NULL, NULL);
    CFRunLoopRemoveSource(CFRunLoopGetCurrent(), source, kCFRunLoopDefaultMode);
    CFRelease(source);

    if (g_failed)
    {
        printf("%d checks failed\n", g_failed);
        return 1;
    }
    printf("PASS\n");
    return 0;
}
