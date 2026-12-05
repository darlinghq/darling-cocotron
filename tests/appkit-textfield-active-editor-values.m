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

    fprintf(stderr, "RESULT failures=%d\n", failures);
    if (failures == 0)
        printf("PASS appkit-textfield-active-editor-values\n");
    [pool drain];
    _exit(failures ? 1 : 0);
}
