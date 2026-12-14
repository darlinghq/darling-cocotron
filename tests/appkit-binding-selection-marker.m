// Copyright (C) 2026 Lubos Dolezel

#import <AppKit/NSController.h>
#import <AppKit/NSKeyValueBinding.h>
#import <Foundation/NSAutoreleasePool.h>
#include <assert.h>
#include <stdio.h>

@interface MarkerTestBase : NSObject @end
@implementation MarkerTestBase @end
@interface MarkerTestChild : MarkerTestBase @end
@implementation MarkerTestChild @end

int main(void) {
    @autoreleasepool {
        NSBindingSelectionMarker *markers[] = {
            [NSBindingSelectionMarker noSelectionMarker],
            [NSBindingSelectionMarker multipleValuesSelectionMarker],
            [NSBindingSelectionMarker notApplicableSelectionMarker],
        };
        id legacy[] = {NSNoSelectionMarker, NSMultipleValuesMarker, NSNotApplicableMarker};
        NSString *descriptions[] = {@"<NO SELECTION MARKER>", @"<MULTIPLE VALUES MARKER>", @"<NOT APPLICABLE MARKER>"};
        for (unsigned index = 0; index < 3; index++) {
            NSBindingSelectionMarker *marker = markers[index];
            assert([marker isKindOfClass: [NSBindingSelectionMarker class]]);
            assert(marker == legacy[index] && NSIsControllerMarker(marker));
            assert(![marker isEqual: markers[(index + 1) % 3]]);
            assert([[marker description] isEqualToString: descriptions[index]]);
            assert([[marker debugDescription] isEqualToString: descriptions[index]]);
            id copy = [marker copy];
            assert(copy == marker);
            [copy release];
        }
        assert(!NSIsControllerMarker(nil) && !NSIsControllerMarker(@"NSNoSelectionMarker"));
        NSController *controller = [[NSController alloc] init];
        assert(NSNoSelectionMarker == markers[0]);
        [controller release];

        Class base = [MarkerTestBase class], child = [MarkerTestChild class];
        NSBindingSelectionMarker *marker = markers[0];
        NSBindingName binding = @"testBinding";
        assert([NSBindingSelectionMarker defaultPlaceholderForMarker: marker onClass: base withBinding: binding] == nil);
        [NSBindingSelectionMarker setDefaultPlaceholder: @"base" forMarker: marker onClass: base withBinding: binding];
        assert([[NSBindingSelectionMarker defaultPlaceholderForMarker: marker onClass: child withBinding: binding]
                isEqual: @"base"]);
        assert([NSBindingSelectionMarker defaultPlaceholderForMarker: markers[1] onClass: base withBinding: binding] == nil);
        assert([NSBindingSelectionMarker defaultPlaceholderForMarker: marker onClass: base withBinding: @"another"] == nil);
        assert([NSBindingSelectionMarker defaultPlaceholderForMarker: marker onClass: [NSObject class] withBinding: binding] == nil);
        [NSBindingSelectionMarker setDefaultPlaceholder: @"child" forMarker: marker onClass: child withBinding: binding];
        assert([[NSBindingSelectionMarker defaultPlaceholderForMarker: marker onClass: child withBinding: binding]
                isEqual: @"child"]);
        [NSBindingSelectionMarker setDefaultPlaceholder: nil forMarker: marker onClass: child withBinding: binding];
        assert([[NSBindingSelectionMarker defaultPlaceholderForMarker: marker onClass: child withBinding: binding]
                isEqual: @"base"]);
        [NSBindingSelectionMarker setDefaultPlaceholder: @"null" forMarker: nil onClass: base withBinding: binding];
        assert([[NSBindingSelectionMarker defaultPlaceholderForMarker: nil onClass: child withBinding: binding]
                isEqual: @"null"]);
        [NSBindingSelectionMarker setDefaultPlaceholder: nil forMarker: nil onClass: base withBinding: binding];
        [NSBindingSelectionMarker setDefaultPlaceholder: nil forMarker: marker onClass: base withBinding: binding];
        assert([NSBindingSelectionMarker defaultPlaceholderForMarker: marker onClass: child withBinding: binding] == nil);
    }
    puts("PASS AppKit selection marker identity, copy, and default placeholder lookup");
    return 0;
}
