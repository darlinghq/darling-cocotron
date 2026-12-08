// Copyright (C) 2026 Lubos Dolezel
//
// An application's NSView subclass may declare instance variables with any name its own; AppKit's state must not
// make such a declaration a "duplicate member". Old applications commonly keep their own _isHidden flag, next to
// the view's -isHidden. This file must compile, and the two flags must stay separate at run time.
#import <AppKit/AppKit.h>
#include <stdio.h>

@interface OwnFlagView : NSView {
    BOOL _isHidden;
    int _tag2;
}
- (BOOL) ownFlag;
- (void) setOwnFlag: (BOOL) flag;
@end

@implementation OwnFlagView
- (BOOL) ownFlag { return _isHidden; }
- (void) setOwnFlag: (BOOL) flag { _isHidden = flag; }
@end

static int failures;
#define CHECK(cond, label) do { if (!(cond)) { printf("FAIL %s (line %d)\n", label, __LINE__); failures++; } } while (0)

int main(void) {
    @autoreleasepool {
        OwnFlagView *view = [[OwnFlagView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)];
        CHECK(![view isHidden], "starts visible");
        CHECK(![view ownFlag], "own flag starts clear");
        [view setOwnFlag: YES];
        CHECK(![view isHidden], "own flag does not hide the view");
        [view setHidden: YES];
        CHECK([view isHidden], "setHidden: hides the view");
        [view setOwnFlag: NO];
        CHECK([view isHidden], "clearing the own flag does not show the view");
        [view setOwnFlag: YES];
        [view setHidden: NO];
        CHECK(![view isHidden], "setHidden:NO shows the view");
        CHECK([view ownFlag], "setHidden: leaves the own flag alone");
        NSView *parent = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 20, 20)];
        [parent addSubview: view];
        [parent setHidden: YES];
        CHECK([view isHiddenOrHasHiddenAncestor] && ![view isHidden], "hidden ancestor");
    }
    printf(failures ? "FAIL (%d)\n" : "PASS\n", failures);
    return failures != 0;
}
