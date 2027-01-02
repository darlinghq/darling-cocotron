// Copyright (C) 2027 Lubos Dolezel
//
// Selection and model changes enter through public controller and browser APIs.
#import <AppKit/AppKit.h>
#import <AppKit/NSPredicateEditorRowTemplate.h>
#import <CoreData/NSEntityDescription.h>
#import <CoreData/NSAttributeDescription.h>
#include <stdio.h>

static int failures;
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %d: %s\n", __LINE__, #__VA_ARGS__); failures++; } } while (0)

@interface TreeModel : NSObject {
    NSArray *_children;
}
@property(copy) NSArray *children;
@end
@implementation TreeModel
@synthesize children = _children;
- (void) dealloc {
    [_children release];
    [super dealloc];
}
@end

@interface ChangeCounter : NSObject {
    @public
    NSUInteger changes;
}
@end
@implementation ChangeCounter
- (void) observeValueForKeyPath: (NSString *) path ofObject: (id) object change: (NSDictionary *) change context: (void *) context {
    changes++;
}
@end

static NSIndexPath *treePath(NSUInteger section, NSUInteger row)
{
    NSUInteger indexes[] = {section, row};
    return [NSIndexPath indexPathWithIndexes: indexes length: 2];
}

// The actions of a controller create their object when the current event is over.
static void finishEvent(void)
{
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]];
}

static void testTree(void)
{
    TreeModel *branch = [[[TreeModel alloc] init] autorelease];
    TreeModel *first = [[[TreeModel alloc] init] autorelease];
    TreeModel *second = [[[TreeModel alloc] init] autorelease];
    [branch setChildren: [NSArray arrayWithObjects: first, second, nil]];
    NSTreeController *tree = [[[NSTreeController alloc] initWithContent: [NSMutableArray arrayWithObject: branch]] autorelease];
    [tree setChildrenKeyPath: @"children"];
    [tree setObjectClass: [TreeModel class]];
    [tree setAvoidsEmptySelection: NO];
    NSTreeNode *root = [tree arrangedObjects];
    NSTreeNode *group = [[root childNodes] firstObject];
    CHECK([[tree childrenKeyPathForNode: group] isEqual: @"children"]);
    CHECK([tree countKeyPathForNode: group] == nil && [tree leafKeyPathForNode: group] == nil);
    [tree setSelectionIndexPath: [NSIndexPath indexPathWithIndex: 0]];
    CHECK([tree canAddChild] && [tree canInsert] && [tree canInsertChild]);
    ChangeCounter *counter = [[[ChangeCounter alloc] init] autorelease];
    [tree addObserver: counter forKeyPath: @"arrangedObjects" options: 0 context: NULL];
    [group addObserver: counter forKeyPath: @"childNodes" options: 0 context: NULL];
    [tree addChild: nil];
    finishEvent();
    CHECK([[branch children] count] == 3 && counter->changes > 0);
    [tree setSelectionIndexPath: [NSIndexPath indexPathWithIndex: 0]];
    [tree insertChild: nil];
    finishEvent();
    CHECK([[branch children] count] == 4);
    [tree insert: nil];
    finishEvent();
    CHECK([[tree content] count] == 1); // beside the inserted object, which is selected
    CHECK([[branch children] count] == 5);

    TreeModel *new = [[[TreeModel alloc] init] autorelease];
    [tree insertObject: new atArrangedObjectIndexPath: treePath(0, 5)];
    CHECK([[branch children] lastObject] == new);
    NSTreeNode *moved = [[group childNodes] lastObject];
    [tree moveNode: moved toIndexPath: treePath(0, 0)];
    CHECK([[group childNodes] firstObject] == moved && [[branch children] firstObject] == new);
    [tree removeObjectAtArrangedObjectIndexPath: treePath(0, 0)];
    CHECK([[branch children] count] == 5);
    [tree insertObjects: [NSArray arrayWithObjects: new, [[[TreeModel alloc] init] autorelease], nil]
        atArrangedObjectIndexPaths: [NSArray arrayWithObjects: treePath(0, 0), treePath(0, 6), nil]];
    NSArray *children = [group childNodes];
    [tree moveNodes: [NSArray arrayWithObjects: [children objectAtIndex: 0], [children objectAtIndex: 1], nil]
        toIndexPath: treePath(0, 5)];
    [tree removeObjectsAtArrangedObjectIndexPaths: [NSArray arrayWithObjects: treePath(0, 5), treePath(0, 6), nil]];
    CHECK([[branch children] count] == 5);
    [group removeObserver: counter forKeyPath: @"childNodes"];
    [tree removeObserver: counter forKeyPath: @"arrangedObjects"];

    NSMutableArray *wide = [NSMutableArray array];
    NSMutableArray *paths = [NSMutableArray array];
    for (NSUInteger i = 0; i < 2048; i++) {
        TreeModel *item = [[TreeModel alloc] init];
        [wide addObject: item];
        [item release];
        [paths addObject: treePath(0, i)];
    }
    [tree insertObjects: wide atArrangedObjectIndexPaths: paths];
    CHECK([[branch children] count] == 2053);
    [tree removeObjectsAtArrangedObjectIndexPaths: paths];
    CHECK([[branch children] count] == 5);

    TreeModel *deep = [[[TreeModel alloc] init] autorelease];
    TreeModel *parent = deep;
    NSMutableIndexSet *depthIndexes = [NSMutableIndexSet indexSet];
    for (NSUInteger i = 0; i < 2048; i++) {
        TreeModel *child = [[[TreeModel alloc] init] autorelease];
        [parent setChildren: [NSArray arrayWithObject: child]];
        parent = child;
        [depthIndexes addIndex: i];
    }
    [tree setContent: [NSArray arrayWithObject: deep]];
    NSUInteger zeros[2049] = {0};
    NSIndexPath *bottom = [NSIndexPath indexPathWithIndexes: zeros length: [depthIndexes count] + 1];
    NSTreeNode *last = [[tree arrangedObjects] descendantNodeAtIndexPath: bottom];
    CHECK([last representedObject] == parent && [[last indexPath] isEqual: bottom]);
}

@interface BrowserSource : NSObject <NSBrowserDelegate>
@end

@implementation BrowserSource
- (NSInteger) browser: (NSBrowser *) browser numberOfChildrenOfItem: (id) item {
    return item == nil || [item isEqual: @"A"] ? 1 : 0;
}
- (id) browser: (NSBrowser *) browser child: (NSInteger) index ofItem: (id) item {
    return item == nil ? @"A" : @"leaf";
}
- (BOOL) browser: (NSBrowser *) browser isLeafItem: (id) item { return [item isEqual: @"leaf"]; }
- (id) browser: (NSBrowser *) browser objectValueForItem: (id) item { return item; }
- (NSString *) browser: (NSBrowser *) browser titleOfColumn: (NSInteger) column { return column == 0 ? @"Root" : @"Child"; }
@end

@interface MatrixBrowserSource : NSObject <NSBrowserDelegate>
@end
@implementation MatrixBrowserSource
- (NSInteger) browser: (NSBrowser *) browser numberOfRowsInColumn: (NSInteger) column { return column == 0 ? 2 : 0; }
- (void) browser: (NSBrowser *) browser willDisplayCell: (NSBrowserCell *) cell atRow: (NSInteger) row column: (NSInteger) column {
    [cell setStringValue: row == 0 ? @"first" : @"second"];
    [cell setLeaf: YES];
}
@end

static void testBrowser(void)
{
    NSBrowser *browser = [[[NSBrowser alloc] initWithFrame: NSMakeRect(0, 0, 300, 180)] autorelease];
    CHECK(![browser isLoaded]);
    BrowserSource *source = [[[BrowserSource alloc] init] autorelease];
    [browser setDelegate: source];
    [browser loadColumnZero];
    CHECK([browser isLoaded] && [browser numberOfVisibleColumns] >= 1);
    CHECK([[browser titleOfColumn: 0] isEqual: @"Root"]);
    CHECK([browser setPath: @"/A/leaf"]);
    CHECK([[browser path] isEqual: @"/A/leaf"]);
    CHECK([[browser pathToColumn: 1] isEqual: @"/A"]);
    NSIndexPath *path = treePath(0, 0);
    CHECK([[browser indexPathForColumn: 1] isEqual: [NSIndexPath indexPathWithIndex: 0]]);
    CHECK([[browser selectionIndexPath] isEqual: path] && [[browser selectionIndexPaths] count] == 1);
    CHECK([[browser itemAtIndexPath: path] isEqual: @"leaf"] && [browser isLeafItem: @"leaf"]);
    [browser setPathSeparator: @"|"];
    CHECK([[browser pathSeparator] isEqualToString: @"|"]);
    [browser setSelectionIndexPath: path];
    [browser setSelectionIndexPaths: [NSArray arrayWithObject: path]];
    CHECK([[browser path] isEqual: @"|A|leaf"]);
    [browser setAllowsTypeSelect: NO];
    CHECK(![browser allowsTypeSelect]);
    CHECK(![browser getRow: NULL column: NULL forPoint: NSMakePoint(-10, -10)]);
    CHECK(NSIsEmptyRect([browser frameOfRow: -1 inColumn: 0]));
    [browser scrollRowToVisible: 0 inColumn: 1];
    [browser displayColumn: 0];
    [browser displayAllColumns];
    [browser editItemAtIndexPath: [NSIndexPath indexPathWithIndex: 5] withEvent: nil select: YES];
    [browser reloadDataForRowIndexes: [NSIndexSet indexSetWithIndex: 0] inColumn: 0];
    [browser noteHeightOfRowsWithIndexesChanged: [NSIndexSet indexSetWithIndex: 0] inColumn: 0];
    [browser setWidth: 130.5 ofColumn: 0];
    CHECK([browser widthOfColumn: 0] == 131);
    CHECK([browser columnWidthForColumnContentWidth: [browser columnContentWidthForColumnWidth: 130.5]] == 130.5);
    [browser setDraggingSourceOperationMask: NSDragOperationCopy forLocal: YES];
    [browser setDraggingSourceOperationMask: NSDragOperationNone forLocal: NO];
    CHECK(![browser canDragRowsWithIndexes: [NSIndexSet indexSet] inColumn: 0 withEvent: nil]);
    CHECK([browser draggingImageForRowsWithIndexes: [NSIndexSet indexSet] inColumn: 0 withEvent: nil offset: NULL] == nil);
    [NSBrowser removeSavedColumnsWithAutosaveName: @"ListBrowserTest"];
    MatrixBrowserSource *matrixSource = [[[MatrixBrowserSource alloc] init] autorelease];
    [browser setDelegate: matrixSource];
    [browser setAllowsMultipleSelection: YES];
    [browser reloadColumn: 0];
    [browser selectRow: 0 inColumn: 0];
    [browser selectAll: nil];
    CHECK([[browser selectedRowIndexesInColumn: 0] count] == 2);
}

@interface ControllerDelegate : NSObject <NSPageControllerDelegate, NSRuleEditorDelegate, NSOutlineViewDataSource> {
    @public
    NSUInteger commits;
    NSUInteger transitions;
    NSUInteger actions;
}
@end
@implementation ControllerDelegate
- (BOOL) handleCell: (NSCell *) cell {
    actions++;
    return YES;
}

- (void) controller: (NSController *) controller didCommit: (BOOL) success context: (void *) context {
    CHECK(success && context == self);
    commits++;
}
- (NSPageControllerObjectIdentifier) pageController: (NSPageController *) controller identifierForObject: (id) object { return @"page"; }
- (NSViewController *) pageController: (NSPageController *) controller viewControllerForIdentifier: (NSString *) identifier {
    NSViewController *page = [[[NSViewController alloc] initWithNibName: nil bundle: nil] autorelease];
    [page setView: [[[NSView alloc] initWithFrame: NSZeroRect] autorelease]];
    return page;
}
- (void) pageController: (NSPageController *) controller didTransitionToObject: (id) object { transitions++; }
- (NSInteger) ruleEditor: (NSRuleEditor *) editor numberOfChildrenForCriterion: (id) criterion withRowType: (NSRuleEditorRowType) type {
    return criterion == nil ? 1 : 0;
}
- (id) ruleEditor: (NSRuleEditor *) editor child: (NSInteger) child forCriterion: (id) criterion withRowType: (NSRuleEditorRowType) type {
    return @"name criterion";
}
- (id) ruleEditor: (NSRuleEditor *) editor displayValueForCriterion: (id) criterion inRow: (NSInteger) row { return @"name"; }
- (NSDictionary *) ruleEditor: (NSRuleEditor *) editor predicatePartsForCriterion: (id) criterion withDisplayValue: (id) value inRow: (NSInteger) row {
    return [NSDictionary dictionaryWithObjectsAndKeys:
        [NSExpression expressionForKeyPath: @"name"], NSRuleEditorPredicateLeftExpression,
        [NSExpression expressionForConstantValue: value], NSRuleEditorPredicateRightExpression,
        [NSNumber numberWithInteger: NSEqualToPredicateOperatorType], NSRuleEditorPredicateOperatorType, nil];
}
- (NSInteger) outlineView: (NSOutlineView *) outline numberOfChildrenOfItem: (id) item { return item == nil ? 1 : 0; }
- (id) outlineView: (NSOutlineView *) outline child: (NSInteger) child ofItem: (id) item { return @"root"; }
- (BOOL) outlineView: (NSOutlineView *) outline isItemExpandable: (id) item { return NO; }
@end

static void testOtherControls(void)
{
    ControllerDelegate *delegate = [[[ControllerDelegate alloc] init] autorelease];
    NSObjectController *controller = [[[NSObjectController alloc] init] autorelease];
    [controller addObject: @"value"];
    CHECK([[controller content] isEqual: @"value"]);
    [controller removeObject: @"value"];
    CHECK([controller content] == nil);
    [controller commitEditingWithDelegate: delegate didCommitSelector: @selector(controller:didCommit:context:) contextInfo: delegate];
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]];
    CHECK(delegate->commits == 1);

    NSDictionaryController *dictionary = [[[NSDictionaryController alloc] init] autorelease];
    [dictionary setLocalizedKeyTable: @"ListTest"];
    CHECK([[dictionary localizedKeyTable] isEqual: @"ListTest"]);
    [dictionary setLocalizedKeyDictionary: [NSDictionary dictionaryWithObject: @"Localized" forKey: @"key"]];
    [dictionary setIncludedKeys: [NSArray arrayWithObject: @"key"]];
    [dictionary setContent: [NSMutableDictionary dictionaryWithObject: @"a" forKey: @"key"]];
    CHECK([dictionary localizedKeyTable] == nil && [[dictionary localizedKeyDictionary] count] == 1);
    NSDictionaryControllerKeyValuePair *pair = [[dictionary arrangedObjects] objectAtIndex: 0];
    CHECK([pair isExplicitlyIncluded] && [[pair localizedKey] isEqual: @"Localized"]);
    [pair setValue: @"b"];
    CHECK([[pair value] isEqual: @"b"]);
    [pair setKey: @"changed"];
    CHECK([[pair key] isEqual: @"changed"]);

    NSPageController *pages = [[[NSPageController alloc] init] autorelease];
    [pages setView: [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 80, 60)] autorelease]];
    [pages setDelegate: delegate];
    [pages setTransitionStyle: NSPageControllerTransitionStyleHorizontalStrip];
    CHECK([pages delegate] == delegate && [pages transitionStyle] == NSPageControllerTransitionStyleHorizontalStrip);
    [pages setArrangedObjects: [NSArray arrayWithObjects: @"first", @"second", nil]];
    CHECK([[pages arrangedObjects] count] == 2);
    [pages setSelectedIndex: 1];
    CHECK([pages selectedIndex] == 1 && [pages selectedViewController] != nil);
    [pages navigateBack: nil];
    CHECK([pages selectedIndex] == 0);
    [pages navigateForward: nil];
    CHECK([pages selectedIndex] == 1);
    [pages navigateForwardToObject: @"third"];
    CHECK([pages selectedIndex] == 2);
    [pages takeSelectedIndexFrom: [NSNumber numberWithInteger: 0]];
    CHECK([pages selectedIndex] == 0);
    [pages completeTransition];

    NSRuleEditor *rule = [[[NSRuleEditor alloc] initWithFrame: NSMakeRect(0, 0, 300, 32)] autorelease];
    [rule setNestingMode: NSRuleEditorNestingModeSingle];
    [rule setDelegate: delegate];
    [rule setRowClass: [NSMutableDictionary class]];
    [rule setRowTypeKeyPath: @"kind"];
    [rule setCriteriaKeyPath: @"conditions"];
    [rule setDisplayValuesKeyPath: @"labels"];
    [rule setSubrowsKeyPath: @"children"];
    [rule setFormattingDictionary: [NSDictionary dictionaryWithObject: @"Name" forKey: @"name"]];
    CHECK([rule rowClass] == [NSMutableDictionary class]);
    CHECK([[rule rowTypeKeyPath] isEqual: @"kind"] && [[rule criteriaKeyPath] isEqual: @"conditions"]);
    CHECK([[rule displayValuesKeyPath] isEqual: @"labels"] && [[rule subrowsKeyPath] isEqual: @"children"]);
    CHECK([[rule formattingDictionary] count] == 1 && [rule formattingStringsFilename] == nil);
    [rule addRow: nil];
    NSArray *criteria = [rule criteriaForRow: 0];
    CHECK([criteria count] == 1 && [[rule displayValuesForRow: 0] count] == 1);
    [rule setCriteria: criteria andDisplayValues: [NSArray arrayWithObject: @""] forRowAtIndex: 0];
    CHECK([rule predicateForRow: 0] != nil);

    NSAttributeDescription *name = [[[NSAttributeDescription alloc] init] autorelease];
    [name setName: @"name"];
    [name setAttributeType: NSStringAttributeType];
    NSEntityDescription *entity = [[[NSEntityDescription alloc] init] autorelease];
    [entity setProperties: [NSArray arrayWithObject: name]];
    CHECK([[NSPredicateEditorRowTemplate templatesWithAttributeKeyPaths: [NSArray arrayWithObject: @"name"]
                                                      inEntityDescription: entity] count] >= 1);

    NSForm *form = [[[NSForm alloc] initWithFrame: NSMakeRect(0, 0, 180, 90)] autorelease];
    [form setPreferredTextFieldWidth: 42.5];
    NSFormCell *entry = [form addEntry: @""];
    [form setPreferredTextFieldWidth: 42.5];
    CHECK([entry preferredTextFieldWidth] == 42.5);
    [entry setPreferredTextFieldWidth: 53.5];
    NSFormCell *copy = [[entry copy] autorelease];
    CHECK([entry preferredTextFieldWidth] == 53.5 && [copy preferredTextFieldWidth] == 53.5);
    [form setAutorecalculatesCellSize: YES];
    [form setValidateSize: YES];
    CHECK([form autorecalculatesCellSize]);
    CHECK([form mouseDownFlags] == 0);
    [form sendAction: @selector(handleCell:) to: delegate forAllCells: YES];
    CHECK(delegate->actions == 1);

    NSOutlineView *outline = [[[NSOutlineView alloc] initWithFrame: NSZeroRect] autorelease];
    [outline setDataSource: delegate];
    [outline reloadData];
    CHECK([outline childIndexForItem: @"root"] == 0 && [outline childIndexForItem: @"unknown"] == -1);
}

int main(void)
{
    setvbuf(stdout, NULL, _IONBF, 0);
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    [NSApplication sharedApplication];
    testTree();
    testBrowser();
    testOtherControls();
    [pool drain];
    if (failures == 0)
        printf("OK\n");
    return failures != 0;
}
