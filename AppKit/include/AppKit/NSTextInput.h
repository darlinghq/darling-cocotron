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
#import <Foundation/NSGeometry.h>
#import <AppKit/AppKitIvarLayout.h>
#import <Foundation/NSRange.h>
#import <Foundation/NSObject.h>
#import <AppKit/AppKitExport.h>

APPKIT_EXPORT NSString *const NSTextInputContextKeyboardSelectionDidChangeNotification;

typedef NSString *NSTextInputSourceIdentifier;

@class NSEvent;
@protocol NSTextInputClient;

// There is no input method, so a context turns key events into text and
// commands for its client through the key bindings.
@interface NSTextInputContext : NSObject {
    id _client;
    NS_LEGACY_IVAR_PAD(_NSTextInputContextReserved, 36)
    NS_EXTRA_IVARS_BEGIN(NSTextInputContext)
        BOOL _acceptsGlyphInfo;
        BOOL _acceptsGlyphInfoSet;
    NS_EXTRA_IVARS_END(NSTextInputContext)
}

// The context of the key window's first responder, or nil.
+ (NSTextInputContext *) currentInputContext;
+ (NSString *) localizedNameForInputSource: (NSTextInputSourceIdentifier) inputSourceIdentifier;
// Not in the public headers (GUESS from one application's use: it sends hasPrefix: to the result, so a string). There is one
// input source here, so this answers the user's current locale identifier.
+ (NSString *) localeForInputSource: (NSTextInputSourceIdentifier) inputSourceIdentifier;
- (instancetype) initWithClient: (id<NSTextInputClient>) client;
@property(readonly) id<NSTextInputClient> client;

- (BOOL) handleEvent: (NSEvent *) event;
- (void) activate;
- (void) deactivate;
- (void) discardMarkedText;
- (void) invalidateCharacterCoordinates;
@property BOOL acceptsGlyphInfo;
- (void) textInputClientDidUpdateSelection API_AVAILABLE(macos(10.15));
- (void) textInputClientWillStartScrollingOrZooming API_AVAILABLE(macos(10.15));
- (void) textInputClientDidScroll API_AVAILABLE(macos(10.15));
- (void) textInputClientDidEndScrollingOrZooming API_AVAILABLE(macos(10.15));
- (NSTextInputSourceIdentifier) selectedKeyboardInputSource;
- (void) setSelectedKeyboardInputSource: (NSTextInputSourceIdentifier) inputSourceIdentifier;
- (NSArray *) keyboardInputSources;
// The locales of the input sources allowed while the context is active; nil, the default, allows all.
// Stored only: the input source is the host's, and it is not switched or filtered by locale here.
@property(copy) NSArray<NSString *> *allowedInputSourceLocales;

@end

@protocol NSTextInput
- (NSRect) firstRectForCharacterRange: (NSRange) range;
- (NSUInteger) characterIndexForPoint: (NSPoint) point;
@end
