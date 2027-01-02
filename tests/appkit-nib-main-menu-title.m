// A nib's main menu keeps the titles it was archived with, also that of the application menu item, which is shown
// with the application name. Checked on macOS 26.7.3.
//
// The nib is compiled from appkit-nib-main-menu-title.xib (ibtool --minimum-deployment-target 10.13).
// argv[1]: the directory of this file (a host path is accepted)

#import <AppKit/AppKit.h>
#include <stdio.h>
#include <unistd.h>

static int failures;
#define EXPECT(cond) do { if (!(cond)) { printf("FAIL line %d: %s\n", __LINE__, #cond); failures++; } } while (0)

int main(int argc, const char **argv) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    setvbuf(stdout, NULL, _IONBF, 0);
    [NSApplication sharedApplication];

    NSString *directory = argc > 1 ? [NSString stringWithUTF8String: argv[1]]
                                   : [[NSString stringWithUTF8String: __FILE__] stringByDeletingLastPathComponent];
    if (access([directory fileSystemRepresentation], R_OK) != 0)
        directory = [@"/Volumes/SystemRoot" stringByAppendingString: directory];
    NSString *path = [directory stringByAppendingPathComponent: @"appkit-nib-main-menu-title.nib"];
    NSNib *nib = [[[NSNib alloc] initWithNibData: [NSData dataWithContentsOfFile: path] bundle: nil] autorelease];
    NSArray *objects = nil;
    EXPECT(nib != nil && [nib instantiateWithOwner: NSApp topLevelObjects: &objects]);

    NSMenu *menu = [NSApp mainMenu];
    EXPECT([menu numberOfItems] == 2);
    if ([menu numberOfItems] == 2) {
        EXPECT([[[menu itemAtIndex: 0] title] isEqualToString: @"Nib App Item"]);
        EXPECT([[[[menu itemAtIndex: 0] submenu] title] isEqualToString: @"Nib App Submenu"]);
        EXPECT([[[menu itemAtIndex: 1] title] isEqualToString: @"Nib File"]);
        EXPECT([menu indexOfItemWithTitle: @"Nib App Item"] == 0);
    }

    if (failures == 0)
        puts("PASS");
    [pool drain];
    return failures != 0;
}
