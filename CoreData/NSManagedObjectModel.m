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
#import <CoreData/NSEntityDescription.h>
#import <CoreData/NSFetchedPropertyDescription.h>
#import <CoreData/NSFetchRequest.h>
#import <CoreData/NSManagedObjectModel.h>
#import <CoreData/NSPersistentStoreCoordinator.h>
#import <CoreData/NSRelationshipDescription.h>

#import <Foundation/NSBundle.h>
#import <Foundation/NSDictionary.h>
#import <Foundation/NSFileManager.h>
#import <Foundation/NSIndexSet.h>
#import <Foundation/NSKeyedUnarchiver.h>
#import <Foundation/NSPredicate.h>
#import <Foundation/NSRaise.h>
#import <Foundation/NSString.h>
#import <Foundation/NSURL.h>
#import "NSEntityDescription-Private.h"
#import "NSManagedObjectContext-Private.h"
#import "NSManagedObjectModel-Private.h"

@interface NSRelationshipDescription (ModelMergePrivate)
- (NSString *) _destinationEntityName;
- (NSString *) _inverseRelationshipName;
@end

static NSMutableSet *LiveModels;

@implementation NSManagedObjectModel

- (void)_inheritProperties {
    for (NSEntityDescription *entity in [_entities allValues])
        if ([entity superentity] == nil)
            [entity _inheritProperties];
}

- (void)_registerLiveModel {
    @synchronized([NSManagedObjectModel class]) {
        if (!LiveModels) LiveModels = [NSMutableSet new];
        [LiveModels addObject:[NSValue valueWithNonretainedObject:self]];
    }
}

+ (NSEntityDescription *)_entityForManagedClass:(Class)managedClass entityName:(NSString **)entityName {
    NSMutableArray *matches = [NSMutableArray array];
    @synchronized(self) {
        for (NSValue *reference in LiveModels)
            for (NSEntityDescription *entity in [[reference nonretainedObjectValue] entities])
                if (NSClassFromString([entity managedObjectClassName]) == managedClass)
                    [matches addObject:entity];
    }
    NSSet *names = [NSSet setWithArray:[matches valueForKey:@"name"]];
    if (entityName)
        *entityName = [names count] == 1 ? [names anyObject] : @"";
#ifdef __BLOCKS__
    // QUIRK: if several models in use have the class, a block of a context gets the entity in the model of that context. Not documented. Evidence: black-box observation on macOS 26.7.3 (tier 2).
    // Test: tests/coredata-entity-in-block.m
    NSManagedObjectContext *context = [NSManagedObjectContext _contextOfCurrentBlock];
    if (context && [matches count] > 1) {
        NSManagedObjectModel *model = [[context persistentStoreCoordinator] managedObjectModel];
        NSIndexSet *others = [matches indexesOfObjectsPassingTest:^BOOL(id entity, NSUInteger index, BOOL *stop) {
            return [entity managedObjectModel] != model;
        }];
        [matches removeObjectsAtIndexes:others];
    }
#endif
    if ([matches count] == 1)
        return [matches lastObject];
    NSLog(@"CoreData: error: +[%@ entity] %@", managedClass, [matches count] == 0
          ? @"no model in use has an entity of this class" : @"several entities of models in use have this class");
    return nil;
}

- (void)dealloc {
    @synchronized([NSManagedObjectModel class]) {
        [LiveModels removeObject:[NSValue valueWithNonretainedObject:self]];
    }
    [_entities release];
    [_fetchRequestTemplates release];
    [_configurations release];
    [_versionIdentifiers release];
    [_localizationDictionary release];
    [super dealloc];
}

+ (NSManagedObjectModel *) modelByMergingModels: (NSArray *) models {
    NSManagedObjectModel *result = [[[NSManagedObjectModel alloc] init] autorelease];
    NSMutableArray *entities = [NSMutableArray array];
    NSMutableArray *sourceEntities = [NSMutableArray array];
    NSMutableDictionary *entityByName = [NSMutableDictionary dictionary];

    for (NSManagedObjectModel *merge in models) {
        for (NSEntityDescription *entity in [merge entities]) {
            NSEntityDescription *copied = [[entity copy] autorelease];
            NSString *name = [copied name];
            if ([name length] && [entityByName objectForKey: name] == nil)
                [entityByName setObject: copied forKey: name];
            [entities addObject: copied];
            [sourceEntities addObject: entity];
        }
    }

    [result setEntities: entities];

    for (NSUInteger i = 0; i < [sourceEntities count]; i++) {
        NSEntityDescription *src = [sourceEntities objectAtIndex: i];
        NSEntityDescription *dst = [entities objectAtIndex: i];
        NSArray *srcSubs = [src subentities];
        if ([srcSubs count] > 0) {
            NSMutableArray *mappedSubs =
                    [NSMutableArray arrayWithCapacity: [srcSubs count]];
            for (NSEntityDescription *sub in srcSubs) {
                NSString *subName = [sub name];
                NSEntityDescription *mappedSub =
                        [subName length] ? [entityByName objectForKey: subName] : nil;
                if (mappedSub != nil)
                    [mappedSubs addObject: mappedSub];
            }
            if ([mappedSubs count] > 0)
                [dst setSubentities: mappedSubs];
        }
    }

    // Wired only when every entity has its sub-entities, and through own properties only, whatever the order of the
    // entities: the copies the sub-entities hold are brought up to date at the end.
    for (NSUInteger i = 0; i < [sourceEntities count]; i++) {
        NSEntityDescription *src = [sourceEntities objectAtIndex: i];
        NSEntityDescription *dst = [entities objectAtIndex: i];

        NSDictionary *srcRels = [src relationshipsByName];
        for (NSString *relName in srcRels) {
            NSRelationshipDescription *srcRel = [srcRels objectForKey: relName];
            NSRelationshipDescription *dstRel = [[dst _ownPropertiesByName] objectForKey: relName];
            NSString *destName = [[srcRel destinationEntity] name];
            if (![destName length])
                destName = [srcRel _destinationEntityName];
            NSEntityDescription *mappedDest =
                    [destName length] ? [entityByName objectForKey: destName] : nil;
            if (mappedDest != nil)
                [dstRel setDestinationEntity: mappedDest];
        }

        for (NSPropertyDescription *prop in [[dst _ownPropertiesByName] allValues]) {
            if ([prop isKindOfClass: [NSFetchedPropertyDescription class]]) {
                NSFetchedPropertyDescription *fetched =
                        (NSFetchedPropertyDescription *) prop;
                NSFetchRequest *req = [fetched fetchRequest];
                NSString *entName = [req entityName];
                NSEntityDescription *mappedEnt =
                        [entName length] ? [entityByName objectForKey: entName] : nil;
                if (mappedEnt != nil)
                    [req setEntity: mappedEnt];
            }
        }
    }

    for (NSUInteger i = 0; i < [sourceEntities count]; i++) {
        NSEntityDescription *src = [sourceEntities objectAtIndex: i];
        NSEntityDescription *dst = [entities objectAtIndex: i];
        NSDictionary *srcRels = [src relationshipsByName];
        NSDictionary *dstRels = [dst relationshipsByName];
        for (NSString *relName in srcRels) {
            NSRelationshipDescription *srcRel = [srcRels objectForKey: relName];
            NSRelationshipDescription *dstRel = [dstRels objectForKey: relName];
            NSEntityDescription *mappedDest = [dstRel destinationEntity];
            NSString *invName = [[srcRel inverseRelationship] name];
            if (![invName length])
                invName = [srcRel _inverseRelationshipName];
            if (mappedDest != nil && [invName length]) {
                NSRelationshipDescription *mappedInv = nil;
                for (NSEntityDescription *e = mappedDest;
                     e != nil && mappedInv == nil;
                     e = [e superentity]) {
                    // the declaring entity's property, not a sub-entity's copy of it
                    mappedInv = [[e _ownPropertiesByName] objectForKey: invName];
                }
                if (mappedInv != nil)
                    [dstRel setInverseRelationship: mappedInv];
            }
        }
    }

    NSMutableSet *identifiers = [NSMutableSet set];
    for (NSManagedObjectModel *merge in models)
        [identifiers unionSet: [merge versionIdentifiers]];
    [result setVersionIdentifiers: identifiers];

    for (NSManagedObjectModel *merge in models) {
        for (NSString *tplName in merge->_fetchRequestTemplates) {
            NSFetchRequest *req =
                    [[[merge->_fetchRequestTemplates objectForKey: tplName] copy] autorelease];
            NSString *entName = [req entityName];
            NSEntityDescription *mappedEnt =
                    [entName length] ? [entityByName objectForKey: entName] : nil;
            if (mappedEnt != nil)
                [req setEntity: mappedEnt];
            [result setFetchRequestTemplate: req forName: tplName];
        }
        for (NSString *cfg in [merge configurations]) {
            NSMutableArray *mergedCfg = [NSMutableArray array];
            NSArray *existingCfg = [result entitiesForConfiguration: cfg];
            if (existingCfg != nil)
                [mergedCfg addObjectsFromArray: existingCfg];
            for (NSEntityDescription *ent in [merge entitiesForConfiguration: cfg]) {
                NSString *entName = [ent name];
                NSEntityDescription *mapped =
                        [entName length] ? [entityByName objectForKey: entName] : nil;
                if (mapped != nil && ![mergedCfg containsObject: mapped])
                    [mergedCfg addObject: mapped];
            }
            [result setEntities: mergedCfg forConfiguration: cfg];
        }
    }

    // the relationships were wired after the sub-entities took their copies
    [result _inheritProperties];

    return result;
}

+ (NSManagedObjectModel *) mergedModelFromBundles: (NSArray *) bundles {
    NSMutableArray *models = [NSMutableArray array];

    if (bundles == nil)
        bundles = [NSArray arrayWithObject: [NSBundle mainBundle]];

    for (NSBundle *bundle in bundles) {
        NSMutableArray *paths = [NSMutableArray array];
        NSArray *momds = [bundle pathsForResourcesOfType: @"momd"
                                             inDirectory: nil];
        if (momds != nil)
            [paths addObjectsFromArray: momds];
        NSArray *moms = [bundle pathsForResourcesOfType: @"mom"
                                            inDirectory: nil];
        if (moms != nil)
            [paths addObjectsFromArray: moms];

        for (NSString *path in paths) {
            NSURL *url = [NSURL fileURLWithPath: path];
            NSManagedObjectModel *model =
                    [[NSManagedObjectModel alloc] initWithContentsOfURL: url];

            if (model == nil)
                NSLog(@"-[%@ initWithContentsOfURL:] failed. url=%@", self,
                      url);

            if (model != nil) {
                [models addObject: model];
                [model release];
            }
        }
    }

    return [self modelByMergingModels: models];
}

- init {
    _entities = [[NSMutableDictionary alloc] init];
    _fetchRequestTemplates = [[NSMutableDictionary alloc] init];
    _configurations = [[NSMutableDictionary alloc] init];
    return self;
}

- initWithCoder: (NSCoder *) coder {
    if (![coder allowsKeyedCoding])
        [NSException raise: NSInvalidArgumentException
                    format: @"%@ can not initWithCoder:%@", [self class],
                            [coder class]];

    NSDictionary *decoded = [coder decodeObjectForKey: @"NSEntities"];
    _entities = [[NSMutableDictionary alloc] init];
    for (NSEntityDescription *entity in [decoded allValues]) {
        if ([[entity name] length]) {
            [_entities setObject:entity forKey:[entity name]];
            [entity _setManagedObjectModel:self];
        }
    }

    _fetchRequestTemplates =
            [[coder decodeObjectForKey: @"NSFetchRequestTemplates"] retain];
    _versionIdentifiers =
            [[coder decodeObjectForKey: @"NSVersionIdentifiers"] retain];
    NSDictionary *configurations = [coder decodeObjectForKey: @"NSConfigurations"];
    _configurations = [[NSMutableDictionary alloc] initWithCapacity: [configurations count]];
    for (NSString *name in configurations) {
        NSSet *members = [configurations objectForKey: name];
        if ([members isKindOfClass: [NSSet class]])
            [_configurations setObject: [members allObjects] forKey: name];
    }
    // not in -[NSEntityDescription initWithCoder:]: entities refer to each other and are complete only now
    [self _inheritProperties];
    return self;
}

- (void) encodeWithCoder: (NSCoder *) coder {
    if (![coder allowsKeyedCoding])
        [NSException raise: NSInvalidArgumentException format: @"%@ requires keyed coding", [self class]];

    [coder encodeObject: _entities forKey: @"NSEntities"];
    [coder encodeObject: _fetchRequestTemplates forKey: @"NSFetchRequestTemplates"];
    [coder encodeObject: _versionIdentifiers forKey: @"NSVersionIdentifiers"];
    if ([_configurations count]) {
        NSMutableDictionary *configurations = [NSMutableDictionary dictionaryWithCapacity: [_configurations count]];
        for (NSString *name in _configurations)
            [configurations setObject: [NSSet setWithArray: [_configurations objectForKey: name]] forKey: name];
        [coder encodeObject: configurations forKey: @"NSConfigurations"];
    }
}

static NSString *soleModelNameInPackage(NSURL *url) {
    NSString *found = nil;
    for (NSString *name in [[NSFileManager defaultManager] contentsOfDirectoryAtPath: [url path] error: NULL]) {
        if (![[name pathExtension] isEqualToString: @"mom"])
            continue;
        if (found != nil)
            return nil;
        found = [name stringByDeletingPathExtension];
    }
    return found;
}

- initWithContentsOfURL: (NSURL *) url {
    [self dealloc];

    if ([[url pathExtension] isEqualToString: @"momd"]) {
        NSURL *versionInfoURL = [url URLByAppendingPathComponent: @"VersionInfo.plist"];
        NSDictionary *versionInfo = [NSDictionary dictionaryWithContentsOfURL: versionInfoURL];
        NSString *version = [versionInfo objectForKey: @"NSManagedObjectModel_CurrentVersionName"];
        if (version == nil) {
            // A package of one model version has no current version name (momc writes only the
            // version hashes then): its one .mom is the model.
            version = soleModelNameInPackage(url);
            if (version == nil)
                return nil;
        }
        if (![version isKindOfClass: [NSString class]] || [version length] == 0 ||
            ![version isEqualToString: [version lastPathComponent]] ||
            [version isEqualToString: @"."] || [version isEqualToString: @".."])
            return nil;
        url = [url URLByAppendingPathComponent: [version stringByAppendingPathExtension: @"mom"]];
    }

    NSData *data = [[NSData alloc] initWithContentsOfURL: url];

    if (data == nil) {
        return nil;
    }

    NSKeyedUnarchiver *unarchiver =
            [[NSKeyedUnarchiver alloc] initForReadingWithData: data];
    NSManagedObjectModel *result =
            [[unarchiver decodeObjectForKey: @"root"] retain];

    [unarchiver release];
    [data release];

    return result;
}

- (NSArray *) entities {
    return [_entities allValues];
}

- (NSSet *) versionIdentifiers {
    return _versionIdentifiers != nil ? _versionIdentifiers : [NSSet set];
}

- (void) setVersionIdentifiers: (NSSet *) identifiers {
    identifiers = [identifiers copy];
    [_versionIdentifiers release];
    _versionIdentifiers = identifiers;
}

- (NSDictionary *) fetchRequestTemplatesByName {
    return [NSDictionary dictionaryWithDictionary: _fetchRequestTemplates];
}

- copyWithZone: (NSZone *) zone {
    NSManagedObjectModel *copy = [[NSManagedObjectModel allocWithZone: zone] init];
    copy->_entities = [_entities mutableCopyWithZone: zone];
    copy->_fetchRequestTemplates = [_fetchRequestTemplates mutableCopyWithZone: zone];
    copy->_configurations = [_configurations mutableCopyWithZone: zone];
    copy->_localizationDictionary = [_localizationDictionary copyWithZone: zone];
    copy->_versionIdentifiers = [_versionIdentifiers copyWithZone: zone];
    return copy;
}

- (NSDictionary *) entitiesByName {
    return _entities;
}

- (NSDictionary *) localizationDictionary {
    return _localizationDictionary;
}

- (void) setEntities: (NSArray *) entities {
    if (_inUse)
        [NSException raise:NSInvalidArgumentException format:@"The managed object model is in use."];
    NSMutableDictionary *configured = [NSMutableDictionary dictionary];
    for (NSEntityDescription *entity in entities) {
        if (![entity isKindOfClass:[NSEntityDescription class]] || ![[entity name] length] ||
            ([entity managedObjectModel] && [entity managedObjectModel] != self) ||
            [configured objectForKey:[entity name]])
            [NSException raise:NSInvalidArgumentException format:@"Invalid or duplicate model entity."];
        [configured setObject:entity forKey:[entity name]];
    }
    for (NSEntityDescription *entity in [_entities allValues])
        if ([configured objectForKey:[entity name]] != entity)
            [entity _setManagedObjectModel:nil];
    for (NSEntityDescription *entity in [configured allValues])
        [entity _setManagedObjectModel:self];
    [_entities release];
    _entities = [configured retain];
}

- (void)_renameEntity:(NSEntityDescription *)entity from:(NSString *)oldName to:(NSString *)newName {
    NSEntityDescription *existing = [_entities objectForKey:newName];
    if (existing && existing != entity)
        [NSException raise:NSInvalidArgumentException format:@"Entity names must be unique within a model."];
    [_entities setObject:entity forKey:newName];
    if (oldName && ![oldName isEqual:newName])
        [_entities removeObjectForKey:oldName];
}

- (void)_setInUse {
    // Coordinators may be made for one model on several threads: none returns before the entities are complete.
    @synchronized(self) {
        // a parent's property may have changed since the sub-entities took their copies
        if (!_inUse)
            [self _inheritProperties];
        _inUse = YES;
        for (NSEntityDescription *entity in [_entities allValues])
            [entity _setInUse];
        [self _registerLiveModel];
    }
}

- (void) setLocalizationDictionary: (NSDictionary *) dictionary {
    dictionary = [dictionary copy];
    [_localizationDictionary release];
    _localizationDictionary = dictionary;
}

- (NSArray *) configurations {
    return [_configurations allKeys];
}

- (NSArray *) entitiesForConfiguration: (NSString *) configuration {
    return configuration ? [_configurations objectForKey:configuration] : [self entities];
}

- (void) setEntities: (NSArray *) entities
        forConfiguration: (NSString *) configuration
{
    [_configurations setObject: entities forKey: configuration];
}

- (NSFetchRequest *) fetchRequestTemplateForName: (NSString *) name {
    return [_fetchRequestTemplates objectForKey: name];
}

- (NSFetchRequest *) fetchRequestFromTemplateWithName: (NSString *) name
                                substitutionVariables:
                                        (NSDictionary *) variables
{
    NSFetchRequest *request = [[[self fetchRequestTemplateForName:name] copy] autorelease];
    NSPredicate *predicate = [request predicate];
    if (predicate)
        [request setPredicate:[predicate predicateWithSubstitutionVariables:variables]];
    return request;
}

- (void) setFetchRequestTemplate: (NSFetchRequest *) fetchRequest
                         forName: (NSString *) name
{
    [_fetchRequestTemplates setObject: fetchRequest forKey: name];
}

@end
