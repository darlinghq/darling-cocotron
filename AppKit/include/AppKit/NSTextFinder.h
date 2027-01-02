#import <Foundation/NSCoder.h>
#import <Foundation/NSObject.h>
#import <Foundation/NSGeometry.h>
#import <Foundation/NSRange.h>
#import <Foundation/NSArray.h>
#import <Foundation/NSString.h>
#import <Foundation/NSValue.h>
#import <AppKit/AppKitIvarLayout.h>
#import <AppKit/AppKitExport.h>

@class NSView;

typedef NS_ENUM(NSInteger, NSTextFinderAction) {
    NSTextFinderActionShowFindInterface = 1,
    NSTextFinderActionNextMatch = 2,
    NSTextFinderActionPreviousMatch = 3,
    NSTextFinderActionReplaceAll = 4,
    NSTextFinderActionReplace = 5,
    NSTextFinderActionReplaceAndFind = 6,
    NSTextFinderActionSetSearchString = 7,
    NSTextFinderActionReplaceAllInSelection = 8,
    NSTextFinderActionSelectAll = 9,
    NSTextFinderActionSelectAllInSelection = 10,
    NSTextFinderActionHideFindInterface = 11,
    NSTextFinderActionShowReplaceInterface = 12,
    NSTextFinderActionHideReplaceInterface = 13,
};

typedef NS_ENUM(NSInteger, NSTextFinderMatchingType) {
    NSTextFinderMatchingTypeContains = 0,
    NSTextFinderMatchingTypeStartsWith = 1,
    NSTextFinderMatchingTypeFullWord = 2,
    NSTextFinderMatchingTypeEndsWith = 3,
};

// Keys of the search options dictionary the text finder keeps on the find pasteboard under
// NSPasteboardTypeTextFinderOptions: an NSNumber BOOL (default YES) and an NSNumber NSTextFinderMatchingType.
APPKIT_EXPORT NSString *const NSTextFinderCaseInsensitiveKey;
APPKIT_EXPORT NSString *const NSTextFinderMatchingTypeKey;

// What a text finder asks of the object whose text it searches. Every method is optional: the finder needs the
// string (-string, or -stringLength with -stringAtIndex:effectiveRange:endsWithSearchBoundary:), and the
// selection and replacing methods for the actions that use them.
@protocol NSTextFinderClient <NSObject>
@optional
@property(readonly, getter=isSelectable) BOOL selectable;
@property(readonly) BOOL allowsMultipleSelection;
@property(readonly, getter=isEditable) BOOL editable;
@property(readonly, copy) NSString *string;
- (NSString *) stringAtIndex: (NSUInteger) characterIndex
              effectiveRange: (NSRangePointer) outRange
      endsWithSearchBoundary: (BOOL *) outFlag;
- (NSUInteger) stringLength;
@property(readonly) NSRange firstSelectedRange;
@property(copy) NSArray<NSValue *> *selectedRanges;
- (void) scrollRangeToVisible: (NSRange) range;
- (BOOL) shouldReplaceCharactersInRanges: (NSArray<NSValue *> *) ranges
                             withStrings: (NSArray<NSString *> *) strings;
- (void) replaceCharactersInRange: (NSRange) range withString: (NSString *) string;
- (void) didReplaceCharacters;
- (NSView *) contentViewAtIndex: (NSUInteger) index effectiveCharacterRange: (NSRangePointer) outRange;
- (NSArray<NSValue *> *) rectsForCharacterRange: (NSRange) range;
@property(readonly, copy) NSArray<NSValue *> *visibleCharacterRanges;
- (void) drawCharactersInRange: (NSRange) range forContentView: (NSView *) view;
@end

// What a text finder asks of the view that shows its find bar (NSScrollView adopts it).
@protocol NSTextFinderBarContainer <NSObject>
@property(retain, nullable) NSView *findBarView;
@property(getter=isFindBarVisible) BOOL findBarVisible;
- (void) findBarViewDidChangeHeight;
@optional
@property(readonly, retain) NSView *contentView;
@end

@interface NSTextFinder : NSObject <NSCoding> {
    NS_LEGACY_IVAR_PAD(_NSTextFinderReserved, 20)
    NS_EXTRA_IVARS_BEGIN(NSTextFinder)
        id<NSTextFinderClient> _client;
        id<NSTextFinderBarContainer> _findBarContainer;
        BOOL _incrementalSearchingEnabled;
        BOOL _incrementalSearchingShouldDimContentView;
        NSView *_findBarView;
        BOOL _findIndicatorNeedsUpdate;
    NS_EXTRA_IVARS_END(NSTextFinder)
}

// Not retained.
@property(assign) id<NSTextFinderClient> client;
@property(assign) id<NSTextFinderBarContainer> findBarContainer;
// While the find bar's search field is edited the first match is selected as the text changes.
@property(getter=isIncrementalSearchingEnabled) BOOL incrementalSearchingEnabled;
// Stored only: there is no dimming overlay.
@property BOOL incrementalSearchingShouldDimContentView;

// There are no incremental matches to show.
@property(readonly, copy) NSArray<NSValue *> *incrementalMatchRanges;
// There is no find indicator: the flag is only remembered.
@property BOOL findIndicatorNeedsUpdate;

// Draws nothing.
+ (void) drawIncrementalMatchHighlightInRect: (NSRect) rect;

- (void) performAction: (NSTextFinderAction) op;
- (BOOL) validateAction: (NSTextFinderAction) op;
// The finder reads the client's string when it searches and keeps no copy, so there is nothing to invalidate.
- (void) noteClientStringWillChange;
// There is no find indicator.
- (void) cancelFindIndicator;

@end
