// Copyright (C) 2026 Lubos Dolezel
//
// CADisplayMode is private. A program that imports the class and its key constants must be able to load: the class
// exists, is an NSObject subclass, answers no selector of its own, and the keys have the values observed on
// macOS 26.7.3.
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

    Class mode = NSClassFromString(@"CADisplayMode");
    EXPECT(mode != Nil, "CADisplayMode exists");
    EXPECT(class_getSuperclass(mode) == [NSObject class], "the superclass is NSObject");
    id instance = [mode new];
    EXPECT(instance != nil, "an instance can be created");
    EXPECT(![instance respondsToSelector: @selector(width)], "no invented instance method");
    BOOL raised = NO;
    @try {
        [instance performSelector: @selector(width)];
    } @catch (NSException *exception) {
        raised = [[exception name] isEqualToString: NSInvalidArgumentException];
    }
    EXPECT(raised, "a message the class does not define raises NSInvalidArgumentException");
    [instance release];

    static const char *const keys[][2] = {
        { "kCADisplayModeDolby", "Dolby" },
        { "kCADisplayModeGamutBT2020", "gamut_BT2020" },
        { "kCADisplayModeGamutP3", "gamut_P3" },
        { "kCADisplayModeHDR10", "HDR10" },
        { "kCADisplayModeHLG", "HLG" },
    };
    for (size_t i = 0; i < sizeof keys / sizeof *keys; i++) {
        NSString **symbol = dlsym(library, keys[i][0]);
        EXPECT(symbol != NULL, keys[i][0]);
        EXPECT([*symbol isEqualToString: [NSString stringWithUTF8String: keys[i][1]]], keys[i][0]);
    }
    [pool drain];
    printf("PASS: CADisplayMode\n");
    return 0;
}
