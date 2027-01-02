#import "CATransactionGroup.h"
#import "CAAnimationInternal.h"
#import "CARemoteContextProtocol.h"
#import <Foundation/NSArray.h>
#import <Foundation/NSNumber.h>
#import <Foundation/NSString.h>
#import <Foundation/NSThread.h>
#import <QuartzCore/CALayerContext.h>
#import <QuartzCore/CATransaction.h>
#import <QuartzCore/CATransactionPrivate.h>
#if __BLOCKS__
#import <Block.h>

// The completion blocks and commit handlers the transactions keep.
typedef void (^CATransactionBlock)(void);
#else
// Without Blocks no completion block or commit handler can be set, and the lists of them stay empty.
typedef id CATransactionBlock;
#endif /* __BLOCKS__ */

static void runTransactionBlock(CATransactionBlock block) {
#if __BLOCKS__
    block();
#endif /* __BLOCKS__ */
}

NSString *const kCATransactionAnimationDuration =
        @"kCATransactionAnimationDuration";
NSString *const kCATransactionDisableActions = @"kCATransactionDisableActions";
NSString *const kCATransactionAnimationTimingFunction =
        @"kCATransactionAnimationTimingFunction";
NSString *const kCATransactionCompletionBlock =
        @"kCATransactionCompletionBlock";

// A completion block that completion items hold back: it runs once the transaction that set it has been committed and
// every item that was made while it was set has been invalidated or released.
@interface CATransactionCompletionHold : NSObject {
    CATransactionBlock _block;
    NSUInteger _outstanding;
    BOOL _committed;
    BOOL _performed;
}
- initWithBlock: (CATransactionBlock) block;
- (CATransactionBlock) block;
- (void) addItem;
- (void) removeItem;
- (BOOL) commit;
@end

static void performCompletionBlocks(NSArray *batch);

@implementation CATransactionCompletionHold

- initWithBlock: (CATransactionBlock) block {
    _block = [block copy];
    return self;
}

- (void) dealloc {
    [_block release];
    [super dealloc];
}

- (CATransactionBlock) block {
    return _block;
}

- (void) addItem {
    @synchronized(self) {
        _outstanding++;
    }
}

- (void) removeItem {
    BOOL perform = NO;

    @synchronized(self) {
        if (_outstanding > 0)
            _outstanding--;
        if (_outstanding == 0 && _committed && !_performed)
            perform = _performed = YES;
    }
    if (perform)
        performCompletionBlocks([NSArray arrayWithObject: _block]);
}

// The transaction has been committed: YES when the block has to wait for items.
- (BOOL) commit {
    @synchronized(self) {
        _committed = YES;
        if (_outstanding == 0)
            _performed = YES;
        return _outstanding > 0;
    }
}

@end

@interface CATransaction (CompletionItems)
// The holds an item made now belongs to: nil outside an explicit transaction.
+ (NSArray *) _holdsForNewCompletionItem;
@end

// QUIRK: a completion item holds back the completion blocks that are set in the open transactions when it is made. The
// class has no public header and the behaviour is not documented. +completionItem answers nil outside an explicit
// transaction (also while only an implicit one is open) and -init answers nil; inside one it answers a new item each
// time. The blocks that were set then (also those of the transactions the current one is nested in) run, as for any
// commit on the main run loop after +commit has returned, only once every item made while they were set has been sent
// -invalidate or has been released; an item invalidated before the commit holds nothing, and a block set after the item
// is not held. -invalidate may be sent any number of times. Evidence: macOS 26.7.3 black-box, tier 2.
// Test: tests/quartzcore-private-layer-superlayer-completion-item.m
__attribute__((visibility("default")))
@interface CATransactionCompletionItem : NSObject {
    NSArray *_holds;
}
+ (CATransactionCompletionItem *) completionItem;
- (void) invalidate;
@end

static NSString *const completionHoldsKey = @"CATransactionCompletionHolds";

// The holds of the current thread's outermost transaction, one per held block.
static NSMutableArray *completionHolds(void) {
    NSMutableDictionary *shared = [[NSThread currentThread] threadDictionary];
    NSMutableArray *holds = [shared objectForKey: completionHoldsKey];

    if (holds == nil) {
        holds = [NSMutableArray array];
        [shared setObject: holds forKey: completionHoldsKey];
    }
    return holds;
}

static CATransactionCompletionHold *holdForBlock(NSArray *holds, CATransactionBlock block) {
    for (CATransactionCompletionHold *hold in holds) {
        if ([hold block] == block)
            return hold;
    }
    return nil;
}

@implementation CATransactionCompletionItem

+ (CATransactionCompletionItem *) completionItem {
    NSArray *holds = [CATransaction _holdsForNewCompletionItem];

    if (holds == nil)
        return nil;

    CATransactionCompletionItem *item = [[self alloc] _initWithHolds: holds];

    return [item autorelease];
}

- _initWithHolds: (NSArray *) holds {
    _holds = [holds copy];
    return self;
}

// An item only exists inside a transaction (observed: -init gives nil).
- init {
    [self release];
    return nil;
}

- (void) invalidate {
    NSArray *holds = nil;

    @synchronized(self) {
        holds = _holds;
        _holds = nil;
    }
    [holds makeObjectsPerformSelector: @selector(removeItem)];
    [holds release];
}

- (void) dealloc {
    [self invalidate];
    [super dealloc];
}

@end

@implementation CATransaction

static NSMutableArray *transactionStack() {
    NSMutableDictionary *threadDictionary =
            [[NSThread currentThread] threadDictionary];
    id stack = [threadDictionary objectForKey: @"CATransactionStack"];

    if (stack == nil) {
        stack = [NSMutableArray array];
        [threadDictionary setObject: stack forKey: @"CATransactionStack"];
    }

    return stack;
}

static CATransactionGroup *currentTransactionGroup() {
    id stack = transactionStack();

    CATransactionGroup *result = [stack lastObject];

    return result;
}

static id implicitTransactionDidBeginHandler;

static CATransactionGroup *createImplicitTransactionGroupIfNeeded() {
    CATransactionGroup *check = currentTransactionGroup();

    if (check == nil) {
        check = [[CATransactionGroup alloc] initImplicit: YES];

        [transactionStack() addObject: check];
        [check release]; // The stack owns the active transaction.
        [[NSRunLoop currentRunLoop]
                performSelector: @selector(_commitImplicitTransaction)
                         target: [CATransaction class]
                       argument: nil
                          order: 0
                          modes: [NSArray arrayWithObject:
                                                  NSDefaultRunLoopMode]];

        id handler = nil;
        @synchronized([CATransaction class]) {
            handler = [implicitTransactionDidBeginHandler retain];
        }
        if (handler != nil) {
            runTransactionBlock(handler);
            [handler release];
        }
    }

    return check;
}

#define COMMIT_PHASE_COUNT (kCATransactionPhasePostCommit + 1)

// The current thread's commit handlers, one array per phase. They belong to
// the thread's outermost transaction, whichever group they were added in.
static NSMutableArray *commitHandlers(CATransactionPhase phase) {
    NSMutableDictionary *shared = [[NSThread currentThread] threadDictionary];
    NSMutableArray *phases =
            [shared objectForKey: @"CATransactionCommitHandlers"];

    if (phases == nil) {
        phases = [NSMutableArray arrayWithCapacity: COMMIT_PHASE_COUNT];
        for (int i = 0; i < COMMIT_PHASE_COUNT; i++)
            [phases addObject: [NSMutableArray array]];
        [shared setObject: phases forKey: @"CATransactionCommitHandlers"];
    }

    return [phases objectAtIndex: phase];
}

// Runs the handlers of one phase. They are taken out first, so a handler
// that adds another one for the same phase defers it to the next commit.
static void runCommitHandlers(CATransactionPhase phase) {
    NSMutableArray *handlers = commitHandlers(phase);

    if ([handlers count] == 0)
        return;

    NSArray *batch = [handlers copy];
    [handlers removeAllObjects];

    for (CATransactionBlock handler in batch)
        runTransactionBlock(handler);

    [batch release];
}

// The completion blocks of the transactions committed so far in the current
// outermost transaction, in commit order.
static NSMutableArray *pendingCompletionBlocks(void) {
    NSMutableDictionary *shared = [[NSThread currentThread] threadDictionary];
    NSMutableArray *blocks =
            [shared objectForKey: @"CATransactionCompletionBlocks"];

    if (blocks == nil) {
        blocks = [NSMutableArray array];
        [shared setObject: blocks forKey: @"CATransactionCompletionBlocks"];
    }
    return blocks;
}

// QUIRK: completion blocks run after +commit has returned, on the main run
// loop's next pass, after every PostCommit handler of that commit. The
// public documentation only says the block is called on the main thread
// once the transaction's animations are done; when it runs relative to
// +commit and the commit handler SPI is undocumented. Evidence: macOS
// 27.0.1 black-box, tier 2: a commit with completion C and a PostCommit
// handler B logs "B" when +commit returns and "BC" after one run loop turn.
// Nothing here tracks animations, so this is the whole delay.
// Test: quartzcore_commit_handlers (impl/P114-tests), "completion block
// runs after +commit returns".
static NSArray *holdsForOpenTransactions(BOOL allowImplicit) {
    NSArray *stack = transactionStack();
    CATransactionGroup *innermost = [stack lastObject];

    if (innermost == nil || (!allowImplicit && [innermost isImplicit]))
        return nil;

    NSMutableArray *held = [NSMutableArray array];
    NSMutableArray *holds = completionHolds();

    for (CATransactionGroup *group in stack) {
        CATransactionBlock block = [group ownCompletionBlock];

        if (block == nil)
            continue;

        CATransactionCompletionHold *hold = holdForBlock(holds, block);

        if (hold == nil) {
            hold = [[[CATransactionCompletionHold alloc] initWithBlock: block] autorelease];
            [holds addObject: hold];
        }
        [hold addItem];
        [held addObject: hold];
    }
    return held;
}

+ (NSArray *) _holdsForNewCompletionItem {
    return holdsForOpenTransactions(NO);
}

+ (NSArray *) _holdsForAnimation {
    NSArray *held = holdsForOpenTransactions(YES);
    return [held count] > 0 ? held : nil;
}

+ (void) _invalidateAnimationHolds: (NSArray *) holds {
    [holds makeObjectsPerformSelector: @selector(removeItem)];
}

static void performCompletionBlocks(NSArray *batch) {
#if __BLOCKS__
    CFRunLoopRef mainLoop = CFRunLoopGetMain();
    [batch retain];
    CFRunLoopPerformBlock(mainLoop, kCFRunLoopCommonModes, ^{
        for (CATransactionBlock block in batch)
            block();
        [batch release];
    });
    CFRunLoopWakeUp(mainLoop);
#endif /* __BLOCKS__ */
}

static void scheduleCompletionBlocks(void) {
    NSMutableDictionary *shared = [[NSThread currentThread] threadDictionary];
    NSArray *holds = [[shared objectForKey: completionHoldsKey] retain];
    NSMutableArray *blocks = pendingCompletionBlocks();

    [shared removeObjectForKey: completionHoldsKey];
    if ([blocks count] == 0) {
        [holds release];
        return;
    }

    NSArray *batch = [blocks copy];
    [blocks removeAllObjects];

    // The blocks that items hold wait for them; the others run now.
    NSMutableArray *ready = [NSMutableArray arrayWithCapacity: [batch count]];
    for (CATransactionBlock block in batch) {
        CATransactionCompletionHold *hold = holdForBlock(holds, block);

        if (hold == nil || ![hold commit])
            [ready addObject: block];
    }
    [batch release];
    [holds release];
    if ([ready count] > 0)
        performCompletionBlocks(ready);
}

#if __BLOCKS__
+ (void) addCommitHandler: (void (^)(void)) handler
                 forPhase: (CATransactionPhase) phase
{
    if (handler == nil || phase > kCATransactionPhasePostCommit)
        return;

    // QUIRK: adding a handler does not start an implicit transaction; with
    // no transaction open it waits for the next commit. The SPI is
    // undocumented. Evidence: macOS 27.0.1 black-box, tier 2: a PostCommit
    // handler added outside any transaction had not run after the following
    // run loop turn.
    // Test: quartzcore_commit_handlers (impl/P114-tests), "a handler added
    // outside a transaction waits for the next commit".
    void (^copy)(void) = Block_copy(handler);
    [commitHandlers(phase) addObject: copy];
    Block_release(copy);
}
#endif /* __BLOCKS__ */

+ (BOOL) disableActions {
    return [[self valueForKey: kCATransactionDisableActions] boolValue];
}

+ (CFTimeInterval) animationDuration {
    return [[self valueForKey: kCATransactionAnimationDuration] doubleValue];
}

+ (CAMediaTimingFunction *) animationTimingFunction {
    return [self valueForKey: kCATransactionAnimationTimingFunction];
}

#if __BLOCKS__
+ (void (^)(void)) completionBlock {
    return [self valueForKey: kCATransactionCompletionBlock];
}
#endif /* __BLOCKS__ */

// Reading a value doesn't open an implicit transaction (observed on macOS
// 26.7.3; test: tests/quartzcore-transaction-current-state.m); with none open
// the defaults are returned.
+ valueForKey: (NSString *) key {
    CATransactionGroup *group = currentTransactionGroup();

    if (group == nil)
        group = [[[CATransactionGroup alloc] init] autorelease];
    return [group valueForKey: key];
}

+ (void) _openImplicitTransactionIfNeeded {
    createImplicitTransactionGroupIfNeeded();
}

// SPI. Whether the calling thread has a transaction open, from its outermost
// transaction: 0 for none, 1 for an implicit transaction (an explicit one
// nested in it doesn't change that) and 2 for an explicit one.
+ (uint32_t) currentState {
    NSArray *stack = transactionStack();

    if ([stack count] == 0)
        return 0;
    return [[stack objectAtIndex: 0] isImplicit] ? 1 : 2;
}

+ (void) setAnimationDuration: (CFTimeInterval) value {
    [self setValue: [NSNumber numberWithDouble: value]
            forKey: kCATransactionAnimationDuration];
}

+ (void) setAnimationTimingFunction: (CAMediaTimingFunction *) value {
    [self setValue: value forKey: kCATransactionAnimationTimingFunction];
}

#if __BLOCKS__
+ (void) setCompletionBlock: (void (^)(void)) value {
    void (^copy)(void) = value ? Block_copy(value) : nil;

    [self setValue: copy forKey: kCATransactionCompletionBlock];
    if (copy)
        Block_release(copy);
}
#endif /* __BLOCKS__ */

+ (void) setDisableActions: (BOOL) value {
    [self setValue: [NSNumber numberWithBool: value]
            forKey: kCATransactionDisableActions];
}

+ (void) setValue: value forKey: (NSString *) key {
    CATransactionGroup *group = createImplicitTransactionGroupIfNeeded();

    [group setValue: value forKey: key];
}

+ (void) begin {
    CATransactionGroup *group = [[CATransactionGroup alloc]
            initInside: currentTransactionGroup()];

    [transactionStack() addObject: group];
    [group release];
}

+ (void) _commitImplicitTransaction {
    NSMutableArray *stack = transactionStack();
    CATransactionGroup *bottom = [stack count] ? [stack objectAtIndex: 0] : nil;

    if (bottom == nil || ![bottom isImplicit])
        return;

    if ([stack count] == 1)
        [self commit];
    else
        // Explicit transactions are still open in it: commit once they are
        // done.
        [bottom setCommitWhenUnnested: YES];
}

+ (void) commit {
    NSMutableArray *stack = transactionStack();
    CATransactionGroup *group = [stack lastObject];

    if (group == nil)
        return;

    CATransactionBlock completion = [group ownCompletionBlock];

    // A nested transaction's completion block waits for the outermost
    // commit too.
    if (completion != nil)
        [pendingCompletionBlocks() addObject: completion];

    if ([stack count] > 1) {
        [stack removeLastObject];

        CATransactionGroup *bottom = [stack objectAtIndex: 0];
        if ([stack count] == 1 && [bottom isImplicit] &&
            [bottom commitWhenUnnested])
            [self commit];
        return;
    }

    [group retain];

    runCommitHandlers(kCATransactionPhasePreLayout);
    runCommitHandlers(kCATransactionPhasePreCommit);

    // A handler may have begun a transaction and left it open, in which
    // case the group is no longer the innermost one.
    [stack removeObjectIdenticalTo: group];
    [group release];

#ifndef __ppc__ // no remote contexts on ppc
    CARemoteContextsDidCommit();
#endif
    runCommitHandlers(kCATransactionPhasePostCommit);
    scheduleCompletionBlocks();

    // QUIRK: a handler added for a phase this commit had already passed
    // stays pending until some later commit; no implicit transaction is
    // started for it. The SPI is undocumented. Evidence: macOS 27.0.1
    // black-box, tier 2: a PreLayout handler added from a PreCommit handler
    // had not run after the following run loop turn.
    // Test: quartzcore_commit_handlers (impl/P114-tests), "a handler added
    // for a passed phase waits for the next commit".
}

// Private, sent to the class by Mac Catalyst frameworks and not documented. The block is kept (a
// new one replaces the old one, nil clears it) and is called, without arguments, each time an
// implicit transaction begins (see createImplicitTransactionGroupIfNeeded). Observed on macOS
// 26.7.3 (black-box, tier 2): the selector takes a block, the block is called once per implicit
// transaction, synchronously on the thread that began it, and not for an explicit +begin;
// 10.14.4 has no such selector, which is why this is the superset behaviour.
// Test: quartzcore-catransaction-implicit-did-begin-handler.
+ (void) setImplicitTransactionDidBeginHandler: (id) handler {
    @synchronized([CATransaction class]) {
        id previous = implicitTransactionDidBeginHandler;
        implicitTransactionDidBeginHandler = [handler copy];
        [previous release];
    }
}

// Private, sent to the class by Mac Catalyst frameworks and not documented. The argument is a
// BOOL (type encoding observed on macOS 10.14.4 and 26.7.3). The name asks to stop a run loop
// observer from committing transactions. Cocotron commits an implicit transaction from a run loop
// perform, not from an observer, so there is nothing to switch off: the flag is kept and has no
// effect. Test: quartzcore-catransaction-disable-run-loop-observer-commits.
static BOOL disableRunLoopObserverCommits;

+ (void) setDisableRunLoopObserverCommits: (BOOL) value {
    @synchronized([CATransaction class]) {
        disableRunLoopObserverCommits = value;
    }
}

// Private, sent to the class by Mac Catalyst frameworks and not documented. The argument is a
// BOOL (observed on macOS 26.7.3; Mojave 10.14.4 has no such selector, so this is the superset
// behaviour). The name asks for the default of the flag above for transactions to come. The flag
// has no effect here, so the default has none either: it is kept and nothing reads it.
static BOOL defaultDisableRunLoopObserverCommits;

+ (void) setDefaultDisableRunLoopObserverCommits: (BOOL) value {
    @synchronized([CATransaction class]) {
        defaultDisableRunLoopObserverCommits = value;
    }
}

+ (void) flush {
    [self _commitImplicitTransaction];
}

+ (void) lock {
}

+ (void) unlock {
}

// Not in the public CATransaction documentation. Mac Catalyst clients send it before committing work; Darling has no
// render server for it to hand anything to. GUESS: nothing to do, and it opens no explicit transaction.
+ (void) activate {
}

@end
