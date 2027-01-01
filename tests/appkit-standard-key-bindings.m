/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * The commands the standard key bindings send for arrows, deletion, paging and the Emacs keys, as observed on
 * macOS 26.7.3 (the list below passes there), and the NSTextView moves they name.
 */
#import <Cocoa/Cocoa.h>

static int failures;

@interface LogView : NSView {
@public
    NSMutableArray *commands;
}
@end
@implementation LogView
- (void) doCommandBySelector: (SEL) selector { [commands addObject: NSStringFromSelector(selector)]; }
@end

static void expectCommands(LogView *view, unichar c, unsigned short code, NSEventModifierFlags flags, NSString *expected) {
    if (c >= 0xF700)
        flags |= NSEventModifierFlagFunction;
    if (c >= 0xF700 && c <= 0xF703)
        flags |= NSEventModifierFlagNumericPad;
    NSString *chars = [NSString stringWithCharacters: &c length: 1];
    NSEvent *event = [NSEvent keyEventWithType: NSEventTypeKeyDown location: NSZeroPoint modifierFlags: flags
                                     timestamp: 0 windowNumber: 0 context: nil characters: chars
                   charactersIgnoringModifiers: chars isARepeat: NO keyCode: code];
    [view->commands removeAllObjects];
    [view interpretKeyEvents: @[ event ]];
    NSString *got = [view->commands componentsJoinedByString: @" "];
    if (![got isEqualToString: expected]) {
        fprintf(stderr, "FAIL: U+%04X flags 0x%lx sends '%s', expected '%s'\n", c, (unsigned long) flags,
                got.UTF8String, expected.UTF8String);
        failures++;
    }
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        LogView *view = [[LogView alloc] initWithFrame: NSZeroRect];
        view->commands = [NSMutableArray array];
        NSEventModifierFlags shift = NSEventModifierFlagShift, option = NSEventModifierFlagOption,
                             command = NSEventModifierFlagCommand, control = NSEventModifierFlagControl;

        expectCommands(view, NSLeftArrowFunctionKey, 123, option, @"moveWordLeft:");
        expectCommands(view, NSRightArrowFunctionKey, 124, option, @"moveWordRight:");
        expectCommands(view, NSLeftArrowFunctionKey, 123, option | shift, @"moveWordLeftAndModifySelection:");
        expectCommands(view, NSRightArrowFunctionKey, 124, command, @"moveToRightEndOfLine:");
        expectCommands(view, NSLeftArrowFunctionKey, 123, command | shift, @"moveToLeftEndOfLineAndModifySelection:");
        expectCommands(view, NSUpArrowFunctionKey, 126, option, @"moveBackward: moveToBeginningOfParagraph:");
        expectCommands(view, NSDownArrowFunctionKey, 125, option, @"moveForward: moveToEndOfParagraph:");
        expectCommands(view, NSUpArrowFunctionKey, 126, command, @"moveToBeginningOfDocument:");
        expectCommands(view, NSDownArrowFunctionKey, 125, command | shift, @"moveToEndOfDocumentAndModifySelection:");
        expectCommands(view, NSDeleteFunctionKey, 117, option, @"deleteWordForward:");
        expectCommands(view, NSHomeFunctionKey, 115, 0, @"scrollToBeginningOfDocument:");
        expectCommands(view, NSEndFunctionKey, 119, 0, @"scrollToEndOfDocument:");
        expectCommands(view, NSEndFunctionKey, 119, shift, @"moveToEndOfDocumentAndModifySelection:");
        expectCommands(view, NSPageUpFunctionKey, 116, 0, @"scrollPageUp:");
        expectCommands(view, NSPageDownFunctionKey, 121, option, @"pageDown:");
        expectCommands(view, NSDeleteCharacter, 51, 0, @"deleteBackward:");
        expectCommands(view, NSDeleteCharacter, 51, shift, @"deleteBackward:");
        expectCommands(view, NSDeleteCharacter, 51, option, @"deleteWordBackward:");
        expectCommands(view, NSDeleteCharacter, 51, option | shift, @"deleteWordBackward:");
        expectCommands(view, NSDeleteCharacter, 51, command, @"deleteToBeginningOfLine:");
        expectCommands(view, NSCarriageReturnCharacter, 36, 0, @"insertNewline:");
        expectCommands(view, NSCarriageReturnCharacter, 36, shift, @"insertNewline:");
        expectCommands(view, NSCarriageReturnCharacter, 36, option, @"insertNewlineIgnoringFieldEditor:");
        expectCommands(view, NSCarriageReturnCharacter, 36, option | shift, @"insertNewlineIgnoringFieldEditor:");
        expectCommands(view, NSEnterCharacter, 76, NSEventModifierFlagNumericPad, @"insertNewline:");
        expectCommands(view, NSEnterCharacter, 76, NSEventModifierFlagNumericPad | option, @"insertNewlineIgnoringFieldEditor:");
        expectCommands(view, NSTabCharacter, 48, option, @"insertTabIgnoringFieldEditor:");
        expectCommands(view, NSTabCharacter, 48, option | shift, @"insertTabIgnoringFieldEditor:");
        expectCommands(view, 0x1b, 53, shift, @"cancelOperation:");
        expectCommands(view, 0x1b, 53, option, @"complete:");
        expectCommands(view, 0x1b, 53, option | shift, @"complete:");
        /* The character a letter gives with Control held, and the letter itself, are both this key. */
        const struct { char letter; unsigned short code; NSString *expected; } emacs[] = {
            { 'b', 11, @"moveBackward:" }, { 'd', 2, @"deleteForward:" }, { 'e', 14, @"moveToEndOfParagraph:" },
            { 'f', 3, @"moveForward:" }, { 'h', 4, @"deleteBackward:" }, { 'k', 40, @"deleteToEndOfParagraph:" },
            { 'n', 45, @"moveDown:" }, { 'p', 35, @"moveUp:" }, { 't', 17, @"transpose:" },
        };
        for (size_t i = 0; i < sizeof(emacs) / sizeof(*emacs); i++)
            expectCommands(view, emacs[i].letter, emacs[i].code, control, emacs[i].expected);

        NSTextView *text = [[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, 400, 100)];
        text.string = @"one two three";
        text.selectedRange = NSMakeRange(0, 0);
        [text doCommandBySelector: @selector(moveToRightEndOfLine:)];
        if (text.selectedRange.location != 13) { fprintf(stderr, "FAIL: right end of line\n"); failures++; }
        [text doCommandBySelector: @selector(moveWordLeft:)];
        if (text.selectedRange.location != 8) { fprintf(stderr, "FAIL: word left\n"); failures++; }
        [text doCommandBySelector: @selector(moveToLeftEndOfLineAndModifySelection:)];
        if (!NSEqualRanges(text.selectedRange, NSMakeRange(0, 8))) { fprintf(stderr, "FAIL: select to left end\n"); failures++; }
    }
    printf("standard key bindings: %s\n", failures ? "FAIL" : "PASS");
    return failures ? 1 : 0;
}
