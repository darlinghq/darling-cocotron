/*
 * Copyright (C) 2026 Lubos Dolezel
 */
#import <CoreData/CoreData.h>

// The tables macOS's SQLite store has for a model. See NSSQLiteSchema.m.

@class DarlingSQLEntity;

enum {
    DarlingSQLToOne,   // a column of the source's own table
    DarlingSQLForeign, // a column of the destination's table
    DarlingSQLJoin     // a table of its own
};

@interface DarlingSQLColumn : NSObject {
  @public
    NSString *name;
    const char *type;
    NSAttributeDescription *attribute; // nil for the columns relationships keep
}
@end

@interface DarlingSQLRelation : NSObject {
  @public
    int kind;
    NSRelationshipDescription *relationship;
    DarlingSQLEntity *source, *destination;
    NSString *table;        // DarlingSQLForeign: the destination's table; DarlingSQLJoin: the join table
    NSString *column;       // ToOne and Foreign: the column with the other object's primary key
    NSString *entityColumn; // ToOne with a destination that has subentities: the column with the object's Z_ENT
    NSString *ownerColumn;  // Join: the primary key of the object whose relationship this is
    NSString *targetColumn; // Join: the primary key of the destination
    NSString *orderColumn;  // the ordering key, for ordered relationships
}
@end

@interface DarlingSQLEntity : NSObject {
  @public
    NSEntityDescription *entity;
    int number, superNumber;
    BOOL selected, hasSubentities;
    DarlingSQLEntity *root;
    NSString *table;                   // the root's
    NSMutableArray *columns;           // of the root's table, besides Z_PK, Z_ENT and Z_OPT
    NSMutableDictionary *attributes;   // name -> DarlingSQLColumn, inherited ones included
    NSMutableDictionary *relations;    // name -> DarlingSQLRelation, inherited ones included
}
@end

@interface DarlingSQLSchema : NSObject {
    NSMutableArray *_entities; // all of the model's, by number
    NSMutableDictionary *_byName;
    NSMutableArray *_indexes; // of NSString: the statements that make them
}
- (id) initWithModel: (NSManagedObjectModel *) model selected: (NSArray *) selected;
- (NSArray *) entities;
- (DarlingSQLEntity *) entityNamed: (NSString *) name;
- (DarlingSQLEntity *) entityNumbered: (int) number;
// The root entities with a selected entity below them: one table each.
- (NSArray *) roots;
// The relations of selected entities, each once.
- (NSArray *) relations;
- (NSArray *) creationStatements;
- (NSArray *) indexStatements;
// A store has a many-to-many table under the name of either side: use what is there. The names are in capitals.
- (void) adoptJoinTables: (NSSet *) existing;
@end

NSString *DarlingSQLQuote(NSString *identifier);
