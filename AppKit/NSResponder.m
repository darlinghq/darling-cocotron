/* Copyright (c) 2006-2007 Christopher J. W. Lloyd <cjwl@objc.net>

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

#import <AppKit/NSAlert.h>
#import <AppKit/NSApplication.h>
#import <AppKit/NSEvent.h>
#import <AppKit/NSGraphics.h>
#import <AppKit/NSHelpManager.h>
#import <AppKit/NSKeyboardBinding.h>
#import <AppKit/NSKeyboardBindingManager.h>
#import <AppKit/NSRaise.h>
#import <AppKit/NSResponder.h>
#import <AppKit/NSUserActivity.h>
#import <Foundation/NSKeyedArchiver.h>
#import <objc/message.h>
#import <objc/runtime.h>

// Value observed on macOS; name from NSUserActivity.h.
NSString *const NSUserActivityDocumentURLKey = @"NSUserActivityDocumentURL";

@interface NSResponder (NSTextInputClientInsertion)
- (void) insertText: (id) string replacementRange: (NSRange) range;
@end

@implementation NSResponder

- (void) encodeWithCoder: (NSCoder *) coder {
    if (coder.allowsKeyedCoding) {
        // Only when it is archived too: a view does not take its superviews and window along.
        [coder encodeConditionalObject: _nextResponder forKey: @"NSNextResponder"];
    } else {
        [NSException raise: NSInvalidArchiveOperationException
                    format: @"TODO: support unkeyed encoding in NSResponder"];
    }
}

- initWithCoder: (NSCoder *) coder {
    if ([coder allowsKeyedCoding]) {
        NSKeyedUnarchiver *keyed = (NSKeyedUnarchiver *) coder;

        _nextResponder = [keyed decodeObjectForKey: @"NSNextResponder"];
    } else {
        _nextResponder = [coder decodeObject];
    }
    return self;
}

- (void) dealloc {
    if (NS_EXTRA_ALLOCATED(NSResponder, self)) {
        [NS_EXTRA(NSResponder, self)->_touchBar release];
        [NS_EXTRA(NSResponder, self)->_userActivity release];
    }
    [super dealloc];
}

- (NSResponder *) nextResponder {
    return _nextResponder;
}

- (NSTouchBar *) touchBar {
    if (NS_EXTRA(NSResponder, self)->_touchBar == nil)
        NS_EXTRA(NSResponder, self)->_touchBar = [[self makeTouchBar] retain];
    return NS_EXTRA(NSResponder, self)->_touchBar;
}

- (void) setTouchBar: (NSTouchBar *) touchBar {
    [touchBar retain];
    [NS_EXTRA(NSResponder, self)->_touchBar release];
    NS_EXTRA(NSResponder, self)->_touchBar = touchBar;
}

- (NSTouchBar *) makeTouchBar {
    return nil;
}

- (NSMenu *) menu {
    NSInvalidAbstractInvocation();
    return nil;
}

- (NSUndoManager *) undoManager {
    return [_nextResponder performSelector: _cmd];
}

- (void) setNextResponder: (NSResponder *) responder {
    _nextResponder = responder;
}

- (void) setMenu: (NSMenu *) menu {
    NSInvalidAbstractInvocation();
}

- validRequestorForSendType: (NSString *) sendType
                 returnType: (NSString *) returnType
{
    return [_nextResponder validRequestorForSendType: sendType
                                          returnType: returnType];
}

- (void) doCommandBySelector: (SEL) selector {

    if ([self respondsToSelector: selector]) {
        [self performSelector: selector withObject: nil];
    } else
        [_nextResponder doCommandBySelector: selector];
}

- (void) interpretKeyEvents: (NSArray *) events {
    int i, icount = [events count];

    for (i = 0; i < icount; i++) {
        NSEvent *event = [events objectAtIndex: i];
        NSString *string = [event charactersIgnoringModifiers];
        NSKeyboardBinding *keyBinding =
                [[NSKeyboardBindingManager defaultKeyBindingManager]
                        keyBindingWithString: string
                               modifierFlags: [event modifierFlags]];
        NSArray *selectorNames = [keyBinding selectorNames];

        if (selectorNames != nil) {
            int j = 0, jcount = [selectorNames count];

            for (j = 0; j < jcount; ++j) {
                //  NSLog(@"doing %@ for %@", [selectorNames objectAtIndex:j],
                //  keyBinding);
                [self doCommandBySelector: NSSelectorFromString([selectorNames
                                                   objectAtIndex: j])];
            }
        } else if ([self respondsToSelector: @selector(insertText:)] ||
                   [self respondsToSelector: @selector(insertText:replacementRange:)]) {
            string = [event characters];

            if ([string length] >
                0) { // FIX THIS IN APPKIT shouldnt get 0 length

                unsigned j, kept = 0, length = [string length];
                unichar buffer[length];

                [string getCharacters: buffer];
                for (j = 0; j < length; j++) {
                    unichar check = buffer[j];

                    // Function keys, control characters and DEL are not text.
                    if (check < ' ' || check == 0x7F ||
                        (check >= NSUpArrowFunctionKey &&
                         check <= NSModeSwitchFunctionKey))
                        continue;

                    buffer[kept++] = check;
                }
                // Nor is a key with Command, which got here because no key equivalent and no key binding took it.
                if (kept == 0 || ([event modifierFlags] & NSCommandKeyMask)) {
                    [self doCommandBySelector: @selector(noop:)];
                    continue;
                }
                string = [NSString stringWithCharacters: buffer length: kept];
                if ([self respondsToSelector: @selector(insertText:)])
                    [self insertText: string];
                else
                    [self insertText: string replacementRange: NSMakeRange(NSNotFound, 0)];
            }
        }
    }
}

- (BOOL) performKeyEquivalent: (NSEvent *) event {
    return NO;
}

- (BOOL) tryToPerform: (SEL) action with: object {
    if ([self respondsToSelector: action]) {
        [self performSelector: action withObject: object];
        return YES;
    }

    return [_nextResponder tryToPerform: action with: object];
}

// Public since macOS 10.7. The base implementation returns nil and does not
// forward to the next responder (observed on macOS); a subclass names an object
// outside the responder chain (a window controller, a document) that handles
// the action by overriding this, for itself only.
- (id) supplementalTargetForAction: (SEL) action sender: (id) sender {
    return nil;
}

// SPI: asks a responder to post notifications for the events it handles. WebKit's WebView sends it to its window
// when it moves into one. Every responder (application, window, view) responds to it and the call returns
// without raising (black-box observation, macOS 26.7.3; tests/appkit-responder-event-notifications.m).
// Darling posts no such notifications, so the request has no effect.
- (void) _setShouldPostEventNotifications: (BOOL) flag {
}

- (void) noResponderFor: (SEL) action {
    if (sel_isEqual(action, @selector(keyDown:)))
        NSBeep();
}

- (BOOL) acceptsFirstResponder {
    return NO;
}

- (BOOL) becomeFirstResponder {
    return YES;
}

- (BOOL) resignFirstResponder {
    return YES;
}

- (NSError *) willPresentError: (NSError *) error {
    // do nothing
    return error;
}

- (BOOL) presentError: (NSError *) error {
    BOOL result;
    if (self == NSApp) {
        result = NO;

        NSError *newError; // error after being modified by delegate
        id delegate = [NSApp delegate];
        if ([delegate respondsToSelector: @selector(application:
                                                  willPresentError:)])
            newError = [delegate application: NSApp willPresentError: error];
        else
            newError = error;

        NSError *strippedError; // newError stripped of its recovery options if
                                // necessary
        BOOL needToRemoveOptions = NO;
        BOOL validRecoveryAttempter = NO;
        id recoveryAttempter = [newError recoveryAttempter];
        NSArray *recoveryOptions = [newError localizedRecoveryOptions];
        if ([recoveryOptions count]) {
            if (!recoveryAttempter) {
                NSLog(@"There are recovery options but no recovery attempter "
                      @"to interpret the user's choice of one of them. "
                      @"Ignoring the recovery options and suggestion.");
                needToRemoveOptions = YES;
            } else if (![recoveryAttempter respondsToSelector: @selector
                                           (attemptRecoveryFromError:
                                                         optionIndex:)]) {
                NSLog(@"The recovery attempter %@ doesn't respond to "
                      @"-attemptRecoveryFromError:optionIndex:. Ignoring the "
                      @"recovery attempter, options, and suggestion.",
                      recoveryAttempter);
                needToRemoveOptions = YES;
            } else
                validRecoveryAttempter = YES;
        }
        if (needToRemoveOptions) {
            NSMutableDictionary *newUserInfo = [NSMutableDictionary
                    dictionaryWithDictionary: [newError userInfo]];
            [newUserInfo
                    removeObjectForKey: NSLocalizedRecoveryOptionsErrorKey];
            strippedError = [NSError errorWithDomain: [newError domain]
                                                code: [newError code]
                                            userInfo: newUserInfo];
        } else
            strippedError = newError;
        NSInteger alertButton =
                [[NSAlert alertWithError: strippedError] runModal];
        if (validRecoveryAttempter)
            result = [recoveryAttempter attemptRecoveryFromError: strippedError
                                                     optionIndex: alertButton];
    } else {
        // Forward message to nextResponder or to NSApp if there is no
        // nextResponder
        result = [_nextResponder ? _nextResponder : NSApp
                presentError: [self willPresentError: error]];
    }
    return result;
}

- (void) presentError: (NSError *) error
            modalForWindow: (NSWindow *) window
                  delegate: delegate
        didPresentSelector: (SEL) selector
               contextInfo: (void *) info
{
    // No document-modal sheets: the error is presented application-modally,
    // then the delegate gets -didPresentErrorWithRecovery:contextInfo:.
    BOOL recovered = [self presentError: error];
    if (delegate != nil && selector != NULL)
        ((void (*)(id, SEL, BOOL, void *)) objc_msgSend)(delegate, selector, recovered, info);
}

- (void) changeModeWithEvent: (NSEvent *) event {
    [_nextResponder changeModeWithEvent: event];
}

- (void) contextMenuKeyDown: (NSEvent *) event {
    [_nextResponder contextMenuKeyDown: event];
}

- (void) helpRequested: (NSEvent *) event {
    [_nextResponder helpRequested: event];
}

- (void) mouseCancelled: (NSEvent *) event {
    [_nextResponder mouseCancelled: event];
}

- (void) quickLookWithEvent: (NSEvent *) event {
    [_nextResponder quickLookWithEvent: event];
}

- (void) smartMagnifyWithEvent: (NSEvent *) event {
    [_nextResponder smartMagnifyWithEvent: event];
}

- (void) flushBufferedKeyEvents {
    // interpretKeyEvents: processes its input synchronously.
}

- (BOOL) performMnemonic: (NSString *) mnemonic {
    return NO;
}

- (BOOL) shouldBeTreatedAsInkEvent: (NSEvent *) event {
    return NO;
}

- (BOOL) validateProposedFirstResponder: (NSResponder *) responder forEvent: (NSEvent *) event {
    return YES;
}

- (BOOL) wantsForwardedScrollEventsForAxis: (NSEventGestureAxis) axis {
    return NO;
}

- (BOOL) wantsScrollEventsForSwipeTrackingOnAxis: (NSEventGestureAxis) axis {
    return NO;
}

- (void) showContextHelp: (id) sender {
    [NSHelpManager setContextHelpModeActive: YES];
}

+ (NSArray *) allowedClassesForRestorableStateKeyPath: (NSString *) keyPath {
    return [NSArray array];
}

- (void) flagsChanged: (NSEvent *) event {
    [_nextResponder performSelector: _cmd withObject: event];
}

- (void) keyUp: (NSEvent *) event {
    [_nextResponder performSelector: _cmd withObject: event];
}

- (void) keyDown: (NSEvent *) event {
    [_nextResponder performSelector: _cmd withObject: event];
}

- (void) cursorUpdate: (NSEvent *) event {
    [_nextResponder performSelector: _cmd withObject: event];
}

- (void) scrollWheel: (NSEvent *) event {
    [_nextResponder performSelector: _cmd withObject: event];
}

- (void) magnifyWithEvent: (NSEvent *) event {
    [_nextResponder performSelector: _cmd withObject: event];
}

- (void) rotateWithEvent: (NSEvent *) event {
    [_nextResponder performSelector: _cmd withObject: event];
}

- (void) swipeWithEvent: (NSEvent *) event {
    [_nextResponder performSelector: _cmd withObject: event];
}

- (void) beginGestureWithEvent: (NSEvent *) event {
    [_nextResponder performSelector: _cmd withObject: event];
}

- (void) endGestureWithEvent: (NSEvent *) event {
    [_nextResponder performSelector: _cmd withObject: event];
}

- (void) pressureChangeWithEvent: (NSEvent *) event {
    [_nextResponder performSelector: _cmd withObject: event];
}

- (void) tabletPoint: (NSEvent *) event {
    [_nextResponder performSelector: _cmd withObject: event];
}

- (void) tabletProximity: (NSEvent *) event {
    [_nextResponder performSelector: _cmd withObject: event];
}

- (void) touchesBeganWithEvent: (NSEvent *) event {
    [_nextResponder performSelector: _cmd withObject: event];
}

- (void) touchesMovedWithEvent: (NSEvent *) event {
    [_nextResponder performSelector: _cmd withObject: event];
}

- (void) touchesEndedWithEvent: (NSEvent *) event {
    [_nextResponder performSelector: _cmd withObject: event];
}

- (void) touchesCancelledWithEvent: (NSEvent *) event {
    [_nextResponder performSelector: _cmd withObject: event];
}

- (void) mouseUp: (NSEvent *) event {
    [_nextResponder performSelector: _cmd withObject: event];
}

- (void) mouseDown: (NSEvent *) event {
    [_nextResponder performSelector: _cmd withObject: event];
}

- (void) mouseMoved: (NSEvent *) event {
    [_nextResponder performSelector: _cmd withObject: event];
}

- (void) mouseEntered: (NSEvent *) event {
    [_nextResponder performSelector: _cmd withObject: event];
}

- (void) mouseExited: (NSEvent *) event {
    [_nextResponder performSelector: _cmd withObject: event];
}

- (void) mouseDragged: (NSEvent *) event {
    [_nextResponder performSelector: _cmd withObject: event];
}

- (void) rightMouseUp: (NSEvent *) event {
    [_nextResponder performSelector: _cmd withObject: event];
}

- (void) rightMouseDown: (NSEvent *) event {
    [_nextResponder performSelector: _cmd withObject: event];
}

- (void) rightMouseDragged: (NSEvent *) event {
    [_nextResponder performSelector: _cmd withObject: event];
}

- (void) otherMouseUp: (NSEvent *) event {
    [_nextResponder performSelector: _cmd withObject: event];
}

- (void) otherMouseDown: (NSEvent *) event {
    [_nextResponder performSelector: _cmd withObject: event];
}

- (void) otherMouseDragged: (NSEvent *) event {
    [_nextResponder performSelector: _cmd withObject: event];
}

- (void) noop: sender {
}

+ (NSArray *) restorableStateKeyPaths {
    return [NSArray array];
}

- (void) encodeRestorableStateWithCoder: (NSCoder *) coder {
}

- (void) encodeRestorableStateWithCoder: (NSCoder *) coder backgroundQueue: (NSOperationQueue *) queue {
    [self encodeRestorableStateWithCoder: coder];
}

- (void) restoreStateWithCoder: (NSCoder *) coder {
}

// Marks the receiver's state as changed. State is only written when something
// calls -encodeRestorableStateWithCoder:, so there is nothing to schedule.
- (void) invalidateRestorableState {
}

- (NSUserActivity *) userActivity {
    return NS_EXTRA(NSResponder, self)->_userActivity;
}

- (void) setUserActivity: (NSUserActivity *) userActivity {
    [userActivity retain];
    [NS_EXTRA(NSResponder, self)->_userActivity release];
    NS_EXTRA(NSResponder, self)->_userActivity = userActivity;
}

- (void) updateUserActivityState: (NSUserActivity *) userActivity {
}

- (void) restoreUserActivityState: (NSUserActivity *) userActivity {
}

@end
