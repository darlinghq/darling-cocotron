// Regression test verifying KVO notifications for @"safeAreaInsets" when:
// - setAdditionalSafeAreaInsets: changes on a parent view (fires on parent and descendant,
//   and does not fire when unchanged)
// - a full-size content window toggles toolbar visibility (fires on contentView and descendant)
// Build without ARC.
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>

static int failures;

static void expectBool(BOOL condition, const char *what) {
    printf("%s %s\n", condition ? "PASS" : "FAIL", what);
    if (!condition)
        failures++;
}

@interface SafeAreaSpyView : NSView {
@public
    int willCount;
    int didCount;
    CGFloat observedTopAtWill;
    CGFloat observedTopAtDid;
}
@end

@implementation SafeAreaSpyView
- (void) willChangeValueForKey: (NSString *) key {
    if ([key isEqualToString: @"safeAreaInsets"]) {
        willCount++;
        observedTopAtWill = [self safeAreaInsets].top;
    }
    [super willChangeValueForKey: key];
}
- (void) didChangeValueForKey: (NSString *) key {
    if ([key isEqualToString: @"safeAreaInsets"]) {
        didCount++;
        observedTopAtDid = [self safeAreaInsets].top;
    }
    [super didChangeValueForKey: key];
}
@end

@interface SafeAreaObserver : NSObject {
@public
    int kvoCount;
    CGFloat lastOldTop;
    CGFloat lastNewTop;
}
@end

@implementation SafeAreaObserver
- (void) observeValueForKeyPath: (NSString *) keyPath
                       ofObject: (id) object
                         change: (NSDictionary *) change
                        context: (void *) context {
    (void)object;
    (void)context;
    if ([keyPath isEqualToString: @"safeAreaInsets"]) {
        kvoCount++;
        NSValue *oldVal = [change objectForKey: NSKeyValueChangeOldKey];
        NSValue *newVal = [change objectForKey: NSKeyValueChangeNewKey];
        if (oldVal != nil) {
            NSEdgeInsets e = NSEdgeInsetsMake(-1, 0, 0, 0);
            [oldVal getValue: &e];
            lastOldTop = e.top;
        }
        if (newVal != nil) {
            NSEdgeInsets e = NSEdgeInsetsMake(-1, 0, 0, 0);
            [newVal getValue: &e];
            lastNewTop = e.top;
        }
    }
}
@end

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];

        SafeAreaSpyView *parent = [[[SafeAreaSpyView alloc]
            initWithFrame: NSMakeRect(0, 0, 300, 200)] autorelease];
        SafeAreaSpyView *child = [[[SafeAreaSpyView alloc]
            initWithFrame: NSMakeRect(0, 100, 300, 100)] autorelease];
        [parent addSubview: child];

        SafeAreaObserver *parentObs = [[[SafeAreaObserver alloc] init] autorelease];
        SafeAreaObserver *childObs = [[[SafeAreaObserver alloc] init] autorelease];
        [parent addObserver: parentObs forKeyPath: @"safeAreaInsets"
                    options: NSKeyValueObservingOptionOld | NSKeyValueObservingOptionNew context: NULL];
        [child addObserver: childObs forKeyPath: @"safeAreaInsets"
                   options: NSKeyValueObservingOptionOld | NSKeyValueObservingOptionNew context: NULL];

        [parent setAdditionalSafeAreaInsets: NSEdgeInsetsMake(24, 0, 0, 0)];
        expectBool(parent->willCount == 1 && parent->didCount == 1,
            "parent receives will/didChangeValueForKey:@\"safeAreaInsets\"");
        expectBool(child->willCount == 1 && child->didCount == 1,
            "descendant receives will/didChangeValueForKey:@\"safeAreaInsets\"");
        expectBool(parentObs->kvoCount == 1 && childObs->kvoCount == 1,
            "KVO observers fire on both parent and descendant");
        expectBool(fabs(parent->observedTopAtWill - 0.0) < 0.5 &&
                   fabs(child->observedTopAtWill - 0.0) < 0.5,
            "old safeAreaInsets.top visible during willChangeValueForKey:");
        expectBool(fabs(parent->observedTopAtDid - 24.0) < 0.5 &&
                   fabs(child->observedTopAtDid - 24.0) < 0.5,
            "updated safeAreaInsets.top visible during didChangeValueForKey:");
        expectBool(fabs(parentObs->lastOldTop - 0.0) < 0.5 && fabs(parentObs->lastNewTop - 24.0) < 0.5 &&
                   fabs(childObs->lastOldTop - 0.0) < 0.5 && fabs(childObs->lastNewTop - 24.0) < 0.5,
            "KVO change dictionary carries old=0 new=24");

        // Unchanged insets must not re-fire KVO.
        [parent setAdditionalSafeAreaInsets: NSEdgeInsetsMake(24, 0, 0, 0)];
        expectBool(parent->didCount == 1 && child->didCount == 1 &&
                   parentObs->kvoCount == 1 && childObs->kvoCount == 1,
            "unchanged additionalSafeAreaInsets does not fire KVO");

        [parent removeObserver: parentObs forKeyPath: @"safeAreaInsets"];
        [child removeObserver: childObs forKeyPath: @"safeAreaInsets"];

        // Full-size content window toolbar toggle notifies contentView and descendants.
        NSWindow *win = [[NSWindow alloc]
            initWithContentRect: NSMakeRect(0, 0, 400, 300)
                      styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskFullSizeContentView
                        backing: NSBackingStoreBuffered
                          defer: NO];
        [win setReleasedWhenClosed: NO];
        SafeAreaSpyView *content = [[[SafeAreaSpyView alloc]
            initWithFrame: NSMakeRect(0, 0, 400, 300)] autorelease];
        SafeAreaSpyView *banner = [[[SafeAreaSpyView alloc]
            initWithFrame: NSMakeRect(0, 250, 400, 50)] autorelease];
        [content addSubview: banner];
        [win setContentView: content];

        SafeAreaObserver *contentObs = [[[SafeAreaObserver alloc] init] autorelease];
        SafeAreaObserver *bannerObs = [[[SafeAreaObserver alloc] init] autorelease];
        [content addObserver: contentObs forKeyPath: @"safeAreaInsets"
                     options: NSKeyValueObservingOptionOld | NSKeyValueObservingOptionNew context: NULL];
        [banner addObserver: bannerObs forKeyPath: @"safeAreaInsets"
                    options: NSKeyValueObservingOptionOld | NSKeyValueObservingOptionNew context: NULL];

        NSToolbar *tb = [[[NSToolbar alloc] initWithIdentifier: @"SafeAreaTest"] autorelease];
        int beforeWill = content->willCount;
        int beforeDid = content->didCount;
        int bannerBeforeDid = banner->didCount;
        int beforeKvo = contentObs->kvoCount;
        int bannerBeforeKvo = bannerObs->kvoCount;
        [win setToolbar: tb];
        [win orderFront: nil];
        expectBool(content->willCount > beforeWill && content->didCount > beforeDid &&
                   banner->didCount > bannerBeforeDid &&
                   contentObs->kvoCount > beforeKvo && bannerObs->kvoCount > bannerBeforeKvo,
            "attaching toolbar to full-size content window notifies safeAreaInsets KVO");
        expectBool(content->observedTopAtDid > content->observedTopAtWill &&
                   banner->observedTopAtDid > banner->observedTopAtWill,
            "attaching toolbar reports old < new safeAreaInsets.top across will/did");
        expectBool(contentObs->lastNewTop > contentObs->lastOldTop &&
                   bannerObs->lastNewTop > bannerObs->lastOldTop,
            "attaching toolbar KVO change dict has old < new safeAreaInsets.top");

        int afterAttachDid = content->didCount;
        int bannerAfterAttachDid = banner->didCount;
        int afterAttachKvo = contentObs->kvoCount;
        int bannerAfterAttachKvo = bannerObs->kvoCount;
        [tb setVisible: NO];
        expectBool(content->didCount > afterAttachDid && banner->didCount > bannerAfterAttachDid &&
                   contentObs->kvoCount > afterAttachKvo && bannerObs->kvoCount > bannerAfterAttachKvo,
            "hiding toolbar on full-size content window notifies safeAreaInsets KVO");
        expectBool(content->observedTopAtDid < content->observedTopAtWill &&
                   banner->observedTopAtDid < banner->observedTopAtWill,
            "hiding toolbar reports old > new safeAreaInsets.top across will/did");
        expectBool(contentObs->lastOldTop > contentObs->lastNewTop &&
                   bannerObs->lastOldTop > bannerObs->lastNewTop,
            "hiding toolbar KVO change dict has old > new safeAreaInsets.top");

        [content removeObserver: contentObs forKeyPath: @"safeAreaInsets"];
        [banner removeObserver: bannerObs forKeyPath: @"safeAreaInsets"];

        [win close];
        [win release];
    }
    printf(failures ? "FAIL (%d)\n" : "PASS\n", failures);
    return failures != 0;
}
