// -infoForBinding: returns nil for a binding that does not exist (an unknown name, or a known name that
// was never bound or has been unbound), as the documentation of NSObject(NSKeyValueBindingCreation)
// says, and the dictionary of the observed object, key path and options for a bound one.
// Built without ARC: clang -framework AppKit appkit-info-for-binding.m
#import <AppKit/AppKit.h>
#include <stdio.h>

static int g_failures;
#define EXPECT(cond) do { \
        if (!(cond)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #cond); g_failures++; } \
    } while (0)

@interface Model : NSObject {
    NSString *_title;
}
@property(copy) NSString *title;
@end
@implementation Model
@synthesize title = _title;
@end

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        Model *model = [[[Model alloc] init] autorelease];
        NSTextField *field = [[[NSTextField alloc] initWithFrame: NSMakeRect(0, 0, 100, 20)] autorelease];

        EXPECT([field infoForBinding: NSValueBinding] == nil);
        EXPECT([field infoForBinding: @"noSuchBinding"] == nil);

        [field bind: NSValueBinding toObject: model withKeyPath: @"title" options: nil];
        NSDictionary *info = [field infoForBinding: NSValueBinding];
        EXPECT(info != nil);
        EXPECT([info objectForKey: NSObservedObjectKey] == model);
        EXPECT([[info objectForKey: NSObservedKeyPathKey] isEqual: @"title"]);
        EXPECT([info objectForKey: NSOptionsKey] != nil);
        EXPECT([field infoForBinding: NSEnabledBinding] == nil);

        [field unbind: NSValueBinding];
        EXPECT([field infoForBinding: NSValueBinding] == nil);
    }
    if (g_failures) {
        fprintf(stderr, "FAIL: %d failure(s)\n", g_failures);
        return 1;
    }
    printf("PASS\n");
    return 0;
}
