/*
 * Copyright (C) 2027 Lubos Dolezel
 *
 * Darling is free software: you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation, either version 3 of the License, or
 * (at your option) any later version.
 */
#import <AppKit/NSAppleScriptExtensions.h>
#import <Foundation/NSAttributedString.h>
#import <Foundation/NSString.h>

@implementation NSAppleScript (NSExtensions)

- (NSAttributedString *) richTextSource {
    NSString *source = [self isCompiled] ? [self source] : nil;
    return source != nil ? [[[NSAttributedString alloc] initWithString: source] autorelease] : nil;
}

@end
