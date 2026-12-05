#import <AppKit/NSView.h>

// Gives the views below root that translate no autoresizing mask the frames
// their constraints ask for. Returns whether any frame changed.
BOOL NSLayoutEngineLayOutSubtree(NSView *root);
