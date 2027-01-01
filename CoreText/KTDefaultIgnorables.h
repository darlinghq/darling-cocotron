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

#ifndef KT_DEFAULT_IGNORABLES_H
#define KT_DEFAULT_IGNORABLES_H

#include <stdbool.h>

// Unicode default-ignorable characters and format controls (BMP only) are invisible and take no room, whatever glyph the
// font has for them.
//
// QUIRK: which of them leave no glyph and which leave the font's space glyph without advance. Evidence: black-box
// CTLine calls on macOS 26.7.3 (tier 2), Helvetica and Menlo 12, "a" X "b" and X alone: U+034F, U+200C and U+200D keep a
// space glyph of zero advance (Helvetica); the others have no glyph in the middle or at the end of a run (string indices
// 0 and 2), and glyph 0xFFFF of zero advance when they start a run, which includes a string of nothing else. No fallback
// font is used for them. The Mongolian selectors U+180B-U+180E are drawn with a Mongolian font there and are not listed.
// Test: tests/coretext-default-ignorables.m
static inline bool KTIsZeroWidthBlankCharacter(unsigned short c)
{
    return c == 0x034F || c == 0x200C || c == 0x200D;
}

static inline bool KTIsDeletedCharacter(unsigned short c)
{
    return c == 0x00AD || c == 0x061C || c == 0x115F || c == 0x1160 || c == 0x17B4 || c == 0x17B5 || c == 0x200B ||
           c == 0x200E || c == 0x200F || (c >= 0x202A && c <= 0x202E) || (c >= 0x2060 && c <= 0x206F) || c == 0x3164 ||
           (c >= 0xFE00 && c <= 0xFE0F) || c == 0xFEFF || c == 0xFFA0 || (c >= 0xFFF0 && c <= 0xFFFB);
}

static inline bool KTIsDefaultIgnorableCharacter(unsigned short c)
{
    return KTIsZeroWidthBlankCharacter(c) || KTIsDeletedCharacter(c);
}

// The glyph of a deleted character that starts its run.
#define KT_DELETED_GLYPH 0xFFFF

#endif
