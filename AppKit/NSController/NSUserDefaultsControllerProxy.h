//
//  NSUserDefaultsControllerProxy.h
//  AppKit
//
//  Created by Johannes Fortmann on 26.09.08.
//  Copyright 2008 -. All rights reserved.
//

#import <Foundation/NSObject.h>
@class NSCountedSet, NSDictionary, NSLock, NSMutableDictionary, NSMutableSet,
        NSUserDefaults, NSUserDefaultsController;

@interface NSUserDefaultsControllerProxy : NSObject {
    NSMutableDictionary *_cachedValues;
    NSLock *_lock;
    NSUserDefaults *_defaults;
    NSDictionary *_initialValues;
    BOOL _appliesImmediately;
    BOOL _invalidated;
    NSMutableSet *_editedKeys;
    NSCountedSet *_writingKeys;
    NSCountedSet *_changeCounts;
    NSUInteger _updates;
}
- (id) initWithController: (NSUserDefaultsController *) controller;
- (void) invalidate;
- (void) _setInitialValues: (NSDictionary *) values;
- (void) _setAppliesImmediately: (BOOL) flag;
- (void) _writeEditedKeys;
- (void) save;
- (void) revert;
- (void) revertToInitialValues;
- (BOOL) hasUnappliedChanges;
@end
