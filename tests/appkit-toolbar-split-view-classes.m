// NSTrackingSeparatorToolbarItem keeps the split view and divider index it is
// made with; NSSplitViewItemAccessoryViewController keeps its two flags and
// starts with automaticallyAppliesContentInsets YES and hidden NO.
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#include <stdlib.h>
#include <string.h>

// Archives no keys; the unarchiver maps it to the accessory, as a nib load does.
@interface ArchivedAccessory : NSObject <NSCoding>
@end

@implementation ArchivedAccessory
- (void)encodeWithCoder:(NSCoder *)coder {
}
- (id)initWithCoder:(NSCoder *)coder { return nil; }
@end

static void expect(BOOL condition, NSString *message)
{
    if (!condition)
    {
        NSLog(@"FAIL: %@", message);
        exit(1);
    }
}

int main(void)
{
    @autoreleasepool
    {
        NSSplitView *split = [[NSSplitView alloc] initWithFrame:NSMakeRect(0, 0, 100, 100)];
        NSUInteger base = [split retainCount];
        NSTrackingSeparatorToolbarItem *item =
            [NSTrackingSeparatorToolbarItem trackingSeparatorToolbarItemWithIdentifier:@"sep"
                                                                             splitView:split
                                                                          dividerIndex:2];
        // Retain counts are read straight from the object: going through the
        // atomic getter would add an autoreleased retain and hide a miss.
        expect([split retainCount] == base + 1, @"the item retains the split view");
        NSTrackingSeparatorToolbarItem *dup = [item copy];
        expect([split retainCount] == base + 2, @"a copy retains the split view");
        [dup release];
        expect([split retainCount] == base + 1, @"releasing the copy gives the retain back");
        [split release];
        expect(item != nil, @"factory returns an item");
        expect([item isKindOfClass:[NSToolbarItem class]], @"item is an NSToolbarItem");
        expect([[item itemIdentifier] isEqual:@"sep"], @"identifier is kept");
        expect(item.splitView != nil && [item.splitView isKindOfClass:[NSSplitView class]],
               @"split view outlives the caller's reference");
        expect(item.dividerIndex == 2, @"divider index is kept");
        item.dividerIndex = 5;
        expect(item.dividerIndex == 5, @"divider index is settable");

        NSSplitViewItemAccessoryViewController *accessory =
            [[[NSSplitViewItemAccessoryViewController alloc] init] autorelease];
        expect([accessory isKindOfClass:[NSViewController class]], @"accessory is a view controller");
        expect(accessory.automaticallyAppliesContentInsets, @"insets default to YES");
        expect(!accessory.hidden, @"hidden defaults to NO");
        accessory.hidden = YES;
        accessory.automaticallyAppliesContentInsets = NO;
        expect(accessory.hidden && !accessory.automaticallyAppliesContentInsets, @"flags are settable");
        NSMutableData *data = [NSMutableData data];
        NSKeyedArchiver *archiver = [[NSKeyedArchiver alloc] initForWritingWithMutableData:data];
        [archiver encodeObject:[[[ArchivedAccessory alloc] init] autorelease] forKey:@"root"];
        [archiver finishEncoding];
        [archiver release];
        NSKeyedUnarchiver *unarchiver = [[NSKeyedUnarchiver alloc] initForReadingWithData:data];
        [unarchiver setClass:[NSSplitViewItemAccessoryViewController class]
                forClassName:@"ArchivedAccessory"];
        NSSplitViewItemAccessoryViewController *decoded = [unarchiver decodeObjectForKey:@"root"];
        [unarchiver release];
        expect([decoded isKindOfClass:[NSSplitViewItemAccessoryViewController class]],
               @"the archive decodes to an accessory");
        expect(decoded.automaticallyAppliesContentInsets, @"a decoded accessory defaults to YES");
        expect(!decoded.hidden, @"a decoded accessory is not hidden");

        Class accCls = [NSSplitViewItemAccessoryViewController class];
        SEL getReqSel = sel_registerName("_barBackgroundRequirement");
        SEL setReqSel = sel_registerName("_setBarBackgroundRequirement:");
        Method getReqMethod = class_getInstanceMethod(accCls, getReqSel);
        Method setReqMethod = class_getInstanceMethod(accCls, setReqSel);
        expect(getReqMethod != NULL && setReqMethod != NULL,
               @"accessory implements private bar background requirement accessors");
        expect(class_getInstanceMethod(accCls, sel_registerName("barBackgroundRequirement")) == NULL &&
               class_getInstanceMethod(accCls, sel_registerName("setBarBackgroundRequirement:")) == NULL,
               @"public bar background requirement selectors are absent");
#if __LP64__
        expect(strcmp(method_getTypeEncoding(getReqMethod), "Q16@0:8") == 0,
               @"getter encoding matches Q16@0:8");
        expect(strcmp(method_getTypeEncoding(setReqMethod), "v24@0:8Q16") == 0,
               @"setter encoding matches v24@0:8Q16");
#else
        expect(strcmp(method_getTypeEncoding(getReqMethod), "I8@0:4") == 0,
               @"getter encoding matches I8@0:4");
        expect(strcmp(method_getTypeEncoding(setReqMethod), "v12@0:4I8") == 0,
               @"setter encoding matches v12@0:4I8");
#endif
        NSUInteger (*getReq)(id, SEL) = (NSUInteger (*)(id, SEL))method_getImplementation(getReqMethod);
        void (*setReq)(id, SEL, NSUInteger) = (void (*)(id, SEL, NSUInteger))method_getImplementation(setReqMethod);
        expect(getReq(accessory, getReqSel) == 1000, @"bar background requirement defaults to 1000");
        expect(getReq(decoded, getReqSel) == 1000, @"decoded accessory requirement defaults to 1000");
        NSUInteger others[] = {1, 0, 1000, NSUIntegerMax};
        for (size_t i = 0; i < sizeof(others) / sizeof(others[0]); i++)
        {
            setReq(accessory, setReqSel, 500);
            expect(getReq(accessory, getReqSel) == 500, @"bar background requirement keeps 500");
            expect(getReq(decoded, getReqSel) == 1000, @"bar background requirement is per-instance");
            setReq(accessory, setReqSel, others[i]);
            expect(getReq(accessory, getReqSel) == 1000, @"any other requirement reads as 1000");
        }
        NSLog(@"PASS: toolbar and split view classes");
    }
    return 0;
}
