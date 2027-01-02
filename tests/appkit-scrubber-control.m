// Copyright (C) 2027 Lubos Dolezel
//
// A source supplies reusable item views, and the scrubber asks its layout for
// only the items intersecting the visible rectangle.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %d: %s\n", __LINE__, #__VA_ARGS__); failures++; } } while (0)

@interface ScrubberSource : NSObject <NSScrubberDataSource, NSScrubberDelegate, NSScrubberFlowLayoutDelegate> {
    @public
    NSMutableArray *titles;
    NSUInteger requests;
}
@end

@implementation ScrubberSource
- (void) dealloc {
    [titles release];
    [super dealloc];
}
- (NSInteger) numberOfItemsForScrubber: (NSScrubber *) scrubber {
    return [titles count];
}
- (NSScrubberItemView *) scrubber: (NSScrubber *) scrubber viewForItemAtIndex: (NSInteger) index {
    requests++;
    NSScrubberTextItemView *view = [scrubber makeItemWithIdentifier: @"title" owner: self];
    [view setTitle: [titles objectAtIndex: index]];
    return view;
}
- (NSSize) scrubber: (NSScrubber *) scrubber layout: (NSScrubberFlowLayout *) layout sizeForItemAtIndex: (NSInteger) index {
    return NSMakeSize(index == 1 ? 35.5 : 28, 20);
}
@end

@interface ScrubberLayout : NSScrubberLayout
@end

@implementation ScrubberLayout
- (NSSize) scrubberContentSize { return NSMakeSize(200, 30); }
- (NSScrubberLayoutAttributes *) layoutAttributesForItemAtIndex: (NSInteger) index {
    if (index < 0 || index >= [[self scrubber] numberOfItems])
        return nil;
    NSScrubberLayoutAttributes *attributes = [[[self class] layoutAttributesClass] layoutAttributesForItemAtIndex: index];
    [attributes setFrame: NSMakeRect(index * 30, 0, 30, 30)];
    [attributes setAlpha: 0.75];
    return attributes;
}
- (NSSet *) layoutAttributesForItemsInRect: (NSRect) rect {
    NSMutableSet *result = [NSMutableSet set];
    for (NSInteger i = 0; i < [[self scrubber] numberOfItems]; i++) {
        NSScrubberLayoutAttributes *attributes = [self layoutAttributesForItemAtIndex: i];
        if (NSIntersectsRect([attributes frame], rect))
            [result addObject: attributes];
    }
    return result;
}
- (BOOL) shouldInvalidateLayoutForSelectionChange { return YES; }
@end

int main(void)
{
    setvbuf(stdout, NULL, _IONBF, 0);
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    [NSApplication sharedApplication];
    NSScrubber *scrubber = [[[NSScrubber alloc] initWithFrame: NSMakeRect(0, 0, 81, 30)] autorelease];
    CHECK([scrubber numberOfItems] == 0);
    CHECK([scrubber selectedIndex] == -1 && [scrubber highlightedIndex] == -1);
    CHECK([scrubber itemViewForItemAtIndex: -1] == nil);
    CHECK([scrubber makeItemWithIdentifier: @"unregistered" owner: nil] == nil);
    ScrubberSource *source = [[[ScrubberSource alloc] init] autorelease];
    source->titles = [[NSMutableArray alloc] initWithObjects: @"", @"one", @"two", @"three", @"four", nil];
    [scrubber registerClass: [NSScrubberTextItemView class] forItemIdentifier: @"title"];
    [scrubber registerNib: nil forItemIdentifier: @"unused"];
    NSScrubberFlowLayout *flow = [[[NSScrubberFlowLayout alloc] init] autorelease];
    [flow setItemSize: NSMakeSize(28, 20)];
    [flow setItemSpacing: 2.5];
    CHECK(NSEqualSizes([flow itemSize], NSMakeSize(28, 20)));
    CHECK([flow itemSpacing] == 2.5);
    [scrubber setScrubberLayout: flow];
    CHECK([scrubber scrubberLayout] == flow && [flow scrubber] == scrubber);
    [scrubber setDelegate: source];
    [scrubber setDataSource: source];
    CHECK([scrubber dataSource] == source && [scrubber delegate] == source);
    [scrubber reloadData];
    [scrubber layoutSubtreeIfNeeded];
    CHECK([scrubber numberOfItems] == 5);
    NSScrubberTextItemView *first = (id) [scrubber itemViewForItemAtIndex: 0];
    CHECK(first != nil && [[first title] isEqualToString: @""] && [first textField] != nil);
    CHECK([scrubber itemViewForItemAtIndex: 5] == nil);
    CHECK(NSWidth([[flow layoutAttributesForItemAtIndex: 1] frame]) == 35.5);
    CHECK([flow automaticallyMirrorsInRightToLeftLayout]);
    [flow invalidateLayoutForItemsAtIndexes: [NSIndexSet indexSetWithIndex: 0]];
    [flow invalidateLayout];
    CHECK(![flow shouldInvalidateLayoutForHighlightChange]);
    CHECK(![flow shouldInvalidateLayoutForChangeFromVisibleRect: NSZeroRect toVisibleRect: NSZeroRect]);

    [scrubber setSelectedIndex: 0];
    [scrubber layoutSubtreeIfNeeded];
    CHECK([first isSelected]);
    [first setHighlighted: YES];
    CHECK([first isHighlighted]);
    [first setSelected: NO];
    [first setHighlighted: NO];
    [scrubber setMode: NSScrubberModeFree];
    [scrubber setContinuous: YES];
    [scrubber setItemAlignment: NSScrubberAlignmentCenter];
    [scrubber setFloatsSelectionViews: YES];
    [scrubber setShowsAdditionalContentIndicators: YES];
    [scrubber setShowsArrowButtons: YES];
    CHECK([scrubber mode] == NSScrubberModeFree && [scrubber isContinuous]);
    CHECK([scrubber itemAlignment] == NSScrubberAlignmentCenter);
    CHECK([scrubber floatsSelectionViews] && [scrubber showsArrowButtons] && [scrubber showsAdditionalContentIndicators]);
    NSView *background = [[[NSView alloc] initWithFrame: NSZeroRect] autorelease];
    [scrubber setBackgroundView: background];
    CHECK([scrubber backgroundView] == background);
    [scrubber setSelectionBackgroundStyle: [NSScrubberSelectionStyle roundedBackgroundStyle]];
    [scrubber setSelectionOverlayStyle: [NSScrubberSelectionStyle outlineOverlayStyle]];
    CHECK([[scrubber selectionBackgroundStyle] makeSelectionView] != nil);
    CHECK([[scrubber selectionOverlayStyle] makeSelectionView] != nil);

#if __BLOCKS__
    [scrubber setSelectedIndex: 1];
    [scrubber performSequentialBatchUpdates: ^{
        [source->titles insertObject: @"new" atIndex: 0];
        [scrubber insertItemsAtIndexes: [NSIndexSet indexSetWithIndex: 0]];
        CHECK([scrubber selectedIndex] == 1 && [scrubber numberOfItems] == 5); // later
        id title = [[source->titles objectAtIndex: 2] retain];
        [source->titles removeObjectAtIndex: 2];
        [source->titles insertObject: title atIndex: 4];
        [title release];
        [scrubber moveItemAtIndex: 2 toIndex: 4];
        [source->titles removeLastObject];
        [scrubber removeItemsAtIndexes: [NSIndexSet indexSetWithIndex: 5]];
        [scrubber reloadItemsAtIndexes: [NSIndexSet indexSetWithIndex: 0]];
    }];
    CHECK([scrubber selectedIndex] == 4);
    CHECK([scrubber numberOfItems] == 5);
#endif
    [scrubber scrollItemAtIndex: 4 toAlignment: NSScrubberAlignmentTrailing];
    CHECK([scrubber itemViewForItemAtIndex: 4] != nil);

    NSScrubberProportionalLayout *proportional = [[[NSScrubberProportionalLayout alloc] initWithNumberOfVisibleItems: 2] autorelease];
    [proportional setNumberOfVisibleItems: 3];
    CHECK([proportional numberOfVisibleItems] == 3);
    [scrubber setScrubberLayout: proportional];
    [scrubber layoutSubtreeIfNeeded];
    CHECK([proportional scrubberContentSize].width > NSWidth([proportional visibleRect]));
    NSScrubberProportionalLayout *decoded = [NSKeyedUnarchiver unarchiveObjectWithData:
        [NSKeyedArchiver archivedDataWithRootObject: proportional]];
    CHECK([decoded numberOfVisibleItems] == 3);

    ScrubberLayout *custom = [[[ScrubberLayout alloc] init] autorelease];
    [scrubber setScrubberLayout: custom];
    [custom prepareLayout];
    CHECK([custom shouldInvalidateLayoutForSelectionChange]);
    NSSet *attributes = [custom layoutAttributesForItemsInRect: NSMakeRect(0, 0, 20, 20)];
    CHECK([attributes count] == 1 && [[attributes anyObject] alpha] == 0.75);
    NSScrubberArrangedView *arranged = [[[NSScrubberArrangedView alloc] initWithFrame: NSZeroRect] autorelease];
    [arranged applyLayoutAttributes: [attributes anyObject]];
    CHECK(NSWidth([arranged frame]) == 30 && [arranged alphaValue] == 0.75);

    NSScrubberImageItemView *imageView = [[[NSScrubberImageItemView alloc] initWithFrame: NSMakeRect(0, 0, 20, 20)] autorelease];
    NSImage *image = [[[NSImage alloc] initWithSize: NSMakeSize(10, 10)] autorelease];
    [imageView setImage: image];
    [imageView setImageAlignment: NSImageAlignRight];
    CHECK([imageView image] != nil && NSEqualSizes([[imageView image] size], NSMakeSize(10, 10)));
    CHECK([imageView imageAlignment] == NSImageAlignRight);
    [imageView setImage: nil];
    CHECK([imageView image] == nil);
    NSScrubberSelectionStyle *style = [NSKeyedUnarchiver unarchiveObjectWithData:
        [NSKeyedArchiver archivedDataWithRootObject: [NSScrubberSelectionStyle outlineOverlayStyle]]];
    CHECK([style makeSelectionView] != nil);
    // Observed on macOS 10.14.4 and 26.7.3
    CHECK([NSScrubberSelectionStyle outlineOverlayStyle] == [NSScrubberSelectionStyle outlineOverlayStyle]);
    CHECK([[[[NSScrubberProportionalLayout alloc] init] autorelease] numberOfVisibleItems] == 5);
    NSString *raised = nil;
    @try {
        [[[NSScrubberProportionalLayout alloc] initWithNumberOfVisibleItems: 0] autorelease];
    } @catch (NSException *e) {
        raised = [e name];
    }
    CHECK([raised isEqual: NSInternalInconsistencyException]);
    NSScrubber *later = [[[NSScrubber alloc] initWithFrame: NSMakeRect(0, 0, 200, 30)] autorelease];
    CHECK([[later scrubberLayout] isKindOfClass: [NSScrubberFlowLayout class]]);
    CHECK(NSEqualSizes([(NSScrubberFlowLayout *) [later scrubberLayout] itemSize], NSMakeSize(50, 30)));
    // a selection is kept though there is no such item yet
    [later setSelectedIndex: 3];
    CHECK([later selectedIndex] == 3);
    [later setSelectedIndex: 99];
    CHECK([later selectedIndex] == 99);
    [later registerClass: [NSScrubberTextItemView class] forItemIdentifier: @"title"];
    [later setDataSource: source];
    [later reloadData];
    CHECK([later numberOfItems] == (NSInteger) [source->titles count]);
    CHECK([later selectedIndex] == -1);
    // a layout goes to the scrubber that took it last
    NSScrubber *other = [[[NSScrubber alloc] initWithFrame: NSMakeRect(0, 0, 50, 30)] autorelease];
    NSScrubberLayout *shared = [later scrubberLayout];
    [other setScrubberLayout: shared];
    CHECK([shared scrubber] == other && [later scrubberLayout] == shared);
    [later setBackgroundColor: [NSColor redColor]];
    [later setShowsArrowButtons: YES];
    NSScrubber *unarchived = [NSKeyedUnarchiver unarchiveObjectWithData: [NSKeyedArchiver archivedDataWithRootObject: later]];
    CHECK([[unarchived backgroundColor] isEqual: [NSColor redColor]]);
    CHECK([[unarchived subviews] count] == [[later subviews] count]);
    [pool drain];
    if (failures == 0)
        printf("OK\n");
    return failures != 0;
}
