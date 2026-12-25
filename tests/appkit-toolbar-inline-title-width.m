// CFLAGS: -framework AppKit -framework Foundation
// -[NSToolbar minimumInlineWindowTitleWidth] and its setter are private and undocumented; an application was seen
// to call the setter. GUESS from the name: a width, 0 until it is set. This pins Darling's behaviour: the value is
// stored for each toolbar and changes nothing else. Not covered: any effect on the layout, which does not use it.
#import <AppKit/AppKit.h>
#include <stdio.h>

@interface NSToolbar (InlineTitleWidth)
- (CGFloat)minimumInlineWindowTitleWidth;
- (void)setMinimumInlineWindowTitleWidth:(CGFloat)width;
@end

@interface TaggedToolbar : NSToolbar {
@public
    int tag;
}
@end
@implementation TaggedToolbar
@end

// Archived without any keys in place of a toolbar.
@interface EmptyArchive : NSObject <NSCoding>
@end
@implementation EmptyArchive
- (void)encodeWithCoder:(NSCoder *)coder {}
- (id)initWithCoder:(NSCoder *)coder { return [super init]; }
@end

static NSToolbar *decodedToolbar(void) {
    NSMutableData *data = [NSMutableData data];
    NSKeyedArchiver *archiver = [[[NSKeyedArchiver alloc] initForWritingWithMutableData:data] autorelease];
    [archiver encodeObject:[[[EmptyArchive alloc] init] autorelease] forKey:@"root"];
    [archiver finishEncoding];
    NSKeyedUnarchiver *unarchiver = [[[NSKeyedUnarchiver alloc] initForReadingWithData:data] autorelease];
    [unarchiver setClass:[NSToolbar class] forClassName:@"EmptyArchive"];
    return [unarchiver decodeObjectForKey:@"root"];
}

static int failures;
#define CHECK(c) do { if (!(c)) { \
    fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

int main(void) {
    @autoreleasepool {
        if (![NSToolbar instancesRespondToSelector:@selector(setMinimumInlineWindowTitleWidth:)]
            || ![NSToolbar instancesRespondToSelector:@selector(minimumInlineWindowTitleWidth)]) {
            fprintf(stderr, "FAIL: the accessors do not exist\n");
            return 1;
        }
        NSToolbar *first = [[[NSToolbar alloc] initWithIdentifier:@"first"] autorelease];
        CHECK([first minimumInlineWindowTitleWidth] == 0);
        [first setCenteredItemIdentifier:@"centered"];
        CGFloat ratio = [first preferredPrincipalItemWidthRatio];

        [first setMinimumInlineWindowTitleWidth:120.5];
        CHECK([first minimumInlineWindowTitleWidth] == 120.5);
        CHECK([[first centeredItemIdentifier] isEqualToString:@"centered"]);
        CHECK([first preferredPrincipalItemWidthRatio] == ratio);
        [first setPreferredPrincipalItemWidthRatio:0.5];
        CHECK([first minimumInlineWindowTitleWidth] == 120.5);

        // each toolbar has its own value, also while another one is set and freed
        NSToolbar *second = [[NSToolbar alloc] initWithIdentifier:@"second"];
        CHECK([second minimumInlineWindowTitleWidth] == 0);
        [second setMinimumInlineWindowTitleWidth:40.25];
        CHECK([second minimumInlineWindowTitleWidth] == 40.25);
        CHECK([first minimumInlineWindowTitleWidth] == 120.5);
        [second release];
        CHECK([first minimumInlineWindowTitleWidth] == 120.5);

        // the value and an instance variable of a subclass do not overlap
        TaggedToolbar *tagged = [[[TaggedToolbar alloc] initWithIdentifier:@"tagged"] autorelease];
        tagged->tag = 0x5a5a5a5a;
        CHECK([tagged minimumInlineWindowTitleWidth] == 0);
        [tagged setMinimumInlineWindowTitleWidth:60.75];
        CHECK(tagged->tag == 0x5a5a5a5a);
        tagged->tag = -1;
        CHECK([tagged minimumInlineWindowTitleWidth] == 60.75);

        NSToolbar *decoded = decodedToolbar();
        CHECK([decoded isKindOfClass:[NSToolbar class]]);
        CHECK([decoded minimumInlineWindowTitleWidth] == 0);
        [decoded setMinimumInlineWindowTitleWidth:80];
        CHECK([decoded minimumInlineWindowTitleWidth] == 80);

        [first setMinimumInlineWindowTitleWidth:0];
        CHECK([first minimumInlineWindowTitleWidth] == 0);
    }
    if (failures) return 1;
    printf("PASS: appkit-toolbar-inline-title-width\n");
    return 0;
}
