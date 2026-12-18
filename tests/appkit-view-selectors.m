// Copyright (C) 2026 Cristian Magherusan-Stanciu
//
// -[NSToolbarItem _view] (private), -[NSView backgroundColor] and -setBackgroundColor: (not in the public headers) and the public
// -[NSImageView symbolConfiguration] / -setSymbolConfiguration:. Observed on macOS 26.7.3 and checked by this test: a background color
// set on a plain view is returned (stored, not painted; default nil); an image view keeps a symbol configuration (copied) and answers
// nil before; a toolbar item created with an identifier answers nil for _view, and its own view once -setView: is called.
// Build: clang -fobjc-arc -framework AppKit appkit-view-selectors.m
// Not covered: drawing with the color or the configuration (neither is applied), an item placed in a toolbar.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { \
    fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

@interface NSToolbarItem (ViewUnderTest)
- (NSView *) _view;
@end
@interface NSView (BackgroundUnderTest)
- (NSColor *) backgroundColor;
- (void) setBackgroundColor: (NSColor *) color;
@end

int main(void) {
    @autoreleasepool {
        NSView *view = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 10, 10)];
        CHECK([view backgroundColor] == nil);
        [view setBackgroundColor:[NSColor redColor]];
        CHECK([[view backgroundColor] isEqual:[NSColor redColor]]);

        NSImageView *imageView = [[NSImageView alloc] initWithFrame:NSMakeRect(0, 0, 10, 10)];
        CHECK([imageView symbolConfiguration] == nil);
        NSImageSymbolConfiguration *configuration = [NSImageSymbolConfiguration configurationWithPointSize:14
                                                                                                    weight:NSFontWeightBold];
        [imageView setSymbolConfiguration:configuration];
        CHECK([[imageView symbolConfiguration] isEqual:configuration]);
        [imageView setSymbolConfiguration:nil];
        CHECK([imageView symbolConfiguration] == nil);

        NSToolbarItem *item = [[NSToolbarItem alloc] initWithItemIdentifier:@"test.item"];
        CHECK([item _view] == nil);
        [item setView:view];
        CHECK([item _view] == view);
    }
    puts(failures ? "FAIL" : "PASS");
    return failures != 0;
}
