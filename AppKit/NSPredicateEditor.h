#import <AppKit/NSRuleEditor.h>
#import <AppKit/AppKitIvarLayout.h>

@class NSArray;

@interface NSPredicateEditor : NSRuleEditor {
    // 36 bytes after NSRuleEditor on the legacy ABI: 32 reserved, 4 for the extras pointer
    NS_LEGACY_IVAR_PAD(_NSPredicateEditorReserved, 32)
    NS_EXTRA_IVARS_BEGIN(NSPredicateEditor)
    NSArray *_rowTemplates;
    // Unused: it exists for its symbol, which an application imports.
    id _rootTrees;
    NS_EXTRA_IVARS_END(NSPredicateEditor)
}

- (NSArray *) rowTemplates;
- (void) setRowTemplates: (NSArray *) rowTemplates;

@end
