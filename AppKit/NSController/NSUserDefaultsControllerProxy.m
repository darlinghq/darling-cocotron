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
    _generation++;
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
        _generation++;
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

- (id) valueForKey: (NSString *) key {
    if (key == nil)
        return nil;
    id sentinel = deletedSentinel();
    NSUserDefaults *defaults = nil;
    NSDictionary *initialValues = nil;
    NSUInteger gen = 0;

    [_lock lock];
    if (_invalidated) {
        [_lock unlock];
        return nil;
    }
    id cached = [_cachedValues objectForKey: key];
    if (cached != nil) {
        id result = (cached == sentinel) ? nil : [cached retain];
        [_lock unlock];
        return [result autorelease];
    }
    defaults = [_defaults retain];
    initialValues = [_initialValues retain];
    gen = _generation;
    [_lock unlock];

    id value = [defaults objectForKey: key];
    if (value == nil)
        value = [initialValues objectForKey: key];
    [value retain];
    if (value != nil) {
        [_lock lock];
        if (!_invalidated && _generation == gen)
            [_cachedValues setObject: value forKey: key];
        [_lock unlock];
    }
    [defaults release];
    [initialValues release];
    return [value autorelease];
}

- (void) setValue: (id) value forKey: (NSString *) key {
    if (key == nil)
        return;
    id sentinel = deletedSentinel();
    NSUserDefaults *defaults = nil;
    BOOL appliesImmediately = NO;
    id prevCached = nil;

    [_lock lock];
    if (_invalidated) {
        [_lock unlock];
        return;
    }
    defaults = [_defaults retain];
    appliesImmediately = _appliesImmediately;
    [_lock unlock];

    BOOL didWillChange = NO;
    @try {
        [self willChangeValueForKey: key];
        didWillChange = YES;

        [_lock lock];
        prevCached = [[_cachedValues objectForKey: key] retain];
        if (!_invalidated) {
            if (value != nil)
                [_cachedValues setObject: value forKey: key];
            else if (!appliesImmediately)
                [_cachedValues setObject: sentinel forKey: key];
            else
                [_cachedValues removeObjectForKey: key];
            _generation++;
        }
        [_lock unlock];

        if (appliesImmediately && defaults != nil) {
            @try {
                if (value != nil)
                    [defaults setObject: value forKey: key];
                else
                    [defaults removeObjectForKey: key];
            } @catch (id ex) {
                [_lock lock];
                if (!_invalidated) {
                    if (prevCached != nil)
                        [_cachedValues setObject: prevCached forKey: key];
                    else
                        [_cachedValues removeObjectForKey: key];
                    _generation++;
                }
                [_lock unlock];
                @throw;
            }
        }
    } @finally {
        if (didWillChange)
            [self didChangeValueForKey: key];
        [prevCached release];
        [defaults release];
    }
}

- (void) revert {
    NSArray *keys = nil;
    [_lock lock];
    keys = [[_cachedValues allKeys] retain];
    [_lock unlock];
    @try {
        for (NSString *key in keys) {
            [self willChangeValueForKey: key];
            @try {
                [_lock lock];
                [_cachedValues removeObjectForKey: key];
                _generation++;
                [_lock unlock];
            } @finally {
                [self didChangeValueForKey: key];
            }
        }
    } @finally {
        [keys release];
    }
}

- (void) save {
    id sentinel = deletedSentinel();
    NSDictionary *snapshot = nil;
    NSUserDefaults *defaults = nil;
    [_lock lock];
    if (!_invalidated) {
        snapshot = [_cachedValues copy];
        defaults = [_defaults retain];
    }
    [_lock unlock];
    @try {
        if (defaults != nil) {
            for (NSString *key in snapshot) {
                id val = [snapshot objectForKey: key];
                if (val == sentinel) {
                    [defaults removeObjectForKey: key];
                    [_lock lock];
                    if ([_cachedValues objectForKey: key] == sentinel) {
                        [_cachedValues removeObjectForKey: key];
                        _generation++;
                    }
                    [_lock unlock];
                } else {
                    [defaults setObject: val forKey: key];
                }
            }
        }
    } @finally {
        [snapshot release];
        [defaults release];
    }
}

- (void) revertToInitialValues {
    NSArray *keys = nil;
    NSDictionary *initial = nil;
    [_lock lock];
    keys = [[_cachedValues allKeys] retain];
    initial = [_initialValues retain];
    [_lock unlock];
    @try {
        for (NSString *key in keys) {
            [self willChangeValueForKey: key];
            @try {
                id val = [initial objectForKey: key];
                [_lock lock];
                if (!_invalidated) {
                    if (val != nil)
                        [_cachedValues setObject: val forKey: key];
                    else
                        [_cachedValues removeObjectForKey: key];
                    _generation++;
                }
                [_lock unlock];
            } @finally {
                [self didChangeValueForKey: key];
            }
        }
    } @finally {
        [keys release];
        [initial release];
    }
}

- (void) userDefaultsDidChange: (id) notification {
    (void)notification;
    id sentinel = deletedSentinel();

    [_lock lock];
    if (_invalidated || _defaults == nil) {
        [_lock unlock];
        return;
    }
    if (_updatingDefaults) {
        _needsDefaultsUpdate = YES;
        [_lock unlock];
        return;
    }
    _updatingDefaults = YES;
    [_lock unlock];

    BOOL ownsUpdating = YES;
    @try {
        for (;;) {
            NSUserDefaults *defaults = nil;
            NSDictionary *initialValues = nil;
            NSArray *cachedKeys = nil;
            NSUInteger repGen = 0;
            BOOL appliesImmediately = YES;

            [_lock lock];
            _needsDefaultsUpdate = NO;
            if (_invalidated || _defaults == nil) {
                _updatingDefaults = NO;
                ownsUpdating = NO;
                [_lock unlock];
                break;
            }
            defaults = [_defaults retain];
            initialValues = [_initialValues retain];
            cachedKeys = [[_cachedValues allKeys] retain];
            repGen = _generation;
            appliesImmediately = _appliesImmediately;
            [_lock unlock];

            @try {
                NSDictionary *rep = [defaults dictionaryRepresentation];
                NSMutableSet *allKeys = [NSMutableSet setWithArray: [rep allKeys]];
                [allKeys addObjectsFromArray: cachedKeys];

                for (NSString *key in allKeys) {
                    id rawCached = nil;
                    [_lock lock];
                    if (_invalidated || _generation != repGen) {
                        [_lock unlock];
                        break;
                    }
                    rawCached = [[_cachedValues objectForKey: key] retain];
                    [_lock unlock];

                    id val = (rawCached == sentinel) ? nil : rawCached;
                    id repVal = [rep objectForKey: key];
                    id effectiveNew = [(repVal != nil ? repVal : [initialValues objectForKey: key]) retain];
                    @try {
                        // An edit not yet applied to a key the defaults do not hold is not theirs to replace.
                        BOOL pending = !appliesImmediately && repVal == nil && rawCached != nil;
                        if (!pending && !valuesEqual(val, effectiveNew)) {
                            BOOL didWill = NO;
                            @try {
                                [self willChangeValueForKey: key];
                                didWill = YES;
                                [_lock lock];
                                if (!_invalidated && _generation == repGen) {
                                    if (effectiveNew != nil)
                                        [_cachedValues setObject: effectiveNew forKey: key];
                                    else
                                        [_cachedValues removeObjectForKey: key];
                                    _generation++;
                                    repGen = _generation;
                                }
                                [_lock unlock];
                            } @finally {
                                if (didWill)
                                    [self didChangeValueForKey: key];
                            }
                        }
                    } @finally {
                        [rawCached release];
                        [effectiveNew release];
                    }
                }
            } @finally {
                [cachedKeys release];
                [initialValues release];
                [defaults release];
            }

            [_lock lock];
            if (!_needsDefaultsUpdate || _invalidated || _defaults == nil) {
                _updatingDefaults = NO;
                ownsUpdating = NO;
                [_lock unlock];
                break;
            }
            [_lock unlock];
        }
    } @finally {
        if (ownsUpdating) {
            [_lock lock];
            _updatingDefaults = NO;
            [_lock unlock];
        }
    }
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
