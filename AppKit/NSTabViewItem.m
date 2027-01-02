/* Copyright (c) 2006-2007 Christopher J. W. Lloyd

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

#import <AppKit/NSAppearance.h>
#import <AppKit/NSAttributedString.h>
#import <AppKit/NSColor.h>
#import <AppKit/NSFont.h>
#import <AppKit/NSGraphicsStyle.h>
#import <AppKit/NSRaise.h>
#import <AppKit/NSStringDrawer.h>
#import <AppKit/NSStringDrawing.h>
#import <AppKit/NSTabView.h>
#import <AppKit/NSTabViewItem.h>
#import <AppKit/NSView.h>
#import <AppKit/NSWindow.h>
#import <AppKit/NSViewController.h>
#import <Foundation/NSKeyedArchiver.h>

// not perfect; needs real ellipsis character, will fail to produce a small
// enough string if char. 1 + @"..." > rect.size.width
NSString *_NSTruncatedStringWithAttributesInRect(NSString *string,
                                                 NSDictionary *attributes,
                                                 NSRect rect)
{
    unsigned length = [string length];

    while ([string length] > 1 &&
           [string sizeWithAttributes: attributes].width > rect.size.width) {
        string = [string
                substringWithRange: NSMakeRange(0, [string length] - 1)];
    }

    if (length == [string length])
        return string;
    else
        return [string stringByAppendingString: @"..."];
}

@implementation NSTabViewItem

+ (instancetype) tabViewItemWithViewController: (NSViewController *) viewController {
    NSTabViewItem *item = [[[self alloc] initWithIdentifier: nil] autorelease];
    [item setViewController: viewController];
    // QUIRK: the item's label starts as the view controller's title. Not documented. Evidence: black-box observation
    // on macOS 26.7.3 (tier 2). Test: tests/appkit-tabviewcontroller.m
    if ([viewController title] != nil)
        [item setLabel: [viewController title]];
    // macOS 26.1 (tabsvc-13-children-out.txt:50): a plain NSViewController without a title gives 'NSViewController'.
    // A subclass was not probed and keeps the empty label.
    else if ([viewController class] == [NSViewController class])
        [item setLabel: @"NSViewController"];
    return item;
}

- (NSViewController *) viewController {
    return _viewController;
}

- (void) setViewController: (NSViewController *) viewController {
    if (_viewController == viewController)
        return;
    [viewController retain];
    NSViewController *previous = _viewController;
    _viewController = viewController;
    // Drop the responder that lies in the retired view tree.
    if (_initialFirstResponder == _view ||
            (_view && [_initialFirstResponder isKindOfClass: [NSView class]] &&
             [(NSView *)_initialFirstResponder isDescendantOf: _view]))
        [self setInitialFirstResponder: nil];
    [_view removeFromSuperview];
    [self setView: nil];
    [previous release];
    // QUIRK: taking the view controller away raises. The item is left without a controller. Not documented.
    // Evidence: black-box observation on macOS 26.7.3 and 10.14.4 (tier 2). An item that has no controller takes nil
    // silently. Test: tests/appkit-tabview-item-controllers.m.
    if (viewController == nil)
        [NSException raise: NSInvalidArgumentException format: @"-[NSTabViewItem setViewController:]: nil view controller"];
}

// Keyed only; the keys -initWithCoder: reads, and Darling ones for the rest.
- (void) encodeWithCoder: (NSCoder *) coder {
    if (![coder allowsKeyedCoding])
        [NSException raise: NSInvalidArchiveOperationException format: @"a tab view item needs a keyed archiver"];
    [coder encodeObject: _identifier forKey: @"NSIdentifier"];
    [coder encodeObject: _label forKey: @"NSLabel"];
    [coder encodeObject: _view forKey: @"NSView"];
    [coder encodeObject: _color forKey: @"NSColor"];
    [coder encodeConditionalObject: _tabView forKey: @"NSTabView"];
    [coder encodeObject: [self image] forKey: @"DarlingImage"];
    [coder encodeObject: [self toolTip] forKey: @"DarlingToolTip"];
    [coder encodeConditionalObject: _initialFirstResponder forKey: @"DarlingInitialFirstResponder"];
}

- initWithCoder: (NSCoder *) coder {
    if ([coder allowsKeyedCoding]) {
        NSKeyedUnarchiver *keyed = (NSKeyedUnarchiver *) coder;

        _identifier = [[keyed decodeObjectForKey: @"NSIdentifier"] retain];
        _label = [[keyed decodeObjectForKey: @"NSLabel"] retain];
        _view = [[keyed decodeObjectForKey: @"NSView"] retain];

        _tabView = [keyed decodeObjectForKey: @"NSTabView"];
        _color = [[keyed decodeObjectForKey: @"NSColor"] retain];
        _initialFirstResponder = [[keyed decodeObjectForKey: @"DarlingInitialFirstResponder"] retain];
        NSImage *image = [keyed decodeObjectForKey: @"DarlingImage"];
        NSString *toolTip = [keyed decodeObjectForKey: @"DarlingToolTip"];
        if (image != nil)
            NS_EXTRA(NSTabViewItem, self)->_image = [image retain];
        if (toolTip != nil)
            NS_EXTRA(NSTabViewItem, self)->_toolTip = [toolTip copy];
    } else {
        // Seven objects in one group: identifier, view, label, colour, initial first
        // responder, last key view and the tab view (a back-reference, not retained). The
        // last key view has no accessor and is not kept.
        id lastKeyView = nil, tabView = nil;
        [coder decodeValuesOfObjCTypes: "@@@@@@@", &_identifier, &_view, &_label, &_color, &_initialFirstResponder,
                                        &lastKeyView, &tabView];
        [lastKeyView release];
        _tabView = tabView;
        [tabView release];
    }

    return self;
}

- initWithIdentifier: identifier {
    _identifier = [identifier retain];
    _label = @"";
    _view = nil;
    _color = [[NSColor controlColor] retain];
    _state = NSBackgroundTab;
    return self;
}

- (void) dealloc {
    [_viewController release];
    [_identifier release];
    [_label release];
    [_view release];
    [_initialFirstResponder release];
    [_color release];
    if (NS_EXTRA_ALLOCATED(NSTabViewItem, self)) {
        [NS_EXTRA(NSTabViewItem, self)->_image release];
        [NS_EXTRA(NSTabViewItem, self)->_toolTip release];
    }
    NS_EXTRA_FREE(NSTabViewItem, self);
    [super dealloc];
}

- identifier {
    return _identifier;
}

- (void) setIdentifier: (id) identifier {
    identifier = [identifier retain];
    [_identifier release];
    _identifier = identifier;
    [_tabView _item: self didChange: @"identifier"];
}

- (NSString *) label {
    return _label;
}

- view {
    while (_view == nil && _viewController != nil && !_loadingControllerView) {
        NSViewController *controller = [_viewController retain];
        BOOL controllerChanged = NO;
        _loadingControllerView = YES;
        @try {
            NSView *view = [controller view];
            controllerChanged = controller != _viewController;
            // Loading can replace the controller or install an explicit view.
            if (controller == _viewController && _view == nil && view != nil)
                [self setView: view];
        } @finally {
            _loadingControllerView = NO;
            [controller release];
        }
        if (!controllerChanged)
            break;
    }
    // QUIRK: an item with no view and no view controller has a plain empty view, made the first time it is asked for
    // and the same afterwards. Not documented. Evidence: black-box observation on macOS 26.7.3 (tier 2). Test:
    // tests/appkit-tabviewitem-default-view.m
    if (_view == nil && _viewController == nil)
        _view = [[NSView alloc] initWithFrame: NSZeroRect];
    return _view;
}

- (NSColor *) color {
    return _color;
}

- (NSTabView *) tabView {
    return _tabView;
}

- (NSTabState) tabState {
    return _state;
}

- initialFirstResponder {
    return _initialFirstResponder;
}

- (void) setLabel: (NSString *) label {
    label = [label copy];
    [_label release];
    _label = label;
    [_tabView _item: self didChange: @"label"];
}

- (NSImage *) image {
    return NS_EXTRA(NSTabViewItem, self)->_image;
}

- (void) setImage: (NSImage *) image {
    [image retain];
    [NS_EXTRA(NSTabViewItem, self)->_image release];
    NS_EXTRA(NSTabViewItem, self)->_image = image;
    [_tabView _item: self didChange: @"image"];
}

- (NSString *) toolTip {
    return NS_EXTRA(NSTabViewItem, self)->_toolTip;
}

- (void) setToolTip: (NSString *) toolTip {
    toolTip = [toolTip copy];
    [NS_EXTRA(NSTabViewItem, self)->_toolTip release];
    NS_EXTRA(NSTabViewItem, self)->_toolTip = toolTip;
    [_tabView _item: self didChange: @"toolTip"];
}

- (void) setView: (NSView *) view {
    view = [view retain];
    [_view release];
    _view = view;

    if (_initialFirstResponder == nil)
        [self setInitialFirstResponder: view];
    [view removeFromSuperview];
    [_tabView _itemViewDidChange: self];
}

- (void) setColor: (NSColor *) color {
    color = [color retain];
    [_color release];
    _color = color;
}

// private; no retain
- (void) setTabView: (NSTabView *) tabView {
    _tabView = tabView;
}

// private
- (void) setTabState: (NSTabState) tabState {
    _state = tabState;
}

- (void) setInitialFirstResponder: responder {
    responder = [responder retain];
    [_initialFirstResponder release];
    _initialFirstResponder = responder;
}

// This is private Apple API, BGHUDAppKit uses it, override for custom color
- _labelColor {
    return [[NSGraphicsStyle styleForView: _tabView] tabLabelColorWhenSelected: [_tabView selectedTabViewItem] == self
                                                                        active: [[_tabView window] isKeyWindow]];
}

- (NSDictionary *) labelAttributes {
    NSMutableDictionary *attributes = [NSMutableDictionary
            dictionaryWithObject: [self _labelColor]
                          forKey: NSForegroundColorAttributeName];

    // a tab view decoded from an archive without a font has none; the text then takes the default
    if ([_tabView font] != nil)
        [attributes setObject: [_tabView font] forKey: NSFontAttributeName];
    return attributes;
}

// our tabs draw too closely to the left mragin.
#define ORIGIN_PADDING 2.0
- (void) drawLabel: (BOOL) truncateLabel inRect: (NSRect) rect {
    _lastRect = rect;
    rect.origin.x += ORIGIN_PADDING;
    if ([self sizeOfLabel: NO].width > rect.size.width && truncateLabel) {
        NSString *truncatedLabel = _NSTruncatedStringWithAttributesInRect(
                _label, [self labelAttributes], rect);
        [truncatedLabel _clipAndDrawInRect: rect
                            withAttributes: [self labelAttributes]];
    } else
        [_label _clipAndDrawInRect: rect
                    withAttributes: [self labelAttributes]];
}

// our tabs look too short.
#define SIZE_PADDING 8.0
- (NSSize) sizeOfLabel: (BOOL) truncateLabel {
    NSSize size = [_label sizeWithAttributes: [self labelAttributes]];

    // make sure that we don't return the uninitialized lastRect
    if (truncateLabel && _lastRect.size.width > 0) {
        NSString *truncatedLabel = _NSTruncatedStringWithAttributesInRect(
                _label, [self labelAttributes], _lastRect);
        size = [truncatedLabel sizeWithAttributes: [self labelAttributes]];
    }
    size.width += SIZE_PADDING;

    return size;
}

@end
