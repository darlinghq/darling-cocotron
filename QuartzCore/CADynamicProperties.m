/*
 This file is part of Darling.

 Copyright (C) 2026 Lubos Dolezel

 Darling is free software: you can redistribute it and/or modify
 it under the terms of the GNU General Public License as published by
 the Free Software Foundation, either version 3 of the License, or
 (at your option) any later version.

 Darling is distributed in the hope that it will be useful,
 but WITHOUT ANY WARRANTY; without even the implied warranty of
 MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 GNU General Public License for more details.

 You should have received a copy of the GNU General Public License
 along with Darling.  If not, see <http://www.gnu.org/licenses/>.
*/

#import "CADynamicProperties.h"
#import "CALayerInternal.h"
#import <objc/message.h>
#import <objc/runtime.h>
#include <stdlib.h>
#include <string.h>

// What an accessor needs to know about its property
@interface CADynamicProperty : NSObject {
@public
    NSString *name;
    char *type;
    SEL getter, setter; // no setter if it is read-only
    BOOL isObject;      // an object or a Core Foundation type
    BOOL copies, weak;
    BOOL references; // the object is not retained
}
@end

@implementation CADynamicProperty
- (void) dealloc {
    [name release];
    free(type);
    [super dealloc];
}
@end

// Holds the value of a property that does not retain it
@interface CADynamicReference : NSObject {
@public
    id object;
    BOOL weak;
}
@end

@implementation CADynamicReference
- (void) dealloc {
    if (weak)
        objc_storeWeak(&object, nil);
    [super dealloc];
}
@end

static char dynamicPropertiesKey;

static char *copyAttribute(objc_property_t property, const char *name, BOOL *found) {
    char *value = property_copyAttributeValue(property, name);

    *found = value != NULL;
    return value;
}

static BOOL hasAttribute(objc_property_t property, const char *name) {
    BOOL found;

    free(copyAttribute(property, name, &found));
    return found;
}

static SEL accessorSelector(objc_property_t property, const char *attribute, NSString *standard) {
    BOOL found;
    char *name = copyAttribute(property, attribute, &found);
    SEL selector = found ? sel_registerName(name) : NSSelectorFromString(standard);

    free(name);
    return selector;
}

static BOOL isCoreFoundationType(const char *type) {
    // An opaque struct has no members in its encoding; ^{CGPoint=dd} is a plain pointer.
    return (strncmp(type, "^{CG", 4) == 0 || strncmp(type, "^{__C", 5) == 0) && strstr(type, "=}") != NULL;
}

static IMP accessorForProperty(CADynamicProperty *property, BOOL setter);

// nil if the layer does not supply the accessors: the type is not one it can hold, or CALayer has the property
static CADynamicProperty *dynamicProperty(objc_property_t property) {
    BOOL typed;
    CADynamicProperty *result;

    if (!hasAttribute(property, "D"))
        return nil;
    result = [[[CADynamicProperty alloc] init] autorelease];
    result->name = [[NSString alloc] initWithUTF8String: property_getName(property)];
    result->type = copyAttribute(property, "T", &typed);
    if (!typed)
        return nil;
    if (result->type[0] == 'r') // const
        memmove(result->type, result->type + 1, strlen(result->type));
    result->copies = hasAttribute(property, "C");
    result->weak = hasAttribute(property, "W");
    // A Core Foundation type cannot be declared retained, but its value is kept (observed on macOS 26.7.3)
    result->isObject = result->type[0] == '@' || isCoreFoundationType(result->type);
    result->references = result->type[0] == '@' && !result->copies && !hasAttribute(property, "&");
    result->getter = accessorSelector(property, "G", result->name);
    if (!hasAttribute(property, "R")) {
        NSString *first = [[result->name substringToIndex: 1] uppercaseString];
        result->setter = accessorSelector(property, "S", [NSString stringWithFormat: @"set%@%@:", first,
                                                                   [result->name substringFromIndex: 1]]);
    }
    if (accessorForProperty(result, NO) == NULL || [CALayer instancesRespondToSelector: result->getter])
        return nil;
    return result;
}

// The dynamic properties a class itself declares, by name (after a dot) and by the selectors of their accessors
static NSDictionary *dynamicPropertiesOfClass(Class class) {
    @synchronized(class) {
        NSMutableDictionary *result = objc_getAssociatedObject(class, &dynamicPropertiesKey);
        if (result != nil)
            return result;

        // Classes of this framework say @dynamic for methods they forward, as CAMetalLayer does without Metal.
        const char *image = class_getImageName(class), *own = class_getImageName([CALayer class]);
        BOOL isOwn = image != NULL && own != NULL && strcmp(image, own) == 0;
        unsigned int count = 0;
        objc_property_t *properties = isOwn ? NULL : class_copyPropertyList(class, &count);
        result = [NSMutableDictionary dictionary];
        for (unsigned int i = 0; i < count; i++) {
            CADynamicProperty *property = dynamicProperty(properties[i]);

            if (property == nil)
                continue;
            [result setObject: property forKey: [@"." stringByAppendingString: property->name]];
            [result setObject: property forKey: NSStringFromSelector(property->getter)];
            if (property->setter != NULL)
                [result setObject: property forKey: NSStringFromSelector(property->setter)];
        }
        free(properties);
        objc_setAssociatedObject(class, &dynamicPropertiesKey, result, OBJC_ASSOCIATION_RETAIN);
        return result;
    }
}

static CADynamicProperty *findProperty(Class class, NSString *key, Class *owner) {
    for (; class != Nil && class != [CALayer class]; class = class_getSuperclass(class)) {
        CADynamicProperty *property = [dynamicPropertiesOfClass(class) objectForKey: key];
        if (property != nil) {
            if (owner != NULL)
                *owner = class;
            return property;
        }
    }
    return nil;
}

static CADynamicProperty *propertyOfAccessor(id self, SEL selector) {
    CADynamicProperty *property = findProperty(object_getClass(self), NSStringFromSelector(selector), NULL);

    if (property == nil) // the method was put under another name
        [self doesNotRecognizeSelector: selector];
    return property;
}

// NSPoint, NSSize and NSRect are structs of their own on 32 bit.
static BOOL isSameType(const char *type, const char *known) {
    if (strcmp(type, known) == 0)
        return YES;
    if (strncmp(type, "{_NS", 4) != 0 || strncmp(known, "{CG", 3) != 0)
        return NO;
    size_t length = strcspn(type + 4, "=") + 1;
    return strncmp(type + 4, known + 3, length) == 0;
}

// What a property reads as that was not set and has no default
static id zeroForType(const char *type) {
    CGAffineTransform affine = CGAffineTransformIdentity;

    if (isSameType(type, @encode(CATransform3D)))
        return [NSValue valueWithCATransform3D: CATransform3DIdentity];
    if (isSameType(type, @encode(CGAffineTransform)))
        return [NSValue valueWithBytes: &affine objCType: @encode(CGAffineTransform)];
    if (type[0] == '{') {
        char zeros[sizeof(CATransform3D)] = {0}; // the largest
        return [NSValue valueWithBytes: zeros objCType: type];
    }
    return [NSNumber numberWithInt: 0];
}

static BOOL hasOurSetter(Class class, CADynamicProperty *property);

// Stands for nil, which is not the same as no value: that one is the default
static id nilValue(void) {
    return [CADynamicProperty class];
}

static id valueOfProperty(CALayer *self, CADynamicProperty *property) {
    id value = [_CALayerValues(self, NO) objectForKey: property->name];

    if (value == nil)
        value = [[self class] defaultValueForKey: property->name];
    else if (value == nilValue())
        value = nil;
    else if ([value isKindOfClass: [CADynamicReference class]]) {
        // Not retained and autoreleased: the object may be in its -dealloc.
        CADynamicReference *reference = value;
        return reference->weak ? objc_loadWeak(&reference->object) : reference->object;
    }
    return value != nil || property->isObject ? [[value retain] autorelease] : zeroForType(property->type);
}

static void setValueOfProperty(CALayer *self, CADynamicProperty *property, id value) {
    NSString *key = property->name;
    id old = valueOfProperty(self, property), stored = value;

    // A referenced object may be gone, so it is only compared.
    if (old == value || (!property->references && [old isEqual: value]))
        return;
    BOOL notifies = hasOurSetter([self class], property);
    [self _requestImplicitActionForKey: key];
    if (notifies)
        [self willChangeValueForKey: key];
    if (value == nil)
        stored = nilValue();
    else if (property->copies)
        stored = [[value copy] autorelease];
    else if (property->references) {
        CADynamicReference *reference = [[[CADynamicReference alloc] init] autorelease];
        reference->weak = property->weak;
        if (property->weak)
            objc_storeWeak(&reference->object, value);
        else
            reference->object = value;
        stored = reference;
    }
    [_CALayerValues(self, YES) setObject: stored forKey: key];
    if (notifies)
        [self didChangeValueForKey: key];
    if ([[self class] needsDisplayForKey: key])
        [self setNeedsDisplay];
    [self _startContextTimer];
}

#define ACCESSORS(kind, ctype, unbox, box)                                                                             \
    static ctype get##kind(CALayer *self, SEL _cmd) {                                                                  \
        id value = valueOfProperty(self, propertyOfAccessor(self, _cmd));                                              \
        return unbox;                                                                                                  \
    }                                                                                                                  \
    static void set##kind(CALayer *self, SEL _cmd, ctype value) {                                                      \
        setValueOfProperty(self, propertyOfAccessor(self, _cmd), box);                                                 \
    }

ACCESSORS(Object, id, value, value)
ACCESSORS(Char, char, [value charValue], [NSNumber numberWithChar: value])
ACCESSORS(UnsignedChar, unsigned char, [value unsignedCharValue], [NSNumber numberWithUnsignedChar: value])
ACCESSORS(Short, short, [value shortValue], [NSNumber numberWithShort: value])
ACCESSORS(UnsignedShort, unsigned short, [value unsignedShortValue], [NSNumber numberWithUnsignedShort: value])
ACCESSORS(Int, int, [value intValue], [NSNumber numberWithInt: value])
ACCESSORS(UnsignedInt, unsigned int, [value unsignedIntValue], [NSNumber numberWithUnsignedInt: value])
ACCESSORS(Long, long, [value longValue], [NSNumber numberWithLong: value])
ACCESSORS(UnsignedLong, unsigned long, [value unsignedLongValue], [NSNumber numberWithUnsignedLong: value])
ACCESSORS(LongLong, long long, [value longLongValue], [NSNumber numberWithLongLong: value])
ACCESSORS(UnsignedLongLong, unsigned long long, [value unsignedLongLongValue], [NSNumber numberWithUnsignedLongLong: value])
ACCESSORS(Float, float, [value floatValue], [NSNumber numberWithFloat: value])
ACCESSORS(Double, double, [value doubleValue], [NSNumber numberWithDouble: value])
ACCESSORS(Bool, bool, [value boolValue], [NSNumber numberWithBool: value])

#define STRUCT_ACCESSORS(ctype)                                                                                        \
    static ctype unbox##ctype(id value) {                                                                              \
        ctype result = {0};                                                                                            \
        if ([value isKindOfClass: [NSValue class]] && isSameType([value objCType], @encode(ctype)))                    \
            [value getValue: &result];                                                                                 \
        return result;                                                                                                 \
    }                                                                                                                  \
    ACCESSORS(ctype, ctype, unbox##ctype(value), [NSValue valueWithBytes: &value objCType: @encode(ctype)])

STRUCT_ACCESSORS(CGPoint)
STRUCT_ACCESSORS(CGSize)
STRUCT_ACCESSORS(CGRect)
STRUCT_ACCESSORS(CGAffineTransform)
STRUCT_ACCESSORS(CATransform3D)

static const struct {
    const char *type;
    IMP getter, setter;
} accessors[] = {
#define TYPE(kind, ctype) {@encode(ctype), (IMP) get##kind, (IMP) set##kind}
        TYPE(Char, char),
        TYPE(UnsignedChar, unsigned char),
        TYPE(Short, short),
        TYPE(UnsignedShort, unsigned short),
        TYPE(Int, int),
        TYPE(UnsignedInt, unsigned int),
        TYPE(Long, long),
        TYPE(UnsignedLong, unsigned long),
        TYPE(LongLong, long long),
        TYPE(UnsignedLongLong, unsigned long long),
        TYPE(Float, float),
        TYPE(Double, double),
        TYPE(Bool, bool),
        TYPE(CGPoint, CGPoint),
        TYPE(CGSize, CGSize),
        TYPE(CGRect, CGRect),
        TYPE(CGAffineTransform, CGAffineTransform),
        TYPE(CATransform3D, CATransform3D),
};

static IMP accessorForProperty(CADynamicProperty *property, BOOL setter) {
    if (property->isObject)
        return setter ? (IMP) setObject : (IMP) getObject;
    for (size_t i = 0; i < sizeof(accessors) / sizeof(accessors[0]); i++) {
        if (isSameType(property->type, accessors[i].type))
            return setter ? accessors[i].setter : accessors[i].getter;
    }
    return NULL;
}

static CADynamicProperty *propertyNamed(Class class, NSString *name) {
    if (class == [CALayer class] || name == nil)
        return nil;
    return findProperty(class, [@"." stringByAppendingString: name], NULL);
}

// NO if the class has a setter of its own, which key-value observing then watches
static BOOL hasOurSetter(Class class, CADynamicProperty *property) {
    return property->setter != NULL &&
           class_getMethodImplementation(class, property->setter) == accessorForProperty(property, YES);
}

@implementation CALayer (CADynamicProperties)

+ (BOOL) resolveInstanceMethod: (SEL) selector {
    Class owner = Nil;
    CADynamicProperty *property = findProperty(self, NSStringFromSelector(selector), &owner);
    BOOL setter = property != nil && property->setter == selector;

    if (property == nil)
        return [super resolveInstanceMethod: selector];
    class_addMethod(owner, selector, accessorForProperty(property, setter),
                    [[NSString stringWithFormat: setter ? @"v@:%s" : @"%s@:", property->type] UTF8String]);
    return YES;
}

// Our setter sends the notifications itself.
+ (BOOL) automaticallyNotifiesObserversForKey: (NSString *) key {
    CADynamicProperty *property = propertyNamed(self, key);

    return (property == nil || !hasOurSetter(self, property)) && [super automaticallyNotifiesObserversForKey: key];
}

- (void) setNilValueForKey: (NSString *) key {
    CADynamicProperty *property = propertyNamed(object_getClass(self), key);

    if (property != nil && !property->isObject)
        [self setValue: zeroForType(property->type) forKey: key];
    else
        [super setNilValueForKey: key];
}

- (BOOL) _hasDynamicPropertyForKey: (NSString *) key {
    return propertyNamed(object_getClass(self), key) != nil;
}

- (const char *) _structTypeOfDynamicPropertyForKey: (NSString *) key {
    CADynamicProperty *property = propertyNamed(object_getClass(self), key);

    return property != nil && property->type[0] == '{' ? property->type : NULL;
}

- (BOOL) _getDynamicValue: (id *) value forKey: (NSString *) key {
    CADynamicProperty *property = propertyNamed(object_getClass(self), key);

    if (property == nil || property->type[0] != '^')
        return NO;
    *value = ((id(*)(id, SEL)) objc_msgSend)(self, property->getter);
    return YES;
}

- (BOOL) _setDynamicValue: (id) value forKey: (NSString *) key {
    CADynamicProperty *property = propertyNamed(object_getClass(self), key);

    if (property == nil)
        return NO;
    if (property->setter == NULL) // read-only: macOS 26.7.3 ignores it
        return YES;
    if (property->type[0] != '^')
        return NO;
    ((void (*)(id, SEL, id)) objc_msgSend)(self, property->setter, value);
    return YES;
}

static BOOL canArchive(id value) {
    if ([value isKindOfClass: [NSDictionary class]] && !canArchive([value allValues]))
        return NO;
    if ([value isKindOfClass: [NSArray class]] || [value isKindOfClass: [NSSet class]] ||
        [value isKindOfClass: [NSDictionary class]]) {
        for (id element in value) {
            if (!canArchive(element))
                return NO;
        }
    }
    return [value conformsToProtocol: @protocol(NSSecureCoding)];
}

- (void) _encodeDynamicProperties: (CAArchiveWriter *) writer {
    NSDictionary *values = [[_CALayerValues(self, NO) copy] autorelease];

    for (NSString *key in values) {
        CADynamicProperty *property = propertyNamed(object_getClass(self), key);
        id value = [values objectForKey: key];

        // An object that is not retained is not archived either. macOS 26.7.3 puts NSNull in the place of one
        // that has no secure coding; here the property is then not set.
        if (property == nil || value == nilValue() || [value isKindOfClass: [CADynamicReference class]])
            continue;
        const char *type = property->type;
        if (strncmp(type, "^{CGColor=", 10) == 0)
            [writer encodeColor: (CGColorRef) value forKey: key];
        else if (strncmp(type, "^{CGPath=", 9) == 0)
            [writer encodePath: (CGPathRef) value forKey: key];
        else if (strncmp(type, "^{CGImage=", 10) == 0)
            [writer encodeContents: value forKey: key];
        else if (isSameType(type, @encode(CGPoint)))
            [writer encodePoint: unboxCGPoint(value) forKey: key];
        else if (isSameType(type, @encode(CGSize)))
            [writer encodeSize: unboxCGSize(value) forKey: key];
        else if (isSameType(type, @encode(CGRect)))
            [writer encodeRect: unboxCGRect(value) forKey: key];
        else if (isSameType(type, @encode(CATransform3D)))
            [writer encodeTransform: unboxCATransform3D(value) forKey: key];
        else if (isSameType(type, @encode(CGAffineTransform)))
            [writer encodeTransform: CATransform3DMakeAffineTransform(unboxCGAffineTransform(value)) forKey: key];
        else if (canArchive(value))
            [writer encodeObject: value forKey: key];
    }
}

// The class an object property is declared with, and those of property lists
static NSSet *classesOfProperty(CADynamicProperty *property) {
    NSMutableSet *classes = [NSMutableSet setWithObjects: [NSNumber class], [NSString class], [NSArray class],
                                                          [NSDictionary class], [NSData class], [NSDate class], nil];
    NSArray *parts = [[NSString stringWithUTF8String: property->type] componentsSeparatedByString: @"\""];
    // @"Name<Protocol>"
    NSString *name = [parts count] > 1 ? [parts objectAtIndex: 1] : @"";
    Class class = NSClassFromString([[name componentsSeparatedByString: @"<"] objectAtIndex: 0]);

    if (class != Nil)
        [classes addObject: class];
    return classes;
}

static id copyDecodedValue(CAArchiveReader *reader, CADynamicProperty *property) {
    NSString *key = property->name;
    const char *type = property->type;
    CGPoint point;
    CGSize size;
    CGRect rect;
    CATransform3D transform;

    if (strncmp(type, "^{CGColor=", 10) == 0)
        return (id) [reader copyColorForKey: key];
    if (strncmp(type, "^{CGPath=", 9) == 0)
        return (id) [reader copyPathForKey: key];
    if (type[0] == '^')
        return [reader copyContentsForKey: key];
    if (isSameType(type, @encode(CGPoint)))
        return [reader decodePoint: &point forKey: key]
                       ? [[NSValue alloc] initWithBytes: &point objCType: @encode(CGPoint)] : nil;
    if (isSameType(type, @encode(CGSize)))
        return [reader decodeSize: &size forKey: key]
                       ? [[NSValue alloc] initWithBytes: &size objCType: @encode(CGSize)] : nil;
    if (isSameType(type, @encode(CGRect)))
        return [reader decodeRect: &rect forKey: key]
                       ? [[NSValue alloc] initWithBytes: &rect objCType: @encode(CGRect)] : nil;
    if (isSameType(type, @encode(CATransform3D)))
        return [reader decodeTransform: &transform forKey: key]
                       ? [[NSValue alloc] initWithBytes: &transform objCType: @encode(CATransform3D)] : nil;
    if (isSameType(type, @encode(CGAffineTransform))) {
        if (![reader decodeTransform: &transform forKey: key])
            return nil;
        CGAffineTransform affine = CATransform3DGetAffineTransform(transform);
        return [[NSValue alloc] initWithBytes: &affine objCType: @encode(CGAffineTransform)];
    }
    return [[reader decodeObjectOfClasses: classesOfProperty(property) forKey: key] retain];
}

- (void) _decodeDynamicProperties: (CAArchiveReader *) reader {
    for (Class class = object_getClass(self); class != Nil && class != [CALayer class];
         class = class_getSuperclass(class)) {
        for (NSString *key in dynamicPropertiesOfClass(class)) {
            if (![key hasPrefix: @"."] || ![reader containsKey: [key substringFromIndex: 1]])
                continue;
            CADynamicProperty *property = propertyNamed(object_getClass(self), [key substringFromIndex: 1]);
            id value = property != nil ? copyDecodedValue(reader, property) : nil;
            if (value != nil)
                [_CALayerValues(self, YES) setObject: value forKey: property->name];
            [value release];
        }
    }
}

@end
