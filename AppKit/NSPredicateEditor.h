#import <AppKit/NSRuleEditor.h>
#import <AppKit/AppKitIvarLayout.h>

@class NSArray;

@interface NSPredicateEditor : NSRuleEditor {
    NS_LEGACY_IVAR_PAD(_NSPredicateEditorReserved, 36)
    NS_EXTRA_IVARS_BEGIN(NSPredicateEditor)
    NSArray *_rowTemplates;
    NS_EXTRA_IVARS_END(NSPredicateEditor)
}

- (NSArray *) rowTemplates;
- (void) setRowTemplates: (NSArray *) rowTemplates;

@end
