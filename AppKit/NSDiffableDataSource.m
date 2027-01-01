/*
 * This file is part of Darling.
 *
 * Copyright (C) 2027 Lubos Dolezel
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

#import <AppKit/NSCollectionView.h>
#import <AppKit/NSCollectionViewLayout.h>
#import <AppKit/NSDiffableDataSourceSnapshot.h>
#import <AppKit/NSTableView.h>
#import <Foundation/NSMapTable.h>
#import <Foundation/NSThread.h>
#import <objc/runtime.h>
#import "NSDiffableDataSourcePlan.h"

@interface NSDiffableDataSourceSnapshot (DiffablePrivate)
- (NSArray *) _itemsInSectionAtIndex: (NSUInteger) index;
- (void) _clearReloadMarks;
@end

@interface NSCollectionViewUpdateItem (AppKitPrivate)
- (instancetype) _initWithAction: (NSCollectionUpdateAction) action before: (NSIndexPath *) before after: (NSIndexPath *) after;
@end

@interface NSCollectionView (DiffablePrivate)
- (void) _applySnapshotUpdateItems: (NSArray *) updates mapping: (NSDictionary *) mapping
                       sectionMap: (NSDictionary *) sections reloadPaths: (NSSet *) paths
                   reloadSections: (NSIndexSet *) reloadedSections;
@end

@interface NSTableView (DiffablePrivate)
- (void) _installDiffableDataSource: (id) source;
- (void) _uninstallDiffableDataSource: (id) source;
- (void) _applyDiffableRowMapping: (NSDictionary *) mapping reloadedRows: (NSIndexSet *) reloaded;
@end

static NSData *diffableEdits(NSData *positions) {
    NSUInteger count = [positions length] / sizeof(size_t);
    NSMutableData *edits = [NSMutableData dataWithLength: count * sizeof(enum NSDiffableEdit)];
    NSMutableData *tails = [NSMutableData dataWithLength: [positions length]];
    NSMutableData *predecessors = [NSMutableData dataWithLength: [positions length]];
    NSDiffableBuildPlan([positions bytes], count, [edits mutableBytes], [tails mutableBytes], [predecessors mutableBytes]);
    return edits;
}

static NSMutableData *positionStorage(NSUInteger count) {
    if (count > NSUIntegerMax / sizeof(size_t))
        [NSException raise: NSRangeException format: @"Too many identifiers in a snapshot"];
    return [NSMutableData dataWithLength: count * sizeof(size_t)];
}

static void recordUpdate(NSMutableArray *updates, NSCollectionUpdateAction action, NSIndexPath *before, NSIndexPath *after) {
    NSCollectionViewUpdateItem *update = [[NSCollectionViewUpdateItem alloc] _initWithAction: action before: before after: after];
    [updates addObject: update];
    [update release];
}

// A snapshot on its way into a data source. The view is changed on the main thread, whichever thread applies the snapshot, and one
// snapshot after another: one that the program applies while the view changes waits for the one before.
@interface NSDiffableApplication : NSObject {
    @public
    NSDiffableDataSourceSnapshot *snapshot;
#if __BLOCKS__
    void (^completion)(void);
#endif
}
@end

@implementation NSDiffableApplication

- (void) dealloc {
    [snapshot release];
#if __BLOCKS__
    [completion release];
#endif
    [super dealloc];
}

@end

@interface NSObject (DiffableApplication)
- (void) _applySnapshot: (NSDiffableDataSourceSnapshot *) snapshot;
- (void) _applyOnMainThread: (NSDiffableApplication *) application;
@end

static NSDiffableApplication *diffableApplication(NSDiffableDataSourceSnapshot *snapshot) {
    NSDiffableApplication *application = [[NSDiffableApplication new] autorelease];
    application->snapshot = [snapshot copy];
    return application;
}

static void applyDiffable(id source, NSDiffableApplication *application) {
    if ([NSThread isMainThread])
        [source _applyOnMainThread: application];
    else
        [source performSelectorOnMainThread: @selector(_applyOnMainThread:) withObject: application waitUntilDone: YES];
}

// waiting is nil while nothing is applied.
static void runDiffableApplications(id source, NSMutableArray **waiting, NSDiffableApplication *application) {
    if (*waiting != nil) {
        [*waiting addObject: application];
        return;
    }
    [[source retain] autorelease]; // a completion block may hold the last reference
    *waiting = [[NSMutableArray alloc] initWithObjects: application, nil];
    @try {
        while ([*waiting count] != 0) {
            NSDiffableApplication *next = [[[*waiting objectAtIndex: 0] retain] autorelease];
            [*waiting removeObjectAtIndex: 0];
            [source _applySnapshot: next->snapshot];
#if __BLOCKS__
            if (next->completion != nil)
                next->completion();
#endif
        }
    } @finally {
        NSMutableArray *finished = *waiting;
        *waiting = nil;
        [finished release];
    }
}

@interface NSCollectionViewDiffableState : NSObject {
    @public
    id view; // weak
    NSMutableArray *waiting;
    NSDiffableDataSourceSnapshot *snapshot;
    NSMapTable *pathForIdentifier;
    NSArray *sections;
#if __BLOCKS__
    NSCollectionViewDiffableDataSourceItemProvider itemProvider;
    NSCollectionViewDiffableDataSourceSupplementaryViewProvider supplementaryProvider;
#endif
}
@end

@implementation NSCollectionViewDiffableState

- (instancetype) init {
    if ((self = [super init])) {
        snapshot = [NSDiffableDataSourceSnapshot new];
        sections = [NSArray new];
        pathForIdentifier = [[NSMapTable strongToStrongObjectsMapTable] retain];
    }
    return self;
}

- (void) dealloc {
    objc_storeWeak(&view, nil);
    [waiting release];
    [snapshot release];
    [pathForIdentifier release];
    [sections release];
#if __BLOCKS__
    [itemProvider release];
    [supplementaryProvider release];
#endif
    [super dealloc];
}

@end

@implementation NSCollectionViewDiffableDataSource

+ (instancetype) new {
    // A data source needs its view and provider from the designated initializer.
    return nil;
}

- (instancetype) init {
    [self release];
    return nil;
}

#if __BLOCKS__
- (instancetype) initWithCollectionView: (NSCollectionView *) view
                           itemProvider: (NSCollectionViewDiffableDataSourceItemProvider) provider {
    if (view == nil || provider == nil) {
        [self release];
        return nil;
    }
    if ((self = [super init])) {
        _diffableState = [NSCollectionViewDiffableState new];
        objc_storeWeak(&_diffableState->view, view);
        _diffableState->itemProvider = [provider copy];
        [view setDataSource: self];
    }
    return self;
}

- (NSCollectionViewDiffableDataSourceSupplementaryViewProvider) supplementaryViewProvider {
    return _diffableState->supplementaryProvider;
}

- (void) setSupplementaryViewProvider: (NSCollectionViewDiffableDataSourceSupplementaryViewProvider) provider {
    NSCollectionViewDiffableDataSourceSupplementaryViewProvider copy = [provider copy];
    [_diffableState->supplementaryProvider release];
    _diffableState->supplementaryProvider = copy;
}

- (void) applySnapshot: (NSDiffableDataSourceSnapshot *) snapshot animatingDifferences: (BOOL) animate
            completion: (void (^)(void)) completion {
    if (_diffableState == nil || snapshot == nil)
        return;
    NSDiffableApplication *application = diffableApplication(snapshot);
    application->completion = [completion copy];
    applyDiffable(self, application);
}
#endif

- (void) dealloc {
    // The view's weak reference may be gone already.
    NSCollectionView *view = _diffableState != nil ? objc_loadWeak(&_diffableState->view) : nil;
    if ([view dataSource] == nil || [view dataSource] == self)
        [view setDataSource: nil];
    [_diffableState release];
    [super dealloc];
}

- (NSDiffableDataSourceSnapshot *) snapshot {
    return _diffableState != nil ? [[_diffableState->snapshot copy] autorelease] :
        [[[NSDiffableDataSourceSnapshot alloc] init] autorelease];
}

- (id) itemIdentifierForIndexPath: (NSIndexPath *) path {
    if (_diffableState == nil || [path length] != 2 || (NSUInteger) [path section] >= [_diffableState->sections count])
        return nil;
    NSArray *items = [_diffableState->snapshot _itemsInSectionAtIndex: [path section]];
    return (NSUInteger) [path item] < [items count] ? [items objectAtIndex: [path item]] : nil;
}

- (NSIndexPath *) indexPathForItemIdentifier: (id) identifier {
    return _diffableState != nil && identifier != nil ? [_diffableState->pathForIdentifier objectForKey: identifier] : nil;
}

- (NSInteger) numberOfSectionsInCollectionView: (NSCollectionView *) view {
    return _diffableState != nil ? [_diffableState->sections count] : 0;
}

- (NSInteger) collectionView: (NSCollectionView *) view numberOfItemsInSection: (NSInteger) section {
    if (_diffableState == nil || section < 0 || (NSUInteger) section >= [_diffableState->sections count])
        return 0;
    return [[_diffableState->snapshot _itemsInSectionAtIndex: section] count];
}

- (NSCollectionViewItem *) collectionView: (NSCollectionView *) view itemForRepresentedObjectAtIndexPath: (NSIndexPath *) path {
#if __BLOCKS__
    id identifier = [self itemIdentifierForIndexPath: path];
    if (identifier != nil && _diffableState->itemProvider != nil)
        return _diffableState->itemProvider(view, path, identifier);
#endif
    return nil;
}

- (NSView *) collectionView: (NSCollectionView *) view viewForSupplementaryElementOfKind: (NSCollectionViewSupplementaryElementKind) kind
                 atIndexPath: (NSIndexPath *) path {
#if __BLOCKS__
    if (_diffableState != nil && _diffableState->supplementaryProvider != nil)
        return _diffableState->supplementaryProvider(view, kind, path);
#endif
    return nil;
}

- (void) applySnapshot: (NSDiffableDataSourceSnapshot *) snapshot animatingDifferences: (BOOL) animate {
    // There is no animation: the view has the new items when this returns.
    if (_diffableState != nil && snapshot != nil)
        applyDiffable(self, diffableApplication(snapshot));
}

- (void) _applyOnMainThread: (NSDiffableApplication *) application {
    runDiffableApplications(self, &_diffableState->waiting, application);
}

- (void) _applySnapshot: (NSDiffableDataSourceSnapshot *) snapshot {
    NSCollectionViewDiffableState *state = _diffableState;
    NSDiffableDataSourceSnapshot *newSnapshot = [[snapshot retain] autorelease]; // a copy already
    NSArray *newSections = [newSnapshot sectionIdentifiers];
    NSMapTable *oldSectionPositions = [NSMapTable strongToStrongObjectsMapTable];
    for (NSUInteger i = 0; i < [state->sections count]; i++)
        [oldSectionPositions setObject: [NSNumber numberWithUnsignedInteger: i] forKey: [state->sections objectAtIndex: i]];
    NSMutableData *positionsStorage = positionStorage([newSections count]);
    size_t *positions = [positionsStorage mutableBytes];
    NSMutableDictionary *oldToNewSections = [NSMutableDictionary dictionary];
    NSMutableIndexSet *reloadedSections = [NSMutableIndexSet indexSet];
    NSSet *reloadSectionIDs = [NSSet setWithArray: [newSnapshot reloadedSectionIdentifiers]];
    NSSet *reloadItemIDs = [NSSet setWithArray: [newSnapshot reloadedItemIdentifiers]];
    for (NSUInteger s = 0; s < [newSections count]; s++) {
        id identifier = [newSections objectAtIndex: s];
        NSNumber *old = [oldSectionPositions objectForKey: identifier];
        positions[s] = old != nil ? [old unsignedIntegerValue] : (size_t)-1;
        if (old != nil)
            [oldToNewSections setObject: [NSNumber numberWithUnsignedInteger: s] forKey: old];
        if ([reloadSectionIDs containsObject: identifier])
            [reloadedSections addIndex: s];
    }
    NSData *sectionEdits = diffableEdits(positionsStorage);
    const enum NSDiffableEdit *sectionChanges = [sectionEdits bytes];
    NSMutableArray *updates = [NSMutableArray array];
    for (NSUInteger s = 0; s < [state->sections count]; s++) {
        if ([oldToNewSections objectForKey: [NSNumber numberWithUnsignedInteger: s]] == nil)
            recordUpdate(updates, NSCollectionUpdateActionDelete, [NSIndexPath indexPathWithIndex: s], nil);
    }
    NSMapTable *newPaths = [NSMapTable strongToStrongObjectsMapTable];
    NSMutableDictionary *oldToNewItems = [NSMutableDictionary dictionary];
    NSMutableSet *reloadedItems = [NSMutableSet set];
    for (NSUInteger s = 0; s < [newSections count]; s++) {
        NSIndexPath *sectionPath = [NSIndexPath indexPathWithIndex: s];
        if (sectionChanges[s] == NSDiffableInsert)
            recordUpdate(updates, NSCollectionUpdateActionInsert, nil, sectionPath);
        else if (sectionChanges[s] == NSDiffableMove)
            recordUpdate(updates, NSCollectionUpdateActionMove, [NSIndexPath indexPathWithIndex: positions[s]], sectionPath);

        NSArray *items = [newSnapshot _itemsInSectionAtIndex: s];
        NSMutableData *itemPositionsStorage = positionStorage([items count]);
        size_t *itemPositions = [itemPositionsStorage mutableBytes];
        for (NSUInteger i = 0; i < [items count]; i++) {
            id identifier = [items objectAtIndex: i];
            NSIndexPath *newPath = [NSIndexPath indexPathForItem: i inSection: s];
            NSIndexPath *oldPath = [state->pathForIdentifier objectForKey: identifier];
            [newPaths setObject: newPath forKey: identifier];
            if (oldPath != nil)
                [oldToNewItems setObject: newPath forKey: oldPath];
            itemPositions[i] = oldPath != nil && (NSUInteger) [oldPath section] == positions[s] ? [oldPath item] : (size_t)-1;
            if ([reloadItemIDs containsObject: identifier])
                [reloadedItems addObject: newPath];
        }
        if (sectionChanges[s] == NSDiffableInsert)
            continue;
        NSData *itemEdits = diffableEdits(itemPositionsStorage);
        const enum NSDiffableEdit *itemChanges = [itemEdits bytes];
        for (NSUInteger i = 0; i < [items count]; i++) {
            if (itemChanges[i] == NSDiffableKeep)
                continue;
            id identifier = [items objectAtIndex: i];
            NSIndexPath *oldPath = [state->pathForIdentifier objectForKey: identifier];
            NSIndexPath *newPath = [newPaths objectForKey: identifier];
            BOOL oldSectionSurvives = oldPath != nil &&
                [oldToNewSections objectForKey: [NSNumber numberWithInteger: [oldPath section]]] != nil;
            if (oldSectionSurvives)
                recordUpdate(updates, NSCollectionUpdateActionMove, oldPath, newPath);
            else
                recordUpdate(updates, NSCollectionUpdateActionInsert, nil, newPath);
        }
    }

    for (NSUInteger s = 0; s < [state->sections count]; s++) {
        if ([oldToNewSections objectForKey: [NSNumber numberWithUnsignedInteger: s]] == nil)
            continue;
        NSArray *items = [state->snapshot _itemsInSectionAtIndex: s];
        for (NSUInteger i = 0; i < [items count]; i++) {
            NSIndexPath *newPath = [newPaths objectForKey: [items objectAtIndex: i]];
            if (newPath == nil || sectionChanges[[newPath section]] == NSDiffableInsert)
                recordUpdate(updates, NSCollectionUpdateActionDelete, [NSIndexPath indexPathForItem: i inSection: s], nil);
        }
    }

    [newSnapshot _clearReloadMarks];
    [state->snapshot release];
    state->snapshot = [newSnapshot retain];
    [state->sections release];
    state->sections = [newSections retain];
    [state->pathForIdentifier release];
    state->pathForIdentifier = [newPaths retain];
    NSCollectionView *view = objc_loadWeak(&state->view);
    if ([view dataSource] == self)
        [view _applySnapshotUpdateItems: updates mapping: oldToNewItems sectionMap: oldToNewSections
                           reloadPaths: reloadedItems reloadSections: reloadedSections];
}

@end

@interface NSTableViewDiffableState : NSObject {
    @public
    id table; // weak
    id forwardedDelegate; // weak
    NSMutableArray *waiting;
    NSDiffableDataSourceSnapshot *snapshot;
    NSArray *rows;
    NSIndexSet *headers;
    NSMapTable *itemRows;
    NSMapTable *sectionRows;
    NSTableViewAnimationOptions animation;
#if __BLOCKS__
    NSTableViewDiffableDataSourceCellProvider cellProvider;
    NSTableViewDiffableDataSourceRowViewProvider rowProvider;
    NSTableViewDiffableDataSourceSectionHeaderViewProvider headerProvider;
#endif
}
@end

@implementation NSTableViewDiffableState

- (instancetype) init {
    if ((self = [super init])) {
        snapshot = [NSDiffableDataSourceSnapshot new];
        rows = [NSArray new];
        headers = [NSIndexSet new];
        itemRows = [[NSMapTable strongToStrongObjectsMapTable] retain];
        sectionRows = [[NSMapTable strongToStrongObjectsMapTable] retain];
        animation = NSTableViewAnimationEffectFade;
    }
    return self;
}

- (void) dealloc {
#if __BLOCKS__
    [cellProvider release];
    [rowProvider release];
    [headerProvider release];
#endif
    objc_storeWeak(&forwardedDelegate, nil);
    objc_storeWeak(&table, nil);
    [waiting release];
    [snapshot release];
    [rows release];
    [headers release];
    [itemRows release];
    [sectionRows release];
    [super dealloc];
}

@end

@interface NSTableViewDiffableDataSource ()
- (id) _forwardedTableDelegate;
- (void) _setForwardedTableDelegate: (id) delegate;
@end

@implementation NSTableViewDiffableDataSource

+ (instancetype) new {
    // A data source needs its view and provider from the designated initializer.
    return nil;
}

- (instancetype) init {
    [self release];
    return nil;
}

#if __BLOCKS__
- (instancetype) initWithTableView: (NSTableView *) table cellProvider: (NSTableViewDiffableDataSourceCellProvider) provider {
    if (table == nil || provider == nil) {
        [self release];
        return nil;
    }
    if ((self = [super init])) {
        _diffableState = [NSTableViewDiffableState new];
        objc_storeWeak(&_diffableState->table, table);
        _diffableState->cellProvider = [provider copy];
        [table _installDiffableDataSource: self];
    }
    return self;
}

- (NSTableViewDiffableDataSourceRowViewProvider) rowViewProvider {
    return _diffableState->rowProvider;
}

- (NSTableViewDiffableDataSourceSectionHeaderViewProvider) sectionHeaderViewProvider {
    return _diffableState->headerProvider;
}

- (void) setRowViewProvider: (NSTableViewDiffableDataSourceRowViewProvider) provider {
    NSTableViewDiffableDataSourceRowViewProvider copy = [provider copy];
    [_diffableState->rowProvider release];
    _diffableState->rowProvider = copy;
}

- (void) setSectionHeaderViewProvider: (NSTableViewDiffableDataSourceSectionHeaderViewProvider) provider {
    NSTableViewDiffableDataSourceSectionHeaderViewProvider copy = [provider copy];
    [_diffableState->headerProvider release];
    _diffableState->headerProvider = copy;
    // Observed on macOS 26.7.3: the section headers come and go with the next snapshot, also with one that changes nothing else.
}

- (void) applySnapshot: (NSDiffableDataSourceSnapshot *) snapshot animatingDifferences: (BOOL) animate
            completion: (void (^)(void)) completion {
    if (_diffableState == nil || snapshot == nil)
        return;
    NSDiffableApplication *application = diffableApplication(snapshot);
    application->completion = [completion copy];
    applyDiffable(self, application);
}
#endif

- (void) dealloc {
    if (_diffableState != nil)
        [(NSTableView *) objc_loadWeak(&_diffableState->table) _uninstallDiffableDataSource: self];
    [_diffableState release];
    [super dealloc];
}

- (void) _setForwardedTableDelegate: (id) delegate {
    objc_storeWeak(&_diffableState->forwardedDelegate, delegate);
}

- (id) _forwardedTableDelegate {
    return _diffableState != nil ? objc_loadWeak(&_diffableState->forwardedDelegate) : nil;
}

- (BOOL) respondsToSelector: (SEL) selector {
    return [super respondsToSelector: selector] || [[self _forwardedTableDelegate] respondsToSelector: selector];
}

- (id) forwardingTargetForSelector: (SEL) selector {
    id target = [self _forwardedTableDelegate];
    return [target respondsToSelector: selector] ? target : [super forwardingTargetForSelector: selector];
}

- (NSInteger) numberOfRowsInTableView: (NSTableView *) table {
    return _diffableState != nil ? [_diffableState->rows count] : 0;
}

- (BOOL) tableView: (NSTableView *) table isGroupRow: (NSInteger) row {
    return _diffableState != nil && [_diffableState->headers containsIndex: row];
}

- (NSView *) tableView: (NSTableView *) table viewForTableColumn: (NSTableColumn *) column row: (NSInteger) row {
#if __BLOCKS__
    if (row >= 0 && row < [self numberOfRowsInTableView: table]) {
        id identifier = [_diffableState->rows objectAtIndex: row];
        if ([_diffableState->headers containsIndex: row]) {
            if (_diffableState->headerProvider != nil)
                return _diffableState->headerProvider(table, row, identifier);
        } else if (_diffableState->cellProvider != nil)
            return _diffableState->cellProvider(table, column, row, identifier);
    }
#endif
    return nil;
}

- (NSTableRowView *) tableView: (NSTableView *) table rowViewForRow: (NSInteger) row {
#if __BLOCKS__
    id identifier = [self itemIdentifierForRow: row];
    if (identifier != nil && _diffableState->rowProvider != nil)
        return _diffableState->rowProvider(table, row, identifier);
#endif
    id delegate = [self _forwardedTableDelegate];
    return [delegate respondsToSelector: _cmd] ? [delegate tableView: table rowViewForRow: row] : nil;
}

- (NSTableViewAnimationOptions) defaultRowAnimation {
    return _diffableState != nil ? _diffableState->animation : NSTableViewAnimationEffectNone;
}

- (void) setDefaultRowAnimation: (NSTableViewAnimationOptions) animation {
    if (_diffableState != nil)
        _diffableState->animation = animation;
}

- (id) itemIdentifierForRow: (NSInteger) row {
    if (row < 0 || _diffableState == nil || (NSUInteger) row >= [_diffableState->rows count] || [_diffableState->headers containsIndex: row])
        return nil;
    return [_diffableState->rows objectAtIndex: row];
}

- (id) sectionIdentifierForRow: (NSInteger) row {
    if (row < 0 || _diffableState == nil || (NSUInteger) row >= [_diffableState->rows count] || ![_diffableState->headers containsIndex: row])
        return nil;
    return [_diffableState->rows objectAtIndex: row];
}

- (NSInteger) rowForItemIdentifier: (id) identifier {
    NSNumber *row = _diffableState != nil && identifier != nil ? [_diffableState->itemRows objectForKey: identifier] : nil;
    return row != nil ? [row integerValue] : NSNotFound;
}

- (NSInteger) rowForSectionIdentifier: (id) identifier {
    NSNumber *row = _diffableState != nil && identifier != nil ? [_diffableState->sectionRows objectForKey: identifier] : nil;
    return row != nil ? [row integerValue] : NSNotFound;
}

- (NSDiffableDataSourceSnapshot *) snapshot {
    return _diffableState != nil ? [[_diffableState->snapshot copy] autorelease] :
        [[[NSDiffableDataSourceSnapshot alloc] init] autorelease];
}

- (void) applySnapshot: (NSDiffableDataSourceSnapshot *) snapshot animatingDifferences: (BOOL) animate {
    if (_diffableState != nil && snapshot != nil)
        applyDiffable(self, diffableApplication(snapshot));
}

- (void) _applyOnMainThread: (NSDiffableApplication *) application {
    runDiffableApplications(self, &_diffableState->waiting, application);
}

- (void) _applySnapshot: (NSDiffableDataSourceSnapshot *) snapshot {
    NSTableViewDiffableState *state = _diffableState;
    NSDiffableDataSourceSnapshot *newSnapshot = [[snapshot retain] autorelease]; // a copy already
    NSArray *sections = [newSnapshot sectionIdentifiers];
    NSMutableArray *rows = [NSMutableArray array];
    NSMutableIndexSet *headers = [NSMutableIndexSet indexSet];
    NSMapTable *itemRows = [NSMapTable strongToStrongObjectsMapTable];
    NSMapTable *sectionRows = [NSMapTable strongToStrongObjectsMapTable];
    NSMutableDictionary *mapping = [NSMutableDictionary dictionary];
    NSMutableIndexSet *reloaded = [NSMutableIndexSet indexSet];
    NSSet *reloadSections = [NSSet setWithArray: [newSnapshot reloadedSectionIdentifiers]];
    NSSet *reloadItems = [NSSet setWithArray: [newSnapshot reloadedItemIdentifiers]];
    BOOL hasHeaders = NO;
#if __BLOCKS__
    hasHeaders = state->headerProvider != nil;
#endif
    for (NSUInteger section = 0; section < [sections count]; section++) {
        id sectionID = [sections objectAtIndex: section];
        BOOL reloadSection = [reloadSections containsObject: sectionID];
        if (hasHeaders) {
            NSUInteger row = [rows count];
            [headers addIndex: row];
            NSNumber *position = [NSNumber numberWithUnsignedInteger: row];
            [sectionRows setObject: position forKey: sectionID];
            NSNumber *previous = [state->sectionRows objectForKey: sectionID];
            if (previous != nil)
                [mapping setObject: position forKey: previous];
            [rows addObject: sectionID];
            if (reloadSection)
                [reloaded addIndex: row];
        }
        for (id item in [newSnapshot _itemsInSectionAtIndex: section]) {
            NSUInteger row = [rows count];
            NSNumber *position = [NSNumber numberWithUnsignedInteger: row];
            [itemRows setObject: position forKey: item];
            NSNumber *previous = [state->itemRows objectForKey: item];
            if (previous != nil)
                [mapping setObject: position forKey: previous];
            [rows addObject: item];
            if (reloadSection || [reloadItems containsObject: item])
                [reloaded addIndex: row];
        }
    }

    NSMutableData *positionsStorage = positionStorage([rows count]);
    size_t *positions = [positionsStorage mutableBytes];
    for (NSUInteger row = 0; row < [rows count]; row++)
        positions[row] = (size_t)-1;
    for (NSNumber *before in mapping)
        positions[[[mapping objectForKey: before] unsignedIntegerValue]] = [before unsignedIntegerValue];
    NSData *edits = diffableEdits(positionsStorage);
    const enum NSDiffableEdit *changes = [edits bytes];
    BOOL changed = [mapping count] != [state->rows count] || [reloaded count] != 0;
    for (NSUInteger i = 0; i < [rows count] && !changed; i++)
        changed = changes[i] != NSDiffableKeep;

    [newSnapshot _clearReloadMarks];
    [state->snapshot release];
    state->snapshot = [newSnapshot retain];
    [state->rows release];
    state->rows = [rows copy];
    [state->headers release];
    state->headers = [headers copy];
    [state->itemRows release];
    state->itemRows = [itemRows retain];
    [state->sectionRows release];
    state->sectionRows = [sectionRows retain];

    // The table's row cache remaps surviving views in one pass. Its public row
    // update methods have no animator and recalculate heights on every call.
    NSTableView *table = objc_loadWeak(&state->table);
    if (changed && [table dataSource] == self)
        [table _applyDiffableRowMapping: mapping reloadedRows: reloaded];
}

@end
