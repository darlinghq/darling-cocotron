// Built without ARC: clang -framework AppKit appkit-binding-selection-marker.m
// NSBindingSelectionMarker (public header NSKeyValueBinding.h:23-34): three shared markers that are also the
// NSMultipleValuesMarker, NSNoSelectionMarker and NSNotApplicableMarker globals, a placeholder table keyed by
// class and binding, and NSCopying answering the receiver. Placeholders are found through the class chain (macOS 26.7.3).
#import <AppKit/AppKit.h>
#include <stdio.h>

static int g_failures;
#define EXPECT(cond) do { \
        if (!(cond)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #cond); g_failures++; } \
    } while (0)

@interface MarkerModel : NSObject {
    id _name;
    id _flag;
}
@property(strong) id name;
@property(strong) id flag;
@end
@implementation MarkerModel
@synthesize name = _name, flag = _flag;
@end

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

        // NSImageView has no built-in placeholders; NSTextField has them for NSValueBinding (see below).
        Class field = [NSImageView class], button = [NSButton class], text = [NSTextField class];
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

        // Black-box on macOS 26.7.3: NSTextField has built-in value placeholders, the table walks up the class chain,
        // a nil binding or a Nil class gives nil, and the markers describe themselves in capitals.
        EXPECT([[NSBindingSelectionMarker defaultPlaceholderForMarker: multiple onClass: text withBinding: NSValueBinding] isEqual: @"Multiple Values"]);
        EXPECT([[NSBindingSelectionMarker defaultPlaceholderForMarker: none onClass: text withBinding: NSValueBinding] isEqual: @"No Selection"]);
        EXPECT([[NSBindingSelectionMarker defaultPlaceholderForMarker: na onClass: text withBinding: NSValueBinding] isEqual: @"Not Applicable"]);
        EXPECT([NSBindingSelectionMarker defaultPlaceholderForMarker: multiple onClass: [NSControl class] withBinding: NSValueBinding] == nil);
        [NSBindingSelectionMarker setDefaultPlaceholder: @"Up" forMarker: multiple onClass: [NSControl class] withBinding: NSToolTipBinding];
        EXPECT([[NSBindingSelectionMarker defaultPlaceholderForMarker: multiple onClass: button withBinding: NSToolTipBinding] isEqual: @"Up"]);
        EXPECT([NSBindingSelectionMarker defaultPlaceholderForMarker: multiple onClass: [NSView class] withBinding: NSToolTipBinding] == nil);
        [NSBindingSelectionMarker setDefaultPlaceholder: nil forMarker: multiple onClass: [NSControl class] withBinding: NSToolTipBinding];
        EXPECT([NSBindingSelectionMarker defaultPlaceholderForMarker: multiple onClass: field withBinding: nil] == nil);
        EXPECT([NSBindingSelectionMarker defaultPlaceholderForMarker: multiple onClass: Nil withBinding: NSValueBinding] == nil);
        EXPECT([[multiple description] isEqual: @"<MULTIPLE VALUES MARKER>"] && [[none description] isEqual: @"<NO SELECTION MARKER>"] &&
               [[na description] isEqual: @"<NOT APPLICABLE MARKER>"]);

        BOOL raised = NO;
        @try {
            [NSBindingSelectionMarker setDefaultPlaceholder: @"x" forMarker: (id) @"NSNoSelectionMarker" onClass: field withBinding: NSValueBinding];
        } @catch (NSException *e) {
            raised = [[e name] isEqual: NSInvalidArgumentException];
        }
        EXPECT(raised);

        // A bound control shows the class-wide default when the binding has no placeholder option, and the option wins.
        [NSBindingSelectionMarker setDefaultPlaceholder: @"Many" forMarker: multiple onClass: text withBinding: NSValueBinding];
        [NSBindingSelectionMarker setDefaultPlaceholder: @"Nothing" forMarker: none onClass: text withBinding: NSValueBinding];
        [NSBindingSelectionMarker setDefaultPlaceholder: @"Empty" forMarker: nil onClass: text withBinding: NSValueBinding];
        MarkerModel *model = [[[MarkerModel alloc] init] autorelease];
        NSTextField *plain = [[[NSTextField alloc] initWithFrame: NSMakeRect(0, 0, 80, 20)] autorelease];
        [plain bind: NSValueBinding toObject: model withKeyPath: @"name" options: nil];
        EXPECT([[plain stringValue] isEqual: @"Empty"]);
        [model setName: NSMultipleValuesMarker];
        EXPECT([[plain stringValue] isEqual: @"Many"]);
        [model setName: NSNoSelectionMarker];
        EXPECT([[plain stringValue] isEqual: @"Nothing"]);
        [NSBindingSelectionMarker setDefaultPlaceholder: @"NA" forMarker: na onClass: text withBinding: NSValueBinding];
        [model setName: NSNotApplicableMarker];
        EXPECT([[plain stringValue] isEqual: @"NA"]);
        [plain unbind: NSValueBinding];
        NSTextField *withOption = [[[NSTextField alloc] initWithFrame: NSMakeRect(0, 0, 80, 20)] autorelease];
        [model setName: NSMultipleValuesMarker];
        [withOption bind: NSValueBinding toObject: model withKeyPath: @"name"
                 options: @{NSMultipleValuesPlaceholderBindingOption: @"Option"}];
        EXPECT([[withOption stringValue] isEqual: @"Option"]);
        [withOption unbind: NSValueBinding];
        [model setName: NSNotApplicableMarker];
        [withOption bind: NSValueBinding toObject: model withKeyPath: @"name"
                 options: @{NSNotApplicablePlaceholderBindingOption: @"NAOption"}];
        EXPECT([[withOption stringValue] isEqual: @"NAOption"]);
        [withOption unbind: NSValueBinding];
        NSButton *other = [[[NSButton alloc] initWithFrame: NSMakeRect(0, 0, 80, 20)] autorelease];
        [other bind: NSTitleBinding toObject: model withKeyPath: @"name" options: nil];
        EXPECT(![[other title] isEqual: @"Many"]);
        [other unbind: NSTitleBinding];
        [NSBindingSelectionMarker setDefaultPlaceholder: nil forMarker: multiple onClass: text withBinding: NSValueBinding];
        [NSBindingSelectionMarker setDefaultPlaceholder: nil forMarker: none onClass: text withBinding: NSValueBinding];
        [NSBindingSelectionMarker setDefaultPlaceholder: nil forMarker: nil onClass: text withBinding: NSValueBinding];
        [NSBindingSelectionMarker setDefaultPlaceholder: nil forMarker: na onClass: text withBinding: NSValueBinding];

        // Combined binders (hidden is the OR of hidden, hidden2): a not-applicable value counts as hidden.
        // QUIRK: inferred from the markers no longer being NSStrings, not documented.
        MarkerModel *one = [[[MarkerModel alloc] init] autorelease];
        MarkerModel *two = [[[MarkerModel alloc] init] autorelease];
        NSTextField *box = [[[NSTextField alloc] initWithFrame: NSMakeRect(0, 0, 20, 20)] autorelease];
        [one setFlag: @NO];
        [two setFlag: @NO];
        [box bind: NSHiddenBinding toObject: one withKeyPath: @"flag" options: nil];
        [box bind: @"hidden2" toObject: two withKeyPath: @"flag" options: nil];
        EXPECT(![box isHidden]);
        [one setFlag: NSNotApplicableMarker];
        EXPECT([box isHidden]);
        [one setFlag: @NO];
        EXPECT(![box isHidden]);
        [box unbind: NSHiddenBinding];
        [box unbind: @"hidden2"];
    }
    if (g_failures == 0) printf("PASS: NSBindingSelectionMarker\n");
    return g_failures ? 1 : 0;
}
