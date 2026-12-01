#import <AppKit/NSSwitch.h>

@implementation NSSwitch

// Operated at once: the click that activates the window is delivered to it
// (see -[NSWindow sendEvent:]).
- (BOOL) acceptsFirstMouse: (NSEvent *) event {
    return YES;
}

// The size of a regular switch on macOS.
- (NSSize) intrinsicContentSize {
    return NSMakeSize(38, 22);
}

- (BOOL) isOpaque {
    return NO;
}

- (void) drawRect: (NSRect) rect {
    NSRect bounds = [self bounds];
    CGFloat height = MIN(NSHeight(bounds), 22);
    NSRect track = NSMakeRect(NSMinX(bounds), NSMidY(bounds) - height / 2, NSWidth(bounds), height);
    BOOL on = _state != NSControlStateValueOff;
    NSColor *fill = on ? [NSColor controlAccentColor] : [NSColor colorWithCalibratedWhite: 0.78 alpha: 1];
    if (![self isEnabled])
        fill = [fill colorWithAlphaComponent: 0.5];
    [fill setFill];
    [[NSBezierPath bezierPathWithRoundedRect: track xRadius: height / 2 yRadius: height / 2] fill];

    CGFloat knobSize = height - 4;
    CGFloat knobX = on ? NSMaxX(track) - 2 - knobSize : NSMinX(track) + 2;
    [[NSColor whiteColor] setFill];
    [[NSBezierPath bezierPathWithOvalInRect: NSMakeRect(knobX, track.origin.y + 2, knobSize, knobSize)] fill];
}

// A click toggles the switch and sends the action, as a click on a checkbox does.
- (void) mouseDown: (NSEvent *) event {
    if (![self isEnabled])
        return;
    [self setState: _state == NSControlStateValueOff ? NSControlStateValueOn : NSControlStateValueOff];
    [self sendAction: [self action] to: [self target]];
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
