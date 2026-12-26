#import <Foundation/NSObject.h>
#import <Foundation/NSObjCRuntime.h>

typedef NS_ENUM(NSUInteger, NSMergePolicyType) {
    NSErrorMergePolicyType = 0x00,
    NSMergeByPropertyStoreTrumpMergePolicyType = 0x01,
    NSMergeByPropertyObjectTrumpMergePolicyType = 0x02,
    NSOverwriteMergePolicyType = 0x03,
    NSRollbackMergePolicyType = 0x04
};

@class NSArray, NSError;

@interface NSMergePolicy : NSObject {
    NSMergePolicyType _mergeType;
}

+ (NSMergePolicy *)errorMergePolicy;
+ (NSMergePolicy *)rollbackMergePolicy;
+ (NSMergePolicy *)overwriteMergePolicy;
+ (NSMergePolicy *)mergeByPropertyObjectTrumpMergePolicy;
+ (NSMergePolicy *)mergeByPropertyStoreTrumpMergePolicy;

@property (readonly) NSMergePolicyType mergeType;

- (instancetype)initWithMergeType:(NSMergePolicyType)ty;

// A save calls resolveConflicts:error:, which calls resolveOptimisticLockingVersionConflicts:error:.
- (BOOL)resolveConflicts:(NSArray *)list error:(NSError **)error;
- (BOOL)resolveOptimisticLockingVersionConflicts:(NSArray *)list error:(NSError **)error;
- (BOOL)resolveConstraintConflicts:(NSArray *)list error:(NSError **)error;

@end

extern id NSErrorMergePolicy;
extern id NSMergeByPropertyStoreTrumpMergePolicy;
extern id NSMergeByPropertyObjectTrumpMergePolicy;
extern id NSOverwriteMergePolicy;
extern id NSRollbackMergePolicy;
