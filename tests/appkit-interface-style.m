/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * Licensed under the MIT license, the same as the rest of this project.
 */

#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

#define CHECK(condition, description) do { \
    if (!(condition)) { \
        fprintf(stderr, "FAIL: %s\n", description); \
        failures++; \
    } \
} while (0)

@interface EarlyStyleResponder : NSResponder {
    NSInterfaceStyle _earlyStyle;
}
@end

@implementation EarlyStyleResponder
- (NSInterfaceStyle)interfaceStyle
{
    return _earlyStyle;
}

- (void)setInterfaceStyle:(NSInterfaceStyle)style
{
    [super setInterfaceStyle:style];
    _earlyStyle = style;
}
@end


int main(void)
{
    @autoreleasepool {
        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
        NSString *specificKey = @"DarlingEarlyInterfaceStyleTest";
        id savedSpecific = [[defaults objectForKey:specificKey] retain];
        id savedGlobal = [[defaults objectForKey:NSInterfaceStyleDefault] retain];

        CHECK(NSNoInterfaceStyle == 0, "NSNoInterfaceStyle is zero");
        CHECK(NSNextStepInterfaceStyle == 1, "NSNextStepInterfaceStyle is one");
        CHECK(NSWindows95InterfaceStyle == 2, "NSWindows95InterfaceStyle is two");
        CHECK(NSMacintoshInterfaceStyle == 3, "NSMacintoshInterfaceStyle is three");
        CHECK([NSInterfaceStyleDefault isEqualToString:@"NSInterfaceStyle"],
              "NSInterfaceStyleDefault has its historical key value");

        [defaults removeObjectForKey:specificKey];
        [defaults removeObjectForKey:NSInterfaceStyleDefault];
        CHECK(NSInterfaceStyleForKey(nil, nil) == NSMacintoshInterfaceStyle,
              "nil key and responder use the Mac style");

        [defaults setInteger:NSWindows95InterfaceStyle forKey:specificKey];
        CHECK(NSInterfaceStyleForKey(specificKey, nil) == NSWindows95InterfaceStyle,
              "a key-specific default is honored");

        [defaults setInteger:NSNextStepInterfaceStyle forKey:NSInterfaceStyleDefault];
        CHECK(NSInterfaceStyleForKey(@"NoSuchStyleDefault", nil) == NSNextStepInterfaceStyle,
              "a missing key falls back to the global style default");

        NSResponder *base = [[[NSResponder alloc] init] autorelease];
        CHECK([base interfaceStyle] == NSNoInterfaceStyle,
              "NSResponder has no explicit style by default");
        [base setInterfaceStyle:NSWindows95InterfaceStyle];
        CHECK([base interfaceStyle] == NSNoInterfaceStyle,
              "the base NSResponder setter is a no-op");

        EarlyStyleResponder *responder = [[[EarlyStyleResponder alloc] init] autorelease];
        [responder setInterfaceStyle:NSMacintoshInterfaceStyle];
        CHECK([responder interfaceStyle] == NSMacintoshInterfaceStyle,
              "a responder subclass can round-trip its style");
        CHECK(NSInterfaceStyleForKey(specificKey, responder) == NSMacintoshInterfaceStyle,
              "a responder's explicit style overrides defaults");

        if (savedSpecific != nil)
            [defaults setObject:savedSpecific forKey:specificKey];
        else
            [defaults removeObjectForKey:specificKey];
        if (savedGlobal != nil)
            [defaults setObject:savedGlobal forKey:NSInterfaceStyleDefault];
        else
            [defaults removeObjectForKey:NSInterfaceStyleDefault];
        [savedSpecific release];
        [savedGlobal release];
    }

    if (failures == 0)
        puts("PASS: early interface style API");
    return failures != 0;
}
