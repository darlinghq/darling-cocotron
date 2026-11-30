// Copyright (C) 2026 Lubos Dolezel
//
// A click on an image view that is not editable and sends no action goes to the next responder, so an
// image inside a custom button is a click on that button. GoPro Player's close button (the x of its tips)
// is a view whose only content is an image view and which handles -mouseDown: and -mouseUp: itself;
// the image view took the press for itself and tracked it until the release, and the button never saw
// either.
// Not yet measured on macOS: the expected values follow from that application working there, and from
// a click on an image in a table cell selecting the row.
// Build: clang -framework AppKit appkit-image-view-forwards-mouse.m (no ARC)
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

@interface ClickCounter : NSView {
    int downs, ups;
}
- (int) downs;
- (int) ups;
@end

@implementation ClickCounter
- (void) mouseDown: (NSEvent *) event { downs++; }
- (void) mouseUp: (NSEvent *) event { ups++; }
- (int) downs { return downs; }
- (int) ups { return ups; }
@end

static NSEvent *mouse(NSEventType type, NSWindow *window) {
    return [NSEvent mouseEventWithType: type location: NSMakePoint(50, 50) modifierFlags: 0
                             timestamp: [NSDate timeIntervalSinceReferenceDate] windowNumber: [window windowNumber]
                               context: nil eventNumber: 1 clickCount: 1 pressure: 1];
}

// Presses and releases at the centre of an image view inside a counter. The release is also queued, so that an
// image view that tracks the press for itself finds it, and the press does not wait for one.
static ClickCounter *click(void) {
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 200, 200)
                                                   styleMask: NSWindowStyleMaskBorderless
                                                     backing: NSBackingStoreBuffered defer: NO];
    ClickCounter *counter = [[[ClickCounter alloc] initWithFrame: NSMakeRect(30, 30, 40, 40)] autorelease];
    NSImageView *image = [[[NSImageView alloc] initWithFrame: NSMakeRect(0, 0, 40, 40)] autorelease];

    [[window contentView] addSubview: counter];
    [counter addSubview: image];
    [NSApp postEvent: mouse(NSEventTypeLeftMouseUp, window) atStart: NO];
    [window sendEvent: mouse(NSEventTypeLeftMouseDown, window)];
    [window sendEvent: mouse(NSEventTypeLeftMouseUp, window)];
    return counter;
}

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    [NSApplication sharedApplication];

    ClickCounter *plain = click();
    CHECK([plain downs] == 1 && [plain ups] == 1);

    if (failures == 0)
        printf("PASS appkit-image-view-forwards-mouse\n");
    [pool release];
    return failures != 0;
}
