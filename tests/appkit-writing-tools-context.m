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

// https://developer.apple.com/documentation/appkit/nswritingtoolscoordinator/context
// The context copies the string, keeps the range and has its own identifier. With no Writing Tools to
// assess the text, resolvedRange is the given range: a quirk observed on macOS 26.7.3, where Apple's page
// says the location starts as NSNotFound. Built without ARC.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int g_failures;
#define EXPECT(cond) do { \
        if (!(cond)) { printf("FAIL %d: %s\n", __LINE__, #cond); g_failures++; } \
    } while (0)

int main(void) {
    @autoreleasepool {
        NSMutableAttributedString *text = [[NSMutableAttributedString alloc] initWithString: @"one two three"];
        NSWritingToolsCoordinatorContext *context =
                [[NSWritingToolsCoordinatorContext alloc] initWithAttributedString: text range: NSMakeRange(4, 3)];
        [[text mutableString] setString: @"changed"];
        [text release];

        EXPECT([[[context attributedString] string] isEqualToString: @"one two three"]);
        EXPECT(NSEqualRanges([context range], NSMakeRange(4, 3)));
        EXPECT(NSEqualRanges([context resolvedRange], NSMakeRange(4, 3)));
        EXPECT([[context identifier] isKindOfClass: [NSUUID class]]);
        EXPECT([[context identifier] isEqual: [context identifier]]);

        NSWritingToolsCoordinatorContext *other = [[NSWritingToolsCoordinatorContext alloc]
                initWithAttributedString: [context attributedString]
                                   range: [context range]];
        EXPECT(![[other identifier] isEqual: [context identifier]]);
        [other release];
        [context release];
    }
    printf(g_failures ? "FAIL\n" : "PASS\n");
    return g_failures ? 1 : 0;
}
