// NSMediaLibraryBrowserController: a shared instance exists, it is never
// visible, and its frame and media library options are plain stored values.
#import <AppKit/AppKit.h>
#include <stdlib.h>

static void expect(BOOL condition, NSString *message)
{
    if (!condition)
    {
        NSLog(@"FAIL: %@", message);
        exit(1);
    }
}

int main(void)
{
    @autoreleasepool
    {
        NSMediaLibraryBrowserController *controller = [NSMediaLibraryBrowserController sharedMediaLibraryBrowserController];
        expect(controller != nil, @"a shared controller exists");
        expect(controller == [NSMediaLibraryBrowserController sharedMediaLibraryBrowserController],
               @"the shared controller is one object");
        expect(![controller isVisible], @"the panel is not visible");

        NSRect frame = NSMakeRect(10, 20, 300, 400);
        controller.frame = frame;
        expect(NSEqualRects(controller.frame, frame), @"the frame is kept");

        controller.mediaLibraries = NSMediaLibraryAudio | NSMediaLibraryMovie;
        expect(controller.mediaLibraries == (NSMediaLibraryAudio | NSMediaLibraryMovie),
               @"the media libraries are kept");

        // The option values of the public SDK header.
        expect(NSMediaLibraryAudio == 1 && NSMediaLibraryImage == 2 && NSMediaLibraryMovie == 4,
               @"the media library option values");

        // visible is a read-write property: the setter exists.
        expect([controller respondsToSelector:@selector(setVisible:)], @"the controller has a visible setter");
        controller.visible = YES;
        expect(![controller isVisible], @"showing does not make a panel that does not exist visible");
        controller.visible = NO;
        expect(![controller isVisible], @"hiding leaves the panel invisible");

        [controller togglePanel:nil];
        expect(![controller isVisible], @"toggling does not show a panel that does not exist");
        NSLog(@"PASS: NSMediaLibraryBrowserController");
    }
    return 0;
}
