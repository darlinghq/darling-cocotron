/* Copyright (c) 2008 Johannes Fortmann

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

#import <AppKit/NSDictionaryController.h>
#import <Foundation/NSArray.h>
#import <Foundation/NSBundle.h>
#import <Foundation/NSOrderedSet.h>
#import <Foundation/NSSet.h>
#import <Foundation/NSDictionary.h>
#import <Foundation/NSException.h>
#import <Foundation/NSKeyedArchiver.h>
#import <Foundation/NSSortDescriptor.h>
#import <Foundation/NSString.h>

@interface NSDictionaryController (KeyValuePairs)
- (NSString *) _localizedNameForKey: (NSString *) key;
- (NSString *) _keyForLocalizedName: (NSString *) name;
- (NSString *) _unusedKey;
@end

@interface NSDictionaryControllerKeyValuePair ()
- (void) _attachToController: (NSDictionaryController *) controller dictionary: (NSDictionary *) dictionary
          explicitlyIncluded: (BOOL) included;
- (void) _detach;
- (void) _setLocalizedName: (NSString *) name;
@end

// The copy of an immutable dictionary is the dictionary itself.
static BOOL dictionaryIsMutable(id dictionary) {
    if (![dictionary isKindOfClass: [NSMutableDictionary class]])
        return NO;
    id copy = [dictionary copy];
    BOOL isMutable = copy != dictionary;
    [copy release];
    return isMutable;
}

@implementation NSDictionaryControllerKeyValuePair

@synthesize key = _key;
@synthesize localizedKey = _localizedKey;
@synthesize explicitlyIncluded = _explicitlyIncluded;

- (void) _attachToController: (NSDictionaryController *) controller dictionary: (NSDictionary *) dictionary
          explicitlyIncluded: (BOOL) included {
    [dictionary retain];
    [_dictionary release];
    _dictionary = dictionary;
    _controller = controller;
    _explicitlyIncluded = included;
    [_value release];
    _value = nil;
}

// A program can keep a pair that the controller no longer shows. It keeps its key and value.
- (void) _detach {
    id value = [[self value] retain];
    [_value release];
    _value = value;
    [_dictionary release];
    _dictionary = nil;
    _controller = nil;
}

- (id) value {
    return _dictionary != nil && _key != nil ? [_dictionary objectForKey: _key] : _value;
}

- (void) setValue: (id) value {
    if (_dictionary == nil) {
        [value retain];
        [_value release];
        _value = value;
    } else if (dictionaryIsMutable(_dictionary) && _key != nil) {
        NSMutableDictionary *dictionary = (NSMutableDictionary *) _dictionary;
        if (value != nil)
            [dictionary setObject: value forKey: _key];
        else
            [dictionary removeObjectForKey: _key];
    }
}

// QUIRK: a pair of the controller moves its value to the new key. If the dictionary has that key already, the pair gets an unused
// one made from the controller's initialKey, and nil changes nothing. Not documented. Evidence: black-box observation on macOS
// 26.7.3 and 10.14.4 (tier 2). Test: tests/appkit-dictionary-controller-pairs.m
- (void) setKey: (NSString *) key {
    if (key == _key || [_key isEqual: key])
        return;
    if (_dictionary != nil) {
        if (key == nil || !dictionaryIsMutable(_dictionary))
            return;
        NSMutableDictionary *dictionary = (NSMutableDictionary *) _dictionary;
        if ([dictionary objectForKey: key] != nil)
            key = [_controller _unusedKey];
        id value = [[self value] retain];
        if (value != nil) {
            [dictionary setObject: value forKey: key];
            [dictionary removeObjectForKey: _key];
        }
        [value release];
    }
    NSString *copy = [key copy];
    [_key release];
    _key = copy;
    if (_controller != nil) {
        [self willChangeValueForKey: @"localizedKey"];
        [self _setLocalizedName: [_controller _localizedNameForKey: _key]];
        [self didChangeValueForKey: @"localizedKey"];
    }
}

- (NSString *) localizedKey {
    return [[_localizedKey retain] autorelease];
}

// QUIRK: the localized name of another key renames a pair of the controller, unless the dictionary has that key already. Evidence
// and test as above.
- (void) setLocalizedKey: (NSString *) name {
    if (_controller == nil) {
        [self _setLocalizedName: name];
        return;
    }
    if (name == nil || [name isEqual: _localizedKey])
        return;
    NSString *key = [_controller _keyForLocalizedName: name];
    if ([_dictionary objectForKey: key] == nil)
        [self setKey: key];
}

- (void) _setLocalizedName: (NSString *) name {
    NSString *copy = [name copy];
    [_localizedKey release];
    _localizedKey = copy;
}

- (void) dealloc {
    [_key release];
    [_localizedKey release];
    [_value release];
    [_dictionary release];
    [super dealloc];
}
@end

@interface NSDictionaryController ()
- (void) _rebuildPairs;
- (void) _detachPairs;
@end

@implementation NSDictionaryController

- init {
    [super init];
    // NSDictionaryController has a default sort descriptor, NSArrayController
    // does not
    [self setSortDescriptors:
                    [NSArray arrayWithObject:
                                     [NSSortDescriptor
                                             sortDescriptorWithKey: @"key"
                                                         ascending: YES]]];
    _initialKey = @"key";
    _initialValue = @"value";
    return self;
}

- initWithCoder: (NSCoder *) coder {
    if ([super initWithCoder: coder] == nil)
        return nil;

    if (![coder allowsKeyedCoding]) {
        // Initial key and value, a byte (it sets the deep-copies-values flag, which is not
        // supported here), then the included keys, the excluded keys, the name of the
        // strings file for localized keys and the localized key dictionary. The last two
        // are not kept.
        char deepCopiesValues;
        id initialKey = [[coder decodeObject] retain];
        id initialValue = [[coder decodeObject] retain];
        [coder decodeValuesOfObjCTypes: "c", &deepCopiesValues];
        _includedKeys = [[coder decodeObject] retain];
        _excludedKeys = [[coder decodeObject] retain];
        _localizedKeyTable = [[coder decodeObject] copy];
        _localizedKeyDictionary = [[coder decodeObject] copy];

        [self setSortDescriptors:
                        [NSArray arrayWithObject:
                                         [NSSortDescriptor
                                                 sortDescriptorWithKey: @"key"
                                                             ascending: YES]]];
        _initialKey = [initialKey isKindOfClass: [NSString class]] ? initialKey : (id) [@"key" retain];
        _initialValue = initialValue != nil ? initialValue : [@"value" retain];
        return self;
    }

    _localizedKeyTable = [[coder decodeObjectForKey: @"NSLocalizedKeyTable"] copy];
    _localizedKeyDictionary = [[coder decodeObjectForKey: @"NSLocalizedKeyDictionary"] copy];
    _includedKeys = [[coder decodeObjectForKey: @"NSIncludedKeys"] retain];
    _excludedKeys = [[coder decodeObjectForKey: @"NSExcludedKeys"] retain];
    [self setSortDescriptors:
                    [NSArray arrayWithObject:
                                     [NSSortDescriptor
                                             sortDescriptorWithKey: @"key"
                                                         ascending: YES]]];
    _initialKey = [([coder decodeObjectForKey: @"NSInitialKey"] ?: @"key") copy];
    _initialValue = [([coder decodeObjectForKey: @"NSInitialValue"] ?: @"value") retain];

    return self;
}

- (void) encodeWithCoder: (NSCoder *) coder {
    [super encodeWithCoder: coder];
    if ([coder allowsKeyedCoding]) {
        [coder encodeObject: _initialKey forKey: @"NSInitialKey"];
        [coder encodeObject: _initialValue forKey: @"NSInitialValue"];
        [coder encodeObject: _includedKeys forKey: @"NSIncludedKeys"];
        [coder encodeObject: _excludedKeys forKey: @"NSExcludedKeys"];
        [coder encodeObject: _localizedKeyDictionary forKey: @"NSLocalizedKeyDictionary"];
        [coder encodeObject: _localizedKeyTable forKey: @"NSLocalizedKeyTable"];
    }
}

- (void) dealloc {
    [self _detachPairs];
    [_contentDictionary release];
    [_localizedKeyDictionary release];
    [_localizedKeyTable release];
    [_includedKeys release];
    [_excludedKeys release];
    [_initialKey release];
    [_initialValue release];
    [super dealloc];
}

- (void) prepareContent {
    // do nothing ?
}

- (id) contentDictionary {
    return _contentDictionary;
}

- (void) setContent: (id) value {
    if (value == _contentDictionary)
        return;
    NSDictionary *dictionary = [value isKindOfClass: [NSDictionary class]] ? [value retain] : nil;
    [_contentDictionary release];
    _contentDictionary = dictionary;
    [self _rebuildPairs];
}

- (void) _setContentDictionary: value {
    [self setContent: value];
}

- (NSString *) _localizedNameForKey: (NSString *) key {
    NSString *localized = [_localizedKeyDictionary objectForKey: key];
    if (localized == nil && _localizedKeyTable != nil)
        localized = [[NSBundle mainBundle] localizedStringForKey: key value: key table: _localizedKeyTable];
    return localized ?: key;
}

- (NSString *) _keyForLocalizedName: (NSString *) name {
    NSArray *keys = [_localizedKeyDictionary allKeysForObject: name];
    // GUESS: a name without an entry is the key itself.
    return [keys count] != 0 ? [keys objectAtIndex: 0] : name;
}

- (NSString *) _unusedKey {
    NSString *key = _initialKey ?: @"key";
    NSString *candidate = key;
    for (NSUInteger number = 1; [_contentDictionary objectForKey: candidate] != nil; number++)
        candidate = [NSString stringWithFormat: @"%@%lu", key, (unsigned long) number];
    return candidate;
}

- (void) _detachPairs {
    for (id pair in _content)
        if ([pair isKindOfClass: [NSDictionaryControllerKeyValuePair class]])
            [pair _detach];
}

// A pair that is added becomes an entry of the dictionary. A new one gets its key and value only now.
- (void) _addEntryForPair: (NSDictionaryControllerKeyValuePair *) pair {
    if (![pair isKindOfClass: [NSDictionaryControllerKeyValuePair class]])
        return;
    if (!dictionaryIsMutable(_contentDictionary)) {
        NSMutableDictionary *dictionary = _contentDictionary != nil ? [_contentDictionary mutableCopy] : [NSMutableDictionary new];
        [_contentDictionary release];
        _contentDictionary = dictionary;
        for (NSDictionaryControllerKeyValuePair *existing in _content)
            [existing _attachToController: self dictionary: dictionary explicitlyIncluded: [existing isExplicitlyIncluded]];
    }
    NSString *key = [pair key];
    if (key == nil || [_contentDictionary objectForKey: key] != nil)
        key = [self _unusedKey];
    id value = [[([pair value] ?: _initialValue) retain] autorelease];
    [pair setKey: key];
    [pair setLocalizedKey: [self _localizedNameForKey: key]];
    if (value != nil)
        [(NSMutableDictionary *) _contentDictionary setObject: value forKey: key];
    [pair _attachToController: self dictionary: _contentDictionary explicitlyIncluded: [_includedKeys containsObject: key]];
}

- (void) insertObject: (id) pair atArrangedObjectIndex: (NSUInteger) index {
    [self _addEntryForPair: pair];
    [super insertObject: pair atArrangedObjectIndex: index];
}

- (void) insertObjects: (NSArray *) pairs atArrangedObjectIndexes: (NSIndexSet *) indexes {
    for (id pair in pairs)
        [self _addEntryForPair: pair];
    [super insertObjects: pairs atArrangedObjectIndexes: indexes];
}

- (void) removeObjectsAtArrangedObjectIndexes: (NSIndexSet *) indexes {
    NSArray *pairs = [[self arrangedObjects] objectsAtIndexes: indexes];
    for (NSDictionaryControllerKeyValuePair *pair in pairs) {
        NSString *key = [[[pair key] retain] autorelease];
        [pair _detach];
        if (key != nil && dictionaryIsMutable(_contentDictionary))
            [(NSMutableDictionary *) _contentDictionary removeObjectForKey: key];
    }
    [super removeObjectsAtArrangedObjectIndexes: indexes];
}

- (void) _rebuildPairs {
    NSMutableOrderedSet *keys = [NSMutableOrderedSet orderedSetWithArray: [_contentDictionary allKeys] ?: [NSArray array]];
    if (_includedKeys != nil && _contentDictionary != nil)
        [keys addObjectsFromArray: _includedKeys];
    NSSet *included = _includedKeys != nil ? [NSSet setWithArray: _includedKeys] : nil;
    NSSet *excluded = _excludedKeys != nil ? [NSSet setWithArray: _excludedKeys] : nil;
    NSMutableArray *pairs = [NSMutableArray arrayWithCapacity: [keys count]];
    for (NSString *key in keys) {
        if ([excluded containsObject: key])
            continue;
        NSDictionaryControllerKeyValuePair *pair = [NSDictionaryControllerKeyValuePair new];
        [pair setKey: key];
        [pair setLocalizedKey: [self _localizedNameForKey: key]];
        [pair _attachToController: self dictionary: _contentDictionary explicitlyIncluded: [included containsObject: key]];
        [pairs addObject: pair];
        [pair release];
    }
    [self _detachPairs];
    [super setContent: pairs];
}

- (id) newObject {
    return [NSDictionaryControllerKeyValuePair new];
}

- (NSDictionary *) localizedKeyDictionary { return _localizedKeyDictionary ?: [NSDictionary dictionary]; }
- (NSString *) localizedKeyTable { return _localizedKeyTable; }

- (void) _localizePairs {
    for (NSDictionaryControllerKeyValuePair *pair in _content) {
        [pair willChangeValueForKey: @"localizedKey"];
        [pair _setLocalizedName: [self _localizedNameForKey: [pair key]]];
        [pair didChangeValueForKey: @"localizedKey"];
    }
}

// The dictionary and the name of a strings file are two sources for the same names, so setting one takes back the other.
- (void) setLocalizedKeyDictionary: (NSDictionary *) dictionary {
    NSDictionary *copy = [dictionary copy];
    [_localizedKeyDictionary release];
    _localizedKeyDictionary = copy;
    [_localizedKeyTable release];
    _localizedKeyTable = nil;
    [self _localizePairs];
}

- (void) setLocalizedKeyTable: (NSString *) table {
    NSString *copy = [table copy];
    [_localizedKeyTable release];
    _localizedKeyTable = copy;
    [_localizedKeyDictionary release];
    _localizedKeyDictionary = nil;
    [self _localizePairs];
}

- (NSArray *) includedKeys {
    return _includedKeys ?: [NSArray array];
}

- (void) setIncludedKeys: (NSArray *) keys {
    keys = [keys copy];
    [_includedKeys release];
    _includedKeys = keys;
    [self _rebuildPairs];
}

- (NSArray *) excludedKeys {
    return _excludedKeys ?: [NSArray array];
}

- (void) setExcludedKeys: (NSArray *) keys {
    keys = [keys copy];
    [_excludedKeys release];
    _excludedKeys = keys;
    [self _rebuildPairs];
}

- (NSString *) initialKey {
    return _initialKey;
}

- initialValue {
    return _initialValue;
}

- (void) setInitialKey: (NSString *) key {
    key = [key copy];
    [_initialKey release];
    _initialKey = key;
}

- (void) setInitialValue: value {
    value = [value retain];
    [_initialValue release];
    _initialValue = value;
}

@end
