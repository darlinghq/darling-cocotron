#import <CoreData/NSEntityDescription.h>

@interface NSEntityDescription (private)
- (BOOL) _isKindOfEntity: (NSEntityDescription *) other;
- (NSPropertyDescription *) _propertyForSelector: (SEL) selector;
// The property of that name of the entity or a superentity, without building a dictionary.
- (NSPropertyDescription *) _propertyNamed: (NSString *) name;
- (void)_setManagedObjectModel:(NSManagedObjectModel *)model;
- (void)_setInUse;
- (void)_renameProperty:(NSPropertyDescription *)property from:(NSString *)oldName to:(NSString *)newName;
- (void)_prepareAccessors;
@end
