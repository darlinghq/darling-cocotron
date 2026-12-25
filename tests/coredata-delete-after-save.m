// CFLAGS: -fno-objc-arc -framework Foundation -framework CoreData
// Copyright (C) 2026 Lubos Dolezel
//
// Delete an object again after its deletion was saved, then save: macOS does not raise.
#import <CoreData/CoreData.h>
int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    NSAttributeDescription *a = [[NSAttributeDescription new] autorelease];
    [a setName: @"name"]; [a setAttributeType: NSStringAttributeType];
    NSEntityDescription *e = [[NSEntityDescription new] autorelease];
    [e setName: @"E"]; [e setProperties: @[a]];
    NSManagedObjectModel *m = [[NSManagedObjectModel new] autorelease];
    [m setEntities: @[e]];
    int failed = 0;
    for (NSString *type in @[NSInMemoryStoreType, NSSQLiteStoreType, NSXMLStoreType]) {
        NSPersistentStoreCoordinator *c = [[[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel: m] autorelease];
        NSURL *url = [NSURL fileURLWithPath: [NSString stringWithFormat: @"/tmp/dd-%d-%@", getpid(), type]];
        NSError *err = nil;
        [c addPersistentStoreWithType: type configuration: nil URL: url options: nil error: &err];
        NSManagedObjectContext *x = [[NSManagedObjectContext new] autorelease];
        [x setPersistentStoreCoordinator: c];
        NSManagedObject *o = [NSEntityDescription insertNewObjectForEntityForName: @"E" inManagedObjectContext: x];
        [x save: NULL];
        [x deleteObject: o];
        [x save: NULL];
        @try {
            [x deleteObject: o];
            BOOL ok = [x save: &err];
            printf("%s %s: second delete, save=%d deleted=%lu hasChanges=%d\n", ok ? "PASS" : "FAIL", [type UTF8String], ok,
                   (unsigned long) [[x deletedObjects] count], [x hasChanges]);
            failed += !ok;
        } @catch (NSException *ex) {
            printf("FAIL %s: %s\n", [type UTF8String], [[ex description] UTF8String]);
            failed++;
        }
        unlink([[url path] fileSystemRepresentation]);
    }
    [pool drain];
    return failed;
}
