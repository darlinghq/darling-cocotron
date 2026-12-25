#import <Foundation/NSObject.h>
#import <Foundation/NSObjCRuntime.h>

typedef NS_ENUM(NSUInteger, NSMergePolicyType) {
    NSErrorMergePolicyType = 0x00,
    NSMergeByPropertyStoreTrumpMergePolicyType = 0x01,
    NSMergeByPropertyObjectTrumpMergePolicyType = 0x02,
    NSOverwriteMergePolicyType = 0x03,
    NSRollbackMergePolicyType = 0x04
};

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

@end

extern id NSErrorMergePolicy;
extern id NSMergeByPropertyStoreTrumpMergePolicy;
extern id NSMergeByPropertyObjectTrumpMergePolicy;
extern id NSOverwriteMergePolicy;
extern id NSRollbackMergePolicy;
