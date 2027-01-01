/*
 * The formatting bar of a text view with usesInspectorBar.
 * GUESS: the arrangement, and that the bar sits at the top of the enclosing scroll view; a text view without a scroll view
 * gets none.
 * Test: tests/appkit-textview-inspector-bar.m
 */
#import "NSTextInspectorBarView.h"
#include <math.h>
#import <AppKit/NSAttributedString.h>
#import <AppKit/NSButton.h>
#import <AppKit/NSColor.h>
#import <AppKit/NSColorWell.h>
#import <AppKit/NSFont.h>
#import <AppKit/NSFontManager.h>
#import <AppKit/NSGraphics.h>
#import <AppKit/NSImage.h>
#import <AppKit/NSParagraphStyle.h>
#import <AppKit/NSPopUpButton.h>
#import <AppKit/NSSegmentedControl.h>
#import <AppKit/NSTextList.h>
#import <AppKit/NSTextStorage.h>
#import <AppKit/NSTextTab.h>
#import <AppKit/NSTextView.h>
#import <AppKit/UIFontUnwrap.h>

static const CGFloat _NSInspectorBarHeight = 30;

@implementation _NSTextInspectorBarView

+ (CGFloat) barHeight {
    return _NSInspectorBarHeight;
}

- initWithFrame: (NSRect) frame {
    return [super initWithFrame: frame];
}

- (void) dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver: self];
    [_textViews release];
    [super dealloc];
}

- (BOOL) isFlipped {
    return YES;
}

- (void) drawRect: (NSRect) rect {
    [[NSColor controlColor] setFill];
    NSRectFill(rect);
    [[NSColor gridColor] setFill];
    NSRectFill(NSMakeRect(0, NSHeight([self bounds]) - 1, NSWidth([self bounds]), 1));
}

- (void) addTextView: (NSTextView *) view {
    if (_textViews == nil)
        _textViews = [[NSMutableArray alloc] init];
    [_textViews addObject: [NSValue valueWithNonretainedObject: view]];
}

- (void) removeTextView: (NSTextView *) view {
    [_textViews removeObject: [NSValue valueWithNonretainedObject: view]];
    if (_client == view)
        [self setClient: nil];
}

- (NSTextView *) anyTextView {
    return [[_textViews lastObject] nonretainedObjectValue];
}

- (NSTextView *) client {
    return _client;
}

- (void) setClient: (NSTextView *) client {
    if (client == _client)
        return;

    NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
    [center removeObserver: self];
    _client = client;
    if (client == nil)
        return;

    [center addObserver: self selector: @selector(_clientChanged:)
                   name: NSTextViewDidChangeSelectionNotification object: client];
    [center addObserver: self selector: @selector(_clientChanged:)
                   name: NSTextViewDidChangeTypingAttributesNotification object: client];
    // Undo and other edits change attributes without moving the selection. Undo reports them on the first text view of a
    // layout manager, so the text storage decides, not the sender.
    [center addObserver: self selector: @selector(_textChanged:) name: NSTextDidChangeNotification object: nil];
    // A bar that passes on while its views leave updates only from one that is still in its scroll view and in a window:
    // the storage of the others may be gone already (see -[NSTextView viewDidMoveToWindow]).
    NSView *scrollView = [self superview];
    if (scrollView != nil && [client enclosingScrollView] == scrollView && [client window] != nil)
        [self update];
}

- (void) _clientChanged: (NSNotification *) note {
    [self update];
}

- (void) _textChanged: (NSNotification *) note {
    if ([[note object] respondsToSelector: @selector(textStorage)] && [[note object] textStorage] == [_client textStorage])
        [self update];
}

- (void) update {
    if (_client == nil)
        return;

    BOOL editable = [_client isEditable];
    for (id control in [self subviews])
        [control setEnabled: editable];
}

@end
