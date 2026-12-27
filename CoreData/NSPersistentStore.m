#import <CoreData/NSPersistentStore.h>
#import <CoreData/NSPersistentStoreCoordinator.h>
#import <CoreFoundation/CFUUID.h>
#import <Foundation/NSDictionary.h>
#import <Foundation/NSRaise.h>

extern id objc_storeWeak(id *location, id value);
extern id objc_loadWeak(id *location);

@implementation NSPersistentStore

+ (NSDictionary *) metadataForPersistentStoreWithURL: (NSURL *) url
                                               error: (NSError **) error
{
    NSInvalidAbstractInvocation();
    return nil;
}

+ (BOOL) setMetadata: (NSDictionary *) metadata
        forPersistentStoreWithURL: (NSURL *) url
                            error: (NSError **) error
{
    NSInvalidAbstractInvocation();
    return 0;
}

+ (Class) migrationManagerClass {
    NSUnimplementedMethod();
    return 0;
}

- initWithPersistentStoreCoordinator: (NSPersistentStoreCoordinator *) root
                   configurationName: (NSString *) name
                                 URL: (NSURL *) url
                             options: (NSDictionary *) options
{
    objc_storeWeak((id *) &_coordinator, root);
    _configurationName = [name copy];
    _url = [url copy];
    _options = [options copy];
    _isReadOnly = NO;
    CFUUIDRef uuid = CFUUIDCreate(NULL);
    _identifier = (NSString *) CFUUIDCreateString(NULL, uuid);
    CFRelease(uuid);

    return self;
}

- (void) dealloc {
    objc_storeWeak((id *) &_coordinator, nil);
    [_identifier release];
    [_configurationName release];
    [_url release];
    [_options release];
    [super dealloc];
}

- (NSString *) type {
    NSInvalidAbstractInvocation();
    return 0;
}

- (NSPersistentStoreCoordinator *) persistentStoreCoordinator {
    return objc_loadWeak((id *) &_coordinator); // nil once the coordinator is deallocating
}

- (void) _detachFromCoordinator {
    objc_storeWeak((id *) &_coordinator, nil);
}

- (NSString *) configurationName {
    return _configurationName;
}

- (NSURL *) URL {
    return _url;
}

- (NSDictionary *) options {
    return _options;
}

- (BOOL) isReadOnly {
    return _isReadOnly;
}

- (NSString *) identifier {
    return _identifier;
}

- (NSDictionary *) metadata {
    return [NSDictionary
            dictionaryWithObjectsAndKeys: [self identifier], NSStoreUUIDKey,
                                          [self type], NSStoreTypeKey, nil];
}

- (void) setURL: (NSURL *) value {
    value = [value copy];
    [_url release];
    _url = value;
}

- (void) setReadOnly: (BOOL) value {
    _isReadOnly = value;
}

- (void) setIdentifier: (NSString *) value {
    value = [value copy];
    [_identifier release];
    _identifier = value;
}

- (void) setMetadata: (NSDictionary *) value {
    NSUnimplementedMethod();
}

- (BOOL) loadMetadata: (NSError **) error {
    NSUnimplementedMethod();
    return NO;
}

- (void) willRemoveFromPersistentStoreCoordinator:
        (NSPersistentStoreCoordinator *) coordinator
{
    // Default implementation does nothing
}

- (void) didAddToPersistentStoreCoordinator:
        (NSPersistentStoreCoordinator *) coordinator
{
    // Default implementation does nothing
}

- (NSString *) description {
    return [NSString stringWithFormat: @"<%@ %p URL=%@>", [self class], self,
                                       [self URL]];
}

@end
