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
#import "NSEntityDescription-Private.h"
#import "NSOrderedRelationship.h"
#import <CoreData/NSAttributeDescription.h>
#import <CoreData/NSFetchIndexDescription.h>
#import <CoreData/NSFetchedPropertyDescription.h>
#import <CoreData/NSManagedObject.h>
#import <CoreData/NSManagedObjectContext.h>
#import <CoreData/NSManagedObjectModel.h>
#import <CoreData/NSPersistentStoreCoordinator.h>
#import <CoreData/NSPropertyDescription.h>
#import <CoreData/NSRelationshipDescription.h>
#import <Foundation/NSKeyedUnarchiver.h>
#import <Foundation/NSRaise.h>
#import <ctype.h>
#import <pthread.h>
#import "NSEntityDescription-Private.h"
#import "NSPropertyDescription-Private.h"
#import "NSManagedObjectModel-Private.h"
#import <objc/objc-class.h>
#import <stdint.h>
#import <string.h>

@interface NSFetchIndexElementDescription (EntityOwner)
- (void) _setProperty: (NSPropertyDescription *) property;
@end

@interface NSManagedObject (DarlingStoredValues)
- (id) _valueForProperty: (NSPropertyDescription *) property;
- (void) _setValue: (id) value forProperty: (NSPropertyDescription *) property;
@end

// Lists of properties with each description replaced by its name; nil stays nil.
static NSArray *propertyNames(NSArray *lists) {
    if (lists == nil)
        return nil;
    NSMutableArray *result = [NSMutableArray array];

    for (NSArray *list in lists) {
        NSMutableArray *names = [NSMutableArray array];

        for (id property in list)
            [names addObject: [property isKindOfClass: [NSPropertyDescription class]] ? [property name] : property];
        [result addObject: names];
    }
    return result;
}

// Guards the selector maps: a lookup goes on to the superentities, whose maps another thread may be filling.
static pthread_rwlock_t selectorMapLock = PTHREAD_RWLOCK_INITIALIZER;
id keyObjectForSelector(SEL selector);

@implementation NSEntityDescription

// Replacing an entry releases its old key, so this never runs beside a lookup.
- (void) _mapSelector: (SEL) selector toProperty: (NSPropertyDescription *) property {
    id keyObject = keyObjectForSelector(selector);
    pthread_rwlock_wrlock(&selectorMapLock);
    [_selectorPropertyMap setObject: property forKey: keyObject];
    pthread_rwlock_unlock(&selectorMapLock);
}

- init {
    self = [super init];
    if (self) {
        _properties = [[NSMutableDictionary alloc] init];
        _subentities = [[NSMutableDictionary alloc] init];
        _selectorPropertyMap = [[NSMutableDictionary alloc] init];
    }
    return self;
}

- (void)_setManagedObjectModel:(NSManagedObjectModel *)model {
    _model = model;
}

- (void)_setInUse {
    _hasBeenInstantiated = YES;
}

- (void)_renameProperty:(NSPropertyDescription *)property from:(NSString *)oldName to:(NSString *)newName {
    NSPropertyDescription *existing = [_properties objectForKey:newName];
    if (existing && existing != property) {
        if (![_inheritedNames containsObject:newName])
            [NSException raise:NSInvalidArgumentException format:@"Property names must be unique within an entity."];
        [existing _setEntity:nil];
        [_inheritedNames removeObject:newName];
    }
    if (oldName)
        [_inheritedNames removeObject:oldName];
    _preparedClass = Nil;
    [_properties setObject:property forKey:newName];
    if (oldName && ![oldName isEqual:newName])
        [_properties removeObjectForKey:oldName];
}

// The generated accessors go to the stored value directly: key-value coding would call a custom-named accessor again.
static id getValue(id self, SEL selector) {
    NSPropertyDescription *property =
            [[self entity] _propertyForSelector: selector];
    return [self _valueForProperty: property];
}

static void setValue(id self, SEL selector, id newValue) {
    NSPropertyDescription *property =
            [[self entity] _propertyForSelector: selector];
    [self _setValue: newValue forProperty: property];
}

// The view an ordered relationship's accessors change it through, or nil for an unordered one.
static NSManagedObjectOrderedSet *orderedValue(id self, NSPropertyDescription *property) {
    if (![(NSRelationshipDescription *) property isOrdered])
        return nil;
    return (NSManagedObjectOrderedSet *)[self mutableOrderedSetValueForKey: [property name]];
}

static void insertAtIndex(id self, SEL selector, id value, NSUInteger index) {
    [orderedValue(self, [[self entity] _propertyForSelector: selector]) insertObject: value atIndex: index];
}

static void removeFromAtIndex(id self, SEL selector, NSUInteger index) {
    [orderedValue(self, [[self entity] _propertyForSelector: selector]) removeObjectAtIndex: index];
}

static void replaceAtIndex(id self, SEL selector, NSUInteger index, id value) {
    [orderedValue(self, [[self entity] _propertyForSelector: selector]) replaceObjectAtIndex: index withObject: value];
}

static void insertAtIndexes(id self, SEL selector, NSArray *values, NSIndexSet *indexes) {
    [orderedValue(self, [[self entity] _propertyForSelector: selector]) darling_insertObjects: values atIndexes: indexes];
}

static void removeAtIndexes(id self, SEL selector, NSIndexSet *indexes) {
    [orderedValue(self, [[self entity] _propertyForSelector: selector]) darling_removeObjectsAtIndexes: indexes];
}

static void replaceAtIndexes(id self, SEL selector, NSIndexSet *indexes, NSArray *values) {
    [orderedValue(self, [[self entity] _propertyForSelector: selector]) darling_replaceObjectsAtIndexes: indexes
                                                                                           withObjects: values];
}

static void addObject(id self, SEL selector, id value) {
    NSPropertyDescription *property =
            [[self entity] _propertyForSelector: selector];
    if (orderedValue(self, property)) {
        [orderedValue(self, property) darling_addObjects: [NSArray arrayWithObject: value]];
        return;
    }
    NSMutableSet *set = [self mutableSetValueForKey: [property name]];

    [set addObject: value];
}

static void removeObject(id self, SEL selector, id value) {
    NSPropertyDescription *property =
            [[self entity] _propertyForSelector: selector];
    if (orderedValue(self, property)) {
        [orderedValue(self, property) darling_removeObjects: [NSArray arrayWithObject: value]];
        return;
    }
    NSMutableSet *set = [self mutableSetValueForKey: [property name]];
    [set removeObject: value];
}

static void addObjectSet(id self, SEL selector, NSSet *values) {
    NSPropertyDescription *property =
            [[self entity] _propertyForSelector: selector];
    if (orderedValue(self, property)) {
        [orderedValue(self, property) darling_addObjects: values];
        return;
    }
    NSMutableSet *set = [self mutableSetValueForKey: [property name]];
    [set unionSet: values];
}

static void removeObjectSet(id self, SEL selector, NSSet *values) {
    NSPropertyDescription *property =
            [[self entity] _propertyForSelector: selector];
    if (orderedValue(self, property)) {
        [orderedValue(self, property) darling_removeObjects: values];
        return;
    }
    NSMutableSet *set = [self mutableSetValueForKey: [property name]];
    [set minusSet: values];
}

// primitive<Key> and setPrimitive<Key>:; the key is the property's name, which may or may not start in upper case.
static NSString *primitiveKey(id self, NSString *upper) {
    NSString *lower = [[[upper substringToIndex:1] lowercaseString] stringByAppendingString:[upper substringFromIndex:1]];
    return [[self entity] _propertyNamed:lower] ? lower : upper;
}

static id getPrimitive(id self, SEL selector) {
    NSString *upper = [NSStringFromSelector(selector) substringFromIndex:[@"primitive" length]];
    return [self primitiveValueForKey:primitiveKey(self, upper)];
}

static void setPrimitive(id self, SEL selector, id value) {
    NSString *name = NSStringFromSelector(selector);
    NSRange upper = NSMakeRange([@"setPrimitive" length], [name length] - [@"setPrimitive:" length]);
    [self setPrimitiveValue:value forKey:primitiveKey(self, [name substringWithRange:upper])];
}

id keyObjectForSelector(SEL selector) {
    return [NSNumber numberWithInteger: (NSInteger) selector];
}

static BOOL isGeneratedManagedAccessor(IMP implementation);

static void appendMethodToList(Class class, NSString *selectorName, IMP imp,
                               const char *types, SEL *selectorp)
{

    SEL selector = NSSelectorFromString(selectorName);

    Method existing = class_getInstanceMethod(class, selector);
    IMP current = existing ? method_getImplementation(existing) : NULL;
    if (imp == NULL) {
        // no accessor of this type: only the selector is recorded
    } else if (current == (IMP)getPrimitive || current == (IMP)setPrimitive) {
        // a property named primitive<Key> has its own accessor, whichever of the two properties came first
        class_replaceMethod(class, selector, imp, types);
    } else if (!existing || isGeneratedManagedAccessor(current))
        class_addMethod(class, selector, imp, types);

    *selectorp = selector;
}

#define SCALAR_ACCESSORS(SUFFIX, TYPE, GET, BOX) \
static TYPE get##SUFFIX(id object, SEL selector) { return [[object _valueForProperty:[[object entity] _propertyForSelector:selector]] GET]; } \
static void set##SUFFIX(id object, SEL selector, TYPE value) { [object _setValue:[NSNumber BOX:value] forProperty:[[object entity] _propertyForSelector:selector]]; }
SCALAR_ACCESSORS(Char, signed char, charValue, numberWithChar)
SCALAR_ACCESSORS(Bool, _Bool, boolValue, numberWithBool)
SCALAR_ACCESSORS(Short, short, shortValue, numberWithShort)
SCALAR_ACCESSORS(Int, int, intValue, numberWithInt)
SCALAR_ACCESSORS(Long, long, longValue, numberWithLong)
SCALAR_ACCESSORS(LongLong, long long, longLongValue, numberWithLongLong)
SCALAR_ACCESSORS(UnsignedChar, unsigned char, unsignedCharValue, numberWithUnsignedChar)
SCALAR_ACCESSORS(UnsignedShort, unsigned short, unsignedShortValue, numberWithUnsignedShort)
SCALAR_ACCESSORS(UnsignedInt, unsigned int, unsignedIntValue, numberWithUnsignedInt)
SCALAR_ACCESSORS(UnsignedLong, unsigned long, unsignedLongValue, numberWithUnsignedLong)
SCALAR_ACCESSORS(UnsignedLongLong, unsigned long long, unsignedLongLongValue, numberWithUnsignedLongLong)
SCALAR_ACCESSORS(Float, float, floatValue, numberWithFloat)
SCALAR_ACCESSORS(Double, double, doubleValue, numberWithDouble)
#undef SCALAR_ACCESSORS

static BOOL isGeneratedManagedAccessor(IMP implementation) {
    const IMP generated[] = {
        (IMP)getValue, (IMP)setValue, (IMP)addObject, (IMP)removeObject,
        (IMP)addObjectSet, (IMP)removeObjectSet, (IMP)getPrimitive, (IMP)setPrimitive,
        (IMP)insertAtIndex, (IMP)removeFromAtIndex, (IMP)replaceAtIndex,
        (IMP)insertAtIndexes, (IMP)removeAtIndexes, (IMP)replaceAtIndexes,
        (IMP)getChar, (IMP)setChar, (IMP)getBool, (IMP)setBool,
        (IMP)getShort, (IMP)setShort, (IMP)getInt, (IMP)setInt,
        (IMP)getLong, (IMP)setLong, (IMP)getLongLong, (IMP)setLongLong,
        (IMP)getFloat, (IMP)setFloat, (IMP)getDouble, (IMP)setDouble,
        (IMP)getUnsignedChar, (IMP)setUnsignedChar, (IMP)getUnsignedShort, (IMP)setUnsignedShort,
        (IMP)getUnsignedInt, (IMP)setUnsignedInt, (IMP)getUnsignedLong, (IMP)setUnsignedLong,
        (IMP)getUnsignedLongLong, (IMP)setUnsignedLongLong
    };
    for (NSUInteger index = 0; index < sizeof(generated) / sizeof(generated[0]); index++)
        if (implementation == generated[index]) return YES;
    return NO;
}

// What the class declares for a property; what it leaves out keeps the value the caller set.
static void declaredAccessors(Class managedClass, NSString *name, NSString **getter, NSString **setter, BOOL *readonly,
                              NSString **typeEncoding) {
    objc_property_t declaration = class_getProperty(managedClass, [name UTF8String]);
    if (!declaration)
        return;
    NSString *attributes = [NSString stringWithUTF8String:property_getAttributes(declaration)];
    for (NSString *attribute in [attributes componentsSeparatedByString:@","]) {
        if ([attribute hasPrefix:@"T"] && [attribute length] > 1) *typeEncoding = [attribute substringFromIndex:1];
        else if ([attribute hasPrefix:@"G"]) *getter = [attribute substringFromIndex:1];
        else if ([attribute hasPrefix:@"S"]) *setter = [attribute substringFromIndex:1];
        else if ([attribute isEqual:@"R"]) *readonly = YES;
    }
}

static NSString *defaultSetter(NSString *name) {
    return [NSString stringWithFormat:@"set%@%@:", [[name substringToIndex:1] uppercaseString], [name substringFromIndex:1]];
}

static BOOL isClassWritten(Class managedClass, NSString *selectorName) {
    Method method = class_getInstanceMethod(managedClass, NSSelectorFromString(selectorName));
    return method != NULL && !isGeneratedManagedAccessor(method_getImplementation(method));
}

- (NSPropertyDescription *) _propertyForKey: (NSString *) key {
    for (NSEntityDescription *entity = self; entity; entity = [entity superentity]) {
        NSPropertyDescription *property = [entity->_properties objectForKey: key];
        if (property)
            return property;
    }
    return [self _propertyForSelector: NSSelectorFromString(key)];
}

- (NSString *) _classGetterKeyForProperty: (NSPropertyDescription *) property ofClass: (Class) managedClass {
    NSString *name = [property name];
    // The usual case, an accessor with the property's name: the stored value, as before.
    if ([self _propertyForSelector: NSSelectorFromString(name)] == property)
        return nil;
    NSString *getter = name, *setter = nil, *type = nil;
    BOOL readonly = NO;
    declaredAccessors(managedClass, name, &getter, &setter, &readonly, &type);
    return isClassWritten(managedClass, getter) ? getter : nil;
}

- (NSString *) _classSetterKeyForProperty: (NSPropertyDescription *) property ofClass: (Class) managedClass {
    NSString *name = [property name];
    if ([self _propertyForSelector: NSSelectorFromString(name)] == property)
        return nil;
    // Key-value coding knows set<Key>: only, never a setter named with setter=.
    return isClassWritten(managedClass, defaultSetter(name)) ? name : nil;
}

- (void)_prepareAccessors {
    Class managedClass = NSClassFromString([self managedObjectClassName]);
    // A class that is not there (a model compiled for Swift names its classes by module) gets plain
    // NSManagedObjects, as -[NSManagedObject initWithObjectID:managedObjectContext:] makes them.
    if (!managedClass)
        managedClass = [NSManagedObject class];
    if (![managedClass isSubclassOfClass:[NSManagedObject class]])
        [NSException raise:NSInvalidArgumentException format:@"The managed class must exist and inherit NSManagedObject."];
    @synchronized(managedClass) {
        // Every new object asks; other threads are using the accessors by then.
        if (_preparedClass == managedClass)
            return;
        // set<Key>: is always the setter of that key, whichever property names it with setter=.
        NSMutableSet *plainSetters = [NSMutableSet set];
        for (NSPropertyDescription *property in [self properties])
            [plainSetters addObject:defaultSetter([property name])];
        for (NSPropertyDescription *property in [self properties]) {
            NSString *name = [property name];
            NSString *upper = [[[name substringToIndex:1] uppercaseString] stringByAppendingString:[name substringFromIndex:1]];
            NSString *getter = name;
            NSString *plainSetter = defaultSetter(name);
            NSString *setter = plainSetter;
            BOOL readonly = NO;
            NSString *typeEncoding = nil;
            declaredAccessors(managedClass, name, &getter, &setter, &readonly, &typeEncoding);
            char type = typeEncoding != nil ? [typeEncoding characterAtIndex:0] : '@';
            IMP get = NULL, set = NULL;
            const char *encoding = "";
#define ACCESSOR_CASE(CODE, SUFFIX, TYPE) case CODE: get = (IMP)get##SUFFIX; set = (IMP)set##SUFFIX; encoding = @encode(TYPE); break
            switch (type) {
                case '@': get = (IMP)getValue; set = (IMP)setValue; encoding = @encode(id); break;
                ACCESSOR_CASE('c', Char, signed char);
                ACCESSOR_CASE('B', Bool, _Bool);
                ACCESSOR_CASE('s', Short, short);
                ACCESSOR_CASE('i', Int, int);
                ACCESSOR_CASE('l', Long, long);
                ACCESSOR_CASE('q', LongLong, long long);
                ACCESSOR_CASE('C', UnsignedChar, unsigned char);
                ACCESSOR_CASE('S', UnsignedShort, unsigned short);
                ACCESSOR_CASE('I', UnsignedInt, unsigned int);
                ACCESSOR_CASE('L', UnsignedLong, unsigned long);
                ACCESSOR_CASE('Q', UnsignedLongLong, unsigned long long);
                ACCESSOR_CASE('f', Float, float);
                ACCESSOR_CASE('d', Double, double);
                // A struct, pointer or class: accessors the class has are used as they are, and none is made up.
                // GUESS: where it has none, only a call of the accessor fails and the rest of the entity works.
                default: break;
            }
#undef ACCESSOR_CASE
            NSString *getTypes = [NSString stringWithFormat:@"%s@:", encoding];
            NSString *setTypes = [NSString stringWithFormat:@"v@:%s", encoding];
            // Said at the first preparation only, before the property is recorded.
            if (get == NULL && [_selectorPropertyMap objectForKey:keyObjectForSelector(NSSelectorFromString(getter))] == nil) {
                NSString *missing = !class_getInstanceMethod(managedClass, NSSelectorFromString(getter)) ? getter
                        : (!readonly && !class_getInstanceMethod(managedClass, NSSelectorFromString(setter)) ? setter : nil);
                if (missing != nil)
                    NSLog(@"CoreData: no accessor is made for %@.%@ of class %@ (type %@), which has no %@ for it.",
                          [self name], name, NSStringFromClass(managedClass), typeEncoding, missing);
            }
            SEL selector;
            // The primitive accessors are for objects, also of a scalar property and whatever type the class
            // declares for them.
            SEL primitiveSelector = NSSelectorFromString([@"primitive" stringByAppendingString:upper]);
            SEL primitiveSetter = NSSelectorFromString([NSString stringWithFormat:@"setPrimitive%@:", upper]);
            if (!class_getInstanceMethod(managedClass, primitiveSelector))
                class_addMethod(managedClass, primitiveSelector, (IMP)getPrimitive, "@@:");
            if (!class_getInstanceMethod(managedClass, primitiveSetter))
                class_addMethod(managedClass, primitiveSetter, (IMP)setPrimitive, "v@:@");
            appendMethodToList(managedClass, getter, get, [getTypes UTF8String], &selector);
            [self _mapSelector:selector toProperty:property];
            // As on macOS, also for a property the class declares readonly or with another setter name, and never for a
            // fetched property.
            if (![property isKindOfClass:[NSFetchedPropertyDescription class]]) {
                appendMethodToList(managedClass, plainSetter, set, [setTypes UTF8String], &selector);
                [self _mapSelector:selector toProperty:property];
                if (![plainSetters containsObject:setter]) {
                    appendMethodToList(managedClass, setter, set, [setTypes UTF8String], &selector);
                    [self _mapSelector:selector toProperty:property];
                }
            }
            if ([property isKindOfClass:[NSRelationshipDescription class]] && [(NSRelationshipDescription *)property isToMany]) {
                NSArray *selectors = [NSArray arrayWithObjects: [NSString stringWithFormat:@"add%@Object:", upper], [NSString stringWithFormat:@"remove%@Object:", upper], [NSString stringWithFormat:@"add%@:", upper], [NSString stringWithFormat:@"remove%@:", upper], nil];
                IMP implementations[] = {(IMP)addObject, (IMP)removeObject, (IMP)addObjectSet, (IMP)removeObjectSet};
                for (NSUInteger index = 0; index < [selectors count]; index++) {
                    appendMethodToList(managedClass, [selectors objectAtIndex:index], implementations[index], "v@:@", &selector);
                    [self _mapSelector:selector toProperty:property];
                }
                if ([(NSRelationshipDescription *)property isOrdered]) {
                    NSString *number = [NSString stringWithUTF8String:@encode(NSUInteger)];
                    NSArray *indexed = [NSArray arrayWithObjects:
                        [NSString stringWithFormat:@"insertObject:in%@AtIndex:", upper],
                        [NSString stringWithFormat:@"removeObjectFrom%@AtIndex:", upper],
                        [NSString stringWithFormat:@"replaceObjectIn%@AtIndex:withObject:", upper],
                        [NSString stringWithFormat:@"insert%@:atIndexes:", upper],
                        [NSString stringWithFormat:@"remove%@AtIndexes:", upper],
                        [NSString stringWithFormat:@"replace%@AtIndexes:with%@:", upper, upper], nil];
                    NSString *types[] = {[@"v@:@" stringByAppendingString:number], [@"v@:" stringByAppendingString:number],
                        [NSString stringWithFormat:@"v@:%@@", number], @"v@:@@", @"v@:@", @"v@:@@"};
                    IMP changes[] = {(IMP)insertAtIndex, (IMP)removeFromAtIndex, (IMP)replaceAtIndex,
                        (IMP)insertAtIndexes, (IMP)removeAtIndexes, (IMP)replaceAtIndexes};
                    for (NSUInteger index = 0; index < [indexed count]; index++) {
                        appendMethodToList(managedClass, [indexed objectAtIndex:index], changes[index],
                                           [types[index] UTF8String], &selector);
                        [self _mapSelector:selector toProperty:property];
                    }
                }
            }
        }
        _preparedClass = managedClass;
    }
}

- (NSDictionary *) _ownPropertiesByName {
    NSMutableDictionary *own = [NSMutableDictionary dictionaryWithDictionary: _properties];
    [own removeObjectsForKeys: [_inheritedNames allObjects]];
    return own;
}

// An existing copy is updated in place: an inverse relationship or a caller may point at it.
- (void) _inheritProperties {
    NSDictionary *inherited = _superentity != nil ? _superentity->_properties : nil;
    _preparedClass = Nil;
    if (_inheritedNames == nil)
        _inheritedNames = [[NSMutableSet alloc] init];
    for (NSString *name in [_inheritedNames allObjects]) {
        if ([inherited objectForKey: name] == nil) {
            [[_properties objectForKey: name] _setEntity: nil];
            [_properties removeObjectForKey: name];
            [_inheritedNames removeObject: name];
        }
    }
    for (NSString *name in inherited) {
        NSPropertyDescription *source = [inherited objectForKey: name];
        NSPropertyDescription *mine = [_properties objectForKey: name];
        // A property of the same name that this entity declares itself takes the place of the inherited one.
        // GUESS: which of the two macOS keeps; it lists the name once and raises nothing.
        if (mine != nil && ![_inheritedNames containsObject: name])
            continue;
        if (![mine isMemberOfClass: [source class]]) {
            mine = [[source copy] autorelease];
            [mine _setEntity: self];
            [_properties setObject: mine forKey: name];
            [_inheritedNames addObject: name];
        }
        [mine _takeValuesFrom: source];
    }
    for (NSEntityDescription *subentity in [_subentities allValues])
        [subentity _inheritProperties];
}

// As on macOS, the own name where none was set, so it follows a rename.
- (NSString *) renamingIdentifier {
    return _renamingIdentifier ?: _name;
}

- (void) setRenamingIdentifier: (NSString *) value {
    if (_hasBeenInstantiated)
        [NSException raise:NSInvalidArgumentException format:@"The managed object model is in use."];

    value = [value copy];
    [_renamingIdentifier release];
    _renamingIdentifier = value;
}

// Both setters take names or descriptions; as the header says, this returns names and compoundIndexes descriptions.
- (NSArray *) uniquenessConstraints {
    return propertyNames(_uniquenessConstraints) ?: [NSArray array];
}

- (void) setUniquenessConstraints: (NSArray *) value {
    if (_hasBeenInstantiated)
        [NSException raise:NSInvalidArgumentException format:@"The managed object model is in use."];

    value = [value copy];
    [_uniquenessConstraints release];
    _uniquenessConstraints = value;
}

- (NSArray *) compoundIndexes {
    NSMutableArray *result = [NSMutableArray array];

    for (NSArray *list in _compoundIndexes) {
        NSMutableArray *properties = [NSMutableArray array];

        // a name of no property of this entity stays a name
        for (id item in list)
            [properties addObject: ([item isKindOfClass: [NSString class]] ? [self _propertyNamed: item] : nil) ?: item];
        [result addObject: properties];
    }
    return result;
}

- (void) setCompoundIndexes: (NSArray *) value {
    if (_hasBeenInstantiated)
        [NSException raise:NSInvalidArgumentException format:@"The managed object model is in use."];

    value = [value copy];
    [_compoundIndexes release];
    _compoundIndexes = value;
}

- (NSArray *) indexes {
    // a decoded element names its property; bound here, when the whole model graph exists
    for (NSFetchIndexDescription *index in _indexes)
        for (NSFetchIndexElementDescription *element in [index elements])
            if ([element property] == nil)
                [element _setProperty: [[self propertiesByName] objectForKey: [element propertyName]]];
    return _indexes != nil ? _indexes : [NSArray array];
}

- (void) setIndexes: (NSArray *) value {
    value = [value copy];
    [_indexes release];
    _indexes = value;
}

- initWithCoder: (NSCoder *) coder {
    if (![coder allowsKeyedCoding]) {
        [NSException raise: NSInvalidArgumentException
                    format: @"%@ can not initWithCoder:%@", [self class],
                            [coder class]];
        return nil;
    }

    _className = [[coder decodeObjectForKey: @"NSClassNameForEntity"] retain];
    _name = [[coder decodeObjectForKey: @"NSEntityName"] retain];
    _model = [coder decodeObjectForKey: @"NSManagedObjectModel"];
    _properties = [[coder decodeObjectForKey: @"NSProperties"] mutableCopy];
    _subentities = [[coder decodeObjectForKey: @"NSSubentities"] retain];
    _superentity = [[coder decodeObjectForKey: @"NSSuperentity"] retain];
    _userInfo = [[coder decodeObjectForKey: @"NSUserInfo"] retain];
    _versionHashModifier =
            [[coder decodeObjectForKey: @"NSVersionHashModifier"] retain];
    _isAbstract = [coder decodeBoolForKey: @"NSIsAbstract"];

    _indexes = [[coder decodeObjectForKey: @"NSFetchIndexDescriptions"] retain];
    // momc records the entity's name here also where no renaming identifier was given
    NSString *renaming = [coder decodeObjectForKey: @"NSRenamingIdentifier"];
    if (![renaming isEqual: _name])
        _renamingIdentifier = [renaming copy];
    _compoundIndexes = [[coder decodeObjectForKey: @"NSCompoundIndexes"] retain];
    _uniquenessConstraints = [[coder decodeObjectForKey: @"NSUniqueTuples"] retain];

    _selectorPropertyMap = [[NSMutableDictionary alloc] init];

    _hasBeenInstantiated = NO;

    return self;
}

- (void) dealloc {
    [_name release];
    [_className release];
    [_properties release];
    [_inheritedNames release];
    [_subentities release];
    [_subentityOrder release];
    [_indexes release];
    [_userInfo release];
    [_versionHashModifier release];
    [_renamingIdentifier release];
    [_uniquenessConstraints release];
    [_compoundIndexes release];
    [_selectorPropertyMap release];
    [super dealloc];
}

- (void) encodeWithCoder: (NSCoder *) coder {
    if (![coder allowsKeyedCoding])
        [NSException raise: NSInvalidArgumentException format: @"%@ requires keyed coding", [self class]];

    [coder encodeObject: _className forKey: @"NSClassNameForEntity"];
    [coder encodeObject: _name forKey: @"NSEntityName"];
    [coder encodeConditionalObject: _model forKey: @"NSManagedObjectModel"];
    // Own properties only, as compiled models have them; the model inherits the rest after decoding.
    [coder encodeObject: [self _ownPropertiesByName] forKey: @"NSProperties"];
    [coder encodeObject: _subentities forKey: @"NSSubentities"];
    [coder encodeConditionalObject: _superentity forKey: @"NSSuperentity"];
    [coder encodeObject: _userInfo forKey: @"NSUserInfo"];
    [coder encodeObject: _versionHashModifier forKey: @"NSVersionHashModifier"];
    [coder encodeBool: _isAbstract forKey: @"NSIsAbstract"];
    [coder encodeObject: _indexes forKey: @"NSFetchIndexDescriptions"];
    [coder encodeObject: [self renamingIdentifier] forKey: @"NSRenamingIdentifier"];
    [coder encodeObject: propertyNames(_compoundIndexes) forKey: @"NSCompoundIndexes"];
    if ([_uniquenessConstraints count] > 0)
        [coder encodeObject: propertyNames(_uniquenessConstraints) forKey: @"NSUniqueTuples"];
}

- copyWithZone: (NSZone *) zone {
    NSEntityDescription *copy = [[[self class] allocWithZone: zone] init];
    if (!copy)
        return nil;
    copy->_name = [_name copyWithZone: zone];
    copy->_className = [_className copyWithZone: zone];
    copy->_isAbstract = _isAbstract;
    copy->_userInfo = [_userInfo copyWithZone: zone];
    copy->_versionHashModifier = [_versionHashModifier copyWithZone: zone];
    copy->_renamingIdentifier = [_renamingIdentifier copyWithZone: zone];
    // by name: the copy must not refer to this entity's properties
    copy->_uniquenessConstraints = [propertyNames(_uniquenessConstraints) retain];
    copy->_compoundIndexes = [propertyNames(_compoundIndexes) retain];
    copy->_superentity = nil;
    copy->_model = nil;
    copy->_hasBeenInstantiated = NO;
    NSDictionary *own = [self _ownPropertiesByName];
    for (NSString *key in own) {
        NSPropertyDescription *propCopy =
                [[own objectForKey: key] copyWithZone: zone];
        if (propCopy != nil) {
            [propCopy _setEntity: copy];
            [copy->_properties setObject: propCopy forKey: key];
            [propCopy release];
        }
    }
    if (_indexes != nil) { // nil stays nil: an archive tells an entity without indexes from one with an empty list
        NSMutableArray *indexes = [NSMutableArray array];
        for (NSFetchIndexDescription *index in _indexes) {
            NSFetchIndexDescription *indexCopy = [[index copy] autorelease];
            NSMutableArray *elements = [NSMutableArray array];
            for (NSFetchIndexElementDescription *element in [index elements]) {
                NSFetchIndexElementDescription *elementCopy = [[element copy] autorelease];
                // an inherited property is not in _properties: the element keeps it
                NSPropertyDescription *property = [copy->_properties objectForKey: [element propertyName]];
                if (property != nil)
                    [elementCopy _setProperty: property];
                [elements addObject: elementCopy];
            }
            [indexCopy setElements: elements];
            [indexes addObject: indexCopy];
        }
        [copy setIndexes: indexes];
    }
    return copy;
}

- (NSString *) description {
    return [NSString stringWithFormat: @"<NSEntityDescription %@>", _name];
}

- (NSPropertyDescription *) _propertyForSelector: (SEL) selector {
    id keyObject = keyObjectForSelector(selector);
    NSEntityDescription *entity;

    NSPropertyDescription *result = nil;

    pthread_rwlock_rdlock(&selectorMapLock);
    for (entity = self; entity && !result; entity = [entity superentity])
        result = [entity->_selectorPropertyMap objectForKey: keyObject];
    pthread_rwlock_unlock(&selectorMapLock);
    return result;
}

- (NSPropertyDescription *) _propertyNamed: (NSString *) name {
    for (NSEntityDescription *entity = self; entity; entity = [entity superentity]) {
        NSPropertyDescription *result = [entity->_properties objectForKey: name];

        if (result)
            return result;
    }
    return nil;
}

- (BOOL) _hasBeenInstantiated {
    return _hasBeenInstantiated;
}



+ (NSEntityDescription *) entityForName: (NSString *) entityName
                 inManagedObjectContext: (NSManagedObjectContext *) context
{
    NSDictionary *entities = [[[context persistentStoreCoordinator]
            managedObjectModel] entitiesByName];

    return [entities objectForKey: entityName];
}

+ insertNewObjectForEntityForName: (NSString *) entityName
           inManagedObjectContext: (NSManagedObjectContext *) context
{
    NSEntityDescription *entity = [self entityForName: entityName
                               inManagedObjectContext: context];
    NSString *className = [entity managedObjectClassName];
    Class class = Nil;

    if (className)
        class = NSClassFromString(className);
    if (class == Nil) {
        class = [NSManagedObject class];
    }

    if (!entity)
        [NSException raise:NSInvalidArgumentException format:@"The entity is not in the context model."];
    return [[[class alloc] initWithEntity: entity
            insertIntoManagedObjectContext: context] autorelease];
}

- (NSManagedObjectModel *) managedObjectModel {
    return _model;
}

- (NSString *) name {
    return _name;
}

- (BOOL) isAbstract {
    return _isAbstract;
}

- (NSString *) managedObjectClassName {
    // should probably init _className like this but initWithCoder logic needs
    // to be changed
    if (_className == nil)
        return @"NSManagedObject";

    return _className;
}

- (NSArray *) properties {
    return [_properties allValues];
}

- (NSArray *) subentities {
    // the order the entities were given in -setSubentities:, as on macOS; a model decoded from a
    // file has no recorded order
    return _subentityOrder ? [[_subentityOrder copy] autorelease] : [_subentities allValues];
}

- (NSDictionary *) userInfo {
    return _userInfo;
}

- (void) setName: (NSString *) value {
    if (_hasBeenInstantiated)
        [NSException raise:NSInvalidArgumentException format:@"The managed object model is in use."];

    NSString *name = [value copy];
    // A name another sub-entity of the same super-entity already has is refused with
    // NSInternalInconsistencyException (observed on macOS 10.14.4 and 26.7.3).
    NSEntityDescription *sibling = _superentity ? [_superentity->_subentities objectForKey:name] : nil;
    if (sibling && sibling != self) {
        [name release];
        [NSException raise:NSInternalInconsistencyException format:@"Sub-entity names must be unique within an entity."];
    }
    @try {
        [_model _renameEntity:self from:_name to:name];
    } @catch (id exception) {
        [name release];
        @throw;
    }
    // subentitiesByName is keyed by the sub-entity names, so the super-entity follows a rename.
    if (_superentity) {
        NSMutableDictionary *rekeyed = [_superentity->_subentities mutableCopy];
        if (_name)
            [rekeyed removeObjectForKey:_name];
        if (name)    // setName:nil was accepted before sub-entities existed; keep it working
            [rekeyed setObject:self forKey:name];
        [_superentity->_subentities release];
        _superentity->_subentities = rekeyed;
    }
    [_name release];
    _name = name;
}

- (void) setAbstract: (BOOL) value {
    if (_hasBeenInstantiated)
        [NSException raise:NSInvalidArgumentException format:@"The managed object model is in use."];

    _isAbstract = value;
}

- (void) setManagedObjectClassName: (NSString *) value {
    if (_hasBeenInstantiated)
        [NSException raise:NSInvalidArgumentException format:@"The managed object model is in use."];

    value = [value copy];
    [_className release];
    _className = value;
}

- (void) setProperties: (NSArray *) value {
    if (_hasBeenInstantiated)
        [NSException raise:NSInvalidArgumentException format:@"The managed object model is in use."];
    NSMutableDictionary *properties = [NSMutableDictionary dictionary];
    for (NSPropertyDescription *property in value) {
        if (![property isKindOfClass:[NSPropertyDescription class]] || ![[property name] length] ||
            ([property entity] && [property entity] != self) || [properties objectForKey:[property name]])
            [NSException raise:NSInvalidArgumentException format:@"Invalid or duplicate entity property."];
        [properties setObject:property forKey:[property name]];
    }
    // An inherited copy handed back stays inherited; the others are carried over unless the new list has the name.
    for (NSString *name in [_inheritedNames allObjects]) {
        NSPropertyDescription *mine = [_properties objectForKey:name];
        if ([properties objectForKey:name] == nil)
            [properties setObject:mine forKey:name];
        else if ([properties objectForKey:name] != mine)
            [_inheritedNames removeObject:name];
    }
    for (NSPropertyDescription *property in [_properties allValues])
        if ([properties objectForKey:[property name]] != property)
            [property _setEntity:nil];
    for (NSPropertyDescription *property in [properties allValues])
        [property _setEntity:self];
    [_properties release];
    _properties = [properties retain];
    [self _inheritProperties];
}

- (void) setSubentities: (NSArray *) value {
    // Observed on macOS 10.14.4 and 26.7.3 (black-box, tier 2; probe 3 of the cristim batch10b
    // evidence): once the model is in use, a list holding the receiver itself, an entity
    // without a name, two entities with the same name or an entity that already has another
    // superentity raises NSInternalInconsistencyException; an element that is not an entity
    // raises NSInvalidArgumentException; nil changes nothing; an entity of another model is
    // accepted; the entities replaced by a new list lose their superentity; -subentities keeps the
    // order of the list. A list that makes an ancestor a sub-entity (a cycle) is accepted by
    // macOS; it is refused here (NSInternalInconsistencyException) because the hierarchy is
    // walked upwards by other code, and no valid model has one.
    // Test: coredata-entity-description-subentities.
    if (_hasBeenInstantiated)
        [NSException raise:NSInternalInconsistencyException format:@"The managed object model is in use."];
    if (value == nil)
        return;

    NSMutableDictionary *subentities = [NSMutableDictionary dictionary];
    NSMutableArray *order = [NSMutableArray array];
    for (NSEntityDescription *entity in value) {
        if (![entity isKindOfClass:[NSEntityDescription class]])
            [NSException raise:NSInvalidArgumentException format:@"Sub-entities must be entity descriptions."];
        BOOL isAncestor = NO;
        for (NSEntityDescription *ancestor = self; ancestor; ancestor = ancestor->_superentity)
            if (ancestor == entity)
                isAncestor = YES;
        if (![[entity name] length] || isAncestor || (entity->_superentity && entity->_superentity != self) ||
            [subentities objectForKey:[entity name]])
            [NSException raise:NSInternalInconsistencyException format:@"Invalid or duplicate sub-entity."];
        [subentities setObject:entity forKey:[entity name]];
        [order addObject:entity];
    }
    for (NSEntityDescription *entity in [_subentities allValues])
        if ([subentities objectForKey:[entity name]] != entity) {
            entity->_superentity = nil;
            [entity _inheritProperties];
        }
    for (NSEntityDescription *entity in order)
        entity->_superentity = self;
    [_subentities release];
    _subentities = [subentities retain];
    [_subentityOrder release];
    _subentityOrder = [order retain];
    [self _inheritProperties];
}

- (void) setUserInfo: (NSDictionary *) value {
    if (_hasBeenInstantiated)
        [NSException raise:NSInvalidArgumentException format:@"The managed object model is in use."];

    value = [value copy];
    [_userInfo release];
    _userInfo = value;
}

- (NSEntityDescription *) superentity {
    return _superentity;
}

- (NSDictionary *) subentitiesByName {
    return [NSDictionary dictionaryWithDictionary:_subentities];
}

- (NSDictionary *) attributesByName {
    NSMutableDictionary *result = [NSMutableDictionary dictionary];

    for (NSPropertyDescription *check in [_properties allValues]) {
        if ([check isKindOfClass: [NSAttributeDescription class]]) {
            [result setObject: check forKey: [check name]];
        }
    }

    return result;
}

- (NSDictionary *) propertiesByName {
    return _properties;
}

- (NSDictionary *) relationshipsByName {
    NSMutableDictionary *result = [NSMutableDictionary dictionary];

    for (NSPropertyDescription *check in [_properties allValues]) {
        if ([check isKindOfClass: [NSRelationshipDescription class]])
            [result setObject: check forKey: [check name]];
    }

    return result;
}

- (NSArray *) relationshipsWithDestinationEntity: (NSEntityDescription *) entity
{
    NSMutableArray *result = [NSMutableArray array];

    for (NSPropertyDescription *check in [_properties allValues]) {
        if ([check isKindOfClass: [NSRelationshipDescription class]]) {
            if ([[check entity] isEqual: entity])
                [result addObject: check];
        }
    }

    return result;
}

- (BOOL) isKindOfEntity: (NSEntityDescription *) entity {
    return [self _isKindOfEntity: entity];
}

- (BOOL) _isKindOfEntity: (NSEntityDescription *) other {
    NSEntityDescription *check = self;

    for (; check != nil; check = check->_superentity)
        if (check == other || [[check name] isEqualToString: [other name]])
            return YES;

    return NO;
}

@end
