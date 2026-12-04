// Verifies NSRuleEditor row model/layout/intrinsic size/canRemoveAllRows,
// NSPredicateEditor predicate round-trip, keyed coding, and row template
// switching, and NSPredicateEditorRowTemplate keyed decoding and view cloning.
// Built without ARC: clang -framework AppKit appkit-rule-editor-predicate-editor.m
#import <AppKit/AppKit.h>
#import <AppKit/NSRuleEditor.h>
#include <stdio.h>

static int g_failures;
#define EXPECT(cond) do { \
        if (!(cond)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #cond); g_failures++; } \
    } while (0)

@interface NSObject (RulePredicateEditorTest)
- (instancetype)initWithLeftExpressions:(NSArray *)left
           rightExpressionAttributeType:(NSUInteger)type
                               modifier:(NSComparisonPredicateModifier)modifier
                              operators:(NSArray *)operators
                                options:(NSUInteger)options;
- (instancetype)initWithLeftExpressions:(NSArray *)left
                       rightExpressions:(NSArray *)right
                               modifier:(NSComparisonPredicateModifier)modifier
                              operators:(NSArray *)operators
                                options:(NSUInteger)options;
- (instancetype)initWithCompoundTypes:(NSArray *)types;
- (NSArray *)templateViews;
- (NSArray *)rowTemplates;
- (void)setRowTemplates:(NSArray *)templates;
@end

@interface CustomRowSubView : NSView {
    NSInteger _marker;
}
@property (nonatomic) NSInteger marker;
@end

@implementation CustomRowSubView
@synthesize marker = _marker;
- (instancetype)initWithCoder:(NSCoder *)coder {
    if ((self = [super initWithCoder:coder])) {
        _marker = [coder decodeIntegerForKey:@"CustomMarker"];
    }
    return self;
}
- (void)encodeWithCoder:(NSCoder *)coder {
    [super encodeWithCoder:coder];
    [coder encodeInteger:_marker forKey:@"CustomMarker"];
}
@end

@interface DictCoder : NSCoder {
    NSMutableDictionary *_store;
}
- (id)initWithDictionary:(NSDictionary *)dict;
@end

@implementation DictCoder
- (id)initWithDictionary:(NSDictionary *)dict {
    if ((self = [super init])) {
        _store = [dict mutableCopy];
    }
    return self;
}
- (void)dealloc {
    [_store release];
    [super dealloc];
}
- (BOOL)allowsKeyedCoding { return YES; }
- (BOOL)containsValueForKey:(NSString *)key { return [_store objectForKey:key] != nil; }
- (id)decodeObjectForKey:(NSString *)key { return [_store objectForKey:key]; }
- (NSInteger)decodeIntegerForKey:(NSString *)key { return [[_store objectForKey:key] integerValue]; }
- (double)decodeDoubleForKey:(NSString *)key { return [[_store objectForKey:key] doubleValue]; }
- (BOOL)decodeBoolForKey:(NSString *)key { return [[_store objectForKey:key] boolValue]; }
- (NSRect)decodeRectForKey:(NSString *)key { return NSMakeRect(0, 0, 400, 80); }
- (NSPoint)decodePointForKey:(NSString *)key { return NSZeroPoint; }
- (NSSize)decodeSizeForKey:(NSString *)key { return NSMakeSize(400, 80); }
- (int)decodeIntForKey:(NSString *)key { return [[_store objectForKey:key] intValue]; }
- (float)decodeFloatForKey:(NSString *)key { return [[_store objectForKey:key] floatValue]; }
@end

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];

        Class TemplateClass = NSClassFromString(@"NSPredicateEditorRowTemplate");
        Class EditorClass = NSClassFromString(@"NSPredicateEditor");
        EXPECT(TemplateClass != Nil && EditorClass != Nil);

        // 1. Build compound + two simple templates.
        id compoundT = [[[TemplateClass alloc]
            initWithCompoundTypes:[NSArray arrayWithObjects:
                [NSNumber numberWithUnsignedInteger:NSAndPredicateType],
                [NSNumber numberWithUnsignedInteger:NSOrPredicateType], nil]] autorelease];

        NSExpression *kindExpr = [NSExpression expressionForKeyPath:@"kind"];
        NSExpression *nameExpr = [NSExpression expressionForKeyPath:@"name"];
        NSExpression *docExpr = [NSExpression expressionForConstantValue:@"doc"];
        NSExpression *groupExpr = [NSExpression expressionForConstantValue:@"group"];

        id kindT = [[[TemplateClass alloc]
            initWithLeftExpressions:[NSArray arrayWithObject:kindExpr]
                   rightExpressions:[NSArray arrayWithObjects:docExpr, groupExpr, nil]
                           modifier:NSDirectPredicateModifier
                          operators:[NSArray arrayWithObject:[NSNumber numberWithUnsignedInteger:NSEqualToPredicateOperatorType]]
                            options:0] autorelease];

        id nameT = [[[TemplateClass alloc]
            initWithLeftExpressions:[NSArray arrayWithObject:nameExpr]
       rightExpressionAttributeType:700
                           modifier:NSDirectPredicateModifier
                          operators:[NSArray arrayWithObject:[NSNumber numberWithUnsignedInteger:NSContainsPredicateOperatorType]]
                            options:0] autorelease];

        // 2. NSPredicateEditorRowTemplate copy clones both standard and custom NSView templateViews distinctly.
        id kindCopy = [[kindT copy] autorelease];
        EXPECT([[kindT templateViews] count] == 3);
        EXPECT([[kindCopy templateViews] count] == 3);
        EXPECT([[kindT templateViews] objectAtIndex:0] != [[kindCopy templateViews] objectAtIndex:0]);

        CustomRowSubView *customView = [[[CustomRowSubView alloc] initWithFrame:NSMakeRect(0, 0, 80, 20)] autorelease];
        [customView setMarker:42];
        DictCoder *customCoder = [[[DictCoder alloc] initWithDictionary:[NSDictionary dictionaryWithObjectsAndKeys:
            [NSNumber numberWithInteger:1], @"NSPredicateTemplateType",
            [NSArray arrayWithObject:customView], @"NSPredicateTemplateViews", nil]] autorelease];
        id customT = [[[TemplateClass alloc] initWithCoder:customCoder] autorelease];
        id customTCopy = [[customT copy] autorelease];
        NSView *clonedCustom = [[customTCopy templateViews] objectAtIndex:0];
        EXPECT(clonedCustom != customView);
        EXPECT([clonedCustom isKindOfClass:[CustomRowSubView class]]);
        EXPECT([(CustomRowSubView *)clonedCustom marker] == 42);

        // 3. NSPredicateEditor predicate -> rows -> layout -> intrinsicContentSize -> predicate round-trip.
        NSRuleEditor *editor = [[[EditorClass alloc] initWithFrame:NSMakeRect(0, 0, 500, 100)] autorelease];
        [editor setRowHeight:25.0];
        [editor setRowTemplates:[NSArray arrayWithObjects:compoundT, kindT, nameT, nil]];

        NSPredicate *p1 = [NSComparisonPredicate predicateWithLeftExpression:kindExpr
                                                             rightExpression:docExpr
                                                                    modifier:NSDirectPredicateModifier
                                                                        type:NSEqualToPredicateOperatorType
                                                                     options:0];
        NSPredicate *p2 = [NSComparisonPredicate predicateWithLeftExpression:nameExpr
                                                             rightExpression:[NSExpression expressionForConstantValue:@"hello"]
                                                                    modifier:NSDirectPredicateModifier
                                                                        type:NSContainsPredicateOperatorType
                                                                     options:0];
        NSPredicate *root = [NSCompoundPredicate andPredicateWithSubpredicates:[NSArray arrayWithObjects:p1, p2, nil]];
        [editor setObjectValue:root];

        EXPECT([editor numberOfRows] == 3);
        EXPECT([editor rowTypeForRow:0] == NSRuleEditorRowTypeCompound);
        EXPECT([editor parentRowForRow:1] == 0);
        EXPECT([editor parentRowForRow:2] == 0);
        EXPECT([editor intrinsicContentSize].height == 75.0);
        EXPECT([editor autoresizesSubviews] == NO);

        NSPredicate *roundTrip = [editor predicate];
        EXPECT([roundTrip isKindOfClass:[NSCompoundPredicate class]]);
        EXPECT([[(NSCompoundPredicate *)roundTrip subpredicates] count] == 2);

        // 4. Left-popup template switching replaces row 1's template (kind -> name).
        NSPopUpButton *row1LeftPopUp = nil;
        for (NSView *sv in [editor subviews]) {
            if ([sv isKindOfClass:[NSPopUpButton class]] && NSMinY([sv frame]) >= 25.0 && NSMinY([sv frame]) < 50.0) {
                if (row1LeftPopUp == nil || NSMinX([sv frame]) < NSMinX([row1LeftPopUp frame]))
                    row1LeftPopUp = (NSPopUpButton *)sv;
            }
        }
        EXPECT(row1LeftPopUp != nil);
        NSInteger nameIdx = [row1LeftPopUp indexOfItemWithRepresentedObject:nameExpr];
        EXPECT(nameIdx >= 0);
        [row1LeftPopUp selectItemAtIndex:nameIdx];
        [editor performSelector:[row1LeftPopUp action] withObject:row1LeftPopUp];

        NSPredicate *afterSwitch = [editor predicate];
        EXPECT([afterSwitch isKindOfClass:[NSCompoundPredicate class]]);
        NSArray *switchedSubs = [(NSCompoundPredicate *)afterSwitch subpredicates];
        EXPECT([switchedSubs count] == 2);
        NSComparisonPredicate *switchedRow1 = [switchedSubs objectAtIndex:0];
        EXPECT([[switchedRow1 leftExpression] isEqual:nameExpr]);
        EXPECT([switchedRow1 predicateOperatorType] == NSContainsPredicateOperatorType);

        // 5. Keyed decoding of NSPredicateEditorRowTemplate and NSPredicateEditor from nib keys.
        DictCoder *tCoder = [[[DictCoder alloc] initWithDictionary:[NSDictionary dictionaryWithObjectsAndKeys:
            [NSNumber numberWithInteger:1], @"NSPredicateTemplateType",
            [kindT templateViews], @"NSPredicateTemplateViews",
            [NSNumber numberWithInteger:0], @"NSPredicateTemplateOptions",
            [NSNumber numberWithInteger:NSDirectPredicateModifier], @"NSPredicateTemplateModifier",
            [NSNumber numberWithBool:NO], @"NSPredicateTemplateRightIsWildcard", nil]] autorelease];
        id decodedTemplate = [[[TemplateClass alloc] initWithCoder:tCoder] autorelease];
        EXPECT(decodedTemplate != nil);
        EXPECT([decodedTemplate matchForPredicate:p1] > 0);

        DictCoder *eCoder = [[[DictCoder alloc] initWithDictionary:[NSDictionary dictionaryWithObjectsAndKeys:
            [NSNumber numberWithDouble:28.0], @"NSRuleEditorSliceHeight",
            [NSNumber numberWithBool:YES], @"NSRuleEditorEditable",
            [NSNumber numberWithBool:YES], @"NSRuleEditorDisallowEmpty",
            [NSArray arrayWithObjects:compoundT, decodedTemplate, nameT, nil], @"NSPredicateTemplates",
            root, @"NSPredicateEditorPredicate", nil]] autorelease];
        NSRuleEditor *decoded = [[[EditorClass alloc] initWithCoder:eCoder] autorelease];
        EXPECT(decoded != nil);
        EXPECT([decoded rowHeight] == 28.0);
        EXPECT([decoded canRemoveAllRows] == NO);
        EXPECT([[decoded rowTemplates] count] == 3);
        EXPECT([decoded numberOfRows] == 3);

        // 6. canRemoveAllRows == NO prevents removing the compound root when it would leave 0 rows,
        // and disables its "-" button; toggling setCanRemoveAllRows:YES updates the button and allows removal.
        [editor removeRowAtIndex:2];
        EXPECT([editor numberOfRows] == 2);
        EXPECT([editor intrinsicContentSize].height == 50.0);

        [editor setCanRemoveAllRows:NO];
        NSButton *row0RemoveBtn = nil;
        for (NSView *sv in [editor subviews]) {
            if ([sv isKindOfClass:[NSButton class]] && NSMinY([sv frame]) < 25.0 &&
                [[(NSButton *)sv title] isEqualToString:@"-"]) {
                row0RemoveBtn = (NSButton *)sv;
            }
        }
        EXPECT(row0RemoveBtn != nil);
        EXPECT(![row0RemoveBtn isEnabled]);

        [editor removeRowAtIndex:0];
        EXPECT([editor numberOfRows] == 2);

        [editor setCanRemoveAllRows:YES];
        EXPECT([row0RemoveBtn isEnabled]);
        [editor removeRowAtIndex:0];
        EXPECT([editor numberOfRows] == 0);
    }
    if (g_failures) {
        fprintf(stderr, "FAIL: %d failure(s)\n", g_failures);
        return 1;
    }
    printf("PASS\n");
    return 0;
}
