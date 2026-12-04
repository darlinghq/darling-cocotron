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

@interface NSObject (PR31TestBinder)
- (void) applyFromCell: (id) cell inRow: (NSInteger) row;
@end

@interface KVBValueModel : NSObject {
    id _val;
}
- (id) val;
- (void) setVal: (id) v;
@end

@implementation KVBValueModel
- (void) dealloc {
    [_val release];
    [super dealloc];
}
- (id) val {
    return _val;
}
- (void) setVal: (id) v {
    if (_val != v) {
        [_val release];
        _val = [v retain];
    }
}
@end

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];

        KVBValueModel *model = [[[KVBValueModel alloc] init] autorelease];
        NSTextFieldCell *cell = [[[NSTextFieldCell alloc] initTextCell: @"initial"] autorelease];
        BOOL raised = NO;
        @try {
            [cell bind: @"value" toObject: model withKeyPath: @"val" options: nil];
            CHECK([cell objectValue] == nil);
            CHECK([[cell stringValue] isEqualToString: @""]);

            model.val = @"hello";
            CHECK([[cell objectValue] isEqual: @"hello"]);
            CHECK([[cell stringValue] isEqualToString: @"hello"]);

            model.val = nil;
            CHECK([cell objectValue] == nil);
            CHECK([[cell stringValue] isEqualToString: @""]);

            model.val = [NSNumber numberWithInteger: 42];
            CHECK([[cell objectValue] isEqual: [NSNumber numberWithInteger: 42]]);
            CHECK([[cell stringValue] isEqualToString: @"42"]);

            NSDate *date = [NSDate dateWithTimeIntervalSinceReferenceDate: 1000.0];
            model.val = date;
            CHECK([[cell objectValue] isEqual: date]);

            NSNumberFormatter *fmt = [[[NSNumberFormatter alloc] init] autorelease];
            [fmt setNumberStyle: NSNumberFormatterDecimalStyle];
            [cell setFormatter: fmt];
            model.val = [NSNumber numberWithInteger: 1234];
            CHECK([[cell objectValue] isEqual: [NSNumber numberWithInteger: 1234]]);
            CHECK([[cell stringValue] isEqualToString: [fmt stringForObjectValue: model.val]]);
            model.val = nil;
            CHECK([cell objectValue] == nil);
            CHECK([[cell stringValue] isEqualToString: @""]);
        } @catch (NSException *e) {
            raised = YES;
            fprintf(stderr, "Exception: %s: %s\n", [[e name] UTF8String], [[e reason] UTF8String]);
        }
        [cell unbind: @"value"];
        CHECK(!raised);

        // NSTableColumn with NSTextFieldCell dataCell bound to an NSArrayController with nil / NSNumber rows
        KVBValueModel *row0 = [[[KVBValueModel alloc] init] autorelease];
        KVBValueModel *row1 = [[[KVBValueModel alloc] init] autorelease];
        [row0 setVal: nil];
        [row1 setVal: [NSNumber numberWithInt: 99]];
        NSArrayController *ac = [[[NSArrayController alloc] init] autorelease];
        [ac setContent: [NSArray arrayWithObjects: row0, row1, nil]];

        NSTableView *table = [[[NSTableView alloc] initWithFrame: NSMakeRect(0, 0, 200, 100)] autorelease];
        NSTableColumn *col = [[[NSTableColumn alloc] initWithIdentifier: @"val"] autorelease];
        [table addTableColumn: col];
        [col bind: @"value" toObject: ac withKeyPath: @"arrangedObjects.val" options: nil];
        [table reloadData];

        raised = NO;
        @try {
            NSCell *c0 = [table preparedCellAtColumn: 0 row: 0];
            CHECK([c0 objectValue] == nil);
            NSCell *c1 = [table preparedCellAtColumn: 0 row: 1];
            CHECK([[c1 objectValue] isEqual: [NSNumber numberWithInt: 99]]);

            // Reverse write from cell back through Darling's multiple value binder (not on macOS)
            if ([col respondsToSelector: @selector(_binderForBinding:create:)]) {
                [c1 setObjectValue: [NSNumber numberWithInt: 777]];
                id colBinder = [col performSelector: @selector(_binderForBinding:create:)
                                         withObject: @"value"
                                         withObject: nil];
                [colBinder applyFromCell: c1 inRow: 1];
                CHECK([[row1 val] isEqual: [NSNumber numberWithInt: 777]]);
            }
        } @catch (NSException *e) {
            raised = YES;
            fprintf(stderr, "Table exception: %s: %s\n", [[e name] UTF8String], [[e reason] UTF8String]);
        }
        [col unbind: @"value"];
        CHECK(!raised);

        // NSTextField control binding nil and numeric values
        KVBValueModel *tfModel = [[[KVBValueModel alloc] init] autorelease];
        NSTextField *tf = [[[NSTextField alloc] initWithFrame: NSMakeRect(0, 0, 100, 22)] autorelease];
        raised = NO;
        @try {
            [tf bind: @"value" toObject: tfModel withKeyPath: @"val" options: nil];
            CHECK([tf objectValue] == nil);
            tfModel.val = @"world";
            CHECK([[tf stringValue] isEqualToString: @"world"]);
            tfModel.val = nil;
            CHECK([tf objectValue] == nil);
            tfModel.val = [NSNumber numberWithInt: 7];
            CHECK([[tf objectValue] isEqual: [NSNumber numberWithInt: 7]]);
        } @catch (NSException *e) {
            raised = YES;
            fprintf(stderr, "TextField exception: %s: %s\n", [[e name] UTF8String], [[e reason] UTF8String]);
        }
        [tf unbind: @"value"];
        CHECK(!raised);
    }
    if (failures == 0)
        printf("PASS: appkit-textfield-cell-value-binding\n");
    return failures ? 1 : 0;
}
