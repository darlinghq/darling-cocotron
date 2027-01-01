// CFLAGS: -fno-objc-arc -framework Foundation -framework CoreData
// Copyright (C) 2026 Lubos Dolezel
//
// In the 32-bit runtimes a subclass is compiled with the size of its superclass. An application's subclass with
// instance variables of its own must not overlap Darling's: the instances may not be larger than Apple's
// (class_getInstanceSize on macOS 10.14.4, i386).
#import <CoreData/CoreData.h>
#import <objc/runtime.h>
#include <stdio.h>

int main(void) {
    int failures = 0;
#define CHECK(cond, label) do { int ok = (cond); printf("%s %s\n", ok ? "PASS" : "FAIL", label); failures += !ok; } while (0)
#if __LP64__
    printf("SKIP 64-bit instance variables are placed when the class is loaded\n");
#else
    printf("NSManagedObject %zu, NSManagedObjectContext %zu\n", class_getInstanceSize([NSManagedObject class]),
           class_getInstanceSize([NSManagedObjectContext class]));
    CHECK(class_getInstanceSize([NSManagedObject class]) <= 48, "NSManagedObject is not larger than Apple's");
    CHECK(class_getInstanceSize([NSManagedObjectContext class]) <= 128, "NSManagedObjectContext is not larger than Apple's");
#endif
    return failures != 0;
}
