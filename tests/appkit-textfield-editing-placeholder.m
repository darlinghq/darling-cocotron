/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * An empty text field shows its placeholder while it is being edited, as it does when it is not:
 * the field editor that covers the field draws it until text is typed. The field editor is shared,
 * so a field without a placeholder edited next shows none. Black-box observation on macOS 10.14.4:
 * an empty field being edited draws its placeholder (several hundred dark pixels in its text area),
 * the same field without a placeholder draws nothing; typing removes it and deleting the text brings
 * it back. This test passes there.
 *
 * Needs a display (X11 or Wayland).
 */
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expect(BOOL ok, const char *label, int value)
{
    printf("%s: %s (%d)\n", ok ? "PASS" : "FAIL", label, value);
    if (!ok)
        failures++;
}

static void spin(double seconds)
{
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: seconds]];
}

// Dark pixels inside the field, away from its bezel.
static int darkPixels(NSView *view)
{
    NSBitmapImageRep *rep = [view bitmapImageRepForCachingDisplayInRect: [view bounds]];
    [view cacheDisplayInRect: [view bounds] toBitmapImageRep: rep];
    int count = 0;
    for (NSInteger y = 4; y < [rep pixelsHigh] - 4; y++)
        for (NSInteger x = 4; x < [rep pixelsWide] - 4; x++) {
            NSColor *c = [[rep colorAtX: x y: y] colorUsingColorSpace: [NSColorSpace genericRGBColorSpace]];
            if ([c redComponent] < 0.97 && [c alphaComponent] > 0.5)
                count++;
        }
    return count;
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(200, 200, 300, 130)
                                                       styleMask: NSWindowStyleMaskTitled
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        NSTextField *field = [[NSTextField alloc] initWithFrame: NSMakeRect(20, 90, 260, 24)];
        [field setPlaceholderString: @"Enter your email"];
        NSTextField *plain = [[NSTextField alloc] initWithFrame: NSMakeRect(20, 50, 260, 24)];
        NSTextField *other = [[NSTextField alloc] initWithFrame: NSMakeRect(20, 10, 260, 24)];
        [[window contentView] addSubview: field];
        [[window contentView] addSubview: plain];
        [[window contentView] addSubview: other];
        [window makeKeyAndOrderFront: nil];
        [window makeFirstResponder: other];
        spin(0.5);

        // Not checked: macOS 10.14.4 renders the placeholder of a field that is not edited on screen
        // but leaves it out of -cacheDisplayInRect:toBitmapImageRep:.
        printf("INFO: dark pixels of the field while it is not edited: %d\n", darkPixels(field));

        [window makeFirstResponder: field];
        spin(0.5);
        int editing = darkPixels(field);
        expect([field currentEditor] != nil, "the field is being edited", [field currentEditor] != nil);
        expect(editing > 0, "an empty field being edited shows its placeholder", editing);

        NSTextView *editor = (NSTextView *) [field currentEditor];
        [editor insertText: @"." replacementRange: [editor selectedRange]];
        spin(0.3);
        int typed = darkPixels(field);
        expect(typed < editing, "the placeholder goes when text is typed", typed);
        [editor setSelectedRange: NSMakeRange(0, [[editor string] length])];
        [editor delete: nil];
        spin(0.3);
        int cleared = darkPixels(field);
        expect(cleared > 0, "the placeholder comes back when the text is deleted", cleared);

        [window makeFirstResponder: plain];
        spin(0.5);
        int plainEditing = darkPixels(plain);
        expect([plain currentEditor] != nil && plainEditing == 0,
              "a field without a placeholder edited next shows none", plainEditing);

        [window makeFirstResponder: field];
        spin(0.3);
        [field setPlaceholderString: nil];
        [window makeFirstResponder: other];
        [window makeFirstResponder: field];
        spin(0.5);
        int removed = darkPixels(field);
        expect(removed == 0, "an edited field without a placeholder any more shows none", removed);

        [window close];
        printf("%s\n", failures ? "FAIL" : "PASS");
    }
    return failures ? 1 : 0;
}
