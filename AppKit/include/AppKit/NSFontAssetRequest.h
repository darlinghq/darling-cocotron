/*
 * Copyright (C) 2027 Lubos Dolezel
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

#import <Foundation/NSArray.h>
#import <Foundation/NSObject.h>
#import <Foundation/NSProgress.h>

@class NSError, NSFontDescriptor;

typedef NS_OPTIONS(NSUInteger, NSFontAssetRequestOptions) {
    NSFontAssetRequestOptionUsesStandardUI = 1UL << 0,
};

API_AVAILABLE(macos(10.13))
@interface NSFontAssetRequest : NSObject <NSProgressReporting>

- (instancetype) initWithFontDescriptors: (NSArray<NSFontDescriptor *> *) descriptors
                                 options: (NSFontAssetRequestOptions) options;
@property(readonly, copy) NSArray<NSFontDescriptor *> *downloadedFontDescriptors;
@property(readonly, retain) NSProgress *progress;

#if __BLOCKS__
- (void) downloadFontAssetsWithCompletionHandler: (BOOL (^)(NSError * _Nullable error)) completionHandler;
#endif

@end
