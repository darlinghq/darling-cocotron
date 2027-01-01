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

// Keyboard movement - David Young <daver@geeks.org>
// Original - Christopher Lloyd <cjwl@objc.net>
#import <AppKit/NSComboBoxView.h>
#import <AppKit/NSStringDrawer.h>

@interface NSScrollView (NSComboBoxList)
- (void) _scrollWheelImmediately: (NSEvent *) event;
@end

// same keyboard UI code from the pop-up menu.. or at least it's very similar
enum { KEYBOARD_INACTIVE, KEYBOARD_ACTIVE, KEYBOARD_OK, KEYBOARD_CANCEL };

@implementation NSComboBoxView

- initWithFrame: (NSRect) frame {
    [super initWithFrame: frame];
    _cellSize = frame.size;
    _font = [[NSFont messageFontOfSize: 12] retain];
    return self;
}

- (void) dealloc {
    [_objects release];
    [_font release];
    [super dealloc];
}

- (BOOL) isFlipped {
    return YES;
}

- (void) setObjectArray: (NSArray *) objects {
    [_objects autorelease];
    _objects = [objects retain];
}

- (void) setFont: (NSFont *) font {
    [_font autorelease];
    _font = [font retain];
}

- (void) setSelectedIndex: (NSInteger) index {
    _selectedIndex = index;
}

- (NSDictionary *) itemAttributes {
    return [NSDictionary
            dictionaryWithObjectsAndKeys: _font, NSFontAttributeName, nil];
}

- (NSDictionary *) selectedItemAttributes {
    return [NSDictionary
            dictionaryWithObjectsAndKeys: _font, NSFontAttributeName,
                                          [NSColor selectedTextColor],
                                          NSForegroundColorAttributeName, nil];
}

- (NSSize) sizeForContents {
    int count = [_objects count];
    NSSize result = NSMakeSize([self bounds].size.width, 0);

    result.height += count * _cellSize.height;

    return result;
}

- (CGFloat) rowHeight {
    return _cellSize.height;
}

- (void) setRowWidth: (CGFloat) width {
    _cellSize.width = width;
}

// The superview is the clip view: its bounds are the visible part of this view.
- (BOOL) _scrolls {
    return [self superview] != nil && NSHeight([self frame]) > NSHeight([[self superview] bounds]);
}

- (void) scrollItemAtIndex: (NSInteger) index toTop: (BOOL) toTop {
    if (![self _scrolls] || index < 0 || index >= (NSInteger) [_objects count])
        return;

    NSClipView *clipView = (NSClipView *) [self superview];
    NSRect item = [self rectForItemAtIndex: index];
    NSRect visible = [clipView bounds];
    CGFloat y = NSMinY(visible);

    if (toTop || NSMinY(item) < y)
        y = NSMinY(item);
    else if (NSMaxY(item) > NSMaxY(visible))
        y = NSMaxY(item) - NSHeight(visible);

    y = MAX(0, MIN(y, NSHeight([self frame]) - NSHeight(visible)));
    [clipView scrollToPoint: NSMakePoint(NSMinX(visible), y)];
    [[self enclosingScrollView] reflectScrolledClipView: clipView];
    [self setNeedsDisplay: YES];
}

// One row towards a point above or below the visible part.
- (BOOL) autoscrollTowardPoint: (NSPoint) point {
    NSRect visible = [[self superview] bounds];

    if (![self _scrolls] || point.x < NSMinX(visible) || point.x > NSMaxX(visible))
        return NO;
    if (point.y < NSMinY(visible))
        [self scrollItemAtIndex: (NSInteger) ceil(NSMinY(visible) / _cellSize.height) - 1 toTop: NO];
    else if (point.y >= NSMaxY(visible))
        [self scrollItemAtIndex: (NSInteger) floor(NSMaxY(visible) / _cellSize.height) toTop: NO];
    else
        return NO;
    return YES;
}

- (NSPoint) _pointForScreenPoint: (NSPoint) point {
    return [self convertPoint: [[self window] convertScreenToBase: point] fromView: nil];
}

- (NSUInteger) itemIndexForPoint: (NSPoint) point {
    NSUInteger result;

    result = floor(point.y / _cellSize.height);

    if (result >= [_objects count])
        result = NSNotFound;

    return result;
}

- (NSRect) rectForItemAtIndex: (NSUInteger) index {
    NSRect result = NSMakeRect(0, 0, _cellSize.width, _cellSize.height);

    result.origin.y += index * _cellSize.height;

    return result;
}

- (void) drawItemAtIndex: (NSUInteger) index {
    id item = [_objects objectAtIndex: index];
    NSDictionary *attributes;

    if (index == _selectedIndex)
        attributes = [self selectedItemAttributes];
    else
        attributes = [self itemAttributes]; {
        NSString *string = [item description];
        NSSize size = [string sizeWithAttributes: attributes];
        NSRect itemRect = [self rectForItemAtIndex: index];

        if (index == _selectedIndex) {
            [[NSColor selectedTextBackgroundColor] setFill];
            NSRectFill(itemRect);
        } else {
            [[NSColor textBackgroundColor] setFill];
            NSRectFill(itemRect);
        }

        itemRect = NSInsetRect(itemRect, 1, 1);
        itemRect.origin.y += floor((_cellSize.height - size.height) / 2);
        itemRect.size.height = size.height;

        [string _clipAndDrawInRect: itemRect withAttributes: attributes];
    }
}

- (void) drawRect: (NSRect) rect {
    NSInteger count = [_objects count];
    NSInteger first = 0, end = count;

    [[NSColor textBackgroundColor] setFill];
    NSRectFill(rect);

    // Only the rows in the rect: a list can be long, and each highlight change draws.
    if (_cellSize.height > 0) {
        first = MAX((NSInteger) floor(NSMinY(rect) / _cellSize.height), 0);
        end = MIN((NSInteger) ceil(NSMaxY(rect) / _cellSize.height), count);
    }
    for (NSInteger i = first; i < end; i++) {
        [self drawItemAtIndex: i];
    }
}

- (void) rightMouseDown: (NSEvent *) event {
    // do nothing
}

#if 0
-(NSInteger)runTrackingWithEvent:(NSEvent *)event {
   enum {
    STATE_FIRSTMOUSEDOWN,
    STATE_MOUSEDOWN,
    STATE_MOUSEUP,
    STATE_EXIT
   } state=STATE_FIRSTMOUSEDOWN;
   NSPoint firstPoint,point=[event locationInWindow];

// point comes in on controls window
   point=[[event window] convertBaseToScreen:point];
   point=[[self window] convertScreenToBase:point];
   point=[self convertPoint:point fromView:nil];
   firstPoint=point;

   [self lockFocus];
   [self drawRect:[self bounds]];

   _selectedIndex=NSNotFound;

   do {
    NSUInteger index=[self itemIndexForPoint:point];

    if(_selectedIndex!=index){
     NSUInteger previous=_selectedIndex;

      _selectedIndex=index;

     if(previous!=NSNotFound)
      [self drawItemAtIndex:previous];

     if(_selectedIndex!=NSNotFound)
      [self drawItemAtIndex:_selectedIndex];
    }
    [[self window] flushWindow];

    event=[[self window] nextEventMatchingMask:NSLeftMouseUpMask|
                          NSLeftMouseDraggedMask];
    point=[self convertPoint:[event locationInWindow] fromView:nil];

    switch(state){
     case STATE_FIRSTMOUSEDOWN:
      if(NSEqualPoints(firstPoint,point)){
       if([event type]==NSLeftMouseUp)
        state=STATE_MOUSEUP;
      }
      else
       state=STATE_MOUSEDOWN;      
      break;

     default:
      if([event type]==NSLeftMouseUp)
       state=STATE_EXIT;
      break;
    }

   }while(state!=STATE_EXIT);

   [self unlockFocus];

   return _selectedIndex;
}
#endif

// DWY: trying to do keyboard navigation with as little impact on the rest of
// the code as possible...
- (NSInteger) runTrackingWithEvent: (NSEvent *) event {
    enum {
        STATE_FIRSTMOUSEDOWN,
        STATE_MOUSEDOWN,
        STATE_MOUSEUP,
        STATE_EXIT
    } state = STATE_FIRSTMOUSEDOWN;
    NSPoint firstLocation = [NSEvent mouseLocation];
    NSTimeInterval firstTimestamp = [event timestamp];
    BOOL mouseMoved = NO;
    NSInteger initialSelectedIndex = _selectedIndex;

    BOOL oldAcceptsMouseMovedEvents = [[self window] acceptsMouseMovedEvents];
    [[self window] setAcceptsMouseMovedEvents: YES];

    // point comes in on controls window
    NSPoint point = [event locationInWindow];
    point = [[event window] convertBaseToScreen: point];
    point = [[self window] convertScreenToBase: point];
    point = [self convertPoint: point fromView: nil];

    [self setNeedsDisplay: YES];

    // A list longer than its window also scrolls: by wheel, scroller, and dragging past an end.
    BOOL scrolls = [self _scrolls];
    NSScroller *scroller = scrolls && [[self enclosingScrollView] hasVerticalScroller]
                                   ? [[self enclosingScrollView] verticalScroller]
                                   : nil;
    NSUInteger mask = NSLeftMouseDownMask | NSLeftMouseUpMask | NSLeftMouseDraggedMask | NSMouseMovedMask |
                      NSKeyDownMask;
    BOOL pointerWasInList = NO;

    if (scrolls) {
        mask |= NSScrollWheelMask | NSPeriodicMask;
        // A matrix tracking the cell has periodic events of its own, and starting them twice raises
        [NSEvent stopPeriodicEvents];
        [NSEvent startPeriodicEventsAfterDelay: 0.1 withPeriod: 0.05];
    }

    // Make sure we know if the user clicks away from the app in the middle of
    // this
    BOOL cancelled = NO;

    do {
        NSInteger index = [self itemIndexForPoint: point];
        NSRect screenVisible;

        if (scrolls) {
            if (NSPointInRect(point, [[self superview] bounds]))
                pointerWasInList = YES;
            else
                index = NSNotFound;
        }

        if (index != NSNotFound && _keyboardUIState == KEYBOARD_INACTIVE) {
            if (_selectedIndex != index) {
                NSInteger previous = _selectedIndex;

                _selectedIndex = index;

                if (previous != NSNotFound)
                    [self setNeedsDisplayInRect: [self rectForItemAtIndex: previous]];

                [self setNeedsDisplayInRect: [self rectForItemAtIndex: index]];
            }
        }
        [[self window] flushWindow];

        event = [[self window] nextEventMatchingMask: mask];
        if ([event type] == NSScrollWheel || [event type] == NSPeriodic) {
            NSPoint mouse = [NSEvent mouseLocation];

            if ([event type] == NSScrollWheel) {
                [[self enclosingScrollView] _scrollWheelImmediately: event];
            } else {
                // The pointer cannot pass the edge of the screen, so being there counts as past the list.
                NSRect safe = NSInsetRect([[[self window] screen] visibleFrame], 4, 4);
                NSPoint past = mouse;

                if (past.y < NSMinY(safe))
                    past.y = NSMinY([[self window] frame]) - 1;
                else if (past.y > NSMaxY(safe))
                    past.y = NSMaxY([[self window] frame]) + 1;
                if (!pointerWasInList || state == STATE_MOUSEUP ||
                    ![self autoscrollTowardPoint: [self _pointForScreenPoint: past]])
                    continue;
            }
            if (_keyboardUIState == KEYBOARD_INACTIVE)
                point = [self _pointForScreenPoint: mouse];
            [self setNeedsDisplay: YES];
            continue;
        }
        if (scroller != nil && ([event type] == NSLeftMouseDown || [event type] == NSLeftMouseUp)) {
            NSPoint screen = [[event window] convertBaseToScreen: [event locationInWindow]];
            NSPoint local = [scroller convertPoint: [[self window] convertScreenToBase: screen] fromView: nil];

            if (NSPointInRect(local, [scroller bounds])) {
                if ([event type] == NSLeftMouseDown) {
                    // The scroller tracks the mouse itself, with periodic events of its own.
                    [NSEvent stopPeriodicEvents];
                    [scroller mouseDown: event];
                    [NSEvent startPeriodicEventsAfterDelay: 0.1 withPeriod: 0.05];
                    [self setNeedsDisplay: YES];
                }
                // Letting go over the scroller picks nothing and leaves the list open.
                state = STATE_MOUSEUP;
                point = NSMakePoint(-1, -1);
                continue;
            }
        }
        if ([event type] == NSKeyDown) {
            [self interpretKeyEvents: [NSArray arrayWithObject: event]];
            switch (_keyboardUIState) {
            case KEYBOARD_INACTIVE:
                _keyboardUIState = KEYBOARD_ACTIVE;
                continue;

            case KEYBOARD_ACTIVE:
                break;

            case KEYBOARD_CANCEL:
                _selectedIndex = initialSelectedIndex;
            case KEYBOARD_OK:
                state = STATE_EXIT;
                break;
            }
        } else
            _keyboardUIState = KEYBOARD_INACTIVE;

        if ([event type] == NSAppKitDefined) {
            if ([event subtype] == NSApplicationDeactivated &&
                [event timestamp] >= [NSApp _lastActivationTime]) {
                cancelled = YES;
            }
        }

        NSPoint mouseLoc = [NSEvent mouseLocation];
        if (!mouseMoved) {
            mouseMoved = ABS(mouseLoc.x - firstLocation.x) > 2.0 ||
                         ABS(mouseLoc.y - firstLocation.y) > 2.0;
        }

        point = [event locationInWindow];
        point = [[event window] convertBaseToScreen: point];
        screenVisible =
                NSInsetRect([[[self window] screen] visibleFrame], 4, 4);
        if (!scrolls && NSPointInRect(point, [[self window] frame]) &&
            !NSPointInRect(point, screenVisible)) {
            NSPoint origin = [[self window] frame].origin;
            BOOL change = NO;

            if (point.y < NSMinY(screenVisible)) {
                origin.y += _cellSize.height;
                change = YES;
            }

            if (point.y > NSMaxY(screenVisible)) {
                origin.y -= _cellSize.height;
                change = YES;
            }

            if (change)
                [[self window] setFrameOrigin: origin];
        }

        point = [event locationInWindow];
        point = [[event window] convertBaseToScreen: point];
        point = [[self window] convertScreenToBase: point];
        point = [self convertPoint: point fromView: nil];

        switch (state) {
        case STATE_FIRSTMOUSEDOWN:
            if ([event type] == NSLeftMouseUp) {
                if (mouseMoved && ([event timestamp] - firstTimestamp > 0.3)) {
                    state = STATE_EXIT;
                } else {
                    state = STATE_MOUSEUP;
                }
            } else if (mouseMoved) {
                state = STATE_MOUSEDOWN;
            }
            break;

        default:
            if ([event type] == NSLeftMouseUp) {
                NSPoint winPoint = [event locationInWindow];
                winPoint = [[event window] convertBaseToScreen: winPoint];
                if (!NSPointInRect(winPoint, [[self window] frame])) {
                    _selectedIndex = initialSelectedIndex;
                }
                state = STATE_EXIT;
            }
            break;
        }

    } while (cancelled == NO && state != STATE_EXIT);

    [[self window] setAcceptsMouseMovedEvents: oldAcceptsMouseMovedEvents];

    _keyboardUIState = KEYBOARD_INACTIVE;

    return _selectedIndex;
}

- (void) keyDown: (NSEvent *) event {
    [self interpretKeyEvents: [NSArray arrayWithObject: event]];
}

// NSNotFound is no highlighted row (the text is not in the list): the keys start at an end.
- (void) _highlightItemAtIndex: (NSInteger) index {
    _selectedIndex = index;
    [self scrollItemAtIndex: index toTop: NO];
    [self setNeedsDisplay: YES];
}

- (void) moveUp: (id) sender {
    if (_selectedIndex == NSNotFound)
        [self _highlightItemAtIndex: [_objects count] - 1];
    else
        [self _highlightItemAtIndex: MAX(_selectedIndex - 1, 0)];
}

- (void) moveDown: (id) sender {
    if (_selectedIndex == NSNotFound)
        [self _highlightItemAtIndex: 0];
    else
        [self _highlightItemAtIndex: MIN(_selectedIndex + 1, (NSInteger) [_objects count] - 1)];
}

- (void) cancel: (id) sender {
    _keyboardUIState = KEYBOARD_CANCEL;
}

- (void) cancelOperation: (id) sender {
    [self cancel: sender];
}

- (void) insertNewline: (id) sender {
    _keyboardUIState = KEYBOARD_OK;
}

@end
