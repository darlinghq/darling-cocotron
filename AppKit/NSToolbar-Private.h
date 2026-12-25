// Copyright (C) 2026 Lubos Dolezel
//
// Private NSToolbar methods shared inside AppKit.
#import <AppKit/NSToolbar.h>
#import <AppKit/NSToolbarItem.h>

@interface NSToolbarItem (NSToolbarItemPrivate)
- (id) initWithCoder: (NSCoder *) coder;
@end

@interface NSToolbar (NSToolbarPrivate)

// The automatic validation a window runs after events: -validateVisibleItems for the visible items whose autovalidates
// is YES. The public -validateVisibleItems validates every visible item.
- (void) _validateAutovalidatingItems;
- (BOOL) _isSelectableItemIdentifier: (NSString *) identifier;

@end
