#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures = 0;

static void expect(BOOL cond, const char *what)
{
    if (!cond) {
        fprintf(stderr, "FAIL: %s\n", what);
        failures++;
    }
}

@interface NamedItem : NSObject { NSString *_name; }
- (NSString *) name;
- (void) setName: (NSString *) name;
@end
@implementation NamedItem
- (void) dealloc { [_name release]; [super dealloc]; }
- (NSString *) name { return _name; }
- (void) setName: (NSString *) name { [name retain]; [_name release]; _name = name; }
@end

@interface SelectionObserver : NSObject { @public int notifications; }
@end
@implementation SelectionObserver
- (void) observeValueForKeyPath: (NSString *) kp ofObject: (id) o change: (NSDictionary *) c context: (void *) ctx { notifications++; }
@end

@interface ArrangedObserver : NSObject {
@public
    int notifications; BOOL raised;
    NSUInteger arrangedCount, selectionCount;
    NSArray *selectedObjects;
}
@end
@implementation ArrangedObserver
- (void) dealloc { [selectedObjects release]; [super dealloc]; }
- (void) observeValueForKeyPath: (NSString *) kp ofObject: (id) obj change: (NSDictionary *) ch context: (void *) ctx
{
    NSArrayController *ac = (NSArrayController *) obj;
    notifications++;
    @try {
        arrangedCount = [[ac arrangedObjects] count];
        selectionCount = [[ac selectionIndexes] count];
        [selectedObjects release];
        selectedObjects = [[ac selectedObjects] copy];
    } @catch (NSException *e) {
        raised = YES;
        fprintf(stderr, "FAIL: observer raised %s: %s\n", [[e name] UTF8String], [[e reason] UTF8String]);
    }
}
@end

static void testObjectController(void)
{
    NSObjectController *oc = [[NSObjectController alloc] init];
    expect([oc content] == nil, "NSObjectController init content is nil");
    expect([oc isEditable] == YES && [oc objectClass] == [NSMutableDictionary class], "NSObjectController init editable and objectClass");
    expect([oc automaticallyPreparesContent] == NO && [[oc selectedObjects] count] == 0, "NSObjectController init autoPrep and selectedObjects");
    [oc release];

    NSObjectController *ocHello = [[NSObjectController alloc] initWithContent: @"hello"];
    expect([[ocHello content] isEqual: @"hello"], "NSObjectController initWithContent keeps content");
    expect([ocHello isEditable] == YES && [ocHello objectClass] == [NSMutableDictionary class] && [ocHello automaticallyPreparesContent] == NO,
           "NSObjectController initWithContent flags");
    expect([[ocHello selectedObjects] count] == 1 && [[[ocHello selectedObjects] objectAtIndex: 0] isEqual: @"hello"],
           "NSObjectController initWithContent selectedObjects contains content");
    [ocHello release];

    NSObjectController *ocArch = [[NSObjectController alloc] init];
    [ocArch setObjectClass: [NSMutableArray class]];
    [ocArch setEditable: NO];
    [ocArch setAutomaticallyPreparesContent: YES];
    NSData *data = [NSKeyedArchiver archivedDataWithRootObject: ocArch];
    NSObjectController *ocDec = [NSKeyedUnarchiver unarchiveObjectWithData: data];
    expect(ocDec != nil && [ocDec isKindOfClass: [NSObjectController class]], "NSObjectController keyed unarchive returns controller");
    expect([ocDec objectClass] == [NSMutableArray class] && [ocDec isEditable] == NO && [ocDec automaticallyPreparesContent] == YES,
           "NSObjectController unarchived custom flags and objectClass");
    [ocArch release];

    NSObjectController *ocDef = [[NSObjectController alloc] init];
    NSObjectController *ocDefDec = [NSKeyedUnarchiver unarchiveObjectWithData: [NSKeyedArchiver archivedDataWithRootObject: ocDef]];
    expect(ocDefDec != nil && [ocDefDec objectClass] == [NSMutableDictionary class] &&
           [ocDefDec isEditable] == YES && [ocDefDec automaticallyPreparesContent] == NO,
           "NSObjectController default keyed unarchive preserves defaults");
    [ocDef release];
}

static void checkArrayDefaults(NSArrayController *ac, const char *label)
{
    expect([ac content] != nil && [[ac content] isKindOfClass: [NSMutableArray class]], label);
    expect([[ac content] count] == 0 && [[ac arrangedObjects] count] == 0, "NSArrayController starts empty");
    expect([ac isEditable] == YES && [ac objectClass] == [NSMutableDictionary class], "NSArrayController default editable and objectClass");
    expect([ac avoidsEmptySelection] == YES && [ac preservesSelection] == YES && [ac selectsInsertedObjects] == YES,
           "NSArrayController default selection flags");
    expect([ac selectionIndexes] != nil && [[ac selectionIndexes] count] == 0 && [ac canSelectNext] == NO,
           "NSArrayController empty selectionIndexes and canSelectNext");
}

static void testArrayController(void)
{
    NSArrayController *acInit = [[NSArrayController alloc] init];
    checkArrayDefaults(acInit, "NSArrayController init content is non-nil mutable array");
    [acInit release];

    NSArrayController *ac = [[NSArrayController alloc] initWithContent: nil];
    checkArrayDefaults(ac, "NSArrayController initWithContent:nil content is non-nil mutable array");

    [ac addObject: @"x"];
    expect([[ac content] isEqualToArray: [NSArray arrayWithObject: @"x"]] &&
           [[ac arrangedObjects] isEqualToArray: [NSArray arrayWithObject: @"x"]], "addObject inserts into content and arrangedObjects");
    expect([[ac selectionIndexes] isEqualToIndexSet: [NSIndexSet indexSetWithIndex: 0]] &&
           [[ac selectedObjects] isEqualToArray: [NSArray arrayWithObject: @"x"]], "addObject selects x");
    // The selection setters answer YES also when nothing changes or the index is out of range (macOS 10.14.4 and 26.7.3).
    expect([ac setSelectionIndex: 0] == YES, "setSelectionIndex: on the selected index answers YES");
    expect([ac setSelectionIndexes: [NSIndexSet indexSetWithIndex: 0]] == YES, "setSelectionIndexes: with the same set answers YES");
    expect([ac addSelectionIndexes: [NSIndexSet indexSetWithIndex: 0]] == YES, "addSelectionIndexes: of a selected index answers YES");
    expect([ac removeSelectionIndexes: [NSIndexSet indexSetWithIndex: 5]] == YES, "removeSelectionIndexes: of an unselected index answers YES");

    [ac setContent: nil];
    [ac addObject: @"y"];
    expect([[ac content] isEqualToArray: [NSArray arrayWithObject: @"y"]] &&
           [[ac arrangedObjects] isEqualToArray: [NSArray arrayWithObject: @"y"]], "setContent:nil then addObject allocates content");
    expect([[ac selectionIndexes] isEqualToIndexSet: [NSIndexSet indexSetWithIndex: 0]], "setContent:nil then addObject selects index 0");

    [ac removeObject: @"missing"];
    [ac removeObjects: [NSArray arrayWithObject: @"missing"]];
    expect([[ac arrangedObjects] count] == 1, "removing missing objects is a no-op");

    [ac setContent: nil];
    [ac setAutomaticallyRearrangesObjects: YES];
    ArrangedObserver *obs = [[ArrangedObserver alloc] init];
    [ac addObserver: obs forKeyPath: @"arrangedObjects" options: 0 context: NULL];
    [ac addObject: @"z"];
    // macOS 26.1.0 emits 2 arrangedObjects notifications here; Cocotron coalesces to 1.
    expect(obs->notifications >= 1 && !obs->raised, "arrangedObjects notified cleanly on addObject with auto-rearrange");
    expect(obs->arrangedCount == 1 && obs->selectionCount == 1, "KVO observer sees arranged=1 and selIdx=1");
    expect([obs->selectedObjects isEqualToArray: [NSArray arrayWithObject: @"z"]], "KVO observer sees selectedObjects z");

    [ac setPreservesSelection: NO];
    [ac setContent: [NSMutableArray arrayWithObjects: @"a", @"b", nil]];
    [ac setSelectionIndex: 1];
    obs->notifications = 0;
    obs->raised = NO;
    [ac setFilterPredicate: [NSPredicate predicateWithFormat: @"self == 'a'"]];
    // macOS 10.14.4 and 26.7.3 end up with an empty selection here; only the bounds are pinned.
    expect(!obs->raised && obs->arrangedCount == 1 && obs->selectionCount <= obs->arrangedCount, "shrunk selection stays in bounds");
    [ac removeObserver: obs forKeyPath: @"arrangedObjects"];
    [obs release];

    NamedItem *itemA = [[NamedItem alloc] init], *itemB = [[NamedItem alloc] init];
    [itemA setName: @"alpha"]; [itemB setName: @"beta"];
    NSArrayController *acSel = [[NSArrayController alloc] initWithContent: [NSMutableArray arrayWithObjects: itemA, itemB, nil]];
    expect([acSel canSelectNext] == YES && [[acSel valueForKeyPath: @"selection.name"] isEqual: @"alpha"], "initial selection is itemA");
    SelectionObserver *selObs = [[SelectionObserver alloc] init];
    [acSel addObserver: selObs forKeyPath: @"selection.name" options: 0 context: NULL];
    selObs->notifications = 0;
    [acSel removeObjectAtArrangedObjectIndex: 0];
    expect([acSel canSelectNext] == NO && [[acSel valueForKeyPath: @"selection.name"] isEqual: @"beta"] && selObs->notifications >= 1,
           "removing row 0 updates selection.name and canSelectNext");
    selObs->notifications = 0;
    [itemA setName: @"alpha2"];
    expect(selObs->notifications == 0, "removed itemA detaches selection KVO");
    [itemB setName: @"beta2"];
    expect(selObs->notifications == 1 && [[acSel valueForKeyPath: @"selection.name"] isEqual: @"beta2"], "new selection itemB updates selection.name");
    [acSel removeObserver: selObs forKeyPath: @"selection.name"];
    [selObs release]; [acSel release]; [itemA release]; [itemB release];

    [ac setAvoidsEmptySelection: NO];
    [ac setObjectClass: [NSMutableArray class]];
    NSArrayController *acDec = [NSKeyedUnarchiver unarchiveObjectWithData: [NSKeyedArchiver archivedDataWithRootObject: ac]];
    expect(acDec != nil && [acDec isKindOfClass: [NSArrayController class]], "NSArrayController keyed unarchive succeeds");
    expect([acDec avoidsEmptySelection] == NO && [acDec preservesSelection] == NO && [acDec selectsInsertedObjects] == YES &&
           [acDec clearsFilterPredicateOnInsertion] == YES && [acDec isEditable] == YES && [acDec objectClass] == [NSMutableArray class],
           "NSArrayController keyed unarchive preserves flags and objectClass");
    [ac release];
}

int main(void)
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    testObjectController();
    testArrayController();
    [pool release];

    if (failures) {
        fprintf(stderr, "%d failure(s)\n", failures);
        return 1;
    }
    printf("PASS\n");
    return 0;
}
