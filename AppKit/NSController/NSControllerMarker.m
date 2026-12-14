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

#import <AppKit/NSController.h>
#import <AppKit/NSKeyValueBinding.h>
#import <Foundation/NSDictionary.h>
#import <Foundation/NSNull.h>
#import <Foundation/NSValue.h>
#import <objc/runtime.h>

id NSNoSelectionMarker;
id NSMultipleValuesMarker;
id NSNotApplicableMarker;

BOOL NSIsControllerMarker(id object) {
    return object != nil && (object == NSNoSelectionMarker ||
            object == NSMultipleValuesMarker || object == NSNotApplicableMarker);
}

static NSMutableDictionary *defaultPlaceholders;

static NSArray *placeholderKey(Class objectClass, NSBindingSelectionMarker *marker,
                               NSBindingName binding) {
    return @[[NSValue valueWithPointer: objectClass], (id) marker ?: [NSNull null], binding];
}

@interface NSBindingSelectionMarker ()
- (instancetype) _initMarker;
@end

@implementation NSBindingSelectionMarker

- (instancetype) _initMarker {
    return [super init];
}

+ (NSBindingSelectionMarker *) noSelectionMarker {
    return NSNoSelectionMarker;
}

+ (NSBindingSelectionMarker *) multipleValuesSelectionMarker {
    return NSMultipleValuesMarker;
}

+ (NSBindingSelectionMarker *) notApplicableSelectionMarker {
    return NSNotApplicableMarker;
}

+ (void) setDefaultPlaceholder: (id) placeholder forMarker: (NSBindingSelectionMarker *) marker
                        onClass: (Class) objectClass withBinding: (NSBindingName) binding {
    if (!objectClass || !binding)
        return;

    NSBindingName keyBinding = [[binding copy] autorelease];
    NSArray *key = placeholderKey(objectClass, marker, keyBinding);
    @synchronized([NSBindingSelectionMarker class]) {
        if (placeholder) {
            if (!defaultPlaceholders)
                defaultPlaceholders = [[NSMutableDictionary alloc] init];
            [defaultPlaceholders setObject: placeholder forKey: key];
        } else {
            [defaultPlaceholders removeObjectForKey: key];
        }
    }
}

+ (id) defaultPlaceholderForMarker: (NSBindingSelectionMarker *) marker
                             onClass: (Class) objectClass withBinding: (NSBindingName) binding {
    if (!binding)
        return nil;

    @synchronized([NSBindingSelectionMarker class]) {
        for (Class current = objectClass; current; current = class_getSuperclass(current)) {
            id value = [defaultPlaceholders objectForKey: placeholderKey(current, marker, binding)];
            if (value)
                return [[value retain] autorelease];
        }
    }
    return nil;
}

- (id) copyWithZone: (NSZone *) zone {
    return [self retain];
}

@end

@interface _NSStateMarker : NSBindingSelectionMarker {
    NSString *_name;
}
- (instancetype) initWithName: (NSString *) name;
@end

@implementation _NSStateMarker

+ (void) load {
    NSNoSelectionMarker = [[self alloc] initWithName: @"<NO SELECTION MARKER>"];
    NSMultipleValuesMarker = [[self alloc] initWithName: @"<MULTIPLE VALUES MARKER>"];
    NSNotApplicableMarker = [[self alloc] initWithName: @"<NOT APPLICABLE MARKER>"];
}

- (instancetype) initWithName: (NSString *) name {
    if ((self = [super _initMarker]) != nil)
        _name = [name copy];
    return self;
}

- (void) dealloc {
    [_name release];
    [super dealloc];
}

- (NSString *) description {
    return _name;
}

- (NSString *) debugDescription {
    return _name;
}

- (id) valueForKey: (NSString *) key {
    return self;
}

@end
