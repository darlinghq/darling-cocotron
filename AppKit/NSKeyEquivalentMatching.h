/* Copyright (C) 2026 Lubos Dolezel

Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE. */

// Shared by menu items and buttons: whether a key event matches a key equivalent and its
// modifier mask.
#import <AppKit/NSEvent.h>
#import <Foundation/NSString.h>

// QUIRK (events built with +keyEventWithType:..., and every key that is not a letter; for the letters of an event made from a
// CGEvent see NSKeyEquivalentMatchesCGEvent below): the key equivalent is compared as a whole string with the event's
// charactersIgnoringModifiers, and the Shift bit plays no part, in the mask of the item or in the flags of
// the event: Shift counts only through the character it produces ("Z" for Shift+z, "{" for Shift+[). Command,
// Option and Control must match exactly. So an item "z" with Command (or with Command and Shift in its mask)
// takes Command+z and not Shift+Command+z, whose characters ignoring modifiers are "Z", and an item "Z" with
// Command takes Shift+Command+z and not Command+z; a key code and the event's characters play no part. With
// Caps Lock in the flags the case of a letter in the characters follows the Shift flag instead. Not documented.
// Evidence: black-box observation on macOS 26.7.3 (events built by hand and events AppKit made from key
// codes, through -[NSMenu performKeyEquivalent:], the main menu and -[NSApplication sendEvent:]) and on 10.14.4
// (x86_64 and i386, the events built by hand) (tier 2), probes p766.m and p766b.m of batch 12a in
// mac-probes/cristim.
// Test: appkit-menu-key-equivalent-shifted-characters
// (test_quirk_key_equivalent_compares_characters_ignoring_modifiers)
static inline BOOL NSKeyEquivalentMatchesEvent(NSString *key, NSUInteger itemMask, NSEvent *event) {
    const NSUInteger exactModifiers = NSCommandKeyMask | NSAlternateKeyMask | NSControlKeyMask;
    NSUInteger flags = [event modifierFlags];

    if ([key length] == 0 || (flags & exactModifiers) != (itemMask & exactModifiers))
        return NO;

    NSString *characters = [event charactersIgnoringModifiers];

    if (flags & NSAlphaShiftKeyMask) {
        NSString *cased = (flags & NSShiftKeyMask) ? [characters uppercaseString] : [characters lowercaseString];

        // a letter whose case change changes the length (the German sharp s) is left as it is
        if ([cased length] == [characters length])
            characters = cased;
    }

    return [key isEqualToString: characters];
}

// Whether the equivalent has an upper and a lower case (a letter; a multi-character key or one like the German sharp s,
// whose upper case is longer, counts too).
static inline BOOL NSKeyEquivalentIsLetter(NSString *key) {
    return [key length] > 0 && ![[key lowercaseString] isEqualToString: [key uppercaseString]];
}

// QUIRK: for an event made from a CGEvent (what the window system delivers, and NSEvent +eventWithCGEvent:, and a
// +keyEventWithType:... event that was posted and dequeued, which is untested) a menu takes a letter equivalent the way the
// documentation says: the equivalent asks for Shift when it is uppercase or its mask has Shift, the event must have Shift
// exactly then, and the letter is compared ignoring case. So "b" with Command takes Command+b and not Command+Shift+b,
// "b" with Command and Shift (or "B" with Command) takes Command+Shift+b and not Command+b. Command, Option and Control
// must match exactly as before; Caps Lock, Option and Control with letters were not probed. An equivalent that is not a
// letter keeps the rule above, and so does every event built with +keyEventWithType:... that was not posted through the queue.
// Evidence: black-box observation on macOS 26.1 (tier 2, probe p31-keyequiv-matrix.m, output lines "[I:y:c]",
// "[I:y:cs]", "[I:Y:c]", "[I:Y:cs]", "[A:b:cs B:b:c]" and "[B:b:c A:b:cs]": real Cmd and real CmdShift columns). It is also
// consistent with Command+B performing Build on a Mac in the menu of a real application that lists Analyze ("b",
// Command and Shift) before Build ("b", Command), if such an application sets its items as it does under this AppKit
// (an inference, not part of the probe).
// The "real" rows pinned from macOS 26.7.3 in appkit-menu-key-equivalent-shifted-characters.m do not contradict this:
// they were made by copying the characters and flags of a CGEvent-made event into +keyEventWithType:..., so they describe
// hand-built events. The same rule for events that really come from a CGEvent was confirmed on macOS 26.7.3 and 10.14.4
// (tier 2): the test appkit-menu-key-equivalent-cgevents.m passes unchanged on both, and a "z", "b" or "y" item with Command
// and Shift takes the Command+Shift event and not the Command one, which is the opposite for the hand-built events.
// Test: appkit-menu-key-equivalent-cgevents.m
static inline BOOL NSKeyEquivalentMatchesCGEvent(NSString *key, NSUInteger itemMask, NSEvent *event) {
    if (!NSKeyEquivalentIsLetter(key))
        return NSKeyEquivalentMatchesEvent(key, itemMask, event);

    NSString *lower = [key lowercaseString];
    const NSUInteger exactModifiers = NSCommandKeyMask | NSAlternateKeyMask | NSControlKeyMask;
    NSUInteger flags = [event modifierFlags];
    BOOL wantsShift = ![key isEqualToString: lower] || (itemMask & NSShiftKeyMask) != 0;

    if ((flags & exactModifiers) != (itemMask & exactModifiers) || wantsShift != ((flags & NSShiftKeyMask) != 0))
        return NO;
    return [lower isEqualToString: [[event charactersIgnoringModifiers] lowercaseString]];
}
