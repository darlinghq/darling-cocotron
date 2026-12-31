#import <AppKit/NSSwitch.h>
#import <AppKit/NSAccessibilityConstants.h>
#import <AppKit/NSApplication.h>
#import <AppKit/NSColor.h>
#import <AppKit/NSEvent.h>
#import <AppKit/NSGraphicsStyle.h>
#import <AppKit/NSWindow.h>

// Compact layout remains 38 x 22 points (observed on macOS 26.7.3 for an application linked against the macOS 10.15 SDK),
// with a 38 x 21 track centered inside it. Drawing delegates to NSGraphicsStyle (-drawSwitchInRect:on:enabled:active:flipped:).
static const CGFloat NSSwitchWidth = 38, NSSwitchTrackHeight = 21, NSSwitchIntrinsicHeight = 22;

@implementation NSSwitch

// See -[NSControl canBecomeKeyView].
- (BOOL) _tabsOnlyWithFullKeyboardAccess {
    return YES;
}

// Operated at once: the click that activates the window is delivered to it
// (see -[NSWindow sendEvent:]).
- (BOOL) acceptsFirstMouse: (NSEvent *) event {
    return YES;
}

- (NSSize) intrinsicContentSize {
    return NSMakeSize(NSSwitchWidth, NSSwitchIntrinsicHeight);
}

- (BOOL) isOpaque {
    return NO;
}

// The track is centered in the bounds and only it responds to the mouse.
- (NSRect) _trackRect {
    NSRect bounds = [self bounds];
    CGFloat width = MIN(NSWidth(bounds), NSSwitchWidth), height = MIN(NSHeight(bounds), NSSwitchTrackHeight);
    return NSMakeRect(floor(NSMidX(bounds) - width / 2), ceil(NSMidY(bounds) - height / 2), width, height);
}

- (void) drawRect: (NSRect) rect {
    BOOL active = [self window] == nil || [[self window] isKeyWindow];
    [[self graphicsStyle] drawSwitchInRect: [self _trackRect]
                                        on: _state != NSControlStateValueOff
                                   enabled: [self isEnabled]
                                    active: active
                                   flipped: [self isFlipped]];
}

- (void) _toggle {
    [self setState: _state == NSControlStateValueOff ? NSControlStateValueOn : NSControlStateValueOff];
    [self sendAction: [self action] to: [self target]];
}

// A press on the track followed by a release on it toggles the switch and sends the action, as for a checkbox: nothing changes on the
// press, and a release away from the track (observed on macOS 26.7.3) does nothing.
- (void) mouseDown: (NSEvent *) event {
    if (![self isEnabled])
        return;
    if (!NSMouseInRect([self convertPoint: [event locationInWindow] fromView: nil], [self _trackRect], [self isFlipped]))
        return;
    NSWindow *window = [self window];
    if (window == nil)
        return;

    while ([event type] != NSLeftMouseUp) {
        event = [window nextEventMatchingMask: NSLeftMouseUpMask | NSLeftMouseDraggedMask];
        if (event == nil)
            return;
    }
    if (NSMouseInRect([self convertPoint: [event locationInWindow] fromView: nil], [self _trackRect], [self isFlipped]))
        [self _toggle];
}

- (void) performClick: (id) sender {
    if ([self isEnabled])
        [self _toggle];
}

// A space bar press on the focused switch is a click.
- (void) keyDown: (NSEvent *) event {
    if ([[event charactersIgnoringModifiers] isEqualToString: @" "])
        [self performClick: nil];
    else
        [super keyDown: event];
}

// The switch has no cell, which is where NSControl keeps its target, its action and whether it is enabled.
- (BOOL) isEnabled {
    return !_disabled;
}

- (void) setEnabled: (BOOL) enabled {
    if (_disabled != !enabled) {
        _disabled = !enabled;
        [self setNeedsDisplay: YES];
    }
}

- (id) target {
    return _target;
}

- (void) setTarget: (id) target {
    _target = target;
}

- (SEL) action {
    return _action;
}

- (void) setAction: (SEL) action {
    _action = action;
}

- (NSControlStateValue) state {
    return _state;
}

- (void) setState: (NSControlStateValue) state {
    if (state == _state)
        return;
    _state = state;
    [self setNeedsDisplay: YES];
}

// Observed on macOS 26.7.3: a button with the switch subrole, whose value is the number 0 for off and 1 for on and for mixed.
- (NSAccessibilityRole) accessibilityRole {
    return NSAccessibilityButtonRole;
}

- (NSAccessibilitySubrole) accessibilitySubrole {
    return NSAccessibilitySwitchSubrole;
}

- (id) accessibilityValue {
    return [NSNumber numberWithInteger: _state == NSControlStateValueOff ? 0 : 1];
}

- (BOOL) accessibilityPerformPress {
    if (![self isEnabled])
        return NO;
    [self performClick: nil];
    return YES;
}

// Everything else on NSSwitch is still unimplemented; keep the logging stub so
// an unknown selector reports itself instead of raising.
- (NSMethodSignature *)methodSignatureForSelector:(SEL)aSelector
{
    // Only a selector the switch does not implement gets the stub signature: a message sent through -animator
    // (NSAnimatorProxy) is built from this signature, and one without the argument turns -setState: into a call
    // with a garbage state.
    NSMethodSignature *signature = [super methodSignatureForSelector: aSelector];
    return signature != nil ? signature : [NSMethodSignature signatureWithObjCTypes: "v@:"];
}

- (void)forwardInvocation:(NSInvocation *)anInvocation
{
    NSLog(@"Stub called: %@ in %@", NSStringFromSelector([anInvocation selector]), [self class]);
}

@end
