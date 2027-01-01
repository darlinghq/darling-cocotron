// Copyright (C) 2026 Darling developers
//
// NSSearchField: the cancel button and Escape both clear the field the same way.
// - clicking the cancel button of a field with text empties it and posts
//   NSControlTextDidChangeNotification once; a click elsewhere in the field does neither, and neither
//   does a click on the place of the cancel button while the field is empty;
// - Escape (cancelOperation:) in the field editor of a field with text does the same;
// - Escape in an empty field gives up first responder;
// - the field's own action and target are sent when it has an action, as when the user empties it;
// - NSApplication, NSPopUpView and NSComboBoxView answer cancelOperation: (Escape is bound to it), so
//   Escape still dismisses popups, combo boxes and modal sessions.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

#define CHECK(cond) do { if (!(cond)) { printf("FAIL %d: %s\n", __LINE__, #cond); failures++; } } while (0)

@interface ActionCounter : NSObject
{
	int _count;
}
@property int count;
- (void) fired: (id) sender;
@end

@implementation ActionCounter
@synthesize count = _count;
- (void) fired: (id) sender {
    self.count++;
}
@end

static NSEvent *mouseUp(NSWindow *win, NSView *view, NSPoint inView, NSInteger number) {
    return [NSEvent mouseEventWithType: NSEventTypeLeftMouseUp
                              location: [view convertPoint: inView toView: nil]
                         modifierFlags: 0
                             timestamp: 0
                          windowNumber: [win windowNumber]
                               context: nil
                           eventNumber: number
                            clickCount: 1
                              pressure: 1.0];
}

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];

    NSWindow *win = [[[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 200, 40)
                                                 styleMask: NSWindowStyleMaskBorderless
                                                   backing: NSBackingStoreBuffered
                                                     defer: NO] autorelease];
    NSSearchField *field = [[[NSSearchField alloc] initWithFrame: NSMakeRect(0, 0, 180, 24)] autorelease];
    [[win contentView] addSubview: field];

    __block int changes = 0;
    id observer = [[NSNotificationCenter defaultCenter] addObserverForName: NSControlTextDidChangeNotification
                                                                    object: field
                                                                     queue: nil
                                                                usingBlock: ^(NSNotification *n) { changes++; }];

    // a click in the text area does not clear
    [field setStringValue: @"query"];
    [[field cell] trackMouse: mouseUp(win, field, NSMakePoint(40, 12), 1) inRect: [field bounds] ofView: field untilMouseUp: NO];
    CHECK([[field stringValue] isEqualToString: @"query"]);
    CHECK(changes == 0);

    // a click on the cancel button clears and notifies once
    NSRect cancel = [[field cell] cancelButtonRectForBounds: [field bounds]];
    [[field cell] trackMouse: mouseUp(win, field, NSMakePoint(NSMidX(cancel), NSMidY(cancel)), 2)
                      inRect: [field bounds]
                      ofView: field
                untilMouseUp: NO];
    CHECK([[field stringValue] length] == 0);
    CHECK(changes == 1);

    // a click where the cancel button would be does nothing while the field is empty (the button is not
    // drawn): no notification and no action either
    ActionCounter *counter = [[[ActionCounter alloc] init] autorelease];
    [field setTarget: counter];
    [field setAction: @selector(fired:)];
    [[field cell] trackMouse: mouseUp(win, field, NSMakePoint(NSMidX(cancel), NSMidY(cancel)), 4)
                      inRect: [field bounds]
                      ofView: field
                untilMouseUp: NO];
    CHECK(changes == 1);
    CHECK(counter.count == 0);
    [field setTarget: nil];
    [field setAction: NULL];

    // Escape in the field editor does the same
    [field setStringValue: @"esc"];
    [win makeFirstResponder: nil];
    [win makeFirstResponder: field];
    CHECK([field currentEditor] != nil);
    NSEvent *escape = [NSEvent keyEventWithType: NSEventTypeKeyDown
                                       location: NSZeroPoint
                                  modifierFlags: 0
                                      timestamp: 0
                                   windowNumber: [win windowNumber]
                                        context: nil
                                     characters: @"\x1b"
                    charactersIgnoringModifiers: @"\x1b"
                                      isARepeat: NO
                                        keyCode: 53];
    [[field currentEditor] interpretKeyEvents: @[escape]];
    CHECK([[field stringValue] length] == 0);
    CHECK(changes == 2);

    // Escape in an empty field resigns first responder
    [win makeFirstResponder: nil];
    [win makeFirstResponder: field];
    CHECK([field currentEditor] != nil);
    [[field currentEditor] interpretKeyEvents: @[escape]];
    CHECK([win firstResponder] != field && [win firstResponder] != [field currentEditor]);
    CHECK(changes == 2);

    // the field's action is sent
    [field setTarget: counter];
    [field setAction: @selector(fired:)];
    [field setStringValue: @"again"];
    [[field cell] trackMouse: mouseUp(win, field, NSMakePoint(NSMidX(cancel), NSMidY(cancel)), 3)
                      inRect: [field bounds]
                      ofView: field
                untilMouseUp: NO];
    CHECK(counter.count == 1);
    [[NSNotificationCenter defaultCenter] removeObserver: observer];

    // every class that handled the old cancel: binding still answers Escape
    NSString *handlers[] = {@"NSApplication", @"NSPopUpView", @"NSComboBoxView"};
    for (int i = 0; i < 3; i++) {
        Class c = NSClassFromString(handlers[i]);
        if (c != Nil)
            CHECK([c instancesRespondToSelector: @selector(cancelOperation:)]);
    }

    if (failures == 0)
        printf("PASS appkit-search-field-cancel\n");
    [pool release];
    return failures != 0;
}
