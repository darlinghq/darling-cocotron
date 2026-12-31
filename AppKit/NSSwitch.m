#import <AppKit/NSSwitch.h>
#import <AppKit/NSAccessibilityConstants.h>
#import <AppKit/NSApplication.h>
#import <AppKit/NSBezierPath.h>
#import <AppKit/NSColor.h>
#import <AppKit/NSEvent.h>
#import <AppKit/NSWindow.h>

// The look of a regular switch (observed on macOS 26.7.3 for an application linked against the macOS 10.15 SDK, where it is 38 x 22
// points): a 38 x 21 track, the accent color when on and 10 percent black when off, with a white knob 2 points smaller than the track
// 1 point in from its end; everything at half opacity when disabled. The knob's shadow is not drawn.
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
    NSRect track = [self _trackRect];
    BOOL on = _state != NSControlStateValueOff;
    CGFloat alpha = [self isEnabled] ? 1 : 0.5;
    NSColor *fill = on ? [[NSColor controlAccentColor] colorUsingColorSpaceName: NSCalibratedRGBColorSpace]
                       : [NSColor colorWithCalibratedWhite: 0 alpha: 0.1];
    [[fill colorWithAlphaComponent: [fill alphaComponent] * alpha] setFill];
    [[NSBezierPath bezierPathWithRoundedRect: track xRadius: NSHeight(track) / 2 yRadius: NSHeight(track) / 2] fill];

    CGFloat knobSize = NSHeight(track) - 2;
    CGFloat knobX = on ? NSMaxX(track) - 1 - knobSize : NSMinX(track) + 1;
    [[NSColor colorWithCalibratedWhite: 1 alpha: alpha] setFill];
    [[NSBezierPath bezierPathWithOvalInRect: NSMakeRect(knobX, track.origin.y + 1, knobSize, knobSize)] fill];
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
