//
//  NSUserDefaultsControllerProxy.m
//  AppKit
//
//  Created by Johannes Fortmann on 26.09.08.
//  Copyright 2008 -. All rights reserved.
//

#import <AppKit/NSUserDefaultsController.h>
#import <AppKit/NSUserDefaultsControllerProxy.h>
#import <Foundation/NSArray.h>
#import <Foundation/NSDictionary.h>
#import <Foundation/NSKeyValueObserving.h>
#import <Foundation/NSLock.h>
#import <Foundation/NSNotification.h>
#import <Foundation/NSSet.h>
#import <Foundation/NSString.h>
#import <Foundation/NSUserDefaults.h>
#include <pthread.h>

static NSObject *gDeletedSentinel = nil;
static pthread_once_t gDeletedSentinelOnce = PTHREAD_ONCE_INIT;

static void initDeletedSentinel(void) {
    gDeletedSentinel = [[NSObject alloc] init];
}

static id deletedSentinel(void) {
    pthread_once(&gDeletedSentinelOnce, initDeletedSentinel);
    return gDeletedSentinel;
}

static BOOL valuesEqual(id a, id b) {
    if (a == b)
        return YES;
    return a != nil && b != nil && [a isEqual: b];
}

@implementation NSUserDefaultsControllerProxy

- (id) initWithController: (NSUserDefaultsController *) controller {
    if ((self = [super init]) != nil) {
        _cachedValues = [NSMutableDictionary new];
        _editedKeys = [NSMutableSet new];
        _writingKeys = [NSCountedSet new];
        _changeCounts = [NSCountedSet new];
        _lock = [NSLock new];
        _defaults = [[controller defaults] retain];
        _initialValues = [[controller initialValues] copy];
        _appliesImmediately = [controller appliesImmediately];
        if (_defaults != nil) {
            [[NSNotificationCenter defaultCenter]
                    addObserver: self
                       selector: @selector(userDefaultsDidChange:)
                           name: NSUserDefaultsDidChangeNotification
                         object: _defaults];
        }
    }
    return self;
}

- (void) invalidate {
    NSUserDefaults *oldDefaults = nil;
    NSDictionary *oldInitial = nil;
    [_lock lock];
    _invalidated = YES;
    oldDefaults = _defaults;
    _defaults = nil;
    oldInitial = _initialValues;
    _initialValues = nil;
    [_lock unlock];
    [[NSNotificationCenter defaultCenter] removeObserver: self];
    [oldDefaults release];
    [oldInitial release];
}

- (void) dealloc {
    [self invalidate];
    [_cachedValues release];
    [_editedKeys release];
    [_writingKeys release];
    [_changeCounts release];
    [_lock release];
    [super dealloc];
}

- (void) _setInitialValues: (NSDictionary *) values {
    NSDictionary *copied = [values copy];
    NSDictionary *oldInitial = nil;
    [_lock lock];
    if (!_invalidated) {
        oldInitial = _initialValues;
        _initialValues = copied;
        copied = nil;
    }
    [_lock unlock];
    [oldInitial release];
    [copied release];
}

- (void) _setAppliesImmediately: (BOOL) flag {
    [_lock lock];
    if (!_invalidated)
        _appliesImmediately = flag;
    [_lock unlock];
}

// Call with _lock held. The old value is autoreleased, so that its dealloc
// cannot run under the lock.
- (void) _setCachedValue: (id) value forKey: (NSString *) key {
    [[[_cachedValues objectForKey: key] retain] autorelease];
    if (value != nil)
        [_cachedValues setObject: value forKey: key];
    else
        [_cachedValues removeObjectForKey: key];
    [_changeCounts addObject: key];
}

// Brings a key that is neither edited nor being written in line with the
// defaults, and reads again if the key changed or the defaults reported a
// change while it was being read.
- (void) _refreshKey: (NSString *) key {
    id sentinel = deletedSentinel();

    for (;;) {
        [_lock lock];
        if (_invalidated || _defaults == nil ||
            [_editedKeys containsObject: key] ||
            [_writingKeys countForObject: key] > 0) {
            [_lock unlock];
            return;
        }
        NSUserDefaults *defaults = [[_defaults retain] autorelease];
        NSDictionary *initialValues = [[_initialValues retain] autorelease];
        id cached = [[[_cachedValues objectForKey: key] retain] autorelease];
        NSUInteger changes = [_changeCounts countForObject: key];
        NSUInteger updates = _updates;
        [_lock unlock];

        id value = [defaults objectForKey: key];
        if (value == nil)
            value = [initialValues objectForKey: key];
        if (valuesEqual(cached == sentinel ? nil : cached, value))
            return;

        [self willChangeValueForKey: key];
        [_lock lock];
        BOOL stale = _invalidated || updates != _updates ||
                     initialValues != _initialValues ||
                     changes != [_changeCounts countForObject: key];
        if (!stale)
            [self _setCachedValue: value forKey: key];
        [_lock unlock];
        [self didChangeValueForKey: key];
        if (!stale)
            return;
    }
}

- (id) valueForKey: (NSString *) key {
    if (key == nil)
        return nil;
    id sentinel = deletedSentinel();

    [_lock lock];
    if (_invalidated) {
        [_lock unlock];
        return nil;
    }
    id cached = [_cachedValues objectForKey: key];
    if (cached != nil) {
        id result = (cached == sentinel) ? nil : [[cached retain] autorelease];
        [_lock unlock];
        return result;
    }
    NSUserDefaults *defaults = [[_defaults retain] autorelease];
    NSDictionary *initialValues = [[_initialValues retain] autorelease];
    NSUInteger changes = [_changeCounts countForObject: key];
    NSUInteger updates = _updates;
    [_lock unlock];

    id value = [defaults objectForKey: key];
    if (value == nil)
        value = [initialValues objectForKey: key];
    if (value != nil) {
        [_lock lock];
        if (!_invalidated && initialValues == _initialValues &&
            updates == _updates &&
            changes == [_changeCounts countForObject: key] &&
            [_writingKeys countForObject: key] == 0 &&
            [_cachedValues objectForKey: key] == nil)
            [_cachedValues setObject: value forKey: key];
        [_lock unlock];
    }
    return value;
}

- (void) setValue: (id) value forKey: (NSString *) key {
    if (key == nil)
        return;
    id sentinel = deletedSentinel();
    // An observer may release the controller, which owns this proxy.
    [[self retain] autorelease];

    [_lock lock];
    if (_invalidated) {
        [_lock unlock];
        return;
    }
    NSUserDefaults *defaults = [[_defaults retain] autorelease];
    BOOL appliesImmediately = _appliesImmediately;
    [_lock unlock];

    BOOL writes = appliesImmediately && defaults != nil;

    [self willChangeValueForKey: key];
    [_lock lock];
    if (writes)
        [_writingKeys addObject: key];
    if (!_invalidated) {
        if (appliesImmediately) {
            [_editedKeys removeObject: key];
            [self _setCachedValue: value forKey: key];
        } else {
            [_editedKeys addObject: key];
            [self _setCachedValue: value != nil ? value : sentinel forKey: key];
        }
    }
    [_lock unlock];

    @try {
        if (writes) {
            if (value != nil)
                [defaults setObject: value forKey: key];
            else
                [defaults removeObjectForKey: key];
        }
    } @finally {
        if (writes) {
            [_lock lock];
            [_writingKeys removeObject: key];
            [_lock unlock];
        }
        [self didChangeValueForKey: key];
    }

    // A change made elsewhere during the write was skipped; a value that the
    // defaults refused is dropped.
    if (writes)
        [self _refreshKey: key];
}

- (void) revert {
    [[self retain] autorelease];
    [_lock lock];
    NSArray *keys = [_cachedValues allKeys];
    [_lock unlock];

    for (NSString *key in keys) {
        [self willChangeValueForKey: key];
        [_lock lock];
        [_editedKeys removeObject: key];
        [self _setCachedValue: nil forKey: key];
        [_lock unlock];
        [self didChangeValueForKey: key];
    }
}

- (void) save {
    id sentinel = deletedSentinel();
    [[self retain] autorelease];
    NSDictionary *snapshot = nil;
    NSUserDefaults *defaults = nil;

    [_lock lock];
    if (!_invalidated) {
        snapshot = [[_cachedValues copy] autorelease];
        defaults = [[_defaults retain] autorelease];
    }
    [_lock unlock];

    if (defaults == nil)
        return;
    for (NSString *key in snapshot) {
        id val = [snapshot objectForKey: key];
        if (val == sentinel)
            [defaults removeObjectForKey: key];
        else
            [defaults setObject: val forKey: key];

        [_lock lock];
        if ([_cachedValues objectForKey: key] == val) {
            [_editedKeys removeObject: key];
            if (val == sentinel)
                [self _setCachedValue: nil forKey: key];
        }
        [_lock unlock];
        [self _refreshKey: key];
    }
}

- (void) revertToInitialValues {
    [[self retain] autorelease];
    [_lock lock];
    NSArray *keys = [_cachedValues allKeys];
    NSDictionary *initial = [[_initialValues retain] autorelease];
    [_lock unlock];

    for (NSString *key in keys) {
        [self willChangeValueForKey: key];
        id val = [initial objectForKey: key];
        [_lock lock];
        if (!_invalidated) {
            if (val != nil && !_appliesImmediately)
                [_editedKeys addObject: key];
            else
                [_editedKeys removeObject: key];
            [self _setCachedValue: val forKey: key];
        }
        [_lock unlock];
        [self didChangeValueForKey: key];
    }
}

- (void) userDefaultsDidChange: (id) notification {
    (void)notification;
    [[self retain] autorelease];

    [_lock lock];
    _updates++;
    if (_invalidated || _defaults == nil) {
        [_lock unlock];
        return;
    }
    NSUserDefaults *defaults = [[_defaults retain] autorelease];
    NSMutableSet *keys = [NSMutableSet setWithArray: [_cachedValues allKeys]];
    [_lock unlock];

    // Only the names: its values do not follow the search order of
    // objectForKey:.
    [keys addObjectsFromArray: [[defaults dictionaryRepresentation] allKeys]];
    for (NSString *key in keys)
        [self _refreshKey: key];
}

- (BOOL) hasUnappliedChanges {
    id sentinel = deletedSentinel();
    NSDictionary *snapshot = nil;
    NSUserDefaults *defaults = nil;
    NSDictionary *initialValues = nil;

    [_lock lock];
    if (!_invalidated) {
        snapshot = [_cachedValues copy];
        defaults = [_defaults retain];
        initialValues = [_initialValues retain];
    }
    [_lock unlock];

    BOOL changed = NO;
    if (defaults != nil) {
        for (NSString *key in snapshot) {
            id cached = [snapshot objectForKey: key];
            id defVal = [defaults objectForKey: key];
            if (cached == sentinel) {
                if (defVal != nil) {
                    changed = YES;
                    break;
                }
            } else {
                id effectiveDef = (defVal != nil) ? defVal : [initialValues objectForKey: key];
                if (!valuesEqual(cached, effectiveDef)) {
                    changed = YES;
                    break;
                }
            }
        }
    }
    [snapshot release];
    [defaults release];
    [initialValues release];
    return changed;
}

@end
