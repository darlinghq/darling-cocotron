// Tests -[NSAttributedString fontAttributesInRange:] and -[NSAttributedString rulerAttributesInRange:]:
// character vs paragraph attribute separation, exclusion of link/attachment/ruler keys from
// fontAttributesInRange:, empty dictionary return, and NSRangeException on out-of-bounds ranges. As observed on macOS
// 26.7.3 and 10.14.4, the attributes are those at the location of the range: a range that starts inside the string and
// extends past its end is accepted, and only the sixteen standard character attributes are reported.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int g_failures;
#define CHECK(cond) do { \
        if (!(cond)) { printf("FAIL %d: %s\n", __LINE__, #cond); g_failures++; } \
    } while (0)

static NSString *caughtExceptionName(void (^block)(void)) {
    @try {
        block();
    } @catch (NSException *exception) {
        return [exception name];
    }
    return nil;
}

int main(void) {
    @autoreleasepool {
        NSFont *font = [NSFont fontWithName: @"Helvetica" size: 13];
        NSColor *color = [NSColor redColor];
        NSMutableParagraphStyle *para = [[[NSMutableParagraphStyle alloc] init] autorelease];
        [para setAlignment: NSTextAlignmentCenter];
        NSURL *link = [NSURL URLWithString: @"https://example.invalid/item"];
        NSTextAttachment *attachment = [[[NSTextAttachment alloc] init] autorelease];

        NSMutableAttributedString *text = [[[NSMutableAttributedString alloc] initWithString: @"hello world"] autorelease];
        NSDictionary *firstAttrs = [NSDictionary dictionaryWithObjectsAndKeys:
                font, NSFontAttributeName,
                color, NSForegroundColorAttributeName,
                [NSNumber numberWithDouble: 1.5], NSKernAttributeName,
                [NSNumber numberWithInteger: NSUnderlineStyleSingle], NSUnderlineStyleAttributeName,
                link, NSLinkAttributeName,
                attachment, NSAttachmentAttributeName,
                para, NSParagraphStyleAttributeName,
                @"customValue", @"CustomNonStandardAttribute",
                nil];
        [text setAttributes: firstAttrs range: NSMakeRange(0, 5)];
        [text setAttributes: [NSDictionary dictionaryWithObject: color forKey: NSForegroundColorAttributeName]
                      range: NSMakeRange(5, 6)];

        NSDictionary *fontAttrs = [text fontAttributesInRange: NSMakeRange(0, 5)];
        CHECK(fontAttrs != nil);
        CHECK([fontAttrs count] == 4);
        CHECK([[fontAttrs objectForKey: NSFontAttributeName] isEqual: font]);
        CHECK([[fontAttrs objectForKey: NSForegroundColorAttributeName] isEqual: color]);
        CHECK([[fontAttrs objectForKey: NSKernAttributeName] isEqual: [NSNumber numberWithDouble: 1.5]]);
        CHECK([[fontAttrs objectForKey: NSUnderlineStyleAttributeName] isEqual: [NSNumber numberWithInteger: NSUnderlineStyleSingle]]);
        CHECK([fontAttrs objectForKey: NSLinkAttributeName] == nil);
        CHECK([fontAttrs objectForKey: NSAttachmentAttributeName] == nil);
        CHECK([fontAttrs objectForKey: NSParagraphStyleAttributeName] == nil);
        CHECK([fontAttrs objectForKey: @"CustomNonStandardAttribute"] == nil);

        NSDictionary *rulerAttrs = [text rulerAttributesInRange: NSMakeRange(0, 5)];
        CHECK(rulerAttrs != nil);
        CHECK([rulerAttrs count] == 1);
        CHECK([[rulerAttrs objectForKey: NSParagraphStyleAttributeName] isEqual: para]);
        CHECK([rulerAttrs objectForKey: NSFontAttributeName] == nil);
        CHECK([rulerAttrs objectForKey: NSLinkAttributeName] == nil);
        CHECK([rulerAttrs objectForKey: @"CustomNonStandardAttribute"] == nil);

        // Multi-run range takes attributes from range.location.
        NSDictionary *spanningFont = [text fontAttributesInRange: NSMakeRange(0, 11)];
        CHECK([spanningFont count] == 4);
        CHECK([[spanningFont objectForKey: NSFontAttributeName] isEqual: font]);
        NSDictionary *spanningRuler = [text rulerAttributesInRange: NSMakeRange(0, 11)];
        CHECK([spanningRuler count] == 1);
        CHECK([[spanningRuler objectForKey: NSParagraphStyleAttributeName] isEqual: para]);

        // Zero-length range at a valid index reads attributes at that index.
        NSDictionary *zeroLenFont = [text fontAttributesInRange: NSMakeRange(2, 0)];
        CHECK([zeroLenFont count] == 4);
        NSDictionary *zeroLenRuler = [text rulerAttributesInRange: NSMakeRange(2, 0)];
        CHECK([zeroLenRuler count] == 1);

        // Run without paragraph style returns an empty dictionary for rulerAttributesInRange:.
        NSDictionary *secondFont = [text fontAttributesInRange: NSMakeRange(5, 6)];
        CHECK([secondFont count] == 1);
        CHECK([[secondFont objectForKey: NSForegroundColorAttributeName] isEqual: color]);
        NSDictionary *secondRuler = [text rulerAttributesInRange: NSMakeRange(5, 6)];
        CHECK(secondRuler != nil && [secondRuler count] == 0);

        // Plain string with no attributes returns empty dictionaries.
        NSAttributedString *plain = [[[NSAttributedString alloc] initWithString: @"plain"] autorelease];
        NSDictionary *plainFont = [plain fontAttributesInRange: NSMakeRange(0, 5)];
        NSDictionary *plainRuler = [plain rulerAttributesInRange: NSMakeRange(0, 5)];
        CHECK(plainFont != nil && [plainFont count] == 0);
        CHECK(plainRuler != nil && [plainRuler count] == 0);

        // A location at or beyond the end raises NSRangeException (a string that has attributes; the attribute lookup
        // of a string without any attribute is the Foundation class's business).
        NSUInteger len = [text length];
        CHECK([caughtExceptionName(^{ [text fontAttributesInRange: NSMakeRange(len, 1)]; }) isEqual: NSRangeException]);
        CHECK([caughtExceptionName(^{ [text rulerAttributesInRange: NSMakeRange(len, 1)]; }) isEqual: NSRangeException]);
        CHECK([caughtExceptionName(^{ [text fontAttributesInRange: NSMakeRange(len, 0)]; }) isEqual: NSRangeException]);
        CHECK([caughtExceptionName(^{ [text rulerAttributesInRange: NSMakeRange(len, 0)]; }) isEqual: NSRangeException]);
        CHECK([caughtExceptionName(^{ [text fontAttributesInRange: NSMakeRange(NSUIntegerMax, 1)]; }) isEqual: NSRangeException]);
        CHECK([caughtExceptionName(^{ [text rulerAttributesInRange: NSMakeRange(NSUIntegerMax, 1)]; }) isEqual: NSRangeException]);
        // A range that starts inside the string and extends past its end is accepted.
        CHECK(caughtExceptionName(^{ [text fontAttributesInRange: NSMakeRange(2, len)]; }) == nil);
        CHECK([[text fontAttributesInRange: NSMakeRange(2, 20)] count] == 4);
        CHECK([[text rulerAttributesInRange: NSMakeRange(2, 20)] count] == 1);

        // Only the character attributes macOS reports are part of fontAttributesInRange:.
        NSMutableAttributedString *others = [[[NSMutableAttributedString alloc] initWithString: @"abc"] autorelease];
        [others addAttribute: NSToolTipAttributeName value: @"tip" range: NSMakeRange(0, 3)];
        [others addAttribute: NSCursorAttributeName value: @"cursor" range: NSMakeRange(0, 3)];
        [others addAttribute: NSSpellingStateAttributeName value: [NSNumber numberWithInt: 1] range: NSMakeRange(0, 3)];
        [others addAttribute: NSObliquenessAttributeName value: [NSNumber numberWithDouble: 0.2] range: NSMakeRange(0, 3)];
        NSDictionary *otherAttrs = [others fontAttributesInRange: NSMakeRange(0, 3)];
        CHECK([otherAttrs count] == 1 && [otherAttrs objectForKey: NSObliquenessAttributeName] != nil);
    }
    if (g_failures) {
        printf("%d failure(s)\n", g_failures);
        return 1;
    }
    printf("ok\n");
    return 0;
}
