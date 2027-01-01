#import <AppKit/AppKit.h>
#include <stdio.h>

// QUIRK test (inference tier): the private paragraph style properties SwiftUI sets are stored, survive copy,
// mutableCopy and -setParagraphStyle:, take part in isEqual: (each field on its own) and in keyed archiving.
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)
#define CHECK_ALL(s) CHECK((s).compositionLanguage == 7 && [s isFullyJustified] && (s).spansAllLines && (s).secondaryLineBreakMode == NSLineBreakByTruncatingTail)

@interface NSMutableParagraphStyle (Private)
@property NSInteger compositionLanguage;
@property(getter=isFullyJustified) BOOL fullyJustified;
@property BOOL spansAllLines;
@property NSLineBreakMode secondaryLineBreakMode;
@end
@interface NSParagraphStyle (PrivateRead)
@property (readonly) NSInteger compositionLanguage;
@property (readonly, getter=isFullyJustified) BOOL fullyJustified;
@property (readonly) BOOL spansAllLines;
@property (readonly) NSLineBreakMode secondaryLineBreakMode;
@end

int main(void) {
    int failures = 0;
    @autoreleasepool {
        NSMutableParagraphStyle *style = [[NSMutableParagraphStyle new] autorelease];
        CHECK(style.compositionLanguage == 0 && ![style isFullyJustified] && !style.spansAllLines && style.secondaryLineBreakMode == 0);
        NSParagraphStyle *plain = [[style copy] autorelease];
        style.compositionLanguage = 7; style.fullyJustified = YES; style.spansAllLines = YES; style.secondaryLineBreakMode = NSLineBreakByTruncatingTail;
        CHECK_ALL(style);
        NSParagraphStyle *frozen = [[style copy] autorelease];
        CHECK_ALL(frozen);
        CHECK(![frozen isEqual:plain] && [frozen isEqual:style]);

        // Each field alone must make two styles unequal.
        for (int field = 0; field < 4; field++) {
            NSMutableParagraphStyle *one = [[frozen mutableCopy] autorelease];
            switch (field) {
                case 0: one.compositionLanguage = 8; break;
                case 1: one.fullyJustified = NO; break;
                case 2: one.secondaryLineBreakMode = NSLineBreakByWordWrapping; break;
                case 3: one.spansAllLines = NO; break;
            }
            CHECK(![one isEqual:frozen] && ![frozen isEqual:one]);
        }

        NSMutableParagraphStyle *again = [[frozen mutableCopy] autorelease];
        CHECK_ALL(again);
        NSMutableParagraphStyle *set = [[NSMutableParagraphStyle new] autorelease];
        [set setParagraphStyle:frozen];
        CHECK_ALL(set);
        CHECK([set isEqual:frozen]);

        NSData *data = [NSKeyedArchiver archivedDataWithRootObject:frozen requiringSecureCoding:NO error:NULL];
        NSParagraphStyle *back = [NSKeyedUnarchiver unarchivedObjectOfClass:[NSParagraphStyle class] fromData:data error:NULL];
        CHECK(back != nil);
        // macOS writes the secondary line break mode and does not read it back
        CHECK(back.compositionLanguage == 7 && [back isFullyJustified] && back.spansAllLines && back.secondaryLineBreakMode == 0);
    }
    if (failures == 0) printf("PASS: paragraph style private properties\n");
    return failures ? 1 : 0;
}
