#import <AppKit/AppKit.h>
#include <stdio.h>

// NSAccessibilityCustomRotor and its result and search parameter objects (macOS 10.13) keep what they are given.
// QUIRK (inference): a new item result has the target range {NSNotFound, 0}; a rotor made from a label is of type
// Custom, one made from a type has an empty label; new search parameters have an empty filter string.
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

@interface Searcher : NSObject <NSAccessibilityCustomRotorItemSearchDelegate>
@end
@implementation Searcher
- (NSAccessibilityCustomRotorItemResult *)rotor:(NSAccessibilityCustomRotor *)rotor resultForSearchParameters:(NSAccessibilityCustomRotorSearchParameters *)parameters {
    return parameters.currentItem;
}
@end

int main(void) {
    int failures = 0;
    @autoreleasepool {
        Searcher *searcher = [[Searcher new] autorelease];
        NSAccessibilityCustomRotor *labeled = [[[NSAccessibilityCustomRotor alloc] initWithLabel:@"Issues" itemSearchDelegate:searcher] autorelease];
        CHECK(labeled.type == NSAccessibilityCustomRotorTypeCustom && [labeled.label isEqualToString:@"Issues"] && labeled.itemSearchDelegate == searcher);
        CHECK(labeled.itemLoadingDelegate == nil);
        labeled.label = @"Errors";
        labeled.type = NSAccessibilityCustomRotorTypeHeading;
        CHECK([labeled.label isEqualToString:@"Errors"] && labeled.type == NSAccessibilityCustomRotorTypeHeading);
        NSAccessibilityCustomRotor *typed = [[[NSAccessibilityCustomRotor alloc] initWithRotorType:NSAccessibilityCustomRotorTypeLink itemSearchDelegate:searcher] autorelease];
        CHECK(typed.type == NSAccessibilityCustomRotorTypeLink && [typed.label length] == 0);

        NSAccessibilityElement *element = [[NSAccessibilityElement new] autorelease];
        NSAccessibilityCustomRotorItemResult *result = [[[NSAccessibilityCustomRotorItemResult alloc] initWithTargetElement:element] autorelease];
        CHECK(result.targetElement == element && result.itemLoadingToken == nil && result.customLabel == nil);
        CHECK(result.targetRange.location == NSNotFound && result.targetRange.length == 0);
        result.targetRange = NSMakeRange(3, 4);
        result.customLabel = @"Third";
        CHECK(NSEqualRanges(result.targetRange, NSMakeRange(3, 4)) && [result.customLabel isEqualToString:@"Third"]);

        NSAccessibilityCustomRotorItemResult *loading = [[[NSAccessibilityCustomRotorItemResult alloc] initWithItemLoadingToken:(id)@"token" customLabel:@"Lazy"] autorelease];
        CHECK([(id)loading.itemLoadingToken isEqual:@"token"] && loading.targetElement == nil && [loading.customLabel isEqualToString:@"Lazy"]);

        NSAccessibilityCustomRotorSearchParameters *parameters = [[NSAccessibilityCustomRotorSearchParameters new] autorelease];
        CHECK(parameters.currentItem == nil && [parameters.filterString length] == 0 && parameters.searchDirection == NSAccessibilityCustomRotorSearchDirectionPrevious);
        parameters.currentItem = result;
        parameters.searchDirection = NSAccessibilityCustomRotorSearchDirectionNext;
        parameters.filterString = @"x";
        CHECK([searcher rotor:labeled resultForSearchParameters:parameters] == result);
        CHECK(parameters.searchDirection == NSAccessibilityCustomRotorSearchDirectionNext && [parameters.filterString isEqualToString:@"x"]);
    }
    // the delegate and the target element are weak
    NSAccessibilityCustomRotor *rotor;
    NSAccessibilityCustomRotorItemResult *item;
    @autoreleasepool {
        Searcher *temporary = [Searcher new];
        NSAccessibilityElement *element = [NSAccessibilityElement new];
        rotor = [[NSAccessibilityCustomRotor alloc] initWithLabel:@"w" itemSearchDelegate:temporary];
        item = [[NSAccessibilityCustomRotorItemResult alloc] initWithTargetElement:element];
        CHECK(rotor.itemSearchDelegate == temporary && item.targetElement == element);
        [temporary release]; [element release];
    }
    CHECK(rotor.itemSearchDelegate == nil && item.targetElement == nil);
    [rotor release]; [item release];
    // a delegate given to either initializer is weak as well
    NSAccessibilityCustomRotor *labeledRotor, *typedRotor;
    @autoreleasepool {
        Searcher *first = [Searcher new], *second = [Searcher new];
        labeledRotor = [[NSAccessibilityCustomRotor alloc] initWithLabel:@"a" itemSearchDelegate:first];
        typedRotor = [[NSAccessibilityCustomRotor alloc] initWithRotorType:NSAccessibilityCustomRotorTypeLink itemSearchDelegate:second];
        CHECK(labeledRotor.itemSearchDelegate == first && typedRotor.itemSearchDelegate == second);
        [first release]; [second release];
    }
    CHECK(labeledRotor.itemSearchDelegate == nil && typedRotor.itemSearchDelegate == nil);
    [labeledRotor release]; [typedRotor release];
    if (failures == 0) printf("PASS: NSAccessibilityCustomRotor\n");
    return failures ? 1 : 0;
}
