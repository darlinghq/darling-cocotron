/*
 * Guest test: setting the value of an NSTextField that has an active field editor
 * (setStringValue:, setAttributedStringValue:, setObjectValue:) updates the cell, the field editor
 * and the field's objectValue observers without ending editing, and does not write the field
 * editor's previous text back over the new value (the KVO old value is the value before the call,
 * the new value the one that was set). The field's alignment reaches the field editor's text.
 * Also: a text view without a font keeps its paragraph style in the typing attributes and accepts
 * -setFont:nil.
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
    NSTextView *editorView = (NSTextView *)[tf currentEditor];
    NSParagraphStyle *pStyle = [[editorView textStorage] attribute:NSParagraphStyleAttributeName atIndex:0 effectiveRange:NULL];
    expect([tf currentEditor] != nil && [win firstResponder] == [tf currentEditor] &&
           [[tf stringValue] isEqualToString:@"hello"] &&
           [[[tf currentEditor] string] isEqualToString:@"hello"] &&
           [kvoObs.lastNewValue isEqual:@"hello"] &&
           pStyle != nil && [pStyle alignment] == NSTextAlignmentRight,
           "setStringValue: on active NSTextField updates field editor, KVO, and paragraph alignment without abortEditing");

    NSAttributedString *attr = [[[NSAttributedString alloc] initWithString:@"world"] autorelease];
    [tf setAttributedStringValue:attr];
    expect(editorView != nil && [win firstResponder] == editorView &&
           [[tf objectValue] isKindOfClass:[NSAttributedString class]] &&
           [[editorView string] isEqualToString:@"world"] &&
           [kvoObs.lastOldValue isEqual:@"hello"] &&
           [[[editorView textStorage] attribute:NSFontAttributeName atIndex:0 effectiveRange:NULL] isEqual:[tf font]],
           "setAttributedStringValue: on active NSTextField updates field editor, KVO old value, and preserves font without abortEditing");

    [tf setObjectValue:@"obj"];
    expect([tf currentEditor] != nil && [win firstResponder] == [tf currentEditor] &&
           [[tf stringValue] isEqualToString:@"obj"] &&
           [[[tf currentEditor] string] isEqualToString:@"obj"] &&
           [kvoObs.lastOldValue isEqual:attr] &&
           [kvoObs.lastNewValue isEqual:@"obj"],
           "setObjectValue: on active NSTextField updates field editor and KVO without abortEditing");
    [tf removeObserver:kvoObs forKeyPath:@"objectValue"];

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
