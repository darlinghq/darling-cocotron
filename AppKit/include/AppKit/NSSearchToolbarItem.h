#import <AppKit/NSToolbarItem.h>

@class NSSearchField;

@interface NSSearchToolbarItem : NSToolbarItem {
    NSSearchField *_searchField;
    CGFloat _preferredWidthForSearchField;
    CGFloat _minimumWidthForSearchFieldRepresentation;
    BOOL _resignsFirstResponderWithCancel;
    BOOL _hasConfiguredSearchFieldWidth;
}

@property CGFloat preferredWidthForSearchField;
@property BOOL resignsFirstResponderWithCancel;
@property (retain) NSSearchField *searchField;

- (void) beginSearchInteraction;
- (void) endSearchInteraction;

@end
