// Copyright (C) 2026 Lubos Dolezel
//
// Guest test: NSMatrix inserting and removing rows and columns (-insertColumn:withCells:, -insertColumn:,
// -addColumnWithCells:, -insertRow:withCells:, -addRowWithCells:, -removeColumn:, -removeRow:). The expected layouts
// are those macOS 26.7.3 (x86_64) gives: an index past the end appends, nil cells make new cells (shown as ~), and
// cells whose count is not the number of rows (columns) raise NSInternalInconsistencyException and leave the matrix
// as it was. No ARC.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failed;

static NSArray *cellsNamed(NSString *prefix, int count)
{
    NSMutableArray *cells = [NSMutableArray array];
    for (int i = 0; i < count; i++) {
        NSCell *cell = [[NSCell alloc] initTextCell: [NSString stringWithFormat: @"%@%d", prefix, i]];
        [cells addObject: cell];
        [cell release];
    }
    return cells;
}

static NSMatrix *make(int rows, int columns)
{
    NSMatrix *matrix = [[NSMatrix alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)
                                                  mode: NSTrackModeMatrix
                                             cellClass: [NSCell class]
                                          numberOfRows: rows
                                       numberOfColumns: columns];
    for (NSInteger r = 0; r < rows; r++)
        for (NSInteger c = 0; c < columns; c++)
            [[matrix cellAtRow: r column: c] setStringValue: [NSString stringWithFormat: @"o%ld%ld", (long) r, (long) c]];
    return matrix;
}

// "RxC [a,b | c,d] cells=N", rows separated by " | ", a cell without a string shown as ~
static NSString *layout(NSMatrix *matrix)
{
    NSMutableString *text = [NSMutableString stringWithFormat: @"%ldx%ld [", (long) [matrix numberOfRows],
                                                               (long) [matrix numberOfColumns]];
    for (NSInteger r = 0; r < [matrix numberOfRows]; r++) {
        for (NSInteger c = 0; c < [matrix numberOfColumns]; c++) {
            NSString *value = [[matrix cellAtRow: r column: c] stringValue];
            [text appendFormat: @"%@%@", c ? @"," : @"", [value length] ? value : @"~"];
        }
        if (r + 1 < [matrix numberOfRows])
            [text appendString: @" | "];
    }
    [text appendFormat: @"] cells=%lu", (unsigned long) [[matrix cells] count]];
    return text;
}

static void expect(NSMatrix *matrix, const char *name, BOOL raised, BOOL shouldRaise, const char *expected)
{
    NSString *got = layout(matrix);
    BOOL ok = raised == shouldRaise && [got isEqualToString: [NSString stringWithUTF8String: expected]];
    printf("%s: %s%s -> %s%s\n", ok ? "PASS" : "FAIL", name, shouldRaise ? " raises" : "", [got UTF8String],
           raised ? " (raised)" : "");
    if (!ok) {
        printf("    expected %s%s\n", expected, shouldRaise ? " (raised)" : "");
        failed = 1;
    }
}

int main(void)
{
    @autoreleasepool {
    { NSMatrix *m = make(0, 0); BOOL raised = NO; @try { [m insertColumn:0 withCells:cellsNamed(@"a", 3)]; } @catch (NSException *e) { raised = [[e name] isEqual: NSInternalInconsistencyException]; }
      expect(m, "empty insertColumn:0 withCells:3", raised, YES, "0x0 [] cells=0"); [m release]; }
    { NSMatrix *m = make(0, 0); BOOL raised = NO; @try { [m addColumnWithCells:cellsNamed(@"a", 2)]; } @catch (NSException *e) { raised = [[e name] isEqual: NSInternalInconsistencyException]; }
      expect(m, "empty addColumnWithCells:2", raised, YES, "0x0 [] cells=0"); [m release]; }
    { NSMatrix *m = make(0, 0); BOOL raised = NO; @try { [m insertRow:0 withCells:cellsNamed(@"a", 3)]; } @catch (NSException *e) { raised = [[e name] isEqual: NSInternalInconsistencyException]; }
      expect(m, "empty insertRow:0 withCells:3", raised, YES, "0x0 [] cells=0"); [m release]; }
    { NSMatrix *m = make(0, 0); BOOL raised = NO; @try { [m addRowWithCells:cellsNamed(@"a", 2)]; } @catch (NSException *e) { raised = [[e name] isEqual: NSInternalInconsistencyException]; }
      expect(m, "empty addRowWithCells:2", raised, YES, "0x0 [] cells=0"); [m release]; }
    { NSMatrix *m = make(2, 2); BOOL raised = NO; @try { [m insertColumn:1 withCells:cellsNamed(@"a", 2)]; } @catch (NSException *e) { raised = [[e name] isEqual: NSInternalInconsistencyException]; }
      expect(m, "2x2 insertColumn:1 withCells:2", raised, NO, "2x3 [o00,a0,o01 | o10,a1,o11] cells=6"); [m release]; }
    { NSMatrix *m = make(2, 2); BOOL raised = NO; @try { [m insertColumn:0 withCells:cellsNamed(@"a", 1)]; } @catch (NSException *e) { raised = [[e name] isEqual: NSInternalInconsistencyException]; }
      expect(m, "2x2 insertColumn:0 withCells:1", raised, YES, "2x2 [o00,o01 | o10,o11] cells=4"); [m release]; }
    { NSMatrix *m = make(2, 2); BOOL raised = NO; @try { [m insertColumn:0 withCells:cellsNamed(@"a", 3)]; } @catch (NSException *e) { raised = [[e name] isEqual: NSInternalInconsistencyException]; }
      expect(m, "2x2 insertColumn:0 withCells:3", raised, YES, "2x2 [o00,o01 | o10,o11] cells=4"); [m release]; }
    { NSMatrix *m = make(2, 2); BOOL raised = NO; @try { [m insertColumn:0 withCells:nil]; } @catch (NSException *e) { raised = [[e name] isEqual: NSInternalInconsistencyException]; }
      expect(m, "2x2 insertColumn:0 withCells:nil", raised, NO, "2x3 [~,o00,o01 | ~,o10,o11] cells=6"); [m release]; }
    { NSMatrix *m = make(2, 2); BOOL raised = NO; @try { [m insertColumn:4 withCells:cellsNamed(@"a", 2)]; } @catch (NSException *e) { raised = [[e name] isEqual: NSInternalInconsistencyException]; }
      expect(m, "2x2 insertColumn:4 withCells:2", raised, NO, "2x3 [o00,o01,a0 | o10,o11,a1] cells=6"); [m release]; }
    { NSMatrix *m = make(2, 2); BOOL raised = NO; @try { [m insertColumn:2]; } @catch (NSException *e) { raised = [[e name] isEqual: NSInternalInconsistencyException]; }
      expect(m, "2x2 insertColumn:2", raised, NO, "2x3 [o00,o01,~ | o10,o11,~] cells=6"); [m release]; }
    { NSMatrix *m = make(2, 2); BOOL raised = NO; @try { [m addColumnWithCells:cellsNamed(@"a", 2)]; } @catch (NSException *e) { raised = [[e name] isEqual: NSInternalInconsistencyException]; }
      expect(m, "2x2 addColumnWithCells:2", raised, NO, "2x3 [o00,o01,a0 | o10,o11,a1] cells=6"); [m release]; }
    { NSMatrix *m = make(2, 2); BOOL raised = NO; @try { [m insertRow:1 withCells:cellsNamed(@"a", 2)]; } @catch (NSException *e) { raised = [[e name] isEqual: NSInternalInconsistencyException]; }
      expect(m, "2x2 insertRow:1 withCells:2", raised, NO, "3x2 [o00,o01 | a0,a1 | o10,o11] cells=6"); [m release]; }
    { NSMatrix *m = make(2, 2); BOOL raised = NO; @try { [m insertRow:0 withCells:cellsNamed(@"a", 1)]; } @catch (NSException *e) { raised = [[e name] isEqual: NSInternalInconsistencyException]; }
      expect(m, "2x2 insertRow:0 withCells:1", raised, YES, "2x2 [o00,o01 | o10,o11] cells=4"); [m release]; }
    { NSMatrix *m = make(2, 2); BOOL raised = NO; @try { [m insertRow:3 withCells:cellsNamed(@"a", 2)]; } @catch (NSException *e) { raised = [[e name] isEqual: NSInternalInconsistencyException]; }
      expect(m, "2x2 insertRow:3 withCells:2", raised, NO, "3x2 [o00,o01 | o10,o11 | a0,a1] cells=6"); [m release]; }
    { NSMatrix *m = make(2, 2); BOOL raised = NO; @try { [m insertRow:0 withCells:nil]; } @catch (NSException *e) { raised = [[e name] isEqual: NSInternalInconsistencyException]; }
      expect(m, "2x2 insertRow:0 withCells:nil", raised, NO, "3x2 [~,~ | o00,o01 | o10,o11] cells=6"); [m release]; }
    { NSMatrix *m = make(2, 3); BOOL raised = NO; @try { [m removeColumn:1]; } @catch (NSException *e) { raised = [[e name] isEqual: NSInternalInconsistencyException]; }
      expect(m, "2x3 removeColumn:1", raised, NO, "2x2 [o00,o02 | o10,o12] cells=4"); [m release]; }
    { NSMatrix *m = make(2, 3); BOOL raised = NO; @try { [m removeColumn:0]; } @catch (NSException *e) { raised = [[e name] isEqual: NSInternalInconsistencyException]; }
      expect(m, "2x3 removeColumn:0", raised, NO, "2x2 [o01,o02 | o11,o12] cells=4"); [m release]; }
    { NSMatrix *m = make(3, 2); BOOL raised = NO; @try { [m removeRow:1]; } @catch (NSException *e) { raised = [[e name] isEqual: NSInternalInconsistencyException]; }
      expect(m, "3x2 removeRow:1", raised, NO, "2x2 [o00,o01 | o20,o21] cells=4"); [m release]; }
    { NSMatrix *m = make(0, 2); BOOL raised = NO; @try { [m insertColumn:0 withCells:cellsNamed(@"a", 2)]; } @catch (NSException *e) { raised = [[e name] isEqual: NSInternalInconsistencyException]; }
      expect(m, "0x2 insertColumn:0 withCells:2", raised, YES, "0x2 [] cells=0"); [m release]; }
    { NSMatrix *m = make(2, 0); BOOL raised = NO; @try { [m insertRow:0 withCells:cellsNamed(@"a", 2)]; } @catch (NSException *e) { raised = [[e name] isEqual: NSInternalInconsistencyException]; }
      expect(m, "2x0 insertRow:0 withCells:2", raised, YES, "2x0 [ | ] cells=0"); [m release]; }
    }
    printf(failed ? "FAILED\n" : "ALL PASSED\n");
    return failed;
}
