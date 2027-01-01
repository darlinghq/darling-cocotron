/* Copyright (C) 2026 Lubos Dolezel */

#import <AppKit/AppKit.h>
#include <stdio.h>

@protocol TableStyleData <NSObject, NSCopying>
+ (instancetype) alloc;
+ (instancetype) defaultStyleData;
- (instancetype) initWithEffectiveStyle: (NSInteger) style
                           rowSizeStyle: (NSTableViewRowSizeStyle) rowSize
                wantsSolariumAppearance: (BOOL) solarium;
@property NSInteger effectiveStyle;
@property NSTableViewRowSizeStyle rowSizeStyle;
@property BOOL wantsSolariumAppearance;
@property CGFloat rowHeight;
@property CGFloat rowContentInset;
@property (readonly) BOOL hasInsetContent;
@property (readonly) BOOL isSourceList;
@property (readonly) NSTableViewStyle tableViewStyle;
@property (readonly) CGFloat cornerRadius;
@property (readonly) CGFloat rowActionsGroupSpacing;
@property (readonly) NSSize intercellSpacing;
@end

int main(void)
{
    @autoreleasepool {
        Class<TableStyleData> styleClass = (Class<TableStyleData>)NSClassFromString(@"NSTableViewStyleData");
        if (!styleClass) {
            puts("FAIL: missing NSTableViewStyleData");
            return 1;
        }

        id<TableStyleData> defaults = [styleClass defaultStyleData];
        BOOL defaultStyle = defaults == [styleClass defaultStyleData] &&
            defaults.tableViewStyle == NSTableViewStyleInset &&
            defaults.hasInsetContent && defaults.rowHeight == 24 &&
            NSEqualSizes(defaults.intercellSpacing, NSMakeSize(17, 0));

        id<TableStyleData> sidebar = [[styleClass alloc] initWithEffectiveStyle:5
            rowSizeStyle:NSTableViewRowSizeStyleMedium wantsSolariumAppearance:NO];
        BOOL sourceList = sidebar.tableViewStyle == NSTableViewStyleSourceList &&
            sidebar.isSourceList && sidebar.rowHeight == 28 &&
            sidebar.cornerRadius == 5 && sidebar.rowActionsGroupSpacing == 8;

        id<TableStyleData> copy = [sidebar copyWithZone:NULL];
        copy.rowHeight = 99;
        copy.effectiveStyle = sidebar.effectiveStyle;
        BOOL sameStyle = copy.rowHeight == 99;
        copy.wantsSolariumAppearance = YES;
        BOOL updatedAppearance = copy.rowHeight == 32 && copy.cornerRadius == 8 &&
            copy.rowActionsGroupSpacing == 0;
        copy.rowContentInset = 0;
        BOOL independentCopy = copy != sidebar && !copy.hasInsetContent && sidebar.hasInsetContent &&
            sidebar.rowHeight == 28;
        copy.rowSizeStyle = NSTableViewRowSizeStyleLarge;
        BOOL updatedSize = copy.rowHeight == 40 && copy.hasInsetContent;

        BOOL invalidSize = NO;
        @try {
            copy.rowSizeStyle = NSTableViewRowSizeStyleDefault;
        } @catch (NSException *exception) {
            invalidSize = [exception.name isEqualToString:NSInternalInconsistencyException];
        }
        [copy release];
        [sidebar release];

        BOOL passed = defaultStyle && sourceList && sameStyle && updatedAppearance &&
            independentCopy && updatedSize && invalidSize;
        printf("%s: table style defaults, source list, copy, mutations and invalid row size\n",
               passed ? "PASS" : "FAIL");
        return passed ? 0 : 1;
    }
}
