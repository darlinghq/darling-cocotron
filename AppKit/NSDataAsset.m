#import <AppKit/NSDataAsset.h>
#import "NSAssetCatalog.h"
#import <Foundation/NSBundle.h>
#import <Foundation/NSData.h>
#import <Foundation/NSString.h>

@implementation NSDataAsset

- (instancetype)init {
    // -init is unavailable: macOS 10.14.4 and 26.7.3 raise NSInvalidArgumentException for it.
    [self doesNotRecognizeSelector: _cmd];
    return nil;
}

- (nullable instancetype)initWithName:(NSDataAssetName)name {
    return [self initWithName:name bundle:[NSBundle mainBundle]];
}

- (nullable instancetype)initWithName:(NSDataAssetName)name bundle:(NSBundle *)bundle {
    if ((self = [super init]) == nil)
        return nil;

    // A nil name raises NSInternalInconsistencyException on macOS 10.14.4 and 26.7.3; an empty name is just not found.
    if (name == nil) {
        [self release];
        [NSException raise: NSInternalInconsistencyException
                    format: @"You cannot create an instance of NSDataAsset with a nil name."];
    }
    if ([name length] == 0) {
        [self release];
        return nil;
    }

    NSBundle *targetBundle = bundle != nil ? bundle : [NSBundle mainBundle];
    NSAssetCatalog *catalog = [NSAssetCatalog catalogForBundle:targetBundle];
    NSString *typeIdentifier = nil;
    NSData *data = [catalog dataNamed:name typeIdentifier:&typeIdentifier];
    if (data == nil) {
        [self release];
        return nil;
    }

    NS_EXTRA(NSDataAsset, self)->_name = [name copy];
    NS_EXTRA(NSDataAsset, self)->_data = [data copy];
    NS_EXTRA(NSDataAsset, self)->_typeIdentifier = [typeIdentifier copy];
    return self;
}

- (NSDataAssetName)name {
    return [[NS_EXTRA(NSDataAsset, self)->_name retain] autorelease];
}

- (NSData *)data {
    return [[NS_EXTRA(NSDataAsset, self)->_data retain] autorelease];
}

- (NSString *)typeIdentifier {
    return [[NS_EXTRA(NSDataAsset, self)->_typeIdentifier retain] autorelease];
}

- (id)copyWithZone:(NSZone *)zone {
    return [self retain];
}

- (void)dealloc {
    if (NS_EXTRA_ALLOCATED(NSDataAsset, self)) {
        [NS_EXTRA(NSDataAsset, self)->_name release];
        [NS_EXTRA(NSDataAsset, self)->_data release];
        [NS_EXTRA(NSDataAsset, self)->_typeIdentifier release];
        NS_EXTRA_FREE(NSDataAsset, self);
    }
    [super dealloc];
}

@end
