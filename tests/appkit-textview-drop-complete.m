// CFLAGS: -framework AppKit
// Dropped text and completions ask the text view once before they change it, and leave it alone if it refuses or is not
// editable. The dropped text, or what a completion adds, is selected. Passes on macOS 26 too.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures, single, several, changes;
static BOOL answer;

@interface AskedView : NSTextView
@end

@implementation AskedView
- (BOOL) shouldChangeTextInRange: (NSRange) range replacementString: (NSString *) string
{
    single++;
    return [super shouldChangeTextInRange: range replacementString: string];
}

- (BOOL) shouldChangeTextInRanges: (NSArray *) ranges replacementStrings: (NSArray *) strings
{
    several++;
    return answer && [super shouldChangeTextInRanges: ranges replacementStrings: strings];
}

- (void) didChangeText
{
    changes++;
    [super didChangeText];
}

- (NSArray *) completionsForPartialWordRange: (NSRange) range indexOfSelectedItem: (NSInteger *) index
{
    *index = -1;
    return [NSArray arrayWithObjects: @"twelve", @"two", nil];
}
@end

// Only what a text view asks for.
@interface Drag : NSObject {
    NSPasteboard *draggingPasteboard;
    NSWindow *draggingDestinationWindow;
    NSPoint draggingLocation;
    BOOL animatesToDestination;
    NSInteger draggingFormation, numberOfValidItemsForDrop;
}
@property (retain) NSPasteboard *draggingPasteboard;
@property (assign) NSWindow *draggingDestinationWindow;
@property NSPoint draggingLocation;
@property BOOL animatesToDestination;
@property NSInteger draggingFormation, numberOfValidItemsForDrop;
@end

@implementation Drag
@synthesize draggingPasteboard, draggingDestinationWindow, draggingLocation, animatesToDestination, draggingFormation, numberOfValidItemsForDrop;
- (NSDragOperation) draggingSourceOperationMask { return NSDragOperationCopy | NSDragOperationGeneric; }
- (NSPoint) draggedImageLocation { return draggingLocation; }
- (id) draggingSource { return nil; }
- (NSInteger) draggingSequenceNumber { return 1; }
- (void) enumerateDraggingItemsWithOptions: (NSUInteger) options forView: (NSView *) view classes: (NSArray *) classes
                             searchOptions: (NSDictionary *) search usingBlock: (id) block { }
@end

static AskedView *createView(NSString *text, NSRange selection)
{
    NSWindow *window = [[[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 400, 300) styleMask: 0 backing: NSBackingStoreBuffered
                                                        defer: NO] autorelease];
    [window setReleasedWhenClosed: NO];
    AskedView *view = [[[AskedView alloc] initWithFrame: NSMakeRect(0, 0, 400, 300)] autorelease];
    [view setAllowsUndo: YES];
    [window setContentView: view];
    [window makeFirstResponder: view];
    [view setString: text];
    [view setSelectedRange: selection];
    single = several = changes = 0;
    return view;
}

static void expect(const char *what, AskedView *view, int asked, int changed, NSString *text, NSRange selection)
{
    if (single != asked || several != asked || changes != changed || ![[view string] isEqual: text] || !NSEqualRanges([view selectedRange], selection)) {
        printf("FAIL: %s: asked %d and %d times, %d changes, \"%s\", selection %s\n", what, single, several, changes, [[view string] UTF8String],
               [NSStringFromRange([view selectedRange]) UTF8String]);
        failures++;
    }
}

static int drop(AskedView *view, NSUInteger index, BOOL rightHalf, NSString *string)
{
    Drag *drag = [[[Drag alloc] init] autorelease];
    [drag setDraggingPasteboard: [NSPasteboard pasteboardWithUniqueName]];
    [[drag draggingPasteboard] declareTypes: [NSArray arrayWithObject: string ? NSStringPboardType : @"org.darlinghq.test"] owner: nil];
    if (string != nil)
        [[drag draggingPasteboard] setString: string forType: NSStringPboardType];
    NSRect line = [[view layoutManager] boundingRectForGlyphRange: NSMakeRange(index, 1) inTextContainer: [view textContainer]];
    NSPoint origin = [view textContainerOrigin];
    [drag setDraggingDestinationWindow: [view window]];
    [drag setDraggingLocation: [view convertPoint: NSMakePoint((rightHalf ? NSMaxX(line) - 0.5 : NSMinX(line) + 0.5) + origin.x, NSMidY(line) + origin.y) toView: nil]];
    if ([view draggingEntered: (id) drag] == NSDragOperationNone)
        return 0;
    return [view prepareForDragOperation: (id) drag] && [view performDragOperation: (id) drag];
}

static void complete(const char *what, BOOL final, NSInteger movement, NSRange selection)
{
    AskedView *view = createView(@"one tw", NSMakeRange(6, 0));
    [view insertCompletion: @"twelve" forPartialWordRange: NSMakeRange(4, 2) movement: movement isFinal: final];
    expect(what, view, 1, 1, @"one twelve", selection);
    [[view undoManager] undo];
    if (![[view string] isEqual: @"one tw"]) {
        printf("FAIL: %s: undone to \"%s\"\n", what, [[view string] UTF8String]);
        failures++;
    }
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        answer = YES;
        AskedView *view = createView(@"abcdef ghi", NSMakeRange(7, 3));
        drop(view, 3, NO, @"XY");
        expect("drop", view, 1, 1, @"abcXYdef ghi", NSMakeRange(3, 2));
        [[view undoManager] undo];
        if (![[view string] isEqual: @"abcdef ghi"]) {
            printf("FAIL: drop: undone to \"%s\"\n", [[view string] UTF8String]);
            failures++;
        }
        view = createView(@"abcdef ghi", NSMakeRange(0, 0));
        drop(view, 3, YES, @"XY");
        expect("drop on the right half", view, 1, 1, @"abcdXYef ghi", NSMakeRange(4, 2));
        view = createView(@"abcdef ghi", NSMakeRange(0, 0));
        drop(view, 9, YES, @"XY");
        expect("drop on the right half of the last character", view, 1, 1, @"abcdef ghiXY", NSMakeRange(10, 2));
        view = createView(@"abcdef ghi", NSMakeRange(0, 0));
        [view setEditable: NO];
        if (drop(view, 3, NO, @"XY") != 0) {
            printf("FAIL: a view that is not editable takes a drop\n");
            failures++;
        }
        expect("drop, not editable", view, 0, 0, @"abcdef ghi", NSMakeRange(0, 0));
        view = createView(@"abcdef ghi", NSMakeRange(0, 0));
        drop(view, 3, NO, nil);
        expect("drop without text", view, 0, 0, @"abcdef ghi", [view selectedRange]);
        answer = NO;
        view = createView(@"abcdef ghi", NSMakeRange(0, 0));
        drop(view, 3, NO, @"XY");
        expect("refused drop", view, 1, 0, @"abcdef ghi", NSMakeRange(3, 0));

        view = createView(@"one tw", NSMakeRange(6, 0));
        [view insertCompletion: @"twelve" forPartialWordRange: NSMakeRange(4, 2) movement: NSReturnTextMovement isFinal: YES];
        expect("refused completion", view, 1, 0, @"one tw", NSMakeRange(6, 0));
        answer = YES;
        complete("completion shown", NO, NSOtherTextMovement, NSMakeRange(6, 4));
        complete("completion with Down", NO, NSDownTextMovement, NSMakeRange(6, 4));
        complete("completion with Return", YES, NSReturnTextMovement, NSMakeRange(10, 0));
        complete("completion with Tab", YES, NSTabTextMovement, NSMakeRange(10, 0));
        complete("completion ended", YES, NSOtherTextMovement, NSMakeRange(6, 4));
        complete("completion cancelled", YES, NSCancelTextMovement, NSMakeRange(6, 4));

        // Darling completes in place; macOS shows a list, which waits for the user.
        if ([NSTextView instancesRespondToSelector: @selector(_commandShouldChangeTextInRange:replacementString:)]) {
            view = createView(@"one tw", NSMakeRange(6, 0));
            [view complete: nil];
            expect("complete:", view, 1, 1, @"one twelve", NSMakeRange(6, 4));
            [view doCommandBySelector: @selector(moveDown:)];
            expect("complete:, Down", view, 2, 2, @"one two", NSMakeRange(6, 1));
            [view doCommandBySelector: @selector(cancelOperation:)];
            expect("complete:, Escape", view, 3, 3, @"one tw", NSMakeRange(6, 0));

            [view complete: nil];
            [[view window] makeFirstResponder: nil];
            [view setString: @"hello"];
            [view setSelectedRange: NSMakeRange(5, 0)];
            single = several = changes = 0;
            [view doCommandBySelector: @selector(moveLeft:)];
            expect("a command after the editing ended", view, 0, 0, @"hello", NSMakeRange(4, 0));

            answer = NO;
            view = createView(@"one tw", NSMakeRange(6, 0));
            [view complete: nil];
            answer = YES;
            [view doCommandBySelector: @selector(moveLeft:)];
            expect("a command after a refused completion", view, 1, 0, @"one tw", NSMakeRange(5, 0));

            view = createView(@"one tw", NSMakeRange(0, 3));
            [view complete: nil];
            expect("complete: with a selection", view, 0, 0, @"one tw", NSMakeRange(0, 3));
        }
    }
    if (failures == 0)
        printf("PASS\n");
    return failures != 0;
}
