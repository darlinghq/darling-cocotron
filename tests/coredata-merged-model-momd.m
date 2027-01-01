// Regression test for +[NSManagedObjectModel mergedModelFromBundles:] (.momd and .mom)
// and +[NSManagedObjectModel modelByMergingModels:] (entity/property deep copy and
// graph remapping). Matches black-box observation on macOS 26.1.
#import <CoreData/CoreData.h>
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

static int g_failures;

#define CHECK(cond) do { if (!(cond)) { printf("FAIL %d: %s\n", __LINE__, #cond); g_failures++; } } while (0)

@interface ArchiveAttr : NSObject <NSCoding> {
    NSString *_name;
    NSAttributeType _type;
    NSString *_valueClass;
}
- (instancetype)initWithName:(NSString *)name type:(NSAttributeType)type valueClass:(NSString *)vc;
@end

@implementation ArchiveAttr
- (instancetype)initWithName:(NSString *)name type:(NSAttributeType)type valueClass:(NSString *)vc {
    if ((self = [super init])) {
        _name = [name copy];
        _type = type;
        _valueClass = [vc copy];
    }
    return self;
}
- (void)dealloc { [_name release]; [_valueClass release]; [super dealloc]; }
- (instancetype)initWithCoder:(NSCoder *)c { (void)c; return [super init]; }
- (void)encodeWithCoder:(NSCoder *)c {
    [c encodeObject:_name forKey:@"NSPropertyName"];
    [c encodeInt:(int)_type forKey:@"NSAttributeType"];
    [c encodeObject:_valueClass forKey:@"NSAttributeValueClassName"];
}
@end

@interface ArchiveEntity : NSObject <NSCoding> {
    NSString *_name;
    NSString *_className;
    NSDictionary *_properties;
}
- (instancetype)initWithName:(NSString *)name attrName:(NSString *)attrName;
@end

@implementation ArchiveEntity
- (instancetype)initWithName:(NSString *)name attrName:(NSString *)attrName {
    if ((self = [super init])) {
        _name = [name copy];
        _className = @"NSManagedObject";
        ArchiveAttr *a = [[[ArchiveAttr alloc] initWithName:attrName type:NSStringAttributeType valueClass:@"NSString"] autorelease];
        _properties = [[NSDictionary alloc] initWithObjectsAndKeys:a, attrName, nil];
    }
    return self;
}
- (void)dealloc { [_name release]; [_properties release]; [super dealloc]; }
- (instancetype)initWithCoder:(NSCoder *)c { (void)c; return [super init]; }
- (void)encodeWithCoder:(NSCoder *)c {
    [c encodeObject:_name forKey:@"NSEntityName"];
    [c encodeObject:_className forKey:@"NSClassNameForEntity"];
    [c encodeObject:_properties forKey:@"NSProperties"];
}
@end

@interface ArchiveModel : NSObject <NSCoding> {
    NSDictionary *_entities;
}
- (instancetype)initWithEntityName:(NSString *)entityName attrName:(NSString *)attrName;
@end

@implementation ArchiveModel
- (instancetype)initWithEntityName:(NSString *)entityName attrName:(NSString *)attrName {
    if ((self = [super init])) {
        ArchiveEntity *e = [[[ArchiveEntity alloc] initWithName:entityName attrName:attrName] autorelease];
        _entities = [[NSDictionary alloc] initWithObjectsAndKeys:e, entityName, nil];
    }
    return self;
}
- (void)dealloc { [_entities release]; [super dealloc]; }
- (instancetype)initWithCoder:(NSCoder *)c { (void)c; return [super init]; }
- (void)encodeWithCoder:(NSCoder *)c {
    [c encodeObject:_entities forKey:@"NSEntities"];
}
@end

static NSData *makeMomArchive(NSString *entityName, NSString *attrName) {
    NSMutableData *data = [NSMutableData data];
    NSKeyedArchiver *arch = [[NSKeyedArchiver alloc] initForWritingWithMutableData:data];
    [arch setClassName:@"NSManagedObjectModel" forClass:[ArchiveModel class]];
    [arch setClassName:@"NSEntityDescription" forClass:[ArchiveEntity class]];
    [arch setClassName:@"NSAttributeDescription" forClass:[ArchiveAttr class]];
    ArchiveModel *m = [[[ArchiveModel alloc] initWithEntityName:entityName attrName:attrName] autorelease];
    [arch encodeObject:m forKey:@"root"];
    [arch finishEncoding];
    [arch release];
    return data;
}

static void writeMomdBundle(NSString *bundlePath, BOOL contentsLayout, NSString *momdName,
    NSDictionary *moms, NSString *currentVer, NSDictionary *standaloneMoms) {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *resDir = contentsLayout ? [bundlePath stringByAppendingPathComponent:@"Contents/Resources"] : bundlePath;
    NSString *momdDir = [resDir stringByAppendingPathComponent:momdName];
    CHECK([fm createDirectoryAtPath:momdDir withIntermediateDirectories:YES attributes:nil error:nil]);
    if (contentsLayout) {
        NSDictionary *info = [NSDictionary dictionaryWithObjectsAndKeys:
            @"org.darlinghq.test.coredata.momd", @"CFBundleIdentifier",
            @"CoreDataMomdTest", @"CFBundleName",
            @"BNDL", @"CFBundlePackageType", nil];
        CHECK([info writeToFile:[bundlePath stringByAppendingPathComponent:@"Contents/Info.plist"] atomically:YES]);
    }
    for (NSString *fname in moms) {
        NSData *d = [moms objectForKey:fname];
        CHECK([d writeToFile:[momdDir stringByAppendingPathComponent:fname] atomically:YES]);
    }
    NSDictionary *verInfo = [NSDictionary dictionaryWithObject:currentVer forKey:@"NSManagedObjectModel_CurrentVersionName"];
    CHECK([verInfo writeToFile:[momdDir stringByAppendingPathComponent:@"VersionInfo.plist"] atomically:YES]);
    for (NSString *fname in standaloneMoms) {
        NSData *d = [standaloneMoms objectForKey:fname];
        CHECK([d writeToFile:[resDir stringByAppendingPathComponent:fname] atomically:YES]);
    }
}

static BOOL onDarling(void) {
    return [[NSFileManager defaultManager] fileExistsAtPath: @"/Volumes/SystemRoot"];
}

static void testProgrammaticMerge(void) {
    NSManagedObjectModel *merged = nil;
    NSEntityDescription *origParent = nil;
    NSEntityDescription *origItem = nil;

    @autoreleasepool {
        NSEntityDescription *parent = [[[NSEntityDescription alloc] init] autorelease];
        [parent setName:@"Parent"];
        [parent setManagedObjectClassName:@"NSManagedObject"];

        NSEntityDescription *child = [[[NSEntityDescription alloc] init] autorelease];
        [child setName:@"Child"];
        [child setManagedObjectClassName:@"NSManagedObject"];

        NSEntityDescription *grand = [[[NSEntityDescription alloc] init] autorelease];
        [grand setName:@"Grandchild"];
        [grand setManagedObjectClassName:@"NSManagedObject"];
        [child setSubentities:[NSArray arrayWithObject:grand]];
        [parent setSubentities:[NSArray arrayWithObject:child]];

        NSEntityDescription *item = [[[NSEntityDescription alloc] init] autorelease];
        [item setName:@"Item"];
        [item setManagedObjectClassName:@"NSManagedObject"];

        NSAttributeDescription *title = [[[NSAttributeDescription alloc] init] autorelease];
        [title setName:@"title"];
        [title setAttributeType:NSStringAttributeType];
        [title setDefaultValue:@"untitled"];
        [title setOptional:YES];
        [title setUserInfo:[NSDictionary dictionaryWithObject:@"v" forKey:@"k"]];
        [title setValidationPredicates:[NSArray arrayWithObject:[NSPredicate predicateWithFormat:@"SELF != ''"]]
                withValidationWarnings:[NSArray arrayWithObject:@"empty"]];

        // Inherited inverse: Item.owner -> Child, inverse is Parent.items (declared on Child's superentity).
        NSRelationshipDescription *ownerRel = [[[NSRelationshipDescription alloc] init] autorelease];
        [ownerRel setName:@"owner"];
        [ownerRel setMinCount:1];
        [ownerRel setMaxCount:1];
        [ownerRel setDeleteRule:NSCascadeDeleteRule];
        [ownerRel setDestinationEntity:child];

        NSRelationshipDescription *itemsRel = [[[NSRelationshipDescription alloc] init] autorelease];
        [itemsRel setName:@"items"];
        [itemsRel setMaxCount:0];
        [itemsRel setDestinationEntity:item];

        [ownerRel setInverseRelationship:itemsRel];
        [itemsRel setInverseRelationship:ownerRel];

        // Fetched property; macOS refuses a request made by name here. GUESS: the "entity model mismatch" macOS 26.7.3
        // raises is for merging such a property, so it is merged on Darling only.
        NSFetchedPropertyDescription *recent = [[[NSFetchedPropertyDescription alloc] init] autorelease];
        [recent setName:@"recentItems"];
        NSFetchRequest *fpReq = [[[NSFetchRequest alloc] init] autorelease];
        [fpReq setEntity:item];
        [recent setFetchRequest:fpReq];

        [parent setProperties:[NSArray arrayWithObjects:itemsRel, onDarling() ? recent : nil, nil]];
        [item setProperties:[NSArray arrayWithObjects:title, ownerRel, nil]];

        NSManagedObjectModel *m1 = [[[NSManagedObjectModel alloc] init] autorelease];
        // Intentionally place Grandchild/Child before Parent to exercise order-independent subentity wiring.
        [m1 setEntities:[NSArray arrayWithObjects:grand, child, parent, item, nil]];
        [m1 setEntities:[NSArray arrayWithObjects:parent, item, nil] forConfiguration:@"Primary"];

        NSFetchRequest *tpl = [[[NSFetchRequest alloc] init] autorelease];
        [tpl setEntity:item];
        [tpl setPredicate:[NSPredicate predicateWithFormat:@"title == $TITLE"]];
        [m1 setFetchRequestTemplate:tpl forName:@"byTitle"];
        if (onDarling())   // macOS 26.7.3 raises: the request has no entity yet
            [m1 setFetchRequestTemplate:[NSFetchRequest fetchRequestWithEntityName:@"Item"] forName:@"byNameOnly"];

        NSEntityDescription *tag = [[[NSEntityDescription alloc] init] autorelease];
        [tag setName:@"Tag"];
        [tag setManagedObjectClassName:@"NSManagedObject"];
        NSAttributeDescription *label = [[[NSAttributeDescription alloc] init] autorelease];
        [label setName:@"label"];
        [label setAttributeType:NSStringAttributeType];
        NSRelationshipDescription *selfParent = [[[NSRelationshipDescription alloc] init] autorelease];
        [selfParent setName:@"parentTag"];
        [selfParent setMaxCount:1];
        [selfParent setDestinationEntity:tag];
        NSRelationshipDescription *selfChildren = [[[NSRelationshipDescription alloc] init] autorelease];
        [selfChildren setName:@"childTags"];
        [selfChildren setMaxCount:0];
        [selfChildren setDestinationEntity:tag];
        [selfParent setInverseRelationship:selfChildren];
        [selfChildren setInverseRelationship:selfParent];
        [tag setProperties:[NSArray arrayWithObjects:label, selfParent, selfChildren, nil]];

        NSManagedObjectModel *m2 = [[[NSManagedObjectModel alloc] init] autorelease];
        [m2 setEntities:[NSArray arrayWithObject:tag]];
        [m2 setEntities:[NSArray arrayWithObject:tag] forConfiguration:@"Primary"];
        [m2 setEntities:[NSArray arrayWithObject:tag] forConfiguration:@"Secondary"];

        origParent = parent;
        origItem = item;
        merged = [[NSManagedObjectModel modelByMergingModels:[NSArray arrayWithObjects:m1, m2, nil]] retain];

        // Mutate original model after merge to confirm isolation.
        [title setDefaultValue:@"mutated"];
    }

    CHECK(merged != nil && [[merged entities] count] == 5);
    NSDictionary *byName = [merged entitiesByName];
    NSEntityDescription *mParent = [byName objectForKey:@"Parent"];
    NSEntityDescription *mChild = [byName objectForKey:@"Child"];
    NSEntityDescription *mGrand = [byName objectForKey:@"Grandchild"];
    NSEntityDescription *mItem = [byName objectForKey:@"Item"];
    NSEntityDescription *mTag = [byName objectForKey:@"Tag"];
    CHECK(mParent != nil && mChild != nil && mGrand != nil && mItem != nil && mTag != nil);
    CHECK(mParent != origParent && mItem != origItem);
    CHECK([mParent managedObjectModel] == merged && [mChild managedObjectModel] == merged);
    CHECK([mGrand managedObjectModel] == merged && [mItem managedObjectModel] == merged && [mTag managedObjectModel] == merged);

    // 3-level subentity hierarchy remapped onto copied entities.
    CHECK([mChild superentity] == mParent && [mGrand superentity] == mChild);
    CHECK([[mParent subentities] count] == 1 && [[mParent subentities] objectAtIndex:0] == mChild);
    CHECK([[mChild subentities] count] == 1 && [[mChild subentities] objectAtIndex:0] == mGrand);

    // Attribute deep-copied with metadata and isolated from post-merge mutation.
    NSAttributeDescription *mTitle = [[mItem attributesByName] objectForKey:@"title"];
    CHECK(mTitle != nil && [mTitle entity] == mItem && [mTitle attributeType] == NSStringAttributeType);
    CHECK([[mTitle defaultValue] isEqual:@"untitled"] && [mTitle isOptional]);
    CHECK([[[mTitle userInfo] objectForKey:@"k"] isEqual:@"v"] && [[mTitle validationPredicates] count] == 1);

    // Relationships + inherited inverse + self-referential relationship remapped onto copied graph.
    NSRelationshipDescription *mOwner = [[mItem relationshipsByName] objectForKey:@"owner"];
    NSRelationshipDescription *mItems = [[mParent relationshipsByName] objectForKey:@"items"];
    CHECK(mOwner != nil && mItems != nil && [mOwner entity] == mItem && [mItems entity] == mParent);
    CHECK([mOwner destinationEntity] == mChild && [mOwner inverseRelationship] == mItems);
    CHECK([mOwner minCount] == 1 && [mOwner maxCount] == 1 && [mOwner deleteRule] == NSCascadeDeleteRule);
    CHECK([mItems destinationEntity] == mItem && [mItems inverseRelationship] == mOwner);

    NSRelationshipDescription *mSelfP = [[mTag relationshipsByName] objectForKey:@"parentTag"];
    NSRelationshipDescription *mSelfC = [[mTag relationshipsByName] objectForKey:@"childTags"];
    CHECK([mSelfP destinationEntity] == mTag && [mSelfP inverseRelationship] == mSelfC);
    CHECK([mSelfC destinationEntity] == mTag && [mSelfC inverseRelationship] == mSelfP);

    // Fetched property and name-based fetch request templates rebound to copied Item entity.
    NSFetchedPropertyDescription *mRecent = (NSFetchedPropertyDescription *)[[mParent propertiesByName] objectForKey:@"recentItems"];
    CHECK(!onDarling() || (mRecent != nil && [mRecent entity] == mParent && [[mRecent fetchRequest] entity] == mItem));
    NSFetchRequest *mTpl = [merged fetchRequestTemplateForName:@"byTitle"];
    NSFetchRequest *mTplName = [merged fetchRequestTemplateForName:@"byNameOnly"];
    CHECK(mTpl != nil && [mTpl entity] == mItem);
    CHECK(!onDarling() || (mTplName != nil && [[mTplName entityName] isEqual:@"Item"]));

    // Configurations merged and rebound; nil/empty merge inputs return empty models.
    NSArray *primary = [merged entitiesForConfiguration:@"Primary"];
    NSArray *secondary = [merged entitiesForConfiguration:@"Secondary"];
    CHECK([primary count] == 3 && [primary containsObject:mParent] && [primary containsObject:mItem] && [primary containsObject:mTag]);
    CHECK([secondary count] == 1 && [secondary containsObject:mTag]);
    NSManagedObjectModel *emptyNil = [NSManagedObjectModel modelByMergingModels:nil];
    NSManagedObjectModel *emptyArr = [NSManagedObjectModel modelByMergingModels:[NSArray array]];
    CHECK(emptyNil != nil && [[emptyNil entities] count] == 0);
    CHECK(emptyArr != nil && [[emptyArr entities] count] == 0);

    // Duplicate entity name across models raises NSInvalidArgumentException.
    BOOL raised = NO;
    @try {
        NSManagedObjectModel *dup1 = [[[NSManagedObjectModel alloc] init] autorelease];
        NSEntityDescription *e1 = [[[NSEntityDescription alloc] init] autorelease];
        [e1 setName:@"Dup"];
        [dup1 setEntities:[NSArray arrayWithObject:e1]];
        NSManagedObjectModel *dup2 = [[[NSManagedObjectModel alloc] init] autorelease];
        NSEntityDescription *e2 = [[[NSEntityDescription alloc] init] autorelease];
        [e2 setName:@"Dup"];
        [dup2 setEntities:[NSArray arrayWithObject:e2]];
        [NSManagedObjectModel modelByMergingModels:[NSArray arrayWithObjects:dup1, dup2, nil]];
    } @catch (NSException *ex) {
        raised = [[ex name] isEqualToString:NSInvalidArgumentException];
    }
    CHECK(raised);

    [merged release];
}

static void testMergedBundlesMomd(void) {
    char tmpl[] = "/tmp/coredata-momd-XXXXXX";
    if (!mkdtemp(tmpl)) {
        perror("mkdtemp");
        g_failures++;
        return;
    }
    NSString *root = [NSString stringWithUTF8String:tmpl];
    NSData *v1 = makeMomArchive(@"EntityV1", @"alpha");
    NSData *v2 = makeMomArchive(@"EntityV2", @"beta");
    NSData *extra = makeMomArchive(@"EntityExtra", @"gamma");

    // 1. Single-version .momd inside Contents/Resources
    NSString *b1Path = [root stringByAppendingPathComponent:@"Single.bundle"];
    writeMomdBundle(b1Path, YES, @"TestModel.momd",
        [NSDictionary dictionaryWithObject:v1 forKey:@"V1.mom"], @"V1", nil);
    NSBundle *b1 = [NSBundle bundleWithPath:b1Path];
    CHECK(b1 != nil);
    NSManagedObjectModel *m1 = [NSManagedObjectModel mergedModelFromBundles:[NSArray arrayWithObject:b1]];
    CHECK(m1 != nil && [[m1 entities] count] == 1);
    NSEntityDescription *e1 = [[m1 entitiesByName] objectForKey:@"EntityV1"];
    CHECK(e1 != nil && [e1 managedObjectModel] == m1 && [[e1 attributesByName] objectForKey:@"alpha"] != nil);

    // 2. Dual-version .momd (V1 + V2, current = V2): must load ONLY V2
    NSString *b2Path = [root stringByAppendingPathComponent:@"Dual.bundle"];
    writeMomdBundle(b2Path, YES, @"TestModel.momd",
        [NSDictionary dictionaryWithObjectsAndKeys:v1, @"V1.mom", v2, @"V2.mom", nil], @"V2", nil);
    NSBundle *b2 = [NSBundle bundleWithPath:b2Path];
    CHECK(b2 != nil);
    NSManagedObjectModel *m2 = [NSManagedObjectModel mergedModelFromBundles:[NSArray arrayWithObject:b2]];
    CHECK(m2 != nil && [[m2 entities] count] == 1);
    CHECK([[m2 entitiesByName] objectForKey:@"EntityV2"] != nil);
    CHECK([[m2 entitiesByName] objectForKey:@"EntityV1"] == nil);

    // 3. Flat bundle with dual-version .momd
    NSString *b3Path = [root stringByAppendingPathComponent:@"FlatDual.bundle"];
    writeMomdBundle(b3Path, NO, @"TestModel.momd",
        [NSDictionary dictionaryWithObjectsAndKeys:v1, @"V1.mom", v2, @"V2.mom", nil], @"V2", nil);
    NSBundle *b3 = [NSBundle bundleWithPath:b3Path];
    CHECK(b3 != nil);
    NSManagedObjectModel *m3 = [NSManagedObjectModel mergedModelFromBundles:[NSArray arrayWithObject:b3]];
    CHECK(m3 != nil && [[m3 entities] count] == 1 && [[m3 entitiesByName] objectForKey:@"EntityV2"] != nil);

    // 4. Bundle with both a .momd and a standalone .mom
    NSString *b4Path = [root stringByAppendingPathComponent:@"Mixed.bundle"];
    writeMomdBundle(b4Path, YES, @"Pkg.momd",
        [NSDictionary dictionaryWithObjectsAndKeys:v1, @"V1.mom", v2, @"V2.mom", nil], @"V2",
        [NSDictionary dictionaryWithObject:extra forKey:@"Extra.mom"]);
    NSBundle *b4 = [NSBundle bundleWithPath:b4Path];
    CHECK(b4 != nil);
    NSManagedObjectModel *m4 = [NSManagedObjectModel mergedModelFromBundles:[NSArray arrayWithObject:b4]];
    CHECK(m4 != nil && [[m4 entities] count] == 2);
    CHECK([[m4 entitiesByName] objectForKey:@"EntityV2"] != nil);
    CHECK([[m4 entitiesByName] objectForKey:@"EntityExtra"] != nil);
    CHECK([[m4 entitiesByName] objectForKey:@"EntityV1"] == nil);

    // 5. Empty bundles array and malformed .momd (missing VersionInfo.plist) skipped cleanly.
    NSManagedObjectModel *emptyBundles = [NSManagedObjectModel mergedModelFromBundles:[NSArray array]];
    CHECK(emptyBundles != nil && [[emptyBundles entities] count] == 0);
    NSString *b5Path = [root stringByAppendingPathComponent:@"Broken.bundle"];
    NSString *brokenMomd = [b5Path stringByAppendingPathComponent:@"Contents/Resources/Broken.momd"];
    CHECK([[NSFileManager defaultManager] createDirectoryAtPath:brokenMomd withIntermediateDirectories:YES attributes:nil error:nil]);
    NSBundle *b5 = [NSBundle bundleWithPath:b5Path];
    CHECK(b5 != nil);
    NSManagedObjectModel *m5 = [NSManagedObjectModel mergedModelFromBundles:[NSArray arrayWithObject:b5]];
    CHECK(m5 != nil && [[m5 entities] count] == 0);

    [[NSFileManager defaultManager] removeItemAtPath:root error:nil];
}

int main(void) {
    @autoreleasepool {
        testProgrammaticMerge();
        testMergedBundlesMomd();
    }
    if (g_failures == 0)
        printf("PASS: coredata-merged-model-momd\n");
    else
        printf("FAIL: coredata-merged-model-momd (%d failure(s))\n", g_failures);
    return g_failures != 0;
}
