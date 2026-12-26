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

// A grid view (as a nib has it) unarchives as an NSGridView with its frame and subviews, and its rows, columns and
// cells archive and unarchive as objects of their own classes, instead of being handled by a stub forwarder, which
// gives nothing back. Only what a plain view carries is checked for the grid view: the keys under which an archive
// holds rows, columns and cells are not documented, so a decoded grid view has none. The rows, columns and cells part
// runs where an object can be made with -init (macOS refuses it for these classes).
int main(void) {
    @autoreleasepool {
        NSGridView *grid = [[[NSGridView alloc] initWithFrame: NSMakeRect(10, 20, 300, 120)] autorelease];
        NSView *child = [[[NSView alloc] initWithFrame: NSMakeRect(5, 6, 70, 30)] autorelease];
        [grid addSubview: child];

        NSMutableData *data = [NSMutableData data];
        NSKeyedArchiver *archiver = [[[NSKeyedArchiver alloc] initForWritingWithMutableData: data] autorelease];
        [archiver encodeObject: grid forKey: @"root"];
        [archiver finishEncoding];

        BOOL raised = NO;
        NSGridView *decoded = nil;
        @try {
            NSKeyedUnarchiver *unarchiver = [[[NSKeyedUnarchiver alloc] initForReadingWithData: data] autorelease];
            decoded = [unarchiver decodeObjectForKey: @"root"];
        } @catch (NSException *e) {
            raised = YES;
            fprintf(stderr, "Exception: %s: %s\n", [[e name] UTF8String], [[e reason] UTF8String]);
        }
        CHECK(!raised);
        CHECK(decoded != nil);
        CHECK([decoded isKindOfClass: [NSGridView class]]);
        CHECK(NSEqualRects([decoded frame], NSMakeRect(10, 20, 300, 120)));
        CHECK([[decoded subviews] count] == 1);
        if ([[decoded subviews] count] == 1)
            CHECK(NSEqualRects([[[decoded subviews] objectAtIndex: 0] frame], NSMakeRect(5, 6, 70, 30)));

        Class classes[] = { [NSGridRow class], [NSGridColumn class], [NSGridCell class] };
        for (int i = 0; i < 3; i++) {
            id object = nil;
            @try {
                object = [[[classes[i] alloc] init] autorelease];
            } @catch (NSException *e) {
                continue;
            }
            if (object == nil)
                continue;
            NSData *archived = [NSKeyedArchiver archivedDataWithRootObject: object];
            CHECK(archived != nil);
            id copy = archived ? [NSKeyedUnarchiver unarchiveObjectWithData: archived] : nil;
            CHECK(copy != nil && [copy isKindOfClass: classes[i]]);
        }
    }
    if (failures == 0)
        printf("PASS: appkit-grid-view-coding\n");
    return failures ? 1 : 0;
}
