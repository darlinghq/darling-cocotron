/*
 This file is part of Darling.

 Copyright (C) 2026 Lubos Dolezel

 Darling is free software: you can redistribute it and/or modify
 it under the terms of the GNU General Public License as published by
 the Free Software Foundation, either version 3 of the License, or
 (at your option) any later version.

 Darling is distributed in the hope that it will be useful,
 but WITHOUT ANY WARRANTY; without even the implied warranty of
 MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 GNU General Public License for more details.

 You should have received a copy of the GNU General Public License
 along with Darling.  If not, see <http://www.gnu.org/licenses/>.
*/

#import <AppKit/NSTextFinder.h>
#import <AppKit/NSButton.h>
#import <AppKit/NSColor.h>
#import <AppKit/NSControl.h>
#import <AppKit/NSGraphics.h>
#import <AppKit/NSSearchField.h>
#import <AppKit/NSTextField.h>
#import <AppKit/NSView.h>
#import <AppKit/NSWindow.h>

// What the find bar view tells its finder.
@interface NSTextFinder (NSTextFinderBar)
- (void) _barSearchStringDidChange: (NSString *) string;
@end

// The find bar: the layout is this class's own (the documentation only says the finder shows a bar with a search
// field, buttons to move between matches, and a replace row that can be shown and hidden).
static const CGFloat NSTextFinderBarRowHeight = 28;
static const CGFloat NSTextFinderBarMargin = 8;
static const CGFloat NSTextFinderBarButtonWidth = 88;

@interface _NSTextFinderBarView : NSView {
    NSTextFinder *_finder;
    NSSearchField *_searchField;
    NSTextField *_replaceField;
    NSButton *_previousButton;
    NSButton *_nextButton;
    NSButton *_doneButton;
    NSButton *_replaceButton;
    NSButton *_replaceAllButton;
    BOOL _replaceVisible;
}
// Not retained: the finder owns the bar.
@property(assign) NSTextFinder *finder;
@property(readonly) NSSearchField *searchField;
@property(readonly) NSTextField *replaceField;
@property(nonatomic, getter=isReplaceVisible) BOOL replaceVisible;
@end

@implementation _NSTextFinderBarView

@synthesize finder = _finder, searchField = _searchField, replaceField = _replaceField;

- (NSButton *) _buttonWithTitle: (NSString *) title action: (SEL) action {
    NSButton *button = [[NSButton alloc] initWithFrame: NSMakeRect(0, 0, NSTextFinderBarButtonWidth, 22)];

    [button setTitle: title];
    [button setBezelStyle: NSRoundedBezelStyle];
    [button setTarget: self];
    [button setAction: action];
    [self addSubview: button];
    return [button autorelease];
}

- initWithFrame: (NSRect) frame {
    frame.size.height = NSTextFinderBarRowHeight;
    self = [super initWithFrame: frame];
    _searchField = [[NSSearchField alloc] initWithFrame: NSZeroRect];
    [_searchField setDelegate: self];
    [_searchField setTarget: self];
    [_searchField setAction: @selector(next:)];
    [self addSubview: _searchField];
    _replaceField = [[NSTextField alloc] initWithFrame: NSZeroRect];
    [_replaceField setPlaceholderString: @"Replace"];
    [self addSubview: _replaceField];

    _previousButton = [self _buttonWithTitle: @"Previous" action: @selector(previous:)];
    _nextButton = [self _buttonWithTitle: @"Next" action: @selector(next:)];
    _doneButton = [self _buttonWithTitle: @"Done" action: @selector(done:)];
    _replaceButton = [self _buttonWithTitle: @"Replace" action: @selector(replace:)];
    _replaceAllButton = [self _buttonWithTitle: @"Replace All" action: @selector(replaceAll:)];
    [self setReplaceVisible: NO];
    return self;
}

- (void) dealloc {
    [_searchField setDelegate: nil];
    [_searchField release];
    [_replaceField release];
    [super dealloc];
}

- (BOOL) isFlipped {
    return YES;
}

- (BOOL) isReplaceVisible {
    return _replaceVisible;
}

- (void) _layoutControls {
    NSRect bounds = [self bounds];
    CGFloat x = NSMaxX(bounds) - NSTextFinderBarMargin;
    CGFloat inset = (NSTextFinderBarRowHeight - 22) / 2;

    // The find row: field, Previous, Next, Done from the left; the replace row below it.
    x -= NSTextFinderBarButtonWidth;
    [_doneButton setFrame: NSMakeRect(x, inset, NSTextFinderBarButtonWidth, 22)];
    x -= NSTextFinderBarButtonWidth;
    [_nextButton setFrame: NSMakeRect(x, inset, NSTextFinderBarButtonWidth, 22)];
    x -= NSTextFinderBarButtonWidth;
    [_previousButton setFrame: NSMakeRect(x, inset, NSTextFinderBarButtonWidth, 22)];
    [_searchField setFrame: NSMakeRect(NSTextFinderBarMargin, inset,
            MAX(x - 2 * NSTextFinderBarMargin, 40), 22)];

    x = NSMaxX(bounds) - NSTextFinderBarMargin - NSTextFinderBarButtonWidth;
    CGFloat y = NSTextFinderBarRowHeight + inset;
    [_replaceAllButton setFrame: NSMakeRect(x, y, NSTextFinderBarButtonWidth, 22)];
    x -= NSTextFinderBarButtonWidth;
    [_replaceButton setFrame: NSMakeRect(x, y, NSTextFinderBarButtonWidth, 22)];
    [_replaceField setFrame: NSMakeRect(NSTextFinderBarMargin, y,
            MAX(x - 2 * NSTextFinderBarMargin, 40), 22)];
}

- (void) setFrameSize: (NSSize) size {
    [super setFrameSize: size];
    [self _layoutControls];
}

// Shows or hides the replace row; the bar is as high as its rows.
- (void) setReplaceVisible: (BOOL) visible {
    _replaceVisible = visible;
    for (NSView *view in @[ _replaceField, _replaceButton, _replaceAllButton ])
        [view setHidden: !visible];
    NSRect frame = [self frame];
    frame.size.height = NSTextFinderBarRowHeight * (visible ? 2 : 1);
    [self setFrame: frame];
    [self _layoutControls];
}

- (void) drawRect: (NSRect) rect {
    [[NSColor windowBackgroundColor] setFill];
    NSRectFill(rect);
    [[NSColor separatorColor] setFill];
    NSRectFill(NSMakeRect(0, NSMaxY([self bounds]) - 1, [self bounds].size.width, 1));
}

- (void) previous: (id) sender {
    [_finder performAction: NSTextFinderActionPreviousMatch];
}

- (void) next: (id) sender {
    [_finder performAction: NSTextFinderActionNextMatch];
}

- (void) done: (id) sender {
    [_finder performAction: NSTextFinderActionHideFindInterface];
}

- (void) replace: (id) sender {
    [_finder performAction: NSTextFinderActionReplace];
}

- (void) replaceAll: (id) sender {
    [_finder performAction: NSTextFinderActionReplaceAll];
}

// A menu item's action reaches the bar when the search field has the focus.
- (void) performTextFinderAction: (id) sender {
    [_finder performAction: [sender tag]];
}

- (void) controlTextDidChange: (NSNotification *) note {
    if ([note object] == _searchField)
        [_finder _barSearchStringDidChange: [_searchField stringValue]];
}

@end

@implementation NSTextFinder

- (NSMethodSignature *)methodSignatureForSelector:(SEL)aSelector
{
    return [NSMethodSignature signatureWithObjCTypes: "v@:"];
}

- (void)forwardInvocation:(NSInvocation *)anInvocation
{
    NSLog(@"Stub called: %@ in %@", NSStringFromSelector([anInvocation selector]), [self class]);
}

@end
