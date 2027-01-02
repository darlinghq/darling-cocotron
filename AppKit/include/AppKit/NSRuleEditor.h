#import <AppKit/AppKitExport.h>
#import <AppKit/AppKitIvarLayout.h>
#import <AppKit/NSControl.h>
#import <Foundation/NSString.h>

APPKIT_EXPORT NSString *const NSRuleEditorRowsDidChangeNotification;

// The keys of the dictionary that -ruleEditor:predicatePartsForCriterion:withDisplayValue:inRow: returns.
typedef NSString *NSRuleEditorPredicatePartKey;

APPKIT_EXPORT NSRuleEditorPredicatePartKey const NSRuleEditorPredicateLeftExpression;
APPKIT_EXPORT NSRuleEditorPredicatePartKey const NSRuleEditorPredicateRightExpression;
APPKIT_EXPORT NSRuleEditorPredicatePartKey const NSRuleEditorPredicateComparisonModifier;
APPKIT_EXPORT NSRuleEditorPredicatePartKey const NSRuleEditorPredicateOptions;
APPKIT_EXPORT NSRuleEditorPredicatePartKey const NSRuleEditorPredicateOperatorType;
APPKIT_EXPORT NSRuleEditorPredicatePartKey const NSRuleEditorPredicateCustomSelector;
APPKIT_EXPORT NSRuleEditorPredicatePartKey const NSRuleEditorPredicateCompoundType;

typedef NS_ENUM(NSUInteger, NSRuleEditorNestingMode) {
    NSRuleEditorNestingModeSingle,
    NSRuleEditorNestingModeList,
    NSRuleEditorNestingModeCompound,
    NSRuleEditorNestingModeSimple,
};

typedef NS_ENUM(NSUInteger, NSRuleEditorRowType) {
    NSRuleEditorRowTypeSimple,
    NSRuleEditorRowTypeCompound,
};

@protocol NSRuleEditorDelegate;
@class NSArray, NSDictionary, NSIndexSet, NSMutableArray, NSNotification, NSPredicate, NSRuleEditor;

@interface NSRuleEditor : NSControl <NSCoding> {
    NS_LEGACY_IVAR_PAD(_NSRuleEditorReserved, 108)
    NS_EXTRA_IVARS_BEGIN(NSRuleEditor)
    NSMutableArray *_rows;
    NSUInteger _nestingModePlusOne;
    CGFloat _rowHeight;
    BOOL _notEditable;
    BOOL _cannotRemoveAllRows;
    id _ruleEditorDelegate;
    NSIndexSet *_selectedRowIndexes;
    NSDictionary *_formattingDictionary;
    NSString *_formattingStringsFilename;
    NSString *_criteriaKeyPath;
    NSString *_displayValuesKeyPath;
    NSString *_rowTypeKeyPath;
    NSString *_subrowsKeyPath;
    Class _rowClass;
    NS_EXTRA_IVARS_END(NSRuleEditor)
}

- (id) delegate;
- (void) setDelegate: (id) delegate;
- (NSRuleEditorNestingMode) nestingMode;
- (void) setNestingMode: (NSRuleEditorNestingMode) mode;
- (CGFloat) rowHeight;
- (void) setRowHeight: (CGFloat) height;
- (BOOL) isEditable;
- (void) setEditable: (BOOL) editable;
- (BOOL) canRemoveAllRows;
- (void) setCanRemoveAllRows: (BOOL) flag;

- (NSInteger) numberOfRows;
- (void) addRow: (id) sender;
- (void) insertRowAtIndex: (NSInteger) rowIndex
                 withType: (NSRuleEditorRowType) rowType
            asSubrowOfRow: (NSInteger) parentRow
                  animate: (BOOL) shouldAnimate;
- (void) removeRowAtIndex: (NSInteger) rowIndex;
- (void) removeRowsAtIndexes: (NSIndexSet *) rowIndexes includeSubrows: (BOOL) includeSubrows;
- (NSRuleEditorRowType) rowTypeForRow: (NSInteger) rowIndex;
- (NSInteger) parentRowForRow: (NSInteger) rowIndex;
- (NSIndexSet *) subrowIndexesForRow: (NSInteger) rowIndex;
- (NSIndexSet *) selectedRowIndexes;
- (void) selectRowIndexes: (NSIndexSet *) indexes byExtendingSelection: (BOOL) extend;
- (void) reloadPredicate;
- (void) reloadCriteria;
- (NSPredicate *) predicate;

@property(copy, nullable) NSDictionary *formattingDictionary;
@property(copy, nullable) NSString *formattingStringsFilename;
@property Class rowClass;
@property(copy) NSString *criteriaKeyPath;
@property(copy) NSString *displayValuesKeyPath;
@property(copy) NSString *rowTypeKeyPath;
@property(copy) NSString *subrowsKeyPath;

- (NSInteger) rowForDisplayValue: (id) displayValue;
- (NSPredicate *) predicateForRow: (NSInteger) rowIndex;
- (NSArray *) criteriaForRow: (NSInteger) rowIndex;
- (NSArray *) displayValuesForRow: (NSInteger) rowIndex;
- (void) setCriteria: (NSArray *) criteria
    andDisplayValues: (NSArray *) values
       forRowAtIndex: (NSInteger) rowIndex;

@end

@protocol NSRuleEditorDelegate <NSObject>

- (NSInteger) ruleEditor: (NSRuleEditor *) editor
    numberOfChildrenForCriterion: (id) criterion
                     withRowType: (NSRuleEditorRowType) rowType;
- (id) ruleEditor: (NSRuleEditor *) editor
               child: (NSInteger) index
        forCriterion: (id) criterion
         withRowType: (NSRuleEditorRowType) rowType;
- (id) ruleEditor: (NSRuleEditor *) editor
    displayValueForCriterion: (id) criterion
                       inRow: (NSInteger) row;

@optional

- (NSDictionary *) ruleEditor: (NSRuleEditor *) editor
    predicatePartsForCriterion: (id) criterion
              withDisplayValue: (id) value
                         inRow: (NSInteger) row;

- (void) ruleEditorRowsDidChange: (NSNotification *) notification;

@end
