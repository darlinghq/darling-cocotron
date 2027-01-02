// CFLAGS: -framework CoreData -framework Foundation
// Copyright (C) 2026 Darling contributors
// SPDX-License-Identifier: GPL-3.0-or-later
//
// Fetched properties, from the documented contract of NSFetchedPropertyDescription:
// https://developer.apple.com/documentation/coredata/nsfetchedpropertydescription
// The value is an array, fetched at the first use and kept until the object is refreshed or turned into a fault;
// $FETCH_SOURCE is the object and $FETCHED_PROPERTY the description.
// QUIRK test, for what the documentation does not say (observed on macOS 26.7.3): primitiveValueForKey: gives the same
// value, a value that is set is kept until a refresh and marks the object as updated, an object that never had a context
// gives an empty array, and a failed fetch raises NSObjectInaccessibleException and is tried again.
// Prints PASS when everything holds; the exit code says whether something failed.

#import <CoreData/CoreData.h>
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

static int failures;

static void expect(BOOL condition, const char *what) {
    if (!condition) {
        printf("FAIL: %s\n", what);
        failures++;
    }
}

// Counts the fetches of books, and fails them on demand.
static int fetches;
static BOOL failing;

@interface CountingContext : NSManagedObjectContext
@end

@implementation CountingContext
- (NSArray *) executeFetchRequest: (NSFetchRequest *) request error: (NSError **) error {
    if ([[request entityName] isEqual: @"Book"]) {
        fetches++;
        if (failing) {
            if (error != NULL)
                *error = [NSError errorWithDomain: NSCocoaErrorDomain code: NSCoreDataError userInfo: nil];
            return nil;
        }
    }
    return [super executeFetchRequest: request error: error];
}
@end

static NSAttributeDescription *string(NSString *name) {
    NSAttributeDescription *attribute = [[[NSAttributeDescription alloc] init] autorelease];
    [attribute setName: name];
    [attribute setAttributeType: NSStringAttributeType];
    [attribute setOptional: YES];
    return attribute;
}

static NSFetchedPropertyDescription *fetched(NSString *name, NSEntityDescription *entity, NSPredicate *predicate) {
    NSFetchedPropertyDescription *property = [[[NSFetchedPropertyDescription alloc] init] autorelease];
    NSFetchRequest *request = [[[NSFetchRequest alloc] init] autorelease];

    [request setEntity: entity];
    [request setPredicate: predicate];
    [request setSortDescriptors: [NSArray arrayWithObject:
            [[[NSSortDescriptor alloc] initWithKey: @"title" ascending: YES] autorelease]]];
    [property setName: name];
    [property setFetchRequest: request];
    return property;
}

// An author's books by relationship; with `more`, also by name and by the property's own name.
static NSManagedObjectModel *makeModel(BOOL more) {
    NSEntityDescription *author = [[[NSEntityDescription alloc] init] autorelease];
    NSEntityDescription *book = [[[NSEntityDescription alloc] init] autorelease];
    NSRelationshipDescription *writer = [[[NSRelationshipDescription alloc] init] autorelease];
    NSMutableArray *properties = [NSMutableArray arrayWithObject: string(@"name")];

    [author setName: @"Author"];
    [author setManagedObjectClassName: @"NSManagedObject"];
    [book setName: @"Book"];
    [book setManagedObjectClassName: @"NSManagedObject"];
    [writer setName: @"author"];
    [writer setDestinationEntity: author];
    [writer setMaxCount: 1];
    [writer setOptional: YES];
    [book setProperties: [NSArray arrayWithObjects: string(@"title"), string(@"authorName"), writer, nil]];
    [properties addObject: fetched(@"books", book, [NSPredicate predicateWithFormat: @"author == $FETCH_SOURCE"])];
    if (more) {
        [properties addObject: fetched(@"namesakes", book,
                [NSPredicate predicateWithFormat: @"authorName == $FETCH_SOURCE.name"])];
        [properties addObject: fetched(@"selftitled", book,
                [NSPredicate predicateWithFormat: @"title == $FETCHED_PROPERTY.name"])];
    }
    [author setProperties: properties];

    NSManagedObjectModel *model = [[[NSManagedObjectModel alloc] init] autorelease];
    [model setEntities: [NSArray arrayWithObjects: author, book, nil]];
    return model;
}

static NSPersistentStoreCoordinator *coordinatorFor(NSManagedObjectModel *model) {
    NSPersistentStoreCoordinator *coordinator =
            [[[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel: model] autorelease];

    expect([coordinator addPersistentStoreWithType: NSInMemoryStoreType configuration: nil URL: nil options: nil
                                             error: NULL] != nil, "the in-memory store is added");
    return coordinator;
}

static NSManagedObjectContext *contextFor(NSPersistentStoreCoordinator *coordinator) {
    NSManagedObjectContext *context = [[[CountingContext alloc] init] autorelease];

    [context setPersistentStoreCoordinator: coordinator];
    return context;
}

static NSManagedObject *insert(NSString *entity, NSManagedObjectContext *context) {
    return [NSEntityDescription insertNewObjectForEntityForName: entity inManagedObjectContext: context];
}

static void addBook(NSString *title, NSManagedObject *author, NSManagedObjectContext *context) {
    NSManagedObject *book = insert(@"Book", context);

    [book setValue: title forKey: @"title"];
    [book setValue: author forKey: @"author"];
    [book setValue: [author valueForKey: @"name"] forKey: @"authorName"];
}

static BOOL titles(id books, NSString *expected) {
    return [books isKindOfClass: [NSArray class]]
            && [[[books valueForKey: @"title"] componentsJoinedByString: @","] isEqual: expected];
}

// macOS fetches once the array is used, Darling already when it is asked for.
static BOOL readingRaises(NSManagedObject *object) {
    @try {
        printf("%lu books\n", (unsigned long) [[object valueForKey: @"books"] count]);
    } @catch (NSException *exception) {
        return [[exception name] isEqual: NSObjectInaccessibleException];
    }
    return NO;
}

static void checkValues(void) {
    NSManagedObjectModel *model = makeModel(YES);
    NSPersistentStoreCoordinator *coordinator = coordinatorFor(model);
    NSManagedObjectContext *context = contextFor(coordinator);
    NSManagedObject *ada = insert(@"Author", context);
    NSManagedObject *grace = insert(@"Author", context);

    [ada setValue: @"Ada" forKey: @"name"];
    [grace setValue: @"Grace" forKey: @"name"];
    addBook(@"notes", ada, context);
    addBook(@"engines", ada, context);
    addBook(@"selftitled", grace, context);

    printf("reading a fetched property\n");
    expect(titles([ada valueForKey: @"books"], @"engines,notes"), "an unsaved object gets its sorted books");
    expect(titles([grace valueForKey: @"books"], @"selftitled"), "another object gets its own");
    NSPredicate *stored = [[[[[[model entitiesByName] objectForKey: @"Author"] propertiesByName]
            objectForKey: @"books"] fetchRequest] predicate];
    expect([[stored predicateFormat] rangeOfString: @"$FETCH_SOURCE"].location != NSNotFound,
           "the model's request keeps its variable");
    expect(titles([ada valueForKey: @"namesakes"], @"engines,notes"), "a key of $FETCH_SOURCE");
    expect(titles([ada valueForKey: @"selftitled"], @"selftitled"), "a key of $FETCHED_PROPERTY");

    int before = fetches;
    NSArray *books = [ada valueForKey: @"books"];
    expect(titles([ada performSelector: NSSelectorFromString(@"books")], @"engines,notes"), "the generated getter");
    expect(titles([ada primitiveValueForKey: @"books"], @"engines,notes"), "primitiveValueForKey:");
    expect([[ada valueForKeyPath: @"books.title"] count] == 2, "a key path");
    expect([[ada valueForKeyPath: @"books.@count"] intValue] == 2, "a collection operator");
    addBook(@"letters", ada, context);
    expect([ada valueForKey: @"books"] == books && titles(books, @"engines,notes"), "the result is kept");
    expect(fetches == before, "kept results are not fetched again");

    expect([[ada changedValues] objectForKey: @"books"] == nil, "no changed value");

    before = fetches;
    expect([context save: NULL], "save");
    expect(fetches == before, "validation and saving do not fetch");
    expect([ada valueForKey: @"books"] == books, "a save keeps the result");

    [context refreshObject: ada mergeChanges: YES];
    expect(titles([ada valueForKey: @"books"], @"engines,letters,notes"), "refreshing with merge fetches again");
    addBook(@"poems", ada, context);
    [context refreshObject: ada mergeChanges: NO];
    expect(titles([ada valueForKey: @"books"], @"engines,letters,notes,poems"), "refreshing without merge");

    NSManagedObjectContext *other = contextFor(coordinator);
    NSManagedObject *fault = [[[other objectWithID: [ada objectID]] retain] autorelease]; // outlives the reset
    expect([fault isFault], "an object not read yet is a fault");
    failing = YES;
    expect(readingRaises(fault), "a failed fetch raises");
    failing = NO;
    expect(titles([fault valueForKey: @"books"], @"engines,letters,notes"), "and the next use fetches");
    expect(![fault isFault], "the fault was filled");

    [other reset];
    expect([fault valueForKey: @"books"] == nil, "nothing after a reset");

    NSManagedObject *loose = [[[NSManagedObject alloc] initWithEntity: [grace entity]
                                       insertIntoManagedObjectContext: nil] autorelease];
    expect(titles([loose valueForKey: @"books"], @""), "an empty array without a context");

    [context deleteObject: grace];
    expect([context save: NULL], "deleting an object with fetched properties");
}

// Adds a fetched property of books to the authors of a model not yet in use. The property is in the model before it
// gets its request: macOS refuses the request of another model's entity.
static NSFetchedPropertyDescription *addFetched(NSManagedObjectModel *model, NSString *name, NSString *format) {
    NSEntityDescription *author = [[model entitiesByName] objectForKey: @"Author"];
    NSFetchRequest *request = [[[NSFetchRequest alloc] init] autorelease];
    NSFetchedPropertyDescription *property = [[[NSFetchedPropertyDescription alloc] init] autorelease];

    [property setName: name];
    [author setProperties: [[author properties] arrayByAddingObject: property]];
    [request setEntity: [[model entitiesByName] objectForKey: @"Book"]];
    [request setPredicate: [NSPredicate predicateWithFormat: format]];
    [request setSortDescriptors: [NSArray arrayWithObject:
            [[[NSSortDescriptor alloc] initWithKey: @"title" ascending: YES] autorelease]]];
    [property setFetchRequest: request];
    return property;
}

// A compiled model is a keyed archive of the model.
static void checkArchivedModel(void) {
    NSManagedObjectModel *original = makeModel(NO);

    [addFetched(original, @"wanted", @"title == $FETCHED_PROPERTY.userInfo.wanted")
            setUserInfo: [NSDictionary dictionaryWithObject: @"notes" forKey: @"wanted"]];
    NSData *data = [NSKeyedArchiver archivedDataWithRootObject: original];
    NSManagedObjectModel *model = [NSKeyedUnarchiver unarchiveObjectWithData: data];
    id property = [[[[model entitiesByName] objectForKey: @"Author"] propertiesByName] objectForKey: @"books"];

    expect([property isKindOfClass: [NSFetchedPropertyDescription class]], "the description is decoded");
    expect([[[property fetchRequest] entityName] isEqual: @"Book"], "with its request");
    expect([[[property fetchRequest] sortDescriptors] count] == 1, "and its sort descriptor");
    if (failures != 0)
        return;

    NSManagedObjectContext *context = contextFor(coordinatorFor(model));
    NSManagedObject *ada = insert(@"Author", context);

    addBook(@"notes", ada, context);
    expect(titles([ada valueForKey: @"books"], @"notes"), "a decoded fetched property");
    expect(titles([ada valueForKey: @"wanted"], @"notes"), "a decoded user info");
}

// An in-memory context with a saved author "Ada" and her books "engines" and "notes".
static NSManagedObject *savedAda(NSManagedObjectContext *context) {
    NSManagedObject *ada = insert(@"Author", context);

    [ada setValue: @"Ada" forKey: @"name"];
    addBook(@"notes", ada, context);
    addBook(@"engines", ada, context);
    expect([context save: NULL], "save");
    return ada;
}

static void checkPredicates(void) {
    NSManagedObjectModel *model = makeModel(NO);

    addFetched(model, @"compound", @"author == $FETCH_SOURCE AND (title == 'notes' OR title == $FETCH_SOURCE.name)");
    NSManagedObject *ada = savedAda(contextFor(coordinatorFor(model)));

    expect(titles([ada valueForKey: @"compound"], @"notes"), "a compound predicate");
}

static void checkSubquery(void) {
    NSString *format = @"SUBQUERY({title, authorName}, $x, $x == $FETCH_SOURCE.name).@count > 0";

    // Foundation substituted the iterator variable too, and raised for it
    @try {
        [[NSPredicate predicateWithFormat: format] predicateWithSubstitutionVariables:
                [NSDictionary dictionaryWithObject: @"Ada" forKey: @"FETCH_SOURCE"]];
    } @catch (NSException *exception) {
        printf("SKIP: this Foundation cannot substitute into a SUBQUERY\n");
        return;
    }
    NSManagedObjectModel *model = makeModel(NO);

    addFetched(model, @"mentions", format);
    NSManagedObject *ada = savedAda(contextFor(coordinatorFor(model)));

    expect(titles([ada valueForKey: @"mentions"], @"engines,notes"), "a subquery");
}

@interface ChangeCounter : NSObject {
@public
    int changes;
}
@end

@implementation ChangeCounter
- (void) observeValueForKeyPath: (NSString *) path ofObject: (id) object change: (NSDictionary *) change
                        context: (void *) context {
    changes++;
}
@end

static void checkSetting(void) {
    NSManagedObjectContext *context = contextFor(coordinatorFor(makeModel(NO)));
    NSManagedObject *ada = savedAda(context);
    NSArray *none = [NSArray array];
    ChangeCounter *counter = [[[ChangeCounter alloc] init] autorelease];

    [ada addObserver: counter forKeyPath: @"books" options: 0 context: NULL];
    expect(titles([ada valueForKey: @"books"], @"engines,notes"), "the books before one sets them");
    [ada setPrimitiveValue: none forKey: @"books"];
    expect(titles([ada valueForKey: @"books"], @""), "setPrimitiveValue:forKey: is kept");
    expect(![ada hasChanges] && counter->changes == 0, "and told to nobody");
    [ada setValue: nil forKey: @"books"];
    expect([ada valueForKey: @"books"] == nil, "nil is kept");
    [ada setValue: none forKey: @"books"];
    expect(titles([ada valueForKey: @"books"], @""), "setValue:forKey: is kept");
    expect([ada isUpdated] && [[context updatedObjects] containsObject: ada], "the object is updated");
    expect([[ada changedValues] count] == 0, "without a changed value");
    expect(counter->changes == 2, "observers hear of it");
    expect([context save: NULL] && ![ada hasChanges], "save an object with a set fetched property");
    expect(titles([ada valueForKey: @"books"], @""), "a save keeps what was set");
    [context refreshObject: ada mergeChanges: YES];
    expect(titles([ada valueForKey: @"books"], @"engines,notes"), "a refresh drops it");
    [context refreshObject: ada mergeChanges: NO];
    [ada setPrimitiveValue: none forKey: @"books"];
    expect(titles([ada valueForKey: @"books"], @""), "set on a fault");
    [ada removeObserver: counter forKeyPath: @"books"];
}

static void checkRollback(void) {
    NSManagedObjectContext *context = contextFor(coordinatorFor(makeModel(NO)));
    savedAda(context);
    NSManagedObject *hedy = insert(@"Author", context);

    addBook(@"spectrum", hedy, context);
    expect(titles([hedy valueForKey: @"books"], @"spectrum"), "the books of an unsaved author");
    addBook(@"patent", hedy, context);
    [context refreshObject: hedy mergeChanges: YES];
    expect(titles([hedy valueForKey: @"books"], @"patent,spectrum"), "refreshing an unsaved object fetches again");
    [context rollback];
    expect([[hedy valueForKey: @"books"] count] == 0, "a rollback drops what was fetched");
}

@interface SaveRecorder : NSObject {
@public
    NSNotification *last;
}
@end

@implementation SaveRecorder
- (void) saved: (NSNotification *) notification {
    [last release];
    last = [notification retain];
}

- (void) dealloc {
    [last release];
    [super dealloc];
}
@end

static void checkMerge(void) {
    NSPersistentStoreCoordinator *coordinator = coordinatorFor(makeModel(NO));
    NSManagedObjectContext *source = contextFor(coordinator);
    NSManagedObjectContext *receiver = contextFor(coordinator);
    NSManagedObject *ada = savedAda(source);
    NSManagedObject *seen = [receiver objectWithID: [ada objectID]];
    SaveRecorder *recorder = [[[SaveRecorder alloc] init] autorelease];

    expect(titles([seen valueForKey: @"books"], @"engines,notes"), "the books before a merge");
    [[NSNotificationCenter defaultCenter] addObserver: recorder selector: @selector(saved:)
            name: NSManagedObjectContextDidSaveNotification object: source];
    [ada setValue: @"Augusta" forKey: @"name"]; // the author is among the updated objects
    addBook(@"letters", ada, source);
    expect([source save: NULL], "save the change");
    [[NSNotificationCenter defaultCenter] removeObserver: recorder];
    [receiver mergeChangesFromContextDidSaveNotification: recorder->last];
    expect(titles([seen valueForKey: @"books"], @"engines,letters,notes"), "a merge of changes fetches again");
}

// Over SQLite, where a request is matched against the stored rows where it can be.
static void checkSQLite(void) {
    NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:
            [NSString stringWithFormat: @"fetched-property-%d.sqlite", getpid()]];
    NSManagedObjectModel *model = makeModel(YES);
    NSPersistentStoreCoordinator *coordinator =
            [[[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel: model] autorelease];

    expect([coordinator addPersistentStoreWithType: NSSQLiteStoreType configuration: nil
            URL: [NSURL fileURLWithPath: path] options: nil error: NULL] != nil, "the SQLite store is added");
    NSManagedObjectContext *source = contextFor(coordinator);
    NSManagedObject *ada = savedAda(source);
    NSManagedObject *grace = insert(@"Author", source);
    [grace setValue: @"Grace" forKey: @"name"];
    NSManagedObject *compilers = insert(@"Book", source);
    [compilers setValue: @"compilers" forKey: @"title"];
    [compilers setValue: grace forKey: @"author"];
    [compilers setValue: @"Grace" forKey: @"authorName"];
    expect([source save: NULL], "save to SQLite");

    NSManagedObjectContext *context = contextFor(coordinator);
    NSManagedObject *seen = [context objectWithID: [ada objectID]];

    expect(titles([seen valueForKey: @"namesakes"], @"engines,notes"), "a key of $FETCH_SOURCE over SQLite");
    expect([context objectRegisteredForID: [compilers objectID]] == nil, "only the matching rows are registered");
    expect(titles([seen valueForKey: @"books"], @"engines,notes"), "the object itself over SQLite");
    [[NSFileManager defaultManager] removeItemAtPath: path error: NULL];
}

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];

    setvbuf(stdout, NULL, _IONBF, 0);
    @try {
        checkValues();
        checkArchivedModel();
        checkPredicates();
        checkSubquery();
        checkSetting();
        checkRollback();
        checkMerge();
        checkSQLite();
    } @catch (NSException *exception) {
        printf("FAIL: %s: %s\n", [[exception name] UTF8String], [[exception reason] UTF8String]);
        failures++;
    }
    [pool drain];
    if (failures == 0)
        printf("PASS\n");
    return failures != 0;
}
