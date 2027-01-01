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

        // test_quirk_interface_style_for_key_is_always_macintosh: on macOS
        // 10.14.4 and 26.7.3 the function ignores its arguments and the
        // defaults (the documented precedence is not observable).
        [defaults removeObjectForKey:specificKey];
        [defaults removeObjectForKey:NSInterfaceStyleDefault];
        CHECK(NSInterfaceStyleForKey(nil, nil) == NSMacintoshInterfaceStyle,
              "nil key and responder use the Mac style");
        CHECK(NSInterfaceStyleForKey(specificKey, nil) == NSMacintoshInterfaceStyle,
              "a non-nil key with no default uses the Mac style");
        CHECK(NSInterfaceStyleForKey(NSInterfaceStyleDefault, nil) == NSMacintoshInterfaceStyle,
              "the global default key itself uses the Mac style");

        NSArray *values = @[ @0, @1, @2, @3, @4, @(-1),
                             @"0", @"1", @"2", @"3",
                             @"NSMacintoshInterfaceStyle",
                             @"NSWindows95InterfaceStyle",
                             @"NSNextStepInterfaceStyle",
                             @"macintosh", @"windows", @"nextstep",
                             @"garbage", @"" ];
        for (id value in values) {
            [defaults setObject:value forKey:NSInterfaceStyleDefault];
            [defaults setObject:value forKey:specificKey];
            CHECK(NSInterfaceStyleForKey(nil, nil) == NSMacintoshInterfaceStyle,
                  "a global default never changes the answer");
            CHECK(NSInterfaceStyleForKey(specificKey, nil) == NSMacintoshInterfaceStyle,
                  "a per-key default never changes the answer");
            CHECK(NSInterfaceStyleForKey(NSInterfaceStyleDefault, nil) == NSMacintoshInterfaceStyle,
                  "the global key never changes the answer");
        }

        NSResponder *base = [[[NSResponder alloc] init] autorelease];
        CHECK([base interfaceStyle] == NSNoInterfaceStyle,
              "NSResponder has no explicit style by default");
        for (NSUInteger style = 0; style <= 4; style++) {
            [base setInterfaceStyle:style];
            CHECK([base interfaceStyle] == NSNoInterfaceStyle,
                  "the base NSResponder setter is a no-op");
            CHECK(NSInterfaceStyleForKey(specificKey, base) == NSMacintoshInterfaceStyle,
                  "a plain responder does not change the answer");
        }

        NSView *view = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 10, 10)] autorelease];
        CHECK([view interfaceStyle] == NSNoInterfaceStyle, "a view has no explicit style");
        CHECK(NSInterfaceStyleForKey(nil, view) == NSMacintoshInterfaceStyle,
              "a view responder uses the Mac style");

        EarlyStyleResponder *responder = [[[EarlyStyleResponder alloc] init] autorelease];
        for (NSUInteger style = 0; style <= 5; style++) {
            [responder setInterfaceStyle:style];
            CHECK([responder interfaceStyle] == style,
                  "a responder subclass can round-trip its style");
            CHECK(NSInterfaceStyleForKey(specificKey, responder) == NSMacintoshInterfaceStyle,
                  "a responder's own style does not change the answer");
            CHECK(NSInterfaceStyleForKey(nil, responder) == NSMacintoshInterfaceStyle,
                  "a responder's own style does not change the answer (nil key)");
        }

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
