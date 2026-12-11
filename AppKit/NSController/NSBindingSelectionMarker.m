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

// Public SDK header NSKeyValueBinding.h:23-34. QUIRK: the header does not say how the placeholder table is keyed,
// so a placeholder is stored per exact class and binding name (no superclass lookup), with marker nil as its own slot.
// -description and valueForKey: are ours: the former names the marker, the latter keeps a key path through a marker
// answering the marker (as the earlier string-based marker did).
// Test: tests/appkit-binding-selection-marker.m
@implementation NSBindingSelectionMarker {
    NSString *_name;
}

static NSBindingSelectionMarker *markers[3];
static NSMutableDictionary *placeholders;

static NSString *const markerNames[3] = {@"NSMultipleValuesMarker", @"NSNoSelectionMarker", @"NSNotApplicableMarker"};

- (instancetype) initWithName: (NSString *) name {
    if ((self = [super init]) != nil) {
        _name = [name copy];
    }
    return self;
}

+ (NSBindingSelectionMarker *) markerAtIndex: (NSUInteger) index {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        for (NSUInteger i = 0; i < 3; i++)
            markers[i] = [[NSBindingSelectionMarker alloc] initWithName: markerNames[i]];
        placeholders = [[NSMutableDictionary alloc] init];
    });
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
    NSString *key = [self placeholderKeyForMarker: marker onClass: objectClass withBinding: binding];

    @synchronized(placeholders) {
        return [[[placeholders objectForKey: key] retain] autorelease];
    }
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
