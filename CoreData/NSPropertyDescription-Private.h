#import <CoreData/NSPropertyDescription.h>

@interface NSPropertyDescription (DarlingModelConstruction)
- (void)_setEntity:(NSEntityDescription *)entity;
- (void)_checkMutable;
- (void)_encodePropertyWithCoder:(NSCoder *)coder;
// Makes a copy held by a sub-entity equal to the property it was copied from again.
- (void)_takeValuesFrom:(NSPropertyDescription *)source;
@end
