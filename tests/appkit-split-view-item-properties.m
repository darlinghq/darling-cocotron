/* Copyright (c) 2026 Darling Developers

 Permission is hereby granted, free of charge, to any person obtaining a copy of
 this software and associated documentation files (the "Software"), to deal in
 the Software without restriction, including without limitation the rights to
 use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of
 the Software, and to permit persons to whom the Software is furnished to do so,
 subject to the following conditions:

 The above copyright notice and this permission notice shall be included in all
 copies or substantial portions of the Software.

 THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
 IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS
 FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR
 COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER
 IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN
 CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE. */

#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

// Stand-in archiving an older NSSplitViewItem without separator or safe-area keys.
@interface LegacySplitViewItemStub : NSObject <NSCoding> {
    NSInteger _behavior;
}
- (NSInteger) behavior;
- (void) setBehavior: (NSInteger) behavior;
@end

@implementation LegacySplitViewItemStub
- (NSInteger) behavior {
    return _behavior;
}
- (void) setBehavior: (NSInteger) behavior {
    _behavior = behavior;
}
- (Class) classForKeyedArchiver {
    return [NSSplitViewItem class];
}
- (void) encodeWithCoder: (NSCoder *) coder {
    [coder encodeInteger: _behavior forKey: @"NSBehavior"];
}
- (id) initWithCoder: (NSCoder *) coder {
    (void) coder;
    return [super init];
}
@end

int main(void) {
    @autoreleasepool {
        NSViewController *vc = [[[NSViewController alloc] init] autorelease];
        NSSplitViewItem *item = [NSSplitViewItem sidebarWithViewController: vc];

        // Defaults
        CHECK([item titlebarSeparatorStyle] == NSTitlebarSeparatorStyleAutomatic);
        CHECK([item automaticallyAdjustsSafeAreaInsets] == NO);
        CHECK([item isAnimating] == NO);

        // Mutate & read back
        [item setTitlebarSeparatorStyle: NSTitlebarSeparatorStyleLine];
        [item setAutomaticallyAdjustsSafeAreaInsets: YES];
        [item setCollapsed: YES];
        CHECK([item titlebarSeparatorStyle] == NSTitlebarSeparatorStyleLine);
        CHECK([item automaticallyAdjustsSafeAreaInsets] == YES);
        CHECK([item isAnimating] == NO);

        // Keyed archive/unarchive round-trip
        NSMutableData *data = [NSMutableData data];
        NSKeyedArchiver *archiver = [[[NSKeyedArchiver alloc] initForWritingWithMutableData: data] autorelease];
        [archiver encodeObject: item forKey: @"root"];
        [archiver finishEncoding];

        NSKeyedUnarchiver *unarchiver = [[[NSKeyedUnarchiver alloc] initForReadingWithData: data] autorelease];
        NSSplitViewItem *decoded = [unarchiver decodeObjectForKey: @"root"];
        CHECK([decoded isKindOfClass: [NSSplitViewItem class]]);
        CHECK([decoded behavior] == NSSplitViewItemBehaviorSidebar);
        CHECK([decoded isCollapsed] == YES);
        CHECK([decoded titlebarSeparatorStyle] == NSTitlebarSeparatorStyleLine);
        CHECK([decoded automaticallyAdjustsSafeAreaInsets] == YES);
        CHECK([decoded isAnimating] == NO);
        CHECK([decoded viewController] != nil);

        // Unarchiving an item with no separator/safe-area keys preserves defaults
        LegacySplitViewItemStub *legacy = [[[LegacySplitViewItemStub alloc] init] autorelease];
        [legacy setBehavior: NSSplitViewItemBehaviorContentList];
        NSMutableData *legacyData = [NSMutableData data];
        NSKeyedArchiver *legacyArchiver = [[[NSKeyedArchiver alloc] initForWritingWithMutableData: legacyData] autorelease];
        [legacyArchiver encodeObject: legacy forKey: @"root"];
        [legacyArchiver finishEncoding];

        NSKeyedUnarchiver *legacyUnarchiver = [[[NSKeyedUnarchiver alloc] initForReadingWithData: legacyData] autorelease];
        NSSplitViewItem *decodedLegacy = [legacyUnarchiver decodeObjectForKey: @"root"];
        CHECK([decodedLegacy isKindOfClass: [NSSplitViewItem class]]);
        CHECK([decodedLegacy behavior] == NSSplitViewItemBehaviorContentList);
        CHECK([decodedLegacy titlebarSeparatorStyle] == NSTitlebarSeparatorStyleAutomatic);
        CHECK([decodedLegacy automaticallyAdjustsSafeAreaInsets] == NO);
        CHECK([decodedLegacy isAnimating] == NO);
    }
    if (failures == 0)
        printf("PASS: appkit-split-view-item-properties\n");
    return failures ? 1 : 0;
}
