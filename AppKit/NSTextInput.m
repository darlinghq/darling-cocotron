#include <AppKit/NSTextInput.h>
#include <AppKit/NSTextInput_Internal.h>
#import <AppKit/NSApplication.h>
#import <AppKit/NSAttributedString.h>
#import <AppKit/NSEvent.h>
#import <AppKit/NSWindow.h>
#import <AppKit/NSKeyboardBinding.h>
#import <AppKit/NSKeyboardBindingManager.h>
#import <AppKit/NSTextInputClient.h>
#import <AppKit/NSDisplay.h>
#import <AppKit/NSTextInputBackend.h>
#import <AppKit/NSView.h>
#import <objc/runtime.h>
#import <AppKit/NSPrivateConstants.h>

// The NSTextInputClient methods a context sends.
@interface NSObject (NSTextInputContextClient)
- (void) insertText: (id) string replacementRange: (NSRange) range;
- (void) doCommandBySelector: (SEL) selector;
- (void) unmarkText;
@end

NSString *const NSTextInputContextKeyboardSelectionDidChangeNotification = @"NSTextInputContextKeyboardSelectionDidChangeNotification";
// AppKit.tbd lists the name, no header or documentation gives the value. The value is what the constant holds on
// macOS 26.7.3 (read through dlsym, black-box observation); test: tests/appkit-tbd-string-constants.m
NSString *const _NSTextInputContextKeyboardTypeDidChangeNotification = @"_NSTextInputContextKeyboardTypeDidChangeNotification";

NSString *const NSTextInputReplacementRangeAttributeName = @"NSTextInputReplacementRangeAttributeName";

// Private: marks inserted text (the value is a boolean) that the client should
// let the user undo as one insertion. The string was read from the exported constant on macOS 26.7.3 and 10.14.4 (black-box observation).
NSString *const NSTextInsertionUndoableAttributeName = @"NSTextInsertionUndoable";

@implementation NSTextInputContext

+ (NSTextInputContext *) currentInputContext {
    NSResponder *responder = [[NSApp keyWindow] firstResponder];

    if ([responder respondsToSelector: @selector(inputContext)])
        return [(id) responder inputContext];
    return nil;
}

// QUIRK: private NSTextInputContext class methods. The keyboard type is 0, like LMGetKbdType in the HIToolbox of
// this project (there is no physical keyboard model here), and the layout name is @"U.S.", the only input source
// layout. Not documented. Evidence: black-box observation on macOS 26.7.3 (tier 2): 0 and @"U.S."; the methods do not
// exist on 10.14.4. Test: tests/appkit-keybinding-alert-doc.m
+ (uint32_t) _currentKeyboardType {
    return 0;
}

+ (NSString *) _currentKeyboardLayoutName {
    return @"U.S.";
}

// The client is not retained: it owns its context.
- (instancetype) initWithClient: (id<NSTextInputClient>) client {
    if ((self = [super init]) != nil)
        _client = client;
    return self;
}

- (void) dealloc {
    NS_EXTRA_FREE(NSTextInputContext, self);
    [super dealloc];
}

- (id<NSTextInputClient>) client {
    return _client;
}

// Private: whether the system may draw its accessories (such as the input
// source indicator) next to the insertion point. It is YES until changed.
// Darling draws no cursor accessories, so the setting is only stored.
// QUIRK: there is one setting for the whole process; a value set through any
// context is what every context, also one created later, reports. Not
// documented. Evidence: black-box observation on macOS 26.7.3 x86_64 (tier 2).
// Test: appkit-text-input-context-private.m.
static BOOL hidesCursorAccessories;

- (BOOL) showsCursorAccessories {
    return !hidesCursorAccessories;
}

- (void) setShowsCursorAccessories: (BOOL) shows {
    hidesCursorAccessories = !shows;
}

- (void) activate {
}

- (void) deactivate {
}

- (BOOL) acceptsGlyphInfo {
    // Until it is set, the attributes that the client takes decide.
    if (!NS_EXTRA(NSTextInputContext, self)->_acceptsGlyphInfoSet)
        return [[_client validAttributesForMarkedText] containsObject: NSGlyphInfoAttributeName];
    return NS_EXTRA(NSTextInputContext, self)->_acceptsGlyphInfo;
}

- (void) setAcceptsGlyphInfo: (BOOL) acceptsGlyphInfo {
    NS_EXTRA(NSTextInputContext, self)->_acceptsGlyphInfo = acceptsGlyphInfo;
    NS_EXTRA(NSTextInputContext, self)->_acceptsGlyphInfoSet = YES;
}

- (void) textInputClientDidUpdateSelection {
    [self invalidateCharacterCoordinates];
}

- (void) textInputClientWillStartScrollingOrZooming {
    // The backend owns the candidate window and offers no suspension hook.
}

- (void) textInputClientDidScroll {
    [self invalidateCharacterCoordinates];
}

- (void) textInputClientDidEndScrollingOrZooming {
    [self invalidateCharacterCoordinates];
}

- (void) invalidateCharacterCoordinates {
    [self notifyDisplayOfCandidateRectChange];
}

// Without an input method, the only marked text is the client's own.
- (void) discardMarkedText {
    if ([_client respondsToSelector: @selector(unmarkText)])
        [_client unmarkText];
}

static BOOL isInsertableText(NSString *text) {
    NSUInteger length = [text length];

    if (length == 0)
        return NO;
    for (NSUInteger i = 0; i < length; i++) {
        unichar c = [text characterAtIndex: i];

        // Control characters and the function key range are not text.
        if (c < 0x20 || c == 0x7f || (c >= 0xf700 && c <= 0xf8ff))
            return NO;
    }
    return YES;
}

- (BOOL) handleEvent: (NSEvent *) event {
    // Command key equivalents are not text input.
    if ([event type] != NSKeyDown ||
        ([event modifierFlags] & NSCommandKeyMask))
        return NO;

    NSKeyboardBinding *binding = [[NSKeyboardBindingManager
            defaultKeyBindingManager]
            keyBindingWithString: [event charactersIgnoringModifiers]
                   modifierFlags: [event modifierFlags]];
    NSArray *selectorNames = [binding selectorNames];

    if (selectorNames != nil) {
        if (![_client respondsToSelector: @selector(doCommandBySelector:)])
            return NO;
        for (NSString *name in selectorNames)
            [_client doCommandBySelector: NSSelectorFromString(name)];
        return YES;
    }

    NSString *text = [event characters];
    if (([event modifierFlags] & NSControlKeyMask) || !isInsertableText(text))
        return NO;
    if (![_client respondsToSelector: @selector(insertText:replacementRange:)])
        return NO;
    [_client insertText: text replacementRange: NSMakeRange(NSNotFound, 0)];
    return YES;
}

#if __BLOCKS__
// Private variants of -handleEvent:. -handleEvent: runs the input method and
// then the keyboard layout (key bindings and text insertion); these run one
// stage each, or both with the result delivered to a block. On macOS 26.7.3
// the blocks run before the methods return (test
// appkit-text-input-context-private.m).
- (void) handleEvent: (NSEvent *) event completionHandler: (void (^)(BOOL handled)) completionHandler {
    BOOL handled = [self handleEvent: event];

    if (completionHandler != nil)
        completionHandler(handled);
}

// Input methods run in the window system backend, which delivers composed
// text through -updateComposition:selection: and -commitComposition:, never
// through key events handed to the context. So the input method stage handles
// no event here, as on macOS when no input method is selected.
- (void) handleEventByInputMethod: (NSEvent *) event completionHandler: (void (^)(BOOL handled)) completionHandler {
    if (completionHandler != nil)
        completionHandler(NO);
}
#endif /* __BLOCKS__ */

- (BOOL) handleEventByKeyboardLayout: (NSEvent *) event {
    return [self handleEvent: event];
}

// Tells the window system backend, if it has an input method, that its
// candidate window belongs somewhere else now.
- (void) notifyDisplayOfCandidateRectChange {
    NSWindow *window = [(NSView *) _client isKindOfClass: [NSView class]]
            ? [(NSView *) _client window] : nil;
    NSDisplay *display = [NSDisplay currentDisplay];

    if (window != nil &&
        [display respondsToSelector: @selector(textInputCandidateRectChangedInWindow:)])
        [display textInputCandidateRectChangedInWindow: window];
}

+ (NSString *) localizedNameForInputSource: (NSTextInputSourceIdentifier) inputSourceIdentifier {
    return @"U.S.";
}

+ (NSString *) localeForInputSource: (NSTextInputSourceIdentifier) inputSourceIdentifier {
    return inputSourceIdentifier != nil ? [[NSLocale currentLocale] localeIdentifier] : nil;
}

- (NSTextInputSourceIdentifier) selectedKeyboardInputSource {
    return @"com.apple.keylayout.US";
}

// Private class methods that Mac Catalyst (UIKit-for-Mac) clients send. Both are
// accepted and ignored (GUESS, no public header or doc names them): the first
// says whether UIKeyCommand events are routed through the text input context,
// the second whether the event being dispatched is a UIKeyCommand event.
// Nothing in Cocotron consumes either value. Deliberately not declared in any
// header. NEEDS-REAL-MAC to confirm the semantics.
+ (void)setHandleUIKeyCommandEvent:(BOOL)flag {
}

+ (void)setIsUIKeyCommandEvent:(BOOL)flag {
}

- (void) setSelectedKeyboardInputSource: (NSTextInputSourceIdentifier) inputSourceIdentifier {
}

- (NSArray *) keyboardInputSources {
    return [NSArray arrayWithObject: @"com.apple.keylayout.US"];
}

// Kept as an associated value, like the composition selection below: the instance variable layout is fixed.
static char allowedInputSourceLocalesKey;

- (NSArray *) allowedInputSourceLocales {
    return objc_getAssociatedObject(self, &allowedInputSourceLocalesKey);
}

- (void) setAllowedInputSourceLocales: (NSArray *) locales {
    objc_setAssociatedObject(self, &allowedInputSourceLocalesKey, locales,
                             OBJC_ASSOCIATION_COPY);
}

@end

@implementation NSTextInputContext (BackendInputMethod)

static char compositionSelectionKey;

// The caret inside the composition last sent to the client. The context has no
// instance variable for it (see AppKit/NSTextInput.h), so it is kept as an
// associated value.
- (NSRange) compositionSelection {
    NSValue *value = objc_getAssociatedObject(self, &compositionSelectionKey);

    return value != nil ? [value rangeValue] : NSMakeRange(0, 0);
}

- (void) setCompositionSelection: (NSRange) range {
    objc_setAssociatedObject(self, &compositionSelectionKey,
                             [NSValue valueWithRange: range],
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

+ (NSTextInputContext *) inputContextForWindow: (NSWindow *) window {
    NSResponder *responder = [window firstResponder];

    if ([responder respondsToSelector: @selector(inputContext)])
        return [(id) responder inputContext];
    return nil;
}

- (void) updateComposition: (NSString *) text selection: (NSRange) selection {
    if ([text length] == 0) {
        [self cancelComposition];
        return;
    }
    if (![_client respondsToSelector:
            @selector(setMarkedText:selectedRange:replacementRange:)])
        return;
    if (selection.location > [text length])
        selection.location = [text length];
    if (NSMaxRange(selection) > [text length])
        selection.length = [text length] - selection.location;
    [self setCompositionSelection: selection];
    [_client setMarkedText: text
             selectedRange: selection
          replacementRange: NSMakeRange(NSNotFound, 0)];
    [self notifyDisplayOfCandidateRectChange];
}

- (void) cancelComposition {
    if (![_client respondsToSelector: @selector(hasMarkedText)] ||
        ![_client hasMarkedText])
        return;
    // Empty marked text removes the composition from the client's text.
    [_client setMarkedText: @""
             selectedRange: NSMakeRange(0, 0)
          replacementRange: NSMakeRange(NSNotFound, 0)];
    if ([_client hasMarkedText])
        [_client unmarkText];
    [self setCompositionSelection: NSMakeRange(0, 0)];
}

- (void) commitComposition: (NSString *) text {
    if ([text length] == 0 ||
        ![_client respondsToSelector: @selector(insertText:replacementRange:)])
        return;
    [_client insertText: text replacementRange: NSMakeRange(NSNotFound, 0)];
    [self setCompositionSelection: NSMakeRange(0, 0)];
    [self notifyDisplayOfCandidateRectChange];
}

- (NSRect) candidateRectOnScreen {
    if (![_client respondsToSelector:
            @selector(firstRectForCharacterRange:actualRange:)] ||
        ![_client respondsToSelector: @selector(hasMarkedText)] ||
        ![_client hasMarkedText] ||
        ![_client respondsToSelector: @selector(markedRange)])
        return NSZeroRect;

    NSRange range = [_client markedRange];
    if (range.location >= NSNotFound)
        return NSZeroRect;
    NSUInteger caretOffset = [self compositionSelection].location;
    if (caretOffset > range.length)
        caretOffset = range.length;
    if (caretOffset >= NSNotFound - range.location)
        return NSZeroRect;
    range = NSMakeRange(range.location + caretOffset, 0);
    NSRange actual = NSMakeRange(NSNotFound, 0);
    return [_client firstRectForCharacterRange: range actualRange: &actual];
}

@end

// Values observed on macOS 26.1 (black-box probe of the exported symbols).
NSString *const NSTextInputMarkedCandidatesForSearchAttributeName = @"NSTextInputMarkedCandidatesForSearch";
