// NSObjectController, NSArrayController and NSTreeController in entity mode: the managed object context, the entity
// name, the fetch predicate, the default fetch request, fetchWithRequest:merge:error:, fetch: and the fetch at
// awakeFromNib (also on a real array controller, with and without an entity name), a context without an entity name,
// and decoding of the archived _NSManagedProxy. Stock applications set the context of a tree controller in code (Notes does in the awakeFromNib of
// its main window controller); before this the call was an unrecognized selector.
#import <AppKit/AppKit.h>
#import <CoreData/CoreData.h>
#include <stdlib.h>

static void expect(BOOL condition, NSString *message)
{
    if (!condition)
    {
        NSLog(@"FAIL: %@", message);
        exit(1);
    }
}

static BOOL raises(void (^block)(void))
{
    @try
    {
        block();
    }
    @catch (NSException *exception)
    {
        return YES;
    }
    return NO;
}

@interface CountingTreeController : NSTreeController {
    int _prepareCalls;
}
@property (nonatomic) int prepareCalls;
@end

@implementation CountingTreeController
@synthesize prepareCalls = _prepareCalls;
- (void)prepareContent
{
    self.prepareCalls++;
}
@end

// A coder that holds the keys an object controller reads and nothing else.
@interface KeyCoder : NSCoder
{
    NSDictionary *_values;
}
- (instancetype)initWithValues:(NSDictionary *)values;
@end

@implementation KeyCoder
- (instancetype)initWithValues:(NSDictionary *)values
{
    if ((self = [super init]))
        _values = [values retain];
    return self;
}
- (BOOL)allowsKeyedCoding { return YES; }
- (BOOL)containsValueForKey:(NSString *)key { return _values[key] != nil; }
- (id)decodeObjectForKey:(NSString *)key { return _values[key]; }
- (BOOL)decodeBoolForKey:(NSString *)key { return [_values[key] boolValue]; }
@end

static NSManagedObjectContext *makeContext(void)
{
    NSEntityDescription *folder = [[NSEntityDescription alloc] init];
    [folder setName:@"Folder"];
    NSEntityDescription *note = [[NSEntityDescription alloc] init];
    [note setName:@"Note"];
    for (NSEntityDescription *entity in @[ folder, note ])
    {
        NSAttributeDescription *name = [[NSAttributeDescription alloc] init];
        [name setName:@"name"];
        [name setAttributeType:NSStringAttributeType];
        [name setOptional:YES];
        [entity setProperties:@[ name ]];
    }
    NSManagedObjectModel *model = [[NSManagedObjectModel alloc] init];
    [model setEntities:@[ folder, note ]];
    NSPersistentStoreCoordinator *coordinator = [[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel:model];
    NSError *error = nil;
    expect([coordinator addPersistentStoreWithType:NSInMemoryStoreType configuration:nil URL:nil options:nil error:&error] != nil,
           [NSString stringWithFormat:@"in-memory store: %@", error]);
    NSManagedObjectContext *context = [[NSManagedObjectContext alloc] init];
    [context setPersistentStoreCoordinator:coordinator];
    for (NSString *name in @[ @"Alpha", @"Beta", @"Gamma" ])
    {
        NSManagedObject *object = [NSEntityDescription insertNewObjectForEntityForName:@"Folder" inManagedObjectContext:context];
        [object setValue:name forKey:@"name"];
    }
    NSManagedObject *stray = [NSEntityDescription insertNewObjectForEntityForName:@"Note" inManagedObjectContext:context];
    [stray setValue:@"Stray" forKey:@"name"];
    return context;
}

static NSFetchRequest *folderRequest(NSManagedObjectContext *context, NSString *name)
{
    NSFetchRequest *request = [[[NSFetchRequest alloc] init] autorelease];
    [request setEntity:[NSEntityDescription entityForName:@"Folder" inManagedObjectContext:context]];
    if (name != nil)
        [request setPredicate:[NSPredicate predicateWithFormat:@"name == %@", name]];
    return request;
}

static NSArray *names(NSArray *objects)
{
    return [[objects valueForKey:@"name"] sortedArrayUsingSelector:@selector(compare:)];
}

int main(void)
{
    @autoreleasepool
    {
        NSManagedObjectContext *context = makeContext();
        NSArray *allFolders = @[ @"Alpha", @"Beta", @"Gamma" ];

        // Accessors.
        NSTreeController *tree = [[NSTreeController alloc] init];
        expect([tree managedObjectContext] == nil && [tree entityName] == nil && [tree fetchPredicate] == nil, @"a new controller has no entity mode state");
        expect(![tree usesLazyFetching], @"lazy fetching is off by default");
        [tree setManagedObjectContext:context];
        [tree setEntityName:@"Folder"];
        NSPredicate *notBeta = [NSPredicate predicateWithFormat:@"name != %@", @"Beta"];
        [tree setFetchPredicate:notBeta];
        [tree setUsesLazyFetching:YES];
        expect([tree managedObjectContext] == context, @"the managed object context is kept");
        expect([[tree entityName] isEqualToString:@"Folder"], @"the entity name is kept");
        expect([[tree fetchPredicate] isEqual:notBeta], @"the fetch predicate is kept");
        expect([tree usesLazyFetching], @"lazy fetching is kept");
        NSMutableString *mutableName = [NSMutableString stringWithString:@"Folder"];
        [tree setEntityName:mutableName];
        [mutableName setString:@"Note"];
        expect([[tree entityName] isEqualToString:@"Folder"], @"the entity name is copied");

        // The default fetch request.
        NSFetchRequest *request = [tree defaultFetchRequest];
        expect([[[request entity] name] isEqualToString:@"Folder"], @"the default request is for the entity name");
        expect([[request predicate] isEqual:notBeta], @"the default request carries the fetch predicate");
        NSTreeController *bare = [[NSTreeController alloc] init];
        expect(raises(^{ (void)[bare defaultFetchRequest]; }), @"no context and no entity name: the default request raises");
        [bare setManagedObjectContext:context];
        expect(raises(^{ (void)[bare defaultFetchRequest]; }), @"no entity name: the default request raises");
        @try { (void)[bare defaultFetchRequest]; }
        @catch (NSException *exception)
        {
            expect([[exception name] isEqualToString:NSInternalInconsistencyException], @"no entity name: NSInternalInconsistencyException");
            expect([[exception reason] isEqualToString:@"Cannot perform operation since entity with name '(null)' cannot be found"], @"no entity name: the reason");
        }
        expect(!raises(^{ [bare fetch:nil]; }), @"context but no entity name: fetch: does not raise at once (macOS 26.7.3)");
        expect(raises(^{ [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.2]]; }),
               @"context but no entity name: the fetch raises when the run loop turns");
        expect(raises(^{ [bare fetchWithRequest:nil merge:NO error:NULL]; }), @"context but no entity name: fetchWithRequest raises");
        [bare setEntityName:@"NoSuchEntity"];
        expect(raises(^{ (void)[bare defaultFetchRequest]; }), @"an entity the model does not have: the default request raises");

        // fetchWithRequest:merge:error: on a tree controller: the content is the array of fetched objects.
        NSError *error = nil;
        expect([tree fetchWithRequest:nil merge:NO error:&error], [NSString stringWithFormat:@"fetch failed: %@", error]);
        expect([[tree content] isKindOfClass:[NSArray class]], @"a tree controller's content is an array");
        expect([names([tree content]) isEqualToArray:(@[ @"Alpha", @"Gamma" ])], @"the fetch predicate filters the content");
        expect([[[tree arrangedObjects] childNodes] count] == 2, @"the arranged tree has a node for each fetched object");

        // An explicit request wins over the default one; merge:NO replaces the content.
        NSFetchRequest *all = folderRequest(context, nil);
        expect([tree fetchWithRequest:all merge:NO error:&error], @"explicit fetch");
        expect([names([tree content]) isEqualToArray:allFolders], @"an explicit request is not filtered by the fetch predicate");
        NSFetchRequest *onlyGamma = folderRequest(context, @"Gamma");
        expect([tree fetchWithRequest:onlyGamma merge:NO error:&error], @"narrow fetch");
        expect([names([tree content]) isEqualToArray:(@[ @"Gamma" ])], @"merge:NO replaces the content");

        // merge:YES keeps the content and adds the objects it does not hold.
        NSFetchRequest *onlyAlpha = folderRequest(context, @"Alpha");
        expect([tree fetchWithRequest:onlyAlpha merge:YES error:&error], @"merge fetch");
        expect([names([tree content]) isEqualToArray:(@[ @"Alpha", @"Gamma" ])], @"merge:YES adds to the content");
        expect([tree fetchWithRequest:all merge:YES error:&error], @"merge fetch of all");
        expect([[tree content] count] == 3, @"merge:YES does not hold an object twice");

        // The same for an array controller.
        NSArrayController *array = [[NSArrayController alloc] init];
        [array setManagedObjectContext:context];
        [array setEntityName:@"Folder"];
        expect([array fetchWithRequest:nil merge:NO error:&error], @"array controller fetch");
        expect([names([array arrangedObjects]) isEqualToArray:allFolders], @"an array controller arranges the fetched objects");

        // No context: fetchWithRequest raises.
        NSArrayController *noContext = [[NSArrayController alloc] init];
        [noContext setEntityName:@"Folder"];
        expect(raises(^{ [noContext fetchWithRequest:all merge:NO error:NULL]; }), @"an entity name but no context: fetchWithRequest raises");

        // A controller with one content object takes the one fetched object and refuses several.
        NSObjectController *single = [[NSObjectController alloc] initWithContent:nil];
        [single setManagedObjectContext:context];
        [single setEntityName:@"Folder"];
        expect([single fetchWithRequest:onlyGamma merge:NO error:&error], @"single fetch");
        expect([[[single content] valueForKey:@"name"] isEqualToString:@"Gamma"], @"the one fetched object is the content");
        // GUESS: several fetched objects for one content object leave the first one (the order of the fetch).
        expect([single fetchWithRequest:all merge:NO error:&error], @"single fetch of several objects does not fail");
        expect([[single content] isKindOfClass:[NSManagedObject class]], @"several fetched objects: one of them is the content");

        // fetch: is deferred to the next run loop iteration and raises at once without a context.
        NSTreeController *deferred = [[NSTreeController alloc] init];
        [deferred setManagedObjectContext:context];
        [deferred setEntityName:@"Folder"];
        [deferred fetch:nil];
        expect([[deferred content] count] == 0, @"fetch: does not fetch before the run loop turns");
        [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.2]];
        expect([names([deferred content]) isEqualToArray:allFolders], @"fetch: fetches in the next run loop iteration");
        expect(!raises(^{ [noContext fetch:nil]; }), @"no context and no entity name: fetch: does not raise at once");
        expect(raises(^{ [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.2]]; }),
               @"no context and no entity name: the fetch raises when the run loop turns");

        // awakeFromNib: with automaticallyPreparesContent and a context the content is fetched one run-loop turn
        // later; without a context prepareContent runs (observed on macOS 26.1).
        CountingTreeController *awake = [[CountingTreeController alloc] init];
        [awake setAutomaticallyPreparesContent:YES];
        [awake awakeFromNib];
        expect(awake.prepareCalls == 1, @"no context: awakeFromNib prepares the content");
        [awake setManagedObjectContext:context];
        [awake setEntityName:@"Folder"];
        [awake awakeFromNib];
        expect(awake.prepareCalls == 1, @"a context: awakeFromNib does not call prepareContent");
        expect([[awake content] count] == 0, @"a context: nothing is fetched before the run loop turns");
        [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.2]];
        expect([names([awake content]) isEqualToArray:allFolders], @"a context: the content is fetched in the next run loop turn");
        CountingTreeController *quiet = [[CountingTreeController alloc] init];
        [quiet setManagedObjectContext:context];
        [quiet setEntityName:@"Folder"];
        [quiet awakeFromNib];
        expect(quiet.prepareCalls == 0 && [[quiet content] count] == 0, @"automaticallyPreparesContent off: awakeFromNib does nothing");

        // Observed on macOS 26.1: with a context but no entity name awakeFromNib prepares the content and raises nothing.
        CountingTreeController *noEntity = [[CountingTreeController alloc] init];
        [noEntity setAutomaticallyPreparesContent:YES];
        [noEntity setManagedObjectContext:context];
        [noEntity awakeFromNib];
        expect(noEntity.prepareCalls == 1, @"context, no entity name: awakeFromNib prepares the content");
        NSObjectController *plain = [[NSObjectController alloc] initWithContent:nil];
        [plain setAutomaticallyPreparesContent:YES];
        [plain setManagedObjectContext:context];
        [plain awakeFromNib];
        expect([[plain content] isKindOfClass:[NSMutableDictionary class]], @"context, no entity name: the content is one new object of the object class");

        // A real array controller: the content is fetched (one run-loop turn later) or prepared once.
        NSArrayController *realArray = [[NSArrayController alloc] init];
        [realArray setAutomaticallyPreparesContent:YES];
        [realArray setManagedObjectContext:context];
        [realArray setEntityName:@"Folder"];
        [realArray awakeFromNib];
        expect([[realArray content] count] == 0, @"array controller, entity and context: not fetched at awakeFromNib");
        [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.2]];
        expect([names([realArray content]) isEqualToArray:allFolders], @"array controller, entity and context: fetched in the next run loop turn");
        NSArrayController *realNoEntity = [[NSArrayController alloc] init];
        [realNoEntity setAutomaticallyPreparesContent:YES];
        [realNoEntity setManagedObjectContext:context];
        [realNoEntity awakeFromNib];
        expect([[realNoEntity content] isKindOfClass:[NSArray class]] && [[realNoEntity content] count] == 1,
               @"array controller, context, no entity name: awakeFromNib prepares exactly one object");

        // Observed on macOS 26.1: with an entity name but no context awakeFromNib leaves the content empty; a context
        // set afterwards, with automaticallyPreparesContent, empties the content and fetches one run-loop turn later
        // (raising then without an entity name); without automaticallyPreparesContent nothing is fetched.
        NSArrayController *late = [[NSArrayController alloc] init];
        [late setAutomaticallyPreparesContent:YES];
        [late setEntityName:@"Folder"];
        [late awakeFromNib];
        expect([[late content] isKindOfClass:[NSArray class]] && [[late content] count] == 0,
               @"array controller, entity name, no context: awakeFromNib leaves the content empty");
        [late setManagedObjectContext:context];
        expect([[late content] count] == 0, @"a context set after awakeFromNib is not fetched at once");
        [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.2]];
        expect([names([late content]) isEqualToArray:allFolders], @"a context set after awakeFromNib is fetched in the next turn");
        NSObjectController *lateObject = [[NSObjectController alloc] initWithContent:nil];
        [lateObject setAutomaticallyPreparesContent:YES];
        [lateObject setEntityName:@"Folder"];
        [lateObject awakeFromNib];
        expect([lateObject content] == nil, @"object controller, entity name, no context: no content after awakeFromNib");
        [lateObject setManagedObjectContext:context];
        [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.2]];
        expect([[lateObject content] isKindOfClass:[NSManagedObject class]], @"object controller: a later context fetches one object");
        NSArrayController *lateQuiet = [[NSArrayController alloc] init];
        [lateQuiet setEntityName:@"Folder"];
        [lateQuiet awakeFromNib];
        [lateQuiet setManagedObjectContext:context];
        [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.2]];
        expect([[lateQuiet content] count] == 0, @"automaticallyPreparesContent off: a later context fetches nothing");

        NSArrayController *lateNoEntity = [[NSArrayController alloc] init];
        [lateNoEntity setAutomaticallyPreparesContent:YES];
        [lateNoEntity awakeFromNib];
        expect([[lateNoEntity content] count] == 1, @"no entity name, no context: awakeFromNib prepares one object");
        expect(!raises(^{ [lateNoEntity setManagedObjectContext:context]; }), @"no entity name: the context setter does not raise");
        expect([[lateNoEntity content] isKindOfClass:[NSArray class]] && [[lateNoEntity content] count] == 0,
               @"a context set after awakeFromNib empties the content");
        expect(raises(^{ [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.2]]; }),
               @"no entity name: the fetch raises in the next run loop turn");
        NSArrayController *afterRaise = [[NSArrayController alloc] init];
        [afterRaise setAutomaticallyPreparesContent:YES];
        [afterRaise setEntityName:@"Folder"];
        [afterRaise awakeFromNib];
        [afterRaise setManagedObjectContext:context];
        [afterRaise setManagedObjectContext:nil];
        [afterRaise setManagedObjectContext:context];
        [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.2]];
        expect([names([afterRaise content]) isEqualToArray:allFolders], @"after a raise the run loop still runs the fetch of a context set, unset and set again");

        // GUESS (see NSObjectController.m): a later context leaves a bound content alone, and taking the context away
        // drops the pending fetch.
        NSMutableArray *boundModel = [NSMutableArray arrayWithObject:@"Model"];
        NSMutableDictionary *boundHolder = [NSMutableDictionary dictionaryWithObject:boundModel forKey:@"items"];
        NSArrayController *boundLate = [[NSArrayController alloc] init];
        [boundLate bind:NSContentArrayBinding toObject:boundHolder withKeyPath:@"items" options:nil];
        [boundLate setAutomaticallyPreparesContent:YES];
        [boundLate setEntityName:@"Folder"];
        [boundLate awakeFromNib];
        [boundLate setManagedObjectContext:context];
        [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.2]];
        expect([[boundLate content] isEqual:boundModel], @"a context set after awakeFromNib leaves a bound content alone");
        NSArrayController *withdrawn = [[NSArrayController alloc] init];
        [withdrawn setAutomaticallyPreparesContent:YES];
        [withdrawn setEntityName:@"Folder"];
        [withdrawn awakeFromNib];
        [withdrawn setManagedObjectContext:context];
        [withdrawn setManagedObjectContext:nil];
        expect(!raises(^{ [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.2]]; }),
               @"taking the context away drops the pending fetch");

        // automaticallyPreparesContent set in code survives keyed archiving of an array controller.
        NSArrayController *archived = [[NSArrayController alloc] init];
        [archived setAutomaticallyPreparesContent:YES];
        NSData *archive = [NSKeyedArchiver archivedDataWithRootObject:archived];
        NSArrayController *unarchived = archive ? [NSKeyedUnarchiver unarchiveObjectWithData:archive] : nil;
        expect([unarchived isKindOfClass:[NSArrayController class]] && [unarchived automaticallyPreparesContent],
               @"array controller: automaticallyPreparesContent survives keyed archiving");

        // A bound content is not replaced by awakeFromNib (GUESS, see NSObjectController.m).
        NSMutableArray *model = [NSMutableArray arrayWithObject:@"Model"];
        NSMutableDictionary *holder = [NSMutableDictionary dictionaryWithObject:model forKey:@"items"];
        NSArrayController *bound = [[NSArrayController alloc] init];
        [bound bind:NSContentArrayBinding toObject:holder withKeyPath:@"items" options:nil];
        [bound setAutomaticallyPreparesContent:YES];
        [bound awakeFromNib];
        expect([[bound content] isEqual:model], @"a bound contentArray survives awakeFromNib");

        // A decoded array controller does not prepare its content before awakeFromNib.
        KeyCoder *arrayCoder = [[KeyCoder alloc] initWithValues:@{ @"NSAutomaticallyPreparesContent" : @YES }];
        NSArrayController *decodedArray = [[NSArrayController alloc] initWithCoder:arrayCoder];
        expect([decodedArray automaticallyPreparesContent], @"the decoded array controller prepares its content");
        expect([[decodedArray content] count] == 0, @"a decoded array controller is empty before awakeFromNib");
        [decodedArray awakeFromNib];
        expect([[decodedArray content] count] == 1, @"awakeFromNib prepares the content once");

        // The entity name and fetch predicate are archived in the _NSManagedProxy, lazy fetching on the controller.
        KeyCoder *proxyCoder = [[KeyCoder alloc] initWithValues:@{ @"NSEntityName" : @"Folder", @"NSFetchPredicate" : notBeta }];
        id proxy = [[NSClassFromString(@"_NSManagedProxy") alloc] initWithCoder:proxyCoder];
        KeyCoder *coder = [[KeyCoder alloc] initWithValues:@{ @"_NSManagedProxy" : proxy, @"_NSUsesLazyFetching" : @YES }];
        NSTreeController *decoded = [[NSTreeController alloc] initWithCoder:coder];
        expect([[decoded entityName] isEqualToString:@"Folder"] && [[decoded fetchPredicate] isEqual:notBeta], @"the proxy's entity name and fetch predicate are read");
        expect([decoded usesLazyFetching], @"_NSUsesLazyFetching is read");
        KeyCoder *plainCoder = [[KeyCoder alloc] initWithValues:@{}];
        NSTreeController *objectMode = [[NSTreeController alloc] initWithCoder:plainCoder];
        expect([objectMode entityName] == nil && ![objectMode usesLazyFetching], @"no proxy: no entity mode state");

        NSLog(@"PASS: object controller entity mode");
    }
    return 0;
}
