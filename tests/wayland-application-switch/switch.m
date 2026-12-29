/*
 Copyright (C) 2026 Darling contributors

 Licensed under the MIT license, the same as the rest of this project.
*/
// The guest side of switch.py: an application with one window, in the given color, that says which keys it gets and does what
// the lines on the standard input say.
//   switch KIND RRGGBB X Y W H TAG    KIND: window, or panel (floating and nonactivating, in an accessory application)
//   ask HOW PID    asks for the application PID to come to the front, HOW: running (NSRunningApplication), cps, manager
//                  (the Process Manager), give (_CGSGiveFocusToProcess), frontmost (the accessibility attribute AXFrontmost)
//   key HOW PID    the same when the next key arrives, before it is handled
//   thread PID     the same with NSRunningApplication on another thread
//   state, pid
#import <AppKit/AppKit.h>
#import <ApplicationServices/ApplicationServices.h>
#include <dlfcn.h>
#include <pthread.h>

extern CFTypeRef AXUIElementCreateApplication(pid_t pid);
extern int32_t AXUIElementSetAttributeValue(CFTypeRef element, CFStringRef attribute, CFTypeRef value);

static NSWindow *window;
static char keyHow[20]; // what the next key asks for
static pid_t keyPid;
static void askAndSay(const char *how, pid_t pid);

@interface KeyView : NSView
@end
@implementation KeyView
- (BOOL) acceptsFirstResponder {
    return YES;
}
- (void) keyDown: (NSEvent *) event {
    if (keyHow[0] != 0) {
        askAndSay(keyHow, keyPid);
        keyHow[0] = 0;
    }
    puts("KEY");
    fflush(stdout);
}
@end

@interface KeyPanel : NSPanel
@end
@implementation KeyPanel
- (BOOL) canBecomeKeyWindow {
    return YES;
}
@end

static int ask(const char *how, pid_t pid) {
    if (strcmp(how, "running") == 0)
        return [[NSRunningApplication runningApplicationWithProcessIdentifier: pid]
                activateWithOptions: NSApplicationActivateIgnoringOtherApps];
    if (strcmp(how, "give") == 0) {
        void (*give)(pid_t) = dlsym(RTLD_DEFAULT, "_CGSGiveFocusToProcess");
        if (give != NULL)
            give(pid);
        return give != NULL ? 0 : -1;
    }
    if (strcmp(how, "frontmost") == 0) {
        CFTypeRef application = AXUIElementCreateApplication(pid);
        int error = AXUIElementSetAttributeValue(application, CFSTR("AXFrontmost"), kCFBooleanTrue);
        CFRelease(application);
        return error;
    }
    ProcessSerialNumber psn = {0, 0};
    OSStatus status = GetProcessForPID(pid, &psn);
    if (status != noErr)
        return status;
    if (strcmp(how, "manager") == 0)
        return SetFrontProcess(&psn);
    if (strcmp(how, "cps") != 0)
        return -2;
    int (*setFront)(ProcessSerialNumber *, uint32_t, uint32_t) = dlsym(RTLD_DEFAULT, "CPSSetFrontProcessWithOptions");
    return setFront != NULL ? setFront(&psn, 0, 0x200 /* made by the user */) : -1;
}

static void askAndSay(const char *how, pid_t pid) {
    CFAbsoluteTime start = CFAbsoluteTimeGetCurrent();
    int result = ask(how, pid);
    printf("ASKED %s %d %d\n", how, result, (int) ((CFAbsoluteTimeGetCurrent() - start) * 1000));
    fflush(stdout);
}

static void *askOnThread(void *pid) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    askAndSay("running", (pid_t) (intptr_t) pid);
    [pool release];
    return NULL;
}

@interface Commands : NSObject
@end
@implementation Commands
- (void) run: (NSString *) line {
    char how[20] = "";
    int pid = 0;
    if (sscanf([line UTF8String], "ask %19s %d", how, &pid) == 2) {
        askAndSay(how, pid);
    } else if (sscanf([line UTF8String], "key %19s %d", how, &pid) == 2) {
        keyPid = pid;
        strcpy(keyHow, how);
    } else if (sscanf([line UTF8String], "thread %d", &pid) == 1) {
        pthread_t thread;
        pthread_create(&thread, NULL, askOnThread, (void *) (intptr_t) pid);
        pthread_detach(thread);
    } else if ([line isEqual: @"state"]) {
        printf("STATE active %d key %d front %d\n", [NSApp isActive], [window isKeyWindow],
               [[[NSWorkspace sharedWorkspace] frontmostApplication] processIdentifier]);
    } else if ([line isEqual: @"pid"]) {
        printf("PID %d\n", getpid());
    }
    puts("DONE");
    fflush(stdout);
}
@end

static void *readCommands(void *commands) {
    for (char line[300]; fgets(line, sizeof(line), stdin) != NULL;) {
        NSAutoreleasePool *pool = [NSAutoreleasePool new];
        line[strcspn(line, "\n")] = 0;
        [(Commands *) commands performSelectorOnMainThread: @selector(run:)
                                                withObject: [NSString stringWithUTF8String: line]
                                             waitUntilDone: YES];
        [pool release];
    }
    return NULL;
}

int main(int argc, char **argv) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    if (argc < 7)
        return 2;
    BOOL panel = strcmp(argv[1], "panel") == 0;
    unsigned rgb = strtoul(argv[2], NULL, 16);
    [NSApplication sharedApplication];
    [NSApp setActivationPolicy: panel ? NSApplicationActivationPolicyAccessory : NSApplicationActivationPolicyRegular];
    window = [[panel ? [KeyPanel class] : [NSWindow class] alloc]
            initWithContentRect: NSMakeRect(atoi(argv[3]), atoi(argv[4]), atoi(argv[5]), atoi(argv[6]))
                      styleMask: panel ? NSWindowStyleMaskNonactivatingPanel : NSWindowStyleMaskTitled
                        backing: NSBackingStoreBuffered
                          defer: NO];
    if (panel) {
        [window setLevel: NSStatusWindowLevel];
        [window setHidesOnDeactivate: NO];
    }
    [window setTitle: [NSString stringWithUTF8String: argv[2]]];
    [window setBackgroundColor: [NSColor colorWithDeviceRed: (rgb >> 16) / 255.0 green: (rgb >> 8 & 255) / 255.0
                                                       blue: (rgb & 255) / 255.0 alpha: 1]];
    KeyView *view = [[[KeyView alloc] initWithFrame: NSZeroRect] autorelease];
    [window setContentView: view];
    [window makeFirstResponder: view];
    [window makeKeyAndOrderFront: nil];
    pthread_t thread;
    pthread_create(&thread, NULL, readCommands, [Commands new]);
    puts("READY");
    fflush(stdout);
    [NSApp run];
    [pool release];
    return 0;
}
