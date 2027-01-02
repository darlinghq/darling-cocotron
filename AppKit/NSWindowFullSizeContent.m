// Copyright (C) 2026 Lubos Dolezel
//
// Windows whose content view fills the whole window (NSWindowStyleMaskFullSizeContentView): the title bar and the
// toolbar lie over the content view, which learns what they cover from -[NSWindow contentLayoutRect] and from its safe
// area. The in-window menu strip, which macOS doesn't have, stays above the content view.
#import <AppKit/NSClipView.h>
#import <AppKit/NSLinkedOnOrAfter.h>
#import <AppKit/NSMainMenuView.h>
#import <AppKit/NSScrollView.h>
#import <AppKit/NSToolbar.h>
#import <AppKit/NSToolbarItem.h>
#import <AppKit/NSToolbarView.h>
#import <AppKit/NSView.h>
#import <AppKit/NSWindow.h>
#import <Foundation/NSHashTable.h>
#import "NSWindowFullSizeContent.h"

@interface NSWindow (NSWindowFullSizeContentPrivate)
- (BOOL) _hasInvisibleTitlebarForStyleMask: (NSUInteger) styleMask;
- (BOOL) hasMainMenu;
- (NSView *) _backgroundView;
@end

@interface NSView (NSWindowFullSizeContentPrivate)
- (BOOL) _updateSafeAreaConstants;
- (void) _updateSafeAreaConstantsBelow;
- (void) _collectSubtreeViewsInto: (NSMutableArray *) views;
@end

@interface NSToolbar (NSWindowFullSizeContentPrivate)
- (CGFloat) visibleHeight;
@end

// QUIRK: the title bar and toolbar of a window with a full-size content view have fixed heights for each toolbar style.
// Not documented. Evidence: black-box observation on macOS 26.7.3 x86_64 (tier 2) of the distance from the top of the
// frame to the top of contentLayoutRect, for programs built with the macOS 15 and 26 SDKs. The heights include the row
// of the title, also where the window manager draws the title bar outside the frame, as programs count on them.
// Test: tests/appkit-window-full-size-content-toolbar.m
struct ChromeHeights {
    CGFloat titlebar, unified, unifiedLabels, compact, preference;
    CGFloat expandedEmpty, expanded, expandedLabels;
    CGFloat expandedAroundView; // what an expanded toolbar adds to the height of an item's own view
};
static const struct ChromeHeights heightsBeforeSDK26 = {28, 52, 52, 38, 80, 44, 56, 70, 48};
static const struct ChromeHeights heightsSinceSDK26 = {32, 52, 66, 40, 88, 48, 76, 83, 55};

static const struct ChromeHeights *chromeHeights(void) {
    return NSProgramLinkedOnOrAfterSDK(NS_SDK_VERSION_MACOSX_26_0) ? &heightsSinceSDK26 : &heightsBeforeSDK26;
}

@implementation NSWindow (NSWindowFullSizeContent)

- (BOOL) _hasFullSizeContentView {
    return ([self styleMask] & NSWindowStyleMaskFullSizeContentView) != 0;
}

// The automatic style is the unified one; with a hidden title it is the compact one for programs built before SDK 26
// (observed as above).
- (NSWindowToolbarStyle) _effectiveToolbarStyle {
    NSWindowToolbarStyle style = [self toolbarStyle];

    if (style != NSWindowToolbarStyleAutomatic)
        return style;
    if ([self titleVisibility] == NSWindowTitleHidden && !NSProgramLinkedOnOrAfterSDK(NS_SDK_VERSION_MACOSX_26_0))
        return NSWindowToolbarStyleUnifiedCompact;
    return NSWindowToolbarStyleUnified;
}

// QUIRK: the toolbar of a compact window shows no labels, and its displayMode says so. Not documented. Evidence and
// test as for the heights above. Kept to full-size content, where the height is fixed.
- (BOOL) _toolbarShowsIconsOnly {
    return [self _hasFullSizeContentView] && [self _effectiveToolbarStyle] == NSWindowToolbarStyleUnifiedCompact;
}

- (CGFloat) _toolbarHeightWithItemViewsOfHeight: (CGFloat) viewHeight {
    const struct ChromeHeights *heights = chromeHeights();
    // GUESS: a toolbar with labels only is as high as one with icons and labels.
    BOOL labels = [[self toolbar] displayMode] != NSToolbarDisplayModeIconOnly;

    switch ([self _effectiveToolbarStyle]) {
    case NSWindowToolbarStyleExpanded: {
        if ([[[self toolbar] items] count] == 0)
            return heights->expandedEmpty;

        CGFloat height = labels ? heights->expandedLabels : heights->expanded;
        // GUESS: labels add to a high view what they add to an icon.
        CGFloat around = heights->expandedAroundView + height - heights->expanded;
        return viewHeight > 0 ? MAX(height, viewHeight + around) : height;
    }
    case NSWindowToolbarStylePreference:
        return heights->preference;
    case NSWindowToolbarStyleUnifiedCompact:
        return heights->compact;
    default:
        return labels ? heights->unifiedLabels : heights->unified;
    }
}

struct CoverOverride {
    NSWindow *window;
    CGFloat value;
    struct CoverOverride *prev;
};

static __thread struct CoverOverride *gCoverOverride = NULL;

- (CGFloat) _liveContentCoverHeight {
    if (![self _hasFullSizeContentView])
        return 0;

    CGFloat toolbarHeight = [[self toolbar] visibleHeight];

    if (toolbarHeight > 0)
        return toolbarHeight;
    if (!([self styleMask] & NSWindowStyleMaskFullScreen) && [self _hasInvisibleTitlebarForStyleMask: [self styleMask]])
        return chromeHeights()->titlebar;
    return 0;
}

// How much of the top of a full-size content view is under the title bar and the toolbar. A title bar that the window
// manager draws is outside the frame and covers nothing.
- (CGFloat) _contentCoverHeight {
    for (struct CoverOverride *ov = gCoverOverride; ov != NULL; ov = ov->prev) {
        if (ov->window == self)
            return ov->value;
    }
    return [self _liveContentCoverHeight];
}

// To be called after everything that can change contentLayoutRect. Tells the observers of that key once for each
// change, and the content view when its safe area is another one.
- (void) _contentLayoutRectMayHaveChanged {
    NSRect rect = [self contentLayoutRect];

    if (!NSEqualRects(rect, NS_EXTRA(NSWindow, self)->_reportedContentLayoutRect)) {
        // The observers get the old value from the getter.
        NS_EXTRA(NSWindow, self)->_answersReportedContentLayoutRect = YES;
        [self willChangeValueForKey: @"contentLayoutRect"];
        NS_EXTRA(NSWindow, self)->_answersReportedContentLayoutRect = NO;
        NS_EXTRA(NSWindow, self)->_reportedContentLayoutRect = rect;
        [self didChangeValueForKey: @"contentLayoutRect"];
    }

    CGFloat cover = [self _liveContentCoverHeight];

    CGFloat oldCover = NS_EXTRA(NSWindow, self)->_reportedContentCover;
    if (cover != oldCover) {
        NSView *contentView = [self contentView];
        NSMutableArray *affected = contentView != nil ? [[NSMutableArray alloc] init] : nil;
        struct CoverOverride ov = { self, oldCover, gCoverOverride };
        NSUInteger willCount = 0;

        [self retain];
        @try {
            gCoverOverride = &ov;
            @try {
                if (affected != nil) {
                    [contentView _collectSubtreeViewsInto: affected];
                    for (NSView *view in affected) {
                        willCount++;
                        [view willChangeValueForKey: @"safeAreaInsets"];
                    }
                }
            } @finally {
                gCoverOverride = ov.prev;
                NS_EXTRA(NSWindow, self)->_reportedContentCover = [self _liveContentCoverHeight];
                [contentView _updateSafeAreaConstants];
                [contentView _updateSafeAreaConstantsBelow];
                [contentView setNeedsLayout: YES];
                [self _updateContentLayoutGuide];
                for (NSUInteger i = 0; i < willCount; i++)
                    [[affected objectAtIndex: i] didChangeValueForKey: @"safeAreaInsets"];
            }
            [self _updateAutomaticScrollViewInsets];
        } @finally {
            [affected release];
            [self release];
        }
        return;
    }
    [self _updateAutomaticScrollViewInsets];
}

static void updateScrollViewsUnder(NSView *view, NSRect strip, NSHashTable *visited) {
    for (NSView *subview in [[[view subviews] copy] autorelease]) {
        if ([subview isHidden] || !NSIntersectsRect([subview convertRect: [subview bounds] toView: nil], strip))
            continue;
        if ([subview isKindOfClass: [NSScrollView class]]) {
            // What is in the document scrolls with it and is not kept clear of the title bar on its own.
            [visited addObject: subview];
            [(NSScrollView *) subview _updateAutomaticContentInsets];
        } else {
            updateScrollViewsUnder(subview, strip, visited);
        }
    }
}

// The scroll views that reach under the title bar or the toolbar, and those that did so far, take their automatic
// content insets.
- (void) _updateAutomaticScrollViewInsets {
    CGFloat cover = [self _contentCoverHeight];
    NSHashTable *before = NS_EXTRA(NSWindow, self)->_scrollViewsUnderTitlebar;

    if (cover == 0 && [before count] == 0)
        return;

    NSHashTable *now = [NSHashTable weakObjectsHashTable];

    NS_EXTRA(NSWindow, self)->_scrollViewsUnderTitlebar = [now retain];
    if (cover > 0) {
        NSRect layoutRect = [self contentLayoutRect];

        updateScrollViewsUnder([[self contentView] superview],
                               NSMakeRect(NSMinX(layoutRect), NSMaxY(layoutRect), NSWidth(layoutRect), cover), now);
    }
    for (NSScrollView *scrollView in [before allObjects])
        if (![now containsObject: scrollView])
            [scrollView _updateAutomaticContentInsets];
    [before release];
    [self _scrolledContentUnderTitlebarMayHaveChanged];
}

- (BOOL) _hasScrolledContentUnderTitlebar {
    return NS_EXTRA(NSWindow, self)->_contentIsScrolledUnderTitlebar;
}

- (void) _scrolledContentUnderTitlebarMayHaveChanged {
    BOOL scrolled = NO;

    if ([self _contentCoverHeight] > 0) {
        for (id<NSScrollViewSeparatorTrackingAdapter> adapter in NS_EXTRA(NSWindow, self)->_separatorTrackingAdapters)
            scrolled = scrolled || [adapter hasScrolledContentsUnderTitlebar];
        for (NSScrollView *scrollView in [NS_EXTRA(NSWindow, self)->_scrollViewsUnderTitlebar allObjects])
            scrolled = scrolled || [scrollView _hasContentScrolledUnderTopInset];
    }
    if (scrolled == NS_EXTRA(NSWindow, self)->_contentIsScrolledUnderTitlebar)
        return;
    NS_EXTRA(NSWindow, self)->_contentIsScrolledUnderTitlebar = scrolled;
    [(NSView *) [[self toolbar] _view] setNeedsDisplay: YES];
}

// Whether the empty parts of the toolbar over a full-size content view leave the mouse to the content below them. In an
// AppKit window they belong to the title bar (observed on macOS 26.7.3: the hit view there is one of the title bar's).
- (BOOL) _toolbarLeavesEmptyPartsToContent {
    return NO;
}

@end
