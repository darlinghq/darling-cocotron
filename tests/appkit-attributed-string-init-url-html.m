// NSAttributedString -initWithHTML:documentAttributes:, -initWithHTML:baseURL:documentAttributes:,
// -initWithHTML:options:documentAttributes:, and -initWithURL:documentAttributes:.
// CFLAGS: -fno-objc-arc -framework Foundation -framework AppKit
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <unistd.h>

static int failures;

#define CHECK(cond, msg) do { if (!(cond)) { printf("FAIL %d: %s\n", __LINE__, msg); failures++; } } while (0)

@interface RecordingHTMLAttributedString : NSAttributedString
@end

static NSURL *recordedBaseURL;

@implementation RecordingHTMLAttributedString
- initWithHTML: (NSData *) html
       options: (NSDictionary *) options
documentAttributes: (NSDictionary **) attributes
{
    [recordedBaseURL release];
    recordedBaseURL = [[options objectForKey: NSBaseURLDocumentOption] retain];
    [self release];
    return [[NSAttributedString alloc] initWithHTML: html options: options documentAttributes: attributes];
}
@end

int main(void) {
    @autoreleasepool {
        NSData *htmlData = [@"<p>Hello <b>World</b></p>" dataUsingEncoding: NSUTF8StringEncoding];
        NSDictionary *attrs = nil;

        // initWithHTML:documentAttributes:
        NSAttributedString *s1 = [[[NSAttributedString alloc] initWithHTML: htmlData documentAttributes: &attrs] autorelease];
        CHECK(s1 != nil, "initWithHTML:documentAttributes: returns non-nil");
        CHECK([[s1 string] containsString: @"Hello"] && [[s1 string] containsString: @"World"],
              "initWithHTML: extracts text from HTML");
        CHECK([[attrs objectForKey: NSDocumentTypeDocumentAttribute] isEqual: NSHTMLTextDocumentType],
              "initWithHTML: reports NSHTMLTextDocumentType");

        // initWithHTML:baseURL:documentAttributes: forwards NSBaseURLDocumentOption
        attrs = nil;
        NSURL *baseURL = [NSURL URLWithString: @"https://example.com/"];
        NSAttributedString *s2 =
                [[[RecordingHTMLAttributedString alloc] initWithHTML: htmlData
                                                             baseURL: baseURL
                                                  documentAttributes: &attrs] autorelease];
        CHECK(s2 != nil && [[s2 string] containsString: @"World"],
              "initWithHTML:baseURL:documentAttributes: returns parsed HTML");
        CHECK([recordedBaseURL isEqual: baseURL],
              "initWithHTML:baseURL: forwards NSBaseURLDocumentOption");
        CHECK([[attrs objectForKey: NSDocumentTypeDocumentAttribute] isEqual: NSHTMLTextDocumentType],
              "initWithHTML:baseURL: reports NSHTMLTextDocumentType");
        [recordedBaseURL release];
        recordedBaseURL = nil;

        // initWithHTML:options:documentAttributes: forwards encoding and overrides document type
        const unsigned char latin1Bytes[] = { '<', 'p', '>', 'C', 'a', 'f', 0xE9, '<', '/', 'p', '>' };
        NSData *latin1Html = [NSData dataWithBytes: latin1Bytes length: sizeof(latin1Bytes)];

        NSDictionary *utf8Opts = [NSDictionary dictionaryWithObject: [NSNumber numberWithUnsignedInteger: NSUTF8StringEncoding]
                                                             forKey: NSCharacterEncodingDocumentOption];
        NSAttributedString *badUtf8 = [[[NSAttributedString alloc] initWithHTML: latin1Html
                                                                        options: utf8Opts
                                                             documentAttributes: NULL] autorelease];
        CHECK(badUtf8 == nil, "initWithHTML:options: rejects invalid UTF-8 when UTF-8 explicitly requested");

        NSDictionary *latin1AndPlainOpts = [NSDictionary dictionaryWithObjectsAndKeys:
                [NSNumber numberWithUnsignedInteger: NSISOLatin1StringEncoding], NSCharacterEncodingDocumentOption,
                NSPlainTextDocumentType, NSDocumentTypeDocumentOption,
                nil];
        attrs = nil;
        NSAttributedString *s3 = [[[NSAttributedString alloc] initWithHTML: latin1Html
                                                                   options: latin1AndPlainOpts
                                                        documentAttributes: &attrs] autorelease];
        CHECK(s3 != nil && [[s3 string] containsString: @"Caf\u00E9"] && ![[s3 string] containsString: @"<p>"],
              "initWithHTML:options: honors Latin-1 encoding and strips HTML tags");
        CHECK([[attrs objectForKey: NSDocumentTypeDocumentAttribute] isEqual: NSHTMLTextDocumentType],
              "initWithHTML:options: forces NSHTMLTextDocumentType over conflicting option");

        // nil html returns nil cleanly
        CHECK([[[NSAttributedString alloc] initWithHTML: nil documentAttributes: NULL] autorelease] == nil,
              "nil html returns nil");
        CHECK([[[NSAttributedString alloc] initWithHTML: nil baseURL: baseURL documentAttributes: NULL] autorelease] == nil,
              "nil html with baseURL returns nil");
        CHECK([[[NSAttributedString alloc] initWithHTML: nil options: latin1AndPlainOpts documentAttributes: NULL] autorelease] == nil,
              "nil html with options returns nil");

        // initWithURL:documentAttributes: with plain text and RTF files
        NSString *tmpDir = NSTemporaryDirectory();
        NSString *txtPath = [tmpDir stringByAppendingPathComponent:
                [NSString stringWithFormat: @"attrstr-url-test-%d.txt", (int) getpid()]];
        NSString *rtfPath = [tmpDir stringByAppendingPathComponent:
                [NSString stringWithFormat: @"attrstr-url-test-%d.rtf", (int) getpid()]];
        @try {
            [@"Plain URL text" writeToFile: txtPath atomically: YES encoding: NSUTF8StringEncoding error: NULL];
            [@"{\\rtf1\\ansi Hello RTF}" writeToFile: rtfPath atomically: YES encoding: NSUTF8StringEncoding error: NULL];

            attrs = nil;
            NSAttributedString *u1 = [[[NSAttributedString alloc] initWithURL: [NSURL fileURLWithPath: txtPath]
                                                           documentAttributes: &attrs] autorelease];
            CHECK(u1 != nil && [[u1 string] isEqualToString: @"Plain URL text"],
                  "initWithURL: loads plain text file");
            CHECK([[attrs objectForKey: NSDocumentTypeDocumentAttribute] isEqual: NSPlainTextDocumentType],
                  "initWithURL: reports plain text doc type");

            attrs = nil;
            NSAttributedString *u2 = [[[NSAttributedString alloc] initWithURL: [NSURL fileURLWithPath: rtfPath]
                                                           documentAttributes: &attrs] autorelease];
            CHECK(u2 != nil && [[u2 string] containsString: @"Hello RTF"],
                  "initWithURL: loads RTF file");
            CHECK([[attrs objectForKey: NSDocumentTypeDocumentAttribute] isEqual: NSRTFTextDocumentType],
                  "initWithURL: reports RTF doc type");

            CHECK([[[NSAttributedString alloc] initWithURL: nil documentAttributes: NULL] autorelease] == nil,
                  "initWithURL:nil returns nil");
            CHECK([[[NSAttributedString alloc] initWithURL: [NSURL fileURLWithPath: @"/nonexistent/path/attrstr.txt"]
                                        documentAttributes: NULL] autorelease] == nil,
                  "initWithURL:missing file returns nil");
        } @finally {
            [[NSFileManager defaultManager] removeItemAtPath: txtPath error: NULL];
            [[NSFileManager defaultManager] removeItemAtPath: rtfPath error: NULL];
        }
    }
    printf(failures ? "FAIL appkit-attributed-string-init-url-html\n" : "PASS appkit-attributed-string-init-url-html\n");
    return failures != 0;
}
