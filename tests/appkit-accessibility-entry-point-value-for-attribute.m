// NSAccessibilityEntryPointValueForAttribute is a private function that a SwiftUI segmented Picker calls (observed at
// run time) with an element and an attribute name. It answers what the element's -accessibilityAttributeValue: answers,
// and nil for an element that has no such method and for no element. The checks pass on macOS 26.7.3.
#import <AppKit/AppKit.h>
#include <dlfcn.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static int calls;

@interface AnsweringView : NSView
@end
@implementation AnsweringView
- (id) accessibilityAttributeValue: (NSString *) attribute
{
    calls++;
    if ([attribute isEqual: NSAccessibilityRoleAttribute])
        return NSAccessibilityGroupRole;
    return nil;
}
@end

@interface LegacyObject : NSObject
@end
@implementation LegacyObject
@end

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        id (*function)(id, NSString *) = (id (*)(id, NSString *)) dlsym(RTLD_DEFAULT, "NSAccessibilityEntryPointValueForAttribute");
        CHECK(function != NULL);
        if (function == NULL) {
            fprintf(stderr, "FAIL: NSAccessibilityEntryPointValueForAttribute is not exported\n");
            return 1;
        }
        AnsweringView *view = [[AnsweringView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)];
        CHECK([function(view, NSAccessibilityRoleAttribute) isEqual: NSAccessibilityGroupRole]);
        CHECK(calls == 1);
        CHECK(function(view, NSAccessibilityTitleAttribute) == nil);
        CHECK(calls == 2);
        CHECK(function(view, nil) == nil);
        CHECK(calls == 3); // the element is asked for no attribute too
        CHECK(function([NSObject new], NSAccessibilityRoleAttribute) == nil);
        CHECK(function([LegacyObject new], NSAccessibilityRoleAttribute) == nil);
        CHECK(function(nil, NSAccessibilityRoleAttribute) == nil);
        // the call that was observed: the cell of a segmented control asked for its children
        NSSegmentedControl *segmented = [[NSSegmentedControl alloc] initWithFrame: NSMakeRect(0, 0, 100, 20)];
        [segmented setSegmentCount: 3];
        id cell = [segmented cell];
        // macOS makes the array anew for each call, so the contents are compared
        NSArray *children = function(cell, NSAccessibilityChildrenAttribute);
        CHECK([children count] == 3);
        CHECK([children isEqual: [cell accessibilityAttributeValue: NSAccessibilityChildrenAttribute]]);
        // an AppKit view answers through its own implementation, not a stored value
        NSView *plain = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)];
        CHECK(function(plain, NSAccessibilityRoleAttribute) == [plain accessibilityAttributeValue: NSAccessibilityRoleAttribute]);
    }
    if (failures == 0) {
        printf("PASS\n");
        return 0;
    }
    return 1;
}
