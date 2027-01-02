// Copyright (C) 2026 Darling contributors

#import <AppKit/NSControl.h>
#import <AppKit/NSWindow.h>

@class NSEvent;

@interface NSControl (ControlEvents)
- (void) _sendControlEvents: (NSControlEvents) events API_AVAILABLE(macos(11.0));
@end
@interface NSControl (NSControlTextOverhang)
// The bounds with what the glyphs of a line of the text, which is in textRect, reach above and below them. Zero when they
// do not, and when the text does not fit in textRect, which then clips it.
- (NSRect) _overhangRectForText: (NSAttributedString *) text inRect: (NSRect) textRect wraps: (BOOL) wraps centered: (BOOL) centered;
@end


// The tracking control events of the control under a press of the left button, whichever loop takes the drags and the
// release. The window reports the press before it goes to its view, and with "finish" that the view has handled the press
// or the release; the application reports every event it takes from the queue.
void _NSControlTrackingBegin(NSView *view, NSEvent *event);
void _NSControlTrackingDequeued(NSEvent *event);
void _NSControlTrackingFinish(void);
// Something else has taken over the pointer, such as a dragging session.
void _NSControlTrackingCancel(void);

// What NSTextField and NSMatrix share of the messages of the field editor; they declare them publicly.
@interface NSControl (NSControl_fieldEditor)
- (void) textDidBeginEditing: (NSNotification *) note;
- (void) textDidChange: (NSNotification *) note;
- (void) textDidEndEditing: (NSNotification *) note;
@end

@interface NSControl (NSControl_endOfEditing)
- (NSCell *) _cellOfFieldEditor;
- (void) _storeTextOfFieldEditor: (NSString *) text;
// Tells the observers that editing ended, while the control still has the editor.
- (void) _announceEndOfEditing: (NSNotification *) note;
// Takes the editor away after that, also from a control that an observer gave it to.
- (void) _releaseEditor: (NSText *) editor;
// Asks the delegate about the value, then about the end of editing.
- (BOOL) _delegateAcceptsValue: (id) value andEndOfEditing: (NSText *) editor;
@end

@interface NSWindow (NSControl_endOfEditing)
- (void) _retireFieldEditor: (NSTextView *) editor;
- (BOOL) _finishEditing;
- (BOOL) _isTearingDown;
@end
