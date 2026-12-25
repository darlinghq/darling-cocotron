#import <CoreData/NSPersistentStoreDescription.h>
#import <CoreData/NSPersistentStoreCoordinator.h>
#import <Foundation/NSLegacyIvarAccess.h>

@implementation NSPersistentStoreDescription

@synthesize URL = _URL;
@synthesize type = _type;
@synthesize configuration = _configuration;
NS_EXTRA_SYNTHESIZE_ASSIGN(NSPersistentStoreDescription, shouldAddStoreAsynchronously, _shouldAddStoreAsynchronously, BOOL, shouldAddStoreAsynchronously, setShouldAddStoreAsynchronously:)

+ (instancetype)persistentStoreDescriptionWithURL:(NSURL *)URL {
    return [[[self alloc] initWithURL:URL] autorelease];
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _URL = [[NSURL fileURLWithPath:@"/dev/null"] retain];
        _type = [NSSQLiteStoreType copy];
        NS_EXTRA(NSPersistentStoreDescription, self)->_options = [[NSMutableDictionary alloc] init];
        self.shouldMigrateStoreAutomatically = YES;
        self.shouldInferMappingModelAutomatically = YES;
    }
    return self;
}

- (instancetype)initWithURL:(NSURL *)URL {
    self = [self init];
    if (self)
        self.URL = URL;
    return self;
}

- (BOOL)isReadOnly {
    return [[NS_EXTRA(NSPersistentStoreDescription, self)->_options objectForKey:NSReadOnlyPersistentStoreOption] boolValue];
}

- (void)setReadOnly:(BOOL)value {
    [self setOption:[NSNumber numberWithBool:value] forKey:NSReadOnlyPersistentStoreOption];
}

- (BOOL)shouldMigrateStoreAutomatically {
    return [[NS_EXTRA(NSPersistentStoreDescription, self)->_options objectForKey:NSMigratePersistentStoresAutomaticallyOption] boolValue];
}

- (void)setShouldMigrateStoreAutomatically:(BOOL)value {
    [self setOption:[NSNumber numberWithBool:value] forKey:NSMigratePersistentStoresAutomaticallyOption];
}

- (BOOL)shouldInferMappingModelAutomatically {
    return [[NS_EXTRA(NSPersistentStoreDescription, self)->_options objectForKey:NSInferMappingModelAutomaticallyOption] boolValue];
}

- (void)setShouldInferMappingModelAutomatically:(BOOL)value {
    [self setOption:[NSNumber numberWithBool:value] forKey:NSInferMappingModelAutomaticallyOption];
}

- (NSTimeInterval)timeout {
    NSNumber *value = [NS_EXTRA(NSPersistentStoreDescription, self)->_options objectForKey:NSPersistentStoreTimeoutOption];
    return value ? [value doubleValue] : 240;
}

- (void)setTimeout:(NSTimeInterval)value {
    [self setOption:[NSNumber numberWithDouble:value] forKey:NSPersistentStoreTimeoutOption];
}

- (NSDictionary *)sqlitePragmas {
    NSDictionary *pragmas = [NS_EXTRA(NSPersistentStoreDescription, self)->_options objectForKey:NSSQLitePragmasOption];
    return pragmas ? [[pragmas copy] autorelease] : [NSDictionary dictionary];
}

- (void)setValue:(NSObject *)value forPragmaNamed:(NSString *)name {
    NSMutableDictionary *pragmas = [[[NS_EXTRA(NSPersistentStoreDescription, self)->_options objectForKey:NSSQLitePragmasOption] mutableCopy] autorelease];
    if (!pragmas)
        pragmas = [NSMutableDictionary dictionary];
    if (value)
        [pragmas setObject:value forKey:name];
    else
        [pragmas removeObjectForKey:name];
    [self setOption:pragmas forKey:NSSQLitePragmasOption];
}

- (NSDictionary *)options {
    return [[NS_EXTRA(NSPersistentStoreDescription, self)->_options copy] autorelease];
}

- (void)setOption:(NSObject *)option forKey:(NSString *)key {
    if (option)
        [NS_EXTRA(NSPersistentStoreDescription, self)->_options setObject:option forKey:key];
    else
        [NS_EXTRA(NSPersistentStoreDescription, self)->_options removeObjectForKey:key];
}

- (id)copyWithZone:(NSZone *)zone {
    NSPersistentStoreDescription *copy = [[[self class] allocWithZone:zone] initWithURL:_URL];
    copy.type = _type;
    copy.configuration = _configuration;
    copy.shouldAddStoreAsynchronously = NS_EXTRA(NSPersistentStoreDescription, self)->_shouldAddStoreAsynchronously;
    [NS_EXTRA(NSPersistentStoreDescription, copy)->_options setDictionary:NS_EXTRA(NSPersistentStoreDescription, self)->_options];
    return copy;
}

static BOOL SameObject(id a, id b) {
    return a == b || [a isEqual:b];
}

- (BOOL)isEqual:(id)other {
    if (other == self)
        return YES;
    if (![other isKindOfClass:[NSPersistentStoreDescription class]])
        return NO;
    NSPersistentStoreDescription *description = other;
    return SameObject(_URL, description->_URL) && SameObject(_type, description->_type) &&
           SameObject(_configuration, description->_configuration) &&
           SameObject(NS_EXTRA(NSPersistentStoreDescription, self)->_options, NS_EXTRA(NSPersistentStoreDescription, description)->_options) &&
           NS_EXTRA(NSPersistentStoreDescription, self)->_shouldAddStoreAsynchronously == NS_EXTRA(NSPersistentStoreDescription, description)->_shouldAddStoreAsynchronously;
}

- (NSUInteger)hash {
    return [_URL hash] ^ [_type hash] ^ [_configuration hash] ^ [NS_EXTRA(NSPersistentStoreDescription, self)->_options hash];
}

- (void)dealloc {
    [_URL release];
    [_type release];
    [_configuration release];
    [NS_EXTRA(NSPersistentStoreDescription, self)->_options release];
    NS_EXTRA_FREE(NSPersistentStoreDescription, self);
    [super dealloc];
}

@end
