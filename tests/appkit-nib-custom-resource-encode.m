// A nib's image reference (NSCustomResource) can be archived again: -encodeWithCoder: writes the keys
// -initWithCoder: reads (NSClassName, NSResourceName, and NSCatalogName and NSImageSymbolConfiguration
// when the reference has them), so a reference decoded from a keyed archive encodes to the same values.
// A tool that rewrites nib classes by replacing their -encodeWithCoder: needs the method to exist on the
// class (class_getInstanceMethod finds it).
// Built without ARC: clang -framework AppKit appkit-nib-custom-resource-encode.m
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#include <stdio.h>

static int g_failures;
#define EXPECT(cond) do { \
        if (!(cond)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #cond); g_failures++; } \
    } while (0)

static NSData *archive(NSDictionary *keys) {
    NSMutableData *data = [NSMutableData data];
    NSKeyedArchiver *archiver = [[[NSKeyedArchiver alloc] initForWritingWithMutableData: data] autorelease];
    for (NSString *key in keys)
        [archiver encodeObject: [keys objectForKey: key] forKey: key];
    [archiver finishEncoding];
    return data;
}

// Decodes the keys into a new NSCustomResource, encodes that, and returns what was written.
static NSKeyedUnarchiver *roundTrip(Class resourceClass, NSDictionary *keys) {
    NSKeyedUnarchiver *source = [[[NSKeyedUnarchiver alloc] initForReadingWithData: archive(keys)] autorelease];
    id resource = [[[resourceClass alloc] initWithCoder: source] autorelease];
    NSMutableData *data = [NSMutableData data];
    NSKeyedArchiver *archiver = [[[NSKeyedArchiver alloc] initForWritingWithMutableData: data] autorelease];
    [resource encodeWithCoder: archiver];
    [archiver finishEncoding];
    return [[[NSKeyedUnarchiver alloc] initForReadingWithData: data] autorelease];
}

int main(void) {
    @autoreleasepool {
        Class resourceClass = NSClassFromString(@"NSCustomResource");
        EXPECT(resourceClass != Nil);
        EXPECT(class_getInstanceMethod(resourceClass, @selector(encodeWithCoder:)) != NULL);

        NSKeyedUnarchiver *image = roundTrip(resourceClass, @{
            @"NSClassName": @"NSImage", @"NSResourceName": @"NSTrashFull"});
        EXPECT([[image decodeObjectForKey: @"NSClassName"] isEqual: @"NSImage"]);
        EXPECT([[image decodeObjectForKey: @"NSResourceName"] isEqual: @"NSTrashFull"]);
        EXPECT(![image containsValueForKey: @"NSCatalogName"]);
        EXPECT(![image containsValueForKey: @"NSImageSymbolConfiguration"]);

        NSKeyedUnarchiver *symbol = roundTrip(resourceClass, @{
            @"NSClassName": @"NSImage", @"NSResourceName": @"gearshape", @"NSCatalogName": @"system",
            @"NSImageSymbolConfiguration": @"configuration-token"});
        EXPECT([[symbol decodeObjectForKey: @"NSClassName"] isEqual: @"NSImage"]);
        EXPECT([[symbol decodeObjectForKey: @"NSResourceName"] isEqual: @"gearshape"]);
        EXPECT([[symbol decodeObjectForKey: @"NSCatalogName"] isEqual: @"system"]);
        EXPECT([[symbol decodeObjectForKey: @"NSImageSymbolConfiguration"] isEqual: @"configuration-token"]);
    }
    if (g_failures) {
        fprintf(stderr, "FAIL: %d failure(s)\n", g_failures);
        return 1;
    }
    printf("PASS\n");
    return 0;
}
