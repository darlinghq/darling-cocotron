// Copyright (C) 2026 Darling contributors
//
// Changes of the modifiers that a program posts pass its event tap once, also when the window system reports them twice to
// the process that has the keyboard. With an input method, KWin sends the modifiers to a window before the key that
// changes them: Darling makes a change without a key (key code 0xFFFF) of the first and one with the key of the second.
//
// The test starts itself again as the process that has the keyboard, which is given the changes by hand. No window of
// Darling may have the keyboard during the test, so that the window system reports nothing by itself.
//
// Build: clang -arch x86_64 -framework AppKit -framework Carbon -o appkit-event-tap-posted-modifiers appkit-event-tap-posted-modifiers.m
#import <AppKit/AppKit.h>
#import <Carbon/Carbon.h>
#include <mach-o/dyld.h>
#include <stdio.h>

extern void _CGSEventStreamPost(CGEventRef event); // an event of the window system

static NSMutableString *tapped;
static int failures;

static CGEventRef change(CGKeyCode key, CGEventFlags flags) {
    CGEventRef event = CGEventCreateKeyboardEvent(NULL, key, flags != 0);
    CGEventSetType(event, kCGEventFlagsChanged);
    CGEventSetFlags(event, flags);
    return event;
}

// Each change as <key code><flags>, the flags S, C or -, with ! when the event is not a posted one
static CGEventRef tapCallback(CGEventTapProxy proxy, CGEventType type, CGEventRef event, void *info) {
    if (type == kCGEventFlagsChanged) {
        CGEventFlags flags = CGEventGetFlags(event);
        [tapped appendFormat: @"%d%s%s ", (int) CGEventGetIntegerValueField(event, kCGKeyboardEventKeycode),
                                flags & kCGEventFlagMaskShift ? "S" : flags & kCGEventFlagMaskControl ? "C" : "-",
                                CGEventGetIntegerValueField(event, kCGEventSourceUnixProcessID) == 0 ? "!" : ""];
    }
    return event;
}

// The process with the keyboard gets the changes, one line at a time: <key code> <S, C or -> ...
static int keyboard(void) {
    char line[256];
    [NSApplication sharedApplication];
    while (fgets(line, sizeof(line), stdin) != NULL) {
        int key, length;
        char flags;
        for (char *words = line; sscanf(words, "%d %c%n", &key, &flags, &length) == 2; words += length) {
            CGEventRef event = change(key, flags == 'S' ? kCGEventFlagMaskShift : flags == 'C' ? kCGEventFlagMaskControl : 0);
            _CGSEventStreamPost(event);
            CFRelease(event);
        }
    }
    return 0;
}

// Whether the tap has got the change, or gets it in that time.
static BOOL arrives(NSString *last, double seconds) {
    CFAbsoluteTime end = CFAbsoluteTimeGetCurrent() + seconds;
    while ([tapped rangeOfString: last].length == 0 && CFAbsoluteTimeGetCurrent() < end)
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.01, true);
    return [tapped rangeOfString: last].length != 0;
}

// A last change, of a key that nobody posts and that is another one each time, shows that the others have been handled.
static BOOL deliver(FILE *other, const char *changes, double seconds) {
    static int key = 200;
    NSString *last = [NSString stringWithFormat: @"%d-! ", ++key];
    fprintf(other, "%s %d -\n", changes, key);
    fflush(other);
    BOOL handled = arrives(last, seconds);
    [tapped replaceOccurrencesOfString: last withString: @"" options: 0 range: NSMakeRange(0, [tapped length])];
    return handled;
}

static void expect(NSString *wanted, const char *what) {
    BOOL ok = [tapped isEqual: wanted];
    printf("%s %s (%s%s%s)\n", ok ? "PASS" : "FAIL", what, [tapped UTF8String], ok ? "" : ", not ", ok ? "" : [wanted UTF8String]);
    failures += !ok;
    [tapped setString: @""];
}

static void post(CGEventFlags flags) {
    CGEventRef event = change(kVK_Shift, flags);
    CGEventPost(kCGHIDEventTap, event);
    CFRelease(event);
}

int main(int argc, char **argv) {
    [NSAutoreleasePool new];
    if (argc > 1)
        return keyboard();
    setvbuf(stdout, NULL, _IONBF, 0);
    tapped = [NSMutableString new];
    CFMachPortRef tap = CGEventTapCreate(kCGSessionEventTap, kCGHeadInsertEventTap, kCGEventTapOptionListenOnly,
                                         CGEventMaskBit(kCGEventFlagsChanged), tapCallback, NULL);
    CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(NULL, tap, 0), kCFRunLoopCommonModes);

    // The other process runs before anything is posted: what the tap has seen is known for a second only.
    char path[4096], command[4200];
    uint32_t size = sizeof(path);
    _NSGetExecutablePath(path, &size);
    snprintf(command, sizeof(command), "'%s' keyboard", path);
    FILE *other = popen(command, "w");
    BOOL ready = NO;
    for (int i = 0; i < 200 && !ready; i++) // it is ready when it knows of the tap
        ready = deliver(other, "", 0.1);
    printf("%s the other process is ready\n", ready ? "PASS" : "FAIL");
    failures += !ready;
    deliver(other, "", 10);
    [tapped setString: @""];

    deliver(other, "65535 S 56 S 65535 - 56 -", 10);
    expect(@"65535S! 56S! 65535-! 56-! ", "changes that nobody posted");

    post(kCGEventFlagMaskShift);
    post(0);
    arrives(@"56- ", 10);
    expect(@"56S 56- ", "posted changes");
    deliver(other, "65535 S 56 S 65535 - 56 -", 10);
    expect(@"", "their return, each without the key and with it");

    post(kCGEventFlagMaskShift);
    post(0);
    arrives(@"56- ", 10);
    expect(@"56S 56- ", "posted once more");
    deliver(other, "65535 S 65535 - 56 S 56 - 65535 C 59 C 56 S", 10);
    expect(@"65535C! 59C! 56S! ", "other modifiers and another Shift");

    pclose(other);
    printf("DONE %d failed\n", failures);
    return failures != 0;
}
