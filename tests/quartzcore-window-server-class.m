// Copyright (C) 2026 Lubos Dolezel
//
// CAWindowServer is private. A program that imports the class must be able to load: the class exists, is an
// NSObject subclass and answers no selector of its own (observed on macOS 26.7.3).
#import <Foundation/Foundation.h>
#include <dlfcn.h>
#import <objc/runtime.h>
#include <stdio.h>

#define EXPECT(cond, msg) do { if (!(cond)) { printf("FAIL: %s\n", msg); return 1; } } while (0)

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    void *library = dlopen("/System/Library/Frameworks/QuartzCore.framework/QuartzCore", RTLD_NOW);
    EXPECT(library != NULL, "QuartzCore loads");

    Class mode = NSClassFromString(@"CAWindowServer");
    EXPECT(mode != Nil, "CAWindowServer exists");
    EXPECT(class_getSuperclass(mode) == [NSObject class], "the superclass is NSObject");
    id instance = [mode new];
    EXPECT(instance != nil, "an instance can be created");
    EXPECT(![instance respondsToSelector: @selector(displays)], "no invented instance method");
    BOOL raised = NO;
    @try {
        [instance performSelector: @selector(displays)];
    } @catch (NSException *exception) {
        raised = [[exception name] isEqualToString: NSInvalidArgumentException];
    }
    EXPECT(raised, "a message the class does not define raises NSInvalidArgumentException");
    [instance release];

    [pool drain];
    printf("PASS: CAWindowServer\n");
    return 0;
}
