#import <Foundation/NSError.h>

// The error of a save or a resolution that could not settle conflicts.
NSError *_DarlingMergeError(NSInteger code, NSArray *conflicts);
