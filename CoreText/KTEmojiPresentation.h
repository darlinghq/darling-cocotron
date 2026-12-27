/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
#import <CoreFoundation/CoreFoundation.h>
#include <stdbool.h>
#include <unicode/uchar.h>

// Whether the character at index is shown as a color emoji rather than as text: one with the Unicode property
// Emoji_Presentation, an emoji from U+1F300 on (black-box observation on macOS 26.7.3; test:
// tests/coretext-emoji-sequences.m), or an emoji followed by the emoji variation selector U+FE0F (UTS #51). U+FE0E asks for text.
static inline bool KTHasEmojiPresentation(const UniChar *characters, CFIndex length, CFIndex index) {
    UChar32 c = characters[index];
    CFIndex next = index + 1;
    if (c >= 0xD800 && c <= 0xDBFF && next < length && characters[next] >= 0xDC00 && characters[next] <= 0xDFFF) {
        c = 0x10000 + ((c - 0xD800) << 10) + (characters[next] - 0xDC00);
        next++;
    }
    // No character between these blocks, where CJK ideographs and Hangul are, is an emoji.
    if (c >= 0x3400 && c <= 0xD7FF)
        return false;
    if (next < length && characters[next] == 0xFE0E)
        return false;
    return u_hasBinaryProperty(c, UCHAR_EMOJI_PRESENTATION) ||
           // From U+1F300 on also those that are text by default.
           (c >= 0x1F300 && u_hasBinaryProperty(c, UCHAR_EMOJI)) ||
           (next < length && characters[next] == 0xFE0F && u_hasBinaryProperty(c, UCHAR_EMOJI));
}
