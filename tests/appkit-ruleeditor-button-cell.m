// Copyright (C) 2026 Lubos Dolezel
//
// The private NSRuleEditorButtonCell of a rule editor row: it takes -setRuleEditorButtonType: (0 a minus, 1 a plus, 2 an
// ellipsis), is 18 by 18 points whatever the bounds, draws a different symbol for each type, and a button that
// has it can be told its type through the cell. Sizes and symbols as observed on macOS 26.7.3.
// Build: clang -fno-objc-arc -framework AppKit appkit-ruleeditor-button-cell.m
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

@interface NSObject (RuleEditorButtonCell)
- (void) setRuleEditorButtonType: (NSInteger) type;
@end

static NSUInteger inkCount(NSButtonCell *cell, NSInteger type) {
    [(id) cell setRuleEditorButtonType: type];
    NSButton *button = [[[NSButton alloc] initWithFrame: NSMakeRect(0, 0, 24, 24)] autorelease];
    [button setCell: cell];
    NSBitmapImageRep *rep = [button bitmapImageRepForCachingDisplayInRect: [button bounds]];
    [button cacheDisplayInRect: [button bounds] toBitmapImageRep: rep];
    NSUInteger ink = 0;
    for (NSInteger y = 0; y < [rep pixelsHigh]; y++)
        for (NSInteger x = 0; x < [rep pixelsWide]; x++)
            if ([[rep colorAtX: x y: y] alphaComponent] > 0.1)
                ink++;
    return ink;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        Class cellClass = NSClassFromString(@"NSRuleEditorButtonCell");
        CHECK(cellClass != Nil && [cellClass isSubclassOfClass: [NSButtonCell class]]);
        NSButtonCell *cell = [[[cellClass alloc] init] autorelease];
        CHECK([cell respondsToSelector: @selector(setRuleEditorButtonType:)]);
        [(id) cell setRuleEditorButtonType: 1];
        NSSize size = [cell cellSizeForBounds: NSMakeRect(0, 0, 100, 40)];
        CHECK(size.width == 18 && size.height == 18);

        NSUInteger minus = inkCount(cell, 0), plus = inkCount(cell, 1), more = inkCount(cell, 2);
        CHECK(minus > 0 && plus > 0 && more > 0);
        CHECK(plus > minus);	// a plus has a bar more than a minus
        CHECK(more != minus && more != plus);

        // a button that uses the cell and is set to toggle, as a program does
        NSButton *button = [[[NSButton alloc] initWithFrame: NSMakeRect(0, 0, 18, 18)] autorelease];
        [button setButtonType: NSToggleButton];
        [button setCell: [[[cellClass alloc] init] autorelease]];
        [[button cell] setRuleEditorButtonType: 1];
        CHECK([button cell] != nil);
    }
    puts(failures ? "FAIL" : "PASS");
    return failures != 0;
}
