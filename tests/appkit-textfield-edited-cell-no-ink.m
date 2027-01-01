/*
 * Copyright (C) 2027 Lubos Dolezel
 *
 * While a field is edited its field editor shows the text and the placeholder; the cell under it adds
 * nothing. Seen with fields that draw no background, such as a search field, where a second copy
 * showed a little to the side. Darling's behaviour: not run on macOS.
 *
 * Needs a display (X11 or Wayland).
 */
// CFLAGS: -framework Foundation -framework AppKit
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <string.h>

@interface NSTextView (Private)
- (void) _displayInsertionPointWithState: (BOOL) on;
- (NSRect) _viewRectForCharacterRange: (NSRange) range;
- (void) _setPlaceholderForEmptyText: (NSAttributedString *) placeholder;
@end

@interface Colored : NSView
@end

@implementation Colored
- (void) drawRect: (NSRect) rect
{
    [[NSColor redColor] set];
    NSRectFill(rect);
}
@end

// Notes what is invalidated, and can draw a caret wider than the one it is given, as a block caret does.
@interface CaretView : NSTextView {
@public
    NSRect invalidated;
    CGFloat caretWidth;
}
@end

@implementation CaretView
- (void) setNeedsDisplayInRect: (NSRect) rect
{
    invalidated = NSUnionRect(invalidated, rect);
    [super setNeedsDisplayInRect: rect];
}

- (void) drawInsertionPointInRect: (NSRect) rect color: (NSColor *) color turnedOn: (BOOL) turnedOn
{
    rect.size.width = MAX(rect.size.width, caretWidth);
    [super drawInsertionPointInRect: rect color: color turnedOn: turnedOn];
}
@end

static int failures;

static void expect(BOOL ok, const char *kind, const char *label)
{
    printf("%s: %s: %s\n", ok ? "PASS" : "FAIL", kind, label);
    if (!ok)
        failures++;
}

static void spin(double seconds)
{
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: seconds]];
}

static NSData *render(NSView *view)
{
    NSBitmapImageRep *rep = [view bitmapImageRepForCachingDisplayInRect: [view bounds]];
    [view cacheDisplayInRect: [view bounds] toBitmapImageRep: rep];
    return [NSData dataWithBytes: [rep bitmapData] length: [rep bytesPerRow] * [rep pixelsHigh]];
}

// Starts editing, without the caret: it is drawn into bitmaps too, and blinks.
static NSTextView *edit(NSWindow *window, NSTextField *field)
{
    [window makeFirstResponder: field];
    spin(0.5);
    NSTextView *editor = (NSTextView *) [field currentEditor];
    [editor setInsertionPointColor: [NSColor clearColor]];
    return editor;
}

// What the cell alone draws. The editor (in its clip view, if it has one) is moved out of the field for
// the capture: hiding it would end editing.
static NSData *renderCell(NSTextField *field, NSView *editor)
{
    NSView *view = [editor superview] == field ? editor : [editor superview];
    NSPoint origin = [view frame].origin;
    [view setFrameOrigin: NSMakePoint(NSMaxX([field bounds]) + 100, NSMaxY([field bounds]) + 100)];
    NSData *data = render(field);
    [view setFrameOrigin: origin];
    return data;
}

static void expectEditing(NSTextField *field, NSTextView *editor, const char *kind)
{
    expect(editor != nil && [field currentEditor] == editor, kind, "still edited by the same editor");
}

// For a failure report: the editor, and where it lays its text out.
static NSString *editorState(NSTextField *field, NSTextView *editor)
{
    return [NSString stringWithFormat: @"current editor %d, length %lu, selection %@, frame %@, superview %@, "
                                       @"container origin %@, container size %@, extra line %@, caret %@",
            [field currentEditor] == editor, (unsigned long) [[editor string] length],
            NSStringFromRange([editor selectedRange]), NSStringFromRect([editor frame]),
            NSStringFromClass([[editor superview] class]), NSStringFromPoint([editor textContainerOrigin]),
            NSStringFromSize([[editor textContainer] containerSize]),
            NSStringFromRect([[editor layoutManager] extraLineFragmentUsedRect]),
            NSStringFromRect([editor _viewRectForCharacterRange: [editor selectedRange]])];
}

// The pixels in which two renderings of the view differ; y counts from the top.
static void printDifference(NSView *view, NSData *was, NSData *now)
{
    NSBitmapImageRep *rep = [view bitmapImageRepForCachingDisplayInRect: [view bounds]];
    NSInteger width = [rep pixelsWide], height = [rep pixelsHigh];
    NSInteger row = [rep bytesPerRow], pixel = [rep bitsPerPixel] / 8;
    if ([was length] != [now length] || [now length] != (NSUInteger) (row * height)) {
        printf("  sizes differ: %lu, %lu bytes\n", (unsigned long) [was length], (unsigned long) [now length]);
        return;
    }
    const unsigned char *a = [was bytes], *b = [now bytes];
    NSInteger count = 0, left = width, right = -1, top = height, bottom = -1;
    for (NSInteger y = 0; y < height; y++)
        for (NSInteger x = 0; x < width; x++)
            if (memcmp(a + y * row + x * pixel, b + y * row + x * pixel, pixel) != 0) {
                count++;
                left = MIN(left, x);
                right = MAX(right, x);
                top = MIN(top, y);
                bottom = MAX(bottom, y);
            }
    printf("  %ld pixels differ, x %ld to %ld, y %ld to %ld, of %ld x %ld\n", (long) count, (long) left,
           (long) right, (long) top, (long) bottom, (long) width, (long) height);
}

// A comparison across a change of the blink state needs the caret off.
static NSData *renderWithoutCaret(NSView *view, NSTextView *editor)
{
    if ([editor respondsToSelector: @selector(_displayInsertionPointWithState:)])
        [editor _displayInsertionPointWithState: NO];
    return render(view);
}

static void checkField(NSWindow *window, NSTextField *field, NSTextField *other, const char *kind)
{
    [[window contentView] addSubview: field];
    NSTextView *editor = edit(window, field);
    expect(editor != nil, kind, "the field is being edited");

    expectEditing(field, editor, kind);
    NSData *cellWith = renderCell(field, editor);
    [[field cell] setPlaceholderString: nil];
    expect([renderCell(field, editor) isEqual: cellWith], kind, "the cell draws no placeholder under the field editor");

    expectEditing(field, editor, kind);
    NSData *none = renderWithoutCaret(field, editor);
    [[field cell] setPlaceholderString: @"Search"];
    NSData *first = renderWithoutCaret(field, editor);
    expect(![first isEqual: none], kind, "the field editor shows a placeholder set during editing");

    expectEditing(field, editor, kind);
    [field setPlaceholderString: @"Filter"];
    NSData *changed = renderWithoutCaret(field, editor);
    expect(![changed isEqual: first], kind, "a placeholder changed during editing is shown");
    [window makeFirstResponder: other];
    editor = edit(window, field);
    expect([renderWithoutCaret(field, editor) isEqual: changed], kind, "the changed placeholder appears once");

    NSString *untyped = editorState(field, editor);
    NSData *once = renderWithoutCaret(field, editor);
    [editor insertText: @"abc" replacementRange: [editor selectedRange]];
    [editor setSelectedRange: NSMakeRange(0, [[editor string] length])];
    [editor delete: nil];
    spin(0.3);
    NSData *deleted = renderWithoutCaret(field, editor);
    // Also the cell under the editor: one drawn there before and after would not show in the comparison.
    NSData *cellNow = renderCell(field, editor);
    [field setPlaceholderString: nil];
    BOOL cellBlank = [renderCell(field, editor) isEqual: cellNow];
    [field setPlaceholderString: @"Filter"];
    BOOL one = cellBlank && [deleted isEqual: once];
    expect(one, kind, "typing and deleting leaves one placeholder");
    if (!one) {
        printf("  the cell under the editor draws %s\n", cellBlank ? "nothing" : "its placeholder");
        printf("  before typing: %s\n", [untyped UTF8String]);
        printf("  after deleting: %s\n", [editorState(field, editor) UTF8String]);
        printDifference(field, once, deleted);
    }

    [window makeFirstResponder: other];
    spin(0.3);
    NSData *ended = render(field);
    [[field cell] setPlaceholderString: nil];
    expect(![render(field) isEqual: ended], kind, "the cell draws the placeholder after editing ends");
    [field removeFromSuperview];
}

static void checkSecureField(NSWindow *window, NSTextField *field)
{
    [field setStringValue: @"secret"];
    [[window contentView] addSubview: field];
    NSTextView *editor = edit(window, field);
    expectEditing(field, editor, "secure field");
    NSData *full = renderCell(field, editor);
    [field setStringValue: @""];
    expectEditing(field, editor, "secure field");
    expect([renderCell(field, editor) isEqual: full], "secure field", "the cell draws no bullets under the field editor");
    [field removeFromSuperview];
}

// The caret is erased by painting the background over it: the placeholder under it has to stay. It is
// drawn and erased in each column of the start of the placeholder, so that some of them cross its ink.
static void checkCaretOverPlaceholder(void)
{
    NSTextView *view = [[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, 200, 24)];
    NSData *blank = render(view);
    [view _setPlaceholderForEmptyText: [[NSAttributedString alloc]
            initWithString: @"Search"
                attributes: [NSDictionary dictionaryWithObject: [NSFont systemFontOfSize: 13]
                                                        forKey: NSFontAttributeName]]];
    NSBitmapImageRep *rep = [view bitmapImageRepForCachingDisplayInRect: [view bounds]];
    [view cacheDisplayInRect: [view bounds] toBitmapImageRep: rep];
    NSData *shown = [NSData dataWithBytes: [rep bitmapData] length: [rep bytesPerRow] * [rep pixelsHigh]];
    expect(![shown isEqual: blank], "text view", "the placeholder is shown");

    CGContextRef port = [[NSGraphicsContext graphicsContextWithBitmapImageRep: rep] graphicsPort];
    CGContextTranslateCTM(port, 0, NSHeight([view bounds]));
    CGContextScaleCTM(port, 1, -1);
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext: [NSGraphicsContext graphicsContextWithCGContext: port flipped: YES]];
    NSRect caret = [view _viewRectForCharacterRange: NSMakeRange(0, 0)];
    int drawn = 0;
    for (int column = 0; column < 12; column++) {
        NSRect rect = NSMakeRect(floor(NSMinX(caret)) + column, floor(NSMinY(caret)), 1, ceil(NSHeight(caret)));
        [view drawInsertionPointInRect: rect color: [NSColor blackColor] turnedOn: YES];
        drawn += memcmp([rep bitmapData], [shown bytes], [shown length]) != 0;
        [view drawInsertionPointInRect: rect color: [NSColor blackColor] turnedOn: NO];
    }
    [NSGraphicsContext restoreGraphicsState];
    expect(drawn == 12, "text view", "the caret is drawn in each column");
    NSData *erased = [NSData dataWithBytes: [rep bitmapData] length: [rep bytesPerRow] * [rep pixelsHigh]];
    expect([erased isEqual: shown], "text view", "drawing and erasing the caret leaves the placeholder");
    if (![erased isEqual: shown])
        printDifference(view, shown, erased);
}

// A view without a background cannot paint over its caret: what is behind it has to show again.
static void checkCaretInTransparentView(NSWindow *window)
{
    Colored *back = [[Colored alloc] initWithFrame: NSMakeRect(20, 50, 200, 24)];
    CaretView *view = [[CaretView alloc] initWithFrame: [back bounds]];
    [view setDrawsBackground: NO];
    [view setString: @"text"];
    [view setInsertionPointColor: [NSColor blackColor]];
    [back addSubview: view];
    [[window contentView] addSubview: back];
    [window makeFirstResponder: nil];
    NSData *before = render(back);

    [window makeFirstResponder: view];
    [view setSelectedRange: NSMakeRange(0, 0)];
    // Rendering draws everything: a blink has to invalidate the caret's rect by itself.
    CGFloat widths[] = {1, 8};
    for (int i = 0; i < 2; i++) {
        view->caretWidth = widths[i];
        [view _displayInsertionPointWithState: YES];
        expect(![render(back) isEqual: before], "transparent view", "the caret is shown");
        [window displayIfNeeded];
        view->invalidated = NSZeroRect;
        [view _displayInsertionPointWithState: NO];
        NSRect caret = [view _viewRectForCharacterRange: NSMakeRange(0, 0)];
        NSRect line = NSMakeRect(0, NSMinY(caret), NSWidth([view bounds]), NSHeight(caret));
        expect([view needsDisplay] && NSContainsRect(view->invalidated, line), "transparent view",
               "the caret's whole line is invalidated when it goes off");
        expect([render(back) isEqual: before], "transparent view", "the caret leaves no background behind");
    }

    [view setInsertionPointColor: [NSColor clearColor]];
    [view _displayInsertionPointWithState: YES];
    expect([render(back) isEqual: before], "transparent view", "a clear caret changes no pixel");
    [view _displayInsertionPointWithState: NO];
    [view setInsertionPointColor: [NSColor blackColor]];

    [window displayIfNeeded];
    [window makeFirstResponder: nil];
    [window makeFirstResponder: view];
    expect(![render(back) isEqual: before], "transparent view", "the caret shows at once when the focus returns");
    [window makeFirstResponder: nil];
    [back removeFromSuperview];
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(200, 200, 300, 130)
                                                       styleMask: NSWindowStyleMaskTitled
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        NSTextField *other = [[NSTextField alloc] initWithFrame: NSMakeRect(20, 10, 260, 24)];
        [[window contentView] addSubview: other];
        [window makeKeyAndOrderFront: nil];
        [window makeFirstResponder: other];
        spin(0.5);

        NSTextField *text = [[NSTextField alloc] initWithFrame: NSMakeRect(20, 90, 260, 24)];
        // Neither wrapping nor scrolling, as a search field: no clip view paints over the cell.
        [[text cell] setWraps: NO];
        [[text cell] setScrollable: NO];
        [text setDrawsBackground: NO];
        [text setPlaceholderString: @"Search"];
        checkField(window, text, other, "text field");

        NSSecureTextField *secure = [[NSSecureTextField alloc] initWithFrame: NSMakeRect(20, 50, 260, 24)];
        [[secure cell] setWraps: NO];
        [[secure cell] setScrollable: NO];
        [secure setDrawsBackground: NO];
        checkSecureField(window, secure);

        NSSearchField *search = [[NSSearchField alloc] initWithFrame: NSMakeRect(20, 50, 260, 24)];
        [[search cell] setPlaceholderString: @"Search"];
        checkField(window, search, other, "search field");

        checkCaretOverPlaceholder();
        checkCaretInTransparentView(window);

        [window close];
        printf("%s\n", failures ? "FAIL" : "PASS");
    }
    return failures ? 1 : 0;
}
