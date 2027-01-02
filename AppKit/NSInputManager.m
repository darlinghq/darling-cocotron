#import <AppKit/NSInputManager.h>
#import <AppKit/NSInputServer.h>

@implementation NSInputManager

// Cocotron has no input method plug-ins.
+ (NSInputManager *) currentInputManager {
    return nil;
}

// Input sources are selected by the window system. There is no legacy
// input server to connect to or cycle through.
+ (void) cycleToNextInputLanguage: (id) sender {
}

+ (void) cycleToNextInputServerInLanguage: (id) sender {
}

- (instancetype) initWithName: (NSString *) name host: (NSString *) host {
    [self release];
    return nil;
}

- (NSImage *) image {
    return nil;
}

- (NSString *) language {
    return nil;
}

- (NSString *) localizedInputManagerName {
    return nil;
}

- (id) server {
    return nil;
}

- (BOOL) wantsToDelayTextChangeNotifications {
    return NO;
}

- (BOOL) wantsToInterpretAllKeystrokes {
    return NO;
}

- (void) markedTextAbandoned: (id) client {
}

- (void) markedTextSelectionChanged: (NSRange) newSelection client: (id) client {
}

// Without an input method there is none to give mouse events to.
- (BOOL) wantsToHandleMouseEvents {
    return NO;
}

- (BOOL) handleMouseEvent: (NSEvent *) event {
    return NO;
}

@end

@implementation NSInputServer

- (instancetype) initWithDelegate: (id) delegate name: (NSString *) name {
    // No legacy input server can be registered with the host input method.
    [self release];
    return nil;
}

@end
