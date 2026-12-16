/* Copyright (C) 2026 Lubos Dolezel */

#import <AppKit/NSTableView.h>
#import <dispatch/dispatch.h>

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

@implementation NSTableViewStyleData

@synthesize effectiveStyle = _effectiveStyle, rowSizeStyle = _rowSizeStyle;
@synthesize rowHeight = _rowHeight, groupRowHeight = _groupRowHeight, headerHeight = _headerHeight;
@synthesize intercellSpacing = _intercellSpacing, intergroupSpacing = _intergroupSpacing;
@synthesize topPadding = _topPadding, bottomPadding = _bottomPadding;
@synthesize wantsUniformInsetsForSingleColumn = _wantsUniformInsetsForSingleColumn;
@synthesize rowContentPadding = _rowContentPadding, rowContentInset = _rowContentInset;
@synthesize rowBackgroundInset = _rowBackgroundInset, cornerRadius = _cornerRadius;
@synthesize selectionMaterial = _selectionMaterial;
@synthesize rowActionsGroupSpacing = _rowActionsGroupSpacing, rowActionButtonSpacing = _rowActionButtonSpacing;
@synthesize rowActionButtonCornerRadius = _rowActionButtonCornerRadius, indentationPerLevel = _indentationPerLevel;
@synthesize disclosureButtonLeadingSpacing = _disclosureButtonLeadingSpacing, disclosureButtonWidth = _disclosureButtonWidth;
@synthesize disclosureButtonTrailingSpacing = _disclosureButtonTrailingSpacing;
@synthesize wantsSolariumAppearance = _wantsSolariumAppearance;

+ (instancetype) defaultStyleData {
    // No dispatch_once: the ppc slice has no Blocks.
    static NSTableViewStyleData *defaultData;
    @synchronized([NSTableViewStyleData class]) {
        if (defaultData == nil) {
            defaultData = [[NSTableViewStyleData alloc] initWithEffectiveStyle: NSTableViewEffectiveStyleInset];
        }
    }
    return defaultData;
}

- (instancetype) initWithEffectiveStyle: (NSTableViewEffectiveStyle) style {
    return [self initWithEffectiveStyle: style rowSizeStyle: NSTableViewRowSizeStyleCustom wantsSolariumAppearance: NO];
}

- (instancetype) initWithEffectiveStyle: (NSTableViewEffectiveStyle) style
                          rowSizeStyle: (NSTableViewRowSizeStyle) rowSize {
    return [self initWithEffectiveStyle: style rowSizeStyle: rowSize wantsSolariumAppearance: NO];
}

- (instancetype) initWithEffectiveStyle: (NSTableViewEffectiveStyle) style
               wantsSolariumAppearance: (BOOL) solarium {
    return [self initWithEffectiveStyle: style rowSizeStyle: NSTableViewRowSizeStyleCustom wantsSolariumAppearance: solarium];
}

// QUIRK: Changing the effective style, row size or appearance resets the layout metrics.
// Evidence: native macOS 26.7.3 black-box tests (tier 2), tests/table-view-style-data.m.
- (void) _updateMetricsForStyle: (NSTableViewEffectiveStyle) style
                        rowSize: (NSTableViewRowSizeStyle) rowSize
                       solarium: (BOOL) solarium {
    BOOL plain = style < 0 || style == NSTableViewEffectiveStylePlain;
    BOOL inset = style == NSTableViewEffectiveStyleInset ||
        style == NSTableViewEffectiveStyleInsetWithoutRowBackground;
    BOOL sourceList = style == NSTableViewEffectiveStyleSourceList;
    BOOL compactSourceList = style == NSTableViewEffectiveStyleCompactSourceList;
    BOOL insetBackground = style == NSTableViewEffectiveStyleInset || sourceList || compactSourceList;

    if (sourceList && (rowSize < NSTableViewRowSizeStyleCustom || rowSize > NSTableViewRowSizeStyleLarge)) {
        [NSException raise: NSInternalInconsistencyException format: @"Invalid source list row size %ld", (long)rowSize];
    }

    _effectiveStyle = style;
    _rowSizeStyle = rowSize;
    _wantsSolariumAppearance = solarium;
    _rowHeight = plain ? 17 : 24;
    _groupRowHeight = plain ? 25 : 28;
    _headerHeight = _groupRowHeight;
    _intercellSpacing = plain ? NSMakeSize(3, 2) : NSMakeSize(17, 0);
    _intergroupSpacing = plain ? 0 : 20;
    _topPadding = inset ? 5 : 0;
    _bottomPadding = inset ? 10 : 0;
    _wantsUniformInsetsForSingleColumn = inset || compactSourceList;
    _rowContentPadding = plain ? 0 : 6;
    _rowContentInset = inset || sourceList ? 10 : 0;
    _rowBackgroundInset = insetBackground ? 10 : 0;
    _cornerRadius = insetBackground ? (solarium ? 8 : 5) : 0;
    _selectionMaterial = sourceList || compactSourceList ? 4 : 0;
    _rowActionsGroupSpacing = insetBackground && !solarium ? 8 : 0;
    _rowActionButtonSpacing = insetBackground && !solarium ? 2 : 0;
    _rowActionButtonCornerRadius = _rowActionButtonSpacing;
    _indentationPerLevel = plain ? 16 : 13;
    _disclosureButtonLeadingSpacing = 2;
    _disclosureButtonWidth = plain ? 12 : 13;
    _disclosureButtonTrailingSpacing = plain ? 4 : 0;

    if (sourceList) {
        if (rowSize >= NSTableViewRowSizeStyleMedium)
            _rowHeight += (rowSize - NSTableViewRowSizeStyleSmall) * (solarium ? 8 : 4);
        _groupRowHeight = 19;
        _intergroupSpacing = 13;
        _topPadding = 10;
        _bottomPadding = 10;
    } else if (compactSourceList) {
        _rowHeight = 22;
        _groupRowHeight = 22;
        _headerHeight = 22;
        _intercellSpacing = NSMakeSize(6, 0);
        _intergroupSpacing = 0;
        _topPadding = 5;
        _bottomPadding = 5;
        _rowContentPadding = 9;
        _rowContentInset = 5;
        _rowBackgroundInset = 5;
        _cornerRadius = solarium ? 8 : 4;
    }
}

- (instancetype) initWithEffectiveStyle: (NSTableViewEffectiveStyle) style
                           rowSizeStyle: (NSTableViewRowSizeStyle) rowSize
                wantsSolariumAppearance: (BOOL) solarium {
    if ((self = [super init])) {
        @try {
            [self _updateMetricsForStyle: style rowSize: rowSize solarium: solarium];
        } @catch (id exception) {
            [self release];
            @throw;
        }
    }
    return self;
}

- (void) setEffectiveStyle: (NSTableViewEffectiveStyle) style {
    if (style != _effectiveStyle)
        [self _updateMetricsForStyle: style rowSize: _rowSizeStyle solarium: _wantsSolariumAppearance];
}

- (void) setRowSizeStyle: (NSTableViewRowSizeStyle) rowSize {
    if (rowSize != _rowSizeStyle)
        [self _updateMetricsForStyle: _effectiveStyle rowSize: rowSize solarium: _wantsSolariumAppearance];
}

- (void) setWantsSolariumAppearance: (BOOL) solarium {
    if (solarium != _wantsSolariumAppearance)
        [self _updateMetricsForStyle: _effectiveStyle rowSize: _rowSizeStyle solarium: solarium];
}

- (NSTableViewStyle) tableViewStyle {
    switch (_effectiveStyle) {
        case NSTableViewEffectiveStylePlain: return NSTableViewStylePlain;
        case NSTableViewEffectiveStyleFullWidth: return NSTableViewStyleFullWidth;
        case NSTableViewEffectiveStyleInset:
        case NSTableViewEffectiveStyleInsetWithoutRowBackground: return NSTableViewStyleInset;
        case NSTableViewEffectiveStyleSourceList: return NSTableViewStyleSourceList;
        default: return (NSTableViewStyle)-1;
    }
}

- (BOOL) hasInsetContent {
    return _rowContentInset > 0;
}

- (BOOL) hasPaddedContent {
    return _rowContentPadding > 0;
}

- (BOOL) isSourceList {
    return _effectiveStyle == NSTableViewEffectiveStyleSourceList || _effectiveStyle == NSTableViewEffectiveStyleCompactSourceList;
}

- (id) copyWithZone: (NSZone *) zone {
    return NSCopyObject(self, 0, zone);
}

@end
