/*
 * Copyright (C) 2026 Darling developers
 * SPDX-License-Identifier: GPL-3.0-or-later
 */
// Verify -[NSTextView replaceTextContainer:] only restores owned textStorage when the new
// container's layoutManager actually uses that storage (and clears/updates it otherwise).
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#include <stdio.h>

static int failures;
static const char kDeallocCanaryKey;

static void check_result(const char *label, BOOL ok) {
    printf("%s %s\n", ok ? "PASS" : "FAIL", label);
    failures += !ok;
}

@interface DeallocCanary : NSObject {
@public
    int *deallocCount;
}
@end

@implementation DeallocCanary
- (void) dealloc {
    if (deallocCount != NULL)
        (*deallocCount)++;
    [super dealloc];
}
@end

static void attachCanary(id target, int *deallocCount) {
    DeallocCanary *canary = [[DeallocCanary alloc] init];
    canary->deallocCount = deallocCount;
    objc_setAssociatedObject(target, &kDeallocCanaryKey, canary, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [canary release];
}

int main(void) {
    // 1. Normal replacement with a fresh container preserves the owned storage and layoutManager,
    //    and switching back (tc1 -> tc2 -> tc1) keeps ownership until tv1 is released.
    {
        int origDeallocs = 0;
        NSTextView *tv1 = nil;
        NSTextStorage *origStorage1 = nil;
        NSLayoutManager *origLM1 = nil;
        NSTextContainer *tc1 = nil;
        NSTextContainer *tc2 = nil;
        BOOL keptLM = NO, keptStorage = NO, matchedStorage = NO;
        BOOL backStorage = NO, backContainer = NO;

        @autoreleasepool {
            tv1 = [[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, 200, 100)];
            origStorage1 = [tv1 textStorage];
            attachCanary(origStorage1, &origDeallocs);
            origLM1 = [tv1 layoutManager];
            tc1 = [[tv1 textContainer] retain];
            tc2 = [[NSTextContainer alloc] initWithContainerSize: NSMakeSize(300, 100)];
            [tv1 replaceTextContainer: tc2];

            keptLM = ([tv1 layoutManager] == origLM1);
            keptStorage = ([tv1 textStorage] == origStorage1);
            matchedStorage = ([tv1 textStorage] == [[tc2 layoutManager] textStorage]);
        }

        check_result("normal replaceTextContainer keeps layoutManager", keptLM);
        check_result("normal replaceTextContainer keeps owned textStorage", keptStorage);
        check_result("normal replaceTextContainer matches new container's storage", matchedStorage);
        check_result("normal replaceTextContainer keeps owned storage alive", origDeallocs == 0);

        @autoreleasepool {
            [tv1 replaceTextContainer: tc1];
            backStorage = ([tv1 textStorage] == origStorage1);
            backContainer = ([tv1 textContainer] == tc1);
        }
        check_result("switching back tc2 -> tc1 keeps owned textStorage", backStorage);
        check_result("switching back tc2 -> tc1 sets textContainer", backContainer);
        check_result("switching back tc2 -> tc1 keeps owned storage alive", origDeallocs == 0);

        @autoreleasepool {
            [tc2 release];
            [tc1 release];
            [tv1 release];
        }
        check_result("owned storage freed when tv1 is released", origDeallocs == 1);
    }

    // 2. Replacing with nil removes old container from layoutManager, clears _textContainer & _textStorage,
    //    and promptly releases owned storage without leaking or double-releasing on [tv2 release].
    {
        int origDeallocs2 = 0;
        NSTextView *tv2 = nil;
        NSLayoutManager *lm2 = nil;
        NSTextContainer *oldTC2 = nil;
        BOOL clearedTC = NO, clearedStorage = NO, removedOldTC = NO;

        @autoreleasepool {
            tv2 = [[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, 200, 100)];
            [tv2 setString: @"hello"];
            attachCanary([tv2 textStorage], &origDeallocs2);
            lm2 = [[tv2 layoutManager] retain];
            oldTC2 = [[tv2 textContainer] retain];
            [tv2 replaceTextContainer: nil];

            clearedTC = ([tv2 textContainer] == nil);
            clearedStorage = ([tv2 textStorage] == nil);
            removedOldTC = ([[lm2 textContainers] indexOfObjectIdenticalTo: oldTC2] == NSNotFound);
        }

        check_result("replaceTextContainer:nil clears textContainer", clearedTC);
        check_result("replaceTextContainer:nil clears textStorage", clearedStorage);
        check_result("replaceTextContainer:nil removes old container from layoutManager", removedOldTC);

        @autoreleasepool {
            [oldTC2 release];
            [lm2 release];
        }
        check_result("replaceTextContainer:nil frees owned storage before tv2 release", origDeallocs2 == 1);

        @autoreleasepool {
            [tv2 release];
        }
        check_result("tv2 release after replaceTextContainer:nil does not double-free", origDeallocs2 == 1);
    }

    // 3. Replacing with a layout-manager-less container must not restore the old storage
    {
        int origDeallocs3 = 0;
        NSTextView *tv3 = nil;
        NSTextContainer *bareTC = nil;
        BOOL setTC = NO, clearedStorage = NO;

        @autoreleasepool {
            tv3 = [[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, 200, 100)];
            attachCanary([tv3 textStorage], &origDeallocs3);
            [[tv3 textContainer] setLayoutManager: nil];
            bareTC = [[NSTextContainer alloc] initWithContainerSize: NSMakeSize(200, 100)];
            [tv3 replaceTextContainer: bareTC];

            setTC = ([tv3 textContainer] == bareTC);
            clearedStorage = ([tv3 textStorage] == nil);
        }

        check_result("bare container replacement sets textContainer", setTC);
        check_result("bare container replacement sets textStorage to nil", clearedStorage);
        check_result("bare container replacement frees owned storage", origDeallocs3 == 1);

        @autoreleasepool {
            [bareTC release];
            [tv3 release];
        }
        check_result("tv3 release after bare container does not double-free", origDeallocs3 == 1);
    }

    // 4. Replacing from a layout-manager-less container to a container owned by another storage uses the new storage,
    //    and non-owning replaceTextContainer:nil clears both textContainer and textStorage.
    {
        int oldDeallocs4 = 0;
        int otherDeallocs = 0;
        NSTextView *tv4 = nil;
        NSTextStorage *oldStorage4 = nil;
        NSTextStorage *otherStorage = nil;
        NSLayoutManager *otherLM = nil;
        NSTextContainer *otherTC = nil;
        BOOL setOtherTC = NO, usedOtherStorage = NO;
        BOOL nonOwningClearedTC = NO, nonOwningClearedStorage = NO;

        @autoreleasepool {
            tv4 = [[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, 200, 100)];
            oldStorage4 = [tv4 textStorage];
            attachCanary(oldStorage4, &oldDeallocs4);
            [[tv4 textContainer] setLayoutManager: nil];

            otherStorage = [[NSTextStorage alloc] initWithString: @"other"];
            attachCanary(otherStorage, &otherDeallocs);
            otherLM = [[NSLayoutManager alloc] init];
            otherTC = [[NSTextContainer alloc] initWithContainerSize: NSMakeSize(250, 100)];
            [otherStorage addLayoutManager: otherLM];
            [otherLM addTextContainer: otherTC];

            [tv4 replaceTextContainer: otherTC];
            setOtherTC = ([tv4 textContainer] == otherTC);
            usedOtherStorage = ([tv4 textStorage] == otherStorage && [tv4 textStorage] != oldStorage4);
        }

        check_result("other-storage container sets textContainer", setOtherTC);
        check_result("other-storage container uses otherStorage, not oldStorage", usedOtherStorage);
        check_result("other-storage container frees old owned storage", oldDeallocs4 == 1);
        check_result("otherStorage stays alive before release", otherDeallocs == 0);

        @autoreleasepool {
            [tv4 replaceTextContainer: nil];
            nonOwningClearedTC = ([tv4 textContainer] == nil);
            nonOwningClearedStorage = ([tv4 textStorage] == nil);
        }
        check_result("non-owning replaceTextContainer:nil clears textContainer", nonOwningClearedTC);
        check_result("non-owning replaceTextContainer:nil clears textStorage", nonOwningClearedStorage);
        check_result("non-owning replaceTextContainer:nil keeps external otherStorage alive", otherDeallocs == 0);

        @autoreleasepool {
            [otherTC release];
            [otherLM release];
            [otherStorage release];
            [tv4 release];
        }
        check_result("otherStorage deallocated after all owners released", otherDeallocs == 1);
    }

    printf(failures ? "FAILED\n" : "OK\n");
    return failures ? 1 : 0;
}
