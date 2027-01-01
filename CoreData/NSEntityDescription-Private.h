#import <CoreData/NSEntityDescription.h>

@interface NSEntityDescription (private)
- (BOOL) _isKindOfEntity: (NSEntityDescription *) other;
- (NSPropertyDescription *) _propertyForSelector: (SEL) selector;
// The property key-value coding means by key: the one of that name, else the one with an accessor of that name.
- (NSPropertyDescription *) _propertyForKey: (NSString *) key;
// For a property whose accessors have names of their own: the key under which key-value coding reaches the accessor
// the class has written, or nil to use the stored value.
- (NSString *) _classGetterKeyForProperty: (NSPropertyDescription *) property ofClass: (Class) managedClass;
- (NSString *) _classSetterKeyForProperty: (NSPropertyDescription *) property ofClass: (Class) managedClass;
// The property of that name of the entity or a superentity, without building a dictionary.
- (NSPropertyDescription *) _propertyNamed: (NSString *) name;
- (void)_setManagedObjectModel:(NSManagedObjectModel *)model;
- (void)_setInUse;
- (void)_renameProperty:(NSPropertyDescription *)property from:(NSString *)oldName to:(NSString *)newName;
- (void)_prepareAccessors;
// The properties this entity declares itself; -propertiesByName has copies of the superentities' ones too.
- (NSDictionary *) _ownPropertiesByName;
// Brings those copies, here and in the sub-entities, up to date.
- (void) _inheritProperties;
@end
