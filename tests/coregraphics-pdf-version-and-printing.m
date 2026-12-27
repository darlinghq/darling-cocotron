// CFLAGS: -fno-objc-arc -framework Foundation -framework CoreGraphics
// Tests CGPDFDocumentGetVersion (header, catalog /Version override rules, NULL
// handling) and CGPDFDocumentAllowsPrinting (matching CGPDFDocumentAllowsCopying
// because Onyx2D does not decrypt). Resolves both via dlsym so the test compiles
// and fails cleanly on a baseline without these exports.
#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>
#include <dlfcn.h>
#include <stdio.h>
#include <sys/resource.h>

static NSData *buildPDF(NSString *version, NSString *catalogExtra,
                        NSString *encryptEntry, NSString *extraObject)
{
    NSString *catalog = catalogExtra
        ? [NSString stringWithFormat:@"<< /Type /Catalog /Pages 2 0 R %@ >>", catalogExtra]
        : @"<< /Type /Catalog /Pages 2 0 R >>";
    NSMutableArray *objects = [NSMutableArray arrayWithObjects:
        catalog,
        @"<< /Type /Pages /Kids [] /Count 0 >>", nil];
    if (extraObject != nil) {
        [objects addObject:extraObject];
    }

    NSMutableData *data = [NSMutableData dataWithData:
        [[NSString stringWithFormat:@"%%PDF-%@\n", version] dataUsingEncoding:NSASCIIStringEncoding]];
    NSMutableArray *offsets = [NSMutableArray array];
    for (NSUInteger i = 0; i < [objects count]; i++) {
        [offsets addObject:[NSNumber numberWithUnsignedInteger:[data length]]];
        [data appendData:[[NSString stringWithFormat:@"%lu 0 obj\n%@\nendobj\n",
            (unsigned long)(i + 1), [objects objectAtIndex:i]]
            dataUsingEncoding:NSASCIIStringEncoding]];
    }
    NSUInteger xref = [data length];
    [data appendData:[[NSString stringWithFormat:@"xref\n0 %lu\n0000000000 65535 f \n",
        (unsigned long)([objects count] + 1)] dataUsingEncoding:NSASCIIStringEncoding]];
    for (NSNumber *offset in offsets) {
        [data appendData:[[NSString stringWithFormat:@"%010lu 00000 n \n",
            (unsigned long)[offset unsignedLongValue]] dataUsingEncoding:NSASCIIStringEncoding]];
    }
    [data appendData:[[NSString stringWithFormat:
        @"trailer\n<< /Size %lu /Root 1 0 R %@ >>\nstartxref\n%lu\n%%%%EOF\n",
        (unsigned long)([objects count] + 1),
        encryptEntry ? encryptEntry : @"",
        (unsigned long)xref] dataUsingEncoding:NSASCIIStringEncoding]];
    return data;
}

static CGPDFDocumentRef openPDF(NSData *data)
{
    CGDataProviderRef provider = CGDataProviderCreateWithCFData((CFDataRef)data);
    CGPDFDocumentRef doc = CGPDFDocumentCreateWithProvider(provider);
    CGDataProviderRelease(provider);
    return doc;
}

int main(void)
{
    struct rlimit rl = {0, 0};
    setrlimit(RLIMIT_CORE, &rl);

    void (*getVersion)(CGPDFDocumentRef, int *, int *) =
        dlsym(RTLD_DEFAULT, "CGPDFDocumentGetVersion");
    bool (*allowsPrinting)(CGPDFDocumentRef) =
        dlsym(RTLD_DEFAULT, "CGPDFDocumentAllowsPrinting");
    if (!getVersion) {
        printf("FAIL: CGPDFDocumentGetVersion is not exported\n");
        return 1;
    }
    if (!allowsPrinting) {
        printf("FAIL: CGPDFDocumentAllowsPrinting is not exported\n");
        return 1;
    }

    int failures = 0;
    @autoreleasepool {
        struct {
            const char *name;
            NSString *headerVer;
            NSString *catalogExtra;
            int expMajor;
            int expMinor;
        } verCases[] = {
            { "pdf-1.4", @"1.4", nil, 1, 4 },
            { "pdf-1.7", @"1.7", nil, 1, 7 },
            { "pdf-2.0", @"2.0", nil, 2, 0 },
            { "catalog-upgrades-1.4-to-1.7", @"1.4", @"/Version /1.7", 1, 7 },
            { "catalog-upgrades-1.7-to-2.0", @"1.7", @"/Version /2.0", 2, 0 },
            { "catalog-does-not-downgrade-1.4-to-1.2", @"1.4", @"/Version /1.2", 1, 4 },
            { "catalog-ignores-invalid-version", @"1.4", @"/Version /1.x", 1, 4 },
        };

        for (unsigned i = 0; i < sizeof(verCases) / sizeof(verCases[0]); i++) {
            NSData *data = buildPDF(verCases[i].headerVer, verCases[i].catalogExtra, nil, nil);
            CGPDFDocumentRef doc = openPDF(data);
            if (!doc) {
                printf("FAIL %s: document not created\n", verCases[i].name);
                failures++;
                continue;
            }
            int maj = -1, min = -1;
            getVersion(doc, &maj, &min);
            if (maj != verCases[i].expMajor || min != verCases[i].expMinor) {
                printf("FAIL %s: got %d.%d, expected %d.%d\n",
                    verCases[i].name, maj, min, verCases[i].expMajor, verCases[i].expMinor);
                failures++;
            }
            maj = -1;
            min = -1;
            getVersion(doc, &maj, NULL);
            getVersion(doc, NULL, &min);
            getVersion(doc, NULL, NULL);
            if (maj != verCases[i].expMajor || min != verCases[i].expMinor) {
                printf("FAIL %s: NULL out-pointer check got %d.%d\n", verCases[i].name, maj, min);
                failures++;
            }
            CGPDFDocumentRelease(doc);
        }

        int maj = -1, min = -1;
        getVersion(NULL, &maj, &min);
        getVersion(NULL, NULL, NULL);
        if (maj != 0 || min != 0) {
            printf("FAIL null-doc-version: got %d.%d, expected 0.0\n", maj, min);
            failures++;
        }

        // Regression test: a truncated %PDF- header without %%EOF must return NULL
        // without over-releasing an autoreleased O2PDFString version object.
        @autoreleasepool {
            NSData *truncated = [@"%PDF-1.4\ntruncated" dataUsingEncoding:NSASCIIStringEncoding];
            CGPDFDocumentRef badDoc = openPDF(truncated);
            if (badDoc != NULL) {
                printf("FAIL truncated-pdf: expected NULL document\n");
                CGPDFDocumentRelease(badDoc);
                failures++;
            }
        }

        NSString *standard = @"<< /Filter /Standard /V 1 /R 2 /Length 40 /P %d "
            "/O <0000000000000000000000000000000000000000000000000000000000000000> "
            "/U <0000000000000000000000000000000000000000000000000000000000000000> >>";
        struct {
            const char *name;
            NSString *trailer;
            NSString *object;
            bool allows;
        } printCases[] = {
            { "plain", nil, nil, true },
            { "direct-null", @"/Encrypt null", nil, true },
            { "indirect-null", @"/Encrypt 3 0 R", @"null", true },
            { "undefined-reference", @"/Encrypt 9 0 R", nil, true },
            { "encrypted-restricted", @"/Encrypt 3 0 R", [NSString stringWithFormat:standard, -3904], false },
            { "encrypted-permitted", @"/Encrypt 3 0 R", [NSString stringWithFormat:standard, -4], false },
            { "wrong-type", @"/Encrypt 3 0 R", @"42", false },
        };

        for (unsigned i = 0; i < sizeof(printCases) / sizeof(printCases[0]); i++) {
            NSData *data = buildPDF(@"1.4", nil, printCases[i].trailer, printCases[i].object);
            CGPDFDocumentRef doc = openPDF(data);
            if (!doc) {
                printf("FAIL %s: document not created\n", printCases[i].name);
                failures++;
                continue;
            }
            if (allowsPrinting(doc) != printCases[i].allows) {
                printf("FAIL %s: allowsPrinting %d, expected %d\n",
                    printCases[i].name, allowsPrinting(doc), printCases[i].allows);
                failures++;
            }
            CGPDFDocumentRelease(doc);
        }

        if (allowsPrinting(NULL) != false) {
            printf("FAIL null-doc-printing: expected false\n");
            failures++;
        }
    }

    printf(failures ? "FAILED %d\n" : "PASS: coregraphics-pdf-version-and-printing\n", failures);
    return failures != 0;
}
