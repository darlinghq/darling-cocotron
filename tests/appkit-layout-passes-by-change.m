// Copyright (C) 2026 Lubos Dolezel
//
// Which changes have the constraints of a window solved: only those of something the solution depends on. Setting what is set
// already, asking for -layout or -updateConstraints alone, and an intrinsic size that was invalidated but is the same, do not.
// The calls and frames checked are those of macOS 27.3; how often the solver runs is only known for Darling. No ARC.
#import <AppKit/AppKit.h>
#include <dlfcn.h>
#include <stdio.h>

static int failures;
#define CHECK(name, ok) do { BOOL good_ = (ok); printf("%s %s: %s\n", good_ ? "ok  " : "FAIL", name, #ok); failures += !good_; } while (0)

typedef struct { uint64_t passes, rebuilds, tierSolves, unchanged; } SolveCounts;
static SolveCounts (*statistics)(id root, int kind);

@interface Counted : NSView {
@public
    int asked, laidOut, updated;
    NSSize size;
}
@end

@implementation Counted
- (BOOL) isFlipped { return YES; }
- (NSSize) intrinsicContentSize { asked++; return size; }
- (void) layout { laidOut++; [super layout]; }
- (void) updateConstraints { updated++; [super updateConstraints]; }
@end

static NSWindow *window;
static Counted *leaf;
static uint64_t solves;

static uint64_t solvesNow(void) {
    if (statistics == NULL)
        return 0;
    SolveCounts counts = statistics([[window contentView] superview], 0);
    return counts.passes - counts.unchanged;
}

static void begin(void) {
    [window layoutIfNeeded];
    [window layoutIfNeeded];
    leaf->asked = leaf->laidOut = leaf->updated = 0;
    solves = solvesNow();
}

static BOOL solved(void) {
    [window layoutIfNeeded];
    return solvesNow() != solves;
}

static Counted *add(NSView *to, CGFloat width, CGFloat height) {
    Counted *view = [[[Counted alloc] initWithFrame: NSZeroRect] autorelease];
    view->size = NSMakeSize(width, height);
    [view setTranslatesAutoresizingMaskIntoConstraints: NO];
    [to addSubview: view];
    return view;
}

static NSLayoutConstraint *activate(NSLayoutConstraint *constraint) {
    [constraint setActive: YES];
    return constraint;
}

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];
    statistics = (SolveCounts (*)(id, int)) dlsym(RTLD_DEFAULT, "DarlingLayoutSolveStatistics");
    window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 400, 400) styleMask: NSTitledWindowMask
                                           backing: NSBackingStoreBuffered defer: YES];
    Counted *root = [[[Counted alloc] initWithFrame: NSMakeRect(0, 0, 400, 400)] autorelease];
    root->size = NSMakeSize(-1, -1);
    [window setContentView: root];
    Counted *box = add(root, -1, -1);
    leaf = add(box, 50, 20);
    Counted *next = add(box, 30, 10);
    activate([[box leadingAnchor] constraintEqualToAnchor: [root leadingAnchor]]);
    activate([[box topAnchor] constraintEqualToAnchor: [root topAnchor]]);
    activate([[box heightAnchor] constraintEqualToConstant: 200]);
    NSLayoutConstraint *width = activate([[box widthAnchor] constraintEqualToConstant: 300]);
    activate([[leaf leadingAnchor] constraintEqualToAnchor: [box leadingAnchor]]);
    activate([[leaf topAnchor] constraintEqualToAnchor: [box topAnchor]]);
    activate([[next leadingAnchor] constraintEqualToAnchor: [leaf trailingAnchor]]);
    activate([[next topAnchor] constraintEqualToAnchor: [box topAnchor]]);

    begin();
    CHECK("nothing", !solved() && leaf->laidOut == 0 && leaf->asked == 0);
    begin(); [leaf setNeedsLayout: YES];
    CHECK("-setNeedsLayout:", !solved() && leaf->laidOut == 1 && leaf->asked == 0);
    begin(); [leaf setNeedsDisplay: YES];
    CHECK("-setNeedsDisplay:", !solved() && leaf->laidOut == 0 && leaf->asked == 0);
    begin(); [leaf setNeedsUpdateConstraints: YES];
    CHECK("-setNeedsUpdateConstraints:", !solved() && leaf->updated == 1);
    begin(); [leaf setHidden: YES]; [leaf setHidden: NO];
    CHECK("-setHidden:", !solved() && leaf->asked == 0);
    begin(); [width setConstant: 300];
    CHECK("the same constant", !solved() && leaf->asked == 0);
    begin(); [width setPriority: NSLayoutPriorityRequired];
    CHECK("the same priority", !solved() && leaf->asked == 0);
    begin(); [width setActive: YES];
    CHECK("active already", !solved() && leaf->asked == 0);
    begin(); [leaf setFrame: [leaf frame]];
    CHECK("the same frame", !solved() && leaf->asked == 0);
    begin();
    [leaf setContentHuggingPriority: [leaf contentHuggingPriorityForOrientation: NSLayoutConstraintOrientationHorizontal]
                     forOrientation: NSLayoutConstraintOrientationHorizontal];
    CHECK("the same hugging priority", !solved() && leaf->asked == 0);
    begin(); [leaf invalidateIntrinsicContentSize];
    CHECK("the same intrinsic size", !solved() && leaf->asked > 0);

    // A size that changes without a word waits for -invalidateIntrinsicContentSize.
    begin(); leaf->size.width = 70; [leaf setNeedsLayout: YES];
    CHECK("a silent change of the size", !solved() && [leaf frame].size.width == 50);
    begin(); [leaf invalidateIntrinsicContentSize];
    CHECK("another intrinsic size", (solved() || statistics == NULL) && [leaf frame].size.width == 70 && [next frame].origin.x == 70);
    begin(); [width setConstant: 310];
    CHECK("another constant", (solved() || statistics == NULL) && [box frame].size.width == 310);
    begin(); [width setActive: NO]; activate([[box widthAnchor] constraintEqualToConstant: 320]);
    CHECK("another constraint", (solved() || statistics == NULL) && [box frame].size.width == 320);
    begin(); [next removeFromSuperview]; [box addSubview: next]; activate([[next leadingAnchor] constraintEqualToAnchor: [box leadingAnchor] constant: 7]);
    CHECK("another view tree", (solved() || statistics == NULL) && [next frame].origin.x == 7);

    printf(failures ? "FAIL\n" : "PASS\n");
    [pool release];
    return failures != 0;
}
