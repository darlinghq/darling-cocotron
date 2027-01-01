// Copyright (C) 2026 Lubos Dolezel
//
// The methods by which an application changes a text view record no undo; the user's commands do (the results are those of
// macOS 26.7.3, black-box observation). Prints PASS, or the failures with a non-zero status.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

@interface UndoSource : NSObject <NSTextViewDelegate> {
  @public
    NSUndoManager *manager;
}
@end
@implementation UndoSource
- (NSUndoManager *) undoManagerForTextView: (NSTextView *) view {
    return manager;
}
@end

// Without an undo group (and none made by the manager) a registration raises, which tells whether there was one.
static void expectUndo(const char *name, BOOL registers, BOOL rich, void (^change)(NSTextView *)) {
    UndoSource *source = [[[UndoSource alloc] init] autorelease];
    source->manager = [[[NSUndoManager alloc] init] autorelease];
    [source->manager setGroupsByEvent: NO];
    NSTextView *view = [[[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)] autorelease];
    NSWindow *window = [[[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 200, 200) styleMask: NSTitledWindowMask
                                                      backing: NSBackingStoreBuffered defer: YES] autorelease];
    [[window contentView] addSubview: view];
    [view setDelegate: source];
    [view setAllowsUndo: YES];
    [view setRichText: rich];
    [[view textStorage] replaceCharactersInRange: NSMakeRange(0, 0) withString: @"ab cd"];
    [view setSelectedRange: NSMakeRange(2, 0)];

    BOOL registered = NO;
    @try {
        change(view);
    } @catch (NSException *exception) {
        registered = YES;
    }
    if (registered != registers) {
        printf("FAIL %s: %s undo\n", name, registered ? "records" : "records no");
        failures++;
    }
}

static void color(NSTextView *view) {
    NSColorWell *well = [[[NSColorWell alloc] initWithFrame: NSMakeRect(0, 0, 20, 20)] autorelease];
    [well setColor: [NSColor redColor]];
    [view changeColor: well];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSData *rtf = [@"{\\rtf1 hi}" dataUsingEncoding: NSASCIIStringEncoding];
        NSRange two = NSMakeRange(0, 2);

        expectUndo("setString:", NO, YES, ^(NSTextView *v) { [v setString: @"other"]; });
        expectUndo("replaceCharactersInRange:withString:", NO, YES,
              ^(NSTextView *v) { [v replaceCharactersInRange: two withString: @"J"]; });
        expectUndo("replaceCharactersInRange:withRTF:", NO, YES,
              ^(NSTextView *v) { [v replaceCharactersInRange: two withRTF: rtf]; });
        expectUndo("setTextColor:", NO, YES, ^(NSTextView *v) { [v setTextColor: [NSColor redColor]]; });
        expectUndo("setTextColor:range:", NO, YES, ^(NSTextView *v) { [v setTextColor: [NSColor redColor] range: two]; });
        expectUndo("setFont:", NO, YES, ^(NSTextView *v) { [v setFont: [NSFont systemFontOfSize: 20]]; });
        expectUndo("setFont:range:", NO, YES, ^(NSTextView *v) { [v setFont: [NSFont systemFontOfSize: 20] range: two]; });
        expectUndo("setAlignment:", NO, YES, ^(NSTextView *v) { [v setAlignment: NSTextAlignmentRight]; });
        expectUndo("setAlignment:range:", NO, YES, ^(NSTextView *v) { [v setAlignment: NSTextAlignmentRight range: two]; });

        expectUndo("insertText:replacementRange:", YES, YES,
              ^(NSTextView *v) { [v insertText: @"x" replacementRange: NSMakeRange(0, 0)]; });
        expectUndo("transposeWords:", YES, YES, ^(NSTextView *v) { [v transposeWords: nil]; });
        expectUndo("transpose:", YES, YES, ^(NSTextView *v) { [v transpose: nil]; });
        expectUndo("alignRight:", YES, YES, ^(NSTextView *v) { [v setSelectedRange: two]; [v alignRight: nil]; });
        expectUndo("underline:", YES, YES, ^(NSTextView *v) { [v setSelectedRange: two]; [v underline: nil]; });
        expectUndo("changeColor: rich", YES, YES, ^(NSTextView *v) { [v setSelectedRange: two]; color(v); });
        expectUndo("changeColor: plain", YES, NO, ^(NSTextView *v) { color(v); });
    }
    printf(failures ? "FAIL (%d)\n" : "PASS\n", failures);
    return failures != 0;
}
