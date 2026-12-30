//
//  NSUserDefaultsControllerProxy.h
//  AppKit
//
//  Created by Johannes Fortmann on 26.09.08.
//  Copyright 2008 -. All rights reserved.
//

#import <Foundation/NSObject.h>
@class NSDictionary, NSLock, NSMutableDictionary, NSUserDefaults,
        NSUserDefaultsController;

@interface NSUserDefaultsControllerProxy : NSObject {
    NSMutableDictionary *_cachedValues;
    NSLock *_lock;
    NSUserDefaults *_defaults;
    NSDictionary *_initialValues;
    BOOL _appliesImmediately;
    BOOL _invalidated;
    BOOL _updatingDefaults;
    BOOL _needsDefaultsUpdate;
    NSUInteger _generation;
}
- (id) initWithController: (NSUserDefaultsController *) controller;
- (void) invalidate;
- (void) _setInitialValues: (NSDictionary *) values;
- (void) _setAppliesImmediately: (BOOL) flag;
- (void) save;
- (void) revert;
- (void) revertToInitialValues;
- (BOOL) hasUnappliedChanges;
@end
