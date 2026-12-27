// CFLAGS: -framework CoreText -framework Foundation
// The weight trait and the bold trait that a font file's OS/2 usWeightClass gives, the same for the descriptor and for
// its font, and the traits of a descriptor that only names a font. The values are those of macOS 26.7.3, where this
// program passes too.
#import <CoreText/CoreText.h>
#import <Foundation/Foundation.h>
#include <math.h>
#include <stdio.h>

static int failures;
static NSString *originalName;

static unsigned int big16(const uint8_t *p)
{
    return p[0] << 8 | p[1];
}

static unsigned int big32(const uint8_t *p)
{
    return big16(p) << 16 | big16(p + 2);
}

// The offset of a table in an sfnt file of one face, 0 if it has none.
static unsigned int tableOffset(NSData *data, const char *tag)
{
    const uint8_t *bytes = [data bytes];
    for (unsigned int i = 0; i < big16(bytes + 4); i++) {
        const uint8_t *record = bytes + 12 + 16 * i;
        if (memcmp(record, tag, 4) == 0)
            return big32(record + 8);
    }
    return 0;
}

// An installed upright regular face in a file of its own, without variations: of a plain family, whose weight comes
// from the file on macOS too.
static NSData *regularFontFile(void)
{
    CTFontCollectionRef collection = CTFontCollectionCreateFromAvailableFonts(NULL);
    NSArray *faces = [(NSArray *) CTFontCollectionCreateMatchingFontDescriptors(collection) autorelease];
    CFRelease(collection);
    for (id face in faces) {
        NSURL *url = [(NSURL *) CTFontDescriptorCopyAttribute((CTFontDescriptorRef) face, kCTFontURLAttribute) autorelease];
        NSArray *plain = [NSArray arrayWithObjects: @"Arial.ttf", @"LiberationSans-Regular.ttf", @"DejaVuSans.ttf", nil];
        NSData *data = [plain containsObject: [url lastPathComponent]] ? [NSData dataWithContentsOfURL: url] : nil;
        const uint8_t *bytes = [data bytes];
        if ([data length] < 12 || (big32(bytes) != 0x00010000 && big32(bytes) != 'OTTO') || tableOffset(data, "fvar") != 0)
            continue;
        unsigned int os2 = tableOffset(data, "OS/2");
        // fsSelection: neither italic nor bold
        if (os2 != 0 && big16(bytes + os2 + 4) == 400 && (big16(bytes + os2 + 62) & 0x21) == 0) {
            originalName = [(NSString *) CTFontDescriptorCopyAttribute((CTFontDescriptorRef) face,
                                                                      kCTFontNameAttribute) autorelease];
            return data;
        }
    }
    return nil;
}

// A copy with another usWeightClass and another PostScript name, so that no installed face has it.
static NSString *writeCopy(NSData *original, unsigned int weightClass)
{
    NSMutableData *data = [NSMutableData dataWithData: original];
    uint8_t *bytes = [data mutableBytes];
    unsigned int os2 = tableOffset(data, "OS/2"), name = tableOffset(data, "name");
    bytes[os2 + 4] = weightClass >> 8;
    bytes[os2 + 5] = weightClass & 0xff;
    const uint8_t *table = bytes + name;
    for (unsigned int i = 0; i < big16(table + 2); i++) {
        const uint8_t *record = table + 6 + 12 * i;
        unsigned int platform = big16(record), identifier = big16(record + 6);
        if (identifier != 1 && identifier != 4 && identifier != 6 && identifier != 16)
            continue;
        // the first letter; Windows names are UTF-16
        uint8_t *string = bytes + name + big16(table + 4) + big16(record + 10);
        string[platform == 1 ? 0 : 1] = 'A' + weightClass / 50;
    }
    NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:
                                                     [NSString stringWithFormat: @"weight-class-%u.ttf", weightClass]];
    [data writeToFile: path atomically: NO];
    return path;
}

static void expect(unsigned int weightClass, const char *what, NSDictionary *traits, double weight, BOOL bold)
{
    NSNumber *got = [traits objectForKey: (NSString *) kCTFontWeightTrait];
    BOOL gotBold = ([[traits objectForKey: (NSString *) kCTFontSymbolicTrait] unsignedIntValue] & kCTFontTraitBold) != 0;
    if (got != nil && fabs([got doubleValue] - weight) < 1e-6 && gotBold == bold)
        return;
    printf("FAIL: class %u, %s: weight %f bold %d, expected %f and %d\n", weightClass, what, [got doubleValue], gotBold,
           weight, bold);
    failures++;
}

int main(void)
{
    @autoreleasepool {
        static const struct {
            unsigned int weightClass;
            double weight;
            BOOL bold;
        } cases[] = {
            {100, -0.6, NO}, {200, -0.4, NO}, {300, -0.23, NO}, {350, -0.115, NO}, {400, 0, NO},
            {450, 0.1, NO}, {500, 0.2, NO}, {550, 0.25, YES}, {600, 0.3, YES}, {700, 0.4, YES},
            {800, 0.6, YES}, {900, 0.8, YES},
        };
        NSData *original = regularFontFile();
        if (original == nil) {
            printf("FAIL: no regular face in a file of its own\n");
            return 1;
        }
        for (unsigned int i = 0; i < sizeof(cases) / sizeof(cases[0]); i++) {
            NSString *path = writeCopy(original, cases[i].weightClass);
            NSArray *faces = [(NSArray *) CTFontManagerCreateFontDescriptorsFromURL(
                    (CFURLRef) [NSURL fileURLWithPath: path]) autorelease];
            if ([faces count] != 1) {
                printf("FAIL: class %u: %d faces\n", cases[i].weightClass, (int) [faces count]);
                failures++;
                continue;
            }
            CTFontRef font = CTFontCreateWithFontDescriptor((CTFontDescriptorRef) [faces objectAtIndex: 0], 12, NULL);
            expect(cases[i].weightClass, "font", [(NSDictionary *) CTFontCopyTraits(font) autorelease], cases[i].weight,
                   cases[i].bold);
            NSString *name = [(NSString *) CTFontCopyPostScriptName(font) autorelease];
            CFRelease(font);

            // the descriptor that the list of all fonts has for the registered file
            NSURL *url = [NSURL fileURLWithPath: path];
            CTFontManagerRegisterFontsForURL((CFURLRef) url, kCTFontManagerScopeProcess, NULL);
            CTFontCollectionRef collection = CTFontCollectionCreateFromAvailableFonts(NULL);
            NSArray *all = [(NSArray *) CTFontCollectionCreateMatchingFontDescriptors(collection) autorelease];
            CFRelease(collection);
            BOOL listed = NO;
            for (id face in all) {
                NSString *listedName = [(NSString *) CTFontDescriptorCopyAttribute((CTFontDescriptorRef) face,
                                                                                   kCTFontNameAttribute) autorelease];
                if (![listedName isEqualToString: name])
                    continue;
                listed = YES;
                expect(cases[i].weightClass, "descriptor",
                       [(NSDictionary *) CTFontDescriptorCopyAttribute((CTFontDescriptorRef) face,
                                                                       kCTFontTraitsAttribute) autorelease],
                       cases[i].weight, cases[i].bold);
                break;
            }
            if (!listed) {
                printf("FAIL: class %u: %s is not listed\n", cases[i].weightClass, [name UTF8String]);
                failures++;
            }
            CTFontManagerUnregisterFontsForURL((CFURLRef) url, kCTFontManagerScopeProcess, NULL);
            [[NSFileManager defaultManager] removeItemAtPath: path error: NULL];
        }

        CTFontDescriptorRef named = CTFontDescriptorCreateWithNameAndSize((CFStringRef) originalName, 12);
        expect(400, "descriptor with a name only",
               [(NSDictionary *) CTFontDescriptorCopyAttribute(named, kCTFontTraitsAttribute) autorelease], 0, NO);
        CFRelease(named);

        printf(failures ? "FAILED\n" : "PASS: weight traits\n");
    }
    return failures != 0;
}
