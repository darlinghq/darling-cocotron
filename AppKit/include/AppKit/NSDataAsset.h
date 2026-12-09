#import <Foundation/NSObject.h>
#import <AppKit/AppKitIvarLayout.h>

NS_ASSUME_NONNULL_BEGIN

@class NSBundle, NSData, NSString;

typedef NSString *NSDataAssetName;

@interface NSDataAsset : NSObject <NSCopying> {
    NS_EXTRA_IVARS_BEGIN(NSDataAsset)
        NSDataAssetName _name;
        NSData *_data;
        NSString *_typeIdentifier;
    NS_EXTRA_IVARS_END(NSDataAsset)
}

- (instancetype)init NS_UNAVAILABLE;
- (nullable instancetype)initWithName:(NSDataAssetName)name;
- (nullable instancetype)initWithName:(NSDataAssetName)name bundle:(nullable NSBundle *)bundle NS_DESIGNATED_INITIALIZER;

@property (readonly, copy) NSDataAssetName name;
@property (readonly, copy) NSData *data;
@property (readonly, copy) NSString *typeIdentifier;

@end

NS_ASSUME_NONNULL_END
