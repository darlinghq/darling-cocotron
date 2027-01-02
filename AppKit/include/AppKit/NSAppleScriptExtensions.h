/*
 * Copyright (C) 2027 Lubos Dolezel
 *
 * Darling is free software: you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation, either version 3 of the License, or
 * (at your option) any later version.
 */
#import <Foundation/NSAppleScript.h>

@class NSAttributedString;

@interface NSAppleScript (NSExtensions)

// The source of a compiled script, or nil. Darling has no styles for AppleScript, so the text is plain.
@property(nullable, readonly, copy) NSAttributedString *richTextSource;

@end
