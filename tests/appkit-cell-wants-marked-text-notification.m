// CFLAGS: -framework AppKit -fobjc-arc
// NSTextFieldCell (and so NSSearchFieldCell) responds to -setWantsNotificationForMarkedText:, declared in the public
// AppKit header; Dictionary.app calls it while loading its nib. Copying and archiving a cell with the flag set must
// keep working. Needs no display.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expect(BOOL ok, NSString *what)
{
    printf("%s: %s\n", ok ? "PASS" : "FAIL", [what UTF8String]);
    failures += !ok;
}

int main(void)
{
    @autoreleasepool {
        setvbuf(stdout, NULL, _IONBF, 0);
        SEL sel = @selector(setWantsNotificationForMarkedText:);
        expect([NSTextFieldCell instancesRespondToSelector: sel], @"NSTextFieldCell responds");
        expect([NSSearchFieldCell instancesRespondToSelector: sel], @"NSSearchFieldCell responds");

        NSSearchFieldCell *cell = [[NSSearchFieldCell alloc] initTextCell: @"x"];
        [cell setWantsNotificationForMarkedText: YES];
        [cell setWantsNotificationForMarkedText: NO];
        NSSearchFieldCell *copy = [cell copy];
        expect([[copy stringValue] isEqual: @"x"], @"copy after the setter keeps the cell intact");
        NSData *data = [NSKeyedArchiver archivedDataWithRootObject: cell requiringSecureCoding: NO error: NULL];
        expect(data != nil, @"keyed archive after the setter works");

        printf(failures ? "FAILED %d\n" : "ALL PASSED\n", failures);
    }
    return failures != 0;
}
