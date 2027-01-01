#import "_NSControllerArray.h"
#import "NSObservationProxy.h"
#import <Foundation/NSIndexSet.h>
#import <Foundation/NSKeyValueObserving.h>
#import <Foundation/NSString.h>

@implementation _NSControllerArray

- objectAtIndex: (NSUInteger) idx {
    return [_array objectAtIndex: idx];
}

- (NSUInteger) count {
    return [_array count];
}

- init {
    return [self initWithObjects: NULL count: 0];
}

- initWithObjects: (id *) objects count: (NSUInteger) count {
    _array = [[NSMutableArray alloc] initWithObjects: objects count: count];
    _observationProxies = [NSMutableArray new];
    return self;
}

- (void) dealloc {
    // Observers that outlive the array are released with it rather than
    // raising, which would crash ordinary controller-binding teardown. The
    // proxies are registered with the elements they observe, which do not
    // retain them: unregister them first or the elements keep notifying
    // freed proxies. An operator path is left alone: its registration
    // raises before it reaches the elements, so there is nothing to undo,
    // and undoing it would raise here.
    for (_NSObservationProxy *proxy in _observationProxies)
        if (![[proxy keyPath] hasPrefix: @"@"])
            [self _removeElementObservations: proxy];
    [_observationProxies release];
    [_array release];
    [_roi release];
    [super dealloc];
}

// Unregisters a proxy from the elements it observes: the key path, or what follows the operator of an operator path.
- (void) _removeElementObservations: (_NSObservationProxy *) proxy {
    NSString *keyPath = [proxy keyPath];
    NSIndexSet *idxs = _roi;

    if ([keyPath hasPrefix: @"@"]) {
        NSString *firstPart, *rest;
        NSStringKVCSplitOnDot(keyPath, &firstPart, &rest);
        keyPath = rest;
        idxs = nil;
    }
    if (idxs == nil)
        idxs = [NSIndexSet indexSetWithIndexesInRange: NSMakeRange(0, [_array count])];
    else {
        // the ROI may be stale after elements were removed
        NSMutableIndexSet *valid = [[idxs mutableCopy] autorelease];
        [valid removeIndexesInRange: NSMakeRange([_array count], NSNotFound - [_array count])];
        idxs = valid;
    }
    if ([_array count] && keyPath)
        [_array removeObserver: proxy fromObjectsAtIndexes: idxs forKeyPath: keyPath context: [proxy context]];
}

- (void) addObserver: (id) observer
          forKeyPath: (NSString *) keyPath
             options: (NSKeyValueObservingOptions) options
             context: (void *) context
{
    // init the proxy
    _NSObservationProxy *proxy =
            [[_NSObservationProxy alloc] initWithKeyPath: keyPath
                                                observer: observer
                                                  object: self];

    proxy->_options = options;
    proxy->_context = context;
    [_observationProxies addObject: proxy];
    [proxy release];

    // get the relevant indexes
    id idxs;
    if (_roi)
        idxs = _roi;
    else
        idxs = [NSIndexSet
                indexSetWithIndexesInRange: NSMakeRange(0, [_array count])];

    // is this an operator?
    if ([keyPath hasPrefix: @"@"]) {
        NSString *firstPart, *rest;
        NSStringKVCSplitOnDot(keyPath, &firstPart, &rest);

        // observe ourselves
        [super addObserver: observer
                forKeyPath: keyPath
                   options: options
                   context: context];

        // if there's anything the operator depends on, observe _all_ objects
        // for that path
        keyPath = rest;
        idxs = [NSIndexSet
                indexSetWithIndexesInRange: NSMakeRange(0, [_array count])];
    }

    // add observer proxy for all relevant indexes
    if ([_array count] && keyPath) {
        [_array addObserver: proxy
                toObjectsAtIndexes: idxs
                        forKeyPath: keyPath
                           options: options
                           context: context];
    }
}

- (void) _removeObserver: (id) observer
              forKeyPath: (NSString *) keyPath
              hasContext: (BOOL) hasContext
                 context: (void *) context
{
    NSUInteger idx = NSNotFound;
    for (NSUInteger i = [_observationProxies count]; i > 0; i--) {
        _NSObservationProxy *candidate = [_observationProxies objectAtIndex: i - 1];
        if ([candidate observer] == observer && [[candidate keyPath] isEqual: keyPath] &&
            (!hasContext || [candidate context] == context)) {
            idx = i - 1;
            break;
        }
    }
    // Nothing to remove. The observance may already have been torn down, and
    // the proxy list is then empty; indexing it with the not-found value
    // raised rather than doing nothing.
    if (idx == NSNotFound)
        return;
    _NSObservationProxy *proxy = [[[_observationProxies objectAtIndex: idx] retain] autorelease];
    [_observationProxies removeObjectAtIndex: idx];

    if ([[proxy keyPath] hasPrefix: @"@"]) {
        if (hasContext)
            [super removeObserver: observer forKeyPath: [proxy keyPath] context: context];
        else
            [super removeObserver: observer forKeyPath: [proxy keyPath]];
    }
    [self _removeElementObservations: proxy];
}

- (void) removeObserver: (id) observer forKeyPath: (NSString *) keyPath {
    [self _removeObserver: observer forKeyPath: keyPath hasContext: NO context: NULL];
}

- (void) removeObserver: (id) observer forKeyPath: (NSString *) keyPath context: (void *) context {
    [self _removeObserver: observer forKeyPath: keyPath hasContext: YES context: context];
}

- (void) insertObject: (id) obj atIndex: (NSUInteger) idx {
    for (_NSObservationProxy *proxy in _observationProxies) {
        id keyPath = [proxy keyPath];

        if ([keyPath hasPrefix: @"@"]) {
            // this operator will probably have changed
            [self willChangeValueForKey: keyPath];

            NSString *firstPart, *rest;
            NSStringKVCSplitOnDot(keyPath, &firstPart, &rest);

            // if dependencies: observe these in any case
            if (rest)
                [obj addObserver: proxy
                        forKeyPath: rest
                           options: [proxy options]
                           context: [proxy context]];
        } else if (!_roi) {
            // only observe if no ROI
            [obj addObserver: proxy
                    forKeyPath: keyPath
                       options: [proxy options]
                       context: [proxy context]];
        }
    }

    [_array insertObject: obj atIndex: idx];
    // change ROI to reflect new state (unobserved for new index)
    [_roi shiftIndexesStartingAtIndex: idx by: 1];

    for (_NSObservationProxy *proxy in _observationProxies) {
        id keyPath = [proxy keyPath];

        if ([keyPath hasPrefix: @"@"])
            [self didChangeValueForKey: keyPath];
    }
}

- (void) removeObjectAtIndex: (NSUInteger) idx {
    id obj = [_array objectAtIndex: idx];
    for (_NSObservationProxy *proxy in _observationProxies) {
        id keyPath = [proxy keyPath];

        if ([keyPath hasPrefix: @"@"]) {
            [self willChangeValueForKey: keyPath];
            NSString *firstPart, *rest;
            NSStringKVCSplitOnDot(keyPath, &firstPart, &rest);

            if (rest) {
                [obj removeObserver: proxy forKeyPath: rest];
            }
        } else {
            if (!_roi || [_roi containsIndex: idx]) {
                [obj removeObserver: proxy forKeyPath: keyPath];
            }
        }
    }
    [_array removeObjectAtIndex: idx];

    if ([_roi containsIndex: idx])
        [_roi shiftIndexesStartingAtIndex: idx + 1 by: -1];

    for (_NSObservationProxy *proxy in _observationProxies) {
        id keyPath = [proxy keyPath];

        if ([keyPath hasPrefix: @"@"])
            [self didChangeValueForKey: keyPath];
    }
}

- (void) addObject: (id) obj {
    [self insertObject: obj atIndex: [self count]];
}

- (void) removeLastObject {
    [self removeObjectAtIndex: [self count] - 1];
}

- (void) replaceObjectAtIndex: (NSUInteger) idx withObject: (id) obj {
    id old = [_array objectAtIndex: idx];
    for (_NSObservationProxy *proxy in _observationProxies) {
        id keyPath = [proxy keyPath];

        if ([keyPath hasPrefix: @"@"]) {
            [self willChangeValueForKey: keyPath];
            NSString *firstPart, *rest;
            NSStringKVCSplitOnDot(keyPath, &firstPart, &rest);

            if (rest) {
                [old removeObserver: proxy forKeyPath: [proxy keyPath]];

                [obj addObserver: proxy
                        forKeyPath: rest
                           options: [proxy options]
                           context: [proxy context]];
            }
        } else {
            if (!_roi || [_roi containsIndex: idx]) {
                [old removeObserver: proxy forKeyPath: [proxy keyPath]];

                [obj addObserver: proxy
                        forKeyPath: [proxy keyPath]
                           options: [proxy options]
                           context: [proxy context]];
            }
        }
    }
    [_array replaceObjectAtIndex: idx withObject: obj];

    for (_NSObservationProxy *proxy in _observationProxies) {
        id keyPath = [proxy keyPath];

        if ([keyPath hasPrefix: @"@"])
            [self didChangeValueForKey: keyPath];
    }
}

- (void) setROI: (NSIndexSet *) newROI {
    if (newROI != _roi) {
        id proxies = [_observationProxies copy];

        // TODO: this should be optimized to only change those indexes that
        // actually changed
        for (_NSObservationProxy *proxy in proxies) {
            [self removeObserver: [proxy observer] forKeyPath: [proxy keyPath] context: [proxy context]];
        }

        [_roi release];
        _roi = [newROI mutableCopy];

        for (_NSObservationProxy *proxy in proxies) {
            [self addObserver: [proxy observer]
                    forKeyPath: [proxy keyPath]
                       options: [proxy options]
                       context: [proxy context]];
        }

        [proxies release];
    }
}
@end
