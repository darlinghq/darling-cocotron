// A nib's custom view of a custom class takes the attributes of the archive: the identifier (also over one the class
// gave itself), hidden, the shadow, the next key view and the layer. Behaviour observed on macOS 26.7.3.
//
// The nib is compiled from appkit-nib-custom-view-attributes.xib (ibtool --minimum-deployment-target 10.13).
#import <Cocoa/Cocoa.h>
#include <stdio.h>

static int failures;

#define EXPECT(cond) do { if (!(cond)) { printf("FAIL line %d\n", __LINE__); failures++; } } while (0)

@interface MarkView : NSView
@end
@implementation MarkView
- (instancetype) initWithFrame: (NSRect) frame {
    self = [super initWithFrame: frame];
    self.identifier = @"own";
    return self;
}
@end

int main(int argc, char **argv) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSString *directory = argc > 1 ? [NSString stringWithUTF8String: argv[1]]
                                       : [[NSString stringWithUTF8String: argv[0]] stringByDeletingLastPathComponent];
        NSString *path = [directory stringByAppendingPathComponent: @"appkit-nib-custom-view-attributes.nib"];
        NSNib *nib = [[[NSNib alloc] initWithNibData: [NSData dataWithContentsOfFile: path] bundle: nil] autorelease];
        NSArray *objects = nil;
        EXPECT([nib instantiateWithOwner: NSApp topLevelObjects: &objects]);

        // told apart by where they are
        NSView *first = nil, *second = nil, *third = nil;
        for (id object in objects) {
            if (![object isKindOfClass: [NSView class]])
                continue;
            for (NSView *view in [object subviews]) {
                if (NSMinX([view frame]) == 10)
                    first = view;
                else if (NSMinX([view frame]) == 120)
                    second = view;
                else
                    third = view;
            }
        }
        EXPECT([first isKindOfClass: [MarkView class]] && second != nil && third != nil);

        EXPECT([[first identifier] isEqualToString: @"first"]);
        EXPECT([[second identifier] isEqualToString: @"second"]);
        EXPECT([first isHidden] && ![second isHidden]);
        EXPECT([[first shadow] shadowBlurRadius] == 3);
        EXPECT([second shadow] == nil);
        EXPECT([first nextKeyView] == second);
        EXPECT([second wantsLayer] && ![third wantsLayer]);
    }
    printf(failures ? "FAILED\n" : "PASS\n");
    return failures != 0;
}
