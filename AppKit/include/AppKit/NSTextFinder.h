#import <Foundation/NSArray.h>
#import <Foundation/NSCoder.h>
#import <Foundation/NSGeometry.h>
#import <Foundation/NSObject.h>
#import <Foundation/NSRange.h>
#import <Foundation/NSString.h>
#import <Foundation/NSValue.h>
#import <AppKit/AppKitIvarLayout.h>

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

@class NSView;

NS_ASSUME_NONNULL_BEGIN

@protocol NSTextFinderBarContainer <NSObject>

@property(nullable, strong) NSView *findBarView;
@property(getter=isFindBarVisible) BOOL findBarVisible;

- (void) findBarViewDidChangeHeight;

@optional
- (nullable NSView *) contentView;

@end

@protocol NSTextFinderClient <NSObject>

@optional
@property(readonly, getter=isSelectable) BOOL selectable;
@property(readonly) BOOL allowsMultipleSelection;
@property(readonly, getter=isEditable) BOOL editable;
@property(readonly, copy) NSString *string;
@property(copy) NSArray<NSValue *> *selectedRanges;
@property(readonly) NSRange firstSelectedRange;
@property(readonly, copy) NSArray<NSValue *> *visibleCharacterRanges;

- (NSString *) stringAtIndex: (NSUInteger) characterIndex
              effectiveRange: (NSRangePointer) outRange
      endsWithSearchBoundary: (BOOL *) outFlag;
- (NSUInteger) stringLength;
- (void) scrollRangeToVisible: (NSRange) range;
- (BOOL) shouldReplaceCharactersInRanges: (NSArray<NSValue *> *) ranges withStrings: (NSArray<NSString *> *) strings;
- (void) replaceCharactersInRange: (NSRange) range withString: (NSString *) string;
- (void) didReplaceCharacters;
- (NSView *) contentViewAtIndex: (NSUInteger) index effectiveCharacterRange: (NSRangePointer) outRange;
- (NSArray<NSValue *> *) rectsForCharacterRange: (NSRange) range;
- (void) drawCharactersInRange: (NSRange) range forContentView: (NSView *) view;

@end

// Legacy ObjC ABI (i386): instance size must stay 28 bytes, Apple's. Add new state to the extra struct, never as an ivar.
@interface NSTextFinder : NSObject <NSCoding> {
    NS_LEGACY_IVAR_PAD(_NSTextFinderReserved, 24 - sizeof(void *))
    NS_EXTRA_IVARS_BEGIN(NSTextFinder)
        id _client;
        id _findBarContainer;
        BOOL _incrementalSearchingEnabled;
        BOOL _dimContentView;
        BOOL _findIndicatorNeedsUpdate;
    NS_EXTRA_IVARS_END(NSTextFinder)
}

// both are weak in Apple's SDK: not retained
@property(nullable, assign) id<NSTextFinderClient> client;
@property(nullable, assign) id<NSTextFinderBarContainer> findBarContainer;
@property(getter=isIncrementalSearchingEnabled) BOOL incrementalSearchingEnabled;
@property BOOL incrementalSearchingShouldDimContentView;
@property(readonly, copy) NSArray<NSValue *> *incrementalMatchRanges;
// no find indicator is drawn: only remembered
@property BOOL findIndicatorNeedsUpdate;

+ (void) drawIncrementalMatchHighlightInRect: (NSRect) rect;

- (void) performAction: (NSTextFinderAction) op;
- (BOOL) validateAction: (NSTextFinderAction) op;
- (void) cancelFindIndicator;
- (void) noteClientStringWillChange;

@end

NS_ASSUME_NONNULL_END
