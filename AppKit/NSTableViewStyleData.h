/* Copyright (C) 2026 Lubos Dolezel */

#import <AppKit/NSTableView.h>

typedef NS_ENUM(NSInteger, NSTableViewEffectiveStyle) {
    NSTableViewEffectiveStylePlain = 1,
    NSTableViewEffectiveStyleFullWidth = 2,
    NSTableViewEffectiveStyleInset = 3,
    NSTableViewEffectiveStyleInsetWithoutRowBackground = 4,
    NSTableViewEffectiveStyleSourceList = 5,
    NSTableViewEffectiveStyleCompactSourceList = 6,
};

@interface NSTableViewStyleData : NSObject <NSCopying> {
    NSTableViewEffectiveStyle _effectiveStyle;
    NSTableViewRowSizeStyle _rowSizeStyle;
    CGFloat _rowHeight, _groupRowHeight, _headerHeight;
    NSSize _intercellSpacing;
    CGFloat _intergroupSpacing, _topPadding, _bottomPadding;
    CGFloat _rowContentPadding, _rowContentInset, _rowBackgroundInset, _cornerRadius;
    NSInteger _selectionMaterial;
    CGFloat _rowActionsGroupSpacing, _rowActionButtonSpacing, _rowActionButtonCornerRadius;
    CGFloat _indentationPerLevel, _disclosureButtonLeadingSpacing, _disclosureButtonWidth, _disclosureButtonTrailingSpacing;
    BOOL _wantsUniformInsetsForSingleColumn, _wantsSolariumAppearance;
}

@property NSTableViewEffectiveStyle effectiveStyle;
@property NSTableViewRowSizeStyle rowSizeStyle;
@property (readonly) NSTableViewStyle tableViewStyle;
@property (readonly) BOOL hasInsetContent;
@property (readonly) BOOL hasPaddedContent;
@property (readonly) BOOL isSourceList;
@property CGFloat rowHeight;
@property CGFloat groupRowHeight;
@property CGFloat headerHeight;
@property NSSize intercellSpacing;
@property CGFloat intergroupSpacing;
@property CGFloat topPadding;
@property CGFloat bottomPadding;
@property BOOL wantsUniformInsetsForSingleColumn;
@property CGFloat rowContentPadding;
@property CGFloat rowContentInset;
@property CGFloat rowBackgroundInset;
@property CGFloat cornerRadius;
@property NSInteger selectionMaterial;
@property CGFloat rowActionsGroupSpacing;
@property CGFloat rowActionButtonSpacing;
@property CGFloat rowActionButtonCornerRadius;
@property CGFloat indentationPerLevel;
@property CGFloat disclosureButtonLeadingSpacing;
@property CGFloat disclosureButtonWidth;
@property CGFloat disclosureButtonTrailingSpacing;
@property BOOL wantsSolariumAppearance;

+ (instancetype) defaultStyleData;
- (instancetype) initWithEffectiveStyle: (NSTableViewEffectiveStyle) style;
- (instancetype) initWithEffectiveStyle: (NSTableViewEffectiveStyle) style
                          rowSizeStyle: (NSTableViewRowSizeStyle) rowSize;
- (instancetype) initWithEffectiveStyle: (NSTableViewEffectiveStyle) style
               wantsSolariumAppearance: (BOOL) solarium;
- (instancetype) initWithEffectiveStyle: (NSTableViewEffectiveStyle) style
                           rowSizeStyle: (NSTableViewRowSizeStyle) rowSize
                wantsSolariumAppearance: (BOOL) solarium;
@end

// The fill of a selected row of a table or outline view.
NSColor *_NSTableSelectionColor(NSTableViewSelectionHighlightStyle style, BOOL emphasized);
