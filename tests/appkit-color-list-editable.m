#import <AppKit/AppKit.h>
#include <stdio.h>
#include <sys/stat.h>
#include <unistd.h>

extern NSExceptionName NSColorListNotEditableException;

static int gFailures = 0;

static void check(int cond, const char *desc) {
    if (cond) {
        printf("PASS: %s\n", desc);
    } else {
        printf("FAIL: %s\n", desc);
        gFailures++;
    }
}

@interface ChangeObserver : NSObject {
@public
    NSUInteger count;
}
- (void) colorListDidChange: (NSNotification *) note;
@end

@implementation ChangeObserver
- (void) colorListDidChange: (NSNotification *) note {
    count++;
}
@end

static BOOL trySetColor(NSColorList *list, NSColor *color, NSString *key) {
    @try {
        [list setColor: color forKey: key];
    } @catch (NSException *ex) {
        return [[ex name] isEqualToString: NSColorListNotEditableException];
    }
    return NO;
}

static BOOL tryInsertColor(NSColorList *list, NSColor *color, NSString *key, NSUInteger idx) {
    @try {
        [list insertColor: color key: key atIndex: idx];
    } @catch (NSException *ex) {
        return [[ex name] isEqualToString: NSColorListNotEditableException];
    }
    return NO;
}

static BOOL tryRemoveColor(NSColorList *list, NSString *key) {
    @try {
        [list removeColorWithKey: key];
    } @catch (NSException *ex) {
        return [[ex name] isEqualToString: NSColorListNotEditableException];
    }
    return NO;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSFileManager *fm = [NSFileManager defaultManager];
        NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
        ChangeObserver *observer = [[[ChangeObserver alloc] init] autorelease];
        [nc addObserver: observer selector: @selector(colorListDidChange:)
                   name: NSColorListDidChangeNotification object: nil];

        // 0. Dynamic system color initialization works via internal catalog write path.
        NSColor *textColor = [NSColor textColor];
        NSColor *labelColor = [NSColor labelColor];
        NSColor *controlTextColor = [NSColor controlTextColor];
        check(textColor != nil && labelColor != nil && controlTextColor != nil,
              "dynamic system colors initialize without raising");

        // 1. Programmatic color list (no backing file) is editable.
        NSColorList *userList = [[[NSColorList alloc] initWithName: @"UserList"] autorelease];
        check([userList isEditable], "programmatic color list is editable");
        NSUInteger baseCount = observer->count;
        [userList setColor: [NSColor redColor] forKey: @"Red"];
        check([[userList allKeys] count] == 1 && [userList colorWithKey: @"Red"] != nil,
              "programmatic setColor:forKey: succeeds");
        check(observer->count == baseCount + 1, "programmatic setColor:forKey: posts notification");
        [userList insertColor: [NSColor blueColor] key: @"Blue" atIndex: 0];
        check([[userList allKeys] count] == 2 && [[[userList allKeys] objectAtIndex: 0] isEqualToString: @"Blue"],
              "programmatic insertColor:key:atIndex: succeeds");
        check(observer->count == baseCount + 2, "programmatic insertColor:key:atIndex: posts notification");
        [userList removeColorWithKey: @"Red"];
        check([[userList allKeys] count] == 1 && [userList colorWithKey: @"Red"] == nil,
              "programmatic removeColorWithKey: succeeds");
        check(observer->count == baseCount + 3, "programmatic removeColorWithKey: posts notification");
        [userList removeFile];
        check([userList isEditable] && [[userList allKeys] count] == 1,
              "removeFile on programmatic list leaves list intact");

        // 2. Built-in color lists are read-only, reject mutations, and do not notify.
        NSArray *builtInNames = [NSArray arrayWithObjects: @"Basic", @"System", @"Web", nil];
        for (NSString *name in builtInNames) {
            NSColorList *builtIn = [NSColorList colorListNamed: name];
            NSString *label = [NSString stringWithFormat: @"built-in %@ is not editable", name];
            check(builtIn != nil && ![builtIn isEditable], [label UTF8String]);

            NSUInteger beforeCount = [[builtIn allKeys] count];
            NSUInteger beforeNotes = observer->count;
            NSString *existingKey = beforeCount > 0 ? [[builtIn allKeys] objectAtIndex: 0] : @"Black";

            NSString *setLabel = [NSString stringWithFormat: @"built-in %@ setColor: raises", name];
            check(trySetColor(builtIn, [NSColor greenColor], @"__TestNew__"), [setLabel UTF8String]);
            NSString *insLabel = [NSString stringWithFormat: @"built-in %@ insertColor: raises", name];
            check(tryInsertColor(builtIn, [NSColor greenColor], @"__TestNew__", 0), [insLabel UTF8String]);
            NSString *remLabel = [NSString stringWithFormat: @"built-in %@ removeColorWithKey: raises", name];
            check(tryRemoveColor(builtIn, existingKey), [remLabel UTF8String]);
            NSString *unchangedLabel = [NSString stringWithFormat: @"built-in %@ keys unchanged", name];
            check([[builtIn allKeys] count] == beforeCount, [unchangedLabel UTF8String]);
            NSString *noteLabel = [NSString stringWithFormat: @"built-in %@ rejected mutations post no notification", name];
            check(observer->count == beforeNotes, [noteLabel UTF8String]);

            [builtIn removeFile];
            NSString *keepLabel = [NSString stringWithFormat: @"built-in %@ kept after removeFile", name];
            check([NSColorList colorListNamed: name] == builtIn, [keepLabel UTF8String]);
        }

        // Dynamic system colors remain accessible after reading built-in System list.
        check([NSColor textColor] != nil && [NSColor controlTextColor] != nil,
              "dynamic system colors still accessible after System list checks");

        // Prepare temp dir for file-backed tests.
        NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:
                [NSString stringWithFormat: @"cl-editable-test-%d", getpid()]];
        [fm createDirectoryAtPath: dir withIntermediateDirectories: YES attributes: nil error: NULL];

        // 3. Empty path and directory path are not editable, and removeFile preserves the directory.
        NSColorList *emptyPathList = [[[NSColorList alloc] initWithName: @"EmptyPath" fromFile: @""] autorelease];
        check(![emptyPathList isEditable], "empty path color list is not editable");
        NSColorList *dirList = [[[NSColorList alloc] initWithName: @"DirList" fromFile: dir] autorelease];
        check(![dirList isEditable], "directory-backed color list is not editable");
        [dirList removeFile];
        BOOL stillDir = NO;
        check([fm fileExistsAtPath: dir isDirectory: &stillDir] && stillDir,
              "removeFile does not delete directory");

        // 4. Writable file-backed color list.
        NSColorList *writable = [[[NSColorList alloc] initWithName: @"WritableList"] autorelease];
        [writable setColor: [NSColor redColor] forKey: @"Red"];
        NSString *writablePath = [dir stringByAppendingPathComponent: @"WritableList.clr"];
        check([writable writeToFile: writablePath], "writeToFile: writable color list succeeds");
        NSColorList *reloaded = [[[NSColorList alloc] initWithName: @"WritableList" fromFile: writablePath] autorelease];
        check([reloaded isEditable], "writable file-backed color list is editable");
        [reloaded setColor: [NSColor blueColor] forKey: @"Blue"];
        check([[reloaded allKeys] count] == 2, "writable file-backed mutation succeeds");
        [reloaded removeFile];
        check(![fm fileExistsAtPath: writablePath], "removeFile deletes writable backing file");
        [reloaded removeFile];
        check([[reloaded allKeys] count] == 2, "second removeFile on deleted list preserves in-memory keys");

        // 5. Read-only file-backed color list.
        NSColorList *roSrc = [[[NSColorList alloc] initWithName: @"ReadOnlyList"] autorelease];
        [roSrc setColor: [NSColor redColor] forKey: @"Red"];
        NSString *roPath = [dir stringByAppendingPathComponent: @"ReadOnlyList.clr"];
        check([roSrc writeToFile: roPath], "writeToFile: read-only test file succeeds");
        chmod([roPath fileSystemRepresentation], 0444);
        NSColorList *roList = [[[NSColorList alloc] initWithName: @"ReadOnlyList" fromFile: roPath] autorelease];
        if (![fm isWritableFileAtPath: roPath]) {
            NSArray *roBeforeKeys = [[[roList allKeys] copy] autorelease];
            NSUInteger roBeforeNotes = observer->count;
            check(![roList isEditable], "read-only file-backed color list is not editable");
            check(trySetColor(roList, [NSColor blueColor], @"Blue"),
                  "read-only setColor: raises NSColorListNotEditableException");
            check(tryInsertColor(roList, [NSColor blueColor], @"Blue", 0),
                  "read-only insertColor: raises NSColorListNotEditableException");
            check(tryRemoveColor(roList, @"Red"),
                  "read-only removeColorWithKey: raises NSColorListNotEditableException");
            check([[roList allKeys] isEqualToArray: roBeforeKeys],
                  "read-only keys unchanged after rejected mutations");
            check(observer->count == roBeforeNotes,
                  "read-only rejected mutations post no notification");
            [roList removeFile];
            check([fm fileExistsAtPath: roPath], "removeFile does not delete read-only file");
        } else {
            printf("SKIP: read-only chmod check (file still writable, e.g. running as root)\n");
        }
        chmod([roPath fileSystemRepresentation], 0644);

        // 6. Read-only parent directory checks (missing file, nested missing file, writable file unlink failure).
        NSString *roDir = [dir stringByAppendingPathComponent: @"rodir"];
        [fm createDirectoryAtPath: roDir withIntermediateDirectories: YES attributes: nil error: NULL];
        NSString *inRoDirPath = [roDir stringByAppendingPathComponent: @"Existing.clr"];
        check([roSrc writeToFile: inRoDirPath], "writeToFile: file inside rodir succeeds");
        chmod([roDir fileSystemRepresentation], 0555);
        if (![fm isWritableFileAtPath: roDir]) {
            NSColorList *missingInRo = [[[NSColorList alloc] initWithName: @"MissingRo"
                    fromFile: [roDir stringByAppendingPathComponent: @"Missing.clr"]] autorelease];
            check(![missingInRo isEditable], "nonexistent file in read-only parent is not editable");
            NSColorList *nestedInRo = [[[NSColorList alloc] initWithName: @"NestedRo"
                    fromFile: [roDir stringByAppendingPathComponent: @"sub/Missing.clr"]] autorelease];
            check(![nestedInRo isEditable], "nested nonexistent file under read-only ancestor is not editable");
            NSColorList *existingInRo = [[[NSColorList alloc] initWithName: @"ExistingRo"
                    fromFile: inRoDirPath] autorelease];
            [existingInRo removeFile];
            check([fm fileExistsAtPath: inRoDirPath],
                  "removeFile leaves file intact when unlink fails in read-only parent");
        } else {
            printf("SKIP: read-only parent dir checks (dir still writable, e.g. running as root)\n");
        }
        chmod([roDir fileSystemRepresentation], 0755);

        // 7. Nonexistent file in a writable directory.
        NSString *missingPath = [dir stringByAppendingPathComponent: @"DoesNotExist.clr"];
        NSColorList *missing = [[[NSColorList alloc] initWithName: @"MissingList" fromFile: missingPath] autorelease];
        check([missing isEditable], "nonexistent file in writable dir is editable");

        [nc removeObserver: observer];
        [fm removeItemAtPath: dir error: NULL];
    }

    if (gFailures == 0) {
        puts("ALL PASSED");
        return 0;
    }
    printf("TOTAL FAILURES: %d\n", gFailures);
    return 1;
}
