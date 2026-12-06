/* Copyright (c) 2007 Johannes Fortmann

Permission is hereby granted, free of charge, to any person obtaining a copy of
this software and associated documentation files (the "Software"), to deal in
the Software without restriction, including without limitation the rights to
use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of
the Software, and to permit persons to whom the Software is furnished to do so,
subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS
FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR
COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER
IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN
CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE. */
#import "NSKVOBinder.h"
#import "NSObject+BindingSupport.h"
#import <AppKit/NSControl.h>
#import <AppKit/NSController.h>
#import <Foundation/NSDictionary.h>
#import <Foundation/NSException.h>
#import <Foundation/NSKeyValueCoding.h>
#import <Foundation/NSKeyValueObserving.h>
#import <Foundation/NSString.h>
#import <objc/runtime.h>
#include <string.h>

static void *NSKVOBinderChangeContext;
static void *NSKVOBinderElementContext;

// Whether the object's setter for a single key takes a number, like hidden or
// enabled (a BOOL), rather than an object.
static BOOL NSKVOBinderKeyIsScalar(id object, NSString *key) {
    if ([key length] == 0 || [key rangeOfString: @"."].location != NSNotFound)
        return NO;
    NSString *setter = [NSString
            stringWithFormat: @"set%@%@:",
                              [[key substringToIndex: 1] uppercaseString],
                              [key substringFromIndex: 1]];
    Method method = class_getInstanceMethod(object_getClass(object),
                                            NSSelectorFromString(setter));
    if (method == NULL)
        return NO;
    char type[16];
    method_getArgumentType(method, 2, type, sizeof(type));
    return type[0] != '\0' && strchr("cCsSiIlLqQfdB", type[0]) != NULL;
}

// Whether the array's own observer registration is the one NSArray has, which refuses
static BOOL NSKVOBinderIsPlainArray(NSArray *array) {
    SEL observe = @selector(addObserver:forKeyPath:options:context:);
    return class_getMethodImplementation(object_getClass(array), observe) ==
           class_getMethodImplementation([NSArray class], observe);
}

@implementation _NSKVOBinder

- (void) dealloc {
    [self stopObservingChanges];
    [_observedKeyPath release];
    [_elementKeyPath release];
    [_observedElements release];
    [super dealloc];
}

// Foundation cannot observe a key path that runs through a plain NSArray: the array would have to be observed by
// key path, and NSArray refuses that. Such a path, like "items.title" on a model whose items property is an
// NSArray, is observed as the path to the array on the destination plus the rest of the path on each element.
// While a step of the path is nil the path up to it is observed, so the decision is made again when it changes.
// Arrays that observe themselves, like a controller's arrangedObjects, and collection operator paths are left to
// Foundation. Returns the path to observe on the destination.
- (NSString *) _destinationObservationPath: (NSString **) elementKeyPath byParts: (BOOL *) byParts {
    NSArray *parts = [_keyPath componentsSeparatedByString: @"."];
    *elementKeyPath = nil;
    *byParts = NO;
    for (NSUInteger i = 1; i < [parts count]; i++) {
        if ([[parts objectAtIndex: i] hasPrefix: @"@"])
            return _keyPath;
        NSString *prefix = [[parts subarrayWithRange: NSMakeRange(0, i)] componentsJoinedByString: @"."];
        id value = nil;
        @try {
            value = [_destination valueForKeyPath: prefix];
        } @catch (id ex) {
            return _keyPath;
        }
        if (value == nil) {
            *byParts = YES;
            return prefix;
        }
        if (![value isKindOfClass: [NSArray class]])
            continue;
        if (!NSKVOBinderIsPlainArray(value))
            return _keyPath;
        *byParts = YES;
        *elementKeyPath = [[parts subarrayWithRange: NSMakeRange(i, [parts count] - i)]
                componentsJoinedByString: @"."];
        return prefix;
    }
    return _keyPath;
}

- (void) _startDestinationObservation {
    NSString *elementKeyPath = nil;
    BOOL byParts = NO;
    NSString *path = [self _destinationObservationPath: &elementKeyPath byParts: &byParts];

    [_destination addObserver: self forKeyPath: path options: 0 context: &NSKVOBinderChangeContext];
    _observedKeyPath = [path copy];
    _observesByParts = byParts;
    if (elementKeyPath == nil)
        return;
    _elementKeyPath = [elementKeyPath copy];
    @try {
        _observedElements = [[_destination valueForKeyPath: path] copy];
        [_observedElements addObserver: self
                    toObjectsAtIndexes: [NSIndexSet indexSetWithIndexesInRange: NSMakeRange(
                                                                                         0, [_observedElements count])]
                            forKeyPath: _elementKeyPath
                               options: 0
                               context: &NSKVOBinderElementContext];
    } @catch (id ex) {
        [self _stopDestinationObservation];
        @throw;
    }
}

- (void) _stopDestinationObservation {
    if (_observedKeyPath == nil)
        return;
    @try {
        if (_observedElements != nil)
            [_observedElements removeObserver: self
                         fromObjectsAtIndexes: [NSIndexSet indexSetWithIndexesInRange: NSMakeRange(
                                                                                            0, [_observedElements count])]
                                   forKeyPath: _elementKeyPath];
    } @catch (id ex) {
        NSLog(@"stopObservingChanges %@", ex);
    }
    @try {
        [_destination removeObserver: self forKeyPath: _observedKeyPath];
    } @catch (id ex) {
        NSLog(@"stopObservingChanges %@", ex);
    }
    [_observedKeyPath release];
    [_elementKeyPath release];
    [_observedElements release];
    _observedKeyPath = _elementKeyPath = nil;
    _observedElements = nil;
    _observesByParts = NO;
}

- (void) startObservingChanges {
    if (!_isObserving) {
        BOOL sourceStarted = NO;
        @try {
            NSBindingDebugLog(kNSBindingDebugLogLevel2,
                              @"start observing binding between %@.%@ alias %@ "
                              @"and %@.%@ (%@)",
                              [_source className], _binding, _bindingPath,
                              [_destination className], _keyPath, self);
            [super startObservingChanges];
            sourceStarted = YES;
            [self _startDestinationObservation];
            _isObserving = YES;
        } @catch (id ex) {
            NSLog(@"startObservingChanges %@", ex);
            // The source stays observed, as it always did when the destination could not be observed, so that
            // edits are still written back; the binding is then observing and unbinding removes that.
            _isObserving = sourceStarted;
        }
    }
}

- (void) stopObservingChanges {
    @try {
        if (_isObserving) {
            NSBindingDebugLog(kNSBindingDebugLogLevel2,
                              @"stop observing binding between %@.%@ alias %@ "
                              @"and %@.%@ (%@)",
                              [_source className], _binding, _bindingPath,
                              [_destination className], _keyPath, self);
            if (_sourceSuspendDepth == 0)
                [super stopObservingChanges];
            _sourceSuspendDepth = 0;
            [self _stopDestinationObservation];
            _isObserving = NO;
        }
    } @catch (id ex) {
        NSLog(@"stopObservingChanges %@", ex);
    }
}

// Suspensions nest: the write into the source can change the destination
// synchronously, and the binder then writes the source again inside the first
// write. Only the outermost resume observes the source again.
- (void) suspendSourceObservation {
    if (!_isObserving)
        return;
    @try {
        if (_sourceSuspendDepth == 0)
            [super stopObservingChanges];
        _sourceSuspendDepth++;
    } @catch (id ex) {
        NSLog(@"suspendSourceObservation %@", ex);
    }
}

- (void) resumeSourceObservation {
    if (_sourceSuspendDepth == 0)
        return;
    @try {
        if (--_sourceSuspendDepth == 0)
            [super startObservingChanges];
    } @catch (id ex) {
        NSLog(@"resumeSourceObservation %@", ex);
    }
}

NSString *NSFormatDisplayPattern(NSString *pattern, id *values,
                                 NSUInteger valueCount)
{
    NSInteger i, length = [pattern length];
    NSUInteger valueIndex = 0;
    unichar buffer[length];
    NSInteger resultCount = 0, resultCapacity = 256;
    unichar *result = NSZoneMalloc(NULL, sizeof(unichar) * resultCapacity);
    enum {
        STATE_NONE,
        STATE_PERCENT,
        STATE_OPEN_BRACE,
        STATE_CLOSE_BRACE,
    } state = STATE_NONE;

    [pattern getCharacters: buffer];
    for (i = 0; i < length; i++) {
        unichar code = buffer[i];
        BOOL append = NO;

        switch (state) {

        case STATE_NONE:
            if (code == '%') {
                valueIndex = 0;
                state = STATE_PERCENT;
            } else
                append = YES;
            break;

        case STATE_PERCENT:
            if (code == '{')
                state = STATE_OPEN_BRACE;
            else {
                append = YES;
                state = STATE_NONE;
            }
            break;

        case STATE_OPEN_BRACE:
            if (code == '}')
                state = STATE_CLOSE_BRACE;

            if (code >= '0' && code <= '9') {
                valueIndex *= 10;
                valueIndex += (code - '0');
            }
            break;

        case STATE_CLOSE_BRACE:
            valueIndex--;
            if (code == '@') {
                NSString *string = (valueIndex < valueCount)
                                           ? [values[valueIndex] description]
                                           : @"";
                NSInteger s, stringLength = [string length];

                while (resultCount + stringLength >= resultCapacity) {
                    resultCapacity *= 2;
                    result = NSZoneRealloc(NULL, result,
                                           sizeof(unichar) * resultCapacity);
                }
                [string getCharacters: result + resultCount];
                resultCount += stringLength;
            }
            state = STATE_NONE;
            break;
        }

        if (append) {
            if (resultCount + 1 >= resultCapacity) {
                resultCapacity *= 2;
                result = NSZoneRealloc(NULL, result,
                                       sizeof(unichar) * resultCapacity);
            }
            result[resultCount++] = code;
        }
    }
    NSString *display = [NSString stringWithCharacters: result
                                                length: resultCount];
    NSZoneFree(NULL, result);

    return display;
}

- (void) writeDestinationToSource {
    NSArray *peersIncludingSelf = [self peerBinders];
    NSInteger i, count = (peersIncludingSelf == nil)
                                 ? 1
                                 : [peersIncludingSelf count];
    id allBinders[count];
    id allValues[count];
    BOOL isEditable = YES;
    BOOL containsPlaceholder = NO;

    if (count > 1)
        peersIncludingSelf = [peersIncludingSelf
                sortedArrayUsingSelector: @selector(compare:)];

    if (peersIncludingSelf == nil)
        allBinders[0] = self;
    else
        [peersIncludingSelf getObjects: allBinders];

    for (i = 0; i < count; i++) {
        _NSBinder *binder = allBinders[i];
        id dstValue = [[binder destination] valueForKeyPath: [binder keyPath]];
        BOOL isPlaceholder = NO;

        if (dstValue == NSMultipleValuesMarker) {
            dstValue = [binder multipleValuesPlaceholder];

            if (![binder allowsEditingMultipleValues])
                isEditable = NO;
            containsPlaceholder = isPlaceholder = YES;
        } else if (dstValue == NSNoSelectionMarker) {
            dstValue = [binder noSelectionPlaceholder];
            isEditable = NO;
            containsPlaceholder = isPlaceholder = YES;
        } else if (!dstValue || dstValue == [NSNull null]) {
            if ((dstValue = [binder nullPlaceholder]) != nil)
                containsPlaceholder = isPlaceholder = YES;
        }

        if (!isPlaceholder)
            dstValue = [binder transformedObject: dstValue];

        allValues[i] = dstValue;
    }

    NSString *pattern = [[allBinders[0] options]
            objectForKey: NSDisplayPatternBindingOption];
    id value;

    if (pattern != nil) {
        value = NSFormatDisplayPattern(pattern, allValues, count);
    } else if (count == 1) {
        value = allValues[0];
    } else {
        if ([allValues[count - 1] isKindOfClass: [NSNumber class]]) {
            BOOL ret;
            // "hidden" property value is a OR of all binders values
            // Other properties values are a AND of all binders values
            if ([_binding isEqual: @"hidden"]) {
                ret = NO;
                for (i = 0; i < count; i++) {
                    id value = allValues[i];
                    if ([value respondsToSelector: @selector(boolValue)])
                        ret |= [value boolValue];
                    else
                        ret = YES;
                }
            } else {
                ret = YES;
                for (i = 0; i < count; i++) {
                    id value = allValues[i];
                    if ([value respondsToSelector: @selector(boolValue)])
                        ret &= [value boolValue];
                    else
                        ret = NO;
                }
            }
            value = [NSNumber numberWithBool: ret];
        } else {
            value = allValues[0];
        }
    }

    // Somewhere in the binding logic it generates a proper instance for the
    // formatter if there isn't one More binding logic needs to be moved into
    // the view per the KVB doc.s
    if ([_source isKindOfClass: [NSControl class]]) {
        NSFormatter *formatter = [(NSControl *) _source formatter];

        if ([formatter isKindOfClass: [NSDateFormatter class]]) {
            if (value != nil && ![value isKindOfClass: [NSDate class]])
                value = [NSDate dateWithTimeIntervalSinceReferenceDate: 0];
        }
    }

    BOOL isValidKeyPath = YES;
    id currentValue = nil;
    id bindingPath =
            [allBinders[0] bindingPath]; // We want the real one - not "xxxx2"
                                         // fake path from non-main peers
    // Like Cocoa, nil bound to a scalar property such as hidden or enabled
    // means NO (0); -setNilValueForKey: would raise.
    if (value == nil && NSKVOBinderKeyIsScalar(_source, bindingPath))
        value = [NSNumber numberWithBool: NO];

    @try {
        currentValue = [_source valueForKeyPath: bindingPath];
    } @catch (id ex) {
        // This might be a "set-only" binding, like valuePath for image views -
        // in these cases, there is nothing to compare to
        isValidKeyPath = NO;
    }

    if (isValidKeyPath == NO ||
        (currentValue != value && [currentValue isEqual: value] == NO)) {
        // Only update the source if the value is actually different
        NSBindingDebugLog(kNSBindingDebugLogLevel2,
                          @"setting value: %@ on _source: %@ forKeyPath: %@",
                          value, _source, bindingPath);
        for (int i = 0; i < count; ++i) {
            [allBinders[i] suspendSourceObservation];
        }
        @try {
            [_source setValue: value forKeyPath: bindingPath];
        } @catch (id ex) {
            if ([self raisesForNotApplicableKeys]) {
                for (int i = 0; i < count; ++i) {
                    [allBinders[i] resumeSourceObservation];
                }
                [ex raise];
            }
        }
        for (int i = 0; i < count; ++i) {
            [allBinders[i] resumeSourceObservation];
        }

    } else {
        NSBindingDebugLog(
                kNSBindingDebugLogLevel2,
                @"skipping setting value on _source: %@ forKeyPath: %@",
                _source, bindingPath);
    }

    if ([self conditionallySetsEditable])
        [_source setEditable: isEditable];
    if ([self conditionallySetsEnabled])
        [_source setEnabled: isEditable];

    if (containsPlaceholder &&
        [_source respondsToSelector: @selector(_setCurrentValueIsPlaceholder:)])
        [_source _setCurrentValueIsPlaceholder: YES];
}

- (void) syncUp {
    [self writeDestinationToSource];
}

- (void) observeValueForKeyPath: (NSString *) kp
                       ofObject: (id) object
                         change: (NSDictionary *) change
                        context: (void *) context
{
    NSBindingDebugLog(
            kNSBindingDebugLogLevel1,
            @"keyPath: %@\n   object: %@\n   change: %@\n    context: %p", kp,
            object, change, context);

    // We want changes to propogate one way so we stop observing for both our
    // handling and super's, otherwise our change will generate a change for the
    // super's observation and it will write a value back the value we just got
    // here which causes a problem for read only values If this isn't how it's
    // supposed to be, there must be some other logic which prevents writing
    // back values which are read only

    if (context == &NSKVOBinderChangeContext || context == &NSKVOBinderElementContext) {
        // The elements to observe change with the array. The source stays observed: only the destination's part
        // is renewed, before the write, so that a change the write makes to the destination is seen.
        if (context == &NSKVOBinderChangeContext && _observesByParts) {
            @try {
                [self _stopDestinationObservation];
                [self _startDestinationObservation];
            } @catch (id ex) {
                NSLog(@"startObservingChanges %@", ex);
            }
        }
        [self writeDestinationToSource];
    } else {
        NSBindingDebugLog(kNSBindingDebugLogLevel3, @"punting to super");
        [super observeValueForKeyPath: kp
                             ofObject: object
                               change: change
                              context: context];
    }
}

- (void) bind {
    NSBindingDebugLog(kNSBindingDebugLogLevel1,
                      @"bind event from %@.%@ to %@.%@ alias %@ (%@)",
                      [_destination className], _keyPath, [_source className],
                      _binding, _bindingPath, self);
    [self syncUp];
    [self startObservingChanges];
}

- (void) unbind {
    NSBindingDebugLog(kNSBindingDebugLogLevel1, @"alias: %@ (%@)", _bindingPath,
                      self);
    [self stopObservingChanges];
}

@end
