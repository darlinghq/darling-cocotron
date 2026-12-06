// AppKit's bundle holds AquaGuideRules.plist, a property list whose root is an empty dictionary (layout
// guides apply no rules). A program that asks the bundle of an AppKit class for the resource gets a path,
// and the file parses as a dictionary without entries. The class is looked up by name when it exists
// (a layout tool asks for the bundle of NSUserInterfaceTheme); NSView stands in otherwise.
//
// Build: clang -framework AppKit appkit-aqua-guide-rules-resource.m
// Prints PASS, or FAIL lines and exit status 1.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

int main(void) {
    @autoreleasepool {
        Class cls = NSClassFromString(@"NSUserInterfaceTheme");
        if (cls == Nil) cls = [NSView class];
        NSBundle *bundle = [NSBundle bundleForClass: cls];
        CHECK([bundle isEqual: [NSBundle bundleForClass: [NSView class]]]);

        NSString *path = [bundle pathForResource: @"AquaGuideRules" ofType: @"plist"];
        CHECK(path != nil);
        fprintf(stderr, "class %s bundle %s path %s\n", [NSStringFromClass(cls) UTF8String], [[bundle bundlePath] UTF8String],
                [path UTF8String]);

        NSData *data = path ? [NSData dataWithContentsOfFile: path] : nil;
        CHECK(data != nil);
        NSError *error = nil;
        id plist = data ? [NSPropertyListSerialization propertyListWithData: data options: NSPropertyListImmutable
                                                                     format: NULL error: &error] : nil;
        CHECK(plist != nil);
        CHECK([plist isKindOfClass: [NSDictionary class]]);
        CHECK([plist count] == 0);
    }
    if (failures) return 1;
    puts("PASS");
    return 0;
}
