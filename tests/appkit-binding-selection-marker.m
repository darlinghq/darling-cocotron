// Built without ARC: clang -framework AppKit appkit-binding-selection-marker.m
// NSBindingSelectionMarker (public header NSKeyValueBinding.h:23-34): three shared markers that are also the
// NSMultipleValuesMarker, NSNoSelectionMarker and NSNotApplicableMarker globals, a placeholder table keyed by
// class and binding, and NSCopying answering the receiver. QUIRK (header silent): placeholders are per exact class.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int g_failures;
#define EXPECT(cond) do { \
        if (!(cond)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #cond); g_failures++; } \
    } while (0)

int main(void) {
    @autoreleasepool {
        Class markerClass = NSClassFromString(@"NSBindingSelectionMarker");
        EXPECT(markerClass != Nil);
        if (markerClass == Nil) {
            printf("FAIL: no NSBindingSelectionMarker class\n");
            return 1;
        }
        NSBindingSelectionMarker *multiple = NSBindingSelectionMarker.multipleValuesSelectionMarker;
        NSBindingSelectionMarker *none = NSBindingSelectionMarker.noSelectionMarker;
        NSBindingSelectionMarker *na = NSBindingSelectionMarker.notApplicableSelectionMarker;
        EXPECT(multiple && none && na && multiple != none && none != na && multiple != na);
        EXPECT(multiple == NSBindingSelectionMarker.multipleValuesSelectionMarker);
        EXPECT([multiple isKindOfClass: markerClass] && ![multiple isKindOfClass: [NSString class]]);
        EXPECT([multiple copy] == multiple && [na copyWithZone: NULL] == na);

        // The legacy globals are these objects, without any NSController being touched first.
        EXPECT(NSMultipleValuesMarker == multiple);
        EXPECT(NSNoSelectionMarker == none);
        EXPECT(NSNotApplicableMarker == na);
        EXPECT(NSIsControllerMarker(multiple) && NSIsControllerMarker(none) && NSIsControllerMarker(na));
        EXPECT(!NSIsControllerMarker(@"NSMultipleValuesMarker"));
        EXPECT([[[NSArrayController alloc] init] autorelease] != nil && NSNoSelectionMarker == none);

        Class field = [NSTextField class], button = [NSButton class];
        EXPECT([NSBindingSelectionMarker defaultPlaceholderForMarker: multiple onClass: field withBinding: NSValueBinding] == nil);
        [NSBindingSelectionMarker setDefaultPlaceholder: @"Many" forMarker: multiple onClass: field withBinding: NSValueBinding];
        [NSBindingSelectionMarker setDefaultPlaceholder: @"None" forMarker: none onClass: field withBinding: NSValueBinding];
        [NSBindingSelectionMarker setDefaultPlaceholder: @"Any" forMarker: nil onClass: field withBinding: NSValueBinding];
        [NSBindingSelectionMarker setDefaultPlaceholder: @"Btn" forMarker: multiple onClass: button withBinding: NSValueBinding];
        EXPECT([[NSBindingSelectionMarker defaultPlaceholderForMarker: multiple onClass: field withBinding: NSValueBinding] isEqual: @"Many"]);
        EXPECT([[NSBindingSelectionMarker defaultPlaceholderForMarker: none onClass: field withBinding: NSValueBinding] isEqual: @"None"]);
        EXPECT([[NSBindingSelectionMarker defaultPlaceholderForMarker: nil onClass: field withBinding: NSValueBinding] isEqual: @"Any"]);
        EXPECT([[NSBindingSelectionMarker defaultPlaceholderForMarker: multiple onClass: button withBinding: NSValueBinding] isEqual: @"Btn"]);
        EXPECT([NSBindingSelectionMarker defaultPlaceholderForMarker: na onClass: field withBinding: NSValueBinding] == nil);
        EXPECT([NSBindingSelectionMarker defaultPlaceholderForMarker: multiple onClass: field withBinding: NSTitleBinding] == nil);
        [NSBindingSelectionMarker setDefaultPlaceholder: nil forMarker: multiple onClass: field withBinding: NSValueBinding];
        EXPECT([NSBindingSelectionMarker defaultPlaceholderForMarker: multiple onClass: field withBinding: NSValueBinding] == nil);
        EXPECT([[NSBindingSelectionMarker defaultPlaceholderForMarker: none onClass: field withBinding: NSValueBinding] isEqual: @"None"]);

        BOOL raised = NO;
        @try {
            [NSBindingSelectionMarker setDefaultPlaceholder: @"x" forMarker: (id) @"NSNoSelectionMarker" onClass: field withBinding: NSValueBinding];
        } @catch (NSException *e) {
            raised = [[e name] isEqual: NSInvalidArgumentException];
        }
        EXPECT(raised);
    }
    if (g_failures == 0) printf("PASS: NSBindingSelectionMarker\n");
    return g_failures ? 1 : 0;
}
