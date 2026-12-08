#import <Foundation/Foundation.h>

// What decides which entries of the list are enabled.
@protocol _NSFileSystemEntryTester <NSObject>
- (BOOL) _isEnabledURL: (NSURL *) url isDirectory: (BOOL) isDirectory;
@end

// The flat list of one folder shown by the open and save panels: the folder's
// entries, sorted by name. Which entries are enabled is decided by the entry tester.
@class NSImage;

@interface _NSFileSystemDataSource : NSObject {
    NSFileManager *_fileManager;
    NSURL *_rootURL;
    NSMutableArray *_entries;
    NSMutableArray *_directoryFlags;
    NSMutableArray *_enabledFlags;
    NSMutableDictionary *_icons;
    NSMutableDictionary *_kinds;
    BOOL _showsHiddenFiles;
    id<_NSFileSystemEntryTester> _entryTester;
}

// The folder listed; nil lists "/".
- (void) setRootURL: (NSURL *) url;
- (NSURL *) rootURL;

@property(nonatomic) BOOL showsHiddenFiles;
// Asked for every entry when the folder is read, to learn whether the user can select it; not retained. Without
// one every entry is enabled.
@property(nonatomic, assign) id<_NSFileSystemEntryTester> entryTester;

// Reads the folder again.
- (void) reload;
- (NSArray *) entries;
- (BOOL) isDirectoryEntry: (NSURL *) url;
- (BOOL) isEnabledEntry: (NSURL *) url;
- (NSImage *) iconOfEntry: (NSURL *) url;

@end
