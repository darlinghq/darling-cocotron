#import <Foundation/NSObject.h>
#import <Foundation/NSZone.h>
#import <Foundation/NSPredicate.h>
#import <Foundation/NSComparisonPredicate.h>
#import <AppKit/AppKitIvarLayout.h>

@class NSArray, NSView, NSEntityDescription;

@interface NSPredicateEditorRowTemplate : NSObject <NSCoding, NSCopying> {
    // 36 bytes in all on the legacy ABI: isa, 28 reserved, 4 for the extras pointer
    NS_LEGACY_IVAR_PAD(_NSPredicateEditorRowTemplateReserved, 28)
    NS_EXTRA_IVARS_BEGIN(NSPredicateEditorRowTemplate)
    NSArray *_leftExpressions;
    NSArray *_rightExpressions;
    NSUInteger _rightExpressionAttributeType;
    NSComparisonPredicateModifier _modifier;
    NSArray *_operators;
    NSUInteger _options;
    NSArray *_compoundTypes;
    NSPredicate *_predicate;
    NSArray *_templateViews;
    NS_EXTRA_IVARS_END(NSPredicateEditorRowTemplate)
}

+ (NSArray<NSPredicateEditorRowTemplate *> *) templatesWithAttributeKeyPaths: (NSArray<NSString *> *) keyPaths
                                                          inEntityDescription: (NSEntityDescription *) entityDescription;

- (instancetype) initWithLeftExpressions: (NSArray *) leftExpressions
            rightExpressionAttributeType: (NSUInteger) attributeType
                                modifier: (NSComparisonPredicateModifier) modifier
                               operators: (NSArray *) operators
                                 options: (NSUInteger) options;
- (instancetype) initWithLeftExpressions: (NSArray *) leftExpressions
                        rightExpressions: (NSArray *) rightExpressions
                                modifier: (NSComparisonPredicateModifier) modifier
                               operators: (NSArray *) operators
                                 options: (NSUInteger) options;
- (instancetype) initWithCompoundTypes: (NSArray *) compoundTypes;

- (double) matchForPredicate: (NSPredicate *) predicate;
- (NSArray *) templateViews;
- (void) setPredicate: (NSPredicate *) predicate;
- (NSPredicate *) predicateWithSubpredicates: (NSArray *) subpredicates;
- (NSArray *) displayableSubpredicatesOfPredicate: (NSPredicate *) predicate;

- (NSArray *) leftExpressions;
- (NSArray *) rightExpressions;
- (NSUInteger) rightExpressionAttributeType;
- (NSComparisonPredicateModifier) modifier;
- (NSArray *) operators;
- (NSUInteger) options;
- (NSArray *) compoundTypes;

@end
