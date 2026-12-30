/*
 Copyright (C) 2026 Darling contributors

 Licensed under the MIT license, the same as the rest of this project.
*/
// A question about the state of the keys or buttons is answered from what the compositor has sent so far. The program can
// ask it in the middle of anything, so nothing of the program may run inside the question: neither its text input client
// for what an input method says, nor its display reconfiguration callbacks. Both run when the run loop turns again.
// Driven by appkit-wayland-state-query-callbacks.sh. Prints PASS or FAIL lines, then ALL PASSED or FAILED n, or SKIP.
#import <AppKit/AppKit.h>
#include <ApplicationServices/ApplicationServices.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static BOOL asking;
static int textInside, textOutside, displayInside, displayOutside;
static NSMutableString *text;

@interface TextView : NSView <NSTextInputClient>
@end

@implementation TextView
- (BOOL) acceptsFirstResponder { return YES; }
- (void) count { asking ? textInside++ : textOutside++; }
- (void) insertText: (id) string replacementRange: (NSRange) range { [self count]; [text appendString: string]; }
- (void) setMarkedText: (id) string selectedRange: (NSRange) selected replacementRange: (NSRange) range { [self count]; }
- (void) unmarkText { [self count]; }
- (NSRange) selectedRange { return NSMakeRange([text length], 0); }
- (NSRange) markedRange { return NSMakeRange(NSNotFound, 0); }
- (BOOL) hasMarkedText { return NO; }
- (NSAttributedString *) attributedSubstringForProposedRange: (NSRange) range actualRange: (NSRangePointer) actual { return nil; }
- (NSArray *) validAttributesForMarkedText { return [NSArray array]; }
- (NSRect) firstRectForCharacterRange: (NSRange) range actualRange: (NSRangePointer) actual { return NSZeroRect; }
- (NSUInteger) characterIndexForPoint: (NSPoint) point { return NSNotFound; }
- (void) doCommandBySelector: (SEL) selector {}
@end

static void displayChanged(CGDirectDisplayID display, CGDisplayChangeSummaryFlags flags, void *info) {
    asking ? displayInside++ : displayOutside++;
}

static int failures;
static void expect(BOOL ok, const char *what) {
    printf("%s %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok)
        failures++;
}

static void turn(NSTimeInterval seconds) {
    [NSApp nextEventMatchingMask: NSEventMaskAny
                       untilDate: [NSDate dateWithTimeIntervalSinceNow: seconds]
                          inMode: NSDefaultRunLoopMode
                         dequeue: YES];
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    @autoreleasepool {
        const char *backend = getenv("DARLING_APPKIT_BACKEND");
        if (backend == NULL || strcasecmp(backend, "wayland") != 0 || getenv("WAYLAND_DISPLAY") == NULL) {
            printf("SKIP: needs DARLING_APPKIT_BACKEND=wayland and WAYLAND_DISPLAY\n");
            return 0;
        }
        text = [NSMutableString new];
        [NSApplication sharedApplication];
        CGDisplayRegisterReconfigurationCallback(displayChanged, NULL);
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 300, 200)
                                                       styleMask: NSWindowStyleMaskTitled
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        TextView *view = [[TextView alloc] initWithFrame: NSMakeRect(0, 0, 300, 200)];
        [window setContentView: view];
        [window makeKeyAndOrderFront: nil];
        [window makeFirstResponder: view];
        [NSApp activateIgnoringOtherApps: YES];
        printf("READY\n");

        // Nearly all of the time goes to the questions, so that most events are read in one.
        NSDate *until = [NSDate dateWithTimeIntervalSinceNow: 12];
        while ([until timeIntervalSinceNow] > 0) {
            @autoreleasepool {
                asking = YES;
                for (int i = 0; i < 50; i++) {
                    [NSEvent modifierFlags];
                    usleep(2000);
                }
                asking = NO;
                turn(0.001);
            }
        }
        printf("text %d inside, %d outside; displays %d inside, %d outside; inserted \"%s\"\n", textInside, textOutside,
               displayInside, displayOutside, [text UTF8String]);
        expect(textInside == 0, "nothing is inserted or composed inside a question");
        expect(textOutside > 0, "text arrives when the run loop turns");
        expect(displayInside == 0, "no display callback runs inside a question");
        expect(displayOutside > 0, "display callbacks run when the run loop turns");
        // What the input method of wayland-input-method/ commits, in its order.
        expect([text isEqualToString: @"\u304b\U00020bb7\U0001f600\u00fc"], "the committed text is complete and in order");
    }
    printf(failures == 0 ? "ALL PASSED\n" : "FAILED %d\n", failures);
    return failures != 0;
}
