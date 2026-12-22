#import <AppKit/NSPredicateEditor.h>
#import <Foundation/NSRaise.h>
#import <Foundation/NSArray.h>
#import <Foundation/NSCompoundPredicate.h>
#import <Foundation/NSIndexSet.h>
#import <AppKit/NSMenu.h>
#import <AppKit/NSMenuItem.h>
#import <AppKit/NSPopUpButton.h>
#import <AppKit/NSPredicateEditorRowTemplate.h>

@interface NSRuleEditor (NSPredicateEditorModel)
- (NSPredicateEditorRowTemplate *) _templateOfRow: (NSInteger) rowIndex;
- (void) _setTemplate: (NSPredicateEditorRowTemplate *) rowTemplate forRowAtIndex: (NSInteger) rowIndex;
- (NSInteger) _appendRowOfType: (NSRuleEditorRowType) type template: (NSPredicateEditorRowTemplate *) rowTemplate parentRow: (NSInteger) parentRow;
- (void) _removeAllRowsWithoutNotification;
- (void) _postRowsDidChange;
- (NSArray *) _buildDisplayViewsForRowAtIndex: (NSInteger) rowIndex;
- (void) _rowAtIndex: (NSInteger) rowIndex controlDidChange: (id) sender;
@end

static BOOL _popUpContainsItem(NSMenu *menu, id repObj, NSString *title) {
    for (NSMenuItem *existing in [menu itemArray]) {
        if ([existing isSeparatorItem])
            continue;
        id existingRep = [existing representedObject];
        if (repObj != nil && existingRep != nil && [existingRep isEqual: repObj])
            return YES;
        if (repObj == nil && existingRep == nil && title != nil && [[existing title] isEqualToString: title])
            return YES;
    }
    return NO;
}

static BOOL _selectMatchingItem(NSPopUpButton *popUp, id repObj, NSString *title) {
    NSArray *items = [popUp itemArray];
    for (NSUInteger i = 0; i < [items count]; i++) {
        NSMenuItem *item = [items objectAtIndex: i];
        if ([item isSeparatorItem])
            continue;
        id itemRep = [item representedObject];
        if (repObj != nil && itemRep != nil && [itemRep isEqual: repObj]) {
            [popUp selectItemAtIndex: (NSInteger) i];
            return YES;
        }
    }
    if (title != nil) {
        for (NSUInteger i = 0; i < [items count]; i++) {
            NSMenuItem *item = [items objectAtIndex: i];
            if (![item isSeparatorItem] && [[item title] isEqualToString: title]) {
                [popUp selectItemAtIndex: (NSInteger) i];
                return YES;
            }
        }
    }
    return NO;
}

@implementation NSPredicateEditor

- (NSArray *) _buildDisplayViewsForRowAtIndex: (NSInteger) rowIndex {
    NSArray *views = [super _buildDisplayViewsForRowAtIndex: rowIndex];
    if ([self rowTypeForRow: rowIndex] != NSRuleEditorRowTypeSimple ||
        [views count] == 0 || ![[views objectAtIndex: 0] isKindOfClass: [NSPopUpButton class]])
        return views;

    NSPopUpButton *leftPopUp = (NSPopUpButton *) [views objectAtIndex: 0];
    NSMenuItem *currentSelected = [leftPopUp selectedItem];
    id selectedRep = [[currentSelected representedObject] retain];
    NSString *selectedTitle = [[currentSelected title] copy];

    NSMenu *merged = [[[NSMenu alloc] initWithTitle: @""] autorelease];
    for (NSPredicateEditorRowTemplate *cand in [self rowTemplates]) {
        if ([cand compoundTypes] != nil)
            continue;
        NSArray *candViews = [cand templateViews];
        if ([candViews count] == 0 || ![[candViews objectAtIndex: 0] isKindOfClass: [NSPopUpButton class]])
            continue;
        NSPopUpButton *candPopUp = (NSPopUpButton *) [candViews objectAtIndex: 0];
        for (NSMenuItem *item in [candPopUp itemArray]) {
            if ([item isSeparatorItem])
                continue;
            if (_popUpContainsItem(merged, [item representedObject], [item title]))
                continue;
            NSMenuItem *copyItem = [[NSMenuItem alloc] initWithTitle: [item title] ?: @"" action: NULL keyEquivalent: @""];
            [copyItem setRepresentedObject: [item representedObject]];
            [copyItem setEnabled: [item isEnabled]];
            [merged addItem: copyItem];
            [copyItem release];
        }
    }

    if ([merged numberOfItems] > 0) {
        [leftPopUp setMenu: merged];
        if (!_selectMatchingItem(leftPopUp, selectedRep, selectedTitle))
            [leftPopUp selectItemAtIndex: 0];
    }
    [selectedRep release];
    [selectedTitle release];
    return views;
}

- (void) _rowAtIndex: (NSInteger) rowIndex controlDidChange: (id) sender {
    if ([self rowTypeForRow: rowIndex] == NSRuleEditorRowTypeSimple &&
        [sender isKindOfClass: [NSPopUpButton class]]) {
        NSPredicateEditorRowTemplate *current = [self _templateOfRow: rowIndex];
        NSArray *currentViews = [current templateViews];
        if ([currentViews count] > 0 && [currentViews objectAtIndex: 0] == sender) {
            NSMenuItem *chosen = [(NSPopUpButton *) sender selectedItem];
            id chosenRep = [chosen representedObject];
            NSString *chosenTitle = [chosen title];
            BOOL staysOnCurrent = (chosenRep != nil && [[current leftExpressions] containsObject: chosenRep]);
            if (!staysOnCurrent) {
                for (NSPredicateEditorRowTemplate *cand in [self rowTemplates]) {
                    if ([cand compoundTypes] != nil)
                        continue;
                    BOOL matches = (chosenRep != nil && [[cand leftExpressions] containsObject: chosenRep]);
                    if (!matches) {
                        NSArray *candViews = [cand templateViews];
                        if ([candViews count] > 0 && [[candViews objectAtIndex: 0] isKindOfClass: [NSPopUpButton class]]) {
                            for (NSMenuItem *item in [(NSPopUpButton *) [candViews objectAtIndex: 0] itemArray]) {
                                if (chosenRep != nil && [[item representedObject] isEqual: chosenRep]) {
                                    matches = YES;
                                    break;
                                }
                                if (chosenRep == nil && chosenTitle != nil && [[item title] isEqualToString: chosenTitle]) {
                                    matches = YES;
                                    break;
                                }
                            }
                        }
                    }
                    if (matches) {
                        NSPredicateEditorRowTemplate *replacement = [[cand copy] autorelease];
                        NSArray *repViews = [replacement templateViews];
                        if ([repViews count] > 0 && [[repViews objectAtIndex: 0] isKindOfClass: [NSPopUpButton class]])
                            _selectMatchingItem((NSPopUpButton *) [repViews objectAtIndex: 0], chosenRep, chosenTitle);
                        [self _setTemplate: replacement forRowAtIndex: rowIndex];
                        break;
                    }
                }
            }
        }
    }
    [super _rowAtIndex: rowIndex controlDidChange: sender];
}

// A new row is made from the first template matching the requested row type.
- (NSPredicateEditorRowTemplate *) _defaultTemplateForRowType: (NSRuleEditorRowType) type {
    BOOL wantCompound = type == NSRuleEditorRowTypeCompound;
    for (NSPredicateEditorRowTemplate *candidate in [self rowTemplates])
        if (([candidate compoundTypes] != nil) == wantCompound)
            return [[candidate copy] autorelease];
    return [[[[self rowTemplates] firstObject] copy] autorelease];
}

- (NSPredicate *) _predicateOfRow: (NSInteger) rowIndex {
    NSPredicateEditorRowTemplate *rowTemplate = [self _templateOfRow: rowIndex];
    if ([self rowTypeForRow: rowIndex] != NSRuleEditorRowTypeCompound)
        return [rowTemplate predicateWithSubpredicates: nil];
    NSMutableArray *parts = [NSMutableArray array];
    NSIndexSet *subrows = [self subrowIndexesForRow: rowIndex];
    for (NSUInteger i = [subrows firstIndex]; i != NSNotFound; i = [subrows indexGreaterThanIndex: i]) {
        NSPredicate *part = [self _predicateOfRow: (NSInteger) i];
        if (part)
            [parts addObject: part];
    }
    return [rowTemplate predicateWithSubpredicates: parts];
}

// The predicate built from top-level rows (single row directly, multiple combined with AND, nil if empty).
- (NSPredicate *) predicate {
    NSMutableArray *parts = [NSMutableArray array];
    NSIndexSet *subrows = [self subrowIndexesForRow: -1];
    for (NSUInteger i = [subrows firstIndex]; i != NSNotFound; i = [subrows indexGreaterThanIndex: i]) {
        NSPredicate *part = [self _predicateOfRow: (NSInteger) i];
        if (part)
            [parts addObject: part];
    }
    if ([parts count] == 0)
        return nil;
    if ([parts count] == 1)
        return [parts objectAtIndex: 0];
    return [NSCompoundPredicate andPredicateWithSubpredicates: parts];
}

- (id) objectValue {
    return [self predicate];
}

- (void) _addRowsForPredicate: (NSPredicate *) predicate parentRow: (NSInteger) parentRow {
    NSPredicateEditorRowTemplate *best = nil;
    double bestScore = 0;
    for (NSPredicateEditorRowTemplate *candidate in [self rowTemplates]) {
        double score = [candidate matchForPredicate: predicate];
        if (score > bestScore) {
            bestScore = score;
            best = candidate;
        }
    }
    if (best == nil)
        return;
    BOOL compound = [best compoundTypes] != nil;
    best = [[best copy] autorelease];
    NSInteger row = [self _appendRowOfType: compound ? NSRuleEditorRowTypeCompound : NSRuleEditorRowTypeSimple template: best parentRow: parentRow];
    [best setPredicate: predicate];
    if (compound)
        for (NSPredicate *sub in [best displayableSubpredicatesOfPredicate: predicate])
            [self _addRowsForPredicate: sub parentRow: row];
}

// Setting the value builds the rows that show the predicate, from the best matching template for each part; a predicate no template matches
// gives no row.
- (void) setObjectValue: (id) value {
    [self _removeAllRowsWithoutNotification];
    if ([value isKindOfClass: [NSPredicate class]])
        [self _addRowsForPredicate: value parentRow: -1];
    [self _postRowsDidChange];
}

- (void) dealloc {
    if (NS_EXTRA_ALLOCATED(NSPredicateEditor, self))
        [NS_EXTRA(NSPredicateEditor, self)->_rowTemplates release];
    NS_EXTRA_FREE(NSPredicateEditor, self);
    [super dealloc];
}

// The templates used to build and match editor rows.
- (NSArray *) rowTemplates {
    return NS_EXTRA(NSPredicateEditor, self)->_rowTemplates;
}

- (void) setRowTemplates: (NSArray *) rowTemplates {
    rowTemplates = [rowTemplates copy];
    [NS_EXTRA(NSPredicateEditor, self)->_rowTemplates release];
    NS_EXTRA(NSPredicateEditor, self)->_rowTemplates = rowTemplates;
}


- (NSMethodSignature *)methodSignatureForSelector:(SEL)aSelector
{
    return [NSMethodSignature signatureWithObjCTypes: "v@:"];
}

- (void)forwardInvocation:(NSInvocation *)anInvocation
{
    NSLog(@"Stub called: %@ in %@", NSStringFromSelector([anInvocation selector]), [self class]);
}

- (instancetype) initWithCoder: (NSCoder *) coder {
    if ((self = [super initWithCoder: coder])) {
        if ([coder allowsKeyedCoding]) {
            NSArray *templates = [coder decodeObjectForKey: @"NSPredicateTemplates"];
            if ([templates isKindOfClass: [NSArray class]])
                [self setRowTemplates: templates];
            NSPredicate *initial = [coder decodeObjectForKey: @"NSPredicateEditorPredicate"];
            if ([initial isKindOfClass: [NSPredicate class]])
                [self setObjectValue: initial];
        }
    }
    return self;
}

- (void) encodeWithCoder: (NSCoder *) coder {
    [super encodeWithCoder: coder];
    if ([coder allowsKeyedCoding]) {
        NSArray *templates = [self rowTemplates];
        if (templates != nil)
            [coder encodeObject: templates forKey: @"NSPredicateTemplates"];
        NSPredicate *pred = [self predicate];
        if (pred != nil)
            [coder encodeObject: pred forKey: @"NSPredicateEditorPredicate"];
    }
}

- (BOOL) _forceUseDelegate {
    NSUnimplementedMethod();
    return NO;
}

@end
