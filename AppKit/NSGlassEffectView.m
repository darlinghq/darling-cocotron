/* Copyright (c) 2026 Darling Developers

Permission is hereby granted, free of charge, to any person obtaining a copy of
this software and associated documentation files (the "Software"), to deal in
the Software without restriction, including without limitation the rights to
use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of
the Software, and to permit persons to whom the Software is furnished to do so,
subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS
FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR
COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER
IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN
CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE. */

#import <AppKit/NSGlassEffectView.h>
#import <AppKit/NSBezierPath.h>
#import <AppKit/NSColor.h>
#import <AppKit/NSLayoutAnchor.h>
#import <AppKit/NSLayoutConstraint.h>
#import <AppKit/NSPrivateConstants.h>

// Puts the content view of a glass view into it. The content fills the glass from the next layout on, and the glass
// is at least as large as its content asks for. Like macOS, this leaves the content view with
// translatesAutoresizingMaskIntoConstraints off, also after it is taken out again.
static void embedContentView(NSView *glass, NSView *content) {
    [content setTranslatesAutoresizingMaskIntoConstraints: NO];
    [glass addSubview: content];
    [NSLayoutConstraint activateConstraints: [NSArray arrayWithObjects:
        [[content leadingAnchor] constraintEqualToAnchor: [glass leadingAnchor]],
        [[content trailingAnchor] constraintEqualToAnchor: [glass trailingAnchor]],
        [[content topAnchor] constraintEqualToAnchor: [glass topAnchor]],
        [[content bottomAnchor] constraintEqualToAnchor: [glass bottomAnchor]],
        nil]];
}

@implementation NSGlassEffectView

@synthesize contentView = _glassContentView;
@synthesize cornerRadius = _cornerRadius;
@synthesize style = _style;

- (void) setCornerRadius: (CGFloat) radius
{
    _cornerRadius = radius;
    [self setNeedsDisplay: YES];
}

- (void) setStyle: (NSGlassEffectViewStyle) style
{
    _style = style;
    [self setNeedsDisplay: YES];
}

- (instancetype) initWithFrame: (NSRect) frame
{
    self = [super initWithFrame: frame];
    if (self == nil)
        return nil;

    _style = NSGlassEffectViewStyleRegular;
    _cornerRadius = 8.0;
    _adaptiveAppearance = 2;
    return self;
}

// QUIRK: private, but programs set it. The value is only kept: it changes nothing
// in what Darling draws. It starts at 2. What the values mean is not
// known. Evidence: black-box observation on macOS 26.7.3 (tier 2), where only
// 0, 1 and 2 are accepted and any other value ends the program.
// Test: tests/appkit-glass-adaptive-appearance.m
- (NSInteger) _adaptiveAppearance
{
    return _adaptiveAppearance;
}

- (void) set_adaptiveAppearance: (NSInteger) value
{
    _adaptiveAppearance = value;
}

- (void) setContentView: (NSView *) view
{
    if (_glassContentView == view)
        return;

    [_glassContentView removeFromSuperview];
    [_glassContentView release];
    _glassContentView = [view retain];
    if (_glassContentView != nil)
        embedContentView(self, _glassContentView);
}

- (NSColor *) tintColor
{
    return _tintColor;
}

- (void) setTintColor: (NSColor *) color
{
    color = [color copy];
    [_tintColor release];
    _tintColor = color;
    [self setNeedsDisplay: YES];
}

// Darling's approximation of the regular material: the window background color, as NSVisualEffectView fills its
// default material, with the tint over it. The clear style is left undrawn.
- (void) drawRect: (NSRect) rect
{
    if (_style != NSGlassEffectViewStyleRegular)
        return;

    NSRect bounds = [self bounds];
    CGFloat radius = MAX(0, MIN(_cornerRadius, MIN(NSWidth(bounds), NSHeight(bounds)) / 2));
    NSBezierPath *shape = [NSBezierPath bezierPathWithRoundedRect: bounds xRadius: radius yRadius: radius];

    [[NSColor windowBackgroundColor] setFill];
    [shape fill];
    if (_tintColor != nil) {
        [_tintColor setFill];
        [shape fill];
    }
}

- (void) dealloc
{
    [_glassContentView removeFromSuperview];
    [_glassContentView release];
    [_tintColor release];
    [super dealloc];
}

@end

@implementation NSGlassEffectContainerView

@synthesize contentView = _containerContentView;
@synthesize spacing = _spacing;

- (void) setContentView: (NSView *) view
{
    if (_containerContentView == view)
        return;

    [_containerContentView removeFromSuperview];
    [_containerContentView release];
    _containerContentView = [view retain];
    if (_containerContentView != nil)
        embedContentView(self, _containerContentView);
}

- (void) dealloc
{
    [_containerContentView removeFromSuperview];
    [_containerContentView release];
    [super dealloc];
}

@end

// Values observed on macOS 26.1 (black-box probe of the exported symbols).
NSString *const NSGlassEffectDiffusionDidChangeNotification = @"NSGlassEffectDiffusionDidChangeNotification";
