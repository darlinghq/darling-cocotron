/*
 * Copyright (C) 2026 Lubos Dolezel
 */

// QUIRK: applications read and write the database of a SQLite store with SQL of their own, so its tables have to be
// the ones macOS makes. None of this is documented.
// Evidence: black-box observation (tier 2): stores written by test models of our own on macOS 10.14.4 and 26.7.3, dumped
// with sqlite3; both make the same tables. Test: coredata-sqlite-schema.
//
// - Entities are numbered (Z_ENT) from 1: the root entities by name without regard to case, each followed by its
//   subentities in the same order.
// - One table per root entity, "Z" and the name in capitals, with Z_PK, Z_ENT, Z_OPT and a column for every attribute and
//   to-one relationship of the root and all its subentities. A second column of one name gets the suffix 1, then 2.
// - A to-one relationship to an entity with subentities has a column Z<number>_<NAME> for the object's entity.
// - A to-many relationship with a to-one inverse is that inverse's column; without an inverse it is a column
//   Z<source number><NAME> in the destination's table. Ordering keys are in Z_FOK_... columns.
// - Many-to-many relationships have a table Z_<number><NAME> of one of the two sides.

#import "NSSQLiteSchema.h"

NSString *DarlingSQLQuote(NSString *identifier) {
    return [NSString stringWithFormat: @"\"%@\"", [identifier stringByReplacingOccurrencesOfString: @"\"" withString: @"\"\""]];
}

static NSInteger byName(id a, id b, void *context) {
    NSInteger result = [[a name] caseInsensitiveCompare: [b name]];
    return result != NSOrderedSame ? result : [[a name] compare: [b name]];
}

@implementation DarlingSQLColumn
- (void) dealloc {
    [name release];
    [super dealloc];
}
@end

@implementation DarlingSQLRelation
- (void) dealloc {
    [table release];
    [column release];
    [entityColumn release];
    [ownerColumn release];
    [targetColumn release];
    [orderColumn release];
    [super dealloc];
}
@end

@implementation DarlingSQLEntity
- (void) dealloc {
    [table release];
    [columns release];
    [attributes release];
    [relations release];
    [super dealloc];
}
@end

@implementation DarlingSQLSchema

- (void) _number: (NSEntityDescription *) description super: (DarlingSQLEntity *) parent selected: (NSArray *) selected {
    DarlingSQLEntity *entity = [[[DarlingSQLEntity alloc] init] autorelease];
    entity->entity = description;
    entity->number = [_entities count] + 1;
    entity->superNumber = parent ? parent->number : 0;
    entity->selected = [selected containsObject: description];
    entity->root = parent ? parent->root : entity;
    entity->table = [(parent ? parent->table : [@"Z" stringByAppendingString: [[description name] uppercaseString]]) copy];
    entity->columns = parent ? nil : [[NSMutableArray alloc] init];
    entity->attributes = [[NSMutableDictionary alloc] init];
    entity->relations = [[NSMutableDictionary alloc] init];
    if (parent)
        parent->hasSubentities = YES;
    [_entities addObject: entity];
    [_byName setObject: entity forKey: [description name]];
    for (NSEntityDescription *sub in [[description subentities] sortedArrayUsingFunction: byName context: NULL])
        [self _number: sub super: entity selected: selected];
}

// A column of a root's table, renamed when the table has one of the name already.
- (NSString *) _addColumn: (NSString *) base type: (const char *) type attribute: (NSAttributeDescription *) attribute
                     root: (DarlingSQLEntity *) root
{
    NSString *name = base;
    for (unsigned suffix = 1;; suffix++) {
        BOOL taken = NO;
        for (DarlingSQLColumn *column in root->columns)
            if ([column->name caseInsensitiveCompare: name] == NSOrderedSame)
                taken = YES;
        if (!taken)
            break;
        name = [NSString stringWithFormat: @"%@%u", base, suffix];
    }
    DarlingSQLColumn *column = [[[DarlingSQLColumn alloc] init] autorelease];
    column->name = [name copy];
    column->type = type;
    column->attribute = attribute;
    [root->columns addObject: column];
    return column->name;
}

static const char *columnType(NSAttributeType type) {
    switch (type) {
        case NSInteger16AttributeType:
        case NSInteger32AttributeType:
        case NSInteger64AttributeType:
        case NSBooleanAttributeType:
            return "INTEGER";
        case NSFloatAttributeType:
        case NSDoubleAttributeType:
            return "FLOAT";
        case NSDateAttributeType:
            return "TIMESTAMP";
        case NSDecimalAttributeType:
            return "DECIMAL";
        case NSStringAttributeType:
        case NSURIAttributeType:
            return "VARCHAR";
        default:
            return "BLOB";
    }
}

- (DarlingSQLEntity *) _parentOf: (DarlingSQLEntity *) entity {
    return entity->superNumber ? [_entities objectAtIndex: entity->superNumber - 1] : nil;
}

// The entity that declares the property; the others have copies of it.
- (BOOL) _declares: (DarlingSQLEntity *) entity property: (NSString *) name {
    DarlingSQLEntity *parent = [self _parentOf: entity];
    return parent == nil || [[parent->entity propertiesByName] objectForKey: name] == nil;
}

- (void) _describeAttributes: (DarlingSQLEntity *) entity {
    NSDictionary *properties = [entity->entity attributesByName];
    for (NSString *name in [[properties allKeys] sortedArrayUsingSelector: @selector(compare:)]) {
        NSAttributeDescription *attribute = [properties objectForKey: name];
        if ([attribute isTransient])
            continue;
        DarlingSQLColumn *column = nil;
        if (![self _declares: entity property: name])
            column = [[self _parentOf: entity]->attributes objectForKey: name];
        if (column == nil) {
            NSString *columnName = [self _addColumn: [@"Z" stringByAppendingString: [name uppercaseString]]
                                               type: columnType([attribute attributeType])
                                          attribute: attribute
                                               root: entity->root];
            for (DarlingSQLColumn *candidate in entity->root->columns)
                if (candidate->name == columnName)
                    column = candidate;
        }
        [entity->attributes setObject: column forKey: name];
    }
}

// To-one relationships are described first: a to-many one is kept in its inverse's column.
- (void) _describeRelationships: (DarlingSQLEntity *) entity toMany: (BOOL) toMany {
    NSDictionary *properties = [entity->entity relationshipsByName];
    for (NSString *name in [[properties allKeys] sortedArrayUsingSelector: @selector(compare:)]) {
        NSRelationshipDescription *relationship = [properties objectForKey: name];
        DarlingSQLEntity *destination = [_byName objectForKey: [[relationship destinationEntity] name]];
        if (destination == nil || [relationship isTransient] || [relationship isToMany] != toMany
            || ![self _declares: entity property: name])
            continue;
        DarlingSQLRelation *relation = [[[DarlingSQLRelation alloc] init] autorelease];
        relation->relationship = relationship;
        relation->source = entity;
        relation->destination = destination;
        [entity->relations setObject: relation forKey: name];
        NSString *upper = [name uppercaseString];
        NSRelationshipDescription *inverse = [relationship inverseRelationship];
        if (!toMany) {
            relation->kind = DarlingSQLToOne;
            relation->table = [entity->table copy];
            relation->column = [[self _addColumn: [@"Z" stringByAppendingString: upper] type: "INTEGER" attribute: nil
                                            root: entity->root] copy];
            if (destination->hasSubentities)
                relation->entityColumn = [[self _addColumn: [NSString stringWithFormat: @"Z%d_%@", destination->number, upper]
                                                      type: "INTEGER" attribute: nil root: entity->root] copy];
        } else if (inverse != nil && [inverse isToMany]) {
            relation->kind = DarlingSQLJoin; // the table is named once both sides are known
        } else {
            relation->kind = DarlingSQLForeign;
            relation->table = [destination->table copy];
            NSString *order;
            if (inverse != nil) {
                DarlingSQLRelation *other = [destination->relations objectForKey: [inverse name]];
                relation->column = [other->column copy];
                order = [@"Z_FOK_" stringByAppendingString: [[inverse name] uppercaseString]];
            } else {
                NSString *column = [NSString stringWithFormat: @"Z%d%@", entity->number, upper];
                relation->column = [[self _addColumn: column type: "INTEGER" attribute: nil root: destination->root] copy];
                order = [NSString stringWithFormat: @"Z_FOK_%d%@", entity->number, upper];
            }
            if ([relationship isOrdered])
                relation->orderColumn = [[self _addColumn: order type: "INTEGER" attribute: nil root: destination->root] copy];
        }
    }
}

// Which side of a many-to-many relationship names the table: the ordered one, else the one of the entity with the lower
// number, else the one whose name sorts first. GUESS for the last: macOS goes by something else there; a store it made
// is read under either name.
static BOOL namesJoin(DarlingSQLRelation *a, DarlingSQLRelation *b) {
    if ([a->relationship isOrdered] != [b->relationship isOrdered])
        return [a->relationship isOrdered];
    if (a->source->number != b->source->number)
        return a->source->number < b->source->number;
    return [[a->relationship name] compare: [b->relationship name]] != NSOrderedDescending;
}

// Makes the join table's names follow from the side given.
- (void) _nameJoin: (DarlingSQLRelation *) relation other: (DarlingSQLRelation *) other {
    NSString *name = [[relation->relationship name] uppercaseString];
    NSString *target = [NSString stringWithFormat: @"%d%@", relation->destination->number, name];
    NSString *owner = [NSString stringWithFormat: @"%d%@", other->destination->number,
                                [[other->relationship name] uppercaseString]];
    [relation->table release];
    relation->table = [[NSString alloc] initWithFormat: @"Z_%d%@", relation->source->number, name];
    [relation->targetColumn release];
    relation->targetColumn = [[@"Z_" stringByAppendingString: target] copy];
    [relation->ownerColumn release];
    relation->ownerColumn = [other == relation ? @"REFLEXIVE" : [@"Z_" stringByAppendingString: owner] copy];
    [relation->orderColumn release];
    relation->orderColumn = [relation->relationship isOrdered] ? [[@"Z_FOK_" stringByAppendingString: target] copy] : nil;
    if (other != relation) {
        [other->table release];
        other->table = [relation->table copy];
        [other->ownerColumn release];
        other->ownerColumn = [relation->targetColumn copy];
        [other->targetColumn release];
        other->targetColumn = [relation->ownerColumn copy];
        [other->orderColumn release];
        other->orderColumn = [other->relationship isOrdered] ? [[@"Z_FOK_" stringByAppendingString: owner] copy] : nil;
    }
}

- (DarlingSQLRelation *) _inverseOf: (DarlingSQLRelation *) relation {
    return [relation->destination->relations objectForKey: [[relation->relationship inverseRelationship] name]];
}

- (void) _describeJoins: (DarlingSQLEntity *) entity {
    for (NSString *name in [[entity->relations allKeys] sortedArrayUsingSelector: @selector(compare:)]) {
        DarlingSQLRelation *relation = [entity->relations objectForKey: name];
        if (relation->source != entity || relation->kind != DarlingSQLJoin || relation->table != nil)
            continue;
        DarlingSQLRelation *other = [self _inverseOf: relation];
        if (other == nil || other->kind != DarlingSQLJoin)
            continue;
        if (namesJoin(relation, other))
            [self _nameJoin: relation other: other];
        else
            [self _nameJoin: other other: relation];
    }
}

- (void) adoptJoinTables: (NSSet *) existing {
    for (DarlingSQLRelation *relation in [self relations]) {
        if (relation->kind != DarlingSQLJoin || [existing containsObject: [relation->table uppercaseString]])
            continue;
        DarlingSQLRelation *other = [self _inverseOf: relation];
        NSString *name = [NSString stringWithFormat: @"Z_%d%@", relation->source->number,
                                   [[relation->relationship name] uppercaseString]];
        if ([existing containsObject: name])
            [self _nameJoin: relation other: other];
        else {
            name = [NSString stringWithFormat: @"Z_%d%@", other->source->number,
                             [[other->relationship name] uppercaseString]];
            if ([existing containsObject: name])
                [self _nameJoin: other other: relation];
        }
    }
}

// Copies of an inherited relationship are the declaring entity's.
- (void) _inherit: (DarlingSQLEntity *) entity {
    DarlingSQLEntity *parent = [self _parentOf: entity];
    for (NSString *name in parent ? parent->relations : nil)
        [entity->relations setObject: [parent->relations objectForKey: name] forKey: name];
}

- (void) _index: (NSString *) name table: (NSString *) table columns: (NSString *) columns unique: (BOOL) unique {
    [_indexes addObject: [NSString stringWithFormat: @"CREATE %@INDEX %@ ON %@ (%@)", unique ? @"UNIQUE " : @"",
                                   DarlingSQLQuote(name), DarlingSQLQuote(table), columns]];
}

- (NSString *) _columnsFor: (NSArray *) names ascending: (NSArray *) ascending entity: (DarlingSQLEntity *) entity {
    NSMutableArray *columns = [NSMutableArray array];
    unsigned i = 0;
    for (NSString *name in names) {
        DarlingSQLColumn *column = [entity->attributes objectForKey: name];
        DarlingSQLRelation *relation = [entity->relations objectForKey: name];
        NSString *columnName = column ? column->name : relation && relation->kind == DarlingSQLToOne ? relation->column : nil;
        BOOL up = ascending == nil || [[ascending objectAtIndex: i] boolValue];
        i++;
        if (columnName == nil)
            return nil;
        [columns addObject: [NSString stringWithFormat: @"%@ COLLATE BINARY %@", DarlingSQLQuote(columnName), up ? @"ASC" : @"DESC"]];
    }
    return [columns count] ? [columns componentsJoinedByString: @", "] : nil;
}

- (void) _describeIndexes: (DarlingSQLEntity *) entity {
    if (entity->superNumber == 0 && entity->hasSubentities)
        [self _index: [entity->table stringByAppendingString: @"_Z_ENT_INDEX"] table: entity->table columns: @"Z_ENT" unique: NO];
    for (NSString *name in [[entity->relations allKeys] sortedArrayUsingSelector: @selector(compare:)]) {
        DarlingSQLRelation *relation = [entity->relations objectForKey: name];
        if (relation->source != entity)
            continue;
        if (relation->kind == DarlingSQLToOne
            || (relation->kind == DarlingSQLForeign && [relation->relationship inverseRelationship] == nil))
            [self _index: [NSString stringWithFormat: @"%@_%@_INDEX", relation->table, relation->column]
                   table: relation->table columns: DarlingSQLQuote(relation->column) unique: NO];
    }
    for (NSFetchIndexDescription *index in [entity->entity indexes]) {
        NSMutableArray *names = [NSMutableArray array], *ascending = [NSMutableArray array];
        for (NSFetchIndexElementDescription *element in [index elements]) {
            NSString *name = [element propertyName];
            if (name == nil)
                break;
            [names addObject: name];
            [ascending addObject: [NSNumber numberWithBool: [element isAscending]]];
        }
        NSString *columns = [names count] == [[index elements] count]
            ? [self _columnsFor: names ascending: ascending entity: entity] : nil;
        if (columns != nil)
            [self _index: [NSString stringWithFormat: @"Z_%@_%@", [entity->entity name], [index name]] table: entity->table
                 columns: columns unique: NO];
    }
    for (NSArray *constraint in [entity->entity uniquenessConstraints]) {
        NSMutableArray *names = [NSMutableArray array];
        for (id property in constraint)
            [names addObject: [property isKindOfClass: [NSString class]] ? property : [property name]];
        // an inherited constraint is the parent's index
        DarlingSQLEntity *parent = [self _parentOf: entity];
        BOOL inherited = parent != nil && [[parent->entity uniquenessConstraints] containsObject: constraint];
        NSString *columns = inherited ? nil : [self _columnsFor: names ascending: nil entity: entity];
        if (columns != nil)
            [self _index: [NSString stringWithFormat: @"Z_%@_UNIQUE_%@", [entity->entity name],
                                    [names componentsJoinedByString: @"_"]]
                   table: entity->table columns: columns unique: YES];
    }
}

- (id) initWithModel: (NSManagedObjectModel *) model selected: (NSArray *) selected {
    if ((self = [super init]) == nil)
        return nil;
    _entities = [[NSMutableArray alloc] init];
    _byName = [[NSMutableDictionary alloc] init];
    _indexes = [[NSMutableArray alloc] init];
    for (NSEntityDescription *entity in [[model entities] sortedArrayUsingFunction: byName context: NULL])
        if ([entity superentity] == nil)
            [self _number: entity super: nil selected: selected];
    for (DarlingSQLEntity *entity in _entities)
        [self _describeAttributes: entity];
    for (DarlingSQLEntity *entity in _entities)
        [self _describeRelationships: entity toMany: NO];
    for (DarlingSQLEntity *entity in _entities)
        [self _describeRelationships: entity toMany: YES];
    for (DarlingSQLEntity *entity in _entities)
        [self _describeJoins: entity];
    for (DarlingSQLEntity *entity in _entities)
        [self _inherit: entity];
    for (DarlingSQLEntity *entity in _entities)
        if ([[self roots] containsObject: entity->root]) // a configuration may leave the table out
                [self _describeIndexes: entity];
    return self;
}

- (NSArray *) indexStatements {
    return _indexes;
}

- (void) dealloc {
    [_entities release];
    [_byName release];
    [_indexes release];
    [super dealloc];
}

- (NSArray *) entities {
    return _entities;
}

- (DarlingSQLEntity *) entityNamed: (NSString *) name {
    return [_byName objectForKey: name];
}

- (DarlingSQLEntity *) entityNumbered: (int) number {
    return number > 0 && number <= (int) [_entities count] ? [_entities objectAtIndex: number - 1] : nil;
}

- (NSArray *) roots {
    NSMutableArray *roots = [NSMutableArray array];
    for (DarlingSQLEntity *entity in _entities)
        if (entity->selected && ![roots containsObject: entity->root])
            [roots addObject: entity->root];
    return roots;
}

- (NSArray *) relations {
    NSMutableArray *relations = [NSMutableArray array];
    for (DarlingSQLEntity *entity in _entities)
        for (NSString *name in [[entity->relations allKeys] sortedArrayUsingSelector: @selector(compare:)]) {
            DarlingSQLRelation *relation = [entity->relations objectForKey: name];
            if (relation->source == entity && relation->table != nil && entity->selected && relation->destination->selected)
                [relations addObject: relation];
        }
    return relations;
}

- (NSArray *) creationStatements {
    NSMutableArray *statements = [NSMutableArray array];
    for (DarlingSQLEntity *root in [self roots]) {
        NSMutableString *sql = [NSMutableString stringWithFormat:
            @"CREATE TABLE %@ ( Z_PK INTEGER PRIMARY KEY, Z_ENT INTEGER, Z_OPT INTEGER", DarlingSQLQuote(root->table)];
        for (DarlingSQLColumn *column in root->columns)
            [sql appendFormat: @", %@ %s", DarlingSQLQuote(column->name), column->type];
        [sql appendString: @" )"];
        [statements addObject: sql];
    }
    NSMutableArray *joins = [NSMutableArray array];
    for (DarlingSQLRelation *relation in [self relations]) {
        if (relation->kind != DarlingSQLJoin || [joins containsObject: relation->table])
            continue;
        [joins addObject: relation->table];
        NSString *owner = DarlingSQLQuote(relation->ownerColumn), *target = DarlingSQLQuote(relation->targetColumn);
        DarlingSQLRelation *other = [self _inverseOf: relation];
        NSMutableString *sql = [NSMutableString stringWithFormat: @"CREATE TABLE %@ ( %@ INTEGER, %@ INTEGER",
                                                DarlingSQLQuote(relation->table), owner, target];
        if (other != relation && other->orderColumn != nil)
            [sql appendFormat: @", %@ INTEGER", DarlingSQLQuote(other->orderColumn)];
        if (relation->orderColumn != nil)
            [sql appendFormat: @", %@ INTEGER", DarlingSQLQuote(relation->orderColumn)];
        [sql appendFormat: @", PRIMARY KEY (%@, %@) )", owner, target];
        [statements addObject: sql];
        [statements addObject: [NSString stringWithFormat: @"CREATE INDEX %@ ON %@ (%@, %@)",
            DarlingSQLQuote([NSString stringWithFormat: @"%@_%@_INDEX", relation->table, relation->targetColumn]),
            DarlingSQLQuote(relation->table), target, owner]];
    }
    [statements addObjectsFromArray: _indexes];
    return statements;
}

@end
