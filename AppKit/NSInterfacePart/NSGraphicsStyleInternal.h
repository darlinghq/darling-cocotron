// Copyright (C) 2026 Lubos Dolezel
//
// What the graphics style of the default look (NSGraphicsStyle.m) shares with those of the other looks, its subclasses.

#import <AppKit/NSButtonCell.h>
#import <AppKit/NSGraphicsStyle.h>
#include <CoreGraphics/CoreGraphics.h>

#define NS_STYLE_HIDDEN __attribute__((visibility("hidden")))

// Whether the control being drawn takes the dark look
NS_STYLE_HIDDEN BOOL NSAquaDrawsDark(void);

// The index of a control size in a table of the regular, small and mini sizes
NS_STYLE_HIDDEN int NSAquaSizeIndex(NSControlSize controlSize);

// The box of a check box or radio button: its size, its distance from the left edge of the cell, and its place in the
// rectangle that -drawCheckBoxInRect:... gets
NS_STYLE_HIDDEN CGFloat NSAquaToggleBoxSize(BOOL radio, NSControlSize size);
NS_STYLE_HIDDEN CGFloat NSAquaToggleBoxInset(BOOL radio, NSControlSize size);
NS_STYLE_HIDDEN NSRect NSAquaToggleBoxRect(NSRect rect, BOOL radio, NSControlSize controlSize);
NS_STYLE_HIDDEN NSRect NSAquaSnapToDevicePixels(CGContextRef ctx, NSRect rect);

// Draws a check box or radio button with the function of a look, through a cache of the finished images. variant tells
// images apart that differ by something else than the other arguments (an accent colour).
typedef void (*NSAquaToggleDrawer)(NSRect rect, BOOL radio, NSInteger state, BOOL highlighted, BOOL enabled, BOOL active,
                                   NSControlSize controlSize);
NS_STYLE_HIDDEN void NSAquaDrawToggleWith(NSAquaToggleDrawer drawer, unsigned variant, NSRect rect, BOOL radio, NSInteger state,
                                          BOOL highlighted, BOOL enabled, BOOL active, NSControlSize controlSize);

// What the styles ask a button cell (NSButtonCell.m)
@interface NSButtonCell (NSGraphicsStyle)
- (BOOL) _aquaBezelPressed;
- (BOOL) _aquaBezelOn;
- (BOOL) _pushBezelOn;
- (NSColor *) _roundedButtonBezelColorInView: (NSView *) view;
@end

// The macOS 27 look (NSRoundedGraphicsStyle.m)
@interface NSRoundedGraphicsStyle : NSGraphicsStyle
@end
