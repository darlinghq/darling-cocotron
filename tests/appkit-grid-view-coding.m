/* Copyright (c) 2026 Darling Developers

 Permission is hereby granted, free of charge, to any person obtaining a copy of
 this software and associated documentation files (the "Software"), to deal in
 the Software without restriction, including without limitation the rights to
 use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of
 the Software, and to permit persons to whom the Software is furnished to do so,
 subject to the following conditions:

 The above copyright notice and this permission notice shall be included in all
 copies or substantial portions of the Software.

 THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
 IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS
 FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR
 COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER
 IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN
 CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE. */

#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

int main(void) {
    @autoreleasepool {
        CHECK([NSGridView conformsToProtocol: @protocol(NSCoding)]);
        CHECK([NSGridRow conformsToProtocol: @protocol(NSCoding)]);
        CHECK([NSGridColumn conformsToProtocol: @protocol(NSCoding)]);
        CHECK([NSGridCell conformsToProtocol: @protocol(NSCoding)]);

        NSGridView *grid = [[[NSGridView alloc] initWithFrame: NSMakeRect(10, 20, 300, 120)] autorelease];
        NSGridRow *row = [[[NSGridRow alloc] init] autorelease];
        NSGridColumn *col = [[[NSGridColumn alloc] init] autorelease];
        NSGridCell *cell = [[[NSGridCell alloc] init] autorelease];

        NSArray *archivedArray = [NSArray arrayWithObjects: grid, row, col, cell, nil];
        NSMutableData *data = [NSMutableData data];
        NSKeyedArchiver *archiver = [[[NSKeyedArchiver alloc] initForWritingWithMutableData: data] autorelease];
        [archiver encodeObject: archivedArray forKey: @"root"];
        [archiver finishEncoding];

        BOOL raised = NO;
        NSArray *decoded = nil;
        @try {
            NSKeyedUnarchiver *unarchiver = [[[NSKeyedUnarchiver alloc] initForReadingWithData: data] autorelease];
            decoded = [unarchiver decodeObjectForKey: @"root"];
        } @catch (NSException *e) {
            raised = YES;
            fprintf(stderr, "Exception: %s: %s\n", [[e name] UTF8String], [[e reason] UTF8String]);
        }

        CHECK(!raised);
        CHECK([decoded isKindOfClass: [NSArray class]]);
        CHECK([decoded count] == 4);
        CHECK([[decoded objectAtIndex: 0] isKindOfClass: [NSGridView class]]);
        CHECK(NSEqualRects([[decoded objectAtIndex: 0] frame], NSMakeRect(10, 20, 300, 120)));
        CHECK([[decoded objectAtIndex: 1] isKindOfClass: [NSGridRow class]]);
        CHECK([[decoded objectAtIndex: 2] isKindOfClass: [NSGridColumn class]]);
        CHECK([[decoded objectAtIndex: 3] isKindOfClass: [NSGridCell class]]);
    }
    if (failures == 0)
        printf("PASS: appkit-grid-view-coding\n");
    return failures ? 1 : 0;
}
