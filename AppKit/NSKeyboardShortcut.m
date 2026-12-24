/*
 This file is part of Darling.

 Copyright (C) 2026 Lubos Dolezel

 Darling is free software: you can redistribute it and/or modify
 it under the terms of the GNU General Public License as published by
 the Free Software Foundation, either version 3 of the License, or
 (at your option) any later version.

 Darling is distributed in the hope that it will be useful,
 but WITHOUT ANY WARRANTY; without even the implied warranty of
 MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 GNU General Public License for more details.

 You should have received a copy of the GNU General Public License
 along with Darling.  If not, see <http://www.gnu.org/licenses/>.
*/

#import <AppKit/NSKeyboardShortcut.h>
#import <AppKit/NSEvent.h>
#import <Foundation/NSDictionary.h>
#import <Foundation/NSException.h>
#import <Foundation/NSString.h>
#include "darling-ustring.h"

// Expected values were observed on macOS 26.7.3; test: tests/appkit-keyboard-shortcut.m.

@implementation NSKeyboardShortcut

+ (instancetype)shortcutWithKeyEquivalent:(NSString *)keyEquivalent modifierMask:(NSUInteger)modifierMask
{
    return [[[self alloc] initWithKeyEquivalent:keyEquivalent modifierMask:modifierMask] autorelease];
}

- (instancetype)initWithKeyEquivalent:(NSString *)keyEquivalent modifierMask:(NSUInteger)modifierMask
{
    if (keyEquivalent == nil) {
        [self release];
        [NSException raise:NSInternalInconsistencyException format:@"Invalid parameter not satisfying: keyEquivalent != nil"];
    }
    self = [super init];
    if (self != nil) {
        _keyEquivalent = [keyEquivalent copy];
        _modifierMask = modifierMask;
    }
    return self;
}

- (void)dealloc
{
    [_keyEquivalent release];
    [super dealloc];
}

- (id)copyWithZone:(NSZone *)zone
{
    return [self retain];
}

- (BOOL)isEqual:(id)other
{
    if (other == self)
        return YES;
    if (![other isKindOfClass:[NSKeyboardShortcut class]])
        return NO;
    NSKeyboardShortcut *shortcut = other;
    return shortcut->_modifierMask == _modifierMask && [shortcut->_keyEquivalent isEqualToString:_keyEquivalent];
}

- (NSUInteger)hash
{
    return [_keyEquivalent hash] ^ _modifierMask;
}

- (NSString *)keyEquivalent
{
    return _keyEquivalent;
}

- (NSUInteger)modifierMask
{
    return _modifierMask;
}

- (BOOL)isEmpty
{
    return [_keyEquivalent length] == 0;
}

- (BOOL)isFunctionKey
{
    if ([_keyEquivalent length] != 1)
        return NO;
    unichar c = [_keyEquivalent characterAtIndex:0];
    return c >= NSF1FunctionKey && c <= NSF35FunctionKey;
}

// The symbols and names shown for keys that are not shown as themselves. Unlike menus, DEL (0x7f)
// is shown as forward delete.
static NSString *specialKeyName(unichar c)
{
    switch (c) {
    case '\t':
    case 0x19: // back tab
        return DARLING_USTR("⇥");
    case '\r':
    case '\n':
        return DARLING_USTR("↩");
    case 0x03: // enter
        return DARLING_USTR("⌤");
    case 0x1b:
        return DARLING_USTR("⎋");
    case 0x08:
        return DARLING_USTR("⌫");
    case 0x7f:
    case NSDeleteFunctionKey:
        return DARLING_USTR("⌦");
    case ' ':
        return @"Space";
    case NSUpArrowFunctionKey:
        return DARLING_USTR("↑");
    case NSDownArrowFunctionKey:
        return DARLING_USTR("↓");
    case NSLeftArrowFunctionKey:
        return DARLING_USTR("←");
    case NSRightArrowFunctionKey:
        return DARLING_USTR("→");
    case NSHomeFunctionKey:
        return DARLING_USTR("↖");
    case NSEndFunctionKey:
        return DARLING_USTR("↘");
    case NSPageUpFunctionKey:
        return DARLING_USTR("⇞");
    case NSPageDownFunctionKey:
        return DARLING_USTR("⇟");
    case NSClearLineFunctionKey:
        return @"ClrLn";
    case NSHelpFunctionKey:
        return @"Help";
    }
    if (c >= NSF1FunctionKey && c <= NSF35FunctionKey)
        return [NSString stringWithFormat:@"F%d", (int) (c - NSF1FunctionKey + 1)];
    return nil;
}

// A single character is shown upper-cased; a longer key equivalent as it is.
- (NSString *)localizedKeyEquivalentDisplayName
{
    if ([_keyEquivalent length] != 1)
        return _keyEquivalent;
    NSString *name = specialKeyName([_keyEquivalent characterAtIndex:0]);
    return name != nil ? name : [_keyEquivalent uppercaseString];
}

// Control, Option, Shift and Command, in that order, then "fn". Shift is also shown for an
// upper-case key equivalent.
- (NSString *)localizedModifierMaskDisplayName
{
    BOOL shift = (_modifierMask & NSEventModifierFlagShift) != 0
        || ![_keyEquivalent isEqualToString:[_keyEquivalent lowercaseString]];
    NSMutableString *result = [NSMutableString string];
    if (_modifierMask & NSEventModifierFlagControl)
        [result appendString:DARLING_USTR("⌃")];
    if (_modifierMask & NSEventModifierFlagOption)
        [result appendString:DARLING_USTR("⌥")];
    if (shift)
        [result appendString:DARLING_USTR("⇧")];
    if (_modifierMask & NSEventModifierFlagCommand)
        [result appendString:DARLING_USTR("⌘")];
    if (_modifierMask & NSEventModifierFlagFunction)
        [result appendString:[result length] != 0 ? @"-fn-" : @"fn-"];
    return result;
}

- (NSString *)localizedDisplayName
{
    if ([self isEmpty])
        return @"";
    return [[self localizedModifierMaskDisplayName] stringByAppendingString:[self localizedKeyEquivalentDisplayName]];
}

- (NSString *)description
{
    return [NSString stringWithFormat:@"<%@: %p (%@)>", [self class], self, [self localizedDisplayName]];
}

@end

// Private, imported by Xcode. How a key equivalent string is named in a menu: the display name of a shortcut with no
// modifiers. macOS 26.1 (probe X83) named "a" and "A" "A", return and newline "↩", tab "⇥", space "Space", escape "⎋",
// 0x7f and forward delete "⌦", backspace "⌫", the up and left arrow "↑" and "←", F1 "F1", home "↖", page down "⇟",
// insert "Ins", and a longer string as it is. The other arrow and function keys are named as the display name names
// them (GUESS); a nil string gives nil (GUESS). Test: tests/appkit-xcode-private-classes.m
APPKIT_EXPORT NSString *_NSNameFromKeyEquivalentString(NSString *keyEquivalent)
{
    if (keyEquivalent == nil)
        return nil;
    if ([keyEquivalent length] == 1 && [keyEquivalent characterAtIndex:0] == NSInsertFunctionKey)
        return @"Ins";
    return [[NSKeyboardShortcut shortcutWithKeyEquivalent:keyEquivalent modifierMask:0] localizedKeyEquivalentDisplayName];
}
