#include <AppKit/NSTextInput.h>
#include <AppKit/NSTextInput_Internal.h>
#import <AppKit/NSEvent.h>
#import <AppKit/NSTextInputClient.h>
#import <AppKit/NSKeyboardBinding.h>
#import <AppKit/NSKeyboardBindingManager.h>

NSString *const NSTextInputContextKeyboardSelectionDidChangeNotification = @"NSTextInputContextKeyboardSelectionDidChangeNotification";

NSString *const NSTextInputReplacementRangeAttributeName = @"NSTextInputReplacementRangeAttributeName";

@implementation NSTextInputContext

- (instancetype) initWithClient: (id<NSTextInputClient>) client {
    self = [super init];
    if (self != nil) {
        // The client owns its input context, so do not retain it.
        _darlingClient = client;
    }
    return self;
}

- (void) dealloc {
    [_darlingAllowedInputSourceLocales release];
    [super dealloc];
}

- (id<NSTextInputClient>) client {
    return _darlingClient;
}

- (NSArray *) allowedInputSourceLocales {
    return _darlingAllowedInputSourceLocales;
}

- (void) setAllowedInputSourceLocales: (NSArray *) locales {
    locales = [locales copy];
    [_darlingAllowedInputSourceLocales release];
    _darlingAllowedInputSourceLocales = locales;
}

- (void) activate {
    _darlingActive = YES;
}

- (void) deactivate {
    if (_darlingActive)
        [self discardMarkedText];
    _darlingActive = NO;
}

// There is no input method server: a key either stands for commands, as set in
// the key bindings, or types its characters.
- (BOOL) handleEvent: (NSEvent *) event {
    id client = _darlingClient;

    if ([event type] != NSKeyDown || client == nil)
        return NO;

    NSKeyboardBinding *binding = [[NSKeyboardBindingManager
            defaultKeyBindingManager]
            keyBindingWithString: [event charactersIgnoringModifiers]
                   modifierFlags: [event modifierFlags]];
    NSArray *selectorNames = [binding selectorNames];

    if (selectorNames != nil) {
        for (NSString *name in selectorNames)
            [client doCommandBySelector: NSSelectorFromString(name)];
        return YES;
    }

    if ([event modifierFlags] & NSCommandKeyMask)
        return NO;

    // Function keys and control characters type nothing.
    NSString *characters = [event characters];
    NSUInteger i, length = [characters length];
    NSMutableString *text = [NSMutableString stringWithCapacity: length];

    for (i = 0; i < length; i++) {
        unichar c = [characters characterAtIndex: i];
        if (c >= ' ' && c != 0x7f && (c < 0xF700 || c > 0xF8FF))
            [text appendFormat: @"%C", c];
    }
    if ([text length] == 0)
        return NO;

    if ([client respondsToSelector: @selector(insertText:replacementRange:)])
        [client insertText: text
                replacementRange: NSMakeRange(NSNotFound, 0)];
    else
        [client insertText: text];
    return YES;
}

- (void) discardMarkedText {
    if ([_darlingClient respondsToSelector: @selector(unmarkText)])
        [(id) _darlingClient performSelector: @selector(unmarkText)];
}

@end
