// Copyright (C) 2026 Lubos Dolezel
#import <AppKit/NSScrollView.h>
#import <AppKit/NSToolbar.h>
#import <AppKit/NSToolbarView.h>
#import <AppKit/NSWindow.h>

// The SPI protocol of views that register with -registerScrollViewSeparatorTrackingAdapter:.
@protocol NSScrollViewSeparatorTrackingAdapter
- (NSRect) scrollViewFrame;
- (BOOL) hasScrolledContentsUnderTitlebar;
@end

@interface NSWindow (NSWindowFullSizeContent)
- (BOOL) _hasFullSizeContentView;
- (NSWindowToolbarStyle) _effectiveToolbarStyle;
- (BOOL) _toolbarShowsIconsOnly;
- (CGFloat) _toolbarHeightWithItemViewsOfHeight: (CGFloat) viewHeight;
- (CGFloat) _contentCoverHeight;
- (void) _contentLayoutRectMayHaveChanged;
- (void) _updateAutomaticScrollViewInsets;
- (BOOL) _hasScrolledContentUnderTitlebar;
- (void) _scrolledContentUnderTitlebarMayHaveChanged;
- (BOOL) _toolbarLeavesEmptyPartsToContent;
@end

@interface NSWindow (NSWindowContentLayoutGuideUpdate)
- (void) _updateContentLayoutGuide;
@end

@interface NSScrollView (NSWindowFullSizeContent)
- (void) _updateAutomaticContentInsets;
- (BOOL) _hasContentScrolledUnderTopInset;
@end

@interface NSToolbar (NSWindowFullSizeContent)
- (NSToolbarView *) _view;
@end
