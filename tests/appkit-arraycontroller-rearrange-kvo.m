// Copyright (C) 2026 Darling developers
//
// NSArrayController KVO notification ordering and consistent old/new/live state when
// rearrangement shifts or resets selection.
// Provenance: macOS 26.1.0 (arm64) black-box probes P33 (cases 1-2) and P49 (cases 1-5)
// for key order, live state consistency, and selection preservation/reset.
// Note: Foundation KVO here populates NSKeyValueChangeOldKey/NewKey with typed values
// whereas macOS NSArrayController delivers NSNull; checks accept either expected values
// or NSNull and reject stale/transient selection values.
// Built without ARC:
//   clang -fno-objc-arc -framework AppKit appkit-arraycontroller-rearrange-kvo.m
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c, name) do { \
        BOOL ok = (c); \
        printf("%s %s\n", ok ? "PASS" : "FAIL", name); \
        failures += !ok; \
    } while (0)

@interface KVORecorder : NSObject {
@public
    NSMutableArray *keys;
    NSMutableArray *liveSelections;
    NSMutableArray *liveIndexSets;
    NSMutableArray *liveArranged;
    NSMutableArray *oldValues;
    NSMutableArray *newValues;
}
@end

@implementation KVORecorder
- (id) init {
    if ((self = [super init])) {
        keys = [[NSMutableArray alloc] init];
        liveSelections = [[NSMutableArray alloc] init];
        liveIndexSets = [[NSMutableArray alloc] init];
        liveArranged = [[NSMutableArray alloc] init];
        oldValues = [[NSMutableArray alloc] init];
        newValues = [[NSMutableArray alloc] init];
    }
    return self;
}

- (void) dealloc {
    [keys release];
    [liveSelections release];
    [liveIndexSets release];
    [liveArranged release];
    [oldValues release];
    [newValues release];
    [super dealloc];
}

- (void) observeValueForKeyPath: (NSString *) kp
                       ofObject: (id) obj
                         change: (NSDictionary *) change
                        context: (void *) ctx {
    NSArrayController *ac = (NSArrayController *) obj;
    [keys addObject: kp];
    [liveSelections addObject: [NSArray arrayWithArray: [ac selectedObjects]]];
    [liveIndexSets addObject: [[[ac selectionIndexes] copy] autorelease]];
    [liveArranged addObject: [NSArray arrayWithArray: [ac arrangedObjects]]];
    id oldVal = [change objectForKey: NSKeyValueChangeOldKey];
    [oldValues addObject: oldVal != nil ? oldVal : [NSNull null]];
    id newVal = [change objectForKey: NSKeyValueChangeNewKey];
    [newValues addObject: newVal != nil ? newVal : [NSNull null]];
}
@end

static NSArray *watchedKeys(void) {
    return [NSArray arrayWithObjects: @"arrangedObjects", @"selectionIndexes", @"selectionIndex",
                                      @"selection", @"selectedObjects", @"content", nil];
}

static void attachObserver(NSArrayController *ac, id obs, NSArray *watch) {
    NSKeyValueObservingOptions opts = NSKeyValueObservingOptionOld | NSKeyValueObservingOptionNew;
    NSUInteger i;
    for (i = 0; i < [watch count]; i++) {
        [ac addObserver: obs forKeyPath: [watch objectAtIndex: i] options: opts context: NULL];
    }
}

static void detachObserver(NSArrayController *ac, id obs, NSArray *watch) {
    NSUInteger i;
    for (i = 0; i < [watch count]; i++) {
        [ac removeObserver: obs forKeyPath: [watch objectAtIndex: i]];
    }
}

static NSDictionary *namedDict(NSString *n) {
    return [NSDictionary dictionaryWithObject: n forKey: @"n"];
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];

    NSDictionary *h = namedDict(@"H");
    NSDictionary *a = namedDict(@"A");
    NSDictionary *b = namedDict(@"B");

    // P49 C1 / P33: preservesSelection=YES, [H, A] with A at {1} -> setContent: [H, B, A]
    {
        NSArrayController *ac = [[NSArrayController alloc]
                initWithContent: [NSMutableArray arrayWithObjects: h, a, nil]];
        [ac setSelectionIndex: 1];
        KVORecorder *rec = [[KVORecorder alloc] init];
        NSArray *watch = watchedKeys();
        attachObserver(ac, rec, watch);
        [ac setContent: [NSMutableArray arrayWithObjects: h, b, a, nil]];
        detachObserver(ac, rec, watch);

        NSArray *expectedKeys = [NSArray arrayWithObjects: @"arrangedObjects", @"selectionIndexes",
                                                           @"selectionIndex", @"selection",
                                                           @"selectedObjects", @"content", nil];
        NSArray *expectedArr = [NSArray arrayWithObjects: h, b, a, nil];
        NSArray *expectedSel = [NSArray arrayWithObject: a];
        NSIndexSet *expectedIdx = [NSIndexSet indexSetWithIndex: 2];

        CHECK([rec->keys isEqualToArray: expectedKeys], "P49 C1 exact 6-key notification order");
        BOOL allLiveConsistent = ([rec->keys count] == 6);
        NSUInteger i;
        for (i = 0; i < [rec->liveSelections count]; i++) {
            allLiveConsistent = allLiveConsistent &&
                    [[rec->liveSelections objectAtIndex: i] isEqualToArray: expectedSel] &&
                    [[rec->liveIndexSets objectAtIndex: i] isEqualToIndexSet: expectedIdx] &&
                    [[rec->liveArranged objectAtIndex: i] isEqualToArray: expectedArr];
        }
        CHECK(allLiveConsistent, "P49 C1 every callback sees final liveSel=[A], liveIdx={2}, liveArr=[H,B,A]");

        NSUInteger selObjIdx = [rec->keys indexOfObject: @"selectedObjects"];
        id oldSelObj = (selObjIdx != NSNotFound) ? [rec->oldValues objectAtIndex: selObjIdx] : nil;
        id newSelObj = (selObjIdx != NSNotFound) ? [rec->newValues objectAtIndex: selObjIdx] : nil;
        CHECK(([oldSelObj isKindOfClass: [NSNull class]] ||
               ([oldSelObj isKindOfClass: [NSArray class]] && [oldSelObj isEqualToArray: expectedSel])) &&
              ([newSelObj isKindOfClass: [NSNull class]] ||
               ([newSelObj isKindOfClass: [NSArray class]] && [newSelObj isEqualToArray: expectedSel])),
              "P49 C1 old/new selectedObjects stays [A] (or NSNull) and never reports [B]");
        [rec release];
        [ac release];
    }

    // P49 C2: preservesSelection=YES, sort flips [A, B] -> [B, A] with B selected
    {
        NSArrayController *ac = [[NSArrayController alloc]
                initWithContent: [NSMutableArray arrayWithObjects: a, b, nil]];
        NSSortDescriptor *asc = [NSSortDescriptor sortDescriptorWithKey: @"n" ascending: YES];
        NSSortDescriptor *desc = [NSSortDescriptor sortDescriptorWithKey: @"n" ascending: NO];
        [ac setSortDescriptors: [NSArray arrayWithObject: asc]];
        [ac setSelectionIndex: 1];

        KVORecorder *rec = [[KVORecorder alloc] init];
        NSArray *watch = watchedKeys();
        attachObserver(ac, rec, watch);
        [ac setSortDescriptors: [NSArray arrayWithObject: desc]];
        detachObserver(ac, rec, watch);

        NSArray *expectedKeys = [NSArray arrayWithObjects: @"arrangedObjects", @"selectionIndexes",
                                                           @"selectionIndex", @"selection",
                                                           @"selectedObjects", nil];
        NSArray *expectedArr = [NSArray arrayWithObjects: b, a, nil];
        NSArray *expectedSel = [NSArray arrayWithObject: b];
        NSIndexSet *expectedIdx = [NSIndexSet indexSetWithIndex: 0];

        CHECK([rec->keys isEqualToArray: expectedKeys], "P49 C2 exact 5-key notification order on sort");
        BOOL allLive = ([rec->keys count] == 5);
        NSUInteger i;
        for (i = 0; i < [rec->liveSelections count]; i++) {
            allLive = allLive &&
                    [[rec->liveSelections objectAtIndex: i] isEqualToArray: expectedSel] &&
                    [[rec->liveIndexSets objectAtIndex: i] isEqualToIndexSet: expectedIdx] &&
                    [[rec->liveArranged objectAtIndex: i] isEqualToArray: expectedArr];
        }
        CHECK(allLive, "P49 C2 every callback sees liveSel=[B], liveIdx={0}, liveArr=[B,A]");
        NSUInteger selObjIdx = [rec->keys indexOfObject: @"selectedObjects"];
        id oldSelObj = (selObjIdx != NSNotFound) ? [rec->oldValues objectAtIndex: selObjIdx] : nil;
        id newSelObj = (selObjIdx != NSNotFound) ? [rec->newValues objectAtIndex: selObjIdx] : nil;
        CHECK(([oldSelObj isKindOfClass: [NSNull class]] ||
               ([oldSelObj isKindOfClass: [NSArray class]] && [oldSelObj isEqualToArray: expectedSel])) &&
              ([newSelObj isKindOfClass: [NSNull class]] ||
               ([newSelObj isKindOfClass: [NSArray class]] && [newSelObj isEqualToArray: expectedSel])),
              "P49 C2 old/new selectedObjects is [B] (or NSNull), never [A]");
        [rec release];
        [ac release];
    }

    // P49 C3: preservesSelection=YES, avoidsEmptySelection=YES, [A] selected -> setContent:[B]
    {
        NSArrayController *ac = [[NSArrayController alloc]
                initWithContent: [NSMutableArray arrayWithObject: a]];
        [ac setSelectionIndex: 0];
        KVORecorder *rec = [[KVORecorder alloc] init];
        NSArray *watch = watchedKeys();
        attachObserver(ac, rec, watch);
        [ac setContent: [NSMutableArray arrayWithObject: b]];
        detachObserver(ac, rec, watch);

        CHECK([rec->keys isEqualToArray: watchedKeys()], "P49 C3 emits 6 notifications in order");
        NSArray *c3Arr = [NSArray arrayWithObject: b];
        NSIndexSet *c3Idx = [NSIndexSet indexSetWithIndex: 0];
        BOOL c3Live = ([rec->liveSelections count] == 6);
        NSUInteger i3;
        for (i3 = 0; i3 < [rec->liveSelections count]; i3++) {
            c3Live = c3Live &&
                    [[rec->liveSelections objectAtIndex: i3] isEqualToArray: c3Arr] &&
                    [[rec->liveIndexSets objectAtIndex: i3] isEqualToIndexSet: c3Idx] &&
                    [[rec->liveArranged objectAtIndex: i3] isEqualToArray: c3Arr];
        }
        CHECK(c3Live && [[ac selectedObjects] isEqualToArray: c3Arr] &&
              [[ac selectionIndexes] isEqualToIndexSet: c3Idx],
              "P49 C3 every callback sees final live state and falls back to [B]");
        [rec release];
        [ac release];
    }

    // P49 C4: preservesSelection=NO, [H, A] with {1} selected -> setContent:[H, B, A]
    {
        NSArrayController *ac = [[NSArrayController alloc]
                initWithContent: [NSMutableArray arrayWithObjects: h, a, nil]];
        [ac setPreservesSelection: NO];
        [ac setSelectionIndex: 1];
        KVORecorder *rec = [[KVORecorder alloc] init];
        NSArray *watch = watchedKeys();
        attachObserver(ac, rec, watch);
        [ac setContent: [NSMutableArray arrayWithObjects: h, b, a, nil]];
        detachObserver(ac, rec, watch);

        CHECK([rec->keys isEqualToArray: watchedKeys()], "P49 C4 emits 6 notifications in order");
        NSArray *c4Arr = [NSArray arrayWithObjects: h, b, a, nil];
        NSArray *c4Sel = [NSArray arrayWithObject: h];
        NSIndexSet *c4Idx = [NSIndexSet indexSetWithIndex: 0];
        BOOL c4Live = ([rec->liveSelections count] == 6);
        NSUInteger i4;
        for (i4 = 0; i4 < [rec->liveSelections count]; i4++) {
            c4Live = c4Live &&
                    [[rec->liveSelections objectAtIndex: i4] isEqualToArray: c4Sel] &&
                    [[rec->liveIndexSets objectAtIndex: i4] isEqualToIndexSet: c4Idx] &&
                    [[rec->liveArranged objectAtIndex: i4] isEqualToArray: c4Arr];
        }
        CHECK(c4Live && [[ac selectedObjects] isEqualToArray: c4Sel] &&
              [[ac selectionIndexes] isEqualToIndexSet: c4Idx],
              "P49 C4 every callback sees final live state and resets selection to [H]");
        [rec release];
        [ac release];
    }

    // P49 C5: keyPathsForValuesAffectingValueForKey: is empty for the 6 keys
    {
        NSArray *watch = watchedKeys();
        BOOL allEmpty = YES;
        NSUInteger i;
        for (i = 0; i < [watch count]; i++) {
            NSSet *deps = [NSArrayController keyPathsForValuesAffectingValueForKey: [watch objectAtIndex: i]];
            if ([deps count] != 0)
                allEmpty = NO;
        }
        CHECK(allEmpty, "P49 C5 keyPathsForValuesAffectingValueForKey empty for all 6 keys");
    }

    // Direct selection setters emit selectionIndexes/selectionIndex/selection/selectedObjects once on change, 0 on no-op
    {
        NSArrayController *ac = [[NSArrayController alloc]
                initWithContent: [NSMutableArray arrayWithObjects: h, a, b, nil]];
        [ac setSelectionIndex: 0];
        NSArray *selWatch = [NSArray arrayWithObjects: @"selectionIndexes", @"selectionIndex",
                                                       @"selection", @"selectedObjects",
                                                       @"canSelectNext", @"canRemove", nil];
        KVORecorder *rec = [[KVORecorder alloc] init];
        attachObserver(ac, rec, selWatch);
        [ac setSelectionIndex: 2];
        NSUInteger changeCount = [rec->keys count];
        [ac setSelectionIndex: 2];
        NSUInteger afterNoopCount = [rec->keys count];
        detachObserver(ac, rec, selWatch);

        NSArray *expectedSetKeys = [NSArray arrayWithObjects: @"selectionIndexes", @"selectionIndex",
                                                              @"canSelectNext", @"canRemove",
                                                              @"selection", @"selectedObjects", nil];
        CHECK(changeCount == 6 && afterNoopCount == 6 &&
              [[NSSet setWithArray: rec->keys] isEqualToSet: [NSSet setWithArray: expectedSetKeys]],
              "Direct setSelectionIndex fires each affected key once on change and 0 on no-op");

        // addSelectionIndexes: / removeSelectionIndexes: on actual change vs no-op & empty set
        [rec->keys removeAllObjects];
        NSArray *directKeys = [NSArray arrayWithObjects: @"selectionIndexes", @"selectionIndex",
                                                         @"selection", @"selectedObjects", nil];
        attachObserver(ac, rec, directKeys);
        [ac addSelectionIndexes: [NSIndexSet indexSetWithIndex: 1]];
        BOOL addKeysOk = [rec->keys isEqualToArray: directKeys];
        [ac addSelectionIndexes: [NSIndexSet indexSetWithIndex: 1]];
        NSUInteger addNoop = [rec->keys count];
        [ac removeSelectionIndexes: [NSIndexSet indexSet]];
        NSUInteger emptyRemNoop = [rec->keys count];
        [ac removeSelectionIndexes: [NSIndexSet indexSetWithIndex: 1]];
        NSUInteger remChanged = [rec->keys count];
        [ac removeSelectionIndexes: [NSIndexSet indexSetWithIndex: 1]];
        NSUInteger remNoop = [rec->keys count];
        detachObserver(ac, rec, directKeys);

        CHECK(addKeysOk && addNoop == 4 && emptyRemNoop == 4 && remChanged == 8 && remNoop == 8,
              "addSelectionIndexes/removeSelectionIndexes emit exact 4 keys on change and 0 on no-op/empty");
        [rec release];
        [ac release];
    }

    // Removing the last selected row does not raise NSRangeException during selectedObjects willChange
    {
        NSArrayController *ac = [[NSArrayController alloc]
                initWithContent: [NSMutableArray arrayWithObjects: h, a, b, nil]];
        [ac setSelectionIndex: 2];
        KVORecorder *rec = [[KVORecorder alloc] init];
        NSArray *watch = watchedKeys();
        attachObserver(ac, rec, watch);
        [ac removeObjectAtArrangedObjectIndex: 2];
        detachObserver(ac, rec, watch);
        CHECK([[ac arrangedObjects] count] == 2 &&
              [[ac selectionIndexes] isEqualToIndexSet: [NSIndexSet indexSetWithIndex: 0]] &&
              [rec->keys containsObject: @"selectedObjects"],
              "Removing last selected row safely notifies selectedObjects and falls back without NSRangeException");
        [rec release];
        [ac release];
    }

    // setContent:nil does not crash and leaves selection empty
    {
        NSArrayController *ac = [[NSArrayController alloc]
                initWithContent: [NSMutableArray arrayWithObject: a]];
        [ac setSelectionIndex: 0];
        KVORecorder *rec = [[KVORecorder alloc] init];
        NSArray *watch = watchedKeys();
        attachObserver(ac, rec, watch);
        [ac setContent: nil];
        detachObserver(ac, rec, watch);
        CHECK([[ac arrangedObjects] count] == 0 && [[ac selectionIndexes] count] == 0 &&
              [rec->keys isEqualToArray: watch],
              "setContent:nil produces empty arrangedObjects and empty selection cleanly");
        [rec release];
        [ac release];
    }

    [pool release];
    printf("appkit-arraycontroller-rearrange-kvo: %s (%d failures)\n",
           failures ? "FAIL" : "PASS", failures);
    return failures ? 1 : 0;
}
