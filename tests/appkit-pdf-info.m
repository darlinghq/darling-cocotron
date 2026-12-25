// CFLAGS: -DDARLING=1 -framework Foundation -framework AppKit
// NSPDFInfo's members, copy and archive, and -[NSPrintInfo takeSettingsFromPDFInfo:]. What Apple's documentation
// does not say is marked GUESS. No display connection is needed.
#import <AppKit/AppKit.h>
#include <stdio.h>

#define EXPECT(cond, msg) do { if (!(cond)) { printf("FAIL: %s\n", msg); return 1; } } while (0)

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    // by name, so that a build without the class prints a FAIL line instead of failing to link
    Class infoClass = NSClassFromString(@"NSPDFInfo");
    EXPECT(infoClass != Nil, "NSPDFInfo exists");

    [[NSPrintInfo sharedPrintInfo] setOrientation: NSLandscapeOrientation];
    NSPDFInfo *turned = [[infoClass alloc] init];
    EXPECT(turned.orientation == NSPaperOrientationPortrait && NSEqualSizes(turned.paperSize, NSMakeSize(612, 792)),
           "QUIRK: a new info is portrait 612 x 792 when the shared print info is landscape");
    [[NSPrintInfo sharedPrintInfo] setOrientation: NSPortraitOrientation];

    NSPDFInfo *pdf = [[infoClass alloc] init];
    EXPECT(pdf.URL == nil && pdf.fileExtensionHidden && [pdf.tagNames count] == 0 &&
           pdf.orientation == NSPaperOrientationPortrait && [pdf.attributes count] == 0 &&
           NSEqualSizes(pdf.paperSize, NSMakeSize(612, 792)), "QUIRK: initial values");

    NSURL *url = [NSURL fileURLWithPath: @"/tmp/a.pdf"];
    pdf.URL = url;
    pdf.fileExtensionHidden = NO;
    pdf.tagNames = @[ @"red", @"work" ];
    pdf.orientation = NSPaperOrientationLandscape;
    pdf.paperSize = NSMakeSize(595, 842);
    [pdf.attributes setObject: @"v" forKey: @"k"];

    NSPDFInfo *copy = [pdf copy];
    [pdf.attributes setObject: @"w" forKey: @"k2"];
    EXPECT([copy.attributes isEqual: @{ @"k" : @"v" }], "GUESS: a copy has its own attributes");
    NSPDFInfo *others[] = {
        copy,
#ifdef DARLING
        // macOS 26.7.3 gives nil here
        [NSKeyedUnarchiver unarchiveObjectWithData: [NSKeyedArchiver archivedDataWithRootObject: copy]],
#endif
    };
    for (size_t i = 0; i < sizeof(others) / sizeof(others[0]); i++) {
        NSPDFInfo *other = others[i];
        EXPECT([other.URL isEqual: url] && !other.fileExtensionHidden && [other.tagNames isEqual: (@[ @"red", @"work" ])] &&
               other.orientation == NSPaperOrientationLandscape && NSEqualSizes(other.paperSize, NSMakeSize(595, 842)) &&
               [other.attributes isEqual: @{ @"k" : @"v" }], "a copy and an archive keep every property");
    }

    NSPrintInfo *print = [[NSPrintInfo alloc] init];
    [print takeSettingsFromPDFInfo: copy];
    NSDictionary *d = [print dictionary];
    EXPECT([print orientation] == NSLandscapeOrientation, "the print info takes the orientation");
#ifdef DARLING
    // On macOS an NSPrintInfo gives the paper as turned, 842x595; here it keeps it upright and turns it when printing.
    EXPECT(NSEqualSizes([print paperSize], NSMakeSize(595, 842)), "the print info takes the paper size");
#endif
    EXPECT([[d objectForKey: @"k"] isEqual: @"v"], "the print info takes the attributes");
    EXPECT([[print jobDisposition] isEqual: NSPrintSaveJob] && [[d objectForKey: NSPrintJobSavingURL] isEqual: url] &&
           [[d objectForKey: NSPrintSavePath] isEqual: @"/tmp/a.pdf"] &&
           [[d objectForKey: NSPrintJobSavingFileNameExtensionHidden] isEqual: @NO], "QUIRK: a file URL makes a save job");

#ifdef DARLING
    // macOS 26.7.3 raises NSInvalidArgumentException for an info without a URL; here the destination stays as it was.
    NSPrintInfo *unsaved = [[NSPrintInfo alloc] init];
    copy.URL = nil;
    [unsaved takeSettingsFromPDFInfo: copy];
    EXPECT([unsaved jobDisposition] == nil && [[unsaved dictionary] objectForKey: NSPrintSavePath] == nil,
           "without a URL the job's destination is left alone");

    // macOS answers NSPrintSpoolJob, which a new print info has there and not here.
    NSPrintInfo *remote = [[NSPrintInfo alloc] init];
    copy.URL = [NSURL URLWithString: @"https://example.com/a.pdf"];
    [remote takeSettingsFromPDFInfo: copy];
    EXPECT([remote jobDisposition] == nil && [[remote dictionary] objectForKey: NSPrintSavePath] == nil,
           "a URL that is not a file URL does not make a save job");
#endif

    [pool drain];
    printf("PASS: NSPDFInfo\n");
    return 0;
}
