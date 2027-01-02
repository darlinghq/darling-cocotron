// save: and revertToInitialValues: of NSUserDefaultsController.
//   clang -fno-objc-arc -framework AppKit -framework Foundation \
//         -o test tests/appkit-user-defaults-controller-save-revert.m
// Exits non-zero on failure.

#import <AppKit/AppKit.h>
#include <stdio.h>

static int fail;

static void report(BOOL ok, const char *what) {
    printf("%s: %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok)
        fail = 1;
}

// Defaults held in memory that post nothing.
@interface FakeDefaults : NSUserDefaults {
@public
    NSMutableDictionary *values;
}
@end

@implementation FakeDefaults
- (id) init {
    if ((self = [super init]) != nil)
        values = [NSMutableDictionary new];
    return self;
}
- (void) dealloc {
    [values release];
    [super dealloc];
}
- (id) objectForKey: (NSString *) key {
    return [values objectForKey: key];
}
- (NSDictionary *) dictionaryRepresentation {
    return [[values copy] autorelease];
}
- (void) setObject: (id) value forKey: (NSString *) key {
    if (value != nil)
        [values setObject: value forKey: key];
    else
        [values removeObjectForKey: key];
}
- (void) removeObjectForKey: (NSString *) key {
    [self setObject: nil forKey: key];
}
@end

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    @autoreleasepool {
        FakeDefaults *defaults = [FakeDefaults new];
        NSUserDefaultsController *controller = [[NSUserDefaultsController alloc]
                initWithDefaults: defaults
                   initialValues: @{ @"A": @"initialA", @"B": @"initialB" }];
        id proxy = [controller values];

        [proxy setValue: @"mine" forKey: @"A"];
        [defaults->values setObject: @"elsewhere" forKey: @"A"];
        [controller save: nil];
        report([[defaults->values objectForKey: @"A"] isEqual: @"elsewhere"],
               "save: does nothing when values apply immediately");

        [controller revertToInitialValues: nil];
        report([[defaults->values objectForKey: @"A"] isEqual: @"initialA"] &&
               [[defaults->values objectForKey: @"B"] isEqual: @"initialB"],
               "revertToInitialValues: writes every initial value");

        [controller setAppliesImmediately: NO];
        [defaults->values setObject: @"stored" forKey: @"B"];
        [proxy setValue: @"edit" forKey: @"B"];
        [proxy setValue: @"edit" forKey: @"C"];
        [controller revertToInitialValues: nil];
        report([[proxy valueForKey: @"B"] isEqual: @"initialB"] &&
               [proxy valueForKey: @"C"] == nil &&
               [[defaults->values objectForKey: @"B"] isEqual: @"stored"],
               "revertToInitialValues: discards edits without writing them");

        [proxy setValue: @"edit" forKey: @"B"];
        [controller setInitialValues: nil];
        [controller revertToInitialValues: nil];
        report([[proxy valueForKey: @"B"] isEqual: @"edit"],
               "revertToInitialValues: does nothing without initial values");

        [controller revert: nil];
        [defaults->values setObject: @"old" forKey: @"D"];
        [proxy valueForKey: @"D"];
        [defaults->values setObject: @"elsewhere" forKey: @"D"];
        report(![controller hasUnappliedChanges],
               "a key that was only read is not an unapplied change");

        [proxy setValue: @"edit" forKey: @"E"];
        [controller save: nil];
        report([[defaults->values objectForKey: @"D"] isEqual: @"elsewhere"] &&
               [[defaults->values objectForKey: @"E"] isEqual: @"edit"] &&
               ![controller hasUnappliedChanges],
               "save: writes only the edited keys");

        [defaults->values setObject: @"stored" forKey: @"G"];
        [proxy setValue: @"typed" forKey: @"F"];
        [proxy setValue: nil forKey: @"G"];
        [controller setAppliesImmediately: YES];
        report([[defaults->values objectForKey: @"F"] isEqual: @"typed"] &&
               [defaults->values objectForKey: @"G"] == nil &&
               ![controller hasUnappliedChanges],
               "unsaved edits are written when values start to apply immediately");

        [controller release];
        [defaults release];
    }
    return fail;
}
