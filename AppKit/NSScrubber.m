#import <AppKit/NSScrubber.h>
#import <AppKit/NSScrubberItemView.h>
#import <AppKit/NSApplication.h>
#import <AppKit/NSBezierPath.h>
#import <AppKit/NSButton.h>
#import <AppKit/NSClipView.h>
#import <AppKit/NSColor.h>
#import <AppKit/NSEvent.h>
#import <AppKit/NSNib.h>
#import <AppKit/NSNibLoading.h>
#import <AppKit/NSGraphics.h>
#import <AppKit/NSWindow.h>
#include <math.h>
#import <objc/runtime.h>

// GUESS: how far a notch of a wheel moves the items
static const CGFloat ScrubberPointsPerWheelNotch = 30;

@interface NSScrubberLayout (NSScrubberPrivate)
- (void) _setScrubber: (NSScrubber *) scrubber;
@end

typedef enum { ScrubberInsert, ScrubberRemove, ScrubberReload, ScrubberMove } ScrubberUpdate;

@interface NSScrubberUpdate : NSObject {
    @public
    ScrubberUpdate kind;
    NSIndexSet *indexes;
    NSInteger from, to;
}
@end

@implementation NSScrubberUpdate
- (void) dealloc {
    [indexes release];
    [super dealloc];
}
@end

@interface NSScrubberState : NSObject {
    @public
    id<NSScrubberDataSource> source;
    id<NSScrubberDelegate> delegate;
    NSScrubberLayout *layout;
    NSClipView *clip;
    NSView *document;
    NSView *background;
    NSColor *color;
    NSScrubberSelectionStyle *backgroundStyle;
    NSScrubberSelectionStyle *overlayStyle;
    NSScrubberArrangedView *backgroundSelection;
    NSScrubberArrangedView *overlaySelection;
    NSButton *leftArrow;
    NSButton *rightArrow;
    NSMutableDictionary *registrations;
    NSMutableDictionary *reuse;
    NSMutableDictionary *displayed;
    NSInteger count;
    NSInteger selected;
    NSInteger highlighted;
    NSScrubberMode mode;
    NSScrubberAlignment alignment;
    BOOL continuous;
    BOOL floats;
    BOOL arrows;
    BOOL indicators;
    BOOL layingOut;
    BOOL prepare;
    BOOL needsReload;
    NSUInteger batchDepth;
    NSMutableArray *batch; // NSScrubberUpdate objects, until the end of the batch
    NSUInteger layoutGeneration;
    NSRange visibleRange;
}
@end

@implementation NSScrubberState

- (void) dealloc {
    objc_storeWeak((id *) &source, nil);
    objc_storeWeak((id *) &delegate, nil);
    [layout release];
    [clip release];
    [document release];
    [background release];
    [batch release];
    [color release];
    [backgroundStyle release];
    [overlayStyle release];
    [backgroundSelection release];
    [overlaySelection release];
    [leftArrow release];
    [rightArrow release];
    [registrations release];
    [reuse release];
    [displayed release];
    [super dealloc];
}

@end

@interface NSScrubber ()
- (void) _layoutChanged;
- (NSRect) _visibleItemRect;
- (void) _updateVisibleItems;
@end

@implementation NSScrubber

- (void) _initializeScrubber {
    _scrubberState = [NSScrubberState new];
    NSScrubberState *state = _scrubberState;
    state->selected = -1;
    state->highlighted = -1;
    state->prepare = YES;
    state->registrations = [NSMutableDictionary new];
    state->reuse = [NSMutableDictionary new];
    state->displayed = [NSMutableDictionary new];
    state->layout = [NSScrubberFlowLayout new];
    [state->layout _setScrubber: self];
    state->clip = [[NSClipView alloc] initWithFrame: [self bounds]];
    [state->clip setDrawsBackground: NO];
    state->document = [[NSView alloc] initWithFrame: [self bounds]];
    [state->clip setDocumentView: state->document];
    [self addSubview: state->clip];
    [self setNeedsLayout: YES];
}

- (instancetype) initWithFrame: (NSRect) frame {
    if ((self = [super initWithFrame: frame]))
        [self _initializeScrubber];
    return self;
}

- (instancetype) initWithCoder: (NSCoder *) coder {
    if ((self = [super initWithCoder: coder])) {
        NSArray *parts = [coder allowsKeyedCoding] ? [coder decodeObjectForKey: @"NSScrubberParts"] : nil;
        for (NSView *part in parts)
            [part removeFromSuperview];
        [self _initializeScrubber];
        if ([coder allowsKeyedCoding]) {
            NSScrubberLayout *layout = [coder decodeObjectForKey: @"NSScrubberLayout"];
            if (layout != nil)
                [self setScrubberLayout: layout];
            // These keys were observed by archiving a scrubber on macOS 10.14.4 and 26.7.3; the spelling is theirs.
            [self setBackgroundColor: [coder decodeObjectForKey: @"NSScrubberBackgroundColor"]];
            [self setBackgroundView: [coder decodeObjectForKey: @"NSScrubberBackgroundView"]];
            [self setSelectionBackgroundStyle: [coder decodeObjectForKey: @"NSScrubberSelectionBackgrounStyle"]];
            [self setSelectionOverlayStyle: [coder decodeObjectForKey: @"NSScrubberSelectionOverlayStyle"]];
            // GUESS: the names of the keys for the other settings.
            [self setMode: [coder decodeIntegerForKey: @"NSScrubberMode"]];
            [self setItemAlignment: [coder decodeIntegerForKey: @"NSScrubberItemAlignment"]];
            [self setContinuous: [coder decodeBoolForKey: @"NSScrubberContinuous"]];
            [self setFloatsSelectionViews: [coder decodeBoolForKey: @"NSScrubberFloatsSelectionViews"]];
            [self setShowsArrowButtons: [coder decodeBoolForKey: @"NSScrubberShowsArrowButtons"]];
            [self setShowsAdditionalContentIndicators: [coder decodeBoolForKey: @"NSScrubberShowsAdditionalContentIndicators"]];
        }
    }
    return self;
}

- (void) awakeFromNib {
    [super awakeFromNib];
    if ([self dataSource] != nil)
        [self reloadData];
}

- (void) encodeWithCoder: (NSCoder *) coder {
    [super encodeWithCoder: coder];
    if (![coder allowsKeyedCoding])
        return;
    NSScrubberState *state = _scrubberState;
    // The parts a scrubber makes for itself are among the archived subviews.
    NSMutableArray *parts = [NSMutableArray arrayWithObject: state->clip];
    if (state->leftArrow != nil)
        [parts addObjectsFromArray: [NSArray arrayWithObjects: state->leftArrow, state->rightArrow, nil]];
    [coder encodeObject: parts forKey: @"NSScrubberParts"];
    [coder encodeObject: state->layout forKey: @"NSScrubberLayout"];
    [coder encodeObject: state->color forKey: @"NSScrubberBackgroundColor"];
    [coder encodeObject: state->background forKey: @"NSScrubberBackgroundView"];
    [coder encodeObject: state->backgroundStyle forKey: @"NSScrubberSelectionBackgrounStyle"];
    [coder encodeObject: state->overlayStyle forKey: @"NSScrubberSelectionOverlayStyle"];
    if (state->mode != NSScrubberModeFixed)
        [coder encodeInteger: state->mode forKey: @"NSScrubberMode"];
    if (state->alignment != NSScrubberAlignmentNone)
        [coder encodeInteger: state->alignment forKey: @"NSScrubberItemAlignment"];
    if (state->continuous)
        [coder encodeBool: YES forKey: @"NSScrubberContinuous"];
    if (state->floats)
        [coder encodeBool: YES forKey: @"NSScrubberFloatsSelectionViews"];
    if (state->arrows)
        [coder encodeBool: YES forKey: @"NSScrubberShowsArrowButtons"];
    if (state->indicators)
        [coder encodeBool: YES forKey: @"NSScrubberShowsAdditionalContentIndicators"];
}

- (void) dealloc {
    if ([_scrubberState->layout scrubber] == self)
        [_scrubberState->layout _setScrubber: nil];
    [_scrubberState release];
    [super dealloc];
}

- (id<NSScrubberDataSource>) dataSource {
    return objc_loadWeak((id *) &_scrubberState->source);
}

- (id<NSScrubberDelegate>) delegate {
    return objc_loadWeak((id *) &_scrubberState->delegate);
}

- (NSView *) backgroundView {
    return _scrubberState->background;
}

- (NSScrubberLayout *) scrubberLayout {
    return _scrubberState->layout;
}

- (NSScrubberSelectionStyle *) selectionBackgroundStyle {
    return _scrubberState->backgroundStyle;
}

- (NSScrubberSelectionStyle *) selectionOverlayStyle {
    return _scrubberState->overlayStyle;
}

- (BOOL) floatsSelectionViews {
    return _scrubberState->floats;
}

- (BOOL) isContinuous {
    return _scrubberState->continuous;
}

- (BOOL) showsArrowButtons {
    return _scrubberState->arrows;
}

- (BOOL) showsAdditionalContentIndicators {
    return _scrubberState->indicators;
}

- (NSScrubberMode) mode {
    return _scrubberState->mode;
}

- (NSScrubberAlignment) itemAlignment {
    return _scrubberState->alignment;
}

- (NSInteger) selectedIndex {
    return _scrubberState->selected;
}

- (NSInteger) highlightedIndex {
    return _scrubberState->highlighted;
}

- (NSInteger) numberOfItems {
    return _scrubberState->count;
}

- (void) setDelegate: (id<NSScrubberDelegate>) delegate {
    objc_storeWeak((id *) &_scrubberState->delegate, delegate);
    [self _layoutChanged];
}

- (void) setDataSource: (id<NSScrubberDataSource>) source {
    objc_storeWeak((id *) &_scrubberState->source, source);
    // The new data source is asked when the scrubber is laid out.
    _scrubberState->needsReload = YES;
    [self _layoutChanged];
}

- (NSColor *) backgroundColor {
    return _scrubberState->color;
}

- (void) setBackgroundColor: (NSColor *) color {
    color = [color copy];
    [_scrubberState->color release];
    _scrubberState->color = color;
    [self setNeedsDisplay: YES];
}

- (void) setBackgroundView: (NSView *) view {
    NSScrubberState *state = _scrubberState;
    if (view == state->background)
        return;
    [view retain];
    [state->background removeFromSuperview];
    [state->background release];
    state->background = view;
    if (view != nil) {
        [view setFrame: [self bounds]];
        [view setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
        [self addSubview: view positioned: NSWindowBelow relativeTo: state->clip];
    }
}

- (void) setScrubberLayout: (NSScrubberLayout *) layout {
    NSScrubberState *state = _scrubberState;
    if (layout == nil || layout == state->layout)
        return;
    // Observed on macOS 10.14.4 and 26.7.3: a layout that another scrubber uses lays out the one that took it last.
    [layout retain];
    if ([state->layout scrubber] == self)
        [state->layout _setScrubber: nil];
    [state->layout release];
    state->layout = layout;
    [layout _setScrubber: self];
    [self _layoutChanged];
}

- (void) setSelectionBackgroundStyle: (NSScrubberSelectionStyle *) style {
    NSScrubberState *state = _scrubberState;
    [style retain];
    [state->backgroundStyle release];
    state->backgroundStyle = style;
    [state->backgroundSelection removeFromSuperview];
    [state->backgroundSelection release];
    state->backgroundSelection = [[style makeSelectionView] retain];
    [self setNeedsLayout: YES];
}

- (void) setSelectionOverlayStyle: (NSScrubberSelectionStyle *) style {
    NSScrubberState *state = _scrubberState;
    [style retain];
    [state->overlayStyle release];
    state->overlayStyle = style;
    [state->overlaySelection removeFromSuperview];
    [state->overlaySelection release];
    state->overlaySelection = [[style makeSelectionView] retain];
    [self setNeedsLayout: YES];
}

- (void) setContinuous: (BOOL) continuous {
    _scrubberState->continuous = continuous;
}

- (void) setMode: (NSScrubberMode) mode {
    _scrubberState->mode = mode;
}

- (void) setItemAlignment: (NSScrubberAlignment) alignment {
    _scrubberState->alignment = alignment;
}

- (void) setFloatsSelectionViews: (BOOL) floats {
    _scrubberState->floats = floats;
    [self setNeedsLayout: YES];
}

- (void) setShowsArrowButtons: (BOOL) arrows {
    _scrubberState->arrows = arrows;
    [self _layoutChanged];
}

- (void) setShowsAdditionalContentIndicators: (BOOL) indicators {
    _scrubberState->indicators = indicators;
    [self setNeedsDisplay: YES];
}

// QUIRK: an index without an item is kept as it is; the program can select before there is data. Not documented.
// Evidence: black-box observation on macOS 10.14.4 and 26.7.3 (tier 2). Test: tests/appkit-scrubber-control.m
- (void) setSelectedIndex: (NSInteger) index {
    NSScrubberState *state = _scrubberState;
    if (state->selected == index)
        return;
    state->selected = index;
    if ([state->layout shouldInvalidateLayoutForSelectionChange])
        [self _layoutChanged];
    else
        [self setNeedsLayout: YES];
}

- (void) _setRegistration: (id) registration forIdentifier: (NSString *) identifier {
    if (registration != nil)
        [_scrubberState->registrations setObject: registration forKey: identifier];
    else
        [_scrubberState->registrations removeObjectForKey: identifier];
    [_scrubberState->reuse removeObjectForKey: identifier];
}

- (void) registerClass: (Class) itemClass forItemIdentifier: (NSString *) identifier {
    if (itemClass != Nil && ![itemClass isSubclassOfClass: [NSScrubberItemView class]])
        [NSException raise: NSInvalidArgumentException format: @"Expected an NSScrubberItemView subclass"];
    [self _setRegistration: itemClass forIdentifier: identifier];
}

- (void) registerNib: (NSNib *) nib forItemIdentifier: (NSString *) identifier {
    [self _setRegistration: nib forIdentifier: identifier];
}

- (NSScrubberItemView *) makeItemWithIdentifier: (NSString *) identifier owner: (id) owner {
    NSScrubberState *state = _scrubberState;
    id registration = [state->registrations objectForKey: identifier];
    NSMutableArray *queue = [state->reuse objectForKey: identifier];
    NSScrubberItemView *item = [[[queue lastObject] retain] autorelease];
    if (item != nil) {
        [queue removeLastObject];
        [item prepareForReuse];
    } else if ([registration isKindOfClass: [NSNib class]]) {
        NSArray *objects = nil;
        if ([registration instantiateWithOwner: owner topLevelObjects: &objects])
            for (id object in objects) {
                if ([object isKindOfClass: [NSScrubberItemView class]]) {
                    item = object;
                    break;
                }
            }
    } else if (registration != nil) {
        item = [[[registration alloc] initWithFrame: NSZeroRect] autorelease];
    }
    [item setIdentifier: identifier];
    return item;
}

- (void) _recycleItem: (NSScrubberItemView *) item {
    NSScrubberState *state = _scrubberState;
    NSString *identifier = [item identifier];
    if (identifier != nil && [state->registrations objectForKey: identifier] != nil) {
        NSMutableArray *queue = [state->reuse objectForKey: identifier];
        if (queue == nil) {
            queue = [NSMutableArray array];
            [state->reuse setObject: queue forKey: identifier];
        }
        [queue addObject: item];
    }
    [item removeFromSuperview];
}

- (NSScrubberItemView *) itemViewForItemAtIndex: (NSInteger) index {
    [self layoutSubtreeIfNeeded];
    return [_scrubberState->displayed objectForKey: [NSNumber numberWithInteger: index]];
}

- (void) _layoutChanged {
    _scrubberState->prepare = YES;
    _scrubberState->layoutGeneration++;
    [self setNeedsLayout: YES];
}

- (void) reloadData {
    NSScrubberState *state = _scrubberState;
    for (NSScrubberItemView *item in [state->displayed allValues])
        [self _recycleItem: item];
    [state->displayed removeAllObjects];
    state->needsReload = NO;
    state->count = MAX((NSInteger) 0, [[self dataSource] numberOfItemsForScrubber: self]);
    if (state->selected >= state->count)
        state->selected = -1;
    state->highlighted = -1;
    [self _layoutChanged];
}

static NSInteger updatedIndex(NSInteger index, ScrubberUpdate update, NSIndexSet *indexes,
                              NSInteger from, NSInteger to) {
    if (index < 0)
        return index;
    switch (update) {
        case ScrubberInsert:
            for (NSUInteger added = [indexes firstIndex]; added != NSNotFound && added <= (NSUInteger) index;
                 added = [indexes indexGreaterThanIndex: added])
                index++;
            return index;
        case ScrubberRemove:
            if ([indexes containsIndex: index])
                return -1;
            return index - [indexes countOfIndexesInRange: NSMakeRange(0, index)];
        case ScrubberMove:
            if (index == from)
                return to;
            if (from < index && index <= to)
                return index - 1;
            if (to <= index && index < from)
                return index + 1;
            return index;
        case ScrubberReload:
            return [indexes containsIndex: index] ? -1 : index;
    }
    return index;
}

- (void) _update: (ScrubberUpdate) update indexes: (NSIndexSet *) indexes
            from: (NSInteger) from to: (NSInteger) to {
    NSScrubberState *state = _scrubberState;
    if (state->batchDepth != 0) {
        NSScrubberUpdate *later = [[NSScrubberUpdate alloc] init];
        later->kind = update;
        later->indexes = [indexes copy];
        later->from = from;
        later->to = to;
        if (state->batch == nil)
            state->batch = [NSMutableArray new];
        [state->batch addObject: later];
        [later release];
        return;
    }
    NSInteger count = state->count;
    if (update == ScrubberMove) {
        if (from < 0 || from >= count || to < 0 || to >= count || from == to)
            return;
    } else {
        NSUInteger changed = [indexes count];
        if (changed == 0)
            return;
        if (update == ScrubberInsert)
            count += changed;
        if ([indexes lastIndex] >= (NSUInteger) count)
            [NSException raise: NSRangeException format: @"Scrubber update outside the item range"];
        if (update == ScrubberRemove)
            count -= changed;
    }

    NSMutableDictionary *remapped = [NSMutableDictionary new];
    for (NSNumber *key in state->displayed) {
        NSScrubberItemView *item = [state->displayed objectForKey: key];
        NSInteger result = updatedIndex([key integerValue], update, indexes, from, to);
        if (result < 0)
            [self _recycleItem: item];
        else
            [remapped setObject: item forKey: [NSNumber numberWithInteger: result]];
    }
    [state->displayed release];
    state->displayed = remapped;
    state->count = count;
    if (update != ScrubberReload) {
        state->selected = updatedIndex(state->selected, update, indexes, from, to);
        state->highlighted = updatedIndex(state->highlighted, update, indexes, from, to);
    }
    [self _layoutChanged];
}

- (void) insertItemsAtIndexes: (NSIndexSet *) indexes {
    [self _update: ScrubberInsert indexes: indexes from: 0 to: 0];
}

- (void) removeItemsAtIndexes: (NSIndexSet *) indexes {
    [self _update: ScrubberRemove indexes: indexes from: 0 to: 0];
}

- (void) reloadItemsAtIndexes: (NSIndexSet *) indexes {
    [self _update: ScrubberReload indexes: indexes from: 0 to: 0];
}

- (void) moveItemAtIndex: (NSInteger) from toIndex: (NSInteger) to {
    [self _update: ScrubberMove indexes: nil from: from to: to];
}

#if __BLOCKS__
- (void) performSequentialBatchUpdates: (void (^)(void)) updates {
    // The updates happen one after the other when the outermost block is over: in it the scrubber has the old items
    // (observed on macOS 10.14.4 and 26.7.3).
    NSScrubberState *state = _scrubberState;
    BOOL finished = NO;
    state->batchDepth++;
    @try {
        if (updates != nil)
            updates();
        finished = YES;
    } @finally {
        if (--state->batchDepth == 0) {
            NSArray *batch = [state->batch autorelease];
            state->batch = nil;
            if (finished) {
                for (NSScrubberUpdate *update in batch)
                    [self _update: update->kind indexes: update->indexes from: update->from to: update->to];
            }
            [self setNeedsLayout: YES];
        }
    }
}
#endif

- (BOOL) _mirrorsItems {
    return [self userInterfaceLayoutDirection] == NSUserInterfaceLayoutDirectionRightToLeft &&
        [_scrubberState->layout automaticallyMirrorsInRightToLeftLayout];
}

- (NSRect) _mirroredRect: (NSRect) rect {
    if ([self _mirrorsItems])
        rect.origin.x = NSWidth([_scrubberState->document bounds]) - NSMaxX(rect);
    return rect;
}

- (NSRect) _visibleItemRect {
    return [self _mirroredRect: [_scrubberState->clip documentVisibleRect]];
}

- (void) _updateVisibleItems {
    NSScrubberState *state = _scrubberState;
    NSUInteger generation = state->layoutGeneration;
    NSSet *attributes = [state->layout layoutAttributesForItemsInRect: [self _visibleItemRect]];
    if (generation != state->layoutGeneration)
        return;
    NSMutableDictionary *visible = [NSMutableDictionary dictionaryWithCapacity: [attributes count]];
    NSUInteger first = NSNotFound;
    NSUInteger end = 0;
    for (NSScrubberLayoutAttributes *entry in attributes) {
        NSInteger index = [entry itemIndex];
        if (index >= 0 && index < state->count) {
            [visible setObject: entry forKey: [NSNumber numberWithInteger: index]];
            first = MIN(first, (NSUInteger) index);
            end = MAX(end, (NSUInteger) index + 1);
        }
    }
    for (NSNumber *key in [state->displayed allKeys]) {
        if ([visible objectForKey: key] == nil) {
            [self _recycleItem: [state->displayed objectForKey: key]];
            [state->displayed removeObjectForKey: key];
        }
    }
    BOOL added = NO;
    for (NSNumber *key in [[visible allKeys] sortedArrayUsingSelector: @selector(compare:)]) {
        NSScrubberLayoutAttributes *entry = [visible objectForKey: key];
        NSInteger index = [key integerValue];
        NSScrubberItemView *item = [state->displayed objectForKey: key];
        if (item == nil) {
            item = [[self dataSource] scrubber: self viewForItemAtIndex: index];
            if (generation != state->layoutGeneration)
                return;
            if (item == nil)
                continue;
            [state->displayed setObject: item forKey: key];
            [state->document addSubview: item];
            added = YES;
        }
        if ([self _mirrorsItems]) {
            entry = [[entry copy] autorelease];
            [entry setFrame: [self _mirroredRect: [entry frame]]];
        }
        [item applyLayoutAttributes: entry];
        [item setSelected: index == state->selected];
        [item setHighlighted: index == state->highlighted];
        if (generation != state->layoutGeneration)
            return;
    }
    NSRange range = first == NSNotFound ? NSMakeRange(0, 0) : NSMakeRange(first, end - first);
    if (!NSEqualRanges(range, state->visibleRange)) {
        state->visibleRange = range;
        if ([[self delegate] respondsToSelector: @selector(scrubber:didChangeVisibleRange:)])
            [[self delegate] scrubber: self didChangeVisibleRange: range];
    }
    NSScrubberLayoutAttributes *selection = [state->layout layoutAttributesForItemAtIndex: state->selected];
    if (selection != nil) {
        NSRect frame = [self _mirroredRect: [selection frame]];
        NSRect viewport = [state->clip documentVisibleRect];
        if (state->floats && NSWidth(frame) <= NSWidth(viewport))
            frame.origin.x = MAX(NSMinX(viewport), MIN(NSMaxX(viewport) - NSWidth(frame), NSMinX(frame)));
        if (state->backgroundSelection != nil) {
            if (added || [state->backgroundSelection superview] != state->document)
                [state->document addSubview: state->backgroundSelection positioned: NSWindowBelow relativeTo: nil];
            [state->backgroundSelection setFrame: frame];
        }
        if (state->overlaySelection != nil) {
            if (added || [state->overlaySelection superview] != state->document)
                [state->document addSubview: state->overlaySelection positioned: NSWindowAbove relativeTo: nil];
            [state->overlaySelection setFrame: frame];
        }
    } else {
        [state->backgroundSelection removeFromSuperview];
        [state->overlaySelection removeFromSuperview];
    }
    CGFloat position = NSMinX([state->clip bounds]);
    [state->leftArrow setEnabled: position > 0];
    [state->rightArrow setEnabled: position + NSWidth([state->clip bounds]) < NSWidth([state->document bounds])];
    if (state->indicators)
        [self setNeedsDisplay: YES];
}

- (NSButton *) _arrowWithTitle: (NSString *) title {
    NSButton *button = [[NSButton alloc] initWithFrame: NSZeroRect];
    [button setTitle: title];
    [button setTarget: self];
    [button setAction: @selector(_scrollWithArrow:)];
    [self addSubview: button positioned: NSWindowAbove relativeTo: nil];
    return button;
}

- (void) layout {
    [super layout];
    NSScrubberState *state = _scrubberState;
    if (state == nil || state->layingOut || state->batchDepth != 0)
        return;
    state->layingOut = YES;
    @try {
        if (state->needsReload)
            [self reloadData];
        NSRect bounds = [self bounds];
        CGFloat arrowWidth = state->arrows ? MIN(22.0, NSWidth(bounds) / 2) : 0;
        if (state->arrows && state->leftArrow == nil) {
            state->leftArrow = [self _arrowWithTitle: @"<"];
            state->rightArrow = [self _arrowWithTitle: @">"];
        }
        [state->leftArrow setHidden: !state->arrows];
        [state->rightArrow setHidden: !state->arrows];
        [state->leftArrow setFrame: NSMakeRect(NSMinX(bounds), NSMinY(bounds), arrowWidth, NSHeight(bounds))];
        [state->rightArrow setFrame: NSMakeRect(NSMaxX(bounds) - arrowWidth, NSMinY(bounds), arrowWidth, NSHeight(bounds))];
        NSRect oldVisible = [self _visibleItemRect];
        [state->clip setFrame: NSInsetRect(bounds, arrowWidth, 0)];
        if (state->prepare || !NSEqualSizes(oldVisible.size, [self _visibleItemRect].size) ||
            [state->layout shouldInvalidateLayoutForChangeFromVisibleRect: oldVisible toVisibleRect: [self _visibleItemRect]]) {
            state->prepare = NO;
            [state->layout prepareLayout];
        }
        NSSize content = [state->layout scrubberContentSize];
        content.width = MAX(content.width, NSWidth([state->clip bounds]));
        content.height = MAX(content.height, NSHeight([state->clip bounds]));
        [state->document setFrameSize: content];
        [state->clip scrollToPoint: [state->clip constrainScrollPoint: [state->clip bounds].origin]];
        [self _updateVisibleItems];
    } @finally {
        state->layingOut = NO;
    }
}

- (void) _scrollToX: (CGFloat) x {
    NSScrubberState *state = _scrubberState;
    NSRect old = [self _visibleItemRect];
    [state->clip scrollToPoint: [state->clip constrainScrollPoint: NSMakePoint(x, 0)]];
    NSRect current = [self _visibleItemRect];
    if (!NSEqualRects(old, current)) {
        if ([state->layout shouldInvalidateLayoutForChangeFromVisibleRect: old toVisibleRect: current])
            [self _layoutChanged];
        else
            [self setNeedsLayout: YES];
        [self layoutSubtreeIfNeeded];
    }
}

- (void) scrollItemAtIndex: (NSInteger) index toAlignment: (NSScrubberAlignment) alignment {
    [self layoutSubtreeIfNeeded];
    if (index < 0 || index >= _scrubberState->count)
        return;
    NSScrubberState *state = _scrubberState;
    NSScrubberLayoutAttributes *attributes = [state->layout layoutAttributesForItemAtIndex: index];
    if (attributes == nil)
        return;
    NSRect item = [self _mirroredRect: [attributes frame]];
    NSRect viewport = [state->clip documentVisibleRect];
    CGFloat leading = NSMinX(item);
    CGFloat trailing = NSMaxX(item) - NSWidth(viewport);
    switch (alignment) {
        case NSScrubberAlignmentLeading:
            [self _scrollToX: [self _mirrorsItems] ? trailing : leading];
            break;
        case NSScrubberAlignmentTrailing:
            [self _scrollToX: [self _mirrorsItems] ? leading : trailing];
            break;
        case NSScrubberAlignmentCenter:
            [self _scrollToX: (leading + trailing) / 2];
            break;
        case NSScrubberAlignmentNone:
            if (NSMinX(item) < NSMinX(viewport))
                [self _scrollToX: leading];
            else if (NSMaxX(item) > NSMaxX(viewport))
                [self _scrollToX: trailing];
            break;
    }
}

- (void) _scrollWithArrow: (NSButton *) sender {
    NSScrubberState *state = _scrubberState;
    NSRect bounds = [state->clip bounds];
    [self _scrollToX: NSMinX(bounds) + (sender == state->leftArrow ? -1 : 1) * NSWidth(bounds)];
}

- (void) scrollWheel: (NSEvent *) event {
    [self layoutSubtreeIfNeeded];
    CGFloat delta = [event scrollingDeltaX];
    if (delta == 0)
        delta = [event scrollingDeltaY];
    if (![event hasPreciseScrollingDeltas])
        delta *= ScrubberPointsPerWheelNotch;
    [self _scrollToX: NSMinX([_scrubberState->clip bounds]) - delta];
}

- (NSView *) hitTest: (NSPoint) point {
    NSView *hit = [super hitTest: point];
    if (hit == nil || hit == _scrubberState->leftArrow || hit == _scrubberState->rightArrow)
        return hit;
    return self;
}

- (void) _trackAtWindowPoint: (NSPoint) point {
    NSScrubberState *state = _scrubberState;
    NSPoint location = [state->document convertPoint: point fromView: nil];
    NSInteger index = -1;
    if (NSPointInRect(location, [state->clip documentVisibleRect])) {
        for (NSNumber *key in state->displayed) {
            if (NSPointInRect(location, [[state->displayed objectForKey: key] frame])) {
                index = [key integerValue];
                break;
            }
        }
    }
    if (index != state->highlighted) {
        state->highlighted = index;
        if ([state->layout shouldInvalidateLayoutForHighlightChange])
            [self _layoutChanged];
        else
            [self setNeedsLayout: YES];
        if ([[self delegate] respondsToSelector: @selector(scrubber:didHighlightItemAtIndex:)])
            [[self delegate] scrubber: self didHighlightItemAtIndex: index];
    }
}

- (void) _selectHighlightedItem {
    NSScrubberState *state = _scrubberState;
    if (state->highlighted < 0 || state->highlighted == state->selected)
        return;
    [self setSelectedIndex: state->highlighted];
    if ([[self delegate] respondsToSelector: @selector(scrubber:didSelectItemAtIndex:)])
        [[self delegate] scrubber: self didSelectItemAtIndex: state->selected];
}

- (void) mouseDown: (NSEvent *) event {
    [[self retain] autorelease]; // the delegate may take the scrubber away
    [self layoutSubtreeIfNeeded];
    NSScrubberState *state = _scrubberState;
    if ([[self delegate] respondsToSelector: @selector(didBeginInteractingWithScrubber:)])
        [[self delegate] didBeginInteractingWithScrubber: self];
    CGFloat lastX = [event locationInWindow].x;
    while (event != nil) {
        NSPoint location = [event locationInWindow];
        if (state->mode == NSScrubberModeFree && [event type] == NSLeftMouseDragged)
            [self _scrollToX: NSMinX([state->clip bounds]) + lastX - location.x];
        lastX = location.x;
        [self _trackAtWindowPoint: location];
        if (state->continuous || [event type] == NSLeftMouseUp)
            [self _selectHighlightedItem];
        if ([event type] == NSLeftMouseUp)
            break;
        event = [[self window] nextEventMatchingMask: NSLeftMouseDraggedMask | NSLeftMouseUpMask];
    }
    BOOL finished = event != nil && state->highlighted >= 0;
    state->highlighted = -1;
    if ([state->layout shouldInvalidateLayoutForHighlightChange])
        [self _layoutChanged];
    else
        [self setNeedsLayout: YES];
    if (finished) {
        if (state->alignment != NSScrubberAlignmentNone)
            [self scrollItemAtIndex: state->selected toAlignment: state->alignment];
        if ([[self delegate] respondsToSelector: @selector(didFinishInteractingWithScrubber:)])
            [[self delegate] didFinishInteractingWithScrubber: self];
    } else if ([[self delegate] respondsToSelector: @selector(didCancelInteractingWithScrubber:)]) {
        [[self delegate] didCancelInteractingWithScrubber: self];
    }
}

- (void) drawRect: (NSRect) rect {
    [super drawRect: rect];
    NSScrubberState *state = _scrubberState;
    if (state->color != nil && state->background == nil) {
        [state->color setFill];
        NSRectFillUsingOperation(rect, NSCompositeSourceOver);
    }
    if (!state->indicators)
        return;
    NSRect viewport = [state->clip bounds];
    NSRect frame = [state->clip frame];
    [[NSColor controlShadowColor] setFill];
    if (NSMinX(viewport) > 0)
        NSRectFill(NSMakeRect(NSMinX(frame), NSMinY(frame), 2, NSHeight(frame)));
    if (NSMaxX(viewport) < NSWidth([state->document bounds]))
        NSRectFill(NSMakeRect(NSMaxX(frame) - 2, NSMinY(frame), 2, NSHeight(frame)));
}

@end

@implementation NSScrubberLayout

- (NSScrubber *) scrubber {
    return _scrubber;
}

- (void) _setScrubber: (NSScrubber *) scrubber {
    _scrubber = scrubber;
}

- (NSRect) visibleRect {
    return _scrubber == nil ? NSZeroRect : [_scrubber _visibleItemRect];
}

- (NSSize) scrubberContentSize {
    return NSZeroSize;
}

- (BOOL) automaticallyMirrorsInRightToLeftLayout {
    return YES;
}

+ (Class) layoutAttributesClass {
    return [NSScrubberLayoutAttributes class];
}

- (instancetype) initWithCoder: (NSCoder *) coder {
    return [self init];
}

- (void) encodeWithCoder: (NSCoder *) coder {
}

- (void) prepareLayout {
}

- (void) invalidateLayout {
    [_scrubber _layoutChanged];
}

- (BOOL) shouldInvalidateLayoutForChangeFromVisibleRect: (NSRect) fromRect toVisibleRect: (NSRect) toRect {
    return NO;
}

- (BOOL) shouldInvalidateLayoutForHighlightChange {
    return NO;
}

- (BOOL) shouldInvalidateLayoutForSelectionChange {
    return NO;
}

- (NSScrubberLayoutAttributes *) layoutAttributesForItemAtIndex: (NSInteger) index {
    return nil;
}

- (NSSet *) layoutAttributesForItemsInRect: (NSRect) rect {
    NSMutableSet *result = [NSMutableSet set];
    NSInteger count = [_scrubber numberOfItems];
    for (NSInteger index = 0; index < count; index++) {
        NSScrubberLayoutAttributes *attributes = [self layoutAttributesForItemAtIndex: index];
        if (attributes != nil && NSIntersectsRect([attributes frame], rect))
            [result addObject: attributes];
    }
    return result;
}

@end

@interface NSScrubberFlowLayoutState : NSObject {
    @public
    NSSize itemSize;
    CGFloat spacing;
    NSData *frames;
    NSSize contentSize;
}
@end

@implementation NSScrubberFlowLayoutState
- (void) dealloc {
    [frames release];
    [super dealloc];
}
@end

@implementation NSScrubberFlowLayout

- (instancetype) init {
    if ((self = [super init])) {
        _flowState = [NSScrubberFlowLayoutState new];
        // Observed on macOS 10.14.4 and 26.7.3
        _flowState->itemSize = NSMakeSize(50, 30);
    }
    return self;
}

- (instancetype) initWithCoder: (NSCoder *) coder {
    if ((self = [super initWithCoder: coder]) && [coder allowsKeyedCoding]) {
        if ([coder containsValueForKey: @"NSScrubberFlowLayoutItemSize"])
            _flowState->itemSize = [coder decodeSizeForKey: @"NSScrubberFlowLayoutItemSize"];
        _flowState->spacing = [coder decodeDoubleForKey: @"NSScrubberFlowLayoutItemSpacing"];
    }
    return self;
}

- (void) encodeWithCoder: (NSCoder *) coder {
    [super encodeWithCoder: coder];
    if ([coder allowsKeyedCoding]) {
        [coder encodeSize: _flowState->itemSize forKey: @"NSScrubberFlowLayoutItemSize"];
        [coder encodeDouble: _flowState->spacing forKey: @"NSScrubberFlowLayoutItemSpacing"];
    }
}

- (void) dealloc {
    [_flowState release];
    [super dealloc];
}

- (NSSize) itemSize {
    return _flowState->itemSize;
}

- (CGFloat) itemSpacing {
    return _flowState->spacing;
}

- (NSSize) scrubberContentSize {
    return _flowState->contentSize;
}

- (void) setItemSize: (NSSize) size {
    _flowState->itemSize = size;
    [self invalidateLayout];
}

- (void) setItemSpacing: (CGFloat) spacing {
    _flowState->spacing = spacing;
    [self invalidateLayout];
}

- (void) invalidateLayoutForItemsAtIndexes: (NSIndexSet *) indexes {
    // A changed width shifts every following item.
    if ([indexes count] != 0)
        [self invalidateLayout];
}

- (void) prepareLayout {
    NSScrubber *scrubber = [self scrubber];
    NSInteger count = [scrubber numberOfItems];
    if ((NSUInteger) count > NSUIntegerMax / sizeof(NSRect))
        [NSException raise: NSRangeException format: @"Too many scrubber items"];
    NSMutableData *data = [NSMutableData dataWithLength: count * sizeof(NSRect)];
    NSRect *frames = [data mutableBytes];
    id<NSScrubberFlowLayoutDelegate> delegate = (id) [scrubber delegate];
    BOOL sizesItems = [delegate respondsToSelector: @selector(scrubber:layout:sizeForItemAtIndex:)];
    CGFloat x = 0;
    CGFloat height = 0;
    CGFloat visibleHeight = NSHeight([self visibleRect]);
    CGFloat spacing = MAX(0, _flowState->spacing);
    for (NSInteger index = 0; index < count; index++) {
        NSSize size = sizesItems ? [delegate scrubber: scrubber layout: self sizeForItemAtIndex: index] : _flowState->itemSize;
        size.width = MAX(0, size.width);
        size.height = MAX(0, size.height);
        frames[index] = NSMakeRect(x, MAX(0, (visibleHeight - size.height) / 2), size.width, size.height);
        x += size.width;
        if (index + 1 < count)
            x += spacing;
        height = MAX(height, size.height);
    }
    [_flowState->frames release];
    _flowState->frames = [data retain];
    _flowState->contentSize = NSMakeSize(x, height);
}

- (NSScrubberLayoutAttributes *) layoutAttributesForItemAtIndex: (NSInteger) index {
    if (index < 0 || (NSUInteger) index >= [_flowState->frames length] / sizeof(NSRect))
        return nil;
    const NSRect *frames = [_flowState->frames bytes];
    NSScrubberLayoutAttributes *attributes = [[[self class] layoutAttributesClass] layoutAttributesForItemAtIndex: index];
    [attributes setFrame: frames[index]];
    return attributes;
}

- (NSSet *) layoutAttributesForItemsInRect: (NSRect) rect {
    const NSRect *frames = [_flowState->frames bytes];
    NSUInteger count = [_flowState->frames length] / sizeof(NSRect);
    NSUInteger first = 0;
    NSUInteger end = count;
    while (first < end) {
        NSUInteger middle = first + (end - first) / 2;
        if (NSMaxX(frames[middle]) <= NSMinX(rect))
            first = middle + 1;
        else
            end = middle;
    }
    NSMutableSet *result = [NSMutableSet set];
    for (NSUInteger index = first; index < count && NSMinX(frames[index]) < NSMaxX(rect); index++) {
        if (NSIntersectsRect(frames[index], rect))
            [result addObject: [self layoutAttributesForItemAtIndex: index]];
    }
    return result;
}

@end

@implementation NSScrubberProportionalLayout

- (instancetype) init {
    return [self initWithNumberOfVisibleItems: 5]; // observed on macOS 10.14.4 and 26.7.3
}

- (instancetype) initWithNumberOfVisibleItems: (NSInteger) count {
    if ((self = [super init])) {
        if (count < 1) {
            [self release];
            [NSException raise: NSInternalInconsistencyException format: @"the number of visible items must be positive"];
        }
        _numberOfVisibleItems = count;
    }
    return self;
}

- (instancetype) initWithCoder: (NSCoder *) coder {
    if ((self = [super initWithCoder: coder]) && [coder allowsKeyedCoding] &&
        [coder decodeIntegerForKey: @"NSScrubberLayoutVisibleItems"] > 0)
        [self setNumberOfVisibleItems: [coder decodeIntegerForKey: @"NSScrubberLayoutVisibleItems"]];
    return self;
}

- (void) encodeWithCoder: (NSCoder *) coder {
    [super encodeWithCoder: coder];
    if ([coder allowsKeyedCoding])
        [coder encodeInteger: _numberOfVisibleItems forKey: @"NSScrubberLayoutVisibleItems"];
}

- (NSInteger) numberOfVisibleItems {
    return _numberOfVisibleItems;
}

- (void) setNumberOfVisibleItems: (NSInteger) count {
    if (count < 1)
        [NSException raise: NSInternalInconsistencyException format: @"the number of visible items must be positive"];
    _numberOfVisibleItems = count;
    [self invalidateLayout];
}

- (NSSize) scrubberContentSize {
    NSRect rect = [self visibleRect];
    return NSMakeSize(NSWidth(rect) / _numberOfVisibleItems * [[self scrubber] numberOfItems], NSHeight(rect));
}

- (NSScrubberLayoutAttributes *) layoutAttributesForItemAtIndex: (NSInteger) index {
    if (index < 0 || index >= [[self scrubber] numberOfItems])
        return nil;
    NSRect rect = [self visibleRect];
    CGFloat width = NSWidth(rect) / _numberOfVisibleItems;
    NSScrubberLayoutAttributes *attributes = [[[self class] layoutAttributesClass] layoutAttributesForItemAtIndex: index];
    [attributes setFrame: NSMakeRect(index * width, 0, width, NSHeight(rect))];
    return attributes;
}

- (NSSet *) layoutAttributesForItemsInRect: (NSRect) rect {
    CGFloat width = NSWidth([self visibleRect]) / _numberOfVisibleItems;
    NSInteger count = [[self scrubber] numberOfItems];
    NSMutableSet *result = [NSMutableSet set];
    if (width > 0 && !NSIsEmptyRect(rect)) {
        NSInteger first = (NSInteger) MIN(count, MAX(0, floor(NSMinX(rect) / width)));
        NSInteger end = (NSInteger) MIN(count, MAX(0, ceil(NSMaxX(rect) / width)));
        for (NSInteger index = first; index < end; index++) {
            NSScrubberLayoutAttributes *attributes = [self layoutAttributesForItemAtIndex: index];
            if (NSIntersectsRect([attributes frame], rect))
                [result addObject: attributes];
        }
    }
    return result;
}

@end

@interface NSScrubberSelectionView : NSScrubberArrangedView {
    @public
    BOOL _outline;
}
@end

@implementation NSScrubberSelectionView
- (void) drawRect: (NSRect) rect {
    NSRect bounds = NSInsetRect([self bounds], 1, 1);
    NSBezierPath *path = [NSBezierPath bezierPathWithRoundedRect: bounds xRadius: 4 yRadius: 4];
    if (_outline) {
        [[NSColor selectedControlColor] setStroke];
        [path stroke];
    } else {
        [[NSColor selectedControlColor] setFill];
        [path fill];
    }
}
@end

@interface NSScrubberOutlineStyle : NSScrubberSelectionStyle
@end

@implementation NSScrubberOutlineStyle
- (NSScrubberArrangedView *) makeSelectionView {
    NSScrubberSelectionView *view = [[[NSScrubberSelectionView alloc] initWithFrame: NSZeroRect] autorelease];
    view->_outline = YES;
    return view;
}
@end

@implementation NSScrubberSelectionStyle

+ (NSScrubberSelectionStyle *) outlineOverlayStyle {
    static NSScrubberSelectionStyle *style;
    if (style == nil)
        style = [NSScrubberOutlineStyle new];
    return style;
}

+ (NSScrubberSelectionStyle *) roundedBackgroundStyle {
    static NSScrubberSelectionStyle *style;
    if (style == nil)
        style = [NSScrubberSelectionStyle new];
    return style;
}

- (instancetype) initWithCoder: (NSCoder *) coder {
    return [self init];
}

- (void) encodeWithCoder: (NSCoder *) coder {
}

- (NSScrubberArrangedView *) makeSelectionView {
    return [[[NSScrubberSelectionView alloc] initWithFrame: NSZeroRect] autorelease];
}

@end
