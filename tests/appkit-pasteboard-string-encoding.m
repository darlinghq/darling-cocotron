// CFLAGS: -framework AppKit -framework Foundation
/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * -[NSPasteboard setString:forType:] stores UTF-8 for every type, and the item reads it back.
 * Observed on macOS 15.8.3. Uses a private pasteboard; no window server needed.
 */
#import <AppKit/AppKit.h>
#include <stdio.h>

int main(void) {
    @autoreleasepool {
        NSString *types[] = {@"public.html", @"public.utf8-plain-text", @"public.utf16-plain-text", @"org.example.text"};
        NSString *text = @"a\u00e9";
        NSData *utf8 = [NSData dataWithBytes: "a\xc3\xa9" length: 3];
        NSPasteboard *pasteboard = [NSPasteboard pasteboardWithUniqueName];
        int failures = 0;

        for (int i = 0; i < 4; i++) {
            [pasteboard clearContents];
            [pasteboard declareTypes: [NSArray arrayWithObject: types[i]] owner: nil];
            BOOL stored = [pasteboard setString: text forType: types[i]];
            NSData *data = [pasteboard dataForType: types[i]];
            NSString *item = [[[pasteboard pasteboardItems] lastObject] stringForType: types[i]];
            BOOL ok = stored && [data isEqual: utf8] && [[pasteboard stringForType: types[i]] isEqual: text] && [item isEqual: text];

            printf("%s: %s: %s, item %s\n", ok ? "PASS" : "FAIL", [types[i] UTF8String], [[data description] UTF8String],
                item ? [item UTF8String] : "nil");
            failures += !ok;
        }
        [pasteboard releaseGlobally];
        return failures != 0;
    }
}
