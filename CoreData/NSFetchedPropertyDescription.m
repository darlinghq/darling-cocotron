/* Copyright (c) 2008 Dan Knapp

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
#import <CoreData/NSFetchedPropertyDescription.h>
#import <CoreData/NSFetchRequest.h>
#import <Foundation/NSCoder.h>
#import <Foundation/NSObjCRuntime.h>
#import "NSPropertyDescription-Private.h"

@implementation NSFetchedPropertyDescription

- (void) dealloc {
    [_fetchRequest release];
    [super dealloc];
}

// The key under which the keyed archives of models hold the request, as read from one made on macOS 26.7.3.
// Test: tests/coredata-fetched-property.m
- initWithCoder: (NSCoder *) coder {
    [super initWithCoder: coder];
    _fetchRequest = [[coder decodeObjectForKey: @"NSFetchRequest"] retain];
    if (_fetchRequest == nil)
        NSLog(@"CoreData: warning: the fetched property %@ was decoded without a fetch request", [self name]);
    return self;
}

- (void) encodeWithCoder: (NSCoder *) coder {
    [self _encodePropertyWithCoder: coder];
    [coder encodeObject: _fetchRequest forKey: @"NSFetchRequest"];
}

- (id) copyWithZone: (NSZone *) zone {
    NSFetchedPropertyDescription *copy = [super copyWithZone: zone];
    if (copy)
        copy->_fetchRequest = [_fetchRequest copyWithZone: zone];
    return copy;
}

// The request is shared with the original: what is changed in it shows in both.
- (void)_takeValuesFrom:(NSPropertyDescription *)property {
    [super _takeValuesFrom: property];
    NSFetchRequest *request = [[(NSFetchedPropertyDescription *) property fetchRequest] retain];
    [_fetchRequest release];
    _fetchRequest = request;
}

- (NSFetchRequest *) fetchRequest {
    return _fetchRequest;
}

- (void) setFetchRequest: (NSFetchRequest *) value {
    value = [value copy];
    [_fetchRequest release];
    _fetchRequest = value;
}

@end
