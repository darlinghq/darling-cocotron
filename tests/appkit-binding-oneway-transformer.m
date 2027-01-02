// CFLAGS: -fno-objc-arc -framework Foundation -framework AppKit
// Copyright (c) 2026 Darling Developers
//
// Cocoa Bindings: a one-way NSValueTransformer (+allowsReverseTransformation == NO)
// sets editable/enabled to NO when NSConditionallySetsEditableBindingOption or
// NSConditionallySetsEnabledBindingOption is YES, leaves them YES when the option
// is NO or the transformer allows reverse transformation, and works with built-in
// one-way transformers such as NSIsNotNilTransformerName.

#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

@interface OneWayModel : NSObject {
    id _value;
}
- (id) value;
- (void) setValue: (id) value;
@end

@implementation OneWayModel
- (void) dealloc {
    [_value release];
    [super dealloc];
}
- (id) value { return _value; }
- (void) setValue: (id) value {
    if (_value != value) {
        [_value release];
        _value = [value retain];
    }
}
@end

@interface TestOneWayTransformer : NSValueTransformer
@end
@implementation TestOneWayTransformer
+ (Class) transformedValueClass { return [NSString class]; }
+ (BOOL) allowsReverseTransformation { return NO; }
- (id) transformedValue: (id) value {
    return value != nil ? [NSString stringWithFormat: @"<%@>", value] : @"<nil>";
}
@end

@interface TestTwoWayTransformer : NSValueTransformer
@end
@implementation TestTwoWayTransformer
+ (Class) transformedValueClass { return [NSString class]; }
+ (BOOL) allowsReverseTransformation { return YES; }
- (id) transformedValue: (id) value { return [value uppercaseString]; }
- (id) reverseTransformedValue: (id) value { return [value lowercaseString]; }
@end

static OneWayModel *makeModel(void) {
    OneWayModel *m = [[[OneWayModel alloc] init] autorelease];
    [m setValue: @"hello"];
    return m;
}

static void testOneWayDisablesEditable(void) {
    OneWayModel *model = makeModel();
    NSDictionary *opts = [NSDictionary dictionaryWithObjectsAndKeys:
        [[[TestOneWayTransformer alloc] init] autorelease], NSValueTransformerBindingOption,
        [NSNumber numberWithBool: YES], NSConditionallySetsEditableBindingOption,
        nil];

    // NSTextField uses _NSTextFieldBinder (_NSCachingBinder).
    NSTextField *field = [[[NSTextField alloc] initWithFrame: NSMakeRect(0, 0, 120, 22)] autorelease];
    [field setEditable: YES];
    [field bind: @"value" toObject: model withKeyPath: @"value" options: opts];
    CHECK(![field isEditable]);
    [field unbind: @"value"];

    // NSTextFieldCell uses _NSKVOBinder.
    NSTextFieldCell *cell = [[[NSTextFieldCell alloc] initTextCell: @""] autorelease];
    [cell setEditable: YES];
    [cell bind: @"value" toObject: model withKeyPath: @"value" options: opts];
    CHECK(![cell isEditable]);
    [cell unbind: @"value"];
}

static void testOneWayDisablesEnabled(void) {
    OneWayModel *model = makeModel();
    NSDictionary *opts = [NSDictionary dictionaryWithObjectsAndKeys:
        [[[TestOneWayTransformer alloc] init] autorelease], NSValueTransformerBindingOption,
        [NSNumber numberWithBool: YES], NSConditionallySetsEnabledBindingOption,
        nil];

    // NSButton uses _NSKVOBinder; NSTextField uses _NSCachingBinder.
    NSButton *button = [[[NSButton alloc] initWithFrame: NSMakeRect(0, 0, 100, 24)] autorelease];
    [button setEnabled: YES];
    [button bind: @"value" toObject: model withKeyPath: @"value" options: opts];
    CHECK(![button isEnabled]);
    [button unbind: @"value"];

    NSTextField *field = [[[NSTextField alloc] initWithFrame: NSMakeRect(0, 0, 120, 22)] autorelease];
    [field setEnabled: YES];
    [field bind: @"value" toObject: model withKeyPath: @"value" options: opts];
    CHECK(![field isEnabled]);
    [field unbind: @"value"];
}

static void testExplicitOptionNoLeavesEditableAndEnabled(void) {
    OneWayModel *model = makeModel();
    NSDictionary *opts = [NSDictionary dictionaryWithObjectsAndKeys:
        [[[TestOneWayTransformer alloc] init] autorelease], NSValueTransformerBindingOption,
        [NSNumber numberWithBool: NO], NSConditionallySetsEditableBindingOption,
        [NSNumber numberWithBool: NO], NSConditionallySetsEnabledBindingOption,
        nil];

    NSTextField *field = [[[NSTextField alloc] initWithFrame: NSMakeRect(0, 0, 120, 22)] autorelease];
    [field setEditable: YES];
    [field setEnabled: YES];
    [field bind: @"value" toObject: model withKeyPath: @"value" options: opts];
    CHECK([field isEditable]);
    CHECK([field isEnabled]);
    [field unbind: @"value"];

    NSButton *button = [[[NSButton alloc] initWithFrame: NSMakeRect(0, 0, 100, 24)] autorelease];
    [button setEnabled: YES];
    [button bind: @"value" toObject: model withKeyPath: @"value" options: opts];
    CHECK([button isEnabled]);
    [button unbind: @"value"];
}

static void testTwoWayLeavesEditableAndEnabled(void) {
    OneWayModel *model = makeModel();
    NSDictionary *opts = [NSDictionary dictionaryWithObjectsAndKeys:
        [[[TestTwoWayTransformer alloc] init] autorelease], NSValueTransformerBindingOption,
        [NSNumber numberWithBool: YES], NSConditionallySetsEditableBindingOption,
        [NSNumber numberWithBool: YES], NSConditionallySetsEnabledBindingOption,
        nil];

    NSTextField *field = [[[NSTextField alloc] initWithFrame: NSMakeRect(0, 0, 120, 22)] autorelease];
    [field setEditable: YES];
    [field setEnabled: YES];
    [field bind: @"value" toObject: model withKeyPath: @"value" options: opts];
    CHECK([field isEditable]);
    CHECK([field isEnabled]);
    [field unbind: @"value"];

    NSButton *button = [[[NSButton alloc] initWithFrame: NSMakeRect(0, 0, 100, 24)] autorelease];
    [button setEnabled: YES];
    [button bind: @"value" toObject: model withKeyPath: @"value" options: opts];
    CHECK([button isEnabled]);
    [button unbind: @"value"];
}

static void testBuiltInIsNotNilTransformerName(void) {
    OneWayModel *model = makeModel();
    NSDictionary *opts = [NSDictionary dictionaryWithObjectsAndKeys:
        NSIsNotNilTransformerName, NSValueTransformerNameBindingOption,
        [NSNumber numberWithBool: YES], NSConditionallySetsEditableBindingOption,
        nil];

    NSTextField *field = [[[NSTextField alloc] initWithFrame: NSMakeRect(0, 0, 120, 22)] autorelease];
    [field setEditable: YES];
    [field bind: @"value" toObject: model withKeyPath: @"value" options: opts];
    CHECK(![field isEditable]);
    [field unbind: @"value"];

    NSTextFieldCell *cell = [[[NSTextFieldCell alloc] initTextCell: @""] autorelease];
    [cell setEditable: YES];
    [cell bind: @"value" toObject: model withKeyPath: @"value" options: opts];
    CHECK(![cell isEditable]);
    [cell unbind: @"value"];
}

// A title only goes to the button anyway: its one-way transformer does not disable the button.
static void testOneWayTitleLeavesEnabled(void) {
    OneWayModel *model = makeModel();
    NSButton *button = [[[NSButton alloc] initWithFrame: NSMakeRect(0, 0, 80, 20)] autorelease];
    NSDictionary *options = [NSDictionary dictionaryWithObjectsAndKeys:
            [[[TestOneWayTransformer alloc] init] autorelease], NSValueTransformerBindingOption,
            [NSNumber numberWithBool: YES], NSConditionallySetsEnabledBindingOption, nil];
    [button bind: @"title" toObject: model withKeyPath: @"value" options: options];
    CHECK([[button title] isEqualToString: @"<hello>"]);
    CHECK([button isEnabled]);
    [button unbind: @"title"];
}

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];
    testOneWayDisablesEditable();
    testOneWayDisablesEnabled();
    testExplicitOptionNoLeavesEditableAndEnabled();
    testTwoWayLeavesEditableAndEnabled();
    testBuiltInIsNotNilTransformerName();
    testOneWayTitleLeavesEnabled();
    [pool drain];
    if (failures != 0)
        return 1;
    printf("PASS: appkit-binding-oneway-transformer\n");
    return 0;
}
