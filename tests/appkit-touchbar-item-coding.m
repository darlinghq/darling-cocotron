// Regression test for NSCoding support on NSTouchBarItem and NSCustomTouchBarItem.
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

@interface UnknownKeysTouchBarArchive : NSObject <NSCoding>
@end

@implementation UnknownKeysTouchBarArchive
- (instancetype) initWithCoder: (NSCoder *) coder {
    (void) coder;
    return [super init];
}
- (void) encodeWithCoder: (NSCoder *) coder {
    [coder encodeObject: @"opaque" forKey: @"NSUnknownPrivateKey"];
}
@end

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];

        CHECK([NSTouchBarItem instancesRespondToSelector: @selector(initWithCoder:)]);
        CHECK([NSTouchBarItem instancesRespondToSelector: @selector(encodeWithCoder:)]);
        CHECK([NSCustomTouchBarItem instancesRespondToSelector: @selector(initWithCoder:)]);
        CHECK([NSCustomTouchBarItem instancesRespondToSelector: @selector(encodeWithCoder:)]);

        // 1. Round-trip NSTouchBarItem inside an NSArray (as in nib NS.objects).
        NSTouchBarItem *baseItem = [[[NSTouchBarItem alloc] initWithIdentifier: @"item.base"] autorelease];
        [baseItem setVisibilityPriority: NSTouchBarItemPriorityHigh];
        CHECK([baseItem conformsToProtocol: @protocol(NSCoding)]);

        NSData *baseData = [NSKeyedArchiver archivedDataWithRootObject: @[ baseItem ]
                                                 requiringSecureCoding: NO
                                                                 error: NULL];
        CHECK(baseData != nil);
        NSArray *decodedBaseArr = nil;
        BOOL raised = NO;
        @try {
            NSKeyedUnarchiver *u = [[[NSKeyedUnarchiver alloc] initForReadingFromData: baseData error: NULL] autorelease];
            [u setRequiresSecureCoding: NO];
            decodedBaseArr = [u decodeObjectForKey: NSKeyedArchiveRootObjectKey];
            [u finishDecoding];
        } @catch (NSException *ex) {
            fprintf(stderr, "EXCEPTION base item: %s: %s\n", [[ex name] UTF8String], [[ex reason] UTF8String]);
            raised = YES;
        }
        CHECK(!raised);
        CHECK([decodedBaseArr count] == 1);
        NSTouchBarItem *decodedBase = [decodedBaseArr count] == 1 ? [decodedBaseArr objectAtIndex: 0] : nil;
        CHECK([decodedBase isKindOfClass: [NSTouchBarItem class]]);
        CHECK([[decodedBase identifier] isEqualToString: @"item.base"]);
        CHECK([decodedBase visibilityPriority] == NSTouchBarItemPriorityHigh);

        // 2. Round-trip NSCustomTouchBarItem with view and customizationLabel inside an NSArray.
        NSCustomTouchBarItem *customItem = [[[NSCustomTouchBarItem alloc] initWithIdentifier: @"item.custom"] autorelease];
        [customItem setVisibilityPriority: NSTouchBarItemPriorityLow];
        [customItem setCustomizationLabel: @"Custom Label"];
        NSButton *btn = [[[NSButton alloc] initWithFrame: NSMakeRect(0, 0, 80, 30)] autorelease];
        [btn setTitle: @"Action"];
        [customItem setView: btn];

        NSData *customData = [NSKeyedArchiver archivedDataWithRootObject: @[ customItem ]
                                                   requiringSecureCoding: NO
                                                                   error: NULL];
        CHECK(customData != nil);
        // The keys are stored as strings in a binary property list; this is the one macOS uses.
        CHECK([customData rangeOfData: [@"NSTouchBarItemCustomizationLabel" dataUsingEncoding: NSASCIIStringEncoding] options: 0 range: NSMakeRange(0, [customData length])].location != NSNotFound);
        NSArray *decodedCustomArr = nil;
        raised = NO;
        @try {
            NSKeyedUnarchiver *u = [[[NSKeyedUnarchiver alloc] initForReadingFromData: customData error: NULL] autorelease];
            [u setRequiresSecureCoding: NO];
            decodedCustomArr = [u decodeObjectForKey: NSKeyedArchiveRootObjectKey];
            [u finishDecoding];
        } @catch (NSException *ex) {
            fprintf(stderr, "EXCEPTION custom item: %s: %s\n", [[ex name] UTF8String], [[ex reason] UTF8String]);
            raised = YES;
        }
        CHECK(!raised);
        CHECK([decodedCustomArr count] == 1);
        NSCustomTouchBarItem *decodedCustom = [decodedCustomArr count] == 1 ? [decodedCustomArr objectAtIndex: 0] : nil;
        CHECK([decodedCustom isKindOfClass: [NSCustomTouchBarItem class]]);
        CHECK([[decodedCustom identifier] isEqualToString: @"item.custom"]);
        CHECK([decodedCustom visibilityPriority] == NSTouchBarItemPriorityLow);
        CHECK([[decodedCustom customizationLabel] isEqualToString: @"Custom Label"]);
        CHECK([[decodedCustom view] isKindOfClass: [NSButton class]]);
        CHECK([[(NSButton *) [decodedCustom view] title] isEqualToString: @"Action"]);

        // 3. Round-trip NSCustomTouchBarItem with default priority and nil view/customizationLabel.
        NSCustomTouchBarItem *minimalItem = [[[NSCustomTouchBarItem alloc] initWithIdentifier: @"item.minimal"] autorelease];
        NSData *minimalData = [NSKeyedArchiver archivedDataWithRootObject: @[ minimalItem ]
                                                    requiringSecureCoding: NO
                                                                    error: NULL];
        CHECK(minimalData != nil);
        NSArray *decodedMinimalArr = nil;
        raised = NO;
        @try {
            NSKeyedUnarchiver *u = [[[NSKeyedUnarchiver alloc] initForReadingFromData: minimalData error: NULL] autorelease];
            [u setRequiresSecureCoding: NO];
            decodedMinimalArr = [u decodeObjectForKey: NSKeyedArchiveRootObjectKey];
            [u finishDecoding];
        } @catch (NSException *ex) {
            fprintf(stderr, "EXCEPTION minimal item: %s: %s\n", [[ex name] UTF8String], [[ex reason] UTF8String]);
            raised = YES;
        }
        CHECK(!raised);
        CHECK([decodedMinimalArr count] == 1);
        NSCustomTouchBarItem *decodedMinimal = [decodedMinimalArr count] == 1 ? [decodedMinimalArr objectAtIndex: 0] : nil;
        CHECK([decodedMinimal isKindOfClass: [NSCustomTouchBarItem class]]);
        CHECK([[decodedMinimal identifier] isEqualToString: @"item.minimal"]);
        CHECK([decodedMinimal visibilityPriority] == NSTouchBarItemPriorityNormal);
        CHECK([decodedMinimal view] == nil);
        CHECK([decodedMinimal customizationLabel] == nil);

        // 4. Unarchive NSCustomTouchBarItem from an archive carrying only unknown nib keys
        // (simulating a nib archived with Apple private keys; must not return nil or raise).
        UnknownKeysTouchBarArchive *stubArchive = [[[UnknownKeysTouchBarArchive alloc] init] autorelease];
        NSData *unknownData = [NSKeyedArchiver archivedDataWithRootObject: @[ stubArchive ]
                                                    requiringSecureCoding: NO
                                                                    error: NULL];
        CHECK(unknownData != nil);
        NSArray *decodedUnknownArr = nil;
        raised = NO;
        @try {
            NSKeyedUnarchiver *u = [[[NSKeyedUnarchiver alloc] initForReadingFromData: unknownData error: NULL] autorelease];
            [u setRequiresSecureCoding: NO];
            [u setClass: [NSCustomTouchBarItem class] forClassName: @"UnknownKeysTouchBarArchive"];
            decodedUnknownArr = [u decodeObjectForKey: NSKeyedArchiveRootObjectKey];
            [u finishDecoding];
        } @catch (NSException *ex) {
            fprintf(stderr, "EXCEPTION unknown-keys item: %s: %s\n", [[ex name] UTF8String], [[ex reason] UTF8String]);
            raised = YES;
        }
        CHECK(!raised);
        CHECK([decodedUnknownArr count] == 1);
        NSCustomTouchBarItem *decodedUnknown = [decodedUnknownArr count] == 1 ? [decodedUnknownArr objectAtIndex: 0] : nil;
        CHECK([decodedUnknown isKindOfClass: [NSCustomTouchBarItem class]]);
        CHECK([decodedUnknown identifier] == nil);
        CHECK([decodedUnknown visibilityPriority] == NSTouchBarItemPriorityNormal);
        CHECK([decodedUnknown view] == nil);
        CHECK([decodedUnknown customizationLabel] == nil);
    }
    if (failures == 0)
        printf("PASS: appkit-touchbar-item-coding\n");
    return failures ? 1 : 0;
}
