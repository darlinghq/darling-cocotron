// Standalone AppKit regression: the layout guides a nib archives under a view (NSViewLayoutGuides) belong to that
// view once the nib is loaded, so the nib's constraints that name them take part in its layout.
// usage: appkit-nib-view-layout-guides DIRECTORY_CONTAINING_GuideView.nib
#import <AppKit/AppKit.h>
#include <stdio.h>

static int checks, failures;

static void expect(BOOL ok, const char *what) {
    checks++;
    if (!ok) {
        failures++;
        printf("FAIL: %s\n", what);
    }
}

int main(int argc, char **argv) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    if (argc != 2) {
        puts("usage: appkit-nib-view-layout-guides DIRECTORY");
        return 2;
    }
    [NSApplication sharedApplication];
    NSBundle *bundle = [NSBundle bundleWithPath: [NSString stringWithUTF8String: argv[1]]];
    NSNib *nib = [[[NSNib alloc] initWithNibNamed: @"GuideView" bundle: bundle] autorelease];
    NSArray *objects = nil;
    expect([nib instantiateWithOwner: nil topLevelObjects: &objects], "the nib loads");

    NSView *parent = nil;
    for (id object in objects)
        if ([object isKindOfClass: [NSView class]])
            parent = object;
    expect(parent != nil && [[parent subviews] count] == 1, "the nib's view and its subview");
    NSView *child = [[parent subviews] lastObject];

    NSArray *guides = [parent layoutGuides];
    NSLayoutGuide *guide = [guides count] == 1 ? [guides objectAtIndex: 0] : nil;
    expect(guide != nil, "the archived layout guide is one of the view's layout guides");
    expect([guide owningView] == parent, "the guide's owning view is the view it was archived under");
    expect([[guide identifier] isEqual: @"GuideIdentifier"], "the guide keeps its archived identifier");

    NSString *raised = nil;
    @try {
        [parent layoutSubtreeIfNeeded];
    } @catch (NSException *exception) {
        raised = [exception reason];
    }
    expect(raised == nil, "layout with constraints that name the guide does not raise");
    expect(NSEqualRects([guide frame], NSMakeRect(20, 0, 40, 100)), "the guide is placed by its constraints");
    expect(NSEqualRects([child frame], NSMakeRect(35, 45, 10, 10)), "the subview is centred on the guide");
    if (raised != nil)
        printf("raised: %s\n", [raised UTF8String]);

    printf("nib view layout guides checks=%d failures=%d\n", checks, failures);
    [pool release];
    return failures != 0;
}
