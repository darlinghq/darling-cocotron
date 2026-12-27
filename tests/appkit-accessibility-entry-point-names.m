// The private functions that tell the actions and attributes of an accessibility element, and whether it is one.
// Also passes on macOS 26.7.3. Prints PASS, or the failures with a non-zero exit status.
#import <AppKit/AppKit.h>
#include <stdio.h>

extern NSArray *NSAccessibilityEntryPointActionNames(id element);
extern NSArray *NSAccessibilityEntryPointAttributeNames(id element);
extern BOOL NSAccessibilityEntryPointIsAccessibilityElement(id element);

static int failures;
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL line %d: %s\n", __LINE__, #__VA_ARGS__); failures++; } } while (0)

@interface OldElement : NSObject {
@public
    BOOL ignored;
}
@end
@implementation OldElement
- (NSArray *) accessibilityAttributeNames { return @[ @"AXRole", @"AXMine" ]; }
- (NSArray *) accessibilityActionNames { return @[ @"AXPress", @"AXMyAction" ]; }
- (BOOL) accessibilityIsIgnored { return ignored; }
@end

@interface NewElement : NSObject {
@public
    BOOL element;
}
@end
@implementation NewElement
- (BOOL) isAccessibilityElement { return element; }
- (NSString *) accessibilityRole { return NSAccessibilityButtonRole; }
- (NSString *) accessibilityLabel { return @"label"; }
- (BOOL) accessibilityPerformPress { return YES; }
- (BOOL) accessibilityPerformShowMenu { return YES; }
@end

@interface MixedElement : OldElement {
@public
    BOOL denies;
}
@end
@implementation MixedElement
- (BOOL) isAccessibilityElement { return NO; }
- (NSString *) accessibilityLabel { return @"label"; }
- (BOOL) accessibilityPerformPick { return YES; }
- (BOOL) isAccessibilitySelectorAllowed: (SEL) selector { return !denies; }
@end

@interface NilNames : NSObject
@end
@implementation NilNames
- (NSArray *) accessibilityAttributeNames { return nil; }
- (NSArray *) accessibilityActionNames { return nil; }
@end

@interface PressView : NSView
@end
@implementation PressView
- (BOOL) isAccessibilityElement { return YES; }
- (BOOL) accessibilityPerformPress { return YES; }
@end

static BOOL are(NSArray *names, NSArray *expected) {
    return names != nil && [names count] == [expected count] && [[NSSet setWithArray: names] isEqual: [NSSet setWithArray: expected]];
}

int main(void) {
    @autoreleasepool {
        CHECK(NSAccessibilityEntryPointActionNames(nil) == nil && NSAccessibilityEntryPointAttributeNames(nil) == nil);
        CHECK(!NSAccessibilityEntryPointIsAccessibilityElement(nil));
        for (id nothing in @[ [[NSObject new] autorelease], [[NilNames new] autorelease], @"text" ]) {
            CHECK(NSAccessibilityEntryPointActionNames(nothing) == nil);
            CHECK(are(NSAccessibilityEntryPointAttributeNames(nothing), @[]));
            CHECK(!NSAccessibilityEntryPointIsAccessibilityElement(nothing));
        }

        OldElement *old = [[OldElement new] autorelease];
        CHECK(are(NSAccessibilityEntryPointActionNames(old), @[ @"AXPress", @"AXMyAction" ]));
        CHECK(are(NSAccessibilityEntryPointAttributeNames(old), @[ @"AXRole", @"AXMine" ]));
        CHECK(NSAccessibilityEntryPointIsAccessibilityElement(old));
        old->ignored = YES;
        CHECK(!NSAccessibilityEntryPointIsAccessibilityElement(old));

        NewElement *modern = [[NewElement new] autorelease];
        CHECK(are(NSAccessibilityEntryPointActionNames(modern), @[ @"AXPress", @"AXShowMenu" ]));
        CHECK(are(NSAccessibilityEntryPointAttributeNames(modern), @[ @"AXRole", @"AXDescription" ]));
        CHECK(!NSAccessibilityEntryPointIsAccessibilityElement(modern));
        modern->element = YES;
        CHECK(NSAccessibilityEntryPointIsAccessibilityElement(modern));

        MixedElement *mixed = [[MixedElement new] autorelease];
        CHECK(are(NSAccessibilityEntryPointActionNames(mixed), @[ @"AXPress", @"AXMyAction", @"AXPick" ]));
        CHECK(are(NSAccessibilityEntryPointAttributeNames(mixed), @[ @"AXRole", @"AXMine", @"AXDescription" ]));
        CHECK(!NSAccessibilityEntryPointIsAccessibilityElement(mixed));
        mixed->denies = YES;
        CHECK(are(NSAccessibilityEntryPointActionNames(mixed), @[ @"AXMyAction" ]));
        CHECK(are(NSAccessibilityEntryPointAttributeNames(mixed), @[ @"AXMine" ]));
        CHECK(NSAccessibilityEntryPointIsAccessibilityElement(mixed)); // the old method answers

        [NSApplication sharedApplication];
        NSView *view = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)] autorelease];
        CHECK(are(NSAccessibilityEntryPointActionNames(view), @[]));
        NSArray *names = NSAccessibilityEntryPointAttributeNames(view);
        CHECK([names containsObject: NSAccessibilityChildrenAttribute]);
        CHECK([[NSSet setWithArray: names] count] == [names count]); // both kinds of methods, each name once
        CHECK(!NSAccessibilityEntryPointIsAccessibilityElement(view));
        view = [[[PressView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)] autorelease];
        CHECK(are(NSAccessibilityEntryPointActionNames(view), @[ @"AXPress" ]));
        CHECK(NSAccessibilityEntryPointIsAccessibilityElement(view));

        CHECK([NSClassFromString(@"NSBehindWindowVibrancyKillingView") superclass] == [NSView class]);
    }
    puts(failures ? "FAILED" : "PASS");
    return failures != 0;
}
