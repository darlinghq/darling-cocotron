/* Copyright (c) 2007 Christopher J. W. Lloyd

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
#import <AppKit/NSSliderCell.h>
#import <AppKit/NSView.h>
#import <Foundation/NSGeometry.h>
#import <Foundation/NSObject.h>

@class NSBezierPath, NSButtonCell, NSColor, NSImage;

typedef struct _Margins {
    CGFloat left;
    CGFloat right;
    CGFloat top;
    CGFloat bottom;
} Margins;

@interface NSGraphicsStyle : NSObject {
    NSView *_view;
}

- initWithView: (NSView *) view;

@end

@interface NSGraphicsStyle (NSMenu)
- (NSSize) menuItemSeparatorSize;
- (CGFloat) menuItemRowHeight;
- (CGFloat) menuWindowCornerRadius;
- (CGFloat) menuItemTrailingMargin;
- (CGFloat) menuItemKeyEquivalentGap;
- (CGFloat) menuItemKeyEquivalentRightMargin;
- (CGFloat) menuItemIndentationWidth;
- (CGFloat) menuItemImageTitleGap;
- (CGFloat) menuItemSubmenuColumnWidth;
- (void) clipToMenuWindowShape;
- (void) drawMenuScrollArrowUp: (BOOL) up inRect: (NSRect) zone;
- (NSSize) menuItemBranchArrowSize;
- (NSSize) menuItemCheckMarkSize;
- (NSSize) menuItemGutterSize;
- (NSSize) menuItemTextSize: (NSString *) title;
- (NSSize) menuItemAttributedTextSize: (NSAttributedString *) title;
- (CGFloat) menuBarHeight;
- (CGFloat) menuItemGutterGap;

- (Margins) menuItemBranchArrowMargins;
- (Margins) menuItemGutterMargins;
- (Margins) menuItemTextMargins;

- (void) drawMenuSeparatorInRect: (NSRect) rect;
- (void) drawMenuGutterInRect: (NSRect) rect;
- (void) drawMenuCheckmarkInRect: (NSRect) rect
                         enabled: (BOOL) enabled
                        selected: (BOOL) selected;
- (void) drawMenuStateImage: (NSImage *) image
                    inRect: (NSRect) rect
                   enabled: (BOOL) enabled
                  selected: (BOOL) selected;
- (void) drawMenuItemText: (NSString *) string
                   inRect: (NSRect) rect
                  enabled: (BOOL) enabled
                 selected: (BOOL) selected;
// A title of the menu bar, in the font of the menu items.
- (void) drawMenuBarItemText: (NSString *) string inRect: (NSRect) rect color: (NSColor *) color;
- (void) drawAttributedMenuItemText: (NSAttributedString *) string
                             inRect: (NSRect) rect
                            enabled: (BOOL) enabled
                           selected: (BOOL) selected;
- (void) drawMenuBranchArrowInRect: (NSRect) rect
                           enabled: (BOOL) enabled
                          selected: (BOOL) selected;
- (void) drawMenuWindowBackgroundInRect: (NSRect) rect;
- (void) drawMenuBarBackgroundInRect: (NSRect) rect;
- (void) drawMenuSelectionInRect: (NSRect) rect enabled: (BOOL) enabled;
- (void) drawMenuBarItemBorderInRect: (NSRect) rect
                               hover: (BOOL) hovering
                            selected: (BOOL) selected;

@end

@interface NSGraphicsStyle (NSButton)
- (void) drawUnborderedButtonInRect: (NSRect) rect defaulted: (BOOL) defaulted;
- (void) drawPushButtonNormalInRect: (NSRect) rect defaulted: (BOOL) defaulted;
- (void) drawPushButtonPressedInRect: (NSRect) rect;
- (void) drawPushButtonHighlightedInRect: (NSRect) rect;
- (NSSize) sizeOfButtonImage: (NSImage *) image
                     enabled: (BOOL) enabled
                       mixed: (BOOL) mixed;
- (void) drawButtonImage: (NSImage *) image
                  inRect: (NSRect) rect
                 enabled: (BOOL) enabled
                   mixed: (BOOL) mixed;
@end

@interface NSGraphicsStyle (NSBrowser)
- (void) drawBrowserTitleBackgroundInRect: (NSRect) rect;
- (void) drawBrowserHorizontalScrollerWellInRect: (NSRect) rect
                                        clipRect: (NSRect) clipRect;
@end

@interface NSGraphicsStyle (NSColorWell)
- (NSRect) drawColorWellBorderInRect: (NSRect) rect
                             enabled: (BOOL) enabled
                            bordered: (BOOL) bordered
                              active: (BOOL) active;
@end

@interface NSGraphicsStyle (Buttons)
- (void) drawPopUpButtonWindowBackgroundInRect: (NSRect) rect;
@end

@interface NSGraphicsStyle (NSOutlineView)
- (void) drawOutlineViewGridInRect: (NSRect) rect;
@end

@interface NSGraphicsStyle (NSProgressIndicator)
- (NSRect) drawProgressIndicatorBackground: (NSRect) rect
                                  clipRect: (NSRect) clipRect
                                   bezeled: (BOOL) bezeled;
- (void) drawProgressIndicatorChunk: (NSRect) rect;
- (void) drawProgressIndicatorIndeterminate: (NSRect) rect
                                   clipRect: (NSRect) clipRect
                                    bezeled: (BOOL) bezeled
                                  animation: (double) animation;
- (void) drawProgressIndicatorDeterminate: (NSRect) rect
                                 clipRect: (NSRect) clipRect
                                  bezeled: (BOOL) bezeled
                                    value: (double) value;
@end

@interface NSGraphicsStyle (NSScroller)
- (void) drawScrollerButtonInRect: (NSRect) rect
                          enabled: (BOOL) enabled
                          pressed: (BOOL) pressed
                         vertical: (BOOL) vertical
                         upOrLeft: (BOOL) upOrLeft;
- (void) drawScrollerKnobInRect: (NSRect) rect
                       vertical: (BOOL) vertical
                      highlight: (BOOL) highlight;
- (void) drawScrollerTrackInRect: (NSRect) rect
                        vertical: (BOOL) vertical
                        upOrLeft: (BOOL) upOrLeft;
- (void) drawScrollerTrackInRect: (NSRect) rect vertical: (BOOL) vertical;
/* The knob of an overlay scroller: a dark capsule. rect is the knob rectangle across the full thickness of the
   scroller artwork, in the scroller's flipped coordinates. */
- (void) drawOverlayScrollerKnobInRect: (NSRect) rect vertical: (BOOL) vertical;
/* The square between a vertical and a horizontal legacy scroller of a scroll view. */
- (void) drawScrollerCornerInRect: (NSRect) rect flipped: (BOOL) flipped;
@end

@interface NSGraphicsStyle (NSSlider)
- (NSSize) sliderKnobSizeForControlSize: (NSControlSize) controlSize;
- (void) drawSliderKnobInRect: (NSRect) rect
                     vertical: (BOOL) vertical
                  highlighted: (BOOL) highlighted
                 hasTickMarks: (BOOL) hasTickMarks
             tickMarkPosition: (NSTickMarkPosition) tickMarkPosition;
- (void) drawSliderTrackInRect: (NSRect) rect
                      vertical: (BOOL) vertical
                  hasTickMarks: (BOOL) hasTickMarks;
- (void) drawSliderTickInRect: (NSRect) rect;
@end

@interface NSGraphicsStyle (NSStepper)
- (void) drawStepperButtonInRect: (NSRect) rect
                        clipRect: (NSRect) clipRect
                         enabled: (BOOL) enabled
                     highlighted: (BOOL) highlighted
                       upNotDown: (BOOL) upNotDown;
@end

@interface NSGraphicsStyle (NSTableView)
- (void) drawTableViewHeaderInRect: (NSRect) rect
                       highlighted: (BOOL) highlighted;
- (void) drawTableViewCornerInRect: (NSRect) rect;
// An indicator image of a column (-[NSTableView setIndicatorImage:inTableColumn:]) in its header
- (void) drawTableViewHeaderIndicatorImage: (NSImage *) image inRect: (NSRect) rect;
@end

@interface NSGraphicsStyle (NSBox)
- (void) drawBoxWithLineInRect: (NSRect) rect;
- (void) drawBoxWithBezelInRect: (NSRect) rect clipRect: (NSRect) clipRect;
- (void) drawBoxWithGrooveInRect: (NSRect) rect clipRect: (NSRect) clipRect;
@end

@interface NSGraphicsStyle (NSComboBox)
- (void) drawComboBoxButtonInRect: (NSRect) rect
                          enabled: (BOOL) enabled
                         bordered: (BOOL) bordered
                          pressed: (BOOL) pressed;
@end

@interface NSGraphicsStyle (NSTabView)
- (void) drawTabInRect: (NSRect) rect
              clipRect: (NSRect) clipRect
                 color: (NSColor *) color
              selected: (BOOL) selected;
- (void) drawTabPaneInRect: (NSRect) rect;
- (void) drawTabViewBackgroundInRect: (NSRect) rect;
@end

@interface NSGraphicsStyle (NSTextField)
- (void) drawTextFieldBorderInRect: (NSRect) rect
                    bezeledNotLine: (BOOL) bezeledNotLine;
/* The square bezel of a text field: a white rectangle and a one point outline, lighter when disabled. */
- (void) drawTextFieldBorderInRect: (NSRect) rect bezeledNotLine: (BOOL) bezeledNotLine enabled: (BOOL) enabled;
/* Only the one point outline of a text field bezel, preserving the caller's background fill or transparency. */
- (void) drawTextFieldOutlineInRect: (NSRect) rect enabled: (BOOL) enabled;
- (void) drawTextViewInsertionPointInRect: (NSRect) rect
                                    color: (NSColor *) color;
@end

@interface NSView (NSGraphicsStyle)
- (NSGraphicsStyle *) graphicsStyle;
@end

@interface NSGraphicsStyle (NSTabViewAqua)
/* The tinted rounded box behind a tab view's content, and the segmented strip of tabs that straddles
   its top edge. All rectangles are in the coordinates of the current context, whatever its
   orientation. */
- (void) drawTabViewBoxInRect: (NSRect) rect;
- (void) drawTabStripInRect: (NSRect) rect enabled: (BOOL) enabled;
- (void) drawSelectedTabInRect: (NSRect) rect stripRect: (NSRect) stripRect active: (BOOL) active enabled: (BOOL) enabled;
/* rect leaves a point of the strip free at both ends */
- (void) drawTabDividerInRect: (NSRect) rect;
@end

@interface NSGraphicsStyle (NSButtonAqua)
/* Check boxes and radio buttons. rect is in an unflipped coordinate system; its left edge is the left
   edge of the cell, and the box is placed relative to it and centred vertically in it. state is
   NSOffState, NSOnState or NSMixedState. */
- (void) drawCheckBoxInRect: (NSRect) rect
                      state: (NSInteger) state
                highlighted: (BOOL) highlighted
                    enabled: (BOOL) enabled
                     active: (BOOL) active
                controlSize: (NSControlSize) controlSize;
- (void) drawRadioButtonInRect: (NSRect) rect
                         state: (NSInteger) state
                   highlighted: (BOOL) highlighted
                       enabled: (BOOL) enabled
                        active: (BOOL) active
                   controlSize: (NSControlSize) controlSize;

// The outline of the box of a check box or radio button drawn in the rect (as the draw methods place it), for the
// keyboard focus ring.
- (NSBezierPath *) toggleBoxPathInRect: (NSRect) rect radio: (BOOL) radio controlSize: (NSControlSize) controlSize;
@end

@interface NSGraphicsStyle (NSPushButtonAqua)
/* The bezel of a rounded push button. rect is in an unflipped coordinate system and includes the one
   point shadow below the bezel. A default button is blue in an active window; a pressed one is blue too. In the
   Mojave look a button that is on looks like a pressed one, and the bezel colour does not show. */
- (void) drawPushButtonInRect: (NSRect) rect
                    defaulted: (BOOL) defaulted
                      pressed: (BOOL) pressed
                           on: (BOOL) on
                      enabled: (BOOL) enabled
                       active: (BOOL) active
                   bezelColor: (NSColor *) bezelColor
                  controlSize: (NSControlSize) controlSize;
@end

@interface NSGraphicsStyle (NSPopUpButtonAqua)
/* The bezel of a pop-up or pull-down button: a white bezel with a blue end cap on the right that holds the
   up and down chevrons (a single down chevron for a pull-down). Same rectangle conventions as
   -drawPushButtonInRect:defaulted:pressed:enabled:active:. */
- (void) drawPopUpButtonInRect: (NSRect) rect
                     pullsDown: (BOOL) pullsDown
                       pressed: (BOOL) pressed
                       enabled: (BOOL) enabled
                        active: (BOOL) active
                   controlSize: (NSControlSize) controlSize;
@end

@interface NSGraphicsStyle (NSBoxAqua)
/* The primary and secondary box: a lightly tinted rounded rectangle with a thin outline. */
- (void) drawAquaBoxInRect: (NSRect) rect;
@end

@interface NSGraphicsStyle (NSSearchFieldAqua)
/* A rounded white bezel (a 4 point radius for search fields and rounded text fields). The outline is lighter when
   the field is disabled. */
- (void) drawRoundedTextFieldBezelInRect: (NSRect) rect radius: (CGFloat) radius;
- (void) drawRoundedTextFieldBezelInRect: (NSRect) rect radius: (CGFloat) radius enabled: (BOOL) enabled;
/* The magnifying glass and the cancel button of a search field, sized for the control size. rect is the search or
   cancel button's rectangle, in a flipped or unflipped coordinate system; the handle of the glass points down on
   the screen either way. */
- (void) drawSearchGlyphInRect: (NSRect) rect;
- (void) drawSearchCancelGlyphInRect: (NSRect) rect;
- (void) drawSearchGlyphInRect: (NSRect) rect controlSize: (NSControlSize) controlSize;
- (void) drawSearchCancelGlyphInRect: (NSRect) rect controlSize: (NSControlSize) controlSize;
@end

@interface NSGraphicsStyle (NSTexturedControlsAqua)
/* The bezels of textured (rounded and square), recessed and round-rect buttons, which textured segmented controls
   and pop-up buttons share. rect is the artwork rectangle in an unflipped coordinate system: the bezel and the
   point below it that it leaves free (a textured square bezel leaves one point at the top and the sides and two at
   the bottom). on is the on state of a button or a selected segment; pressed is a button being clicked. */
- (void) drawTexturedBezelInRect: (NSRect) rect
                          square: (BOOL) square
                         pressed: (BOOL) pressed
                              on: (BOOL) on
                         enabled: (BOOL) enabled
                     controlSize: (NSControlSize) controlSize;
/* The bezel's area between its top and bottom outline lines, which segment separators span. */
- (NSRect) texturedBezelInteriorForRect: (NSRect) rect square: (BOOL) square;
/* A one point separator between two segments, or along an edge of a selected one. */
- (void) drawTexturedSegmentSeparatorInRect: (NSRect) rect;
/* A recessed button: a translucent dark rounded rectangle, darker when on or pressed. */
- (void) drawRecessedBezelInRect: (NSRect) rect
                         pressed: (BOOL) pressed
                              on: (BOOL) on
                     controlSize: (NSControlSize) controlSize;
/* A round-rect button: a thin outline, with a light tint inside when on or pressed. */
- (void) drawRoundRectBezelInRect: (NSRect) rect filled: (BOOL) filled enabled: (BOOL) enabled;
/* The up and down chevrons of a textured pop-up button (one down chevron for a pull-down), near the right edge of
   the artwork rectangle rect, in an unflipped coordinate system. */
- (void) drawTexturedPopUpArrowsInRect: (NSRect) rect
                             pullsDown: (BOOL) pullsDown
                               enabled: (BOOL) enabled
                           controlSize: (NSControlSize) controlSize;
@end

@interface NSGraphicsStyle (NSSliderAqua)
/* The parts of a linear slider. Every rectangle is in the coordinates of the current context and on whole
   points; flipped tells whether that context is flipped. The track is 3 points thick and rounded; fillRect is
   the blue part of it (empty for none). */
- (void) drawAquaSliderTrackInRect: (NSRect) rect
                          fillRect: (NSRect) fillRect
                           enabled: (BOOL) enabled
                            active: (BOOL) active;
/* The knob: rect is its white body. pointing is -1 for a round knob, otherwise the screen direction its point
   faces: NSMinYEdge for down, NSMaxYEdge for up, NSMinXEdge for left and NSMaxXEdge for right. */
- (void) drawAquaSliderKnobInRect: (NSRect) rect
                         pointing: (NSInteger) pointing
                          enabled: (BOOL) enabled
                          flipped: (BOOL) flipped;
- (void) drawAquaSliderTickInRect: (NSRect) rect;
/* A circular slider: the white disc in rect and the dark knob in knobRect. */
- (void) drawAquaCircularSliderInRect: (NSRect) rect knobRect: (NSRect) knobRect enabled: (BOOL) enabled flipped: (BOOL) flipped;
@end

@interface NSGraphicsStyle (NSStepperAqua)
/* The whole stepper: one white capsule with an up and a down chevron. rect is the capsule without its shadow,
   which is drawn below it. A pressed half is blue with a white chevron. */
- (void) drawAquaStepperInRect: (NSRect) rect
                   controlSize: (NSControlSize) controlSize
                       enabled: (BOOL) enabled
                 upHighlighted: (BOOL) upHighlighted
               downHighlighted: (BOOL) downHighlighted;
@end

@interface NSGraphicsStyle (NSProgressIndicatorAqua)
/* The spinning style: 12 spokes in the square rect, the one at the top (phase 0) the darkest. */
- (void) drawSpinningProgressIndicatorInRect: (NSRect) rect phase: (NSInteger) phase;
/* The determinate spinning style: a ring with a wedge for the value (0 to 1), clockwise from the top. */
- (void) drawSpinningProgressPieInRect: (NSRect) rect value: (double) value flipped: (BOOL) flipped;
@end

@interface NSGraphicsStyle (NSLevelIndicatorAqua)
/* A capacity bar or one segment of it: a rounded rectangle, empty (a light track) or filled with color. */
- (void) drawLevelIndicatorTrackInRect: (NSRect) rect;
- (void) drawLevelIndicatorFillInRect: (NSRect) rect clipRect: (NSRect) clipRect color: (NSColor *) color;
- (void) drawLevelIndicatorTickInRect: (NSRect) rect major: (BOOL) major;
@end

@interface NSGraphicsStyle (NSSplitViewAqua)
/* The round dimple in the middle of a thick or pane splitter divider; rect is the dimple's own square. flipped
   tells whether the current coordinate system is flipped, so that the dimple is shaded from the top of the screen. */
- (void) drawSplitViewDimpleInRect: (NSRect) rect flipped: (BOOL) flipped;
/* The background of a pane splitter divider: a light gradient between two gray edge lines. */
- (void) drawSplitViewPaneSplitterInRect: (NSRect) rect vertical: (BOOL) vertical flipped: (BOOL) flipped;
@end

@interface NSGraphicsStyle (Look)
/* The style of a view in the look that the user chose; nil for drawing that belongs to no view. NSGraphicsStyle itself
   is the default look, that of Mojave; the others are subclasses. This is the only place that chooses. */
+ (NSGraphicsStyle *) styleForView: (NSView *) view;
@end

/* What the looks decide besides the drawing of a part. A control asks its style for these instead of checking which
   look it has. */

@interface NSGraphicsStyle (NSButtonLook)
/* The height of the bezel of a rounded push button. */
- (CGFloat) roundedPushBezelHeightForControlSize: (NSControlSize) controlSize;
/* The outline of the bezel that fills rect, for the keyboard focus ring. */
- (NSBezierPath *) pushButtonFocusRingPathInRect: (NSRect) rect flipped: (BOOL) flipped controlSize: (NSControlSize) controlSize;
/* The bezel of a square, small square or shadowless square button; NO, and nothing is drawn, when the cell draws it itself. */
- (BOOL) drawSquareButtonBezelInRect: (NSRect) rect pressed: (BOOL) pressed on: (BOOL) on enabled: (BOOL) enabled;
/* The arrows of a pop-up button without a rounded or textured bezel, near the right edge of rect in an unflipped
   coordinate system; NO, and nothing is drawn, when the cell shows its arrow image. */
- (BOOL) drawPopUpArrowsInRect: (NSRect) rect
                     pullsDown: (BOOL) pullsDown
                       enabled: (BOOL) enabled
                   controlSize: (NSControlSize) controlSize;
// The arrow image of a pop-up button that draws none of its own, in the color of the appearance.
- (void) drawPopUpArrowImage: (NSImage *) image inRect: (NSRect) rect enabled: (BOOL) enabled;
/* The colour of the plain-text title of a button, nil for that of the title's own attributes. */
- (NSColor *) titleColorForButtonCell: (NSButtonCell *) cell inView: (NSView *) view hasImage: (BOOL) hasImage;
/* The colour of a template image on a bordered button. */
- (NSColor *) templateImageColorForButtonCell: (NSButtonCell *) cell inView: (NSView *) view;
/* A switch with this track. active tells whether its window is the key window. */
- (void) drawSwitchInRect: (NSRect) track on: (BOOL) on enabled: (BOOL) enabled active: (BOOL) active flipped: (BOOL) flipped;
@end

@interface NSGraphicsStyle (NSSegmentLook)
/* The strip of a segmented control with its selected segments and dividers, without labels. */
- (void) drawSegmentsInRect: (NSRect) rect
                     widths: (const CGFloat *) widths
                   selected: (const BOOL *) selected
                      count: (NSInteger) count
                     active: (BOOL) active
                    enabled: (BOOL) enabled;
/* The colour of the label or the template image of a segment, and of the label of a tab. */
- (NSColor *) segmentColorWhenSelected: (BOOL) selected active: (BOOL) active enabled: (BOOL) enabled forImage: (BOOL) forImage;
- (NSColor *) tabLabelColorWhenSelected: (BOOL) selected active: (BOOL) active;
/* The same for a textured segmented control. selected is about a control that selects one segment. */
- (void) drawTexturedSegmentsInRect: (NSRect) rect
                             square: (BOOL) square
                             widths: (const CGFloat *) widths
                           selected: (const BOOL *) selected
                              count: (NSInteger) count
                            enabled: (BOOL) enabled
                            flipped: (BOOL) flipped
                        controlSize: (NSControlSize) controlSize;
/* The part of the artwork rectangle that the labels are centred in. */
- (NSRect) texturedSegmentLabelRectForRect: (NSRect) rect flipped: (BOOL) flipped;
- (NSColor *) texturedSegmentColorWhenSelected: (BOOL) selected enabled: (BOOL) enabled;
@end

@interface NSGraphicsStyle (NSFieldLook)
/* The background colour of a text field inside its bezel. bezel is the bezel's own rectangle, which can be lower than the
   frame. */
- (void) drawTextFieldBackground: (NSColor *) color inFrame: (NSRect) frame bezelRect: (NSRect) bezel rounded: (BOOL) rounded;
/* The shape of the focus ring of a field with this bezel, nil for the bounds of the field. */
- (NSBezierPath *) textFieldFocusRingPathInRect: (NSRect) bezel;
- (void) drawDatePickerBezelInRect: (NSRect) rect background: (NSColor *) background enabled: (BOOL) enabled;
/* The colour that a new box gives its title cell, nil for none. */
- (NSColor *) boxTitleColor;
/* The shape of the swatch of a color well, nil for the whole rectangle. A well with a shape is not opaque. */
- (NSBezierPath *) colorWellSwatchPathInRect: (NSRect) rect;
/* The sort indicator of a table header cell. */
- (void) drawSortIndicatorImage: (NSImage *) image inRect: (NSRect) rect;
@end

/* What the looks decide of the geometry of a linear slider; see NSSliderCell.m for the rest. */
typedef struct {
    CGFloat knobWidth;      // along the slider
    CGFloat knobLength;     // across it
    CGFloat trackThickness;
    CGFloat knobTop, trackTop, tickTop, tickLength; // offsets across, from the top (left for a vertical slider)
    CGFloat tickWidth;      // along the slider
    BOOL fillsWithTickMarks; // whether the track of a slider with tick marks shows the value, too
} NSAquaSliderGeometry;

@interface NSGraphicsStyle (NSSliderLook)
/* tickMarks is 0 for none, 1 for below or right, 2 for above or left. */
- (NSAquaSliderGeometry) sliderGeometryForControlSize: (NSControlSize) controlSize
                                             vertical: (BOOL) vertical
                                            tickMarks: (NSInteger) tickMarks;
@end

@interface NSGraphicsStyle (NSProgressLook)
/* The phase of -drawSpinningProgressIndicatorInRect:phase: for an animation value from 0 to 1, and the animation value
   one step later. */
- (NSInteger) spinningProgressPhaseForAnimation: (double) animation;
- (double) progressAnimationAfter: (double) animation width: (CGFloat) width spinning: (BOOL) spinning;
@end
