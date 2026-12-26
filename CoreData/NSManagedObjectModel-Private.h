#import <CoreData/NSManagedObjectModel.h>

@class NSEntityDescription;

@interface NSManagedObjectModel (DarlingModelConstruction)
- (void)_setInUse;
- (void)_renameEntity:(NSEntityDescription *)entity from:(NSString *)oldName to:(NSString *)newName;
// The entity of the class among the models a coordinator uses, nil unless there is exactly one. entityName is the name
// all matching entities share, or empty.
+ (NSEntityDescription *)_entityForManagedClass:(Class)managedClass entityName:(NSString **)entityName;
@end
