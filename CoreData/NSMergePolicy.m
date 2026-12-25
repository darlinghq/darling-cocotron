#import <CoreData/NSMergePolicy.h>

id NSErrorMergePolicy = nil;
id NSMergeByPropertyStoreTrumpMergePolicy = nil;
id NSMergeByPropertyObjectTrumpMergePolicy = nil;
id NSOverwriteMergePolicy = nil;
id NSRollbackMergePolicy = nil;

@implementation NSMergePolicy

+ (void)initialize {
    if (self == [NSMergePolicy class]) {
        NSErrorMergePolicy = [[self alloc] initWithMergeType:NSErrorMergePolicyType];
        NSMergeByPropertyStoreTrumpMergePolicy = [[self alloc] initWithMergeType:NSMergeByPropertyStoreTrumpMergePolicyType];
        NSMergeByPropertyObjectTrumpMergePolicy = [[self alloc] initWithMergeType:NSMergeByPropertyObjectTrumpMergePolicyType];
        NSOverwriteMergePolicy = [[self alloc] initWithMergeType:NSOverwriteMergePolicyType];
        NSRollbackMergePolicy = [[self alloc] initWithMergeType:NSRollbackMergePolicyType];
    }
}

+ (NSMergePolicy *)errorMergePolicy {
    return NSErrorMergePolicy;
}

+ (NSMergePolicy *)rollbackMergePolicy {
    return NSRollbackMergePolicy;
}

+ (NSMergePolicy *)overwriteMergePolicy {
    return NSOverwriteMergePolicy;
}

+ (NSMergePolicy *)mergeByPropertyObjectTrumpMergePolicy {
    return NSMergeByPropertyObjectTrumpMergePolicy;
}

+ (NSMergePolicy *)mergeByPropertyStoreTrumpMergePolicy {
    return NSMergeByPropertyStoreTrumpMergePolicy;
}

- (instancetype)init {
    return [self initWithMergeType:NSErrorMergePolicyType];
}

- (instancetype)initWithMergeType:(NSMergePolicyType)ty {
    self = [super init];
    if (self == nil) {
        return nil;
    }
    _mergeType = ty;
    return self;
}

- (NSMergePolicyType)mergeType {
    return _mergeType;
}

@end
