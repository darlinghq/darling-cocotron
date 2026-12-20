// Copyright (C) 2026 Darling developers
//
// A keyed archive of an NSTableView or NSOutlineView carries the intercell spacing, the selection
// highlight style, the row size style and, for an outline view, the indentation per level; the
// unarchived view reports them. Without the keys the documented defaults apply: spacing {3, 2},
// regular highlight, 16 points of indentation, and (as archives that predate row size styles) a
// custom row size style.
// Provenance: Apple's public NSTableView and NSOutlineView documentation; key names as seen in
// compiled nib structure and in GNUstep's keyed decoding (names only).
// Built without ARC:
//   clang -fno-objc-arc -framework AppKit appkit-table-decode-attributes.m
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c, name) do { \
        BOOL ok = (c); \
        printf("%s %s\n", ok ? "PASS" : "FAIL", name); \
        failures += !ok; \
    } while (0)

// Archived under the class name NSTableView / NSOutlineView, writing only the attribute keys.
@interface FakeTable : NSObject {
@public
    NSDictionary *keys;
}
@end

@implementation FakeTable
- (void) encodeWithCoder: (NSCoder *) coder {
    for (NSString *key in keys) {
        id value = [keys objectForKey: key];
        if ([key hasSuffix: @"Key"] || [key hasPrefix: @"NSIntercell"] || [key isEqual: @"NSRowHeight"])
            [coder encodeFloat: [value floatValue] forKey: key];
        else
            [coder encodeInt: [value intValue] forKey: key];
    }
}
- (void) dealloc {
    [keys release];
    [super dealloc];
}
@end

@interface FakeOutline : FakeTable
@end
@implementation FakeOutline
@end

@interface OneRow : NSObject <NSOutlineViewDataSource>
@end
@implementation OneRow
- (NSInteger) outlineView: (NSOutlineView *) o numberOfChildrenOfItem: (id) item { return item ? 0 : 1; }
- (id) outlineView: (NSOutlineView *) o child: (NSInteger) n ofItem: (id) item { return @"x"; }
- (BOOL) outlineView: (NSOutlineView *) o isItemExpandable: (id) item { return NO; }
- (id) outlineView: (NSOutlineView *) o objectValueForTableColumn: (NSTableColumn *) c byItem: (id) item {
    return @"x";
}
@end

static id unarchive(Class fake, NSString *className, NSDictionary *keys) {
    FakeTable *table = [[fake alloc] init];
    table->keys = [keys retain];
    NSMutableData *data = [NSMutableData data];
    NSKeyedArchiver *archiver = [[NSKeyedArchiver alloc] initForWritingWithMutableData: data];
    [archiver setClassName: className forClass: fake];
    [archiver encodeObject: table forKey: @"root"];
    [archiver finishEncoding];
    [archiver release];
    [table release];
    NSKeyedUnarchiver *unarchiver = [[NSKeyedUnarchiver alloc] initForReadingWithData: data];
    id view = [[unarchiver decodeObjectForKey: @"root"] retain];
    [unarchiver release];
    return [view autorelease];
}

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];

    // A source-list sidebar outline view as Interface Builder archives it (Notes' sidebar archives
    // indentation 16; 11 is a test value distinct from the default).
    NSDictionary *sidebar = [NSDictionary dictionaryWithObjectsAndKeys:
            [NSNumber numberWithFloat: 3.0], @"NSIntercellSpacingWidth",
            [NSNumber numberWithFloat: 0.0], @"NSIntercellSpacingHeight",
            [NSNumber numberWithInt: NSTableViewSelectionHighlightStyleSourceList],
                    @"NSTableViewSelectionHighlightStyle",
            [NSNumber numberWithInt: NSTableViewRowSizeStyleDefault], @"NSTableViewRowSizeStyle",
            [NSNumber numberWithFloat: 28.0], @"NSRowHeight",
            [NSNumber numberWithFloat: 11.0], @"NSOutlineViewIndentationPerLevelKey",
            nil];

    NSOutlineView *outline = unarchive([FakeOutline class], @"NSOutlineView", sidebar);
    CHECK([outline isKindOfClass: [NSOutlineView class]], "archive decodes as an NSOutlineView");
    CHECK(NSEqualSizes([outline intercellSpacing], NSMakeSize(3.0, 0.0)), "outline: intercell spacing {3, 0}");
    CHECK([outline selectionHighlightStyle] == NSTableViewSelectionHighlightStyleSourceList,
          "outline: source list selection highlight");
    CHECK([outline rowSizeStyle] == NSTableViewRowSizeStyleDefault, "outline: default row size style");
    // The Default row size style must not replace the archived row height in the laid-out rows.
    OneRow *source = [[OneRow alloc] init];
    [outline setDataSource: source];
    [outline reloadData];
    CHECK([outline numberOfRows] == 1, "outline: one row");
    CHECK(NSHeight([outline rectOfRow: 0]) == 28.0 + [outline intercellSpacing].height,
          "outline: laid-out row height is the archived 28 plus the intercell height");
    CHECK([outline indentationPerLevel] == 11.0, "outline: indentation per level 11");

    NSDictionary *spaced = [NSDictionary dictionaryWithObjectsAndKeys:
            [NSNumber numberWithFloat: 7.0], @"NSIntercellSpacingWidth",
            [NSNumber numberWithFloat: 5.0], @"NSIntercellSpacingHeight",
            [NSNumber numberWithInt: NSTableViewSelectionHighlightStyleNone],
                    @"NSTableViewSelectionHighlightStyle",
            [NSNumber numberWithInt: NSTableViewRowSizeStyleLarge], @"NSTableViewRowSizeStyle",
            nil];
    NSTableView *table = unarchive([FakeTable class], @"NSTableView", spaced);
    CHECK([table isKindOfClass: [NSTableView class]] && ![table isKindOfClass: [NSOutlineView class]],
          "archive decodes as an NSTableView");
    CHECK(NSEqualSizes([table intercellSpacing], NSMakeSize(7.0, 5.0)), "table: intercell spacing {7, 5}");
    CHECK([table selectionHighlightStyle] == NSTableViewSelectionHighlightStyleNone,
          "table: no selection highlight");
    CHECK([table rowSizeStyle] == NSTableViewRowSizeStyleLarge, "table: large row size style");

    // Absent keys: the documented defaults.
    NSTableView *bare = unarchive([FakeTable class], @"NSTableView", [NSDictionary dictionary]);
    CHECK(NSEqualSizes([bare intercellSpacing], NSMakeSize(3.0, 2.0)), "bare table: intercell spacing {3, 2}");
    CHECK([bare selectionHighlightStyle] == NSTableViewSelectionHighlightStyleRegular,
          "bare table: regular selection highlight");
    CHECK([bare rowSizeStyle] == NSTableViewRowSizeStyleCustom, "bare table: custom row size style");
    NSOutlineView *bareOutline = unarchive([FakeOutline class], @"NSOutlineView", [NSDictionary dictionary]);
    CHECK([bareOutline indentationPerLevel] == 16.0, "bare outline: indentation per level 16");

    [outline setDataSource: nil];
    [source release];
    [pool release];
    printf("appkit-table-decode-attributes: %s (%d failures)\n", failures ? "FAIL" : "PASS", failures);
    return failures ? 1 : 0;
}
