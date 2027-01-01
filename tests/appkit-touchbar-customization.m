// The customization properties of NSTouchBar and their archiving.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures = 0;

#define CHECK(cond)                                                            \
    do {                                                                       \
        if (!(cond)) {                                                         \
            fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #cond);            \
            failures++;                                                        \
        }                                                                      \
    } while (0)

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSTouchBar *bar = [[[NSTouchBar alloc] init] autorelease];

        CHECK([bar customizationIdentifier] == nil);
        CHECK([bar customizationAllowedItemIdentifiers] != nil && [[bar customizationAllowedItemIdentifiers] count] == 0);
        CHECK([bar customizationRequiredItemIdentifiers] != nil &&
              [[bar customizationRequiredItemIdentifiers] count] == 0);
        CHECK([bar conformsToProtocol: @protocol(NSCoding)]);
        CHECK(![bar conformsToProtocol: @protocol(NSCopying)]);

        NSMutableArray *allowed = [NSMutableArray arrayWithObjects: @"a", @"b", nil];
        NSMutableArray *required = [NSMutableArray arrayWithObject: @"r"];
        NSMutableString *identifier = [NSMutableString stringWithString: @"my.bar"];
        [bar setCustomizationAllowedItemIdentifiers: allowed];
        [bar setCustomizationRequiredItemIdentifiers: required];
        [bar setCustomizationIdentifier: identifier];
        [allowed addObject: @"c"];
        [required addObject: @"c"];
        [identifier appendString: @".changed"];
        CHECK([[bar customizationAllowedItemIdentifiers] isEqual: (@[ @"a", @"b" ])]);
        CHECK([[bar customizationRequiredItemIdentifiers] isEqual: @[ @"r" ]]);
        CHECK([[bar customizationIdentifier] isEqual: @"my.bar"]);
        // Allowed and required items are not shown by themselves.
        CHECK([[bar itemIdentifiers] count] == 0);
        [bar setDefaultItemIdentifiers: @[ @"a" ]];
        CHECK([[bar itemIdentifiers] isEqual: @[ @"a" ]]);

        NSData *data = [NSKeyedArchiver archivedDataWithRootObject: bar requiringSecureCoding: NO error: NULL];
        NSDictionary *plist = [NSPropertyListSerialization propertyListWithData: data
                                                                        options: 0
                                                                         format: NULL
                                                                          error: NULL];
        NSDictionary *root = [[plist objectForKey: @"$objects"] objectAtIndex: 1];
        CHECK([root objectForKey: @"NSTouchBarCustomizationIdentifier"] != nil);
        CHECK([root objectForKey: @"NSTouchBarCustomizationAllowedItemIdentifiers"] != nil);
        CHECK([root objectForKey: @"NSTouchBarCustomizationRequiredItemIdentifiers"] != nil);
        CHECK([root objectForKey: @"NSTouchBarDefaultItemIdentifiers"] != nil);

        NSKeyedUnarchiver *unarchiver =
                [[[NSKeyedUnarchiver alloc] initForReadingFromData: data error: NULL] autorelease];
        [unarchiver setRequiresSecureCoding: NO];
        NSTouchBar *decoded = [unarchiver decodeObjectForKey: NSKeyedArchiveRootObjectKey];
        CHECK([[decoded customizationIdentifier] isEqual: @"my.bar"]);
        CHECK([[decoded customizationAllowedItemIdentifiers] isEqual: (@[ @"a", @"b" ])]);
        CHECK([[decoded customizationRequiredItemIdentifiers] isEqual: @[ @"r" ]]);
        CHECK([[decoded defaultItemIdentifiers] isEqual: @[ @"a" ]]);
        CHECK([[decoded itemIdentifiers] isEqual: @[ @"a" ]]);

        [bar setCustomizationAllowedItemIdentifiers: nil];
        [bar setCustomizationRequiredItemIdentifiers: nil];
        [bar setCustomizationIdentifier: nil];
        CHECK([bar customizationAllowedItemIdentifiers] != nil && [[bar customizationAllowedItemIdentifiers] count] == 0);
        CHECK([bar customizationRequiredItemIdentifiers] == nil);
        CHECK([bar customizationIdentifier] == nil);
    }
    if (failures == 0)
        printf("PASS: appkit-touchbar-customization\n");
    return failures ? 1 : 0;
}
