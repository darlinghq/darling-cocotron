/*
 * A console view: lines arrive in batches and are appended with
 * -[NSTextStorage appendAttributedString:], followed by -scrollToEndOfDocument:
 * on the text view, the way an IDE's debug area shows the output of a process.
 * The view grows to hold the text, the end of the document stays in view, and
 * the cost of a batch does not grow with the amount of text already there
 * (10000 lines in batches of 100). Set up as in appkit-textview-grows-with-text.m.
 * Needs a window server.
 */
#import <AppKit/AppKit.h>
#include <float.h>
#include <stdio.h>

static int failures;

static void expect(BOOL ok, const char *what)
{
    printf("%s: %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok)
        failures++;
}

static void spin(void)
{
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]];
}

int main(void)
{
    setvbuf(stdout, NULL, _IONBF, 0);
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 600, 300)
                                                       styleMask: NSTitledWindowMask | NSResizableWindowMask
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        NSScrollView *scrollView = [[[NSScrollView alloc] initWithFrame: [[window contentView] bounds]] autorelease];
        [scrollView setHasVerticalScroller: YES];
        [scrollView setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
        [[window contentView] addSubview: scrollView];

        NSSize size = [scrollView contentSize];
        NSTextStorage *storage = [[[NSTextStorage alloc] init] autorelease];
        NSLayoutManager *layoutManager = [[[NSLayoutManager alloc] init] autorelease];
        [storage addLayoutManager: layoutManager];
        NSTextContainer *container =
                [[[NSTextContainer alloc] initWithContainerSize: NSMakeSize(size.width, CGFLOAT_MAX)] autorelease];
        NSTextView *textView = [[[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, size.width, size.height)
                                                    textContainer: container] autorelease];
        [layoutManager insertTextContainer: container atIndex: 0];
        [container setWidthTracksTextView: YES];
        [textView setEditable: NO];
        [textView setHorizontallyResizable: NO];
        [textView setVerticallyResizable: YES];
        [textView setAutoresizingMask: NSViewWidthSizable];
        [textView setMinSize: size];
        [textView setMaxSize: NSMakeSize(CGFLOAT_MAX, CGFLOAT_MAX)];
        [scrollView setDocumentView: textView];
        [window orderFront: nil];
        spin();

        NSDictionary *attributes = @{NSFontAttributeName : [NSFont userFixedPitchFontOfSize: 11]};
        const int batches = 100, perBatch = 100;
        NSTimeInterval times[100];
        BOOL endInView = YES;
        NSTimeInterval total = 0;
        int line = 0;
        for (int b = 0; b < batches; b++) {
            NSMutableString *text = [NSMutableString string];
            for (int i = 0; i < perBatch; i++)
                [text appendFormat: @"output line %d from the process\n", ++line];
            NSTimeInterval start = [NSDate timeIntervalSinceReferenceDate];
            [storage beginEditing];
            [storage appendAttributedString: [[[NSAttributedString alloc] initWithString: text
                                                                              attributes: attributes] autorelease]];
            [storage endEditing];
            [textView scrollToEndOfDocument: nil];
            [scrollView displayIfNeeded];
            times[b] = [NSDate timeIntervalSinceReferenceDate] - start;
            total += times[b];

            NSRect docFrame = [textView frame];
            NSRect visible = [[scrollView contentView] bounds];
            // The last line has to be in the visible part of the document.
            if (NSMaxY(visible) < NSMaxY(docFrame) - 20)
                endInView = NO;
        }

        NSTimeInterval first = 0, last = 0;
        for (int b = 0; b < 10; b++) {
            first += times[b];
            last += times[batches - 1 - b];
        }
        printf("INFO: 10000 lines: total %.2f s, first 10 batches %.3f s, last 10 batches %.3f s\n", total, first, last);

        NSRect docFrame = [textView frame];
        NSUInteger lineCount = 0;
        NSString *string = [storage string];
        for (NSUInteger i = 0; i < [string length]; i++)
            if ([string characterAtIndex: i] == '\n')
                lineCount++;
        expect(lineCount == 10000, "the storage holds 10000 lines");
        expect(docFrame.size.height > 10000 * 8, "the text view grew to hold the lines");
        expect(endInView, "the end of the document stayed in view after every batch");
        expect(last < first * 8 + 0.5, "the cost of a batch does not grow with the amount of text");
        expect(total < 60, "10000 lines take under 60 s");
        [window release];
    }
    printf("%s\n", failures ? "FAILED" : "ALL PASSED");
    return failures ? 1 : 0;
}
