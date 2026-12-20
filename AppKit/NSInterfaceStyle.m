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

// QUIRK: The default name is "NSInterfaceStyle". Tier 2 black-box evidence,
// macOS 10.14.4 and 26.7.3 (also observed on 26.1 independently).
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

NSInterfaceStyle NSInterfaceStyleForKey(NSString *key, NSResponder *responder)
{
    // QUIRK: the documented precedence (the responder's own style, then the
    // default named by the key, then the global NSInterfaceStyle default) is
    // not observable: the function answers NSMacintoshInterfaceStyle for every
    // key (nil or not), every responder (nil, window, view, or a subclass whose
    // interfaceStyle returns each of 0..5) and every defaults state (unset,
    // integers 0..4, style-name strings, other strings, a per-key default set
    // too). The function is deprecated since 10.8.
    // Evidence: tier 2 black-box observation on macOS 26.7.3 and 10.14.4
    // (the registered NSInterfaceStyle default there is the string
    // "macintosh"), plus an independent macOS 26.1 probe of the default name.
    // Test: tests/appkit-interface-style.m
    // (test_quirk_interface_style_for_key_is_always_macintosh).
    return NSMacintoshInterfaceStyle;
}
