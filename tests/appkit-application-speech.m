// Copyright (C) 2026 Lubos Dolezel
// guest test: NSApplication answers -isSpeaking, -speakString: and -stopSpeaking:. Nothing is speaking
// while the application has not been asked to; stopping then does nothing.
// Observed on macOS 10.14.4 and 26.7.3: NSApp responds to all three selectors and -isSpeaking returns NO when nothing
// is speaking.
// Build: clang -framework AppKit appkit-application-speech.m
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(cond) do { if (!(cond)) { printf("FAIL line %d: %s\n", __LINE__, #cond); failures++; } } while (0)

@interface NSApplication (SpeechProbe)
- (BOOL) isSpeaking;
- (void) speakString: (NSString *) string;
- (void) stopSpeaking: (id) sender;
@end

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        CHECK([NSApp respondsToSelector: @selector(isSpeaking)]);
        CHECK([NSApp respondsToSelector: @selector(speakString:)]);
        CHECK([NSApp respondsToSelector: @selector(stopSpeaking:)]);
        CHECK(![NSApp isSpeaking]);
        [NSApp stopSpeaking: nil];
        CHECK(![NSApp isSpeaking]);
    }
    if (failures == 0)
        printf("PASS\n");
    return failures != 0;
}
