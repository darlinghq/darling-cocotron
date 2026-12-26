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
#import <Foundation/Foundation.h>

@class NSManagedObject, NSManagedObjectContext, NSManagedObjectModel,
        NSPropertyDescription, NSAttributeDescription;

@interface NSEntityDescription : NSObject <NSCoding, NSCopying> {
    NSString *_className;
    NSString *_name;
    NSManagedObjectModel *_model;
    NSMutableDictionary *_properties;
    NSMutableSet *_inheritedNames;
    NSMutableDictionary *_subentities;
    NSArray *_subentityOrder;
    NSArray *_indexes;
    NSEntityDescription *_superentity;
    NSDictionary *_userInfo;
    id _versionHashModifier;
    NSString *_renamingIdentifier;
    NSArray *_uniquenessConstraints;
    NSArray *_compoundIndexes;
    NSMutableDictionary *_selectorPropertyMap;
    BOOL _isAbstract;
    BOOL _hasBeenInstantiated;
    Class _preparedClass; // the class that has this entity's accessors
}

- (BOOL) _hasBeenInstantiated;

+ (NSEntityDescription *) entityForName: (NSString *) entityName
                 inManagedObjectContext: (NSManagedObjectContext *) moc;

+ insertNewObjectForEntityForName: (NSString *) entityName
           inManagedObjectContext: (NSManagedObjectContext *) moc;

- (NSManagedObjectModel *) managedObjectModel;

- (NSString *) name;
- (BOOL) isAbstract;
- (NSString *) managedObjectClassName;
- (NSArray *) properties;
- (NSArray *) subentities;
- (NSDictionary *) userInfo;

// The indexes of the entity, as NSFetchIndexDescriptions; they are recorded, the stores do not use them.
- (NSArray *) indexes;
- (void) setIndexes: (NSArray *) value;

- (NSData *) versionHash;
- (NSString *) versionHashModifier;
- (void) setVersionHashModifier: (NSString *) modifier;
- (NSString *) renamingIdentifier;
- (void) setRenamingIdentifier: (NSString *) value;
// Arrays of property names or descriptions. Recorded with the model; no store enforces or indexes them.
- (NSArray *) uniquenessConstraints;
- (void) setUniquenessConstraints: (NSArray *) value;
- (NSArray *) compoundIndexes;
- (void) setCompoundIndexes: (NSArray *) value;
- (void) setName: (NSString *) value;
- (void) setAbstract: (BOOL) value;
- (void) setManagedObjectClassName: (NSString *) value;
- (void) setProperties: (NSArray *) value;
- (void) setSubentities: (NSArray *) value;
- (void) setUserInfo: (NSDictionary *) value;

- (NSEntityDescription *) superentity;
- (NSDictionary *) subentitiesByName;
- (NSDictionary *) attributesByName;
- (BOOL) isKindOfEntity: (NSEntityDescription *) entity;
- (NSDictionary *) propertiesByName;
- (NSDictionary *) relationshipsByName;
- (NSArray *) relationshipsWithDestinationEntity:
        (NSEntityDescription *) entity;

@end
