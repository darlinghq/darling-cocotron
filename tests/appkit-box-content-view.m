// The content view of an NSBox is the one it was created with, or was given by -setContentView: or by the archive;
// views added to the box go into it. Behaviour observed on macOS 10.14.4 and 26.7.3.
//
// The nib is compiled from appkit-box-content-view.xib (ibtool --minimum-deployment-target 10.13): a custom view
// of the class NSBox with two subviews, and a box.
#import <Cocoa/Cocoa.h>
#include <stdio.h>

static int failures;

#define EXPECT(cond) do { if (!(cond)) { printf("FAIL line %d\n", __LINE__); failures++; } } while (0)

static NSView *makeView(void) {
    return [[[NSView alloc] initWithFrame: NSMakeRect(1, 2, 30, 40)] autorelease];
}

static NSBox *makeBox(void) {
    return [[[NSBox alloc] initWithFrame: NSMakeRect(0, 0, 400, 300)] autorelease];
}

static void testAddedViews(void) {
    NSBox *box = makeBox();
    NSView *content = [box contentView];
    EXPECT(content != nil && [content superview] == box && [[box subviews] containsObject: content]);

    NSView *first = makeView(), *second = makeView();
    [box addSubview: first];
    [box addSubview: second positioned: NSWindowBelow relativeTo: nil];
    EXPECT([box contentView] == content);
    EXPECT([first superview] == content);
    EXPECT([second superview] == content);
    [box setFrameSize: NSMakeSize(500, 400)];
    [box layoutSubtreeIfNeeded];
    EXPECT(NSEqualRects([first frame], NSMakeRect(1, 2, 30, 40)));

    // removing the content view leaves the box without one; added views then go nowhere
    [content removeFromSuperview];
    EXPECT([box contentView] == nil);
    NSView *third = makeView();
    [box addSubview: third];
    EXPECT([third superview] == nil && [box contentView] == nil);

    NSView *replacement = makeView();
    [box setContentView: replacement];
    EXPECT([box contentView] == replacement && [replacement superview] == box);
    [box setContentView: nil];
    EXPECT([box contentView] == nil && [replacement superview] == nil);
    [box addSubview: third];
    EXPECT([third superview] == nil && [box contentView] == nil);

    box = makeBox();
    content = [box contentView];
    [box setContentView: replacement];
    EXPECT([box contentView] == replacement && [content superview] == nil);

    [box setSubviews: [NSArray arrayWithObject: third]];
    EXPECT([box contentView] == nil);
    EXPECT([[box subviews] containsObject: third]);
}

static void testArchive(void) {
    NSBox *box = makeBox();
    NSData *data = [NSKeyedArchiver archivedDataWithRootObject: box];
    NSBox *copy = [NSKeyedUnarchiver unarchiveObjectWithData: data];
    EXPECT([copy contentView] != nil && [[copy contentView] superview] == copy);

    // without the key of the content view there is none, whatever subviews the box has
    NSMutableDictionary *plist = [NSPropertyListSerialization propertyListWithData: data
                                          options: NSPropertyListMutableContainers format: NULL error: NULL];
    int removed = 0;
    for (id object in [plist objectForKey: @"$objects"]) {
        if ([object isKindOfClass: [NSDictionary class]] && [object objectForKey: @"NSContentView"] != nil) {
            [object removeObjectForKey: @"NSContentView"];
            removed++;
        }
    }
    EXPECT(removed == 1);
    data = [NSPropertyListSerialization dataWithPropertyList: plist format: NSPropertyListBinaryFormat_v1_0
                                                     options: 0 error: NULL];
    copy = [NSKeyedUnarchiver unarchiveObjectWithData: data];
    EXPECT(copy != nil && [copy contentView] == nil);
}

// found by width, as the nib's views carry no other mark
static NSView *find(NSView *view, CGFloat width) {
    for (NSView *subview in [view subviews]) {
        if (NSWidth([subview frame]) == width)
            return subview;
        NSView *found = find(subview, width);
        if (found != nil)
            return found;
    }
    return nil;
}

static void testNib(const char *directory) {
    NSString *path = [[NSString stringWithUTF8String: directory]
            stringByAppendingPathComponent: @"appkit-box-content-view.nib"];
    NSNib *nib = [[[NSNib alloc] initWithNibData: [NSData dataWithContentsOfFile: path] bundle: nil] autorelease];
    NSArray *objects = nil;
    EXPECT([nib instantiateWithOwner: NSApp topLevelObjects: &objects]);

    NSView *top = nil;
    for (id object in objects) {
        if ([object isKindOfClass: [NSView class]])
            top = object;
    }

    // the custom view is 200 wide and its two subviews 50 and 60; the box is 170 wide and its subview 30
    NSBox *custom = (NSBox *) find(top, 200);
    EXPECT([custom isKindOfClass: [NSBox class]]);
    NSView *first = find(top, 50), *second = find(top, 60);
    EXPECT(first != nil && second != nil);
    EXPECT([custom contentView] != nil && [first superview] == [custom contentView]);
    EXPECT([second superview] == [custom contentView]);
    EXPECT(NSEqualRects([first frame], NSMakeRect(7, 100, 50, 20)));
    EXPECT(NSEqualRects([second frame], NSMakeRect(7, 10, 60, 30)));

    NSBox *box = (NSBox *) find(top, 170);
    EXPECT([box isKindOfClass: [NSBox class]]);
    EXPECT([box contentView] != nil && [find(top, 30) superview] == [box contentView]);
}

int main(int argc, char **argv) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        testAddedViews();
        testArchive();
        char *slash = strrchr(argv[0], '/');
        testNib(argc > 1 ? argv[1] : (slash ? [[[NSString stringWithUTF8String: argv[0]]
                stringByDeletingLastPathComponent] UTF8String] : "."));
    }
    printf(failures ? "FAILED\n" : "PASS\n");
    return failures != 0;
}
