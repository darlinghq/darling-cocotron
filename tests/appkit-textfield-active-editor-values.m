/*
 * Guest test: the value setters of an NSTextField that has an active field editor (setStringValue:,
 * setAttributedStringValue:, setObjectValue:, setIntValue:) keep the editor and show the new value in it
 * (with the field's alignment), and do not write the editor's previous text over the new value: the KVO
 * old value is the value before the call, the new value the one that was set, even when the editor holds
 * text the cell has not seen (a programmatic -[NSText setString:] posts no change notification).
 *
 * The read path keeps master's behaviour: reading the value of a field that is being edited flushes the
 * editor into the cell, so [field stringValue] sees a programmatic edit of the editor, and a field whose
 * editor is rich text reads back the text storage with its attributes.
 *
 * Also: a text view without a font keeps its paragraph style in the typing attributes and accepts
 * -setFont:nil.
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

@interface KVOTextFieldObserver : NSObject
@property (nonatomic, retain) id lastOldValue;
@property (nonatomic, retain) id lastNewValue;
@end
@implementation KVOTextFieldObserver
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
    id new1 = [[kvoObs.lastNewValue retain] autorelease];
    NSTextView *editorView = (NSTextView *)[tf currentEditor];
    NSParagraphStyle *pStyle = [[editorView textStorage] attribute:NSParagraphStyleAttributeName atIndex:0 effectiveRange:NULL];
    expect(editorView != nil && [win firstResponder] == editorView &&
           [[editorView string] isEqualToString:@"hello"] &&
           [new1 isEqual:@"hello"] &&
           pStyle != nil && [pStyle alignment] == NSTextAlignmentRight,
           "setStringValue: on active NSTextField updates field editor, KVO, and paragraph alignment without abortEditing");

    NSAttributedString *attr = [[[NSAttributedString alloc] initWithString:@"world"] autorelease];
    [tf setAttributedStringValue:attr];
    id old2 = [[kvoObs.lastOldValue retain] autorelease];
    id new2 = [[kvoObs.lastNewValue retain] autorelease];
    expect([tf currentEditor] == editorView && [win firstResponder] == editorView &&
           [new2 isKindOfClass:[NSAttributedString class]] &&
           [[editorView string] isEqualToString:@"world"] &&
           [old2 isEqual:@"hello"] &&
           [[[editorView textStorage] attribute:NSFontAttributeName atIndex:0 effectiveRange:NULL] isEqual:[tf font]],
           "setAttributedStringValue: on active NSTextField updates field editor, KVO old value, and preserves font without abortEditing");

    [tf setObjectValue:@"obj"];
    id old3 = [[kvoObs.lastOldValue retain] autorelease];
    id new3 = [[kvoObs.lastNewValue retain] autorelease];
    expect([tf currentEditor] == editorView && [win firstResponder] == editorView &&
           [[editorView string] isEqualToString:@"obj"] &&
           [old3 isEqual:attr] &&
           [new3 isEqual:@"obj"],
           "setObjectValue: on active NSTextField updates field editor and KVO without abortEditing");

    // the editor holds text the cell has not seen: the setter's KVO old-value read must not flush it over the new value
    [editorView setString:@"unseen"];
    [tf setStringValue:@"fresh"];
    id old4 = [[kvoObs.lastOldValue retain] autorelease];
    id new4 = [[kvoObs.lastNewValue retain] autorelease];
    expect([old4 isEqual:@"obj"] && [new4 isEqual:@"fresh"] && [[editorView string] isEqualToString:@"fresh"],
           "setStringValue: with unseen editor text: KVO old value is the cell's, the new value wins");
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

    NSTextView *bare = [[[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 100, 20)] autorelease];
    [bare setRichText:NO];
    [bare setFont:nil];
    [bare setString:@"x"];
    [bare setFont:nil range:NSMakeRange(0, 1)];
    expect([[bare typingAttributes] objectForKey:NSParagraphStyleAttributeName] != nil,
           "NSTextView with a nil font keeps its paragraph style in the typing attributes");

    fprintf(stderr, "RESULT failures=%d\n", failures);
    if (failures == 0)
        printf("PASS appkit-textfield-active-editor-values\n");
    [pool drain];
    _exit(failures ? 1 : 0);
}
