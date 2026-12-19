/*
Test: -[NSMutableAttributedString applyFontTraits:range:] and
-[NSMutableAttributedString setBaseWritingDirection:range:] range validation,
overflow-safe bounds checks, and editing-mode balance.
*/
#import <AppKit/AppKit.h>
#include <stdio.h>

@interface EditingTrackingAttributedString : NSMutableAttributedString {
    NSMutableAttributedString *_backing;
@public
    NSInteger editingDepth;
}
- (id) initWithString: (NSString *) str;
@end

@implementation EditingTrackingAttributedString
- (id) initWithString: (NSString *) str {
    self = [super init];
    if (self != nil) {
        _backing = [[NSMutableAttributedString alloc] initWithString: str];
        editingDepth = 0;
    }
    return self;
}

- (void) dealloc {
    [_backing release];
    [super dealloc];
}

- (NSString *) string {
    return [_backing string];
}

- (NSDictionary *) attributesAtIndex: (NSUInteger) location
                      effectiveRange: (NSRangePointer) range
{
    return [_backing attributesAtIndex: location effectiveRange: range];
}

- (void) replaceCharactersInRange: (NSRange) range withString: (NSString *) str {
    [_backing replaceCharactersInRange: range withString: str];
}

- (void) setAttributes: (NSDictionary *) attrs range: (NSRange) range {
    [_backing setAttributes: attrs range: range];
}

- (void) beginEditing {
    editingDepth++;
    [super beginEditing];
}

- (void) endEditing {
    editingDepth--;
    [super endEditing];
}
@end

static int failures = 0;

static void expect(BOOL pass, const char *name) {
    fprintf(stderr, "%s %s\n", pass ? "PASS" : "FAIL", name);
    if (!pass)
        failures++;
}

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];

    NSMutableAttributedString *str = [[[NSMutableAttributedString alloc]
            initWithString: @"hello"] autorelease];

    BOOL raised = NO;
    @try {
        [str applyFontTraits: NSBoldFontMask range: NSMakeRange(10, 0)];
    } @catch (NSException *e) {
        raised = YES;
    }
    expect(!raised, "applyFontTraits: with zero length past end does not raise");
    expect([[str string] isEqualToString: @"hello"],
           "applyFontTraits: with zero length preserves string");

    raised = NO;
    @try {
        [str applyFontTraits: NSBoldFontMask range: NSMakeRange(10, 2)];
    } @catch (NSException *e) {
        raised = [[e name] isEqualToString: NSRangeException];
    }
    expect(raised, "applyFontTraits: out of bounds raises NSRangeException");

    // The end of the range wraps around, as NSMaxRange does: no exception (macOS 10.14.4 and 26.7.3).
    raised = NO;
    @try {
        [str applyFontTraits: NSBoldFontMask range: NSMakeRange(NSUIntegerMax, 1)];
    } @catch (NSException *e) {
        raised = YES;
    }
    expect(!raised, "applyFontTraits: wrapping range does not raise");
    raised = NO;
    @try {
        [str setBaseWritingDirection: NSWritingDirectionRightToLeft
                               range: NSMakeRange(10, 0)];
    } @catch (NSException *e) {
        raised = YES;
    }
    expect(!raised, "setBaseWritingDirection: zero length past end does not raise");
    raised = NO;
    @try {
        [str setBaseWritingDirection: NSWritingDirectionRightToLeft
                               range: NSMakeRange(10, 2)];
    } @catch (NSException *e) {
        raised = [[e name] isEqualToString: NSRangeException];
    }
    expect(raised, "setBaseWritingDirection: out of bounds raises NSRangeException");

    raised = NO;
    @try {
        [str setBaseWritingDirection: NSWritingDirectionRightToLeft
                               range: NSMakeRange(2, NSUIntegerMax)];
    } @catch (NSException *e) {
        raised = YES;
    }
    expect(!raised, "setBaseWritingDirection: wrapping range does not raise");

    NSFont *baseFont = [NSFont systemFontOfSize: 12.0];
    if (baseFont != nil) {
        [str addAttribute: NSFontAttributeName
                    value: baseFont
                    range: NSMakeRange(0, 5)];
    }
    raised = NO;
    @try {
        [str applyFontTraits: NSBoldFontMask range: NSMakeRange(1, 3)];
    } @catch (NSException *e) {
        raised = YES;
    }
    expect(!raised, "applyFontTraits: valid partial range succeeds");
    expect([[str string] isEqualToString: @"hello"],
           "applyFontTraits: valid partial range preserves string");
    if (baseFont != nil) {
        NSFont *expectedBold = [[NSFontManager sharedFontManager]
                convertFont: baseFont
                toHaveTrait: NSBoldFontMask];
        NSRange effRange = NSMakeRange(0, 0);
        NSFont *midFont = [str attribute: NSFontAttributeName
                                 atIndex: 1
                          effectiveRange: &effRange];
        NSFont *leadFont = [str attribute: NSFontAttributeName
                                  atIndex: 0
                           effectiveRange: NULL];
        NSFont *tailFont = [str attribute: NSFontAttributeName
                                  atIndex: 4
                           effectiveRange: NULL];
        if (expectedBold != nil) {
            expect([midFont isEqual: expectedBold] &&
                           NSEqualRanges(effRange, NSMakeRange(1, 3)),
                   "applyFontTraits: mutates expected partial range");
        }
        expect([leadFont isEqual: baseFont] && [tailFont isEqual: baseFont],
               "applyFontTraits: leaves outside characters unchanged");
    }

    raised = NO;
    @try {
        [str setBaseWritingDirection: NSWritingDirectionRightToLeft
                               range: NSMakeRange(1, 3)];
    } @catch (NSException *e) {
        raised = YES;
    }
    expect(!raised, "setBaseWritingDirection: valid partial range succeeds");
    NSRange styleRange = NSMakeRange(0, 0);
    NSParagraphStyle *midStyle = [str attribute: NSParagraphStyleAttributeName
                                        atIndex: 1
                                 effectiveRange: &styleRange];
    NSParagraphStyle *leadStyle = [str attribute: NSParagraphStyleAttributeName
                                         atIndex: 0
                                  effectiveRange: NULL];
    NSParagraphStyle *tailStyle = [str attribute: NSParagraphStyleAttributeName
                                         atIndex: 4
                                  effectiveRange: NULL];
    expect(midStyle != nil &&
                   [midStyle baseWritingDirection] == NSWritingDirectionRightToLeft &&
                   NSEqualRanges(styleRange, NSMakeRange(1, 3)),
           "setBaseWritingDirection: mutates expected partial range");
    expect(leadStyle == nil && tailStyle == nil,
           "setBaseWritingDirection: leaves outside characters unchanged");

    EditingTrackingAttributedString *tracked =
            [[[EditingTrackingAttributedString alloc] initWithString: @"hello"]
                    autorelease];
    [tracked applyFontTraits: NSBoldFontMask range: NSMakeRange(10, 0)];
    expect(tracked->editingDepth == 0,
           "applyFontTraits: zero length does not enter editing mode");

    [tracked applyFontTraits: NSBoldFontMask range: NSMakeRange(1, 2)];
    [tracked setBaseWritingDirection: NSWritingDirectionRightToLeft
                               range: NSMakeRange(1, 2)];
    expect(tracked->editingDepth == 0,
           "valid partial ranges balance editing mode");

    EditingTrackingAttributedString *oobTraits =
            [[[EditingTrackingAttributedString alloc] initWithString: @"hello"]
                    autorelease];
    raised = NO;
    @try {
        [oobTraits applyFontTraits: NSBoldFontMask range: NSMakeRange(10, 2)];
    } @catch (NSException *e) {
        raised = [[e name] isEqualToString: NSRangeException];
    }
    expect(raised && oobTraits->editingDepth == 1,
           "applyFontTraits: OOB leaves editing mode open");

    EditingTrackingAttributedString *oobDir =
            [[[EditingTrackingAttributedString alloc] initWithString: @"hello"]
                    autorelease];
    raised = NO;
    @try {
        [oobDir setBaseWritingDirection: NSWritingDirectionRightToLeft
                                  range: NSMakeRange(10, 2)];
    } @catch (NSException *e) {
        raised = [[e name] isEqualToString: NSRangeException];
    }
    expect(raised && oobDir->editingDepth == 1,
           "setBaseWritingDirection: OOB leaves editing mode open");

    fprintf(stderr, "RESULT failures=%d\n", failures);
    [pool drain];
    return failures ? 1 : 0;
}
