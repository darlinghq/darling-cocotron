/*
Guest test: -[NSAttributedString containsAttachmentsInRange:] (public AppKit API) is YES when an NSAttachmentAttributeName run lies in
the range. A text storage subclass of a note app asks it while text is edited; it was an unrecognized selector. A range outside the
string raises NSRangeException (GUESS: not documented). The scan stops at the first attachment, which matters for a text storage whose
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
    BOOL raised = NO;
    @try { [text containsAttachmentsInRange:NSMakeRange(1, 100)]; } @catch (NSException *e) { raised = [[e name] isEqual:NSRangeException]; }
    expect(raised, "a range past the end raises NSRangeException");
    raised = NO;
    @try { [text containsAttachmentsInRange:NSMakeRange(1, NSUIntegerMax)]; } @catch (NSException *e) { raised = [[e name] isEqual:NSRangeException]; }
    expect(raised, "and so does a length that would overflow");
    expect(![text containsAttachmentsInRange:NSMakeRange(6, 0)], "an empty range at the end of the string is valid and has none");
    raised = NO;
    @try { [text containsAttachmentsInRange:NSMakeRange(7, 0)]; } @catch (NSException *e) { raised = [[e name] isEqual:NSRangeException]; }
    expect(raised, "an empty range past the end raises");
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
