/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
#import <CoreFoundation/CoreFoundation.h>
#include <stdbool.h>

// Whether the text has a character that can set a right-to-left direction. A line without one, in a paragraph that is
// not right-to-left itself, is laid out without the bidirectional algorithm.
static inline bool KTNeedsBidi(const UniChar *text, CFIndex length) {
    for (CFIndex i = 0; i < length; i++) {
        UniChar c = text[i];
        if (c < 0x0590)
            continue;
        // Right-to-left letters and digits (U+D802, U+D803, U+D83A and U+D83B lead the right-to-left blocks beyond the
        // BMP) and the marks, embeddings, overrides and isolates that set that direction.
        if (c <= 0x08FF || c == 0x200F || c == 0x202B || c == 0x202E || c == 0x2067 || (c >= 0xFB1D && c <= 0xFDFF) ||
            (c >= 0xFE70 && c <= 0xFEFE) || c == 0xD802 || c == 0xD803 || c == 0xD83A || c == 0xD83B)
            return true;
    }
    return false;
}
