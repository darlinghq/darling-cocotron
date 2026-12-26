/*
 This file is part of Darling.

 Copyright (C) 2026 Darling Developers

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

#import <AppKit/NSWritingToolsCoordinatorContext.h>

@implementation NSWritingToolsCoordinatorContext

- (instancetype) initWithAttributedString: (NSAttributedString *) attributedString
                                    range: (NSRange) range
{
    if ((self = [super init])) {
        _attributedString = [attributedString copy];
        _range = range;
        _identifier = [[NSUUID alloc] init];
    }
    return self;
}

- (void) dealloc {
    [_attributedString release];
    [_identifier release];
    [super dealloc];
}

- (NSAttributedString *) attributedString {
    return _attributedString;
}

- (NSRange) range {
    return _range;
}

// QUIRK: a new context answers the range it was created with, although Apple's page says the location
// starts as NSNotFound. Evidence: black-box observation (tier 2) through the public API on macOS 26.7.3
// (25G342), https://github.com/cristim/darling/actions/runs/51249785941. Test:
// tests/appkit-writing-tools-context.m.
- (NSRange) resolvedRange {
    return _range;
}

- (NSUUID *) identifier {
    return _identifier;
}

@end
