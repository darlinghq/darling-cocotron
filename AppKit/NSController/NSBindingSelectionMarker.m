/* Copyright (c) 2009 Johannes Fortmann

 Permission is hereby granted, free of charge, to any person obtaining a copy of
 this software and associated documentation files (the "Software"), to deal in
 the Software without restriction, including without limitation the rights to
 use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies
 of the Software, and to permit persons to whom the Software is furnished to do
 so, subject to the following conditions:

 The above copyright notice and this permission notice shall be included in all
 copies or substantial portions of the Software.

 THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
 IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
 FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
 AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
 LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
 OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
 SOFTWARE. */

#import <AppKit/NSKeyValueBinding.h>
#import <AppKit/NSController.h>
#import <AppKit/NSRaise.h>
#import <objc/runtime.h>

// Public SDK header NSKeyValueBinding.h:23-34. The placeholder table is keyed by marker (nil is the null placeholder),
// class and binding name. Black-box probes on macOS 26.7.3 (tier 2): a lookup for a class that has no entry of its own
// answers the entry of its nearest superclass; a nil binding name or a Nil class answers nil; a table entry for
// NSTextField / NSValueBinding exists from the start ("Multiple Values", "No Selection", "Not Applicable"), none for
// NSControl; a marker that is not one of the shared ones raises NSInvalidArgumentException; -description names the
// marker as "<MULTIPLE VALUES MARKER>", "<NO SELECTION MARKER>" and "<NOT APPLICABLE MARKER>"; valueForKey: answers the
// marker (a key path through a marker stays the marker).
// Test: tests/appkit-binding-selection-marker.m
@implementation NSBindingSelectionMarker {
    NSString *_name;
}

static NSBindingSelectionMarker *markers[3];
static NSMutableDictionary *placeholders;

static NSString *const markerNames[3] = {@"<MULTIPLE VALUES MARKER>", @"<NO SELECTION MARKER>", @"<NOT APPLICABLE MARKER>"};

- (instancetype) initWithName: (NSString *) name {
    if ((self = [super init]) != nil) {
        _name = [name copy];
    }
    return self;
}

// The ppc slice has no Blocks, so no dispatch_once: the markers and the table are made under a lock.
+ (NSBindingSelectionMarker *) markerAtIndex: (NSUInteger) index {
    @synchronized([NSBindingSelectionMarker class]) {
        if (placeholders == nil) {
            for (NSUInteger i = 0; i < 3; i++)
                markers[i] = [[NSBindingSelectionMarker alloc] initWithName: markerNames[i]];
            placeholders = [[NSMutableDictionary alloc] init];
            // The built-in entries are keyed by class name: this runs from +load, before NSTextField need be set up.
            NSArray *builtin = [NSArray arrayWithObjects: @"Multiple Values", @"No Selection", @"Not Applicable", nil];
            for (NSUInteger i = 0; i < 3; i++)
                [placeholders setObject: [builtin objectAtIndex: i]
                                 forKey: [NSString stringWithFormat: @"%lu|NSTextField|%@", (unsigned long) (i + 1), NSValueBinding]];
        }
    }
    return markers[index];
}

+ (void) load {
    NSMultipleValuesMarker = [self multipleValuesSelectionMarker];
    NSNoSelectionMarker = [self noSelectionMarker];
    NSNotApplicableMarker = [self notApplicableSelectionMarker];
}

+ (NSBindingSelectionMarker *) multipleValuesSelectionMarker {
    return [self markerAtIndex: 0];
}

+ (NSBindingSelectionMarker *) noSelectionMarker {
    return [self markerAtIndex: 1];
}

+ (NSBindingSelectionMarker *) notApplicableSelectionMarker {
    return [self markerAtIndex: 2];
}

+ (NSString *) placeholderKeyForMarker: (NSBindingSelectionMarker *) marker
                               onClass: (Class) objectClass
                           withBinding: (NSBindingName) binding {
    NSUInteger slot = 0;

    if (marker != nil) {
        for (NSUInteger i = 0; i < 3; i++) {
            if (marker == [self markerAtIndex: i])
                slot = i + 1;
        }
        if (slot == 0)
            [NSException raise: NSInvalidArgumentException
                        format: @"marker must be nil or one of the shared selection markers, got %@", marker];
    }
    if (objectClass == Nil || binding == nil)
        [NSException raise: NSInvalidArgumentException format: @"a placeholder needs a class and a binding"];
    return [NSString stringWithFormat: @"%lu|%@|%@", (unsigned long) slot, NSStringFromClass(objectClass), binding];
}

+ (void) setDefaultPlaceholder: (id) placeholder
                     forMarker: (NSBindingSelectionMarker *) marker
                       onClass: (Class) objectClass
                   withBinding: (NSBindingName) binding {
    NSString *key = [self placeholderKeyForMarker: marker onClass: objectClass withBinding: binding];

    @synchronized(placeholders) {
        if (placeholder == nil)
            [placeholders removeObjectForKey: key];
        else
            [placeholders setObject: placeholder forKey: key];
    }
}

+ (id) defaultPlaceholderForMarker: (NSBindingSelectionMarker *) marker
                           onClass: (Class) objectClass
                       withBinding: (NSBindingName) binding {
    if (objectClass == Nil || binding == nil)
        return nil;
    for (Class cls = objectClass; cls != Nil; cls = class_getSuperclass(cls)) {
        NSString *key = [self placeholderKeyForMarker: marker onClass: cls withBinding: binding];

        @synchronized(placeholders) {
            id found = [placeholders objectForKey: key];

            if (found != nil)
                return [[found retain] autorelease];
        }
    }
    return nil;
}

- (id) copyWithZone: (NSZone *) zone {
    return [self retain];
}

- (NSString *) description {
    return _name;
}

- (id) valueForKey: (NSString *) key {
    return self;
}
@end
