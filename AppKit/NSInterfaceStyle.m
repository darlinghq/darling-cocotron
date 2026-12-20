/* Copyright (c) 2006-2007 Christopher J. W. Lloyd

Permission is hereby granted, free of charge, to any person obtaining a copy of
this software and associated documentation files (the "Software"), to deal in
the Software without restriction, including without limitation the rights to
use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of
the Software, and to permit persons to whom the Software is furnished to do so,
subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS
FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR
COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER
IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN
CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE. */

// Original - David Young <daver@geeks.org>
#import <AppKit/NSInterfaceStyle.h>
#import <Foundation/NSUserDefaults.h>

// QUIRK: The default name is "NSInterfaceStyle". Tier 2 black-box evidence,
// macOS 10.14.4, appkit-interface-style-probe.
NSString *NSInterfaceStyleDefault = @"NSInterfaceStyle";

@implementation NSResponder (NSInterfaceStyle)

- (NSInterfaceStyle)interfaceStyle
{
    return NSNoInterfaceStyle;
}

- (void)setInterfaceStyle:(NSInterfaceStyle)interfaceStyle
{
}

@end

static NSInterfaceStyle styleFromDefaults(NSUserDefaults *defaults, NSString *key)
{
    id value = [defaults objectForKey:key];
    if (value == nil)
        return NSNoInterfaceStyle;

    NSInterfaceStyle style = (NSInterfaceStyle)[value integerValue];
    return style == NSNoInterfaceStyle ? NSNoInterfaceStyle : style;
}

NSInterfaceStyle NSInterfaceStyleForKey(NSString *key, NSResponder *responder)
{
    NSInterfaceStyle style = [responder interfaceStyle];
    if (style != NSNoInterfaceStyle)
        return style;

    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    if (key != nil && (style = styleFromDefaults(defaults, key)) != NSNoInterfaceStyle)
        return style;
    if ((style = styleFromDefaults(defaults, NSInterfaceStyleDefault)) != NSNoInterfaceStyle)
        return style;

    // QUIRK: With no applicable default, AppKit uses the Macintosh style.
    // Tier 2 black-box evidence, macOS 10.14.4,
    // appkit-interface-style-probe.
    return NSMacintoshInterfaceStyle;
}
