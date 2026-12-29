// CFLAGS: -framework Foundation -framework AppKit -framework Carbon -framework ApplicationServices
// Copyright (C) 2026 Lubos Dolezel
//
// Carbon hot keys delivered by the xdg-desktop-portal GlobalShortcuts interface. The host-side
// fake portal binds only the first of the two registrations, sends a stray Deactivated before any
// press, then sends Activated twice and Deactivated twice. The documented Carbon contract still
// applies:
//   - one kEventHotKeyPressed and one kEventHotKeyReleased per activation;
//   - the EventHotKeyID is the one given at registration;
//   - duplicate and unmatched deactivations are ignored.
// With arguments, [window] EXPECTED KEY:MODIFIERS..., it registers these hot keys instead, numbered from 1,
// and expects the tokens in EXPECTED. With window it shows a window that gets the keyboard, and stays to the
// end of the time, for tokens that must not come.
//
// The program prints READY once the registrations are in place, then the tokens it saw and
// ALL PASSED or FAILED n. It needs no keyboard focus: run.py drives the portal from the bus.
#import <AppKit/AppKit.h>
#import <Carbon/Carbon.h>
#include <stdio.h>

static NSMutableArray<NSString *> *events;
static NSUInteger wanted = 2;
static BOOL quit;
static int failures;

static void expect(BOOL ok, NSString *what) {
    printf("%s %s\n", ok ? "PASS" : "FAIL", [what UTF8String]);
    if (!ok)
        failures++;
}

static OSStatus hotKeyHandler(EventHandlerCallRef next, EventRef event, void *userData) {
    EventHotKeyID identifier;
    if (GetEventParameter(event, kEventParamDirectObject, typeEventHotKeyID, NULL, sizeof(identifier), NULL,
                          &identifier) != noErr)
        return eventNotHandledErr;
    if (identifier.signature != 'hkpg') {
        [events addObject: @"badsignature"];
        return eventNotHandledErr;
    }
    [events addObject: [NSString stringWithFormat: @"%c%u", GetEventKind(event) == kEventHotKeyPressed ? 'P' : 'R',
                                               (unsigned) identifier.id]];
    if ([events count] == wanted)
        quit = YES;
    return noErr;
}

int main(int argc, char **argv) {
    @autoreleasepool {
        BOOL showsWindow = argc > 1 && strcmp(argv[1], "window") == 0;
        argc -= showsWindow;
        argv += showsWindow;
        const char *defaults[] = {"P1 R1", "0:4096", "0:4608"}; // Control+A, Control+Shift+A
        const char **arguments = argc > 1 ? (const char **) argv + 1 : defaults;
        int count = argc > 1 ? argc - 2 : 2;
        EventHotKeyRef hotKeys[count];
        NSString *expected = [NSString stringWithUTF8String: arguments[0]];
        wanted = [[expected componentsSeparatedByString: @" "] count];
        if (showsWindow)
            wanted = NSUIntegerMax;
        events = [NSMutableArray new];
        NSApplication *app = [NSApplication sharedApplication];
        [app setActivationPolicy: NSApplicationActivationPolicyRegular];

        EventTypeSpec specs[2] = {{kEventClassKeyboard, kEventHotKeyPressed},
                                  {kEventClassKeyboard, kEventHotKeyReleased}};
        EventHandlerRef handler = NULL;
        expect(InstallEventHandler(GetApplicationEventTarget(), hotKeyHandler, 2, specs, NULL, &handler) == noErr,
               @"the hot key handler is installed");

        EventTargetRef target = GetApplicationEventTarget();
        for (int i = 0; i < count; i++) {
            unsigned key = 0, modifiers = 0;
            sscanf(arguments[i + 1], "%u:%u", &key, &modifiers);
            expect(RegisterEventHotKey(key, modifiers, (EventHotKeyID){'hkpg', i + 1}, target, 0, &hotKeys[i]) == noErr,
                   [NSString stringWithFormat: @"%s registers", arguments[i + 1]]);
        }
        [app finishLaunching];
        if (showsWindow) {
            NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 300, 200)
                                                           styleMask: NSWindowStyleMaskTitled
                                                             backing: NSBackingStoreBuffered
                                                               defer: NO];
            [app activateIgnoringOtherApps: YES];
            [window makeKeyAndOrderFront: nil];
        }

        printf("READY\n");
        fflush(stdout);

        NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: argc > 1 ? 12 : 30];
        while (!quit && [deadline timeIntervalSinceNow] > 0) {
            NSEvent *event = [app nextEventMatchingMask: NSEventMaskAny
                                              untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.2]
                                                 inMode: NSDefaultRunLoopMode
                                                dequeue: YES];
            if (event != nil)
                [app sendEvent: event];
        }

        NSString *seen = [events componentsJoinedByString: @" "];
        printf("seen: %s\n", [seen UTF8String]);
        printf("expected: %s\n", [expected UTF8String]);
        expect([seen isEqualToString: expected],
               @"the portal's activation produces one Carbon press and one release");

        for (int i = 0; i < count; i++)
            expect(UnregisterEventHotKey(hotKeys[i]) == noErr, @"the hot key unregisters");
        RemoveEventHandler(handler);
    }
    printf(failures ? "FAILED %d\n" : "ALL PASSED\n", failures);
    return failures != 0;
}
