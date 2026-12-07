#import <Foundation/Foundation.h>

// The flat list of one folder shown by the open and save panels: the folder's
// entries, sorted by name. Which entries are enabled is decided by a block.
@interface _NSFileSystemDataSource : NSObject {
    NSFileManager *_fileManager;
    NSURL *_rootURL;
    NSMutableArray *_entries;
    NSMutableArray *_directoryFlags;
    NSMutableArray *_enabledFlags;
    BOOL _showsHiddenFiles;
#if __BLOCKS__
    BOOL (^_enabledBlock)(NSURL *url, BOOL isDirectory);
#else
    id _enabledBlock;
#endif /* __BLOCKS__ */
}

// The folder listed; nil lists "/".
- (void) setRootURL: (NSURL *) url;
- (NSURL *) rootURL;

@property(nonatomic) BOOL showsHiddenFiles;
// Called for every entry when the folder is read, to learn whether the user can select it.
#if __BLOCKS__
@property(nonatomic, copy) BOOL (^enabledBlock)(NSURL *url, BOOL isDirectory);
#endif /* __BLOCKS__ */

// Reads the folder again.
- (void) reload;
- (NSArray *) entries;
- (BOOL) isDirectoryEntry: (NSURL *) url;
- (BOOL) isEnabledEntry: (NSURL *) url;

@end
