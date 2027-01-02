#import <AppKit/NSPredicateEditorRowTemplate.h>
#import <AppKit/NSDatePicker.h>
#import <AppKit/NSFont.h>
#import <AppKit/NSMenu.h>
#import <AppKit/NSMenuItem.h>
#import <AppKit/NSPopUpButton.h>
#import <AppKit/NSTextField.h>
#import <Foundation/NSArray.h>
#import <CoreData/NSEntityDescription.h>
#import <CoreData/NSAttributeDescription.h>
#import <CoreData/NSRelationshipDescription.h>
#import <Foundation/NSCoder.h>
#import <Foundation/NSCompoundPredicate.h>
#import <Foundation/NSData.h>
#import <Foundation/NSDate.h>
#import <Foundation/NSException.h>
#import <Foundation/NSExpression.h>
#import <Foundation/NSKeyedArchiver.h>
#import <Foundation/NSNumber.h>
#import <Foundation/NSString.h>

static NSArray *_representedObjectsFromPopUp(id view) {
    if (![view isKindOfClass: [NSPopUpButton class]])
        return nil;
    NSMutableArray *result = [NSMutableArray array];
    for (NSMenuItem *item in [(NSPopUpButton *) view itemArray]) {
        if ([item isSeparatorItem])
            continue;
        id rep = [item representedObject];
        if (rep != nil)
            [result addObject: rep];
    }
    return result;
}

static void _selectRepresentedObject(NSPopUpButton *popUp, id object) {
    if (object == nil)
        return;
    NSInteger idx = [popUp indexOfItemWithRepresentedObject: object];
    if (idx >= 0)
        [popUp selectItemAtIndex: idx];
}

static NSView *_copyTemplateView(NSView *view) {
    if ([view isKindOfClass: [NSPopUpButton class]]) {
        NSPopUpButton *src = (NSPopUpButton *) view;
        NSPopUpButton *dst = [[[src class] alloc] initWithFrame: [src frame] pullsDown: [src pullsDown]];
        NSMenu *srcMenu = [src menu];
        NSMenu *dstMenu = [[[NSMenu alloc] initWithTitle: srcMenu ? [srcMenu title] : @""] autorelease];
        for (NSMenuItem *item in [srcMenu itemArray]) {
            NSMenuItem *itemCopy = [[item copy] autorelease];
            [dstMenu addItem: itemCopy];
        }
        [dst setMenu: dstMenu];
        [dst setAutoenablesItems: [src autoenablesItems]];
        [dst setPreferredEdge: [src preferredEdge]];
        NSInteger sel = [src indexOfSelectedItem];
        if (sel >= 0 && sel < [dst numberOfItems])
            [dst selectItemAtIndex: sel];
        return [dst autorelease];
    }
    if ([view isKindOfClass: [NSDatePicker class]]) {
        NSDatePicker *src = (NSDatePicker *) view;
        NSDatePicker *dst = [[[src class] alloc] initWithFrame: [src frame]];
        [dst setDatePickerElements: [src datePickerElements]];
        [dst setDatePickerMode: [src datePickerMode]];
        [dst setDatePickerStyle: [src datePickerStyle]];
        [dst setPresentsCalendarOverlay: [src presentsCalendarOverlay]];
        if ([src dateValue] != nil)
            [dst setDateValue: [src dateValue]];
        if ([src minDate] != nil)
            [dst setMinDate: [src minDate]];
        if ([src maxDate] != nil)
            [dst setMaxDate: [src maxDate]];
        [dst setTimeInterval: [src timeInterval]];
        if ([src locale] != nil)
            [dst setLocale: [src locale]];
        if ([src calendar] != nil)
            [dst setCalendar: [src calendar]];
        if ([src timeZone] != nil)
            [dst setTimeZone: [src timeZone]];
        return [dst autorelease];
    }
    if ([view isKindOfClass: [NSTextField class]]) {
        NSTextField *src = (NSTextField *) view;
        NSTextField *dst = [[[src class] alloc] initWithFrame: [src frame]];
        [dst setEditable: [src isEditable]];
        [dst setSelectable: [src isSelectable]];
        [dst setBordered: [src isBordered]];
        [dst setBezeled: [src isBezeled]];
        [dst setDrawsBackground: [src drawsBackground]];
        [dst setAlignment: [src alignment]];
        if ([src font] != nil)
            [dst setFont: [src font]];
        if ([src placeholderString] != nil)
            [dst setPlaceholderString: [src placeholderString]];
        [dst setStringValue: [src stringValue] ?: @""];
        return [dst autorelease];
    }
    @try {
        NSData *archived = [NSKeyedArchiver archivedDataWithRootObject: view];
        if (archived != nil) {
            id unarchived = [NSKeyedUnarchiver unarchiveObjectWithData: archived];
            if ([unarchived isKindOfClass: [NSView class]])
                return (NSView *) unarchived;
        }
    } @catch (NSException *ignored) {
        (void) ignored;
    }
    return view;
}

typedef NS_ENUM(NSInteger, TemplatePopUpKind) {
    TemplatePopUpKindExpression,
    TemplatePopUpKindOperator,
    TemplatePopUpKindCompound,
};

// The menu titles of the template popups: a key path expression shows its key path, a constant its value; operators and compound types
// have fixed names (the same on macOS 10.14 and 26).
static NSString *_titleForRepresentedObject(id obj, TemplatePopUpKind kind) {
    if (kind == TemplatePopUpKindCompound && [obj isKindOfClass: [NSNumber class]]) {
        switch ((NSCompoundPredicateType) [obj unsignedIntegerValue]) {
        case NSAndPredicateType:
            return @"All";
        case NSOrPredicateType:
            return @"Any";
        case NSNotPredicateType:
            return @"None";
        }
    }
    if (kind == TemplatePopUpKindOperator && [obj isKindOfClass: [NSNumber class]]) {
        switch ((NSPredicateOperatorType) [obj unsignedIntegerValue]) {
        case NSLessThanPredicateOperatorType:
            return @"is less than";
        case NSLessThanOrEqualToPredicateOperatorType:
            return @"is less than or equal to";
        case NSGreaterThanPredicateOperatorType:
            return @"is greater than";
        case NSGreaterThanOrEqualToPredicateOperatorType:
            return @"is greater than or equal to";
        case NSEqualToPredicateOperatorType:
            return @"is";
        case NSNotEqualToPredicateOperatorType:
            return @"is not";
        case NSMatchesPredicateOperatorType:
            return @"matches";
        case NSLikePredicateOperatorType:
            return @"is like";
        case NSBeginsWithPredicateOperatorType:
            return @"begins with";
        case NSEndsWithPredicateOperatorType:
            return @"ends with";
        case NSInPredicateOperatorType:
            return @"in";
        case NSContainsPredicateOperatorType:
            return @"contains";
        case NSBetweenPredicateOperatorType:
            return @"between";
        default:
            break;
        }
    }
    if ([obj isKindOfClass: [NSExpression class]]) {
        if ([obj expressionType] == NSKeyPathExpressionType)
            return [obj keyPath];
        if ([obj expressionType] == NSConstantValueExpressionType)
            return [[obj constantValue] description] ?: @"";
    }
    return [obj description] ?: @"";
}

static NSPopUpButton *_popUpForRepresentedObjects(NSArray *objects, TemplatePopUpKind kind) {
    NSPopUpButton *popUp = [[[NSPopUpButton alloc] initWithFrame: NSMakeRect(0, 0, 100, 22) pullsDown: NO] autorelease];
    NSMenu *menu = [[[NSMenu alloc] initWithTitle: @""] autorelease];
    for (id obj in objects) {
        NSMenuItem *item = [[[NSMenuItem alloc] initWithTitle: _titleForRepresentedObject(obj, kind) action: NULL keyEquivalent: @""] autorelease];
        [item setRepresentedObject: obj];
        [menu addItem: item];
    }
    [popUp setMenu: menu];
    if ([popUp numberOfItems] > 0)
        [popUp selectItemAtIndex: 0];
    return popUp;
}

// A row template describes the rows of a predicate editor that it can show: a comparison template the left expressions, the operators, the
// modifier, the options and either the right expressions or the attribute type of a free right-hand value; a compound template the compound
// types. This class keeps that description, decodes nib-archived templates, maintains the template views, and maps between views and predicates.
@implementation NSPredicateEditorRowTemplate

+ (NSArray *) templatesWithAttributeKeyPaths: (NSArray *) keyPaths
                         inEntityDescription: (NSEntityDescription *) entityDescription {
    NSMutableArray *templates = [NSMutableArray array];
    for (NSString *keyPath in keyPaths) {
        NSArray *components = [keyPath componentsSeparatedByString: @"."];
        NSEntityDescription *entity = entityDescription;
        NSComparisonPredicateModifier modifier = NSDirectPredicateModifier;
        for (NSUInteger index = 0; index + 1 < [components count]; index++) {
            NSRelationshipDescription *relationship = [[entity relationshipsByName] objectForKey: [components objectAtIndex: index]];
            if ([relationship isToMany])
                modifier = NSAnyPredicateModifier;
            entity = [relationship destinationEntity];
        }
        NSAttributeDescription *attribute = [[entity attributesByName] objectForKey: [components lastObject]];
        if (attribute == nil)
            continue;
        NSAttributeType type = [attribute attributeType];
        NSMutableArray *operators = [NSMutableArray arrayWithObjects:
            [NSNumber numberWithInteger: NSEqualToPredicateOperatorType],
            [NSNumber numberWithInteger: NSNotEqualToPredicateOperatorType], nil];
        switch (type) {
            case NSStringAttributeType:
                [operators addObject: [NSNumber numberWithInteger: NSContainsPredicateOperatorType]];
                [operators addObject: [NSNumber numberWithInteger: NSBeginsWithPredicateOperatorType]];
                [operators addObject: [NSNumber numberWithInteger: NSEndsWithPredicateOperatorType]];
                break;
            case NSInteger16AttributeType:
            case NSInteger32AttributeType:
            case NSInteger64AttributeType:
            case NSDecimalAttributeType:
            case NSDoubleAttributeType:
            case NSFloatAttributeType:
            case NSDateAttributeType:
                [operators addObject: [NSNumber numberWithInteger: NSLessThanPredicateOperatorType]];
                [operators addObject: [NSNumber numberWithInteger: NSLessThanOrEqualToPredicateOperatorType]];
                [operators addObject: [NSNumber numberWithInteger: NSGreaterThanPredicateOperatorType]];
                [operators addObject: [NSNumber numberWithInteger: NSGreaterThanOrEqualToPredicateOperatorType]];
                break;
            case NSBooleanAttributeType:
                break;
            default:
                // The row template has no value editor for this attribute type.
                continue;
        }
        NSArray *left = [NSArray arrayWithObject: [NSExpression expressionForKeyPath: keyPath]];
        NSPredicateEditorRowTemplate *template = [[self alloc] initWithLeftExpressions: left
             rightExpressionAttributeType: type modifier: modifier operators: operators options: 0];
        [templates addObject: template];
        [template release];
    }
    return templates;
}

- (instancetype) initWithCoder: (NSCoder *) coder {
    if ((self = [super init])) {
        if ([coder allowsKeyedCoding]) {
            NSInteger templateType = [coder decodeIntegerForKey: @"NSPredicateTemplateType"];
            NSArray *views = [coder decodeObjectForKey: @"NSPredicateTemplateViews"];
            if ([views isKindOfClass: [NSArray class]])
                NS_EXTRA(NSPredicateEditorRowTemplate, self)->_templateViews = [views copy];
            NS_EXTRA(NSPredicateEditorRowTemplate, self)->_options = (NSUInteger) [coder decodeIntegerForKey: @"NSPredicateTemplateOptions"];
            NS_EXTRA(NSPredicateEditorRowTemplate, self)->_modifier = (NSComparisonPredicateModifier) [coder decodeIntegerForKey: @"NSPredicateTemplateModifier"];
            NS_EXTRA(NSPredicateEditorRowTemplate, self)->_rightExpressionAttributeType = (NSUInteger) [coder decodeIntegerForKey: @"NSPredicateTemplateRightAttributeType"];
            BOOL leftWild = [coder decodeBoolForKey: @"NSPredicateTemplateLeftIsWildcard"];
            BOOL rightWild = [coder decodeBoolForKey: @"NSPredicateTemplateRightIsWildcard"];

            if (templateType == 2) {
                NSArray *types = [views count] > 0 ? _representedObjectsFromPopUp([views objectAtIndex: 0]) : [NSArray array];
                NS_EXTRA(NSPredicateEditorRowTemplate, self)->_compoundTypes = [(types ?: [NSArray array]) copy];
            } else {
                if (!leftWild && [views count] >= 1)
                    NS_EXTRA(NSPredicateEditorRowTemplate, self)->_leftExpressions = [_representedObjectsFromPopUp([views objectAtIndex: 0]) copy];
                if ([views count] >= 2)
                    NS_EXTRA(NSPredicateEditorRowTemplate, self)->_operators = [_representedObjectsFromPopUp([views objectAtIndex: 1]) copy];
                if (!rightWild && [views count] >= 3)
                    NS_EXTRA(NSPredicateEditorRowTemplate, self)->_rightExpressions = [_representedObjectsFromPopUp([views objectAtIndex: 2]) copy];
            }
        }
    }
    return self;
}

- (void) encodeWithCoder: (NSCoder *) coder {
    if (![coder allowsKeyedCoding])
        return;
    BOOL isCompound = [self compoundTypes] != nil;
    [coder encodeInteger: isCompound ? 2 : 1 forKey: @"NSPredicateTemplateType"];
    [coder encodeObject: [self templateViews] forKey: @"NSPredicateTemplateViews"];
    [coder encodeInteger: (NSInteger) [self options] forKey: @"NSPredicateTemplateOptions"];
    [coder encodeInteger: (NSInteger) [self modifier] forKey: @"NSPredicateTemplateModifier"];
    [coder encodeInteger: (NSInteger) [self rightExpressionAttributeType] forKey: @"NSPredicateTemplateRightAttributeType"];
    [coder encodeBool: NO forKey: @"NSPredicateTemplateLeftIsWildcard"];
    [coder encodeBool: (!isCompound && [self rightExpressions] == nil) forKey: @"NSPredicateTemplateRightIsWildcard"];
}

- (instancetype) initWithLeftExpressions: (NSArray *) leftExpressions
            rightExpressionAttributeType: (NSUInteger) attributeType
                                modifier: (NSComparisonPredicateModifier) modifier
                               operators: (NSArray *) operators
                                 options: (NSUInteger) options {
    if ((self = [super init])) {
        NS_EXTRA(NSPredicateEditorRowTemplate, self)->_leftExpressions = [leftExpressions copy];
        NS_EXTRA(NSPredicateEditorRowTemplate, self)->_rightExpressionAttributeType = attributeType;
        NS_EXTRA(NSPredicateEditorRowTemplate, self)->_modifier = modifier;
        NS_EXTRA(NSPredicateEditorRowTemplate, self)->_operators = [operators copy];
        NS_EXTRA(NSPredicateEditorRowTemplate, self)->_options = options;
    }
    return self;
}

- (instancetype) initWithLeftExpressions: (NSArray *) leftExpressions
                        rightExpressions: (NSArray *) rightExpressions
                                modifier: (NSComparisonPredicateModifier) modifier
                               operators: (NSArray *) operators
                                 options: (NSUInteger) options {
    if ((self = [self initWithLeftExpressions: leftExpressions
                 rightExpressionAttributeType: 0
                                     modifier: modifier
                                    operators: operators
                                      options: options]))
        NS_EXTRA(NSPredicateEditorRowTemplate, self)->_rightExpressions = [rightExpressions copy];
    return self;
}

- (instancetype) initWithCompoundTypes: (NSArray *) compoundTypes {
    if ((self = [super init]))
        NS_EXTRA(NSPredicateEditorRowTemplate, self)->_compoundTypes = [compoundTypes copy];
    return self;
}

- (void) dealloc {
    if (NS_EXTRA_ALLOCATED(NSPredicateEditorRowTemplate, self)) {
        [NS_EXTRA(NSPredicateEditorRowTemplate, self)->_leftExpressions release];
        [NS_EXTRA(NSPredicateEditorRowTemplate, self)->_rightExpressions release];
        [NS_EXTRA(NSPredicateEditorRowTemplate, self)->_operators release];
        [NS_EXTRA(NSPredicateEditorRowTemplate, self)->_compoundTypes release];
        [NS_EXTRA(NSPredicateEditorRowTemplate, self)->_predicate release];
        [NS_EXTRA(NSPredicateEditorRowTemplate, self)->_templateViews release];
    }
    NS_EXTRA_FREE(NSPredicateEditorRowTemplate, self);
    [super dealloc];
}

- (id) copyWithZone: (NSZone *) zone {
    NSPredicateEditorRowTemplate *copy = [[[self class] allocWithZone: zone] init];
    if (copy == nil)
        return nil;
    NS_EXTRA(NSPredicateEditorRowTemplate, copy)->_leftExpressions = [NS_EXTRA(NSPredicateEditorRowTemplate, self)->_leftExpressions copy];
    NS_EXTRA(NSPredicateEditorRowTemplate, copy)->_rightExpressions = [NS_EXTRA(NSPredicateEditorRowTemplate, self)->_rightExpressions copy];
    NS_EXTRA(NSPredicateEditorRowTemplate, copy)->_rightExpressionAttributeType = NS_EXTRA(NSPredicateEditorRowTemplate, self)->_rightExpressionAttributeType;
    NS_EXTRA(NSPredicateEditorRowTemplate, copy)->_modifier = NS_EXTRA(NSPredicateEditorRowTemplate, self)->_modifier;
    NS_EXTRA(NSPredicateEditorRowTemplate, copy)->_operators = [NS_EXTRA(NSPredicateEditorRowTemplate, self)->_operators copy];
    NS_EXTRA(NSPredicateEditorRowTemplate, copy)->_options = NS_EXTRA(NSPredicateEditorRowTemplate, self)->_options;
    NS_EXTRA(NSPredicateEditorRowTemplate, copy)->_compoundTypes = [NS_EXTRA(NSPredicateEditorRowTemplate, self)->_compoundTypes copy];
    NSArray *views = NS_EXTRA(NSPredicateEditorRowTemplate, self)->_templateViews;
    if (views != nil) {
        NSMutableArray *copiedViews = [NSMutableArray arrayWithCapacity: [views count]];
        for (NSView *view in views)
            [copiedViews addObject: _copyTemplateView(view)];
        NS_EXTRA(NSPredicateEditorRowTemplate, copy)->_templateViews = [copiedViews copy];
    }
    return copy;
}

- (NSArray *) leftExpressions {
    return NS_EXTRA(NSPredicateEditorRowTemplate, self)->_leftExpressions;
}

- (NSArray *) rightExpressions {
    return NS_EXTRA(NSPredicateEditorRowTemplate, self)->_rightExpressions;
}

- (NSUInteger) rightExpressionAttributeType {
    return NS_EXTRA(NSPredicateEditorRowTemplate, self)->_rightExpressionAttributeType;
}

- (NSComparisonPredicateModifier) modifier {
    return NS_EXTRA(NSPredicateEditorRowTemplate, self)->_modifier;
}

- (NSArray *) operators {
    return NS_EXTRA(NSPredicateEditorRowTemplate, self)->_operators;
}

- (NSUInteger) options {
    return NS_EXTRA(NSPredicateEditorRowTemplate, self)->_options;
}

- (NSArray *) compoundTypes {
    return NS_EXTRA(NSPredicateEditorRowTemplate, self)->_compoundTypes;
}

- (double) matchForPredicate: (NSPredicate *) predicate {
    NSArray *compoundTypes = [self compoundTypes];
    if (compoundTypes != nil) {
        if (![predicate isKindOfClass: [NSCompoundPredicate class]])
            return 0;
        NSNumber *type = [NSNumber numberWithUnsignedInteger: [(NSCompoundPredicate *) predicate compoundPredicateType]];
        return [compoundTypes containsObject: type] ? 1 : 0;
    }
    if (![predicate isKindOfClass: [NSComparisonPredicate class]])
        return 0;
    NSComparisonPredicate *comparison = (NSComparisonPredicate *) predicate;
    if ([comparison comparisonPredicateModifier] != [self modifier])
        return 0;
    if (![[self leftExpressions] containsObject: [comparison leftExpression]])
        return 0;
    NSNumber *op = [NSNumber numberWithUnsignedInteger: [comparison predicateOperatorType]];
    if (![[self operators] containsObject: op])
        return 0;
    NSArray *rights = [self rightExpressions];
    if (rights != nil && ![rights containsObject: [comparison rightExpression]])
        return 0;
    return 1;
}

- (NSArray *) templateViews {
    NSArray *views = NS_EXTRA(NSPredicateEditorRowTemplate, self)->_templateViews;
    if (views != nil)
        return views;

    if ([self compoundTypes] != nil) {
        // macOS shows the connecting words as a second, one item popup
        NSPopUpButton *popUp = _popUpForRepresentedObjects([self compoundTypes], TemplatePopUpKindCompound);
        NSPopUpButton *words = [[[NSPopUpButton alloc] initWithFrame: NSMakeRect(0, 0, 100, 22) pullsDown: NO] autorelease];
        [words addItemWithTitle: @"of the following are true"];
        views = [[NSArray alloc] initWithObjects: popUp, words, nil];
    } else if ([self leftExpressions] != nil || [self operators] != nil) {
        NSPopUpButton *leftPopUp = _popUpForRepresentedObjects([self leftExpressions] ?: [NSArray array], TemplatePopUpKindExpression);
        NSPopUpButton *opPopUp = _popUpForRepresentedObjects([self operators] ?: [NSArray array], TemplatePopUpKindOperator);
        NSView *rightView = nil;
        if ([self rightExpressions] != nil) {
            rightView = _popUpForRepresentedObjects([self rightExpressions], TemplatePopUpKindExpression);
        } else if ([self rightExpressionAttributeType] == 900) {
            rightView = [[[NSDatePicker alloc] initWithFrame: NSMakeRect(0, 0, 120, 22)] autorelease];
            [[(NSDatePicker *) rightView cell] setControlSize: NSSmallControlSize];
        } else {
            // the free text field is wide for text and narrow for numbers and booleans (the attribute types 100 to 600 and 800)
            NSUInteger type = [self rightExpressionAttributeType];
            BOOL narrow = (type >= 100 && type <= 600) || type == 800;
            NSTextField *field = [[[NSTextField alloc] initWithFrame: NSMakeRect(0, 0, narrow ? 25 : 160, 18)] autorelease];
            [field setEditable: YES];
            [field setBezeled: YES];
            [[field cell] setControlSize: NSSmallControlSize];
            [field setFont: [NSFont systemFontOfSize: [NSFont systemFontSizeForControlSize: NSSmallControlSize]]];
            rightView = field;
        }
        views = [[NSArray alloc] initWithObjects: leftPopUp, opPopUp, rightView, nil];
    } else {
        views = [[NSArray alloc] init];
    }
    NS_EXTRA(NSPredicateEditorRowTemplate, self)->_templateViews = views;
    return views;
}

- (void) setPredicate: (NSPredicate *) predicate {
    predicate = [predicate retain];
    [NS_EXTRA(NSPredicateEditorRowTemplate, self)->_predicate release];
    NS_EXTRA(NSPredicateEditorRowTemplate, self)->_predicate = predicate;

    NSArray *views = [self templateViews];
    if ([predicate isKindOfClass: [NSCompoundPredicate class]]) {
        if ([views count] >= 1 && [[views objectAtIndex: 0] isKindOfClass: [NSPopUpButton class]]) {
            NSNumber *typeNum = [NSNumber numberWithUnsignedInteger: [(NSCompoundPredicate *) predicate compoundPredicateType]];
            _selectRepresentedObject((NSPopUpButton *) [views objectAtIndex: 0], typeNum);
        }
        return;
    }

    if (![predicate isKindOfClass: [NSComparisonPredicate class]])
        return;

    NSComparisonPredicate *comparison = (NSComparisonPredicate *) predicate;
    if ([views count] >= 1 && [[views objectAtIndex: 0] isKindOfClass: [NSPopUpButton class]])
        _selectRepresentedObject((NSPopUpButton *) [views objectAtIndex: 0], [comparison leftExpression]);
    if ([views count] >= 2 && [[views objectAtIndex: 1] isKindOfClass: [NSPopUpButton class]]) {
        NSNumber *opNum = [NSNumber numberWithUnsignedInteger: [comparison predicateOperatorType]];
        _selectRepresentedObject((NSPopUpButton *) [views objectAtIndex: 1], opNum);
    }
    if ([views count] >= 3) {
        id rightView = [views objectAtIndex: 2];
        NSExpression *rightExpr = [comparison rightExpression];
        if ([rightView isKindOfClass: [NSPopUpButton class]]) {
            _selectRepresentedObject((NSPopUpButton *) rightView, rightExpr);
        } else if ([rightView isKindOfClass: [NSDatePicker class]]) {
            if ([rightExpr expressionType] == NSConstantValueExpressionType &&
                [[rightExpr constantValue] isKindOfClass: [NSDate class]])
                [(NSDatePicker *) rightView setDateValue: [rightExpr constantValue]];
        } else if ([rightView isKindOfClass: [NSTextField class]]) {
            if ([rightExpr expressionType] == NSConstantValueExpressionType) {
                id val = [rightExpr constantValue];
                NSString *text = [val isKindOfClass: [NSString class]] ? val : (val != nil ? [val description] : @"");
                [(NSTextField *) rightView setStringValue: text];
            }
        }
    }
}

- (NSPredicate *) predicateWithSubpredicates: (NSArray *) subpredicates {
    NSArray *views = [self templateViews];
    NSArray *compoundTypes = [self compoundTypes];
    if (compoundTypes != nil) {
        NSCompoundPredicateType type = NSAndPredicateType;
        id selectedType = ([views count] >= 1 && [[views objectAtIndex: 0] isKindOfClass: [NSPopUpButton class]])
                              ? [[(NSPopUpButton *) [views objectAtIndex: 0] selectedItem] representedObject]
                              : nil;
        if ([selectedType isKindOfClass: [NSNumber class]])
            type = (NSCompoundPredicateType) [selectedType unsignedIntegerValue];
        else if ([NS_EXTRA(NSPredicateEditorRowTemplate, self)->_predicate isKindOfClass: [NSCompoundPredicate class]])
            type = [(NSCompoundPredicate *) NS_EXTRA(NSPredicateEditorRowTemplate, self)->_predicate compoundPredicateType];
        else if ([compoundTypes count] > 0)
            type = (NSCompoundPredicateType) [[compoundTypes objectAtIndex: 0] unsignedIntegerValue];
        return [[[NSCompoundPredicate alloc] initWithType: type subpredicates: subpredicates ? subpredicates : [NSArray array]] autorelease];
    }

    NSComparisonPredicate *stored = [NS_EXTRA(NSPredicateEditorRowTemplate, self)->_predicate isKindOfClass: [NSComparisonPredicate class]]
                                        ? (NSComparisonPredicate *) NS_EXTRA(NSPredicateEditorRowTemplate, self)->_predicate
                                        : nil;
    NSExpression *leftExpr = nil;
    if ([views count] >= 1 && [[views objectAtIndex: 0] isKindOfClass: [NSPopUpButton class]]) {
        id rep = [[(NSPopUpButton *) [views objectAtIndex: 0] selectedItem] representedObject];
        if ([rep isKindOfClass: [NSExpression class]])
            leftExpr = rep;
    }
    if (leftExpr == nil)
        leftExpr = stored ? [stored leftExpression] : [[self leftExpressions] firstObject];

    NSNumber *opNum = nil;
    if ([views count] >= 2 && [[views objectAtIndex: 1] isKindOfClass: [NSPopUpButton class]]) {
        id rep = [[(NSPopUpButton *) [views objectAtIndex: 1] selectedItem] representedObject];
        if ([rep isKindOfClass: [NSNumber class]])
            opNum = rep;
    }
    if (opNum == nil)
        opNum = stored ? [NSNumber numberWithUnsignedInteger: [stored predicateOperatorType]] : [[self operators] firstObject];

    NSExpression *rightExpr = nil;
    if ([views count] >= 3) {
        id rightView = [views objectAtIndex: 2];
        if ([rightView isKindOfClass: [NSPopUpButton class]]) {
            id rep = [[(NSPopUpButton *) rightView selectedItem] representedObject];
            if ([rep isKindOfClass: [NSExpression class]])
                rightExpr = rep;
        } else if ([rightView isKindOfClass: [NSDatePicker class]]) {
            NSDate *date = [(NSDatePicker *) rightView dateValue];
            if (date != nil)
                rightExpr = [NSExpression expressionForConstantValue: date];
        } else if ([rightView isKindOfClass: [NSTextField class]]) {
            NSString *str = [(NSTextField *) rightView stringValue] ?: @"";
            NSUInteger attrType = [self rightExpressionAttributeType];
            id value = str;
            if (attrType == 100 || attrType == 200 || attrType == 300)
                value = [NSNumber numberWithLongLong: [str longLongValue]];
            else if (attrType == 400 || attrType == 500 || attrType == 600)
                value = [NSNumber numberWithDouble: [str doubleValue]];
            else if (attrType == 800)
                value = [NSNumber numberWithBool: [str boolValue]];
            rightExpr = [NSExpression expressionForConstantValue: value];
        }
    }
    if (rightExpr == nil && stored != nil)
        rightExpr = [stored rightExpression];

    if (leftExpr != nil && opNum != nil && rightExpr != nil) {
        return [NSComparisonPredicate predicateWithLeftExpression: leftExpr
                                                  rightExpression: rightExpr
                                                         modifier: [self modifier]
                                                             type: (NSPredicateOperatorType) [opNum unsignedIntegerValue]
                                                          options: [self options]];
    }
    return NS_EXTRA(NSPredicateEditorRowTemplate, self)->_predicate;
}

- (NSArray *) displayableSubpredicatesOfPredicate: (NSPredicate *) predicate {
    if ([predicate isKindOfClass: [NSCompoundPredicate class]])
        return [(NSCompoundPredicate *) predicate subpredicates];
    return nil;
}

@end
