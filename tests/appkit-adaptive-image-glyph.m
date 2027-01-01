/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// Build: clang -framework AppKit -framework Foundation -framework UniformTypeIdentifiers appkit-adaptive-image-glyph.m (the UTType check needs UniformTypeIdentifiers).
// NSAdaptiveImageGlyph keeps its bytes (GUESS: X28 did not print imageContent), reports the members observed on macOS 26.1 (probe X28), is copyable
// and survives a secure keyed archive round trip; NSAdaptiveImageGlyphAttributeName has the observed name. No window server needed.
#import <AppKit/AppKit.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#include <stdio.h>

static int failures;
static void expect(BOOL condition, const char *label)
{
    printf("%s %s\n", condition ? "PASS" : "FAIL", label);
    failures += !condition;
}

int main(void)
{
    @autoreleasepool {
        const unsigned char raw[] = {0, 0, 0, 0, 'h', 'e', 'i', 'c', 1, 2, 3};
        NSData *d = [NSData dataWithBytes:raw length:sizeof raw];
        NSAdaptiveImageGlyph *g = [[NSAdaptiveImageGlyph alloc] initWithImageContent:d];
        expect(g != nil, "init");
        expect([[g imageContent] isEqualToData:d], "imageContent round trip");
        expect([[g contentIdentifier] isEqualToString:@""], "contentIdentifier empty");
        expect([[g contentDescription] isEqualToString:@""], "contentDescription empty");
        UTType *type = [NSAdaptiveImageGlyph contentType];
        expect([type isKindOfClass:[UTType class]], "contentType is a UTType");
        expect([[type identifier] isEqualToString:@"public.heic"], "contentType is public.heic");
        NSAdaptiveImageGlyph *g2 = [[NSAdaptiveImageGlyph alloc] initWithImageContent:[NSData dataWithBytes:raw length:sizeof raw]];
        expect([g isEqual:g2] && [g hash] == [g2 hash], "same data: isEqual and equal hash");
        expect([g conformsToProtocol:@protocol(CTAdaptiveImageProviding)], "conforms to CTAdaptiveImageProviding");

        NSAdaptiveImageGlyph *c = [g copy];
        expect(c == g, "copy returns self");

        expect([NSAdaptiveImageGlyph supportsSecureCoding], "supportsSecureCoding");
        NSError *err = nil;
        NSData *arch = [NSKeyedArchiver archivedDataWithRootObject:g requiringSecureCoding:YES error:&err];
        expect(arch != nil, "secure archive");
        NSAdaptiveImageGlyph *r = arch ? [NSKeyedUnarchiver unarchivedObjectOfClass:[NSAdaptiveImageGlyph class] fromData:arch error:&err] : nil;
        expect(r != nil && [[r imageContent] isEqualToData:d], "secure unarchive keeps bytes");

        expect([NSAdaptiveImageGlyphAttributeName isEqualToString:@"CTAdaptiveImageProvider"], "attribute name");
        NSAttributedString *s = [NSAttributedString attributedStringWithAdaptiveImageGlyph:g attributes:@{}];
        expect([[s string] isEqualToString:@"\uFFFC"], "glyph string is U+FFFC");
        expect([s attribute:NSAdaptiveImageGlyphAttributeName atIndex:0 effectiveRange:NULL] == g,
               "glyph stored under the attribute name");
    }
    printf(failures ? "FAIL\n" : "PASS\n");
    return failures != 0;
}
