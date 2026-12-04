#import <AppKit/AppKit.h>
#include <stdio.h>

// NSButtonTouchBarItem (macOS 10.15): the three constructors fill title, image, target and action; every property
// reads back what was set; the target is weak (nil once it is released). QUIRK (black-box observation on macOS 26.7.3):
// defaults the header leaves open (enabled, empty title, an empty customization label that does not follow the title,
// nil stored as an empty string).
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

@interface Target : NSObject
- (void)go:(id)sender;
@end
@implementation Target
- (void)go:(id)sender {}
@end

int main(void) {
    int failures = 0;
    @autoreleasepool {
        Target *target = [[Target new] autorelease];
        NSImage *image = [[[NSImage alloc] initWithSize:NSMakeSize(4, 4)] autorelease];

        NSButtonTouchBarItem *item = [NSButtonTouchBarItem buttonTouchBarItemWithIdentifier:@"one" title:@"Run" target:target action:@selector(go:)];
        CHECK([item isKindOfClass:[NSTouchBarItem class]]);
        CHECK([item.identifier isEqualToString:@"one"]);
        CHECK([item.title isEqualToString:@"Run"] && item.image == nil && item.target == target && item.action == @selector(go:));
        CHECK(item.enabled && item.bezelColor == nil);
        CHECK([item.customizationLabel isEqualToString:@""]);

        NSButtonTouchBarItem *iconOnly = [NSButtonTouchBarItem buttonTouchBarItemWithIdentifier:@"two" image:image target:nil action:NULL];
        CHECK(iconOnly.image == image && [iconOnly.title length] == 0 && iconOnly.target == nil && iconOnly.action == NULL);

        NSButtonTouchBarItem *both = [NSButtonTouchBarItem buttonTouchBarItemWithIdentifier:@"three" title:@"Both" image:image target:target action:@selector(go:)];
        CHECK(both.image == image && [both.title isEqualToString:@"Both"]);

        NSColor *red = [NSColor redColor];
        item.bezelColor = red;
        item.enabled = NO;
        item.title = @"Stop";
        CHECK([item.bezelColor isEqual:red] && !item.enabled && [item.title isEqualToString:@"Stop"]);
        CHECK([item.customizationLabel isEqualToString:@""]);
        item.customizationLabel = @"Custom";
        CHECK([item.customizationLabel isEqualToString:@"Custom"]);
        item.customizationLabel = nil;
        CHECK([item.customizationLabel isEqualToString:@""]);
        item.title = nil;
        CHECK([item.title isEqualToString:@""]);
    }
    // the target is not retained and reads nil once released
    NSButtonTouchBarItem *weakItem = [NSButtonTouchBarItem buttonTouchBarItemWithIdentifier:@"w" title:@"W" target:nil action:NULL];
    @autoreleasepool {
        Target *temporary = [Target new];
        weakItem.target = temporary;
        CHECK(weakItem.target == temporary);
        [temporary release];
    }
    CHECK(weakItem.target == nil);
    if (failures == 0) printf("PASS: NSButtonTouchBarItem\n");
    return failures ? 1 : 0;
}
