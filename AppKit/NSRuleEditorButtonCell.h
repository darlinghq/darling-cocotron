// Copyright (C) 2026 Lubos Dolezel
#import <AppKit/NSButtonCell.h>

// The cell of the add, remove and more buttons of an NSRuleEditor row (private class). The type picks the symbol it
// draws.
typedef NS_ENUM(NSInteger, NSRuleEditorButtonCellType) {
    NSRuleEditorButtonCellTypeRemove = 0,	// a minus
    NSRuleEditorButtonCellTypeAdd = 1,		// a plus
    NSRuleEditorButtonCellTypeMore = 2,		// an ellipsis
};

@interface NSRuleEditorButtonCell : NSButtonCell {
    NSInteger _ruleEditorButtonType;
}

- (void) setRuleEditorButtonType: (NSInteger) type;

@end
