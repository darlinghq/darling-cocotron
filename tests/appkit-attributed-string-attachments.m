/*
Guest test: -[NSAttributedString containsAttachmentsInRange:] (public AppKit API) is YES when an NSAttachmentAttributeName run lies in
the range. A text storage subclass asks it while text is edited; it was an unrecognized selector. The range semantics at the end of the
string are an observed quirk of macOS 26.7.3 and Mac OS X 10.14.4 (see the QUIRK comment at the method). The scan stops at the first attachment, which matters for a text storage whose
attribute lookups are expensive.

Deletion probe: remove the method and the run stops with an unrecognized selector; remove the early return and the lookup count check fails.
*/
#import <AppKit/AppKit.h>
#include <stdio.h>

// Counts the attribute lookups the scan makes.
@interface CountingText : NSMutableAttributedString { NSMutableAttributedString *backing; @public int lookups; } @end
@implementation CountingText
- (id)initWithString:(NSString *)s { if ((self = [super init])) backing = [[NSMutableAttributedString alloc] initWithString:s]; return self; }
- (void)dealloc { [backing release]; [super dealloc]; }
- (NSString *)string { return [backing string]; }
- (NSDictionary *)attributesAtIndex:(NSUInteger)i effectiveRange:(NSRangePointer)r { lookups++; return [backing attributesAtIndex:i effectiveRange:r]; }
- (void)replaceCharactersInRange:(NSRange)r withString:(NSString *)s { [backing replaceCharactersInRange:r withString:s]; }
- (void)setAttributes:(NSDictionary *)a range:(NSRange)r { [backing setAttributes:a range:r]; }
@end

static int failures;
static void expect(BOOL pass, const char *name) {
    fprintf(stderr, "%s %s\n", pass ? "PASS" : "FAIL", name);
    if (!pass) failures++;
}

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    NSTextAttachment *attachment = [[[NSTextAttachment alloc] init] autorelease];
    NSMutableAttributedString *text = [[[NSMutableAttributedString alloc] initWithString:@"abcdef"] autorelease];
    expect(![text containsAttachmentsInRange:NSMakeRange(0, 6)], "plain text has no attachments");
    [text addAttribute:NSAttachmentAttributeName value:attachment range:NSMakeRange(2, 1)];
    expect([text containsAttachmentsInRange:NSMakeRange(0, 6)], "the whole range contains the attachment");
    expect([text containsAttachmentsInRange:NSMakeRange(2, 1)], "its own range contains it");
    expect(![text containsAttachmentsInRange:NSMakeRange(0, 2)], "a range before it does not");
    expect(![text containsAttachmentsInRange:NSMakeRange(3, 3)], "a range after it does not");
    expect(![text containsAttachmentsInRange:NSMakeRange(0, 0)], "an empty range does not");
    // QUIRK checks (see the comment at -containsAttachmentsInRange:): a range that runs past the end answers YES when an attachment comes
    // before the end and raises NSRangeException when it does not; observed on macOS 26.7.3 and Mac OS X 10.14.4.
    expect([text containsAttachmentsInRange:NSMakeRange(1, 100)], "quirk: range past the end answers YES when an attachment comes first");
    expect([text containsAttachmentsInRange:NSMakeRange(2, 100)], "quirk: the same when the range starts at the attachment");
    expect([text containsAttachmentsInRange:NSMakeRange(0, NSUIntegerMax)], "quirk: the same for the longest range from 0");
    BOOL raised = NO;
    @try { [text containsAttachmentsInRange:NSMakeRange(3, 100)]; } @catch (NSException *e) { raised = [[e name] isEqual:NSRangeException]; }
    expect(raised, "quirk: range past the end raises NSRangeException when no attachment comes first");
    raised = NO;
    @try { [text containsAttachmentsInRange:NSMakeRange(6, 1)]; } @catch (NSException *e) { raised = [[e name] isEqual:NSRangeException]; }
    expect(raised, "quirk: a non-empty range starting at the end raises");
    raised = NO;
    @try { [text containsAttachmentsInRange:NSMakeRange(NSUIntegerMax, 1)]; } @catch (NSException *e) { raised = [[e name] isEqual:NSRangeException]; }
    expect(raised, "quirk: a non-empty range starting at the largest index raises");
    expect(![text containsAttachmentsInRange:NSMakeRange(1, NSUIntegerMax)], "quirk: a range whose end wraps around scans nothing");
    expect(![text containsAttachmentsInRange:NSMakeRange(6, 0)], "an empty range at the end of the string has none");
    expect(![text containsAttachmentsInRange:NSMakeRange(7, 0)], "quirk: an empty range past the end has none and does not raise");
    expect(![text containsAttachmentsInRange:NSMakeRange(20, 0)], "quirk: nor does an empty range far past the end");
    NSAttributedString *empty = [[[NSAttributedString alloc] initWithString:@""] autorelease];
    expect(![empty containsAttachmentsInRange:NSMakeRange(0, 0)], "an empty string has none");
    raised = NO;
    @try { [empty containsAttachmentsInRange:NSMakeRange(0, 1)]; } @catch (NSException *e) { raised = [[e name] isEqual:NSRangeException]; }
    expect(raised, "and a range of one character in it raises");
    expect([text containsAttachments], "-containsAttachments is the same question for the whole string");

    CountingText *counting = [[[CountingText alloc] initWithString:@"abcdefghij"] autorelease];
    [counting addAttribute:NSAttachmentAttributeName value:attachment range:NSMakeRange(0, 1)];
    for (NSUInteger i = 1; i < 10; i++) [counting addAttribute:@"x" value:[NSNumber numberWithUnsignedInteger:i] range:NSMakeRange(i, 1)];
    counting->lookups = 0;
    expect([counting containsAttachmentsInRange:NSMakeRange(0, 10)] && counting->lookups == 1, "the scan stops at the first attachment");
    fprintf(stderr, "RESULT failures=%d\n", failures);
    [pool drain];
    return failures ? 1 : 0;
}
