/* Copyright (C) 2026 Lubos Dolezel
 *
 * Licensed under the MIT license, the same as the rest of this project. */
#ifndef AppKit_NSTypeSelect_h
#define AppKit_NSTypeSelect_h

#include <CoreFoundation/CFLocale.h>
#include <CoreFoundation/CFString.h>

static inline Boolean NSTypeSelectCanContinue(double lastTime, double time)
{
    // GUESS: a pause longer than one second ends a search. The duration is the
    // existing table code's; the documentation gives none and it has not been measured.
    return time >= lastTime && time - lastTime <= 1.0;
}

static inline Boolean NSTypeSelectIsText(CFStringRef characters)
{
    CFIndex length = characters != NULL ? CFStringGetLength(characters) : 0;
    for (CFIndex i = 0; i < length; ++i) {
        UniChar c = CFStringGetCharacterAtIndex(characters, i);
        // NSEvent encodes function keys in the U+F700 to U+F747 range.
        if (c < ' ' || c == 0x7f || (c >= 0xf700 && c <= 0xf747))
            return false;
    }
    return length > 0;
}

static inline CFStringRef NSTypeSelectCopyFoldedString(CFStringRef string, CFLocaleRef locale)
{
    CFMutableStringRef folded = CFStringCreateMutableCopy(NULL, 0, string);
    // Fold whole strings before comparing so that supplementary letters case-fold too.
    CFStringNormalize(folded, kCFStringNormalizationFormC);
    CFStringFold(folded, kCFCompareCaseInsensitive | kCFCompareDiacriticInsensitive, locale);
    return folded;
}

static inline Boolean NSTypeSelectHasPrefix(CFStringRef name, CFStringRef foldedSearch, CFLocaleRef locale)
{
    CFIndex length = CFStringGetLength(foldedSearch);
    if (name == NULL || length == 0)
        return false;
    CFStringRef folded = NSTypeSelectCopyFoldedString(name, locale);
    Boolean found = CFStringHasPrefix(folded, foldedSearch);
    // A UTF-16 prefix must end between code points.
    if (found && length < CFStringGetLength(folded) &&
        CFStringIsSurrogateHighCharacter(CFStringGetCharacterAtIndex(folded, length - 1)) &&
        CFStringIsSurrogateLowCharacter(CFStringGetCharacterAtIndex(folded, length)))
        found = false;
    CFRelease(folded);
    return found;
}

#ifdef __OBJC__
#import <AppKit/NSEvent.h>

static inline NSString *NSTypeSelectCharactersForEvent(NSEvent *event)
{
    if ([event modifierFlags] & (NSCommandKeyMask | NSControlKeyMask))
        return nil;
    NSString *characters = [event characters];
#if defined(__clang__)
    CFStringRef text = (__bridge CFStringRef) characters;
#else
    CFStringRef text = (CFStringRef) characters;
#endif
    return NSTypeSelectIsText(text) ? characters : nil;
}

static inline NSString *NSTypeSelectExtend(NSString *current, NSString *characters)
{
    return current != nil ? [current stringByAppendingString: characters] : characters;
}
#endif

#endif
