#import "NSIBUserDefinedRuntimeAttributesConnector.h"
#import <AppKit/NSRaise.h>

@implementation NSIBUserDefinedRuntimeAttributesConnector

- (id) initWithCoder: (NSCoder *) decoder {
    _object = [[decoder decodeObjectForKey: @"NSObject"] retain];
    _keyPaths =
            [[[decoder decodeObjectForKey: @"NSKeyPaths"] mutableCopy] retain];
    _values = [[[decoder decodeObjectForKey: @"NSValues"] mutableCopy] retain];
    return self;
}

- (void) encodeWithCoder: (NSCoder *) coder {
    [coder encodeObject: _object forKey: @"NSObject"];
    [coder encodeObject: _keyPaths forKey: @"NSKeyPaths"];
    [coder encodeObject: _values forKey: @"NSValues"];
}

- (void) dealloc {
    [_object release];
    [_keyPaths release];
    [_values release];
    [super dealloc];
}

- (void) establishConnection {
    NSNull *nullValue = [NSNull null];
    for (NSUInteger i = 0; i < [_values count]; i++) {
        id value = [_values objectAtIndex: i];
        if (value == nullValue)
            value = nil;
        [_object setValue: value forKeyPath: [_keyPaths objectAtIndex: i]];
    }
}

- (void) replaceObject: (id) original withObject: (id) replacement {
    if (_object == original)
        [self setObject: replacement];
    for (int i = 0; i < [_values count]; i++) {
        if ([_values objectAtIndex: i] == original)
            [_values replaceObjectAtIndex: i withObject: replacement];
    }
}

- (void) setLabel: (NSString *) label {
    [_keyPaths replaceObjectAtIndex: 0 withObject: label];
}
- (NSString *) label {
    return [_keyPaths objectAtIndex: 0];
}

- (void) setDestination: (id) destination {
    [_values setObject: destination atIndexedSubscript: 0];
}
- (id) destination {
    return [_values objectAtIndex: 0];
}

- (void) setSource: (id) source {
    source = [source retain];
    [_object release];
    _object = source;
}
- (id) source {
    return _object;
}

- (void) setObject: (id) object {
    object = [object retain];
    [_object release];
    _object = object;
}
- (id) object {
    return _object;
}

- (void) setValues: (NSArray *) values {
    NSMutableArray *values2 = [[values mutableCopy] retain];
    [_values release];
    _values = values2;
}
- (NSArray *) values {
    return _values;
}

- (void) setKeyPaths: (NSArray *) paths {
    NSMutableArray *paths2 = [[paths mutableCopy] retain];
    [_keyPaths release];
    _keyPaths = paths2;
}
- (NSArray *) keyPaths {
    return _keyPaths;
}

@end
