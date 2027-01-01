// CFLAGS: -framework Foundation -framework AppKit -fobjc-arc
// Copyright (C) 2027 Darling contributors
//
// NSProgressIndicator's isIndeterminate binding drives the indeterminate property, and a nil value means NO.
// Documented: the binding follows the model until unbound, and it is one-way (Cocoa Bindings Reference,
// NSProgressIndicator, isIndeterminate: "Binding is Read-Only"). nil as NO for a scalar property is what
// NSKVOBinder.m records. That the binding calls -setIndeterminate:, and that nil does not raise with
// NSRaisesForNotApplicableKeys, waits for Mac probe P16.
// The checks marked "guard" pass without the fix; they fail only if the fix lacks the entry in readOnlyBindings.
// Needs a window server (it creates views); a private Xvfb is enough.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expect(int ok, const char *what) {
    printf("%s: %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok)
        failures++;
}

@interface CountingIndicator : NSProgressIndicator {
@public
    int sets;
}
@end
@implementation CountingIndicator
- (void) setIndeterminate: (BOOL) flag {
    sets++;
    [super setIndeterminate: flag];
}
@end

// The instance variables are written out: the i386 runtime does not synthesize properties by itself.
@interface Entry : NSObject {
    NSNumber *_flag;
}
@property(strong) NSNumber *flag;
@end
@implementation Entry
@synthesize flag = _flag;
@end

@interface FixedEntry : NSObject
@property(readonly) NSNumber *flag;
@end
@implementation FixedEntry
- (NSNumber *) flag {
    return @YES;
}
@end

@interface Holder : NSObject {
    Entry *_entry;
}
@property(strong) Entry *entry;
@end
@implementation Holder
@synthesize entry = _entry;
@end

static CountingIndicator *makeIndicator(void) {
    CountingIndicator *indicator = [[CountingIndicator alloc] initWithFrame: NSMakeRect(0, 0, 100, 20)];
    indicator->sets = 0;
    return indicator;
}

static void testModelProperty(void) {
    CountingIndicator *indicator = makeIndicator();
    Entry *entry = [Entry new];
    entry.flag = @NO;

    [indicator bind: NSIsIndeterminateBinding toObject: entry withKeyPath: @"flag" options: nil];
    expect([indicator isIndeterminate] == NO, "bound to NO gives NO");
    expect(indicator->sets == 1, "binding goes through -setIndeterminate: (P16)");
    expect([[[indicator infoForBinding: NSIsIndeterminateBinding] objectForKey: NSObservedKeyPathKey] isEqual: @"flag"],
           "the binding is known by its own name");

    indicator->sets = 0;
    entry.flag = @YES;
    expect([indicator isIndeterminate] == YES, "a later change to YES is followed");
    expect(indicator->sets == 1, "the change goes through -setIndeterminate: (P16)");
    entry.flag = @NO;
    expect([indicator isIndeterminate] == NO, "a later change to NO is followed");
    [indicator setIndeterminate: YES];
    expect([entry.flag boolValue] == NO, "guard: a value set by code does not reach the model");
    [indicator setIndeterminate: NO];

    [indicator unbind: NSIsIndeterminateBinding];
    expect([indicator infoForBinding: NSIsIndeterminateBinding] == nil, "unbind removes the binding");
    indicator->sets = 0;
    entry.flag = @YES;
    expect([indicator isIndeterminate] == NO && indicator->sets == 0, "an unbound indicator does not follow");
}

static void testNilInKeyPath(void) {
    CountingIndicator *indicator = makeIndicator();
    Holder *holder = [Holder new];
    BOOL raised = NO;

    @try {
        [indicator bind: NSIsIndeterminateBinding toObject: holder withKeyPath: @"entry.flag" options: nil];
    } @catch (NSException *e) {
        raised = YES;
    }
    expect(!raised, "binding through a nil object does not raise");
    expect([indicator isIndeterminate] == NO, "a nil object in the key path gives NO");
    expect(indicator->sets == 1, "nil goes through -setIndeterminate: (P16)");

    Entry *entry = [Entry new];
    entry.flag = @YES;
    indicator->sets = 0;
    holder.entry = entry;
    expect([indicator isIndeterminate] == YES, "the indicator follows an entry that appears");
    expect(indicator->sets == 1, "the new entry goes through -setIndeterminate: (P16)");
    holder.entry = nil;
    expect([indicator isIndeterminate] == NO, "the indicator gives NO when the entry disappears");

    [indicator unbind: NSIsIndeterminateBinding];
    holder.entry = entry;
    expect([indicator isIndeterminate] == NO, "an unbound indicator ignores a new entry");
}

// The option lets an exception from writing the indicator reach the caller.
static void testNilWithRaisingOption(void) {
    CountingIndicator *indicator = makeIndicator();
    Holder *holder = [Holder new];
    BOOL raised = NO;

    @try {
        [indicator bind: NSIsIndeterminateBinding
               toObject: holder
            withKeyPath: @"entry.flag"
                options: @{NSRaisesForNotApplicableKeysBindingOption : @YES}];
    } @catch (NSException *e) {
        raised = YES;
    }
    expect(!raised, "nil does not raise even when not applicable keys raise (P16)");
    [indicator unbind: NSIsIndeterminateBinding];
}

static void testKeyPathWithoutSetter(void) {
    CountingIndicator *indicator = makeIndicator();
    FixedEntry *entry = [FixedEntry new];
    BOOL raised = NO;

    @try {
        [indicator bind: NSIsIndeterminateBinding
               toObject: entry
            withKeyPath: @"flag"
                options: @{NSRaisesForNotApplicableKeysBindingOption : @YES}];
        [indicator setIndeterminate: NO];
    } @catch (NSException *e) {
        raised = YES;
    }
    expect(!raised, "guard: a model key path without a setter raises nothing");
    [indicator unbind: NSIsIndeterminateBinding];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        testModelProperty();
        testNilInKeyPath();
        testNilWithRaisingOption();
        testKeyPathWithoutSetter();
    }
    printf("%s\n", failures ? "FAILED" : "PASSED");
    return failures != 0;
}
