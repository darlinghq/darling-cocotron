// Copyright (C) 2026 Darling Developers
//
// Xcode calls the private -[NSImage initWithISIcon:] (an IconServices ISIcon argument) to build menu images
// (darlinghq/darling#1733). The selector and the argument's -url and -type accessors were seen at run time.
// Darling has no ISIcon renderer, so the initializer uses the workspace icon of the icon's type, else of
// its existing file URL, else answers a blank non-empty image; it never raises. The mapping is our contract,
// not an observation of Apple's image.
#import <AppKit/AppKit.h>
#include <stdio.h>

@interface FakeIcon : NSObject {
    NSURL *_url;
    NSString *_type;
}
- (id) initWithURL: (NSURL *) url type: (NSString *) type;
- (NSURL *) url;
- (NSString *) type;
@end
@implementation FakeIcon
- (id) initWithURL: (NSURL *) url type: (NSString *) type { _url = url; _type = type; return self; }
- (NSURL *) url { return _url; }
- (NSString *) type { return _type; }
@end

@interface Bare : NSObject
@end
@implementation Bare
@end

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static NSImage *make(id icon) {
    @try {
        return [[NSImage alloc] performSelector: NSSelectorFromString(@"initWithISIcon:") withObject: icon];
    } @catch (id e) {
        fprintf(stderr, "FAIL: raised %s\n", [[e description] UTF8String]);
        failures++;
        return nil;
    }
}

static BOOL same(NSImage *a, NSImage *b) {
    return a == b || [[a TIFFRepresentation] isEqualToData: [b TIFFRepresentation]];
}

int main(void) {
    @autoreleasepool {
        NSWorkspace *workspace = [NSWorkspace sharedWorkspace];
        CHECK([NSImage instancesRespondToSelector: NSSelectorFromString(@"initWithISIcon:")]);

        NSURL *dir = [NSURL fileURLWithPath: @"/usr"];
        NSImage *typeWins = make([[FakeIcon alloc] initWithURL: dir type: @"public.plain-text"]);
        CHECK(typeWins != nil && same(typeWins, [workspace iconForFileType: @"public.plain-text"]));

        NSImage *fileOnly = make([[FakeIcon alloc] initWithURL: dir type: @""]);
        CHECK(fileOnly != nil && same(fileOnly, [workspace iconForFile: @"/usr"]));

        NSImage *http = make([[FakeIcon alloc] initWithURL: [NSURL URLWithString: @"http://example.com/"] type: nil]);
        CHECK(http != nil && [http size].width > 0 && !same(http, [workspace iconForFile: @"/usr"]));

        NSImage *byType = make([[FakeIcon alloc] initWithURL: nil type: @"public.plain-text"]);
        CHECK(byType != nil && same(byType, [workspace iconForFileType: @"public.plain-text"]));

        NSURL *missing = [NSURL fileURLWithPath: @"/nonexistent/darling-isicon"];
        NSImage *missingURL = make([[FakeIcon alloc] initWithURL: missing type: @"public.plain-text"]);
        CHECK(missingURL != nil && same(missingURL, [workspace iconForFileType: @"public.plain-text"]));

        NSImage *blank = make([[Bare alloc] init]);
        CHECK(blank != nil && [blank size].width > 0 && [blank size].height > 0);
        NSImage *none = make(nil);
        CHECK(none != nil && [none size].width > 0 && [none size].height > 0);
        NSImage *empty = make([[FakeIcon alloc] initWithURL: nil type: @""]);
        CHECK(empty != nil && [empty size].width > 0);
    }
    if (failures) return 1;
    printf("PASS\n");
    return 0;
}
