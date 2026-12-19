// CFLAGS: -framework Foundation -framework AppKit
//
// NSCollectionView initWithCoder: restores the drag source operation masks a keyed archive holds under
// NSDraggingSourceMaskForLocal and NSDraggingSourceMaskForNonLocal (the keys, and their values -1 and 0 for a
// view that never set them, were observed by archiving a collection view with the public API on macOS 26.1).
// Without them every unarchived view got the defaults whatever the archive said.

#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

@interface DragMaskStandIn : NSObject <NSCoding> {
@public
    BOOL hasMasks;
    NSInteger local, nonLocal;
}
@end
@implementation DragMaskStandIn
- (void) encodeWithCoder: (NSCoder *) coder {
    [coder encodeRect: NSMakeRect(0, 0, 200, 100) forKey: @"NSFrame"];
    if (hasMasks) {
        [coder encodeInteger: local forKey: @"NSDraggingSourceMaskForLocal"];
        [coder encodeInteger: nonLocal forKey: @"NSDraggingSourceMaskForNonLocal"];
    }
}
- (instancetype) initWithCoder: (NSCoder *) coder { return [super init]; }
@end

static NSCollectionView *unarchive(DragMaskStandIn *standIn) {
    NSMutableData *data = [NSMutableData data];
    NSKeyedArchiver *archiver = [[[NSKeyedArchiver alloc] initForWritingWithMutableData: data] autorelease];
    [archiver setClassName: @"NSCollectionView" forClass: [DragMaskStandIn class]];
    [archiver encodeObject: standIn forKey: @"root"];
    [archiver finishEncoding];
    NSKeyedUnarchiver *unarchiver = [[[NSKeyedUnarchiver alloc] initForReadingWithData: data] autorelease];
    return [unarchiver decodeObjectForKey: @"root"];
}

int main(void) {
    @autoreleasepool {

        DragMaskStandIn *set = [[[DragMaskStandIn alloc] init] autorelease];
        set->hasMasks = YES;
        set->local = NSDragOperationCopy | NSDragOperationMove;
        set->nonLocal = NSDragOperationCopy;
        NSCollectionView *view = unarchive(set);
        CHECK([view isKindOfClass: [NSCollectionView class]]);
        CHECK([view draggingSourceOperationMaskForLocal: YES] == (NSDragOperationCopy | NSDragOperationMove));
        CHECK([view draggingSourceOperationMaskForLocal: NO] == NSDragOperationCopy);

        DragMaskStandIn *archivedDefaults = [[[DragMaskStandIn alloc] init] autorelease];
        archivedDefaults->hasMasks = YES;
        archivedDefaults->local = -1;
        archivedDefaults->nonLocal = 0;
        NSCollectionView *defaults = unarchive(archivedDefaults);
        CHECK([defaults draggingSourceOperationMaskForLocal: YES] == (NSDragOperation) -1);
        CHECK([defaults draggingSourceOperationMaskForLocal: NO] == NSDragOperationNone);

        NSCollectionView *absent = unarchive([[[DragMaskStandIn alloc] init] autorelease]);
        CHECK([absent draggingSourceOperationMaskForLocal: YES] == (NSDragOperation) -1);
        CHECK([absent draggingSourceOperationMaskForLocal: NO] == NSDragOperationNone);

        if (failures) { fprintf(stderr, "%d failure(s)\n", failures); return 1; }
        printf("PASS\n");
    }
    return 0;
}
