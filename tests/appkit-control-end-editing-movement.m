// CFLAGS: -framework AppKit -framework Foundation
/*
 * Guest test: both end editing notifications say how the editing ended. The field editor's
 * NSTextDidEndEditingNotification has NSTextMovement, and the control's
 * NSControlTextDidEndEditingNotification has NSTextMovement and NSFieldEditor: Return 16, Tab 17,
 * Shift-Tab 18, and 0 when the focus moves away or the window ends the editing (public API on macOS 26.7.3).
 */
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <unistd.h>

static int failures;
static void expect(BOOL pass, const char *how, const char *what) {
    fprintf(stderr, "%s %s: %s\n", pass ? "PASS" : "FAIL", how, what);
    if (!pass) failures++;
}

@interface Recorder : NSObject {
  @public
    NSDictionary *control, *editor;
}
- (void) controlEnded: (NSNotification *) note;
- (void) editorEnded: (NSNotification *) note;
@end

@implementation Recorder
- (void) controlEnded: (NSNotification *) note {
    [control release];
    control = [[note userInfo] copy];
}
- (void) editorEnded: (NSNotification *) note {
    [editor release];
    editor = [[note userInfo] copy];
}
@end

enum { kReturn, kTab, kBacktab, kFocusNext, kFocusNil, kEndEditing, kCount };

int main(void) {
    static const char *names[] = { "Return", "Tab", "Shift-Tab", "focus to a field", "focus to none",
                                   "endEditingFor:" };
    static const int movements[] = { 16, 17, 18, 0, 0, 0 };
    alarm(60);
    @autoreleasepool {
        [NSApplication sharedApplication];
        for (int how = 0; how < kCount; how++) {
            NSWindow *win = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 200, 100)
                                                        styleMask: NSTitledWindowMask
                                                          backing: NSBackingStoreBuffered
                                                            defer: NO];
            NSTextField *field = [[[NSTextField alloc] initWithFrame: NSMakeRect(10, 60, 120, 24)] autorelease];
            NSTextField *other = [[[NSTextField alloc] initWithFrame: NSMakeRect(10, 20, 120, 24)] autorelease];
            [[win contentView] addSubview: field];
            [[win contentView] addSubview: other];
            [field setNextKeyView: other];
            [other setNextKeyView: field];
            [win makeFirstResponder: field];
            NSTextView *text = (NSTextView *) [field currentEditor];
            expect(text != nil, names[how], "the field has an editor");
            [text insertText: @"a" replacementRange: NSMakeRange(NSNotFound, 0)];

            Recorder *recorder = [[[Recorder alloc] init] autorelease];
            NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
            [center addObserver: recorder selector: @selector(controlEnded:)
                           name: NSControlTextDidEndEditingNotification object: field];
            [center addObserver: recorder selector: @selector(editorEnded:)
                           name: NSTextDidEndEditingNotification object: text];
            switch (how) {
            case kReturn: [text insertNewline: nil]; break;
            case kTab: [text insertTab: nil]; break;
            case kBacktab: [text insertBacktab: nil]; break;
            case kFocusNext: [win makeFirstResponder: other]; break;
            case kFocusNil: [win makeFirstResponder: nil]; break;
            default: [win endEditingFor: field]; break;
            }
            [center removeObserver: recorder];

            NSNumber *fromEditor = [recorder->editor objectForKey: @"NSTextMovement"];
            NSNumber *fromControl = [recorder->control objectForKey: @"NSTextMovement"];
            expect(fromEditor != nil && [fromEditor intValue] == movements[how], names[how],
                   "movement in the editor's notification");
            expect(fromControl != nil && [fromControl intValue] == movements[how], names[how],
                   "movement in the control's notification");
            expect([recorder->control objectForKey: @"NSFieldEditor"] == text, names[how],
                   "the editor in the control's notification");
            [win close];
        }
    }
    _exit(failures ? 1 : 0);
}
