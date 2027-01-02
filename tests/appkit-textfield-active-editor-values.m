/*
 * Guest test: the value setters of an NSTextField that has an active field editor (setStringValue:,
 * setAttributedStringValue:, setObjectValue:, setIntValue:) keep the editor and show the new value in it
 * (with the field's alignment), and the new value is not overwritten by the editor's previous text, even
 * when the editor holds text the cell has not seen (a programmatic -[NSText setString:] posts no change
 * notification). A key-value observer of objectValue sees -setObjectValue: as a change from the value the
 * field showed (the editor's text, which the read of the old value flushes into the cell) to the new one.
 *
 * Reading the value of a field that is being edited flushes the editor into the cell, so
 * [field stringValue] sees a programmatic edit of the editor, and a field that allows editing text
 * attributes and has a rich text editor reads back the text storage with its attributes. The flush, which
 * stores the text through the cell's setters, does not start another flush through the observer's read of
 * the old value.
 *
 * The selection after a setter: a caret at the end stays at the end, any other caret keeps its place as
 * far as the new value reaches, and a selection of the whole text, which a caret in an empty field is,
 * selects the whole new value (public API on macOS 26.7.3).
 *
 * Checked against macOS 26.7.3 and 10.14.4 (the setters of the string and the attributed string do not
 * notify an observer of objectValue there, so the test does not expect it).
 *
 * The KVO observer is removed before the values are read: a read flushes the editor into the cell,
 * which is itself a change the observer would record.
 */
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <unistd.h>

static int failures;
static void expect(BOOL pass, const char *name) {
    fprintf(stderr, "%s %s\n", pass ? "PASS" : "FAIL", name);
    if (!pass) failures++;
}

enum { kString, kAttributed, kObject };

/*
 * A field with `initial`, set before editing or typed into the editor, and the selection `before`. After
 * the values are set one after the other, the editor's selection is `after`.
 */
static void expectSelection(NSWindow *win, const char *name, NSString *initial, BOOL typed, NSRange before,
                            NSArray *values, int setter, NSRange after) {
    NSTextField *field = [[[NSTextField alloc] initWithFrame:NSMakeRect(10, 40, 120, 24)] autorelease];
    [[win contentView] addSubview:field];
    [field setStringValue:typed ? @"" : initial];
    [win makeFirstResponder:field];
    NSTextView *editor = (NSTextView *)[field currentEditor];
    if (typed && [initial length] > 0)
        [editor insertText:initial replacementRange:NSMakeRange(NSNotFound, 0)];
    [editor setSelectedRange:before];
    for (NSString *value in values) {
        if (setter == kString)
            [field setStringValue:value];
        else if (setter == kAttributed)
            [field setAttributedStringValue:[[[NSAttributedString alloc] initWithString:value] autorelease]];
        else
            [field setObjectValue:value];
    }
    expect(editor != nil && [field currentEditor] == editor &&
           [[editor string] isEqualToString:[values lastObject]] && NSEqualRanges([editor selectedRange], after),
           [[NSString stringWithFormat:@"selection after a setter: %s, %s", name, typed ? "typed" : "set"] UTF8String]);
    [win makeFirstResponder:nil];
    [field removeFromSuperview];
}

static void expectSelections(NSWindow *win, BOOL typed) {
    NSArray *toL = [NSArray arrayWithObject:@"L"];
    NSArray *toEmptyToL = [NSArray arrayWithObjects:@"", @"L", nil];
    NSArray *longer = [NSArray arrayWithObject:@"abcd"];
    NSArray *shorter = [NSArray arrayWithObject:@"ab"];
    NSArray *same = [NSArray arrayWithObject:@"abc"];
    NSRange start = NSMakeRange(0, 0), middle = NSMakeRange(1, 0), end = NSMakeRange(3, 0);
    NSRange whole = NSMakeRange(0, 1);

    expectSelection(win, "empty to L", @"", typed, start, toL, kString, whole);
    expectSelection(win, "caret at end, longer", @"abc", typed, end, longer, kString, NSMakeRange(4, 0));
    expectSelection(win, "caret at end, shorter", @"abc", typed, end, shorter, kString, NSMakeRange(2, 0));
    expectSelection(win, "caret at end, same", @"abc", typed, end, same, kString, end);
    expectSelection(win, "caret in middle, longer", @"abc", typed, middle, longer, kString, middle);
    expectSelection(win, "caret in middle, shorter", @"abc", typed, middle, shorter, kString, middle);
    expectSelection(win, "caret in middle, same", @"abc", typed, middle, same, kString, middle);
    expectSelection(win, "caret at start, longer", @"abc", typed, start, longer, kString, start);
    expectSelection(win, "caret at start, shorter", @"abc", typed, start, shorter, kString, start);
    expectSelection(win, "caret at start, same", @"abc", typed, start, same, kString, start);
    expectSelection(win, "all selected, other text", @"abc", typed, NSMakeRange(0, 3),
                    [NSArray arrayWithObject:@"wxyz"], kString, NSMakeRange(0, 4));
    expectSelection(win, "empty to empty to L", @"", typed, start, toEmptyToL, kString, whole);
    expectSelection(win, "L to empty to L", @"L", typed, middle, toEmptyToL, kString, whole);
    expectSelection(win, "empty to L, attributed", @"", typed, start, toL, kAttributed, whole);
    expectSelection(win, "empty to L, object", @"", typed, start, toL, kObject, whole);
    expectSelection(win, "caret at end, longer, attributed", @"abc", typed, end, longer, kAttributed,
                    NSMakeRange(4, 0));
    expectSelection(win, "caret at end, longer, object", @"abc", typed, end, longer, kObject, NSMakeRange(4, 0));
}

@interface KVOTextFieldObserver : NSObject {
    id _lastOldValue;
    id _lastNewValue;
}
@property (nonatomic, retain) id lastOldValue;
@property (nonatomic, retain) id lastNewValue;
@end
@implementation KVOTextFieldObserver
@synthesize lastOldValue = _lastOldValue, lastNewValue = _lastNewValue;
- (void)dealloc {
    [_lastOldValue release];
    [_lastNewValue release];
    [super dealloc];
}
- (void)observeValueForKeyPath:(NSString *)keyPath
                      ofObject:(id)object
                        change:(NSDictionary *)change
                       context:(void *)context
{
    self.lastOldValue = [change objectForKey:NSKeyValueChangeOldKey];
    self.lastNewValue = [change objectForKey:NSKeyValueChangeNewKey];
}
@end

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    [NSApplication sharedApplication];

    NSWindow *win = [[[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 200, 200)
                                                 styleMask:NSWindowStyleMaskTitled
                                                   backing:NSBackingStoreBuffered
                                                     defer:NO] autorelease];
    NSTextField *tf = [[[NSTextField alloc] initWithFrame:NSMakeRect(10, 10, 120, 24)] autorelease];
    [tf setAlignment:NSTextAlignmentRight];
    [[win contentView] addSubview:tf];
    KVOTextFieldObserver *kvoObs = [[[KVOTextFieldObserver alloc] init] autorelease];
    [tf addObserver:kvoObs
         forKeyPath:@"objectValue"
            options:NSKeyValueObservingOptionOld | NSKeyValueObservingOptionNew
            context:NULL];
    expect([win makeFirstResponder:tf] && [tf currentEditor] != nil && [win firstResponder] == [tf currentEditor],
           "makeFirstResponder: on editable NSTextField activates field editor");

    [tf setStringValue:@"hello"];
    NSTextView *editorView = (NSTextView *)[tf currentEditor];
    NSParagraphStyle *pStyle = [[editorView textStorage] attribute:NSParagraphStyleAttributeName atIndex:0 effectiveRange:NULL];
    expect(editorView != nil && [win firstResponder] == editorView &&
           [[editorView string] isEqualToString:@"hello"] &&
           pStyle != nil && [pStyle alignment] == NSTextAlignmentRight,
           "setStringValue: on active NSTextField updates field editor and paragraph alignment without abortEditing");

    NSAttributedString *attr = [[[NSAttributedString alloc] initWithString:@"world"] autorelease];
    [tf setAttributedStringValue:attr];
    expect([tf currentEditor] == editorView && [win firstResponder] == editorView &&
           [[editorView string] isEqualToString:@"world"] &&
           [[[editorView textStorage] attribute:NSFontAttributeName atIndex:0 effectiveRange:NULL] isEqual:[tf font]],
           "setAttributedStringValue: on active NSTextField updates field editor and preserves font without abortEditing");

    [tf setObjectValue:@"obj"];
    id old3 = [[kvoObs.lastOldValue retain] autorelease];
    id new3 = [[kvoObs.lastNewValue retain] autorelease];
    NSString *old3String = [old3 isKindOfClass:[NSAttributedString class]] ? [(NSAttributedString *)old3 string] : old3;
    expect([tf currentEditor] == editorView && [win firstResponder] == editorView &&
           [[editorView string] isEqualToString:@"obj"] &&
           [old3String isEqual:@"world"] &&
           [new3 isEqual:@"obj"],
           "setObjectValue: on active NSTextField updates field editor and KVO without abortEditing");

    // the editor holds text the cell has not seen: the setter's KVO old-value read must not flush it over the new value
    [editorView setString:@"unseen"];
    [tf setObjectValue:@"fresh"];
    id old4 = [[kvoObs.lastOldValue retain] autorelease];
    id new4 = [[kvoObs.lastNewValue retain] autorelease];
    expect([old4 isEqual:@"unseen"] && [new4 isEqual:@"fresh"] && [[editorView string] isEqualToString:@"fresh"],
           "setObjectValue: with unseen editor text: KVO old value is the editor's text, the new value wins");
    [tf removeObserver:kvoObs forKeyPath:@"objectValue"];
    expect([[tf stringValue] isEqualToString:@"fresh"] && [tf currentEditor] == editorView,
           "the value set over unseen editor text is what the field reads back, and editing continues");

    [tf setIntValue:42];
    expect([tf currentEditor] == editorView && [[editorView string] isEqualToString:@"42"] && [tf intValue] == 42,
           "setIntValue: on active NSTextField updates the field editor without abortEditing");

    // reads keep master's behaviour: a read mid-edit flushes the editor into the cell
    [editorView setString:@"typed"];
    expect([[tf stringValue] isEqualToString:@"typed"] && [tf currentEditor] == editorView,
           "[field stringValue] sees a programmatic edit of the field editor that posted no change notification");

    [[tf cell] setAllowsEditingTextAttributes:YES];
    [editorView setRichText:YES];
    NSFont *bold = [NSFont boldSystemFontOfSize:15];
    NSAttributedString *richText = [[[NSAttributedString alloc] initWithString:@"rich"
                                                                    attributes:[NSDictionary dictionaryWithObject:bold forKey:NSFontAttributeName]] autorelease];
    [[editorView textStorage] setAttributedString:richText];
    NSAttributedString *readBack = [tf attributedStringValue];
    expect([[readBack string] isEqualToString:@"rich"] &&
           [[readBack attribute:NSFontAttributeName atIndex:0 effectiveRange:NULL] isEqual:bold] &&
           [[tf objectValue] isKindOfClass:[NSAttributedString class]],
           "a field with a rich text editor reads back the text storage with its attributes mid-edit");

    expectSelections(win, NO);
    expectSelections(win, YES);

    fprintf(stderr, "RESULT failures=%d\n", failures);
    if (failures == 0)
        printf("PASS appkit-textfield-active-editor-values\n");
    [pool drain];
    _exit(failures ? 1 : 0);
}
