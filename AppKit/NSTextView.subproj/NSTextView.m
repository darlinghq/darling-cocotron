/* Copyright (c) 2006-2007 Christopher J. W. Lloyd <cjwl@objc.net>

 Permission is hereby granted, free of charge, to any person obtaining a copy of
 this software and associated documentation files (the "Software"), to deal in
 the Software without restriction, including without limitation the rights to
 use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies
 of the Software, and to permit persons to whom the Software is furnished to do
 so, subject to the following conditions:

 The above copyright notice and this permission notice shall be included in all
 copies or substantial portions of the Software.

 THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
 IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
 FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
 AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
 LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
 OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
 SOFTWARE. */
#import <AppKit/NSTextFinder.h>
#import "NSTextViewSharedData.h"
#import "NSFindSearch.h"
#import <AppKit/NSApplication.h>
#import <AppKit/NSAttributedString.h>
#import <AppKit/NSClipView.h>
#import <AppKit/NSMutableAttributedString.h>
#import <AppKit/NSShadow.h>
#import <AppKit/NSSharingService.h>
#import <AppKit/NSTouchBar.h>
#import <AppKit/NSTextContentManager.h>
#import <AppKit/NSTextRange.h>
#import <AppKit/NSTextLayoutManager.h>
#import <AppKit/NSColor.h>
#import <AppKit/NSControl.h>
#import <AppKit/NSController.h>
#import <AppKit/NSCursor.h>
#import <AppKit/NSDisplay.h>
#import <AppKit/NSDragging.h>
#import <AppKit/NSEvent.h>
#import <AppKit/NSFont.h>
#import <AppKit/NSFontManager.h>
#import <AppKit/NSGraphics.h>
#import <AppKit/NSGraphicsContext.h>
#import <AppKit/NSGraphicsStyle.h>
#import <AppKit/NSImage.h>
#import <AppKit/NSLayoutManager.h>
#import <AppKit/NSMenu.h>
#import <AppKit/NSMenuItem.h>
#import <AppKit/NSPasteboard.h>
#import <AppKit/NSRaise.h>
#import <AppKit/NSRichTextReader.h>
#import <AppKit/NSRichTextWriter.h>
#import <AppKit/UIFontUnwrap.h>
#import <AppKit/NSRulerMarker.h>
#import <AppKit/NSRulerView.h>
#import <AppKit/NSScrollView.h>
#import <AppKit/AKSpellEngines.h>
#import <AppKit/NSSpellChecker.h>
#import <AppKit/NSStringDrawing.h>
#import <AppKit/NSTextContainer.h>
#import <AppKit/NSTextStorage.h>
#import <AppKit/NSTextTab.h>
#import <AppKit/NSTextView.h>
#import <AppKit/NSWindow.h>
#import <AppKit/NSWorkspace.h>
#import <Foundation/NSKeyedArchiver.h>

#import "NSRulerMarker+NSTextExtensions.h"
#import <AppKit/NSTextView+Placeholder.h>
#import <AppKit/NSLinkedOnOrAfter.h>
#import "NSTextInspectorBarView.h"
#import "NSUndoTextOperation.h"
#import "NSKillRing-Private.h"
#import <AppKit/NSPrivateConstants.h>

NSString *const NSOldSelectedCharacterRange = @"NSOldSelectedCharacterRange";
NSString *const NSAllRomanInputSourcesLocaleIdentifier =
        @"NSAllRomanInputSourcesLocaleIdentifier";
NSString *const NSTouchBarItemIdentifierTextStyle =
        @"NSTouchBarItemIdentifierTextStyle";
NSString *const NSTouchBarItemIdentifierTextAlignment =
        @"NSTouchBarItemIdentifierTextAlignment";
NSString *const NSTouchBarItemIdentifierTextColorPicker =
        @"NSTouchBarItemIdentifierTextColorPicker";
NSString *const NSTouchBarItemIdentifierTextList =
        @"NSTouchBarItemIdentifierTextList";
// Values observed on macOS 26.1 (black-box probe of the public constants).
NSString *const NSTouchBarItemIdentifierTextFormat =
        @"NSTouchBarItemIdentifierTextFormat";

@interface NSLayoutManager (NSLayoutManager_visualKeyboardMovement)
- (NSRange) _softLineRangeForCharacterAtIndex: (NSUInteger) location;
@end

@interface NSTextContainer (NSTextContainer_textViewTracking)
- (void) _resizeToTextView;
@end

@interface NSTextView (NSTextView_textCompletion)
- (void) endUserCompletion;
@end

@interface NSTextView ()
- (void) _updateInspectorBar;
- (void) _detachInspectorBar;
- (NSArray *) _textViewsSharingLayoutManager;
- (void) _takeInspectorBarSetting;
- (void) _drawPlaceholderForEmptyText;
// NSTextKit2.m: a view that uses TextKit 2 draws, and places the caret, from its text layout manager; NO for other views.
- (BOOL) _drawTextWithTextLayoutManagerInRect: (NSRect) rect usingViewport: (BOOL) usingViewport;
- (BOOL) _textLayoutManagerViewRect: (NSRect *) result forCharacterRange: (NSRange) range;
- (NSUInteger) _linkedCharacterIndexAtPoint: (NSPoint) point;
- (NSUInteger) glyphIndexForPoint: (NSPoint) point
        fractionOfDistanceThroughGlyph: (CGFloat *) fraction;
- (NSUInteger) _insertionIndexForPoint: (NSPoint) point;
- (void) _updateTypingAttributes;
- (void) _updateTextKit2ObjectsForReplacedContainer; // NSTextKit2.m
// NSTextKit2.m: a view on a TextKit 2 stack that a client built (its container has a text layout manager).
- (BOOL) _usesTextKit2;
- (BOOL) _usesClientTextKit2Stack;
- (void) _leaveMovedClientTextKit2Stack;
- (BOOL) _replaceClientTextKit2TextStorage: (NSTextStorage *) textStorage;
- (void) _retainClientTextKit2Storage: (NSTextStorage *) storage;
- (NSTextStorage *) _textStorageOfContainer: (NSTextContainer *) container;
- (NSLayoutManager *) _clientTextKit2LayoutManager;
- (NSLayoutManager *) _backingLayoutManager;
- (void) _setDefaultSettings;
- (void) _applyTypedTextSubstitutionsForRange: (NSRange) typed;
- (void) _pasteRestrictedToTypes: (NSArray *) types;
- (void) _applySharedData: (NSTextViewSharedData *) sharedData;
- (void) _clearMarkedText;
- (BOOL) _delegateChangeTextInRanges: (NSArray *) ranges
                   replacementStrings: (NSArray *) strings;
- (void) _replaceCharactersInRange: (NSRange) range
                        withString: (id) string
               useTypingAttributes: (BOOL) useTypingAttributes
            allowsTypingCoalescing: (BOOL) allowsTypingCoalescing;
// Same as above, with allowsTypingCoalescing = YES
- (void) _replaceCharactersInRange: (NSRange) range
                        withString: (id) string
               useTypingAttributes: (BOOL) useTypingAttributes;
// Same as above, with useTypingAttributes = YES
- (void) _replaceCharactersInRange: (NSRange) range withString: (id) string;
- (void) _replaceCharactersInRange: (NSRange) range
                        withString: (id) string
            allowsTypingCoalescing: (BOOL) allowsTypingCoalescing;

- (NSArray *) _delegateChangeSelectionFromRanges: (NSArray *) from
                                        toRanges: (NSArray *) to;

- (void) _continuousSpellCheckWithInvalidatedRange: (NSRange) range;
- (void) _continuousSpellCheck;
- (void) _registerAttributesUndoForRange: (NSRange) range;
- (void) _registerUndoForRange: (NSRange) range newLength: (NSUInteger) newLength typing: (BOOL) typing marked: (BOOL) marked;
- (BOOL) _commandShouldChangeTextInRange: (NSRange) range replacementString: (NSString *) string;
- (BOOL) _commandShouldChangeTextInRanges: (NSArray *) ranges replacementStrings: (NSArray *) strings;
- (void) _changeAlignment: (NSTextAlignment) alignment range: (NSRange) range;
@end

static NSPanel *s_findPanel = nil;
static NSTextField *s_findField = nil;
static id s_findTarget = nil;

@implementation _NSFindPanelController

+ (void) showFindPanelForTarget: (id) target {
    s_findTarget = target;
    NSPasteboard *findPboard = [NSPasteboard pasteboardWithName: NSFindPboard];

    if (s_findPanel == nil) {
        NSRect frame = NSMakeRect(200, 200, 360, 110);
        s_findPanel = [[NSPanel alloc] initWithContentRect: frame
                                                 styleMask: NSTitledWindowMask | NSClosableWindowMask | NSUtilityWindowMask
                                                   backing: NSBackingStoreBuffered
                                                     defer: NO];
        [s_findPanel setTitle: @"Find"];

        NSView *content = [s_findPanel contentView];

        NSTextField *label = [[[NSTextField alloc] initWithFrame: NSMakeRect(15, 65, 50, 20)] autorelease];
        [label setStringValue: @"Find:"];
        [label setEditable: NO];
        [label setSelectable: NO];
        [label setBezeled: NO];
        [label setDrawsBackground: NO];
        [content addSubview: label];

        s_findField = [[NSTextField alloc] initWithFrame: NSMakeRect(70, 65, 270, 24)];
        [s_findField setTarget: self];
        [s_findField setAction: @selector(findNext:)];
        [content addSubview: s_findField];

        NSButton *prevBtn = [[[NSButton alloc] initWithFrame: NSMakeRect(140, 15, 90, 30)] autorelease];
        [prevBtn setTitle: @"Previous"];
        [prevBtn setTarget: self];
        [prevBtn setAction: @selector(findPrevious:)];
        [content addSubview: prevBtn];

        NSButton *nextBtn = [[[NSButton alloc] initWithFrame: NSMakeRect(240, 15, 90, 30)] autorelease];
        [nextBtn setTitle: @"Next"];
        [nextBtn setTarget: self];
        [nextBtn setAction: @selector(findNext:)];
        [nextBtn setKeyEquivalent: @"\r"];
        [content addSubview: nextBtn];
    }

    NSString *initialText = @"";
    if ([target selectedRange].length > 0) {
        initialText = [[target string] substringWithRange: [target selectedRange]];
    } else {
        initialText = [findPboard stringForType: NSStringPboardType] ?: @"";
    }
    [s_findField setStringValue: initialText];
    [s_findPanel center];
    [s_findPanel makeKeyAndOrderFront: nil];
    [s_findPanel makeFirstResponder: s_findField];
    [s_findField selectText: nil];
}

+ (void) hideFindPanelForTarget: (id) target {
    if (s_findTarget == target)
        [s_findPanel orderOut: nil];
}

+ (void) forgetTarget: (id) target {
    if (s_findTarget == target)
        s_findTarget = nil;
}

+ (void) findNext: (id) sender {
    NSString *text = [s_findField stringValue];
    if ([text length] > 0) {
        NSPasteboard *findPboard = [NSPasteboard pasteboardWithName: NSFindPboard];
        [findPboard declareTypes: [NSArray arrayWithObject: NSStringPboardType] owner: nil];
        [findPboard setString: text forType: NSStringPboardType];
    }
    NSMenuItem *dummy = [[[NSMenuItem alloc] initWithTitle: @"" action: NULL keyEquivalent: @""] autorelease];
    [dummy setTag: NSFindPanelActionNext];
    [s_findTarget performFindPanelAction: dummy];
}

+ (void) findPrevious: (id) sender {
    NSString *text = [s_findField stringValue];
    if ([text length] > 0) {
        NSPasteboard *findPboard = [NSPasteboard pasteboardWithName: NSFindPboard];
        [findPboard declareTypes: [NSArray arrayWithObject: NSStringPboardType] owner: nil];
        [findPboard setString: text forType: NSStringPboardType];
    }
    NSMenuItem *dummy = [[[NSMenuItem alloc] initWithTitle: @"" action: NULL keyEquivalent: @""] autorelease];
    [dummy setTag: NSFindPanelActionPrevious];
    [s_findTarget performFindPanelAction: dummy];
}

@end

// An override of -selectionRangeForProposedRange:granularity: may answer NSNotFound, which must not become the anchor of a selection.
static NSRange NSTextViewKeepProposedIfNotFound(NSRange answer, NSRange proposed) {
    return answer.location == NSNotFound ? proposed : answer;
}

// The ranges of a selection cut to a text of the given length. A range whose location is NSNotFound has no place in the text and is
// left out; when none is left, or none was given, the selection becomes a caret where the fallback selection began, cut to the text.
// Logs the first cut with the call stack, so that whatever stored such a range is found.
static NSArray *NSTextViewFitRangesToLength(NSArray *ranges, NSUInteger textLength, NSArray *fallback, NSTextView *view) {
    NSMutableArray *fitted = [NSMutableArray arrayWithCapacity: [ranges count]];
    BOOL changed = NO;
    for (NSValue *value in ranges) {
        NSRange range = [value rangeValue];
        if (range.location == NSNotFound) {
            changed = YES;
            continue;
        }
        NSRange fit = NSMakeRange(MIN(range.location, textLength), 0);
        fit.length = MIN(range.length, textLength - fit.location);
        if (!NSEqualRanges(range, fit))
            changed = YES;
        [fitted addObject: [NSValue valueWithRange: fit]];
    }
    if (!changed && [ranges count] > 0)
        return ranges;

    static BOOL logged = NO;
    if (!logged) {
        logged = YES;
        NSLog(@"%@: a selection %@ does not fit the text of %lu characters and was cut to it, from %@", [view class], ranges,
              (unsigned long) textLength, [NSThread callStackSymbols]);
    }
    if ([fitted count] > 0)
        return fitted;

    NSUInteger caret = 0;
    if ([fallback count] > 0 && [[fallback objectAtIndex: 0] rangeValue].location != NSNotFound)
        caret = MIN([[fallback objectAtIndex: 0] rangeValue].location, textLength);
    return [NSArray arrayWithObject: [NSValue valueWithRange: NSMakeRange(caret, 0)]];
}

// A selection does not begin inside a composed character sequence (an emoji sequence, a letter and its marks): one that
// would is widened to the start of that sequence, and to the end of the one it ends in. A caret moves to the start. A
// selection that begins between sequences stays as asked. Black-box observation on macOS 26.7.3.
// Test: appkit-textview-sequence-selection.m
static NSRange NSTextViewRangeFromSequenceStart(NSRange range, NSString *string) {
    NSUInteger length = [string length];
    if (range.location == NSNotFound || range.location >= length)
        return range;
    NSUInteger start = [string rangeOfComposedCharacterSequenceAtIndex: range.location].location;
    if (start == range.location)
        return range;
    if (range.length == 0)
        return NSMakeRange(start, 0);
    NSUInteger end = NSMaxRange(range);
    if (end < length) {
        NSRange last = [string rangeOfComposedCharacterSequenceAtIndex: end];
        if (last.location < end)
            end = NSMaxRange(last);
    }
    return NSMakeRange(start, end - start);
}

// The same for all ranges of a selection; those that then overlap become one.
static NSArray *NSTextViewRangesFromSequenceStarts(NSArray *ranges, NSString *string) {
    NSMutableArray *result = [NSMutableArray arrayWithCapacity: [ranges count]];
    BOOL changed = NO;
    for (NSValue *value in ranges) {
        NSRange range = [value rangeValue];
        NSRange whole = NSTextViewRangeFromSequenceStart(range, string);
        if (!NSEqualRanges(range, whole))
            changed = YES;
        if (changed && [result count] > 0) {
            NSRange previous = [[result lastObject] rangeValue];
            if (NSIntersectionRange(previous, whole).length > 0) {
                whole = NSUnionRange(previous, whole);
                [result removeLastObject];
            }
        }
        [result addObject: [NSValue valueWithRange: whole]];
    }
    return changed ? result : ranges;
}

BOOL _NSFindPanelSearch(NSString *fullText, NSRange currentRange, BOOL backwards, NSRange *found) {
    NSString *findString = [[NSPasteboard pasteboardWithName: NSFindPboard] stringForType: NSStringPboardType];
    if ([findString length] == 0) {
        NSBeep();
        return NO;
    }

    NSUInteger totalLen = [fullText length];
    if (totalLen == 0) return NO;

    NSRange searchRange;
    NSStringCompareOptions options = NSCaseInsensitiveSearch;

    if (!backwards) {
        NSUInteger start = NSMaxRange(currentRange);
        if (start < totalLen) {
            searchRange = NSMakeRange(start, totalLen - start);
        } else {
            searchRange = NSMakeRange(0, totalLen);
        }
    } else {
        options |= NSBackwardsSearch;
        NSUInteger end = currentRange.location;
        if (end > 0) {
            searchRange = NSMakeRange(0, end);
        } else {
            searchRange = NSMakeRange(0, totalLen);
        }
    }

    NSRange match = [fullText rangeOfString: findString options: options range: searchRange];
    if (match.location == NSNotFound) {
        searchRange = NSMakeRange(0, totalLen);
        match = [fullText rangeOfString: findString options: options range: searchRange];
    }

    if (match.location == NSNotFound) {
        NSBeep();
        return NO;
    }
    *found = match;
    return YES;
}

@interface NSApplication (NSTextViewSpeech)
- (void) speakString: (NSString *) string;
- (void) stopSpeaking: (id) sender;
@end

// UIFoundation has these.
extern NSString *const NSTextHighlightStyleAttributeName;
extern NSString *const NSTextHighlightStyleDefault;
extern NSString *const NSTextHighlightColorSchemeAttributeName;
extern NSString *const NSTextHighlightColorSchemeDefault;

@implementation NSTextView

- (void) configureMenu {
    static NSMenu *menu = nil;

    if (menu == nil) {
        menu = [[NSMenu alloc] initWithTitle: @""];
        [menu addItemWithTitle: NSLocalizedStringFromTableInBundle(
                                        @"Cut", nil,
                                        [NSBundle
                                                bundleForClass: [NSTextView
                                                                        class]],
                                        @"Cut the selection")
                        action: @selector(cut:)
                 keyEquivalent: @""];
        [menu addItemWithTitle: NSLocalizedStringFromTableInBundle(
                                        @"Copy", nil,
                                        [NSBundle
                                                bundleForClass: [NSTextView
                                                                        class]],
                                        @"Copy the selection")
                        action: @selector(copy:)
                 keyEquivalent: @""];
        [menu addItemWithTitle: NSLocalizedStringFromTableInBundle(
                                        @"Paste", nil,
                                        [NSBundle
                                                bundleForClass: [NSTextView
                                                                        class]],
                                        @"Paste the selection")
                        action: @selector(paste:)
                 keyEquivalent: @""];
        [menu addItem: [NSMenuItem separatorItem]];
        [menu addItemWithTitle: NSLocalizedStringFromTableInBundle(
                                        @"Select All", nil,
                                        [NSBundle
                                                bundleForClass: [NSTextView
                                                                        class]],
                                        @"Select all the content")
                        action: @selector(selectAll:)
                 keyEquivalent: @""];
    }
    [self setMenu: menu];
}

- (void) encodeWithCoder: (NSCoder *) coder {
    [super encodeWithCoder: coder];
    if (![coder allowsKeyedCoding])
        return;
    NSTextViewSharedData *shared = [[[NSTextViewSharedData alloc] initWithTextView: self] autorelease];
    [coder encodeObject: shared forKey: @"NSSharedData"];
    [coder encodeObject: [self textContainer] forKey: @"NSTextContainer"];
    [coder encodeConditionalObject: [self delegate] forKey: @"NSDelegate"];
    [coder encodeInt: ([self isHorizontallyResizable] ? 1 : 0) | ([self isVerticallyResizable] ? 2 : 0) forKey: @"NSTVFlags"];
}

- (void) _setTextStorage: (NSTextStorage *) storage {
    if (storage == nil && ![self _usesClientTextKit2Stack]) {
        // The view takes the setting of the views already there now: when the storage arrives, the first of them takes it
        // from this one.
        if ([[self _textViewsSharingLayoutManager] count] > 1)
            [self _takeInspectorBarSetting];
        return;
    }
    [self _retainClientTextKit2Storage: storage];
    // A view that owns its text network keeps owning it when the storage changes.
    if (NS_EXTRA(NSTextView, self)->_ownsTextStorage) {
        [storage retain];
        [NS_EXTRA(NSTextView, self)->_textStorage release];
    }
    NS_EXTRA(NSTextView, self)->_textStorage = storage;

    NSMutableDictionary *typingAttributes = nil;
    if ([NS_EXTRA(NSTextView, self)->_textStorage length] > 0) {
        typingAttributes = [[NS_EXTRA(NSTextView, self)->_textStorage attributesAtIndex: 0
                                             effectiveRange: NULL] mutableCopy];
    } else {
        typingAttributes = [[NSMutableDictionary alloc] init];
    }
    if (NS_EXTRA(NSTextView, self)->_font && ![typingAttributes objectForKey: NSFontAttributeName]) {
        [typingAttributes setObject: NS_EXTRA(NSTextView, self)->_font forKey: NSFontAttributeName];
    }
    if (NS_EXTRA(NSTextView, self)->_textColor && ![typingAttributes objectForKey: NSForegroundColorAttributeName]) {
        [typingAttributes setObject: NS_EXTRA(NSTextView, self)->_textColor
                             forKey: NSForegroundColorAttributeName];
    }

    [NS_EXTRA(NSTextView, self)->_typingAttributes release];
    NS_EXTRA(NSTextView, self)->_typingAttributes = typingAttributes;

    [NS_EXTRA(NSTextView, self)->_defaultParagraphStyle release];
    if ([typingAttributes objectForKey: NSParagraphStyleAttributeName]) {
        NS_EXTRA(NSTextView, self)->_defaultParagraphStyle = [[typingAttributes
                objectForKey: NSParagraphStyleAttributeName] copy];
    } else {
        NS_EXTRA(NSTextView, self)->_defaultParagraphStyle =
                [[NSParagraphStyle defaultParagraphStyle] copy];
    }
    // After the storage is taken: every move of a container to another layout manager ends here.
    [self _leaveMovedClientTextKit2Stack];
    [self _takeInspectorBarSetting];
}

- (void) replaceTextStorage: (NSTextStorage *) textStorage {
    if ([self _replaceClientTextKit2TextStorage: textStorage])
        return;
    NSLayoutManager *layoutManager = [self _backingLayoutManager];
    if (layoutManager)
        [layoutManager replaceTextStorage: textStorage];
    else
        [self _setTextStorage: textStorage];
}

- initWithCoder: (NSCoder *) coder {
    [super initWithCoder: coder];

    if ([coder allowsKeyedCoding]) {
        NSKeyedUnarchiver *keyed = (NSKeyedUnarchiver *) coder;
        unsigned flags = [keyed decodeIntForKey: @"NSTVFlags"];
        NSTextViewSharedData *sharedData =
                [keyed decodeObjectForKey: @"NSSharedData"];

        NS_EXTRA(NSTextView, self)->_textContainer =
                [[keyed decodeObjectForKey: @"NSTextContainer"] retain];
        [NS_EXTRA(NSTextView, self)->_textContainer setTextView: self];
        NS_EXTRA(NSTextView, self)->_textContainerInset = NSMakeSize(4, 4);

        NSLayoutManager *lm = [NS_EXTRA(NSTextView, self)->_textContainer layoutManager];
        if (lm != nil) {
            NS_EXTRA(NSTextView, self)->_textStorage = [[lm textStorage] retain];
            if (NS_EXTRA(NSTextView, self)->_textStorage != nil) {
                [NS_EXTRA(NSTextView, self)->_textStorage addLayoutManager: lm];
            }
        }
        NS_EXTRA(NSTextView, self)->_ownsTextStorage = YES;

        NS_EXTRA(NSTextView, self)->_delegate = [keyed decodeObjectForKey: @"NSDelegate"];

        NS_EXTRA(NSTextView, self)->_isEditable = [sharedData isEditable];
        NS_EXTRA(NSTextView, self)->_isSelectable = [sharedData isSelectable];
        NS_EXTRA(NSTextView, self)->_isRichText = [sharedData isRichText];
        NS_EXTRA(NSTextView, self)->_allowsUndo = [sharedData allowsUndo];

        NS_EXTRA(NSTextView, self)->_backgroundColor = [[sharedData backgroundColor] retain];
        NS_EXTRA(NSTextView, self)->_drawsBackground = [sharedData drawsBackground];
        NS_EXTRA(NSTextView, self)->_font = [[NSFont userFontOfSize: 0] retain];
        NS_EXTRA(NSTextView, self)->_textColor = [[NSColor textColor] copy];

        NS_EXTRA(NSTextView, self)->_textAlignment = [[sharedData defaultParagraphStyle] alignment];
        NS_EXTRA(NSTextView, self)->_insertionPointColor = [[sharedData insertionColor] retain];

        NS_EXTRA(NSTextView, self)->_usesFontPanel = YES;
        [self _setDefaultSettings];
        [self _applySharedData: sharedData];

        NS_EXTRA(NSTextView, self)->_isFieldEditor = NO;
        NS_EXTRA(NSTextView, self)->_maxSize = [self bounds].size;
        NS_EXTRA(NSTextView, self)->_minSize = NSMakeSize(0, 0);

        NS_EXTRA(NSTextView, self)->_isHorizontallyResizable = ((flags & 0x01) != 0);
        NS_EXTRA(NSTextView, self)->_isVerticallyResizable = ((flags & 0x02) != 0);

        NS_EXTRA(NSTextView, self)->_selectedRanges = [[NSMutableArray alloc] init];
        [NS_EXTRA(NSTextView, self)->_selectedRanges
                addObject: [NSValue valueWithRange: NSMakeRange(0, 0)]];

        NS_EXTRA(NSTextView, self)->_rangeForUserCompletion = NSMakeRange(NSNotFound, 0);
        NS_EXTRA(NSTextView, self)->_selectedTextAttributes = [[NSDictionary
                dictionaryWithObjectsAndKeys:
                        [NSColor selectedTextColor],
                        NSForegroundColorAttributeName,
                        [NSColor selectedTextBackgroundColor],
                        NSBackgroundColorAttributeName, nil] retain];

        NSTextStorage *storage = [self textStorage];
        NSUInteger length = [storage length];
        // Text that was archived with a font and a colour keeps them.
        for (NSUInteger index = 0; index < length;) {
            NSRange run;
            NSDictionary *attributes = [storage attributesAtIndex: index effectiveRange: &run];
            if ([attributes objectForKey: NSFontAttributeName] == nil)
                [storage addAttribute: NSFontAttributeName value: NS_EXTRA(NSTextView, self)->_font range: run];
            if ([attributes objectForKey: NSForegroundColorAttributeName] == nil)
                [storage addAttribute: NSForegroundColorAttributeName value: NS_EXTRA(NSTextView, self)->_textColor range: run];
            index = NSMaxRange(run);
        }

        NSMutableDictionary *typingAttributes = length > 0
                ? [[storage attributesAtIndex: 0 effectiveRange: NULL] mutableCopy]
                : [[NSMutableDictionary alloc] init];
        if (![typingAttributes objectForKey: NSFontAttributeName]) {
            [typingAttributes setObject: NS_EXTRA(NSTextView, self)->_font forKey: NSFontAttributeName];
        }
        if (![typingAttributes objectForKey: NSForegroundColorAttributeName]) {
            [typingAttributes setObject: NS_EXTRA(NSTextView, self)->_textColor
                                 forKey: NSForegroundColorAttributeName];
        }
        NS_EXTRA(NSTextView, self)->_typingAttributes = typingAttributes;

        if ([typingAttributes objectForKey: NSParagraphStyleAttributeName]) {
            NS_EXTRA(NSTextView, self)->_defaultParagraphStyle = [[typingAttributes
                    objectForKey: NSParagraphStyleAttributeName] copy];
        } else {
            NS_EXTRA(NSTextView, self)->_defaultParagraphStyle =
                    [[NSParagraphStyle defaultParagraphStyle] copy];
        }
    } else {
        [NSException raise: NSInvalidArgumentException
                    format: @"-[%@ %s] is not implemented for coder %@",
                            [self class], sel_getName(_cmd), coder];
    }
    [self updateDragTypeRegistration];

    return self;
}

- (BOOL) acceptsGlyphInfo {
    return NS_EXTRA(NSTextView, self)->_acceptsGlyphInfo;
}

- (void) setAcceptsGlyphInfo: (BOOL) flag {
    NS_EXTRA(NSTextView, self)->_acceptsGlyphInfo = flag;
}

- (void) setNeedsDisplayInRect: (NSRect) rect avoidAdditionalLayout: (BOOL) avoidLayout {
    [self setNeedsDisplayInRect: rect];
}

- initWithFrame: (NSRect) frame textContainer: (NSTextContainer *) container {
    [super initWithFrame: frame];

    NS_EXTRA(NSTextView, self)->_textContainer = [container retain];
    [NS_EXTRA(NSTextView, self)->_textContainer setTextView: self];
    NS_EXTRA(NSTextView, self)->_textContainerInset = NSMakeSize(0, 0);

    NS_EXTRA(NSTextView, self)->_isEditable = YES;
    NS_EXTRA(NSTextView, self)->_isSelectable = YES;
    NS_EXTRA(NSTextView, self)->_isRichText = YES;
    NS_EXTRA(NSTextView, self)->_usesFontPanel = YES;
    // QUIRK: the background of a new text view follows the appearance in a program built with the 10.14 SDK or a later one
    // (textBackgroundColor); in an older one it is a fixed white, under DarkAqua too, with black text. Not documented.
    // Evidence: black-box observation on macOS 10.14.4 (tier 2) of -backgroundColor and of the text drawn, with the same
    // program stamped 10.6, 10.13, 10.14 and 10.15. Test: tests/appkit-dark-control-parts.m
    BOOL followsAppearance = NSProgramLinkedOnOrAfterSDK(NS_SDK_VERSION_MACOSX_10_14);
    NS_EXTRA(NSTextView, self)->_backgroundColor =
            [(followsAppearance ? [NSColor textBackgroundColor] : [NSColor whiteColor]) copy];
    NS_EXTRA(NSTextView, self)->_drawsBackground = YES;
    NS_EXTRA(NSTextView, self)->_font = [[NSFont userFontOfSize: 0] retain];
    NS_EXTRA(NSTextView, self)->_textColor = [(followsAppearance ? [NSColor textColor] : [NSColor blackColor]) copy];
    NS_EXTRA(NSTextView, self)->_textAlignment = NSLeftTextAlignment;
    NS_EXTRA(NSTextView, self)->_insertionPointColor = [(followsAppearance ? [NSColor textColor] : [NSColor blackColor]) copy];
    NS_EXTRA(NSTextView, self)->_isFieldEditor = NO;
    NS_EXTRA(NSTextView, self)->_maxSize = [self bounds].size;
    NS_EXTRA(NSTextView, self)->_isHorizontallyResizable = NO;
    NS_EXTRA(NSTextView, self)->_isVerticallyResizable = YES;
    NS_EXTRA(NSTextView, self)->_selectedRanges = [[NSMutableArray alloc] init];
    [NS_EXTRA(NSTextView, self)->_selectedRanges addObject: [NSValue valueWithRange: NSMakeRange(0, 0)]];

    NS_EXTRA(NSTextView, self)->_rangeForUserCompletion = NSMakeRange(NSNotFound, 0);
    NS_EXTRA(NSTextView, self)->_selectedTextAttributes = [[NSDictionary
            dictionaryWithObjectsAndKeys: [NSColor selectedTextColor],
                                          NSForegroundColorAttributeName,
                                          [NSColor selectedTextBackgroundColor],
                                          NSBackgroundColorAttributeName, nil]
            retain];
    [self _setDefaultSettings];

    [self _setTextStorage: [self _textStorageOfContainer: container]];

    [self setBoundsOrigin: NSMakePoint(-NS_EXTRA(NSTextView, self)->_textContainerInset.width,
                                       -NS_EXTRA(NSTextView, self)->_textContainerInset.height)];
    [self configureMenu];

    [self updateDragTypeRegistration];

    return self;
}

- initWithFrame: (NSRect) frame {
    NSTextStorage *storage = [[NSTextStorage new] autorelease];
    NSLayoutManager *layout = [[NSLayoutManager new] autorelease];
    // The container of a text view made with a frame is as wide as the view, practically unlimited in
    // height, and follows the width of the view but not its height: observed on macOS 26.7.3 and 10.14.4
    // (black-box, tier 2, mac-probes p783: container size {frame width, 10000000}, width tracking on, height
    // tracking off). The initializers of NSTextContainer default both tracking flags to off.
    // Test: appkit-textview-default-container.m
    NSTextContainer *container = [[[NSTextContainer alloc]
            initWithContainerSize: NSMakeSize(frame.size.width, 10000000)] autorelease];

    [container setWidthTracksTextView: YES];
    [storage addLayoutManager: layout];
    [layout addTextContainer: container];

    self = [self initWithFrame: frame textContainer: container];
    if (self == nil)
        return nil;

    [NS_EXTRA(NSTextView, self)->_textStorage retain];
    NS_EXTRA(NSTextView, self)->_ownsTextStorage = YES;

    return self;
}

- (void) awakeFromNib {
    [self configureMenu];
}

- (void) dealloc {
    [NS_EXTRA(NSTextView, self)->_contentType release];
    if (NS_EXTRA(NSTextView, self)->_delegate) {
        // Be sure to remove our delegate as an observer before we die
        [self setDelegate: nil];
    }
    if (NS_EXTRA(NSTextView, self)->_ownsTextStorage) {
        [NS_EXTRA(NSTextView, self)->_textStorage release];
    }
    [NS_EXTRA(NSTextView, self)->_textContainer setTextView: nil];
    [NS_EXTRA(NSTextView, self)->_textContainer release];
    [NS_EXTRA(NSTextView, self)->_textHighlightAttributes release];
    [NS_EXTRA(NSTextView, self)->_typingAttributes release];
    [NS_EXTRA(NSTextView, self)->_defaultParagraphStyle release];
    [NS_EXTRA(NSTextView, self)->_backgroundColor release];
    [NS_EXTRA(NSTextView, self)->_font release];
    [NS_EXTRA(NSTextView, self)->_textColor release];
    [NS_EXTRA(NSTextView, self)->_insertionPointColor release];
    [NS_EXTRA(NSTextView, self)->_placeholderForEmptyText release];
    [NS_EXTRA(NSTextView, self)->_insertionPointTimer invalidate];
    [NS_EXTRA(NSTextView, self)->_insertionPointTimer release];
    [NS_EXTRA(NSTextView, self)->_selectedRanges release];
    [NS_EXTRA(NSTextView, self)->_initialRanges release];
    [NS_EXTRA(NSTextView, self)->_selectedTextAttributes release];
    [NS_EXTRA(NSTextView, self)->_linkTextAttributes release];
    [NS_EXTRA(NSTextView, self)->_markedTextAttributes release];
    [NS_EXTRA(NSTextView, self)->_fieldEditorUndoManager release];
    [NS_EXTRA(NSTextView, self)->_undoTyping release];
    [NS_EXTRA(NSTextView, self)->_allowedInputSourceLocales release];
    [_NSFindPanelController forgetTarget: self];
    // The scroll view can outlive this view.
    [NS_EXTRA(NSTextView, self)->_inspectorBarView removeTextView: self];
    [NS_EXTRA(NSTextView, self)->_inspectorBarView release];
    [NS_EXTRA(NSTextView, self)->_textFinder setClient: nil];
    [NS_EXTRA(NSTextView, self)->_textFinder release];
    NS_EXTRA_FREE(NSTextView, self);
    [super dealloc];
}

- (BOOL) isFlipped {
    return YES;
}

- (BOOL) isOpaque {
    return [self drawsBackground] && [NS_EXTRA(NSTextView, self)->_backgroundColor alphaComponent] >= 1.0;
}

// Private, no argument (v16@0:8). Black-box observation on macOS 26.1 (tier 2, probe P41): implemented on NSTextView and
// not on its superclasses; it sends the public -setNeedsLayout: with YES, once. Apple Notes sends it from a main-queue block.
// Test: tests/appkit-textview-private-set-needs-layout.m
- (void) _setNeedsLayout {
    [self setNeedsLayout: YES];
}

- (BOOL) acceptsFirstResponder {
    return YES;
}

- (BOOL) canBecomeKeyView {
    if (![self isEditable])
        return NO;

    return [super canBecomeKeyView];
}

- (BOOL) needsPanelToBecomeKey {
    return YES;
}

- (void) resetCursorRects {
    [self addCursorRect: [self visibleRect] cursor: [NSCursor IBeamCursor]];
}

- (NSTextContainer *) textContainer {
    return NS_EXTRA(NSTextView, self)->_textContainer;
}

- (NSSize) textContainerInset {
    return NS_EXTRA(NSTextView, self)->_textContainerInset;
}

- (NSPoint) textContainerOrigin {
    return NSMakePoint(NS_EXTRA(NSTextView, self)->_textContainerInset.width, NS_EXTRA(NSTextView, self)->_textContainerInset.height);
}

// Private: the shared cache's text code sends it when the find bar or text finder client may have changed. There is no
// text finder client here, so there is no state to update and nothing is returned: deliberately a no-op, like the other
// private AppKit selectors Darling answers for guest apps. Signature and purpose are a GUESS from the name (rung 6).
- (void) _updateTextFinder {
}

// Private: the shared cache's text code sends it before the string changes, so a find client could prepare. There is
// no text finder client here, so there is no state the method could act on and nothing is returned: deliberately a
// no-op, as _updateTextFinder. Signature and purpose are a GUESS from the name (rung 6).
- (void) _informTextFinderStringWillChange {
}

- (NSLayoutManager *) layoutManager {
    return [NS_EXTRA(NSTextView, self)->_textContainer layoutManager] ?: [self _clientTextKit2LayoutManager];
}

// Internal layout-manager lookup for NSTextView's own implementation.
// Avoids sending the public -layoutManager selector to self on TextKit 2
// views, where subclasses may treat -layoutManager as a TextKit 1 fallback.
- (NSLayoutManager *) _backingLayoutManager {
    // Before asking the container: a TextKit 2 client's container may forbid -layoutManager.
    if ([self _usesClientTextKit2Stack])
        return [self _clientTextKit2LayoutManager];
    NSLayoutManager *containerLM = [NS_EXTRA(NSTextView, self)->_textContainer layoutManager];
    if (containerLM != nil)
        return containerLM;
    if ([self _usesTextKit2])
        return nil;
    return [self layoutManager];
}

- (NSTextStorage *) textStorage {
    return NS_EXTRA(NSTextView, self)->_textStorage;
}

- (BOOL) usesRuler {
    return NS_EXTRA(NSTextView, self)->_usesRuler;
}

- (BOOL) isRulerVisible {
    return NS_EXTRA(NSTextView, self)->_rulerVisible;
}

- (BOOL) allowsUndo {
    return NS_EXTRA(NSTextView, self)->_allowsUndo;
}

- (NSColor *) insertionPointColor {
    return NS_EXTRA(NSTextView, self)->_insertionPointColor;
}

- (NSDictionary *) typingAttributes {
    return [[NS_EXTRA(NSTextView, self)->_typingAttributes retain] autorelease];
}

- (NSParagraphStyle *) defaultParagraphStyle {
    return NS_EXTRA(NSTextView, self)->_defaultParagraphStyle;
}

- (NSDictionary *) selectedTextAttributes {
    return NS_EXTRA(NSTextView, self)->_selectedTextAttributes;
}

- (NSDictionary *) linkTextAttributes {
    return NS_EXTRA(NSTextView, self)->_linkTextAttributes;
}

- (NSDictionary *) markedTextAttributes {
    return NS_EXTRA(NSTextView, self)->_markedTextAttributes;
}

- (NSArray *) selectedRanges {
    return NS_EXTRA(NSTextView, self)->_selectedRanges;
}

- (void) setTextContainer: (NSTextContainer *) container {
    if (container != NS_EXTRA(NSTextView, self)->_textContainer) {
        container = [container retain];
        // Darling's choice (not probed): the old container stops naming this view, so its stack no longer reaches it.
        if ([NS_EXTRA(NSTextView, self)->_textContainer textView] == self)
            [NS_EXTRA(NSTextView, self)->_textContainer setTextView: nil];
        [NS_EXTRA(NSTextView, self)->_textContainer release];
        NS_EXTRA(NSTextView, self)->_textContainer = container;

        if (NS_EXTRA(NSTextView, self)->_ownsTextStorage) {
            [NS_EXTRA(NSTextView, self)->_textStorage release];
            NS_EXTRA(NSTextView, self)->_ownsTextStorage = NO;
        }
        NS_EXTRA(NSTextView, self)->_textStorage = [self _textStorageOfContainer: NS_EXTRA(NSTextView, self)->_textContainer];
        [self _updateTextKit2ObjectsForReplacedContainer];
        [self _takeInspectorBarSetting];
    }
}

- (void) setTextContainerInset: (NSSize) size {
    NS_EXTRA(NSTextView, self)->_textContainerInset = size;
    [NS_EXTRA(NSTextView, self)->_textContainer _resizeToTextView];
    [self sizeToFit];
    [self setNeedsDisplay: YES];
}

- (void) setUsesRuler: (BOOL) flag {
    NS_EXTRA(NSTextView, self)->_usesRuler = flag;
    [[self enclosingScrollView] setHasHorizontalRuler: NS_EXTRA(NSTextView, self)->_usesRuler];

    [self updateRuler];
}

- (void) setRulerVisible: (BOOL) flag {
    NS_EXTRA(NSTextView, self)->_rulerVisible = flag;
    [[self enclosingScrollView] setRulersVisible: NS_EXTRA(NSTextView, self)->_rulerVisible];

    [self updateRuler];
}

- (void) setUsesFontPanel: (BOOL) flag {
    NS_EXTRA(NSTextView, self)->_usesFontPanel = flag;
}

- (BOOL) usesFontPanel {
    return NS_EXTRA(NSTextView, self)->_usesFontPanel;
}

- (void) setAllowsUndo: (BOOL) flag {
    NS_EXTRA(NSTextView, self)->_allowsUndo = flag;
}

- (void) setInsertionPointColor: (NSColor *) color {
    color = [color copy];
    [NS_EXTRA(NSTextView, self)->_insertionPointColor release];
    NS_EXTRA(NSTextView, self)->_insertionPointColor = color;
}

// A change of the typing attributes goes through the delegate, which may veto
// or modify it, and is announced afterwards (observed on macOS 10.14.4 and
// 26.7.3: any change of the dictionary, whatever caused it).
// Test: appkit-textview-editing-api.m (typing attributes delegation)
- (void) setTypingAttributes: (NSDictionary *) attributes {
    NSDictionary *old = NS_EXTRA(NSTextView, self)->_typingAttributes;
    BOOL changed = ![old isEqual: attributes] && !(old == nil && attributes == nil);
    id delegate = NS_EXTRA(NSTextView, self)->_delegate;

    if (changed && attributes != nil &&
        [delegate respondsToSelector: @selector
                  (textView:shouldChangeTypingAttributes:toAttributes:)]) {
        NSDictionary *result = [delegate textView: self
                shouldChangeTypingAttributes: old != nil ? old : [NSDictionary dictionary]
                                toAttributes: attributes];
        if (result != nil)
            attributes = result;
        changed = ![old isEqual: attributes];
    }

    attributes = [attributes retain];
    [NS_EXTRA(NSTextView, self)->_typingAttributes release];
    NS_EXTRA(NSTextView, self)->_typingAttributes = attributes;

    [self updateRuler];

    if (changed)
        [[NSNotificationCenter defaultCenter]
                postNotificationName: NSTextViewDidChangeTypingAttributesNotification
                              object: self];
}

- (void) setDefaultParagraphStyle: (NSParagraphStyle *) paragraphStyle {
    paragraphStyle = [paragraphStyle copy];
    [NS_EXTRA(NSTextView, self)->_defaultParagraphStyle release];
    NS_EXTRA(NSTextView, self)->_defaultParagraphStyle = paragraphStyle;
}

- (void) setSelectedTextAttributes: (NSDictionary *) attributes {
    [NS_EXTRA(NSTextView, self)->_selectedTextAttributes autorelease];
    NS_EXTRA(NSTextView, self)->_selectedTextAttributes = [attributes retain];
    [self setNeedsDisplay: YES];
}

- (void) setLinkTextAttributes: (NSDictionary *) attributes {
    [NS_EXTRA(NSTextView, self)->_linkTextAttributes autorelease];
    NS_EXTRA(NSTextView, self)->_linkTextAttributes = [attributes copy];
}

- (void) setMarkedTextAttributes: (NSDictionary *) attributes {
    [NS_EXTRA(NSTextView, self)->_markedTextAttributes autorelease];
    NS_EXTRA(NSTextView, self)->_markedTextAttributes = [attributes copy];
}

- (NSRange) selectionRangeForProposedRange: (NSRange) range
                               granularity: (NSSelectionGranularity) granularity
{
    switch (granularity) {
    case NSSelectByCharacter:
        return NSTextViewRangeFromSequenceStart(range, [NS_EXTRA(NSTextView, self)->_textStorage string]);

    case NSSelectByWord:
        return [NS_EXTRA(NSTextView, self)->_textStorage doubleClickAtIndex: range.location];

    case NSSelectByParagraph:
        return [[NS_EXTRA(NSTextView, self)->_textStorage string] lineRangeForRange: range];
    }

    // A granularity this class does not know keeps what was proposed: {NSNotFound, 0} made a caller store an invalid selection.
    return range;
}

- (void) setSelectedRange: (NSRange) range
                 affinity: (NSSelectionAffinity) affinity
           stillSelecting: (BOOL) stillSelecting
{
    NSArray *ranges =
            [NSArray arrayWithObject: [NSValue valueWithRange: range]];

    [self setSelectedRanges: ranges
                   affinity: affinity
             stillSelecting: stillSelecting];
}

- (void) setSelectedRanges: (NSArray *) ranges
                  affinity: (NSSelectionAffinity) affinity
            stillSelecting: (BOOL) stillSelecting
{
    // QUIRK: a nil array is ignored and leaves the selection unchanged, while
    // an empty non-nil array raises NSInvalidArgumentException. Not documented.
    // Evidence: black-box observation on macOS 27 (tier 2, MC11.4 in the
    // project's evidence notes).
    // Test: test_quirk_nil_selected_ranges_is_ignored in
    // tests/appkit-text-system-settings.m
    if (ranges == nil)
        return;
    if ([ranges count] == 0)
        [NSException raise: NSInvalidArgumentException
                    format: @"-[%@ %s] ranges should not be empty",
                            [self class], _cmd];

    // A range beyond the text is cut to the text, so that what later reads the selection (writing it to the pasteboard, drawing the
    // insertion point) cannot throw an NSRangeException: an application restoring a selection after its text changed (Notes, in a
    // table cell) did that. Whether the system's text view cuts or raises is not established here. A range at NSNotFound is dropped,
    // and when none is left the selection is a caret.
    NSUInteger textLength = [[self string] length];
    ranges = NSTextViewFitRangesToLength(ranges, textLength, NS_EXTRA(NSTextView, self)->_selectedRanges, self);
    ranges = NSTextViewRangesFromSequenceStarts(ranges, [self string]);

    NS_EXTRA(NSTextView, self)->_hasVerticalGoal = NO;
    // Moving the selection ends marked text (the text stays).
    if (!NS_EXTRA(NSTextView, self)->_updatingMarkedText)
        [self _clearMarkedText];

    // Save the initial selected ranges so we can use it when we're done with
    // the selection change
    if (NS_EXTRA(NSTextView, self)->_initialRanges == nil) {
        NS_EXTRA(NSTextView, self)->_initialRanges = [[self selectedRanges] copy];
    }

    if (stillSelecting == NO &&
        [[ranges objectAtIndex: 0] rangeValue].length == 0)
        NS_EXTRA(NSTextView, self)->_selectionOrigin = [[ranges objectAtIndex: 0] rangeValue].location;

    NSArray *oldRanges = [[NS_EXTRA(NSTextView, self)->_selectedRanges copy] autorelease];

    // Tell the world the selection will change when the selection change is
    // done
    if (!stillSelecting) {
        ranges = [self _delegateChangeSelectionFromRanges: NS_EXTRA(NSTextView, self)->_initialRanges
                                                 toRanges: ranges];
        [NS_EXTRA(NSTextView, self)->_initialRanges release];
        NS_EXTRA(NSTextView, self)->_initialRanges = nil;
        // The delegate may answer ranges of its own.
        ranges = NSTextViewFitRangesToLength(ranges, textLength, oldRanges, self);
        ranges = NSTextViewRangesFromSequenceStarts(ranges, [self string]);
    }
    [NS_EXTRA(NSTextView, self)->_selectedRanges setArray: ranges];

    NS_EXTRA(NSTextView, self)->_selectionAffinity = affinity;
    NS_EXTRA(NSTextView, self)->_selectionGranularity = NSSelectByCharacter;
    NS_EXTRA(NSTextView, self)->_insertionPointOn = [self shouldDrawInsertionPoint];

    if (![oldRanges isEqual: [self selectedRanges]]) {
        [self setNeedsDisplay: YES];
        [self _updateTypingAttributes];
    }

    // Tell the world the selection changed when the selection change is done
    if (!stillSelecting) {
        [[NSNotificationCenter defaultCenter]
                postNotificationName: NSTextViewDidChangeSelectionNotification
                              object: self
                            userInfo:
                                    [NSDictionary
                                            dictionaryWithObject:
                                                    [oldRanges objectAtIndex: 0]
                                                          forKey: NSOldSelectedCharacterRange]];
    }

    if (!NS_EXTRA(NSTextView, self)->_isContinuousSpellCheckingEnabled)
        [[self _backingLayoutManager]
                removeTemporaryAttribute: NSSpellingStateAttributeName
                       forCharacterRange: NSMakeRange(0,
                                                      [[self string] length])];
}

- (void) setSelectedRanges: (NSArray *) ranges {
    [self setSelectedRanges: ranges
                   affinity: NS_EXTRA(NSTextView, self)->_selectionAffinity
             stillSelecting: NO];
}

- (NSRange) rangeForUserCompletion {
    NSRange range = [self selectedRange];
    NSUInteger index = [NS_EXTRA(NSTextView, self)->_textStorage nextWordFromIndex: range.location
                                               forward: NO];

    if (range.length != 0)
        return NSMakeRange(NSNotFound, 0);
    // Nothing to complete after a space.
    if ([NS_EXTRA(NSTextView, self)->_textStorage nextWordFromIndex: index forward: YES] < range.location)
        return range;

    range.length = range.location - index;
    range.location = index;

    return range;
}

- (NSArray *) completionsForPartialWordRange: (NSRange) range
                         indexOfSelectedItem: (NSInteger *) index
{
    NSArray *result = [[NSSpellChecker sharedSpellChecker]
            completionsForPartialWordRange: range
                                  inString: [NS_EXTRA(NSTextView, self)->_textStorage string]
                                  language: nil
                    inSpellDocumentWithTag: [self spellCheckerDocumentTag]];

    // The delegate is handed the first completion, and answers -1 for none.
    *index = 0;

    if ([NS_EXTRA(NSTextView, self)->_delegate
                respondsToSelector: @selector
                (textView:
                        completions:forPartialWordRange:indexOfSelectedItem:)])
        result = [NS_EXTRA(NSTextView, self)->_delegate textView: self
                         completions: result
                 forPartialWordRange: range
                 indexOfSelectedItem: index];

    return result;
}

// Selects what the completion adds to the typed part, so that typing on replaces it; a final Return or Tab puts the
// insertion point behind it. Evidence: black-box observation on macOS 26. Test: tests/appkit-textview-drop-complete.m
- (void) insertCompletion: (NSString *) string
        forPartialWordRange: (NSRange) range
                   movement: (NSInteger) movement
                    isFinal: (BOOL) isFinal
{
    __auto_type extra = NS_EXTRA(NSTextView, self);

    // The application can end the completion, which owns the string, while it is asked.
    string = [[string retain] autorelease];
    if (![self _commandShouldChangeTextInRange: range replacementString: string]) {
        [self endUserCompletion];
        return;
    }
    NSUInteger length = [string length], typed = range.length;
    [self _replaceCharactersInRange: range withString: string];
    if (extra->_rangeForUserCompletion.location != NSNotFound) {
        // The range has the completion inserted before this one.
        typed = [extra->_userCompletionHint length];
        extra->_rangeForUserCompletion = NSMakeRange(range.location, length);
    }
    if (isFinal && (movement == NSReturnTextMovement || movement == NSTabTextMovement))
        typed = length;
    typed = MIN(typed, length);
    [self setSelectedRange: NSMakeRange(range.location + typed, length - typed)];
    [self didChangeText];
    if (isFinal)
        [self endUserCompletion];
}

// Nothing can be written without a selection; plain text offers only the
// string (observed on macOS 10.14.4 and 26.7.3).
// Test: appkit-textview-editing-api.m (writable pasteboard types)
- (NSArray *) writablePasteboardTypes {
    if ([self selectedRange].length == 0)
        return [NSArray array];
    if (!NS_EXTRA(NSTextView, self)->_isRichText)
        return [NSArray arrayWithObject: NSStringPboardType];
    return [NSArray arrayWithObjects: NSRTFPboardType, NSStringPboardType, nil];
}

- (BOOL) writeSelectionToPasteboard: (NSPasteboard *) pasteboard
                               type: (NSString *) type
{
    if ([type isEqualToString: NSStringPboardType]) {
        [pasteboard setString: [[self string]
                                       substringWithRange: [self selectedRange]]
                      forType: type];
        return YES;
    } else if ([type isEqualToString: NSRTFPboardType]) {
        NSData *rtfdata = [[self textStorage] RTFFromRange: [self selectedRange]
                                        documentAttributes: nil];
        [pasteboard setData: rtfdata forType: type];
        return YES;
    }
    return NO;
}

- (BOOL) writeSelectionToPasteboard: (NSPasteboard *) pasteboard
                              types: (NSArray *) types
{
    int i, count = [types count];

    [pasteboard declareTypes: types owner: nil];
    for (i = 0; i < count; i++)
        if (![self writeSelectionToPasteboard: pasteboard
                                         type: [types objectAtIndex: i]])
            return NO;

    return YES;
}

- (NSRange) rangeForUserTextChange {
    if (NS_EXTRA(NSTextView, self)->_isEditable == NO)
        return NSMakeRange(NSNotFound, 0);

    return [self selectedRange];
}

- (NSRange) rangeForUserCharacterAttributeChange {
    if (NS_EXTRA(NSTextView, self)->_isEditable == NO)
        return NSMakeRange(NSNotFound, 0);

    if (NS_EXTRA(NSTextView, self)->_isRichText)
        return [self selectedRange];
    else
        return NSMakeRange(0, [[NS_EXTRA(NSTextView, self)->_textStorage string] length]);
}

- (NSRange) rangeForUserParagraphAttributeChange {
    if (NS_EXTRA(NSTextView, self)->_isEditable == NO)
        return NSMakeRange(NSNotFound, 0);

    if (NS_EXTRA(NSTextView, self)->_isRichText)
        return [[NS_EXTRA(NSTextView, self)->_textStorage string] paragraphRangeForRange: [self selectedRange]];
    else
        return NSMakeRange(0, [[NS_EXTRA(NSTextView, self)->_textStorage string] length]);
}

- (BOOL) shouldChangeTextInRange: (NSRange) changeInRange
               replacementString: (NSString *) replacementString
{
    return [self shouldChangeTextInRanges: [NSArray arrayWithObject: [NSValue valueWithRange: changeInRange]]
                       replacementStrings: replacementString != nil ? [NSArray arrayWithObject: replacementString] : nil];
}

// The ranges are nil when the matching single-range method gives
// NSNotFound (the view is not editable).
- (NSArray *) rangesForUserTextChange {
    NSRange range = [self rangeForUserTextChange];
    if (range.location == NSNotFound)
        return nil;
    return [NSArray arrayWithObject: [NSValue valueWithRange: range]];
}

- (NSArray *) rangesForUserCharacterAttributeChange {
    NSRange range = [self rangeForUserCharacterAttributeChange];
    if (range.location == NSNotFound)
        return nil;
    return [NSArray arrayWithObject: [NSValue valueWithRange: range]];
}

- (NSArray *) rangesForUserParagraphAttributeChange {
    NSRange range = [self rangeForUserParagraphAttributeChange];
    if (range.location == NSNotFound)
        return nil;
    return [NSArray arrayWithObject: [NSValue valueWithRange: range]];
}

// An application asks before it changes the text storage, and this is where the change gets its undo: the ranges are recorded as they
// are now, to be put back in place of the replacement strings, or their attributes without strings (observed on macOS 26).
// Test: tests/appkit-textview-should-change-undo.m
- (BOOL) shouldChangeTextInRanges: (NSArray *) ranges replacementStrings: (NSArray *) strings {
    BOOL records = !NS_EXTRA(NSTextView, self)->_commandRecordsUndo;
    NS_EXTRA(NSTextView, self)->_commandRecordsUndo = NO;
    if (![self isEditable] || ![self _delegateChangeTextInRanges: ranges replacementStrings: strings])
        return NO;
    if (!records || !NS_EXTRA(NSTextView, self)->_allowsUndo || [self undoManager] == nil)
        return YES;

    NSUInteger length = [[self textStorage] length];
    // Undo goes from the last range to the first, so a range is where the replacements recorded before it have moved it.
    NSInteger total = 0;
    NSUInteger highest = 0;
    for (NSUInteger i = 0; i < [ranges count]; i++) {
        NSRange range = [[ranges objectAtIndex: i] rangeValue];
        if (range.location > length || range.length > length - range.location)
            continue;
        if (strings == nil) {
            [self _registerAttributesUndoForRange: range];
            continue;
        }
        NSUInteger newLength = [[strings objectAtIndex: i] length];
        NSInteger shift = total;
        if (range.location < highest) {
            // Not in ascending order: only the replacements below the range move it.
            shift = 0;
            for (NSUInteger j = 0; j < i; j++) {
                NSRange before = [[ranges objectAtIndex: j] rangeValue];
                if (before.location < range.location)
                    shift += (NSInteger) [[strings objectAtIndex: j] length] - (NSInteger) before.length;
            }
        }
        highest = MAX(highest, range.location);
        NSRange moved = NSMakeRange(range.location + shift, range.length);
        [self breakUndoCoalescing];
        NSUndoReplaceCharacters *replace = [[[NSUndoReplaceCharacters alloc]
                initWithAffectedRange: range
                        layoutManager: [self _backingLayoutManager]
                          undoManager: [self undoManager]
                     replacementRange: NSMakeRange(moved.location, newLength)] autorelease];
        [replace setAffectedRange: moved];
        [[[self undoManager] prepareWithInvocationTarget: replace] undoRedo: [self textStorage]];
        total += (NSInteger) newLength - (NSInteger) range.length;
    }
    return YES;
}

// For commands that record their undo themselves, or that need none (marked text). They ask through the public methods, which applications override.
- (BOOL) _commandShouldChangeTextInRange: (NSRange) range replacementString: (NSString *) string {
    // An override can run another command before it calls super.
    BOOL outer = NS_EXTRA(NSTextView, self)->_commandRecordsUndo;
    NS_EXTRA(NSTextView, self)->_commandRecordsUndo = YES;
    @try {
        return [self shouldChangeTextInRange: range replacementString: string];
    } @finally {
        NS_EXTRA(NSTextView, self)->_commandRecordsUndo = outer;
    }
}

- (BOOL) _commandShouldChangeTextInRanges: (NSArray *) ranges replacementStrings: (NSArray *) strings {
    BOOL outer = NS_EXTRA(NSTextView, self)->_commandRecordsUndo;
    NS_EXTRA(NSTextView, self)->_commandRecordsUndo = YES;
    @try {
        return [self shouldChangeTextInRanges: ranges replacementStrings: strings];
    } @finally {
        NS_EXTRA(NSTextView, self)->_commandRecordsUndo = outer;
    }
}

- (void) didChangeText {
    // The placeholder comes and goes with the whole text, so all of it is drawn again.
    if (NS_EXTRA(NSTextView, self)->_placeholderForEmptyText != nil)
        [self setNeedsDisplay: YES];
    [[NSNotificationCenter defaultCenter]
            postNotificationName: NSTextDidChangeNotification
                          object: self];

    // QUIRK: without the keyboard focus, editing ends after each change. The delegate is asked, but its answer does not count.
    // (Measured for a view in a window only.) Evidence and test: see -_beginEditing.
    if (NS_EXTRA(NSTextView, self)->_editing && [[self window] firstResponder] != self) {
        [self _delegateAllowsEndEditing];
        NS_EXTRA(NSTextView, self)->_editing = NO;
        [[NSNotificationCenter defaultCenter] postNotificationName: NSTextDidEndEditingNotification object: self];
    }
}

- (BOOL) shouldDrawInsertionPoint {
    if (![self isEditable])
        return NO;

    if ([[self window] isKeyWindow]) {
        if ([[self window] firstResponder] == self)
            return YES;
    }

    return NO;
}

- (void) drawInsertionPointInRect: (NSRect) rect
                            color: (NSColor *) color
                         turnedOn: (BOOL) turnedOn
{
    if (![[NSGraphicsContext currentContext] isDrawingToScreen])
        return;

    if (NSIsEmptyRect(rect))
        return;

    CGContextRef context = [[NSGraphicsContext currentContext] graphicsPort];

    CGContextSaveGState(context);
    rect.origin.x = roundf(rect.origin.x);
    rect.origin.y = roundf(rect.origin.y);
    CGContextClipToRect(context, rect);

    if (![self isOpaque]) {
        // Nothing to erase with: -drawRect: calls this with the text and what is behind it drawn.
        if (turnedOn)
            [[self graphicsStyle] drawTextViewInsertionPointInRect: rect
                                                             color: color];
        CGContextRestoreGState(context);
        return;
    }

    [NS_EXTRA(NSTextView, self)->_backgroundColor setFill];
    NSRectFill(rect);
    // as in -drawRect:, under the text; it draws only while there is none
    [self _drawPlaceholderForEmptyText];

    if ([self _drawTextWithTextLayoutManagerInRect: rect usingViewport: NO]) {
        if (turnedOn)
            [[self graphicsStyle] drawTextViewInsertionPointInRect: rect
                                                             color: color];
        CGContextRestoreGState(context);
        return;
    }

    NSLayoutManager *layoutManager = [self _backingLayoutManager];
    NSPoint origin = [self textContainerOrigin];

    NSRange glyphRange;
    NSRect glyphRect = rect;
    glyphRect.origin.x -= NS_EXTRA(NSTextView, self)->_textContainerInset.width;
    glyphRect.origin.y -= NS_EXTRA(NSTextView, self)->_textContainerInset.height;

    if (NSIntersectsRect(glyphRect,
                         [layoutManager extraLineFragmentRect])) {
        // The extra line fragment has no glyph of its own: redraw the last
        // glyph, if the text has any.
        NSUInteger glyphCount = [layoutManager numberOfGlyphs];
        glyphRange = glyphCount > 0 ? NSMakeRange(glyphCount - 1, 1)
                                    : NSMakeRange(0, 0);
    } else {
        glyphRange =
                [layoutManager glyphRangeForBoundingRect: glyphRect
                                         inTextContainer: [self textContainer]];
    }
    if (glyphRange.length > 0) {
        [layoutManager drawBackgroundForGlyphRange: glyphRange atPoint: origin];
        [layoutManager drawGlyphsForGlyphRange: glyphRange atPoint: origin];
    }
    if (turnedOn)
        [[self graphicsStyle] drawTextViewInsertionPointInRect: rect
                                                         color: color];

    CGContextRestoreGState(context);
}

- (NSRect) _viewRectForCharacterRange: (NSRange) range {
    NSPoint origin = [self textContainerOrigin];
    NSRect result;

    if ([self _textLayoutManagerViewRect: &result forCharacterRange: range])
        return result;

    if (range.length == 0) {
        if (range.location >= [NS_EXTRA(NSTextView, self)->_textStorage length]) {
            [[self _backingLayoutManager] ensureLayoutForTextContainer: NS_EXTRA(NSTextView, self)->_textContainer];
            result = [[self _backingLayoutManager] extraLineFragmentUsedRect];
            // The used rect covers the line fragment padding; the insertion point goes where text would start.
            if (result.size.height > 0)
                result.origin.x += [[self textContainer] lineFragmentPadding];
            if (result.size.height <= 0 && [NS_EXTRA(NSTextView, self)->_textStorage length]) {
                NSUInteger rectCount = 0;
                // Get the last used fragment rect
                range = NSMakeRange([NS_EXTRA(NSTextView, self)->_textStorage length] - 1, 1);
                range = [[self _backingLayoutManager]
                        glyphRangeForCharacterRange: range
                               actualCharacterRange: NULL];
                result = [[self _backingLayoutManager]
                        lineFragmentUsedRectForGlyphAtIndex: range.location
                                             effectiveRange: NULL];

                // Check the direction for that location
                uint8_t level;
                [[self _backingLayoutManager] getGlyphsInRange: range
                                                glyphs: NULL
                                      characterIndexes: NULL
                                     glyphInscriptions: NULL
                                           elasticBits: NULL
                                            bidiLevels: &level];
                // The used rect also covers the line fragment padding, the
                // glyphs themselves start at the fragment location.
                if (level & 1) {
                    // Right to Left fragment
                    result.origin.x = [[self _backingLayoutManager]
                            locationForGlyphAtIndex: range.location].x;
                } else {
                    // Left to right fragment
                    result.origin.x = NSMaxX(result) -
                                      [[self textContainer] lineFragmentPadding];
                }
            }
            result.size.width = 1;
        } else {
            NSUInteger rectCount = 0;
            NSRect *rectArray = [[self _backingLayoutManager]
                      rectArrayForCharacterRange: range
                    withinSelectedCharacterRange: range
                                 inTextContainer: [self textContainer]
                                       rectCount: &rectCount];
            result = rectArray[0];
        }
        result.size.width = 1;
    } else {
        if (range.location >= [NS_EXTRA(NSTextView, self)->_textStorage length]) {
            result = [[self _backingLayoutManager] extraLineFragmentRect];
        } else {
            NSRange glyphRange =
                    [[self _backingLayoutManager] glyphRangeForCharacterRange: range
                                                 actualCharacterRange: NULL];

            result = [[self _backingLayoutManager]
                    boundingRectForGlyphRange: glyphRange
                              inTextContainer: [self textContainer]];
        }
    }

    result.origin.x += origin.x;
    result.origin.y += origin.y;

    return result;
}

- (void) _displayInsertionPointWithState: (BOOL) ison {
    NS_EXTRA(NSTextView, self)->_insertionPointOn = ison;

    // Behind a view that is not opaque, its superviews draw: have the caret's line drawn again. All of the
    // line, since an override of -drawInsertionPointInRect:color:turnedOn: may draw beside the caret's rect.
    if (![self isOpaque]) {
        NSRect caret = NS_EXTRA(NSTextView, self)->_insertionPointRect;
        if (!NSIsEmptyRect(caret))
            [self setNeedsDisplayInRect: NSMakeRect(NSMinX([self bounds]), NSMinY(caret) - 3,
                                                    NSWidth([self bounds]), NSHeight(caret) + 6)];
        return;
    }

    [self lockFocus];
    [self drawInsertionPointInRect: NS_EXTRA(NSTextView, self)->_insertionPointRect
                             color: NS_EXTRA(NSTextView, self)->_insertionPointColor
                          turnedOn: NS_EXTRA(NSTextView, self)->_insertionPointOn];
    [self unlockFocus];
    [[self window] flushWindow];
}

- (void) _insertionPointTimerFired: (NSTimer *) timer {
    if ([self shouldDrawInsertionPoint])
        [self _displayInsertionPointWithState: !NS_EXTRA(NSTextView, self)->_insertionPointOn];
}

- (void) updateInsertionPointStateAndRestartTimer: (BOOL) restartFlag {
    NSRange range = [self selectedRange];

    if (range.length > 0)
        NS_EXTRA(NSTextView, self)->_insertionPointRect = NSZeroRect;
    else
        NS_EXTRA(NSTextView, self)->_insertionPointRect =
                [self _viewRectForCharacterRange: [self selectedRange]];

    if (restartFlag) {
        CGFloat interval = [[NSDisplay currentDisplay] textCaretBlinkInterval];

        NS_EXTRA(NSTextView, self)->_insertionPointOn = [self shouldDrawInsertionPoint];
        [NS_EXTRA(NSTextView, self)->_insertionPointTimer invalidate];
        [NS_EXTRA(NSTextView, self)->_insertionPointTimer release];
        NS_EXTRA(NSTextView, self)->_insertionPointTimer = nil;

        // Zero without a display: a repeating timer of no interval never lets the run loop sleep.
        if (interval <= 0)
            return;

        NS_EXTRA(NSTextView, self)->_insertionPointTimer =
                [[NSTimer scheduledTimerWithTimeInterval: interval
                                                  target: self
                                                selector: @selector
                                                (_insertionPointTimerFired:)
                                                userInfo: nil
                                                 repeats: YES] retain];
        [[NSRunLoop currentRunLoop] addTimer: NS_EXTRA(NSTextView, self)->_insertionPointTimer
                                     forMode: NSModalPanelRunLoopMode];
    }
}

- (void) updateRuler {
    NSRulerView *ruler = [[self enclosingScrollView] horizontalRulerView];

    if (ruler != nil) {
        [ruler setOriginOffset: self.textContainerOrigin.x +
                                self.textContainer.lineFragmentPadding];

        NSDictionary *typingAttributes = [self typingAttributes];
        NSParagraphStyle *style =
                [typingAttributes objectForKey: NSParagraphStyleAttributeName];
        if (style == nil) {
            // This should be the NSTextView defaultParagraphStyle but it's not
            // supported yet in Cocoton
            style = [NSParagraphStyle defaultParagraphStyle];
        }

        NSArray *markers =
                [[self _backingLayoutManager] rulerMarkersForTextView: self
                                               paragraphStyle: style
                                                        ruler: ruler];
        [ruler setMarkers: markers];
    }
}

- (void) cut: sender {
    if ([self selectedRange].length > 0) {
        // QUIRK: the selection is copied even if the delegate refuses the change or the view cannot be edited.
        // Evidence and test: see -_beginEditing.
        [self writeSelectionToPasteboard: [NSPasteboard generalPasteboard]
                                   types: [self writablePasteboardTypes]];

        if (![self isEditable] ||
            ![self _commandShouldChangeTextInRange: [self selectedRange] replacementString: @""])
            return;

        [self _replaceCharactersInRange: [self selectedRange] withString: @""];
        [self didChangeText];
    }
}

// NSText's version replaces the text as an application does, without undo.
- (void) delete: sender {
    NSRange range = [self selectedRange];
    if (![self isEditable] || range.length == 0 || ![self _commandShouldChangeTextInRange: range replacementString: @""])
        return;

    [self _replaceCharactersInRange: range withString: @""];
    [self didChangeText];
}

- (void) copy: sender {
    if ([self selectedRange].length > 0) {
        [self writeSelectionToPasteboard: [NSPasteboard generalPasteboard]
                                   types: [self writablePasteboardTypes]];
    }
}

- (void) paste: sender {
    [self _pasteRestrictedToTypes: nil];
}

- (void) selectAll: sender {
    [self setSelectedRange: NSMakeRange(0, [[self string] length])];
}

- (void) _textDidEndWithMovement: (NSInteger) movement {
    if (![self _delegateAllowsEndEditing])
        return;
    [self endUserCompletion];
    [NS_EXTRA(NSTextView, self)->_insertionPointTimer invalidate];
    [NS_EXTRA(NSTextView, self)->_insertionPointTimer release];
    NS_EXTRA(NSTextView, self)->_insertionPointTimer = nil;

    NSDictionary *userInfo = [NSDictionary
            dictionaryWithObject: [NSNumber numberWithInt: movement]
                          forKey: @"NSTextMovement"];

    NSNotification *note = [NSNotification
            notificationWithName: NSTextDidEndEditingNotification
                          object: self
                        userInfo: userInfo];

    NS_EXTRA(NSTextView, self)->_didSendTextDidEndNotification = YES;
    NS_EXTRA(NSTextView, self)->_editing = NO;

    [[NSNotificationCenter defaultCenter] postNotification: note];

    NS_EXTRA(NSTextView, self)->_didSendTextDidEndNotification = NO;
}

- (void) insertTab: sender {
    if (NS_EXTRA(NSTextView, self)->_isFieldEditor) {
        [self _textDidEndWithMovement: NSTabTextMovement];
        return;
    }

    if (NS_EXTRA(NSTextView, self)->_rangeForUserCompletion.location != NSNotFound) {
        NS_EXTRA(NSTextView, self)->_userCompletionSelectedItem++;
        if (NS_EXTRA(NSTextView, self)->_userCompletionSelectedItem >= [NS_EXTRA(NSTextView, self)->_userCompletions count])
            NS_EXTRA(NSTextView, self)->_userCompletionSelectedItem = 0;

        [self insertCompletion:
                        [NS_EXTRA(NSTextView, self)->_userCompletions
                                objectAtIndex: NS_EXTRA(NSTextView, self)->_userCompletionSelectedItem]
                forPartialWordRange: NS_EXTRA(NSTextView, self)->_rangeForUserCompletion
                           movement: NSTabTextMovement
                            isFinal: NO];
        return;
    }

    [self insertTabIgnoringFieldEditor: sender];
}

- (void) insertTabIgnoringFieldEditor: sender {
    [self insertText: @"\t"];
}

- (void) insertBacktab: sender {
    if (NS_EXTRA(NSTextView, self)->_isFieldEditor) {
        [self _textDidEndWithMovement: NSBacktabTextMovement];
    }
}

- (void) insertNewline: sender {
    if (NS_EXTRA(NSTextView, self)->_isFieldEditor) {
        [self _textDidEndWithMovement: NSReturnTextMovement];
        return;
    }

    if (NS_EXTRA(NSTextView, self)->_rangeForUserCompletion.location != NSNotFound) {
        [self insertCompletion:
                        [NS_EXTRA(NSTextView, self)->_userCompletions
                                objectAtIndex: NS_EXTRA(NSTextView, self)->_userCompletionSelectedItem]
                forPartialWordRange: NS_EXTRA(NSTextView, self)->_rangeForUserCompletion
                           movement: NSReturnTextMovement
                            isFinal: YES];
        return;
    }

    [self insertNewlineIgnoringFieldEditor: sender];
}

- (void) insertNewlineIgnoringFieldEditor: sender {
    [self insertText: @"\n"];
}

- (void) cancel: sender {
    if (NS_EXTRA(NSTextView, self)->_rangeForUserCompletion.location != NSNotFound) {
        [self insertCompletion: NS_EXTRA(NSTextView, self)->_userCompletionHint
                forPartialWordRange: NS_EXTRA(NSTextView, self)->_rangeForUserCompletion
                           movement: NSCancelTextMovement
                            isFinal: YES];
        return;
    }
    [[self nextResponder] doCommandBySelector: _cmd];
}

- (void) cancelOperation: sender {
    if (NS_EXTRA(NSTextView, self)->_rangeForUserCompletion.location != NSNotFound) {
        [self cancel: sender];
        return;
    }
    [[self nextResponder] doCommandBySelector: _cmd];
}

- (void) _setAndScrollToRange: (NSRange) range upstream: (BOOL) upstream {
    [self setSelectedRange: range];
    if (upstream)
        [self scrollRangeToVisible: NSMakeRange(range.location, 0)];
    else
        [self scrollRangeToVisible: NSMakeRange(NSMaxRange(range), 0)];
}

- (void) _setAndScrollToRange: (NSRange) range {
    [self _setAndScrollToRange: range upstream: YES];
}

static BOOL isLineBreakPair(NSString *string, NSUInteger index) {
    return index + 1 < [string length] && [string characterAtIndex: index] == '\r' && [string characterAtIndex: index + 1] == '\n';
}

// Characters are composed character sequences here: a base with its marks, an emoji, a flag. Forward, CR LF is one too; backward
// the caret stops between the two, as on macOS.
static NSUInteger endOfCharacterAt(NSString *string, NSUInteger index) {
    NSUInteger length = [string length];
    if (isLineBreakPair(string, index))
        return index + 2;
    return index < length ? NSMaxRange([string rangeOfComposedCharacterSequenceAtIndex: index]) : length;
}

static NSUInteger startOfCharacterBefore(NSString *string, NSUInteger index) {
    index = MIN(index, [string length]);
    return index > 0 ? [string rangeOfComposedCharacterSequenceAtIndex: index - 1].location : 0;
}

// Where Backspace deletes from: a whole character, but only the last letter or mark in the scripts from Hebrew to Khmer, where
// a character is typed in several parts (as measured on macOS 26). Hangul letters lie between these.
static NSUInteger startOfBackspaceBefore(NSString *string, NSUInteger index) {
    if (index >= 2 && isLineBreakPair(string, index - 2))
        return index - 2;
    NSUInteger start = startOfCharacterBefore(string, index);
    for (NSUInteger i = index; i > start; i--) {
        unichar c = [string characterAtIndex: i - 1];
        if (c >= 0x0590 && c < 0x1A00 && !(c >= 0x1100 && c < 0x1200))
            return i - 1;
    }
    return start;
}

// Forward Delete takes a whole character, but of consonants that a virama joins only the first, with its virama (as measured on
// macOS 26).
static NSUInteger endOfForwardDeleteAt(NSString *string, NSUInteger index) {
    static const unichar viramas[] = {0x094D, 0x09CD, 0x0A4D, 0x0ACD, 0x0B4D, 0x0BCD, 0x0C4D, 0x0CCD,
                                      0x0D4D, 0x0DCA, 0x0E3A, 0x0F84, 0x1039, 0x103A, 0x17D2};
    NSUInteger end = endOfCharacterAt(string, index);
    for (NSUInteger i = index; i + 1 < end; i++) {
        unichar c = [string characterAtIndex: i], next = [string characterAtIndex: i + 1];
        BOOL virama = NO;
        for (size_t k = 0; k < sizeof(viramas) / sizeof(viramas[0]); k++)
            virama |= c == viramas[k];
        if (virama && next == 0x200D) // a zero width joiner belongs to the virama
            return i + 2;
        if (virama && ![[NSCharacterSet nonBaseCharacterSet] characterIsMember: next])
            return i + 1;
    }
    return end;
}

- (void) moveForward: sender {
    NSRange range = [self selectedRange];

    if (range.length > 0) {
        range.location = NSMaxRange(range);
        range.length = 0;
    } else {
        range.location = endOfCharacterAt([self string], range.location);
    }

    [self _setAndScrollToRange: range];
}

- (void) moveForwardAndModifySelection: sender {
    NSString *string = [NS_EXTRA(NSTextView, self)->_textStorage string];
    NSRange range = [self selectedRange];
    BOOL downstream = (range.location >= NS_EXTRA(NSTextView, self)->_selectionOrigin);

    if (downstream) {
        range.length = endOfCharacterAt(string, NSMaxRange(range)) - range.location;
    } else {
        NSUInteger end = NSMaxRange(range);
        range.location = MIN(endOfCharacterAt(string, range.location), end);
        range.length = end - range.location;
    }

    [self _setAndScrollToRange: range upstream: (downstream == NO)];
}

/* The visual directions, for text that runs from left to right. */
- (void) moveWordLeft: sender {
    [self moveWordBackward: sender];
}

- (void) moveWordLeftAndModifySelection: sender {
    [self moveWordBackwardAndModifySelection: sender];
}

- (void) moveWordRight: sender {
    [self moveWordForward: sender];
}

- (void) moveWordRightAndModifySelection: sender {
    [self moveWordForwardAndModifySelection: sender];
}

- (void) moveToLeftEndOfLine: sender {
    [self moveToBeginningOfLine: sender];
}

- (void) moveToLeftEndOfLineAndModifySelection: sender {
    [self moveToBeginningOfLineAndModifySelection: sender];
}

- (void) moveToRightEndOfLine: sender {
    [self moveToEndOfLine: sender];
}

- (void) moveToRightEndOfLineAndModifySelection: sender {
    [self moveToEndOfLineAndModifySelection: sender];
}

- (void) moveWordForward: sender {
    NSRange range = [self selectedRange];

    if (range.location < [[NS_EXTRA(NSTextView, self)->_textStorage string] length]) {
        range.location = [NS_EXTRA(NSTextView, self)->_textStorage nextWordFromIndex: range.location
                                                 forward: YES];
        range.length = 0;

        [self _setAndScrollToRange: range];
    }
}

- (void) moveWordForwardAndModifySelection: sender {
    NSRange range = [self selectedRange];
    BOOL downstream = (range.location >= NS_EXTRA(NSTextView, self)->_selectionOrigin);

    if (downstream) {
        NSUInteger location = [NS_EXTRA(NSTextView, self)->_textStorage nextWordFromIndex: NSMaxRange(range)
                                                      forward: YES];
        NSUInteger delta = location - NSMaxRange(range);

        range.length += delta;
    } else {
        NSUInteger location = [NS_EXTRA(NSTextView, self)->_textStorage nextWordFromIndex: range.location
                                                      forward: YES];
        NSUInteger delta = location - range.location;

        range.location += delta;
        range.length -= delta;
        if (range.location >= NS_EXTRA(NSTextView, self)->_selectionOrigin) {
            range.location = NS_EXTRA(NSTextView, self)->_selectionOrigin;
            range.length = 0;
        }
    }

    [self _setAndScrollToRange: range upstream: (downstream == NO)];
}

static BOOL isLineBreak(unichar c) {
    return c == '\n' || c == '\r' || c == 0x0085 || c == 0x2028 || c == 0x2029;
}

// The line of an insertion point; after a line break at the end of the text that is an empty line.
- (NSRange) _lineOfInsertionPoint: (NSUInteger) index {
    NSString *string = [self string];
    NSUInteger length = [string length];

    if (length == 0 || (index >= length && isLineBreak([string characterAtIndex: length - 1])))
        return NSMakeRange(length, 0);
    // The answer covers only what is laid out.
    [[self _backingLayoutManager] ensureLayoutForCharacterRange: NSMakeRange(MIN(index, length - 1), 1)];
    return [[self _backingLayoutManager] _softLineRangeForCharacterAtIndex: index];
}

// The place of the caret at an insertion point, at the start of its line if it is also the end of a wrapped one.
- (NSRect) _rectOfInsertionPoint: (NSUInteger) index {
    __auto_type extra = NS_EXTRA(NSTextView, self);
    NSSelectionAffinity affinity = extra->_selectionAffinity;
    extra->_selectionAffinity = NSSelectionAffinityDownstream;
    @try {
        return [self _viewRectForCharacterRange: NSMakeRange(index, 0)];
    } @finally {
        extra->_selectionAffinity = affinity;
    }
}

// Its x position in the text container.
- (CGFloat) _xOfInsertionPoint: (NSUInteger) index {
    return NSMinX([self _rectOfInsertionPoint: index]) - [self textContainerOrigin].x;
}

- (NSRange) _lineAfter: (NSRange) line down: (BOOL) down {
    if (down ? line.length == 0 : line.location == 0)
        return NSMakeRange(NSNotFound, 0);
    NSRange next = [self _lineOfInsertionPoint: down ? NSMaxRange(line) : line.location - 1];
    return down && next.location <= line.location ? NSMakeRange(NSNotFound, 0) : next;
}

// The line that is a distance above or below the middle of a line, at least the next one, which is also the answer for 0. Space
// between lines counts to the line after it in the direction of the movement. NSNotFound past the text.
- (NSRange) _lineAtDistance: (CGFloat) distance fromLine: (NSRange) line down: (BOOL) down {
    NSRange next = [self _lineAfter: line down: down];
    if (distance == 0)
        return next;
    CGFloat y = NSMidY([self _rectOfInsertionPoint: line.location]) + (down ? distance : -distance);
    if (next.location == NSNotFound || y <= [self textContainerOrigin].y)
        return NSMakeRange(NSNotFound, 0);

    NSUInteger index = [self glyphIndexForPoint: NSMakePoint([self textContainerOrigin].x, y) fractionOfDistanceThroughGlyph: NULL];
    NSRange found = [self _lineOfInsertionPoint: MIN(index, [[self string] length])];
    // At the left of a right-to-left line is its end, which can count to the line below: found is then a line too far down.
    if (!down) {
        while (found.location != NSNotFound && y <= NSMinY([self _rectOfInsertionPoint: found.location]))
            found = [self _lineAfter: found down: NO];
    } else if (y >= NSMaxY([self _rectOfInsertionPoint: found.location]))
        found = [self _lineAfter: found down: YES];
    else {
        NSRange above = [self _lineAfter: found down: NO];
        if (above.location != NSNotFound && y < NSMaxY([self _rectOfInsertionPoint: above.location]))
            found = above;
    }
    if (found.location == NSNotFound)
        return found;
    return (down ? found.location > next.location : found.location < next.location) ? found : next;
}

// The insertion point in the line that is nearest to the x position in the text container.
- (NSUInteger) _insertionPointInLine: (NSRange) line nearestTo: (CGFloat) x {
    NSString *string = [self string];
    if (line.length == 0)
        return line.location;

    // The end of a wrapped line is the start of the next one, and the end of a paragraph is before its line break.
    NSUInteger first = line.location, last = NSMaxRange(line);
    if (last < [string length] || isLineBreak([string characterAtIndex: last - 1]))
        last = last >= 2 && isLineBreakPair(string, last - 2) ? last - 2 : startOfCharacterBefore(string, last);

    NSRect rect = [[self _backingLayoutManager] lineFragmentRectForGlyphAtIndex: first effectiveRange: NULL];
    NSSize inset = NS_EXTRA(NSTextView, self)->_textContainerInset;
    NSUInteger index = [self _insertionIndexForPoint: NSMakePoint(x + inset.width, NSMidY(rect) + inset.height)];
    index = index == NSNotFound ? first : MIN(MAX(index, first), last);
    if (index == first)
        return index;
    // In a right-to-left line the end can measure the same as the place before it.
    CGFloat found = [self _xOfInsertionPoint: index], before = found;
    for (NSUInteger i = index; before == found && i > first;) {
        i = startOfCharacterBefore(string, i);
        before = [self _xOfInsertionPoint: i];
    }
    if (fabs(found - x) <= fabs(before - x))
        return index;

    // The layout manager finds nothing at a tab and beside the glyph of an attachment, and answers a place further on.
    BOOL ascending = [self _xOfInsertionPoint: first] <= [self _xOfInsertionPoint: last];
    while (endOfCharacterAt(string, first) < last) {
        NSUInteger middle = [string rangeOfComposedCharacterSequenceAtIndex: first + (last - first) / 2].location;
        if (middle <= first)
            middle = endOfCharacterAt(string, first);
        if (([self _xOfInsertionPoint: middle] <= x) == ascending)
            first = middle;
        else
            last = middle;
    }
    return fabs([self _xOfInsertionPoint: last] - x) < fabs([self _xOfInsertionPoint: first] - x) ? last : first;
}

// As on macOS, the caret goes to the insertion point nearest to the x position where the movement began, also past shorter lines;
// up from the first line it goes to the start of the text, down from the last one to its end. The distance is in points, but at least a line.
- (void) _moveVertically: (BOOL) down by: (CGFloat) distance extending: (BOOL) extending {
    __auto_type extra = NS_EXTRA(NSTextView, self);
    NSUInteger length = [[self string] length];
    NSRange range = [self selectedRange];
    NSUInteger end = NSMaxRange(range), anchor = range.location, from = down ? end : range.location, to;

    if (extending) {
        // The end of the selection that moves is the one away from where the selection began.
        if (range.length > 0 && extra->_selectionOrigin == range.location)
            from = end;
        else if (range.length > 0 && extra->_selectionOrigin == end)
            from = range.location;
        anchor = from == end ? range.location : end;
    }
    CGFloat goal = extra->_hasVerticalGoal ? extra->_verticalGoal
            : [self _xOfInsertionPoint: extending ? from : range.location];

    NSRange line = [self _lineAtDistance: distance fromLine: [self _lineOfInsertionPoint: from] down: down];
    if (line.location == NSNotFound)
        to = down ? length : 0;
    else
        to = [self _insertionPointInLine: line nearestTo: goal];

    if (!extending)
        anchor = to;
    NSRange moved = NSMakeRange(MIN(anchor, to), MAX(anchor, to) - MIN(anchor, to));
    [self _setAndScrollToRange: moved upstream: to <= anchor];
    // A delegate can have chosen another selection.
    if (!NSEqualRanges([self selectedRange], moved))
        return;
    extra->_selectionOrigin = anchor;
    extra->_verticalGoal = goal;
    extra->_hasVerticalGoal = YES;
}

- (void) moveDown: sender {
    if (NS_EXTRA(NSTextView, self)->_rangeForUserCompletion.location != NSNotFound) {
        if (NS_EXTRA(NSTextView, self)->_userCompletionSelectedItem < [NS_EXTRA(NSTextView, self)->_userCompletions count] - 1)
            NS_EXTRA(NSTextView, self)->_userCompletionSelectedItem++;

        [self insertCompletion:
                        [NS_EXTRA(NSTextView, self)->_userCompletions
                                objectAtIndex: NS_EXTRA(NSTextView, self)->_userCompletionSelectedItem]
                forPartialWordRange: NS_EXTRA(NSTextView, self)->_rangeForUserCompletion
                           movement: NSDownTextMovement
                            isFinal: NO];
        return;
    }
    [self _moveVertically: YES by: 0 extending: NO];
}

- (void) moveDownAndModifySelection: sender {
    [self _moveVertically: YES by: 0 extending: YES];
}

- (void) moveUp: sender {
    if (NS_EXTRA(NSTextView, self)->_rangeForUserCompletion.location != NSNotFound) {
        if (NS_EXTRA(NSTextView, self)->_userCompletionSelectedItem > 0)
            NS_EXTRA(NSTextView, self)->_userCompletionSelectedItem--;

        [self insertCompletion:
                        [NS_EXTRA(NSTextView, self)->_userCompletions
                                objectAtIndex: NS_EXTRA(NSTextView, self)->_userCompletionSelectedItem]
                forPartialWordRange: NS_EXTRA(NSTextView, self)->_rangeForUserCompletion
                           movement: NSUpTextMovement
                            isFinal: NO];
        return;
    }
    [self _moveVertically: NO by: 0 extending: NO];
}

- (void) moveUpAndModifySelection: sender {
    [self _moveVertically: NO by: 0 extending: YES];
}

// Returns YES if the location is in a right-to-left paragraph
- (BOOL) _locationIsLeftToRight: (NSUInteger) location {
    BOOL leftToRight = YES;
    NSString *string = [self string];
    NSUInteger length = [string length];
    if (length > 0) {
        // We'll check the bidi direction of the start of the paragraph and use
        // that as our "left" direction That's not great when mixing scripts
        // with different writing directions but that's better than always going
        // left-to-right...

        if (location >= length) {
            location = length - 1;
        }
        NSRange paragraphRange =
                [string paragraphRangeForRange: NSMakeRange(location, 1)];
        // Check the direction for that location
        uint8_t level;
        [[self _backingLayoutManager]
                 getGlyphsInRange: NSMakeRange(paragraphRange.location, 1)
                           glyphs: NULL
                 characterIndexes: NULL
                glyphInscriptions: NULL
                      elasticBits: NULL
                       bidiLevels: &level];
        leftToRight = (level & 1) == 0;
    }
    return leftToRight;
}

- (void) moveLeft: sender {
    // That really should be more complex than that, because we should actually
    // take the glyphs drawing order into account, which is not just
    // left-to-right or right-to-left
    NSRange range = [self selectedRange];
    if ([self _locationIsLeftToRight: range.location]) {
        [self moveBackward: sender];
    } else {
        [self moveForward: sender];
    }
}

- (void) moveRight: sender {
    // That really should be more complex than that, because we should actually
    // take the glyphs drawing order into account, which is not just
    // left-to-right or right-to-left
    NSRange range = [self selectedRange];
    if ([self _locationIsLeftToRight: range.location]) {
        [self moveForward: sender];
    } else {
        [self moveBackward: sender];
    }
}

// Like -moveLeft: and -moveRight:, by the direction of the text at the selection
- (void) moveLeftAndModifySelection: sender {
    NSRange range = [self selectedRange];
    if ([self _locationIsLeftToRight: range.location])
        [self moveBackwardAndModifySelection: sender];
    else
        [self moveForwardAndModifySelection: sender];
}

- (void) moveRightAndModifySelection: sender {
    NSRange range = [self selectedRange];
    if ([self _locationIsLeftToRight: range.location])
        [self moveForwardAndModifySelection: sender];
    else
        [self moveBackwardAndModifySelection: sender];
}

- (void) moveBackward: sender {
    NSRange range = [self selectedRange];

    if (range.length > 0)
        range.length = 0;
    else {
        range.location = startOfCharacterBefore([self string], range.location);
    }

    [self _setAndScrollToRange: range];
}

- (void) moveBackwardAndModifySelection: sender {
    NSRange range = [self selectedRange];
    BOOL upstream = (NSMaxRange(range) <= NS_EXTRA(NSTextView, self)->_selectionOrigin);

    NSString *string = [self string];
    if (upstream) {
        NSUInteger end = NSMaxRange(range);
        range.location = startOfCharacterBefore(string, range.location);
        range.length = end - range.location;
    } else
        range.length = MAX(startOfCharacterBefore(string, NSMaxRange(range)), range.location) - range.location;

    [self _setAndScrollToRange: range upstream: upstream];
}

- (void) moveWordBackward: sender {
    NSRange range = [self selectedRange];

    if (range.location > 0) {
        range.location = [NS_EXTRA(NSTextView, self)->_textStorage nextWordFromIndex: range.location
                                                 forward: NO];
        range.length = 0;

        [self _setAndScrollToRange: range];
    }
}

- (void) moveWordBackwardAndModifySelection: sender {
    NSRange range = [self selectedRange];
    BOOL upstream = (NSMaxRange(range) <= NS_EXTRA(NSTextView, self)->_selectionOrigin);

    if (upstream) {
        NSUInteger location = [NS_EXTRA(NSTextView, self)->_textStorage nextWordFromIndex: range.location
                                                      forward: NO];
        NSUInteger delta = range.location - location;

        range.location -= delta;
        range.length += delta;
    } else {
        NSUInteger location = [NS_EXTRA(NSTextView, self)->_textStorage nextWordFromIndex: NSMaxRange(range)
                                                      forward: NO];
        NSUInteger delta = NSMaxRange(range) - location;

        if (delta < range.length)
            range.length -= delta;
        else
            range.length = 0;
    }

    [self _setAndScrollToRange: range upstream: upstream];
}

- (void) moveToBeginningOfDocument: sender {
    [self _setAndScrollToRange: NSMakeRange(0, 0)];
}

- (void) moveToEndOfDocument: sender {
    [self _setAndScrollToRange: NSMakeRange([NS_EXTRA(NSTextView, self)->_textStorage length], 0)];
}

- (void) moveToBeginningOfDocumentAndModifySelection: sender {
    NSUInteger origin = MIN(NS_EXTRA(NSTextView, self)->_selectionOrigin, [NS_EXTRA(NSTextView, self)->_textStorage length]);
    NS_EXTRA(NSTextView, self)->_selectionOrigin = origin;
    [self setSelectedRange: NSMakeRange(0, origin)
                  affinity: NSSelectionAffinityUpstream
            stillSelecting: NO];
    [self scrollRangeToVisible: NSMakeRange(0, 0)];
}

- (void) moveToEndOfDocumentAndModifySelection: sender {
    NSUInteger length = [[NS_EXTRA(NSTextView, self)->_textStorage string] length];
    // The storage can shrink under a selection without resetting the anchor.
    NSUInteger origin = MIN(NS_EXTRA(NSTextView, self)->_selectionOrigin, length);
    [self setSelectedRange: NSMakeRange(origin, length - origin)
                  affinity: NSSelectionAffinityDownstream
            stillSelecting: NO];
    [self scrollRangeToVisible: NSMakeRange(length, 0)];
}

- (void) scrollToBeginningOfDocument: sender {
    NSRect rect = [self frame];

    [self scrollPoint: rect.origin];
}

- (void) scrollToEndOfDocument: sender {
    NSRect rect = [self frame];

    rect.origin.y += rect.size.height;

    [self scrollPoint: rect.origin];
}

- (void) deleteForward: sender {
    NSRange range = [self selectedRange];

    if (range.length == 0) {
        if (range.location >= [[self string] length])
            return;
        range.length = endOfForwardDeleteAt([self string], range.location) - range.location;
    }
    if (![self _commandShouldChangeTextInRange: range replacementString: @""])
        return;

    [self _replaceCharactersInRange: range withString: @""];
    [self didChangeText];
    [self _setAndScrollToRange: NSMakeRange(range.location, 0)];
}

// Deletes the selection, or without one the text between the location and the caret.
- (void) _deleteBackwardFrom: (NSUInteger) location to: (NSUInteger) caret {
    NSRange range = [self selectedRange];
    BOOL typing = range.length == 0;

    if (typing)
        range = NSMakeRange(location, caret - location);
    if (range.length == 0 || ![self _commandShouldChangeTextInRange: range replacementString: @""])
        return;
    [self _replaceCharactersInRange: range withString: @"" allowsTypingCoalescing: typing];
    [self didChangeText];
}

- (void) deleteBackward: sender {
    NSString *string = [self string];
    NSUInteger caret = MIN([self selectedRange].location, [string length]);

    [self _deleteBackwardFrom: startOfBackspaceBefore(string, caret) to: caret];
}

- (void) deleteBackwardByDecomposingPreviousCharacter: sender {
    NSString *string = [self string];
    NSUInteger caret = MIN([self selectedRange].location, [string length]), start = caret;

    if (caret >= 2 && (isLineBreakPair(string, caret - 2) ||
                       (CFStringIsSurrogateLowCharacter([string characterAtIndex: caret - 1]) &&
                        CFStringIsSurrogateHighCharacter([string characterAtIndex: caret - 2]))))
        start = caret - 2;
    else if (caret > 0)
        start = caret - 1;
    [self _deleteBackwardFrom: start to: caret];
}

// The deleteToXXX commands put what they remove on the kill ring shared by all
// text views (and by the _NSAppendToKillRing() family). Consecutive kills of
// one kind at the same insertion point extend one entry; anything else
// starts a new one.
//
// QUIRK: the line kills (to the beginning or end of the line) put their text
// in front of the entry, the paragraph kills behind it, and a line kill never
// continues a paragraph kill's entry or the other way round. Not documented.
// Evidence: black-box observation on macOS 26.7.3 (tier 2); two
// deleteToEndOfLine: in a row yield "<newline><first kill>", two
// deleteToEndOfParagraph: yield "<first kill><newline>", and
// deleteToBeginningOfLine: followed by deleteToEndOfLine: at one insertion
// point yield the second kill followed by the first.
// Test: appkit-kill-ring.m (test_quirk_* checks).
typedef NS_ENUM(NSInteger, NSTextViewKillKind) {
    NSTextViewKillNone = 0,
    NSTextViewKillLine,
    NSTextViewKillParagraph,
};

- (void) _killRange: (NSRange) range kind: (NSTextViewKillKind) kind {
    __auto_type extra = NS_EXTRA(NSTextView, self);
    NSRange selection = [self selectedRange];
    BOOL continuesSequence = extra->_killSequenceKind == kind &&
                             selection.length == 0 &&
                             selection.location == extra->_killSequenceLocation;
    NSString *killed = [[extra->_textStorage string] substringWithRange: range];

    if (range.length == 0 || ![self _commandShouldChangeTextInRange: range replacementString: @""])
        return;

    _NSInitializeKillRing();
    if (!continuesSequence)
        _NSNewKillRingSequence();
    if (kind == NSTextViewKillLine)
        _NSPrependToKillRing(killed);
    else
        _NSAppendToKillRing(killed);

    [self _replaceCharactersInRange: range withString: @""];
    extra->_killSequenceKind = kind;
    extra->_killSequenceLocation = [self selectedRange].location;
    [self didChangeText];
}

- (void) deleteToBeginningOfLine: sender {
    NSRange range = [self selectedRange];
    NSRange lineRange = [[self _backingLayoutManager]
            _softLineRangeForCharacterAtIndex: NSMaxRange(range)];
    NSUInteger delta = range.location - lineRange.location;

    if (range.length == 0) {
        range.location -= delta;
        range.length += delta;
    }

    [self _killRange: range kind: NSTextViewKillLine];
}

- (void) deleteToEndOfLine: sender {
    NSRange range = [self selectedRange];

    // Without a selection: the rest of the line without its line break, or
    // the line break itself when nothing else is left.
    if (range.length == 0) {
        NSString *string = [NS_EXTRA(NSTextView, self)->_textStorage string];
        NSRange lineRange = [[self _backingLayoutManager]
                _softLineRangeForCharacterAtIndex: range.location];
        NSUInteger end = NSMaxRange(lineRange);

        if (end > range.location + 1 && end <= [string length] &&
            [[NSCharacterSet newlineCharacterSet] characterIsMember: [string characterAtIndex: end - 1]])
            end--;
        if (end > range.location)
            range.length = end - range.location;
    }

    [self _killRange: range kind: NSTextViewKillLine];
}

- (void) deleteToBeginningOfParagraph: sender {
    NSRange range = [self selectedRange];
    NSRange lineRange = [[NS_EXTRA(NSTextView, self)->_textStorage string] lineRangeForRange: range];
    NSUInteger delta = range.location - lineRange.location;

    // i'm not killing the newline here, not sure how this should work.
    if (range.length == 0) {
        range.location -= delta;
        range.length += delta;
    }

    [self _killRange: range kind: NSTextViewKillParagraph];
}

- (void) deleteToEndOfParagraph: sender {
    NSRange range = [self selectedRange];
    NSString *string = [NS_EXTRA(NSTextView, self)->_textStorage string];
    NSRange lineRange = [string lineRangeForRange: range];

    // Without a selection: the rest of the paragraph without its line
    // break, or the line break itself when nothing else is left.
    if (range.length == 0) {
        NSUInteger end = NSMaxRange(lineRange);
        NSUInteger contentsEnd;

        [string getLineStart: NULL end: NULL contentsEnd: &contentsEnd forRange: range];
        if (contentsEnd > range.location)
            end = contentsEnd;
        range.length = end - range.location;
    }

    [self _killRange: range kind: NSTextViewKillParagraph];
}

// deleteToMark: is 5th and final kill-buffer-aware method (marks aren't
// implemented..)
// .. n.b. it doesn't make a lot of sense to me that deleteWordXXX doesn't use
// the kill buffer, but whatever...

- (void) yank: sender {
    _NSInitializeKillRing();
    NSString *killed = _NSYankFromKillRing();

    NS_EXTRA(NSTextView, self)->_killSequenceKind = NSTextViewKillNone;
    if ([killed length] > 0)
        [self insertText: killed];
}

- (void) deleteWordBackward: sender {
    NSRange range = [self selectedRange];
    NSUInteger nextWord = [NS_EXTRA(NSTextView, self)->_textStorage nextWordFromIndex: range.location
                                                  forward: NO];

    if (range.length == 0) {
        NSUInteger delta = range.location - nextWord;

        range.location -= delta;
        range.length += delta;
    }

    if (range.length == 0 || ![self _commandShouldChangeTextInRange: range replacementString: @""])
        return;

    [self _replaceCharactersInRange: range withString: @""];
    [self didChangeText];
}

- (void) deleteWordForward: sender {
    NSRange range = [self selectedRange];
    NSUInteger nextWord = [NS_EXTRA(NSTextView, self)->_textStorage nextWordFromIndex: range.location
                                                  forward: YES];

    if (range.length == 0 && nextWord <= [[NS_EXTRA(NSTextView, self)->_textStorage string] length]) {
        NSUInteger delta = nextWord - range.location;

        range.length += delta;
    }

    if (range.length == 0 || ![self _commandShouldChangeTextInRange: range replacementString: @""])
        return;

    [self _replaceCharactersInRange: range withString: @""];
    [self didChangeText];
}

- (void) clear: sender {
    [self deleteBackward: sender];
}

- (void) moveToBeginningOfLine: sender {
    NSLayoutManager *layoutManager = [self _backingLayoutManager];
    NSRange range = [layoutManager
            _softLineRangeForCharacterAtIndex: [self selectedRange].location];

    [self _setAndScrollToRange: NSMakeRange(range.location, 0)];
}

- (void) moveToBeginningOfLineAndModifySelection: sender {
    NSRange selectedRange = [self selectedRange];
    NSRange lineRange;
    NSUInteger index;
    BOOL upstream = NO;

    if (NSMaxRange(selectedRange) <= NS_EXTRA(NSTextView, self)->_selectionOrigin) {
        upstream = YES;
        index = selectedRange.location;
    } else
        index = NSMaxRange(selectedRange);

    lineRange = [[self _backingLayoutManager] _softLineRangeForCharacterAtIndex: index];

    if (upstream) {
        NSUInteger delta = selectedRange.location - lineRange.location;

        selectedRange.location -= delta;
        selectedRange.length += delta;
    } else {
        int delta = NSMaxRange(selectedRange) - NSMaxRange(lineRange);

        if (delta > 0 && delta < selectedRange.length)
            selectedRange.length -= delta;
        else
            selectedRange.length = 0;
    }

    [self _setAndScrollToRange: selectedRange upstream: upstream];
}

- (void) moveToEndOfLine: sender {
    NSLayoutManager *layoutManager = [self _backingLayoutManager];
    NSRange range = [layoutManager
            _softLineRangeForCharacterAtIndex: [self selectedRange].location];

    [self _setAndScrollToRange: NSMakeRange(NSMaxRange(range), 0)];
}

- (void) moveToEndOfLineAndModifySelection: sender {
    NSRange selectedRange = [self selectedRange];
    NSRange lineRange;
    NSUInteger index;
    BOOL downstream = NO;

    if (selectedRange.location >= NS_EXTRA(NSTextView, self)->_selectionOrigin) {
        downstream = YES;
        index = NSMaxRange(selectedRange);
    } else
        index = selectedRange.location;

    lineRange = [[self _backingLayoutManager] _softLineRangeForCharacterAtIndex: index];

    if (downstream) {
        NSUInteger delta = NSMaxRange(lineRange) - NSMaxRange(selectedRange);

        selectedRange.length += delta;
    } else {
        int delta = NSMaxRange(lineRange) - selectedRange.location;

        if (delta > 0 && delta < selectedRange.length) {
            selectedRange.location += delta;
            selectedRange.length -= delta;
        } else {
            selectedRange.location = NS_EXTRA(NSTextView, self)->_selectionOrigin;
            selectedRange.length = 0;
        }
    }

    [self _setAndScrollToRange: selectedRange upstream: (downstream == NO)];
}

- (void) moveToBeginningOfParagraph: sender {
    // was moveToBeginningOfLine
    NSString *string = [NS_EXTRA(NSTextView, self)->_textStorage string];
    NSRange range = [self selectedRange];
    NSRange lineRange = [string lineRangeForRange: range];

    [self _setAndScrollToRange: NSMakeRange(lineRange.location, 0)];
}

- (void) moveParagraphBackwardAndModifySelection: sender {
    NSRange range = [self selectedRange];
    BOOL upstream = (NSMaxRange(range) <= NS_EXTRA(NSTextView, self)->_selectionOrigin);

    if (upstream) {
        NSRange lineRange;
        NSUInteger delta = 0;

        lineRange = [[NS_EXTRA(NSTextView, self)->_textStorage string]
                lineRangeForRange: NSMakeRange(range.location, 0)];

        // ugh. newlines screw up the lineRangeForRange calculation.
        if (lineRange.location == range.location && range.location > 0)
            lineRange = [[NS_EXTRA(NSTextView, self)->_textStorage string]
                    lineRangeForRange: NSMakeRange(range.location - 1, 0)];

        delta = range.location - lineRange.location;

        range.location -= delta;
        range.length += delta;
    } else {
        NSRange lineRange = [[NS_EXTRA(NSTextView, self)->_textStorage string]
                lineRangeForRange: NSMakeRange(NSMaxRange(range) - 1, 0)];
        NSUInteger delta = NSMaxRange(range) - lineRange.location;

        if (delta < range.length)
            range.length -= delta;
        else
            range.length = 0;
    }

    [self _setAndScrollToRange: range upstream: upstream];
}

- (void) moveToEndOfParagraph: sender {
    // was moveToEndOfLine
    NSString *string = [NS_EXTRA(NSTextView, self)->_textStorage string];
    NSRange range = [self selectedRange];
    NSRange lineRange = [string lineRangeForRange: range];
    NSUInteger max = NSMaxRange(lineRange);

    if (max != lineRange.location && max != [string length])
        max--;

    [self _setAndScrollToRange: NSMakeRange(max, 0)];
}

- (void) moveParagraphForwardAndModifySelection: sender {
    NSRange range = [self selectedRange];
    BOOL downstream = range.location >= NS_EXTRA(NSTextView, self)->_selectionOrigin;

    if (downstream) {
        NSRange lineRange = [[NS_EXTRA(NSTextView, self)->_textStorage string]
                lineRangeForRange: NSMakeRange(NSMaxRange(range), 0)];
        NSUInteger delta = NSMaxRange(lineRange) - NSMaxRange(range);

        range.length += delta;
    } else {
        NSRange lineRange = [[NS_EXTRA(NSTextView, self)->_textStorage string]
                lineRangeForRange: NSMakeRange(range.location, 0)];
        NSUInteger delta = NSMaxRange(lineRange) - range.location;

        if (delta < range.length) {
            range.location += delta;
            range.length -= delta;
        } else {
            range.location = NS_EXTRA(NSTextView, self)->_selectionOrigin;
            range.length = 0;
        }
    }

    [self _setAndScrollToRange: range upstream: (downstream == NO)];
}

- (void) centerSelectionInVisibleArea: sender {
    [self scrollRangeToVisible: [self selectedRange]];
}

// Scrolling by a page keeps 20 points in sight, and moving the caret by one goes 8 points less than the visible height, both
// whatever the page scroll of the scroll view is.
- (void) scrollPageUp: sender {
    NSRect rect = [self visibleRect];

    rect.origin.y -= MAX(NSHeight(rect) - 20, 1);
    [self scrollPoint: rect.origin];
}

// A caret that was out of sight is then in the middle.
- (void) _movePage: (BOOL) down extending: (BOOL) extending {
    NSRect visible = [self visibleRect];
    [self _moveVertically: down by: MAX(NSHeight(visible) - 8, 1) extending: extending];

    NSRange range = [self selectedRange];
    NSUInteger moved = range.location == NS_EXTRA(NSTextView, self)->_selectionOrigin ? NSMaxRange(range) : range.location;
    NSRect caret = [self _rectOfInsertionPoint: moved];
    if (NSMinY(caret) < NSMinY(visible) || NSMaxY(caret) > NSMaxY(visible))
        [self scrollPoint: NSMakePoint(NSMinX([self visibleRect]), NSMidY(caret) - NSHeight(visible) / 2)];
}

// Where a click or a drop at the point puts the caret: before or after the character there, never inside it. NSNotFound without one.
- (NSUInteger) _insertionIndexForPoint: (NSPoint) point {
    CGFloat fraction = 0;
    NSUInteger index = [self glyphIndexForPoint: point fractionOfDistanceThroughGlyph: &fraction];
    NSString *string = [self string];

    if (index == NSNotFound || index >= [string length])
        return index;
    // The end of a line, before its line break, can be reported between CR and LF.
    if (index > 0 && isLineBreakPair(string, index - 1))
        return index - 1;
    // Only the first glyph of an emoji or an accented letter has a width; a hit on another one is a hit at its end.
    NSRange character = [string rangeOfComposedCharacterSequenceAtIndex: index];
    return fraction >= 0.5 || index > character.location ? NSMaxRange(character) : character.location;
}

- (NSUInteger) glyphIndexForPoint: (NSPoint) point
        fractionOfDistanceThroughGlyph: (CGFloat *) fraction
{
    point.x -= NS_EXTRA(NSTextView, self)->_textContainerInset.width;
    point.y -= NS_EXTRA(NSTextView, self)->_textContainerInset.height;

    return [[self _backingLayoutManager] glyphIndexForPoint: point
                                    inTextContainer: NS_EXTRA(NSTextView, self)->_textContainer
                     fractionOfDistanceThroughGlyph: fraction];
}

- (void) pageUp: sender {
    [self _movePage: NO extending: NO];
}

- (void) pageUpAndModifySelection: sender {
    [self _movePage: NO extending: YES];
}

- (void) scrollPageDown: sender {
    NSRect rect = [self visibleRect];

    rect.origin.y += MAX(NSHeight(rect) - 20, 1);
    [self scrollPoint: rect.origin];
}

- (void) pageDown: sender {
    [self _movePage: YES extending: NO];
}

- (void) pageDownAndModifySelection: sender {
    [self _movePage: YES extending: YES];
}

- (void) transpose: sender {
    NSString *string = [NS_EXTRA(NSTextView, self)->_textStorage string];
    NSUInteger length = [string length], index = [self selectedRange].location;

    if ([self selectedRange].length > 0 || index > length)
        return;

    // At the end of a line the last two characters change places. macOS leaves an emoji at the end of the text alone.
    if (index > 0 && (index == length || [string characterAtIndex: index] == '\n'))
        index--;
    if (index == length)
        return;
    NSRange after = [string rangeOfComposedCharacterSequenceAtIndex: index];
    if (after.location == 0)
        return;
    NSRange before = [string rangeOfComposedCharacterSequenceAtIndex: after.location - 1];
    NSRange range = NSUnionRange(before, after);
    NSString *transposed = [[string substringWithRange: after] stringByAppendingString: [string substringWithRange: before]];

    if (![self _commandShouldChangeTextInRange: range replacementString: transposed])
        return;

    [self _replaceCharactersInRange: range withString: transposed useTypingAttributes: NO];
    [self didChangeText];
    [self _setAndScrollToRange: NSMakeRange(NSMaxRange(range), 0)];
}

// ??? unclear as to how this works, seems to only make sense to me when on
// whitespace
- (void) transposeWords: sender {
    NSString *string = [NS_EXTRA(NSTextView, self)->_textStorage string];
    NSRange range = [self selectedRange];
    NSUInteger nextWord, previousWord;
    NSString *a, *b, *space;

    if (range.length > 0 || range.location == [string length])
        return;

    if ([[NSCharacterSet whitespaceCharacterSet]
                characterIsMember: [string characterAtIndex: range.location]] ==
        NO)
        return;

    space = [string substringWithRange: NSMakeRange(range.location, 1)];

    // The words on both sides are found in the text without the space.
    NSMutableAttributedString *joined = [[[NSMutableAttributedString alloc] initWithString: string] autorelease];
    [joined deleteCharactersInRange: NSMakeRange(range.location, 1)];
    nextWord = [joined nextWordFromIndex: range.location forward: YES];
    previousWord = [joined nextWordFromIndex: range.location forward: NO];
    a = [[joined string] substringWithRange: NSMakeRange(previousWord, range.location - previousWord)];
    b = [[joined string] substringWithRange: NSMakeRange(range.location, nextWord - range.location)];

    NSRange both = NSMakeRange(previousWord, nextWord + 1 - previousWord);
    NSString *swapped = [NSString stringWithFormat: @"%@%@%@", b, space, a];

    if (![self _commandShouldChangeTextInRange: both replacementString: swapped])
        return;
    [self _replaceCharactersInRange: both withString: swapped useTypingAttributes: NO];
    [self didChangeText];
    [self _setAndScrollToRange: NSMakeRange(nextWord + 1, 0)];
}

- (void) complete: sender {
    if (NS_EXTRA(NSTextView, self)->_rangeForUserCompletion.location !=
        NSNotFound) { // we're already in completion mode
        NSLog(@"userCompletion STATE MISMATCH!!!");
        return;
    }

    NS_EXTRA(NSTextView, self)->_rangeForUserCompletion = [self rangeForUserCompletion];
    if (NS_EXTRA(NSTextView, self)->_rangeForUserCompletion.location == NSNotFound) {
        NSBeep();
        return;
    }
    NS_EXTRA(NSTextView, self)->_userCompletionHint = [[[NS_EXTRA(NSTextView, self)->_textStorage string]
            substringWithRange: NS_EXTRA(NSTextView, self)->_rangeForUserCompletion] retain];
    NS_EXTRA(NSTextView, self)->_userCompletions =
            [[self completionsForPartialWordRange: NS_EXTRA(NSTextView, self)->_rangeForUserCompletion
                              indexOfSelectedItem: &NS_EXTRA(NSTextView, self)->_userCompletionSelectedItem]
                    retain];

    if ([NS_EXTRA(NSTextView, self)->_userCompletions count] == 0) {
        [self endUserCompletion];
        NSBeep();
        return;
    }

    // A delegate can leave the index alone, or answer -1 for none.
    if ((NSUInteger) NS_EXTRA(NSTextView, self)->_userCompletionSelectedItem >= [NS_EXTRA(NSTextView, self)->_userCompletions count])
        NS_EXTRA(NSTextView, self)->_userCompletionSelectedItem = 0;

    // Hmm, what should be the initial text movement for the completion editor?
    // Docs are unclear
    [self insertCompletion: [NS_EXTRA(NSTextView, self)->_userCompletions
                                    objectAtIndex: NS_EXTRA(NSTextView, self)->_userCompletionSelectedItem]
            forPartialWordRange: NS_EXTRA(NSTextView, self)->_rangeForUserCompletion
                       movement: NSOtherTextMovement
                        isFinal: NO];
}

- (void) endUserCompletion {
    NS_EXTRA(NSTextView, self)->_rangeForUserCompletion = NSMakeRange(NSNotFound, 0);
    [NS_EXTRA(NSTextView, self)->_userCompletionHint release];
    NS_EXTRA(NSTextView, self)->_userCompletionHint = nil;
    [NS_EXTRA(NSTextView, self)->_userCompletions release];
    NS_EXTRA(NSTextView, self)->_userCompletions = nil;
}

- (void) toggleRuler: sender {
    BOOL flag = ![self usesRuler];

    [self setUsesRuler: flag];
    [self setRulerVisible: flag];

    [self updateRuler];

    if ([sender isKindOfClass: [NSMenuItem class]]) {
        if (flag) {
            [sender setTitle: NSLocalizedStringFromTableInBundle(
                                      @"Hide Ruler", nil,
                                      [NSBundle bundleForClass: [NSTextView
                                                                        class]],
                                      @"Hide the page ruler")];
        } else {
            [sender setTitle: NSLocalizedStringFromTableInBundle(
                                      @"Show Ruler", nil,
                                      [NSBundle bundleForClass: [NSTextView
                                                                        class]],
                                      @"Show the page ruler")];
        }
    }
}

- (void) copyRuler: sender {
    NSUnimplementedMethod();
}

- (void) pasteRuler: sender {
    NSUnimplementedMethod();
}

// NSText

- delegate {
    return NS_EXTRA(NSTextView, self)->_delegate;
}

- (NSString *) string {
    NSString *string = [NS_EXTRA(NSTextView, self)->_textStorage string];
    return string != nil ? string : @"";
}

- (NSData *) RTFFromRange: (NSRange) range {
    return [NSRichTextWriter dataWithAttributedString: NS_EXTRA(NSTextView, self)->_textStorage
                                                range: range];
}

- (NSData *) RTFDFromRange: (NSRange) range {
    return [NS_EXTRA(NSTextView, self)->_textStorage RTFDFromRange: range documentAttributes: nil];
}

- (BOOL) isEditable {
    return NS_EXTRA(NSTextView, self)->_isEditable;
}

- (BOOL) isSelectable {
    return NS_EXTRA(NSTextView, self)->_isSelectable;
}

- (BOOL) isRichText {
    return NS_EXTRA(NSTextView, self)->_isRichText;
}

- (BOOL) isFieldEditor {
    return NS_EXTRA(NSTextView, self)->_isFieldEditor;
}

- (NSFont *) font {
    return NS_EXTRA(NSTextView, self)->_font;
}

- (NSTextAlignment) alignment {
    return NS_EXTRA(NSTextView, self)->_textAlignment;
}

- (NSColor *) textColor {
    return NS_EXTRA(NSTextView, self)->_textColor;
}

- (BOOL) drawsBackground {
    return NS_EXTRA(NSTextView, self)->_drawsBackground;
}

- (NSColor *) backgroundColor {
    return NS_EXTRA(NSTextView, self)->_backgroundColor;
}

- (BOOL) isHorizontallyResizable {
    return NS_EXTRA(NSTextView, self)->_isHorizontallyResizable;
}

- (BOOL) isVerticallyResizable {
    return NS_EXTRA(NSTextView, self)->_isVerticallyResizable;
}

- (NSSize) maxSize {
    return NS_EXTRA(NSTextView, self)->_maxSize;
}

- (NSSize) minSize {
    return NS_EXTRA(NSTextView, self)->_minSize;
}

- (NSRange) selectedRange {
    if ([NS_EXTRA(NSTextView, self)->_selectedRanges count] == 0)
        return NSMakeRange(0, 0);

    return [[NS_EXTRA(NSTextView, self)->_selectedRanges objectAtIndex: 0] rangeValue];
}

- (void) setDelegate: delegate {
    if (delegate == NS_EXTRA(NSTextView, self)->_delegate)
        return;

    NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
    struct {
        SEL selector;
        NSString *name;
    } notes[] = {
            {@selector(textDidBeginEditing:),
             NSTextDidBeginEditingNotification},
            {@selector(textDidEndEditing:), NSTextDidEndEditingNotification},
            {@selector(textDidChange:), NSTextDidChangeNotification},
            {@selector(textViewDidChangeSelection:),
             NSTextViewDidChangeSelectionNotification},
            {@selector(textViewDidChangeTypingAttributes:),
             NSTextViewDidChangeTypingAttributesNotification},
            {NULL, nil}};
    int i;

    if (NS_EXTRA(NSTextView, self)->_delegate != nil)
        for (i = 0; notes[i].selector != NULL; i++)
            [center removeObserver: NS_EXTRA(NSTextView, self)->_delegate name: notes[i].name object: self];

    NS_EXTRA(NSTextView, self)->_delegate = delegate;

    for (i = 0; notes[i].selector != NULL; i++)
        if ([NS_EXTRA(NSTextView, self)->_delegate respondsToSelector: notes[i].selector])
            [center addObserver: NS_EXTRA(NSTextView, self)->_delegate
                       selector: notes[i].selector
                           name: notes[i].name
                         object: self];
}

// QUIRK: -setString: and -replaceCharactersInRange:withString: do not ask the
// delegate for permission (shouldChangeTextInRange:...); the delegate is only
// consulted for user-driven edits. Observed on macOS 10.14.4 and 26.7.3 (tier
// 2, MAC-EVIDENCE V613).
// Test: appkit-textview-editing-api.m (programmatic changes skip the delegate)
- (void) setString: (NSString *) string {
    // The new text starts from the view's own attributes: typing attributes that earlier
    // typing or pasting changed are dropped (macOS 26.7.3, black-box probe: after pasting
    // 20 point text, setString: leaves typing attributes and text at the view's font).
    {
        NSMutableDictionary *reset = [NSMutableDictionary dictionary];
        if (NS_EXTRA(NSTextView, self)->_font != nil)
            [reset setObject: NS_EXTRA(NSTextView, self)->_font forKey: NSFontAttributeName];
        if (NS_EXTRA(NSTextView, self)->_textColor != nil)
            [reset setObject: NS_EXTRA(NSTextView, self)->_textColor forKey: NSForegroundColorAttributeName];
        id paragraph = [NS_EXTRA(NSTextView, self)->_typingAttributes objectForKey: NSParagraphStyleAttributeName];
        if (paragraph != nil)
            [reset setObject: paragraph forKey: NSParagraphStyleAttributeName];
        [NS_EXTRA(NSTextView, self)->_typingAttributes release];
        NS_EXTRA(NSTextView, self)->_typingAttributes = [reset retain];
    }
    NS_EXTRA(NSTextView, self)->_programmaticChange++;
    [self _replaceCharactersInRange: NSMakeRange(0, [NS_EXTRA(NSTextView, self)->_textStorage length])
                         withString: string];
    NS_EXTRA(NSTextView, self)->_programmaticChange--;
    // this does not didChangeText
}

- (void) updateFontPanel {
    if ([self usesFontPanel] == NO) {
        return;
    }

    NSRange selectedRange = [self selectedRange];
    if (selectedRange.length == 0) {
        // Use the font from the typing attributes
        NSFont *font = _NSFontUnwrappingUIFont([NS_EXTRA(NSTextView, self)->_typingAttributes objectForKey: NSFontAttributeName]);
        if (font) {
            [[NSFontManager sharedFontManager] setSelectedFont: font
                                                    isMultiple: NO];
        }
    } else {
        // Use the font at the selection point and check if the selection is
        // using any other font. Runs that only differ in other attributes
        // (underline, colour, ...) are not another font, and a run without a
        // font attribute uses the view's font.
        NSTextStorage *storage = NS_EXTRA(NSTextView, self)->_textStorage;
        NSFont *defaultFont = _NSFontUnwrappingUIFont([self font]) ?: [NSFont userFontOfSize: 0];
        NSRange effectiveRange = NSMakeRange(0, 0);
        NSFont *font = _NSFontUnwrappingUIFont([storage attribute: NSFontAttributeName
                                                          atIndex: selectedRange.location
                                            longestEffectiveRange: &effectiveRange
                                                          inRange: selectedRange]);
        if (font == nil)
            font = defaultFont;
        BOOL isMultiple = NO;
        NSUInteger position = NSMaxRange(effectiveRange);
        while (isMultiple == NO && position < NSMaxRange(selectedRange)) {
            NSFont *other = _NSFontUnwrappingUIFont([storage attribute: NSFontAttributeName
                                                               atIndex: position
                                                 longestEffectiveRange: &effectiveRange
                                                               inRange: selectedRange]);
            if (other == nil)
                other = defaultFont;
            if (other != font && [other isEqual: font] == NO)
                isMultiple = YES;
            if (effectiveRange.length == 0)
                break;
            position = NSMaxRange(effectiveRange);
        }
        if (font) {
            [[NSFontManager sharedFontManager] setSelectedFont: font
                                                    isMultiple: isMultiple];
        }
    }
}

// Update the typing attributes according to the current selection
- (void) _updateTypingAttributes {
    if (NS_EXTRA(NSTextView, self)->_isRichText == NO) {
        NSTextStorage *storage = [self textStorage];
        NSUInteger length = [storage length];
        NSParagraphStyle *existingStyle = nil;
        NSArray *writingDirection = nil;
        if (length > 0) {
            NSRange sel = [self selectedRange];
            NSUInteger index = (sel.location == NSNotFound) ? 0 : sel.location;
            if (index > 0 && sel.length == 0)
                index--;
            if (index >= length)
                index = length - 1;
            existingStyle = [storage attribute: NSParagraphStyleAttributeName
                                       atIndex: index
                                effectiveRange: NULL];
            writingDirection = [storage attribute: NSWritingDirectionAttributeName
                                          atIndex: index
                                   effectiveRange: NULL];
        } else {
            NSDictionary *current = [self typingAttributes];
            existingStyle = [current objectForKey: NSParagraphStyleAttributeName];
            writingDirection = [current objectForKey: NSWritingDirectionAttributeName];
        }
        // The paragraph style is that of the text at the selection. An empty text, or text with no paragraph style, keeps
        // the one the view had: its line height, spacing, indents and tabs hold for what is typed next. Observed on
        // macOS 26.7.3.
        // Test: tests/appkit-textview-plain-paragraph-style.m
        if (existingStyle == nil)
            existingStyle = [[self typingAttributes] objectForKey: NSParagraphStyleAttributeName];
        NSMutableParagraphStyle *style =
                [[(existingStyle ?: [NSParagraphStyle defaultParagraphStyle]) mutableCopy] autorelease];
        [style setAlignment: NS_EXTRA(NSTextView, self)->_textAlignment];
        NSFont *font = NS_EXTRA(NSTextView, self)->_font ?: [NSFont userFontOfSize: 0];
        NSMutableDictionary *attributes =
                [NSMutableDictionary dictionaryWithObject: style
                                                   forKey: NSParagraphStyleAttributeName];
        if (font != nil)
            [attributes setObject: font forKey: NSFontAttributeName];
        if (writingDirection != nil)
            [attributes setObject: writingDirection forKey: NSWritingDirectionAttributeName];
        if ([attributes isEqualToDictionary: [self typingAttributes]] == NO) {
            [self setTypingAttributes: attributes];
        }
        return;
    }
    // Update the typing attributes according to the start point of the
    // selection if the current string isn't empty
    int length = [[self textStorage] length];
    if (length > 0) {
        int rangeLength = 0;
        NSArray *ranges = [self selectedRanges];
        if ([ranges count] && length) {
            int min = length + 1;
            for (int i = 0; i < [ranges count]; ++i) {
                NSRange range = [[ranges objectAtIndex: i] rangeValue];
                if (range.location < min) {
                    min = range.location;
                    rangeLength = range.length;
                }
            }
            if (min > 0 && rangeLength == 0) {
                // Use attributes of the char just before the insertion point
                // when we just have an insert point
                min = min - 1;
            }
            if (min >= 0 && min < length) {
                NSDictionary *attributes =
                        [[self textStorage] attributesAtIndex: min
                                               effectiveRange: NULL];
                if (attributes &&
                    [attributes isEqualToDictionary: [self typingAttributes]] ==
                            NO) {
                    [self setTypingAttributes: attributes];
                }
            }
        }
        [self updateFontPanel];
    }
}

// Should this be related to typingAttributes somehow?
- (NSDictionary *) _stringAttributes {
    NSMutableDictionary *result = [NSMutableDictionary dictionary];

    NSFont *font = NS_EXTRA(NSTextView, self)->_font ?: [NSFont userFontOfSize: 0];
    if (font != nil)
        [result setObject: font forKey: NSFontAttributeName];
    if (NS_EXTRA(NSTextView, self)->_textColor != nil)
        [result setObject: NS_EXTRA(NSTextView, self)->_textColor forKey: NSForegroundColorAttributeName];
    return result;
}

// Records the attributes of the range for undo, as one step; call it before changing them. An empty range changes nothing,
// so there is nothing to record (recording asks the storage for attributes at the start of the range, which an empty storage
// does not have).
- (void) _registerAttributesUndoForRange: (NSRange) range {
    if (NS_EXTRA(NSTextView, self)->_allowsUndo && NS_EXTRA(NSTextView, self)->_programmaticChange == 0 &&
        self.undoManager && range.length > 0) {
        [self breakUndoCoalescing];

        NSUndoSetAttributes *undoSetAttributes = [[[NSUndoSetAttributes alloc]
                initWithAffectedRange: range
                        layoutManager: [self _backingLayoutManager]
                          undoManager: self.undoManager] autorelease];
        [[self.undoManager prepareWithInvocationTarget: undoSetAttributes]
                undoRedo: self.textStorage];
    }
}

// Add attributes with undo support
- (void) _addAttributes: (NSDictionary *) attributes range: (NSRange) range {
    [self _registerAttributesUndoForRange: range];
    [[self textStorage] addAttributes: attributes range: range];
}

- (void) _addAttribute: (NSString *) key
                 value: (id) value
                 range: (NSRange) range
{
    NSDictionary *attributes = [NSDictionary dictionaryWithObject: value
                                                           forKey: key];
    [self _addAttributes: attributes range: range];
}

// Remove attributes with undo support
- (void) _removeAttribute: (NSString *) key range: (NSRange) range {
    [self _registerAttributesUndoForRange: range];
    [[self textStorage] removeAttribute: key range: range];
}

// The methods by which an application changes the text or its attributes record no undo; the user's commands, which
// use the private methods or record the change first, do. Black-box observation on macOS 26.7.3.
// Test: appkit-textview-programmatic-undo.
- (void) replaceCharactersInRange: (NSRange) range
                       withString: (NSString *) string
{
    NS_EXTRA(NSTextView, self)->_programmaticChange++;
    [self _replaceCharactersInRange: range
                         withString: string
                useTypingAttributes: NO];
    NS_EXTRA(NSTextView, self)->_programmaticChange--;
}

// Records the replacement of a range before it is made. Typing is joined with what was typed just before it, and marked text
// with the marked text that it replaces, wherever the selection in that is: undo takes back a whole composition.
- (void) _registerUndoForRange: (NSRange) range newLength: (NSUInteger) newLength typing: (BOOL) typing marked: (BOOL) marked
{
    __auto_type extra = NS_EXTRA(NSTextView, self);
    NSRange replacement = NSMakeRange(range.location, newLength);

    if (extra->_programmaticChange != 0 || !extra->_allowsUndo || ![[self undoManager] isUndoRegistrationEnabled]) {
        // What is typed next is not coalesced with what was typed before this change.
        [self breakUndoCoalescing];
        return;
    }
    if (!typing) {
        [self breakUndoCoalescing];
        NSUndoReplaceCharacters *replace = [[[NSUndoReplaceCharacters alloc]
                initWithAffectedRange: range
                        layoutManager: [self _backingLayoutManager]
                          undoManager: [self undoManager]
                     replacementRange: replacement] autorelease];
        [[[self undoManager] prepareWithInvocationTarget: replace] undoRedo: [self textStorage]];
        return;
    }

    if ([extra->_undoTyping undoManager] != [self undoManager] || ![extra->_undoTyping isLatestUndoAction] ||
        ![extra->_undoTyping coalesceAffectedRange: range
                                  replacementRange: replacement
                                     selectedRange: marked ? NSMakeRange(NSMaxRange(range), 0) : [self selectedRange]
                                              text: extra->_textStorage])
        [self breakUndoCoalescing];
    if (extra->_undoTyping == nil) {
        extra->_undoTyping = [[NSUndoTyping alloc] initWithAffectedRange: range
                                                           layoutManager: [self _backingLayoutManager]
                                                             undoManager: [self undoManager]
                                                        replacementRange: replacement];
        [extra->_undoTyping registerUndoInTextStorage: [self textStorage]];
    }
}

// Replace characters with undo support (and with coalescing typing events if
// allowsTypingCoalescing is YES)
- (void) _replaceCharactersInRange: (NSRange) range
                        withString: (id) string
               useTypingAttributes: (BOOL) useTypingAttributes
            allowsTypingCoalescing: (BOOL) allowsTypingCoalescing
{
    if (NS_EXTRA(NSTextView, self)->_textStorage == nil) {
        if (!NS_EXTRA(NSTextView, self)->_updatingMarkedText)
            [self _clearMarkedText];
        [self breakUndoCoalescing];
        return;
    }

    if (range.location == NSNotFound || range.location > [NS_EXTRA(NSTextView, self)->_textStorage length])
        range = NSMakeRange([NS_EXTRA(NSTextView, self)->_textStorage length], 0);
    if (range.location + range.length > [NS_EXTRA(NSTextView, self)->_textStorage length])
        range.length = [NS_EXTRA(NSTextView, self)->_textStorage length] - range.location;

    BOOL replacesMarked = NS_EXTRA(NSTextView, self)->_hasMarkedText &&
            NSEqualRanges(range, NS_EXTRA(NSTextView, self)->_markedRange);
    // Any change of the text other than marking ends marked text.
    if (!NS_EXTRA(NSTextView, self)->_updatingMarkedText)
        [self _clearMarkedText];

    [self _registerUndoForRange: range
                      newLength: [string length]
                         typing: allowsTypingCoalescing
                         marked: replacesMarked];
    if (NS_EXTRA(NSTextView, self)->_isRichText) {
        NSAttributedString *attrString = nil;
        // Use the typing attributes for the inserted string
        if ([string isKindOfClass: [NSAttributedString class]]) {
            attrString = string;
            if (useTypingAttributes) {
                // We're going to merge the attributes
                NSMutableAttributedString *mutableAttrString =
                        [[string mutableCopy] autorelease];
                [mutableAttrString
                        addAttributes: [self typingAttributes]
                                range: NSMakeRange(0, [string length])];
                attrString = mutableAttrString;
            }
        } else {
            attrString = [[[NSAttributedString alloc]
                    initWithString: string
                        attributes: [self typingAttributes]] autorelease];
        }
        [NS_EXTRA(NSTextView, self)->_textStorage replaceCharactersInRange: range
                          withAttributedString: attrString];
    } else {
        // Even though we're not rich text we have to set the typing attributes
        // if we want the layout manager to honor the font settings of this text
        // view. If the layout manager doesn't find a font in the attributed
        // string it'll substitute 12 pt Arial causing layout trouble for mini
        // text fields and other woe.
        if ([string isKindOfClass: [NSAttributedString class]]) {
            NSAttributedString *str = (NSAttributedString *) string;
            string = [str string];
        }
        NSAttributedString *attrString = [[[NSAttributedString alloc]
                initWithString: string
                    attributes: [self typingAttributes]] autorelease];
        [NS_EXTRA(NSTextView, self)->_textStorage replaceCharactersInRange: range
                          withAttributedString: attrString];
    }

    // TODO: this needs to be optimized to check the changed range expanded
    // (probably to paragraphs)
    [self _continuousSpellCheckWithInvalidatedRange: NSMakeRange(
                                                             range.location,
                                                             [string length])];

    [self setSelectedRange: NSMakeRange(range.location + [string length], 0)];
}

- (void) _replaceCharactersInRange: (NSRange) range withString: (id) string {
    [self _replaceCharactersInRange: range
                         withString: string
                useTypingAttributes: YES
             allowsTypingCoalescing: NO];
}

- (void) _replaceCharactersInRange: (NSRange) range
                        withString: (id) string
               useTypingAttributes: (BOOL) useTypingAttributes
{
    [self _replaceCharactersInRange: range
                         withString: string
                useTypingAttributes: useTypingAttributes
             allowsTypingCoalescing: NO];
}

- (void) _replaceCharactersInRange: (NSRange) range
                        withString: (id) string
            allowsTypingCoalescing: (BOOL) allowsTypingCoalescing
{
    [self _replaceCharactersInRange: range
                         withString: string
                useTypingAttributes: YES
             allowsTypingCoalescing: allowsTypingCoalescing];
}

- (BOOL) readRTFDFromFile: (NSString *) path {
    NSAttributedString *contents =
            [NSRichTextReader attributedStringWithContentsOfFile: path];

    // Missing or unreadable file: report failure and keep the current text.
    if (contents == nil)
        return NO;

    [NS_EXTRA(NSTextView, self)->_textStorage setAttributedString: contents];
    return YES;
}

- (void) replaceCharactersInRange: (NSRange) range withRTF: (NSData *) rtf {
    NSAttributedString *astring =
            [NSRichTextReader attributedStringWithData: rtf];

    NS_EXTRA(NSTextView, self)->_programmaticChange++;
    [self _replaceCharactersInRange: range
                         withString: astring
                useTypingAttributes: NO];
    NS_EXTRA(NSTextView, self)->_programmaticChange--;
    [self setSelectedRange: NSMakeRange(range.location + [astring length], 0)];
}

- (void) replaceCharactersInRange: (NSRange) range withRTFD: (NSData *) rtfd {
    NSAttributedString *astring =
            [[[NSAttributedString alloc] initWithRTFD: rtfd documentAttributes: NULL] autorelease];

    if (astring == nil)
        return;
    NS_EXTRA(NSTextView, self)->_programmaticChange++;
    [self _replaceCharactersInRange: range
                         withString: astring
                useTypingAttributes: NO];
    NS_EXTRA(NSTextView, self)->_programmaticChange--;
    [self setSelectedRange: NSMakeRange(range.location + [astring length], 0)];
}

// A text view that is editable is also selectable, and one that is not selectable is not editable, the coupling NSCell
// has (as its reference says). The last setter wins its own side, so -setEditable:YES makes the view selectable,
// -setSelectable:NO makes it not editable, and -setEditable:NO and -setSelectable:YES leave the other flag alone.
// Evidence: black-box observation on macOS 26.1 (tier 2, Mac probe P32 section 1): [setEditable:YES, setSelectable:NO]
// reads back editable 0 selectable 0, [setSelectable:NO, setEditable:YES] reads back 1 1, and with editable 0
// selectable 1 either order keeps 0 1. Test: appkit-textview-editable-selectable
- (void) setEditable: (BOOL) flag {
    NS_EXTRA(NSTextView, self)->_isEditable = flag;
    if (flag)
        NS_EXTRA(NSTextView, self)->_isSelectable = YES;
    [self updateDragTypeRegistration];
    [NS_EXTRA(NSTextView, self)->_inspectorBarView update];
}

- (void) setSelectable: (BOOL) flag {
    NS_EXTRA(NSTextView, self)->_isSelectable = flag;
    if (!flag) {
        NS_EXTRA(NSTextView, self)->_isEditable = NO;
        [self updateDragTypeRegistration];
    }
    [NS_EXTRA(NSTextView, self)->_inspectorBarView update];
}

- (void) setRichText: (BOOL) flag {
    NS_EXTRA(NSTextView, self)->_isRichText = flag;
    [NS_EXTRA(NSTextView, self)->_inspectorBarView update];
}

- (void) setFieldEditor: (BOOL) flag {
    NS_EXTRA(NSTextView, self)->_isFieldEditor = flag;
    [self _updateInspectorBar];
}

- (void) setFont: (NSFont *) font {
    NS_EXTRA(NSTextView, self)->_programmaticChange++;
    [font retain];
    [NS_EXTRA(NSTextView, self)->_font release];
    NS_EXTRA(NSTextView, self)->_font = font;
    NSRange allRange = NSMakeRange(0, [[self textStorage] length]);
    if (NS_EXTRA(NSTextView, self)->_font != nil)
        [self _addAttribute: NSFontAttributeName value: NS_EXTRA(NSTextView, self)->_font range: allRange];
    else
        [self _removeAttribute: NSFontAttributeName range: allRange];
    [self _updateTypingAttributes];
    NS_EXTRA(NSTextView, self)->_programmaticChange--;
}

- (void) setFont: (NSFont *) font range: (NSRange) range {
    NS_EXTRA(NSTextView, self)->_programmaticChange++;
    if (NSMaxRange(range) >= [[self textStorage] length]) {
        [font retain];
        [NS_EXTRA(NSTextView, self)->_font release];
        NS_EXTRA(NSTextView, self)->_font = font;
    }
    if (font != nil)
        [self _addAttribute: NSFontAttributeName value: font range: range];
    else
        [self _removeAttribute: NSFontAttributeName range: range];
    [self _updateTypingAttributes];
    NS_EXTRA(NSTextView, self)->_programmaticChange--;
}

- (NSRange) _rangeForSelectedParagraph {
    if (!NS_EXTRA(NSTextView, self)->_isRichText)
        return NSMakeRange(0, [[self textStorage] length]);
    else {
        NSRange range = [self selectedRange];

        return [[[self textStorage] string] paragraphRangeForRange: range];
    }
}

// Sets the alignment of the paragraph styles in the range, each on a copy of its own style: lists, indents and spacing of a
// paragraph stay as they are. An empty range (the empty last paragraph) has no style to change, so only the typing attributes
// get the alignment.
- (void) _setAlignment: (NSTextAlignment) alignment range: (NSRange) range {
    NSTextStorage *storage = [self textStorage];

    if (range.length > 0) {
        [self _registerAttributesUndoForRange: range];
        [storage setAlignment: alignment range: range];
    }

    // This method is always been called with the selected range - so update the
    // typing attributes with that
    NSMutableDictionary *attributes = [[[self typingAttributes] mutableCopy] autorelease];
    if (attributes == nil) {
        attributes = [NSMutableDictionary dictionary];
    }
    NSParagraphStyle *typingStyle = [attributes objectForKey: NSParagraphStyleAttributeName];
    NSMutableParagraphStyle *style =
            [[(typingStyle ? typingStyle : [NSParagraphStyle defaultParagraphStyle]) mutableCopy] autorelease];
    [style setAlignment: alignment];
    [attributes setObject: style forKey: NSParagraphStyleAttributeName];
    [self setTypingAttributes: attributes];
}

- (void) setAlignment: (NSTextAlignment) alignment {
    NS_EXTRA(NSTextView, self)->_programmaticChange++;
    [self _setAlignment: alignment
                  range: NSMakeRange(0, [[self textStorage] length])];
    NS_EXTRA(NSTextView, self)->_textAlignment = alignment;
    NS_EXTRA(NSTextView, self)->_programmaticChange--;
}

- (void) setTextColor: (NSColor *) color {
    color = [color copy];
    [NS_EXTRA(NSTextView, self)->_textColor release];
    NS_EXTRA(NSTextView, self)->_textColor = color;
    [self setTextColor: NS_EXTRA(NSTextView, self)->_textColor
                 range: NSMakeRange(0, [[self textStorage] length])];

    [self _updateTypingAttributes];
}

- (void) setTextColor: (NSColor *) color range: (NSRange) range {
    NS_EXTRA(NSTextView, self)->_programmaticChange++;
    if (color == nil)
        [self _removeAttribute: NSForegroundColorAttributeName range: range];
    else
        [self _addAttribute: NSForegroundColorAttributeName
                      value: color
                      range: range];

    [self _updateTypingAttributes];
    NS_EXTRA(NSTextView, self)->_programmaticChange--;
}

- (void) setDrawsBackground: (BOOL) flag {
    NS_EXTRA(NSTextView, self)->_drawsBackground = flag;
    [self setNeedsDisplay: YES];
}

- (void) setBackgroundColor: (NSColor *) color {
    color = [color copy];
    [NS_EXTRA(NSTextView, self)->_backgroundColor release];
    NS_EXTRA(NSTextView, self)->_backgroundColor = color;
    [self setNeedsDisplay: YES];
}

// Whether the view resizes to fit its text is independent of whether its text
// container tracks the view's size: a view that grows with its text must keep a
// container that does not follow its height, or the text stops at the view's
// current height. Test: appkit-textview-grows-with-text.m
- (void) setHorizontallyResizable: (BOOL) flag {
    NS_EXTRA(NSTextView, self)->_isHorizontallyResizable = flag;
}

- (void) setVerticallyResizable: (BOOL) flag {
    NS_EXTRA(NSTextView, self)->_isVerticallyResizable = flag;
}

- (void) setMaxSize: (NSSize) size {
    NS_EXTRA(NSTextView, self)->_maxSize = size;
}

- (void) setMinSize: (NSSize) size {
    NS_EXTRA(NSTextView, self)->_minSize = size;
}

- (void) setSelectedRange: (NSRange) range {
    // The plain setter resets the affinity to upstream (as on macOS 26.7.3 and 10.14.4;
    // test appkit-textview-api-defaults)
    [self setSelectedRange: range
                  affinity: NSSelectionAffinityUpstream
            stillSelecting: NO];
}

- (NSSize) _textContainerSizeForViewSize: (NSSize) size {
    return NSMakeSize(size.width - NS_EXTRA(NSTextView, self)->_textContainerInset.width * 2,
                      size.height - NS_EXTRA(NSTextView, self)->_textContainerInset.height * 2);
}

// This should be done in NSTextContainer with notifications
- (void) _configureTextContainerSize {
    NSSize containerSize = [[self textContainer] containerSize];
    NSSize insetSize = [self _textContainerSizeForViewSize: [self bounds].size];

    // The container follows the view only in the directions in which it tracks it, whether or not the view resizes to
    // its text (black-box observation on macOS 26; test: appkit-textview-untracked-container). That of a field editor
    // tracks nothing: the cells here rely on the view to size it.
    BOOL fieldEditor = [self isFieldEditor];
    if (fieldEditor ? ![self isHorizontallyResizable] : [[self textContainer] widthTracksTextView])
        containerSize.width = insetSize.width;

    if (fieldEditor ? ![self isVerticallyResizable] : [[self textContainer] heightTracksTextView])
        containerSize.height = insetSize.height;

    [[self textContainer] setContainerSize: containerSize];
}

- (void) sizeToFit {
    NSRect usedRect, extraRect;
    NSSize size;

    [self _configureTextContainerSize];

    usedRect = [[self _backingLayoutManager]
            usedRectForTextContainer: [self textContainer]];
    extraRect = [[self _backingLayoutManager] extraLineFragmentUsedRect];
    if (!NSEqualRects(extraRect, NSZeroRect)) {
        extraRect.size.width = NSMaxX(usedRect) - NSMinX(extraRect);
        usedRect = NSUnionRect(usedRect, extraRect);
    }
    // Used rects already cover the padding on both sides of the line.
    size.width = NSMaxX(usedRect) + NS_EXTRA(NSTextView, self)->_textContainerInset.width * 2;
    size.height = usedRect.size.height + NS_EXTRA(NSTextView, self)->_textContainerInset.height * 2;

    if (![self isHorizontallyResizable])
        size.width = [self frame].size.width;
    else
        size.width = MAX([self frame].size.width, size.width);

    if (![self isVerticallyResizable])
        size.height = [self frame].size.height;
    else {

        NSClipView *clipView = (NSClipView *) [self superview];

        if ([clipView isKindOfClass: [NSClipView class]]) {
            // if we're in a clip view we should at be at least as big as the
            // clip view
            if (size.height < [clipView bounds].size.height)
                size.height = [clipView bounds].size.height;
            if (size.width < [clipView bounds].size.width)
                size.width = [clipView bounds].size.width;
        } else {
            // we should at least be our frame size if we're not in a clip view
            size.height = MAX([self frame].size.height, size.height);
        }
    }
    if ([self isHorizontallyResizable] || [self isVerticallyResizable])
        [self setFrameSize: size];
}

- (void) scrollRangeToVisible: (NSRange) range {
    NSRect rect = [self _viewRectForCharacterRange: range];

    rect = NSInsetRect(rect, -2, -2);
    [self scrollRectToVisible: rect];
}

- (void) copyFont: (id) sender {
    if (![self isRichText])
        return;
    NSTextStorage *storage = [self textStorage];
    NSRange range = [self selectedRange];
    NSDictionary *attributes;
    if (range.length > 0 && range.location < [storage length]) {
        attributes = [storage fontAttributesInRange: range];
    } else {
        NSAttributedString *sample = [[[NSAttributedString alloc] initWithString: @" "
                                                                      attributes: [self typingAttributes]] autorelease];
        attributes = [sample fontAttributesInRange: NSMakeRange(0, 1)];
    }
    NSMutableDictionary *copied = [NSMutableDictionary dictionaryWithDictionary: attributes];
    NSFont *font = _NSFontUnwrappingUIFont([copied objectForKey: NSFontAttributeName]);
    if (font == nil)
        font = [self font] ?: [NSFont userFontOfSize: 0];
    if (font != nil)
        [copied setObject: font forKey: NSFontAttributeName];
    NSData *data = [NSKeyedArchiver archivedDataWithRootObject: copied requiringSecureCoding: YES error: NULL];
    if (data != nil) {
        NSPasteboard *pasteboard = [NSPasteboard pasteboardWithName: NSFontPboard];
        [pasteboard declareTypes: [NSArray arrayWithObject: NSPasteboardTypeFont] owner: nil];
        [pasteboard setData: data forType: NSPasteboardTypeFont];
    }
}

- (void) _applyTypingAttributesWithUndo: (NSDictionary *) attributes {
    NSDictionary *old = [self typingAttributes];
    if ([attributes isEqualToDictionary: old])
        return;
    if ([self allowsUndo])
        [[[self undoManager] prepareWithInvocationTarget: self] _applyTypingAttributesWithUndo: old];
    [self setTypingAttributes: attributes];
}

- (void) pasteFont: (id) sender {
    if (![self isRichText] || ![self isEditable])
        return;
    NSPasteboard *pasteboard = [NSPasteboard pasteboardWithName: NSFontPboard];
    NSData *data = [pasteboard dataForType: NSPasteboardTypeFont];
    if (data == nil)
        return;
    NSSet *classes = [NSSet setWithObjects: [NSDictionary class], [NSString class], [NSFont class],
                      [NSColor class], [NSNumber class], [NSShadow class], nil];
    id decoded = [NSKeyedUnarchiver unarchivedObjectOfClasses: classes fromData: data error: NULL];
    if (![decoded isKindOfClass: [NSDictionary class]] || [decoded count] == 0)
        return;
    NSAttributedString *sample = [[[NSAttributedString alloc] initWithString: @" " attributes: decoded] autorelease];
    NSDictionary *restored = [sample fontAttributesInRange: NSMakeRange(0, 1)];
    NSMutableDictionary *attributes = [NSMutableDictionary dictionary];
    for (NSString *key in restored) {
        id value = [restored objectForKey: key];
        Class type = [NSNumber class];
        if ([key isEqualToString: NSFontAttributeName])
            type = [NSFont class];
        else if ([key isEqualToString: NSShadowAttributeName])
            type = [NSShadow class];
        else if ([key isEqualToString: NSForegroundColorAttributeName] ||
                 [key isEqualToString: NSBackgroundColorAttributeName] ||
                 [key isEqualToString: NSUnderlineColorAttributeName] ||
                 [key isEqualToString: NSStrikethroughColorAttributeName] ||
                 [key isEqualToString: NSStrokeColorAttributeName])
            type = [NSColor class];
        if ([value isKindOfClass: type])
            [attributes setObject: value forKey: key];
    }
    if ([attributes count] == 0)
        return;

    NSRange range = [self rangeForUserCharacterAttributeChange];
    if (range.location == NSNotFound ||
        ![self shouldChangeTextInRange: range replacementString: nil])
        return;
    NSMutableDictionary *typing = [NSMutableDictionary dictionaryWithDictionary: [self typingAttributes]];
    [typing addEntriesFromDictionary: attributes];
    [self _applyTypingAttributesWithUndo: typing];
    if (range.length > 0) {
        [[self textStorage] addAttributes: attributes range: range];
        [self didChangeText];
    }
}

// Plain text takes the level too (macOS 10.14.4 and 27.3).
- (void) _changeSelectionSuperscript: (NSInteger) step {
    if (![self isEditable])
        return;
    NSRange range = [self rangeForUserCharacterAttributeChange];
    if (range.location == NSNotFound ||
        ![self shouldChangeTextInRange: range replacementString: nil])
        return;

    NSMutableDictionary *typing = [NSMutableDictionary dictionaryWithDictionary: [self typingAttributes]];
    NSInteger level = [[typing objectForKey: NSSuperscriptAttributeName] integerValue];
    if (step == 0)
        level = 0;
    else if (step > 0 && level < NSIntegerMax)
        level++;
    else if (step < 0 && level > NSIntegerMin)
        level--;
    if (level != 0)
        [typing setObject: [NSNumber numberWithInteger: level] forKey: NSSuperscriptAttributeName];
    else
        [typing removeObjectForKey: NSSuperscriptAttributeName];
    [self _applyTypingAttributesWithUndo: typing];

    if (range.length > 0) {
        NSTextStorage *storage = [self textStorage];
        if (step > 0)
            [storage superscriptRange: range];
        else if (step < 0)
            [storage subscriptRange: range];
        else
            [storage unscriptRange: range];
        [self didChangeText];
    }
}

- (void) superscript: (id) sender {
    [self _changeSelectionSuperscript: 1];
}

- (void) subscript: (id) sender {
    [self _changeSelectionSuperscript: -1];
}

- (void) unscript: (id) sender {
    [self _changeSelectionSuperscript: 0];
}

// A change of the font in a plain view applies to the whole text and goes
// through the delegate like any edit; a view that cannot be edited, or has no
// editable range, changes nothing (macOS 10.14.4 and 26.7.3). The font
// manager's own selected font is not touched here: it converts that itself.
// Test: tests/appkit-fontmanager-changefont-size.m
- (void) changeFont: sender {
    NSRange range = [self rangeForUserCharacterAttributeChange];
    if (range.location == NSNotFound) {
        return;
    }

    if (![self isRichText]) {
        NSFont *oldFont = _NSFontUnwrappingUIFont([self font]) ?: [NSFont userFontOfSize: 0];
        NSFont *font = [sender convertFont: oldFont];
        if (font != nil && ![font isEqual: oldFont]) {
            NSRange all = NSMakeRange(0, [[self textStorage] length]);
            if (range.length == 0) {
                [self _registerAttributesUndoForRange: all];
                [self setFont: font];
            } else if ([self _commandShouldChangeTextInRange: range replacementString: nil]) {
                [self _registerAttributesUndoForRange: all];
                [self setFont: font];
                [self didChangeText];
            }
        }
        return;
    }

    NSFont *defaultFont = _NSFontUnwrappingUIFont([self font]) ?: [NSFont userFontOfSize: 0];

    // A caret has no text to change: only the typing attributes below.
    if (range.length > 0) {
        if (![self _commandShouldChangeTextInRange: range replacementString: nil]) {
            return;
        }

        // Convert before editing, so that nothing is recorded for undo or reported when no run converts.
        NSMutableArray *changes = [NSMutableArray array];
        NSTextStorage *storage = NS_EXTRA(NSTextView, self)->_textStorage;
        for (NSUInteger location = range.location; location < NSMaxRange(range);) {
            NSRange runRange;
            id value = [storage attribute: NSFontAttributeName
                                  atIndex: location
                    longestEffectiveRange: &runRange
                                  inRange: range];
            NSFont *oldFont = _NSFontUnwrappingUIFont(value) ?: defaultFont;
            NSFont *font = [sender convertFont: oldFont];
            if (font != nil && ![font isEqual: oldFont]) {
                [changes addObject: [NSArray arrayWithObjects: [NSValue valueWithRange: runRange], font, nil]];
            }
            if (runRange.length == 0)
                break;
            location = NSMaxRange(runRange);
        }

        if ([changes count] > 0) {
            // One undo step for the whole change.
            [self _registerAttributesUndoForRange: range];
            [NS_EXTRA(NSTextView, self)->_textStorage beginEditing];
            for (NSArray *change in changes) {
                [NS_EXTRA(NSTextView, self)->_textStorage
                        addAttribute: NSFontAttributeName
                               value: [change objectAtIndex: 1]
                               range: [[change objectAtIndex: 0] rangeValue]];
            }
            [NS_EXTRA(NSTextView, self)->_textStorage endEditing];

            [self didChangeText];
        } else {
            return;
        }
    }

    NSFont *typingFont = _NSFontUnwrappingUIFont([[self typingAttributes] objectForKey: NSFontAttributeName]) ?: defaultFont;
    if (typingFont) {
        NSFont *font = [sender convertFont: typingFont];
        if (font != nil && ![font isEqual: typingFont]) {
            NSMutableDictionary *attributes =
                    [[[self typingAttributes] mutableCopy] autorelease];
            if (attributes == nil)
                attributes = [NSMutableDictionary dictionary];
            [attributes setObject: font forKey: NSFontAttributeName];
            [self setTypingAttributes: attributes];
        }
    }
}

// Aligns the paragraphs of the selection; plain text has one style for the whole text.
- (void) _alignSelectedParagraphs: (NSTextAlignment) alignment {
    if ([self rangeForUserParagraphAttributeChange].location == NSNotFound) {
        return;
    }
    [self _changeAlignment: alignment range: [self _rangeForSelectedParagraph]];
}

- (void) alignCenter: sender {
    [self _alignSelectedParagraphs: NSCenterTextAlignment];
}

- (void) alignLeft: sender {
    [self _alignSelectedParagraphs: NSLeftTextAlignment];
}

- (void) alignRight: sender {
    [self _alignSelectedParagraphs: NSRightTextAlignment];
}

- (void) alignJustified: sender {
    [self _alignSelectedParagraphs: NSJustifiedTextAlignment];
}

// Toggles the underline: the first character of the selection decides, as on macOS 26.7.3 and 10.14.4 (a selection that
// starts underlined loses the underline as a whole, one that starts plain is underlined as a whole, mixed ones included).
// A caret has no characters, so it toggles the typing attributes only, from their current underline.
- (void) underline: sender {
    NSRange range = [self rangeForUserCharacterAttributeChange];

    if (range.location == NSNotFound) {
        return;
    }

    BOOL startsUnderlined;
    if (range.length == 0) {
        startsUnderlined = [[[self typingAttributes] objectForKey: NSUnderlineStyleAttributeName] integerValue] != 0;
    } else {
        startsUnderlined = [[NS_EXTRA(NSTextView, self)->_textStorage attribute: NSUnderlineStyleAttributeName
                                                                     atIndex: range.location
                                                              effectiveRange: NULL] integerValue] != 0;

        if (![self _commandShouldChangeTextInRange: range replacementString: nil]) {
            return;
        }
        if (startsUnderlined) {
            [self _removeAttribute: NSUnderlineStyleAttributeName range: range];
        } else {
            [self _addAttribute: NSUnderlineStyleAttributeName
                          value: [NSNumber numberWithInt: NSUnderlineStyleSingle]
                          range: range];
        }
        [self didChangeText];
    }

    NSMutableDictionary *attributes = [[[self typingAttributes] mutableCopy] autorelease];
    if (attributes == nil) {
        attributes = [NSMutableDictionary dictionary];
    }
    if (startsUnderlined) {
        [attributes removeObjectForKey: NSUnderlineStyleAttributeName];
    } else {
        [attributes setObject: [NSNumber numberWithInt: NSUnderlineStyleSingle]
                       forKey: NSUnderlineStyleAttributeName];
    }
    [self setTypingAttributes: attributes];
}

- (BOOL) becomeFirstResponder {
    [self _updateInspectorBar];
    [NS_EXTRA(NSTextView, self)->_inspectorBarView setClient: self];
    [self updateInsertionPointStateAndRestartTimer: YES];
    // not opaque, it only invalidates, which an earlier loss of the focus may have done already
    if ((![self needsDisplay] || ![self isOpaque]) && [self shouldDrawInsertionPoint])
        [self _displayInsertionPointWithState: YES];
    else
        NS_EXTRA(NSTextView, self)->_insertionPointOn = NO;
    NS_EXTRA(NSTextView, self)->_editing = NO;
    NS_EXTRA(NSTextView, self)->_didSendTextDidEndNotification = NO;

    // usesRuler only allows a ruler; it does not make one appear, and becoming
    // first responder does not change the scroll view's rulers (observed on
    // macOS 10.14.4 and 26.7.3). An already visible ruler gets this client.
    // Test: appkit-textview-api-defaults.m (rulers)
    NSScrollView *enclosingScrollView = [self enclosingScrollView];
    if ([self usesRuler]) {
        [[enclosingScrollView horizontalRulerView] setClientView: self];
        [self updateRuler];
    }

    return YES;
}

- (BOOL) resignFirstResponder {
    if ([super resignFirstResponder] == NO) {
        return NO;
    }
    if (NS_EXTRA(NSTextView, self)->_isEditable && ![self _delegateAllowsEndEditing])
        return NO;
    [self endUserCompletion];

    if ([self usesRuler]) {
        [[[self enclosingScrollView] horizontalRulerView] setClientView: nil];
    }

    if (NS_EXTRA(NSTextView, self)->_insertionPointTimer) {
        [self _displayInsertionPointWithState: NO];
        [NS_EXTRA(NSTextView, self)->_insertionPointTimer invalidate];
        [NS_EXTRA(NSTextView, self)->_insertionPointTimer release];
        NS_EXTRA(NSTextView, self)->_insertionPointTimer = nil;
    }

    if (!NS_EXTRA(NSTextView, self)->_didSendTextDidEndNotification) {
        // Let's remember that we've notified before it goes out - otherwise we
        // could come back here again as a result of the notification and end up
        // in a death spiral.
        NS_EXTRA(NSTextView, self)->_didSendTextDidEndNotification = YES;
        NS_EXTRA(NSTextView, self)->_editing = NO;
        // GUESS: a text view that is not a field editor reports no movement (0); not measured on macOS
        NSNotification *note = [NSNotification
                notificationWithName: NSTextDidEndEditingNotification
                              object: self
                            userInfo: [NSDictionary
                                              dictionaryWithObject: [NSNumber numberWithInt: 0]
                                                            forKey: @"NSTextMovement"]];

        [[NSNotificationCenter defaultCenter] postNotification: note];
        NS_EXTRA(NSTextView, self)->_didSendTextDidEndNotification = NO;
    }

    return YES;
}

- (void) becomeKeyWindow {
    if ([self shouldDrawInsertionPoint]) {
        [self updateInsertionPointStateAndRestartTimer: YES];
        [self _displayInsertionPointWithState: YES];
    }
}

- (void) resignKeyWindow {
    if (NS_EXTRA(NSTextView, self)->_insertionPointTimer) {
        [self _displayInsertionPointWithState: NO];
        [NS_EXTRA(NSTextView, self)->_insertionPointTimer invalidate];
        [NS_EXTRA(NSTextView, self)->_insertionPointTimer release];
        NS_EXTRA(NSTextView, self)->_insertionPointTimer = nil;
    }
}

- (void) resizeWithOldSuperviewSize: (NSSize) oldSize {
    [super resizeWithOldSuperviewSize: oldSize];
    [self sizeToFit];
}

- (void) setFrame: (NSRect) frame {
    [super setFrame: frame];
    [self _configureTextContainerSize];
}

- (void) setFrameSize: (NSSize) size {
    [super setFrameSize: size];
    [self _configureTextContainerSize];
}

- (void) insertText: (id) object {
#if 0
    // nb I don't think I like this behavior. If this is un-ifdef'ed, any key will accept the current user
    // completion string and move the insertion point beyond the chosen completion. it looked OK in a regular
    // NSTextView, in a field editor it looks awful. see also the doCommandBySelector stuff for performClick:
    // (currently bound to space), somehow I think a space makes sense as "accept completion", but some
    // alphanumeric doesn't.
    if (_rangeForUserCompletion.location != NSNotFound) {
        [self insertCompletion:[_userCompletions objectAtIndex:_userCompletionSelectedItem]
           forPartialWordRange:_rangeForUserCompletion
                      movement:NSOtherTextMovement
                       isFinal:YES];
    }
#endif
    if (NS_EXTRA(NSTextView, self)->_rangeForUserCompletion.location != NSNotFound) {
        [self endUserCompletion];
    }
    if (NS_EXTRA(NSTextView, self)->_textStorage == nil) {
        [self _clearMarkedText];
        [self breakUndoCoalescing];
        return;
    }
    // object can be either a string or an attributed string
    // Both will be inserted using the current typing attributes
    NSString *replacementString = object;
    if ([object isKindOfClass: [NSAttributedString class]]) {
        replacementString = [object string];
    }

    // Inserted text replaces marked text, which the input method is committing.
    NSRange range = NS_EXTRA(NSTextView, self)->_hasMarkedText
            ? NS_EXTRA(NSTextView, self)->_markedRange
            : [self selectedRange];
    if (range.location == NSNotFound || range.location > [NS_EXTRA(NSTextView, self)->_textStorage length])
        range = NSMakeRange([NS_EXTRA(NSTextView, self)->_textStorage length], 0);

    if ([self _commandShouldChangeTextInRange: range
                            replacementString: replacementString] == NO) {
        return;
    }
    [self _replaceCharactersInRange: range
                         withString: object
             allowsTypingCoalescing: YES];
    [self didChangeText];
    if (NS_EXTRA(NSTextView, self)->_processingKeyEvent)
        [self _applyTypedTextSubstitutionsForRange: NSMakeRange(range.location, [replacementString length])];
    [self scrollRangeToVisible: [self selectedRange]];
}

- (void) insertText: (id) object replacementRange: (NSRange) replacementRange {
    if (![self isEditable])
        return;
    if (NS_EXTRA(NSTextView, self)->_textStorage == nil) {
        [self _clearMarkedText];
        [self breakUndoCoalescing];
        return;
    }
    if (replacementRange.location == NSNotFound) {
        [self insertText: object];
        return;
    }

    NSUInteger length = [NS_EXTRA(NSTextView, self)->_textStorage length];
    // QUIRK: an out-of-range replacement range does not raise; the text replaces
    // the current selection as for NSNotFound. Not documented. Evidence:
    // black-box observation on macOS 26.7.3 (tier 2), MAC-EVIDENCE MC26.10.
    // Test: appkit-textview-selection-anchor.m (out-of-range replacement range).
    if (replacementRange.location > length ||
        replacementRange.length > length - replacementRange.location) {
        [self insertText: object];
        return;
    }

    NSString *replacementString = [object isKindOfClass: [NSAttributedString class]]
            ? [object string] : object;
    if (![self _commandShouldChangeTextInRange: replacementRange
                    replacementString: replacementString])
        return;

    if (NS_EXTRA(NSTextView, self)->_rangeForUserCompletion.location != NSNotFound)
        [self endUserCompletion];
    // Do not set the selection to the replacement range: selection delegates
    // may rewrite it. The existing replacement helper updates the caret later.
    [self _replaceCharactersInRange: replacementRange
                         withString: object
             allowsTypingCoalescing: YES];
    [self didChangeText];
    [self scrollRangeToVisible: [self selectedRange]];
}

- (BOOL) hasMarkedText {
    return NS_EXTRA(NSTextView, self)->_hasMarkedText;
}

// QUIRK: without marked text the marked range is {length of the text, 0}, not
// {NSNotFound, 0} as the NSTextInputClient documentation says. Observed on
// macOS 10.14.4 and 26.7.3 (tier 2, MAC-EVIDENCE V613).
// Test: appkit-textview-editing-api.m (marked range without marked text)
- (NSRange) markedRange {
    NSUInteger length = [NS_EXTRA(NSTextView, self)->_textStorage length];
    if (NS_EXTRA(NSTextView, self)->_hasMarkedText) {
        // text changed behind our back (straight in the text storage) may have
        // cut the marked text off
        if (NSMaxRange(NS_EXTRA(NSTextView, self)->_markedRange) <= length)
            return NS_EXTRA(NSTextView, self)->_markedRange;
        [self _clearMarkedText];
    }
    return NSMakeRange(length, 0);
}

// Forgets the marked state and takes the marked text attributes off; the text
// stays.
- (void) _clearMarkedText {
    if (!NS_EXTRA(NSTextView, self)->_hasMarkedText)
        return;

    NSRange range = NSIntersectionRange(NS_EXTRA(NSTextView, self)->_markedRange,
                                        NSMakeRange(0, [NS_EXTRA(NSTextView, self)->_textStorage length]));
    NS_EXTRA(NSTextView, self)->_hasMarkedText = NO;
    NS_EXTRA(NSTextView, self)->_markedRange = NSMakeRange(NSNotFound, 0);
    if (range.length > 0) {
        for (NSString *key in [NS_EXTRA(NSTextView, self)->_markedTextAttributes allKeys])
            [[self _backingLayoutManager] removeTemporaryAttribute: key forCharacterRange: range];
    }
}

// Replaces the marked range (else the replacement range, else the selection)
// with the string, marks it, and selects selectedRange inside it, counted from
// the start of the marked text. The text takes the typing attributes; the
// attributes of an attributed string are not kept (observed on macOS 10.14.4
// and 26.7.3). The delegate is asked about the change but is not told the text
// changed until the text is committed. Marking does nothing in a view that is
// not editable.
// Test: appkit-textview-editing-api.m (marked text)
- (void) setMarkedText: (id) string
         selectedRange: (NSRange) selRange
      replacementRange: (NSRange) replRange
{
    if (![self isEditable])
        return;

    NSTextStorage *storage = NS_EXTRA(NSTextView, self)->_textStorage;
    if (storage == nil) {
        [self _clearMarkedText];
        return;
    }
    NSString *plain = [string isKindOfClass: [NSAttributedString class]]
            ? [string string] : (NSString *) string;
    NSUInteger length = [storage length];
    BOOL hadMarked = NS_EXTRA(NSTextView, self)->_hasMarkedText;
    NSRange target;

    if (hadMarked)
        target = NS_EXTRA(NSTextView, self)->_markedRange;
    else if (replRange.location != NSNotFound && NSMaxRange(replRange) <= length)
        target = replRange;
    else
        target = [self selectedRange];
    if (target.location > length)
        target = NSMakeRange(length, 0);
    if (NSMaxRange(target) > length)
        target.length = length - target.location;

    if ([plain length] == 0 && !hadMarked)
        return;
    if (![self _commandShouldChangeTextInRange: target replacementString: plain])
        return;
    // Whoever was asked or told that editing begins can have changed the text.
    target.location = MIN(target.location, [storage length]);
    target.length = MIN(target.length, [storage length] - target.location);

    [self _registerUndoForRange: target newLength: [plain length] typing: YES marked: hadMarked];

    NS_EXTRA(NSTextView, self)->_updatingMarkedText = YES;
    [self _clearMarkedText];

    NSAttributedString *marked = [[[NSAttributedString alloc]
            initWithString: plain
                attributes: [self typingAttributes]] autorelease];
    [storage replaceCharactersInRange: target withAttributedString: marked];

    NSRange markedRange = NSMakeRange(target.location, [plain length]);
    if ([plain length] > 0) {
        NS_EXTRA(NSTextView, self)->_hasMarkedText = YES;
        NS_EXTRA(NSTextView, self)->_markedRange = markedRange;
        NSDictionary *attributes = NS_EXTRA(NSTextView, self)->_markedTextAttributes;
        if (attributes != nil)
            [[self _backingLayoutManager] addTemporaryAttributes: attributes
                                       forCharacterRange: markedRange];
    }

    if (selRange.location > markedRange.length)
        selRange.location = markedRange.length;
    if (NSMaxRange(selRange) > markedRange.length)
        selRange.length = markedRange.length - selRange.location;
    [self setSelectedRange: NSMakeRange(markedRange.location + selRange.location,
                                        selRange.length)];
    NS_EXTRA(NSTextView, self)->_updatingMarkedText = NO;

    [self setNeedsDisplay: YES];
    id delegate = [self delegate];
    if ([self isFieldEditor] && [delegate isKindOfClass: [NSControl class]] &&
            [[(NSControl *)delegate cell] wantsNotificationForMarkedText])
        [[NSNotificationCenter defaultCenter] postNotificationName: NSTextDidChangeNotification object: self];
}

// Commits the marked text: it stays and stops being marked, and the delegate
// is told the text changed.
- (void) unmarkText {
    if (!NS_EXTRA(NSTextView, self)->_hasMarkedText)
        return;
    [self _clearMarkedText];
    [self didChangeText];
}

// The attributes an input method may put in marked text (names as seen in the
// list macOS returns, 10.14.4 and 26.7.3).
- (NSArray *) validAttributesForMarkedText {
    return [NSArray arrayWithObjects: NSAttachmentAttributeName, NSBackgroundColorAttributeName,
                                      NSForegroundColorAttributeName,
                                      NSFontAttributeName, NSGlyphInfoAttributeName,
                                      @"NSLanguage", NSMarkedClauseSegmentAttributeName,
                                      NSTextAlternativesAttributeName,
                                      @"NSTextInputReplacementRangeAttributeName",
                                      @"NSTextInsertionUndoable",
                                      NSUnderlineStyleAttributeName,
                                      NSUnderlineColorAttributeName, nil];
}

- (NSAttributedString *) attributedSubstringForProposedRange: (NSRange) range actualRange: (NSRangePointer) actualRange {
    NSRange textRange = NSMakeRange(0, [NS_EXTRA(NSTextView, self)->_textStorage length]);
    NSRange intersection = NSIntersectionRange(range, textRange);
    if (actualRange != NULL)
        *actualRange = intersection;
    if (intersection.length > 0)
        return [NS_EXTRA(NSTextView, self)->_textStorage attributedSubstringFromRange: intersection];
    return nil;
}

// Optional NSTextInputClient methods (attributedString is below).
- (CGFloat) fractionOfDistanceThroughGlyphForPoint: (NSPoint) point {
    CGFloat fraction = 0;
    [self glyphIndexForPoint: point fractionOfDistanceThroughGlyph: &fraction];
    return fraction;
}

- (BOOL) drawsVerticallyForCharacterAtIndex: (NSUInteger) charIndex {
    return NS_EXTRA(NSTextView, self)->_layoutOrientation == NSTextLayoutOrientationVertical;
}

- (NSInteger) windowLevel {
    return [[self window] level];
}

- (NSRect) firstRectForCharacterRange: (NSRange) range actualRange: (NSRangePointer) actualRange {
    if (actualRange != NULL)
        *actualRange = range;
    NSLayoutManager *layoutManager = [self _backingLayoutManager];
    if (layoutManager && [NS_EXTRA(NSTextView, self)->_textStorage length] > 0) {
        NSRange glyphRange = [layoutManager glyphRangeForCharacterRange: range actualCharacterRange: actualRange];
        if (glyphRange.location != NSNotFound) {
            NSRect glyphRect = [layoutManager boundingRectForGlyphRange: glyphRange inTextContainer: NS_EXTRA(NSTextView, self)->_textContainer];
            NSPoint origin = [self textContainerOrigin];
            glyphRect.origin.x += origin.x;
            glyphRect.origin.y += origin.y;
            NSRect viewRect = [self convertRect: glyphRect toView: nil];
            if ([self window])
                return [[self window] convertRectToScreen: viewRect];
            return viewRect;
        }
    }
    NSRect r = [self convertRect: [self bounds] toView: nil];
    if ([self window])
        return [[self window] convertRectToScreen: r];
    return r;
}

- (void) keyDown: (NSEvent *) event {
    if ([event type] == NSKeyDown && [self isEditable]) {
        NS_EXTRA(NSTextView, self)->_processingKeyEvent = YES;
        [self interpretKeyEvents: [NSArray arrayWithObject: event]];
        NS_EXTRA(NSTextView, self)->_processingKeyEvent = NO;
    }
}

- (void) keyUp: (NSEvent *) event {
    // Just to eat the event - else it is passed to the nextResponder, and we
    // don't want that
}

- (void) doCommandBySelector: (SEL) selector {
    if ([NS_EXTRA(NSTextView, self)->_delegate respondsToSelector: @selector(textView:
                                               doCommandBySelector:)])
        if ([NS_EXTRA(NSTextView, self)->_delegate textView: self doCommandBySelector: selector] == YES)
            return;

    if (NS_EXTRA(NSTextView, self)->_rangeForUserCompletion.location != NSNotFound) {
        if (selector != @selector(moveDown:) &&
            selector != @selector(moveUp:) &&
            selector != @selector(insertTab:) &&
            selector != @selector(insertNewline:) &&
            selector != @selector(cancel:) &&
            selector != @selector(cancelOperation:) &&
            // A key that types nothing must not accept the completion.
            selector != @selector(noop:))
            [self insertCompletion:
                            [NS_EXTRA(NSTextView, self)->_userCompletions
                                    objectAtIndex: NS_EXTRA(NSTextView, self)->_userCompletionSelectedItem]
                    forPartialWordRange: NS_EXTRA(NSTextView, self)->_rangeForUserCompletion
                               movement: NSOtherTextMovement
                                isFinal: YES];
    }

    [super doCommandBySelector: selector];
}

- (NSAttributedString *) _placeholderForEmptyText {
    return NS_EXTRA(NSTextView, self)->_placeholderForEmptyText;
}

- (void) _setPlaceholderForEmptyText: (NSAttributedString *) placeholder {
    if (placeholder == NS_EXTRA(NSTextView, self)->_placeholderForEmptyText)
        return;
    [NS_EXTRA(NSTextView, self)->_placeholderForEmptyText release];
    NS_EXTRA(NSTextView, self)->_placeholderForEmptyText = [placeholder copy];
    if ([[self textStorage] length] == 0)
        [self setNeedsDisplay: YES];
}

// Draws the placeholder where the first line of text starts, while there is no text.
- (void) _drawPlaceholderForEmptyText {
    NSAttributedString *placeholder = NS_EXTRA(NSTextView, self)->_placeholderForEmptyText;
    if ([placeholder length] == 0 || [[self textStorage] length] > 0)
        return;
    NSPoint origin = [self textContainerOrigin];
    CGFloat padding = [[self textContainer] lineFragmentPadding];
    NSRect bounds = [self bounds];
    NSRect textRect = NSMakeRect(origin.x + padding, origin.y,
                                 MAX(0, NSMaxX(bounds) - origin.x - 2 * padding),
                                 MAX(0, NSMaxY(bounds) - origin.y));
    [placeholder drawWithRect: textRect options: NSStringDrawingUsesLineFragmentOrigin];
}

- (void) drawRect: (NSRect) rect {
    [self drawViewBackgroundInRect: rect];
    [self _drawPlaceholderForEmptyText];
    if (![self _drawTextWithTextLayoutManagerInRect: rect usingViewport: YES]) {
        NSLayoutManager *layoutManager = [self _backingLayoutManager];
        NSPoint origin = [self textContainerOrigin];
        NSRect glyphRect = rect;
        glyphRect.origin.x -= NS_EXTRA(NSTextView, self)->_textContainerInset.width;
        glyphRect.origin.y -= NS_EXTRA(NSTextView, self)->_textContainerInset.height;
        NSRange gRange = [layoutManager glyphRangeForBoundingRect: glyphRect
                                         inTextContainer: [self textContainer]];
        if (gRange.location == NSNotFound)
            gRange = [layoutManager glyphRangeForTextContainer: [self textContainer]];
        [layoutManager drawBackgroundForGlyphRange: gRange atPoint: origin];
        [layoutManager drawGlyphsForGlyphRange: gRange atPoint: origin];
    }
    if ([self shouldDrawInsertionPoint]) {
        [self updateInsertionPointStateAndRestartTimer: NO];
        [self drawInsertionPointInRect: NS_EXTRA(NSTextView, self)->_insertionPointRect
                                 color: NS_EXTRA(NSTextView, self)->_insertionPointColor
                              turnedOn: NS_EXTRA(NSTextView, self)->_insertionPointOn];
    }
}

// A page does not end inside a line of text. Without a TextKit 1 layout manager the lines are not looked at.
- (void) adjustPageHeightNew: (CGFloat *) adjust
                         top: (CGFloat) top
                      bottom: (CGFloat) bottom
                       limit: (CGFloat) limit
{
    NSLayoutManager *layoutManager = [self _backingLayoutManager];

    const CGFloat tolerance = 0.01;

    // the end of the view is not a page break: a line it cuts gets no page of its own
    if (layoutManager != nil && [[self textStorage] length] > 0 && *adjust < NSMaxY([self bounds]) - tolerance) {
        CGFloat origin = [self textContainerOrigin].y;
        CGFloat y = *adjust - origin;
        CGFloat start = y;
        // lays the text out as far as the edge
        NSRange glyphs = [layoutManager
                glyphRangeForBoundingRect: NSMakeRect(0, y, NSWidth([self bounds]), tolerance)
                          inTextContainer: [self textContainer]];

        if (glyphs.location != NSNotFound) {
            for (NSUInteger glyph = glyphs.location; glyph < NSMaxRange(glyphs);) {
                NSRange line = NSMakeRange(glyph, 1);
                NSRect rect = [layoutManager lineFragmentRectForGlyphAtIndex: glyph effectiveRange: &line];

                if (NSMinY(rect) < y - tolerance && NSMaxY(rect) > y + tolerance)
                    start = MIN(start, NSMinY(rect));
                glyph = MAX(NSMaxRange(line), glyph + 1);
            }
        }

        CGFloat edge = start + origin;
        if (start < y - tolerance && edge >= limit - tolerance && edge > top + tolerance)
            *adjust = MAX(edge, limit);
    }

    [super adjustPageHeightNew: adjust top: top bottom: bottom limit: limit];
}

- (void) mouseDown: (NSEvent *) event {
    NSEvent *lastDrag = event;
    NSPoint point = [self convertPoint: [event locationInWindow] fromView: nil];
    CGFloat fraction = 0;
    NSRange firstRange, lastRange, selection;
    NSSelectionAffinity affinity = NSSelectionAffinityUpstream;
    NSSelectionGranularity granularity = [event clickCount] > 0 ? [event clickCount] - 1 : 0;
    if (granularity > NSSelectByParagraph)
        granularity = NSSelectByParagraph;
    // Set when the press carries Shift, so the tracking loop keeps extending from the existing
    // selection's anchor instead of unioning with the press point.
    BOOL shiftExtend = NO;
    NSUInteger anchor = 0;

    if (![self isSelectable])
        return;

    // A plain click on a link follows it on release and leaves the selection
    // alone (observed on macOS 10.14.4 and 26.7.3, in editable and read-only
    // text alike); a drag that starts on a link selects text as usual.
    // Test: appkit-textview-editing-api.m (clicking a link)
    if ([event clickCount] == 1 && !([event modifierFlags] & NSShiftKeyMask)) {
        NSUInteger linkIndex = [self _linkedCharacterIndexAtPoint: point];
        if (linkIndex != NSNotFound) {
            NSEvent *tracked;
            BOOL dragged = NO;
            do {
                tracked = [[self window] nextEventMatchingMask: NSLeftMouseUpMask |
                                                                NSLeftMouseDraggedMask];
                if ([tracked type] == NSLeftMouseDragged) {
                    NSPoint now = [self convertPoint: [tracked locationInWindow]
                                            fromView: nil];
                    if (fabs(now.x - point.x) > 3 || fabs(now.y - point.y) > 3) {
                        dragged = YES;
                        break;
                    }
                }
            } while ([tracked type] != NSLeftMouseUp);

            if (!dragged) {
                NSPoint up = [self convertPoint: [tracked locationInWindow] fromView: nil];
                if ([self _linkedCharacterIndexAtPoint: up] == linkIndex)
                    [self clickedOnLink: [NS_EXTRA(NSTextView, self)->_textStorage
                                                 attribute: NSLinkAttributeName
                                                   atIndex: linkIndex
                                            effectiveRange: NULL]
                                atIndex: linkIndex];
                return;
            }
        }
    }

    firstRange.location = [self _insertionIndexForPoint: point];
    firstRange.length = 0;
    if (firstRange.location == NSNotFound)
        return;

    if (firstRange.location < [NS_EXTRA(NSTextView, self)->_textStorage length])
        firstRange = NSTextViewKeepProposedIfNotFound(
                [self selectionRangeForProposedRange: firstRange granularity: granularity], firstRange);

    // Shift-click extends the existing selection instead of collapsing it to a caret under
    // the pointer. The anchor is the far edge of the current selection, so growing it past
    // either end keeps the whole selection (select 2..6, shift-click 9 -> 2..9; select 4..8,
    // shift-click 1 -> 1..8); with an empty selection the anchor is the caret, so it extends
    // from where it already is.
    //
    // The same arithmetic serves shift-drag, so this does not return: it records the anchor and
    // falls into the tracking loop below, which keeps extending from that anchor while the
    // button is held. Returning here made a shift-drag select only up to the press point.
    if ([event modifierFlags] & NSShiftKeyMask) {
        NSRange existing = [self selectedRange];
        NSUInteger click = firstRange.location;
        NSUInteger shiftAnchor;

        if (existing.length == 0) {
            shiftAnchor = existing.location;
        } else {
            NSUInteger start = existing.location;
            NSUInteger end = NSMaxRange(existing);
            if (click > end)
                shiftAnchor = start;   // growing right: keep the left edge
            else if (click < start)
                shiftAnchor = end;     // growing left: keep the right edge
            else
                shiftAnchor = start;   // inside the selection: anchor at the left edge
        }

        selection = NSUnionRange(NSMakeRange(shiftAnchor, 0), firstRange);
        affinity = click >= shiftAnchor ? NSSelectionAffinityUpstream
                                        : NSSelectionAffinityDownstream;
        [self setSelectedRange: selection affinity: affinity stillSelecting: YES];
        [self updateInsertionPointStateAndRestartTimer: YES];
        [self setNeedsDisplay: YES];

        // Fall through into the tracking loop so a shift-drag keeps extending from this anchor
        // while the button is held. Returning here made a shift-drag stop at the press point.
        shiftExtend = YES;
        anchor = shiftAnchor;
    } else {
        // Plain drag: the press point is the anchor, same as before.
        anchor = firstRange.location;
        // lastRange is not set yet: the press alone is the selection.
        selection = firstRange;
        [self setSelectedRange: selection affinity: affinity stillSelecting: YES];
    }

    NS_EXTRA(NSTextView, self)->_selectionOrigin = anchor;
    lastRange = firstRange;

    [NSEvent startPeriodicEventsAfterDelay: 0.1 withPeriod: 0.2];
    do {
        event = [[self window] nextEventMatchingMask: NSLeftMouseUpMask |
                                                      NSLeftMouseDraggedMask |
                                                      NSPeriodicMask];

        if ([event type] == NSLeftMouseDragged)
            lastDrag = event;

        point = [self convertPoint: [lastDrag locationInWindow] fromView: nil];
        //  if(!NSMouseInRect(point,[self visibleRect],[self isFlipped]))
        [[self superview] autoscroll: lastDrag];

        lastRange.location = [self _insertionIndexForPoint: point];
        lastRange.length = 0;

        if (lastRange.location == NSNotFound)
            continue;

        if (lastRange.location < [NS_EXTRA(NSTextView, self)->_textStorage length])
            lastRange = NSTextViewKeepProposedIfNotFound(
                    [self selectionRangeForProposedRange: lastRange granularity: granularity], lastRange);

        if (shiftExtend) {
            // Keep growing the range between the anchor and the current pointer position, so a
            // shift-drag behaves like a drag that never loses what was already selected.
            selection = NSUnionRange(NSMakeRange(anchor, 0), lastRange);
            affinity = lastRange.location >= anchor ? NSSelectionAffinityUpstream
                                                    : NSSelectionAffinityDownstream;
        } else {
            selection = NSUnionRange(firstRange, lastRange);
            if (firstRange.location <= lastRange.location)
                affinity = NSSelectionAffinityUpstream;
            else
                affinity = NSSelectionAffinityDownstream;
        }

        [self setSelectedRange: selection
                      affinity: affinity
                stillSelecting: YES];

    } while ([event type] != NSLeftMouseUp);

    [NSEvent stopPeriodicEvents];

    [self setSelectedRange: selection affinity: affinity stillSelecting: NO];
    // The selection command that extended by words or paragraphs is kept until
    // the selection changes again.
    NS_EXTRA(NSTextView, self)->_selectionGranularity = granularity;
}

// The index of the character at the point (in view coordinates) when it has a
// link attribute, else NSNotFound.
- (NSUInteger) _linkedCharacterIndexAtPoint: (NSPoint) point {
    NSTextStorage *storage = NS_EXTRA(NSTextView, self)->_textStorage;
    NSLayoutManager *layoutManager = [self _backingLayoutManager];
    if ([storage length] == 0 || layoutManager == nil)
        return NSNotFound;

    CGFloat fraction = 0;
    NSUInteger glyph = [self glyphIndexForPoint: point fractionOfDistanceThroughGlyph: &fraction];
    if (glyph == NSNotFound || glyph >= [layoutManager numberOfGlyphs])
        return NSNotFound;

    NSRect rect = [layoutManager boundingRectForGlyphRange: NSMakeRange(glyph, 1)
                                           inTextContainer: NS_EXTRA(NSTextView, self)->_textContainer];
    NSPoint origin = [self textContainerOrigin];
    rect.origin.x += origin.x;
    rect.origin.y += origin.y;
    if (!NSPointInRect(point, rect))
        return NSNotFound;

    NSUInteger index = [layoutManager characterIndexForGlyphAtIndex: glyph];
    if (index >= [storage length])
        return NSNotFound;
    return [storage attribute: NSLinkAttributeName atIndex: index effectiveRange: NULL] != nil
            ? index : NSNotFound;
}

// Gives the delegate the chance to handle the link; otherwise opens it.
- (void) clickedOnLink: (id) link atIndex: (NSUInteger) charIndex {
    id delegate = NS_EXTRA(NSTextView, self)->_delegate;

    if ([delegate respondsToSelector: @selector(textView:clickedOnLink:atIndex:)]) {
        if ([delegate textView: self clickedOnLink: link atIndex: charIndex])
            return;
    } else if ([delegate respondsToSelector: @selector(textView:clickedOnLink:)]) {
        // the form that predates the index
        if ([delegate textView: self clickedOnLink: link])
            return;
    }

    NSURL *url = nil;
    if ([link isKindOfClass: [NSURL class]])
        url = link;
    else if ([link isKindOfClass: [NSString class]])
        url = [NSURL URLWithString: link];
    if (url != nil)
        [[NSWorkspace sharedWorkspace] openURL: url];
}

- (NSUndoManager *) undoManager {
    if ([NS_EXTRA(NSTextView, self)->_delegate respondsToSelector: @selector(undoManagerForTextView:)])
        return [NS_EXTRA(NSTextView, self)->_delegate undoManagerForTextView: self];

    if (NS_EXTRA(NSTextView, self)->_fieldEditorUndoManager)
        return NS_EXTRA(NSTextView, self)->_fieldEditorUndoManager;

    return [super undoManager];
}

- (BOOL) validateUserInterfaceItem: (id<NSValidatedUserInterfaceItem>) item {
    // A nil item or one without an action is valid, as on macOS 10.14.4 and
    // 26.7.3 (it falls through to the default answer, YES).
    // Test: tests/appkit-textview-validate-ui-item.m
    SEL action = [item action];
    if (action == @selector(cut:))
        return NS_EXTRA(NSTextView, self)->_isEditable && [self selectedRange].length > 0;
    else if (action == @selector(copy:))
        return NS_EXTRA(NSTextView, self)->_isSelectable && [self selectedRange].length > 0;
    else if (action == @selector(paste:))
        return NS_EXTRA(NSTextView, self)->_isEditable;
    else if (action == @selector(selectAll:))
        // Enabled in a selectable view whether or not it holds text; disabled in one that is not selectable (observed on
        // macOS 26.1, mac probe p32-selectall-validation.m, run output sections 1, 3, 5 and 6: an empty plain view and an
        // empty field editor answer YES, a view that is neither editable nor selectable answers NO).
        // Test: appkit-textview-selection-commands, appkit-field-editor-select-all (empty_field)
        return NS_EXTRA(NSTextView, self)->_isSelectable;
    else if (action == @selector(undo:))
        return NS_EXTRA(NSTextView, self)->_allowsUndo ? [[self undoManager] canUndo] : NO;
    else if (action == @selector(redo:))
        return NS_EXTRA(NSTextView, self)->_allowsUndo ? [[self undoManager] canRedo] : NO;
    else if (action == @selector(orderFrontFindPanel:))
        return YES;
    else if ((action == @selector(performTextFinderAction:) || action == @selector(performFindPanelAction:)) &&
             NS_EXTRA(NSTextView, self)->_usesFindBar)
        return [[self _textFinderForAction] validateAction: [item tag]];
    else if (action == @selector(performFindPanelAction:)) {
        NSInteger tag = [item tag];
        if (tag == NSFindPanelActionSetFindString)
            return [self selectedRange].length > 0;
        return YES;
    }
    else if (action == @selector(toggleContinuousSpellChecking:)) {
        if ([(id) item respondsToSelector: @selector(setState:)])
            [(NSMenuItem *) item setState: [self isContinuousSpellCheckingEnabled] ? NSOnState : NSOffState];
    }

    // The toggles show their state; they and the commands that change the text
    // or its attributes are only available in an editable view (observed on
    // macOS 10.14.4 and 26.7.3).
    // Test: appkit-textview-editing-api.m (validating menu items)
    if (action == @selector(toggleAutomaticQuoteSubstitution:) ||
        action == @selector(toggleAutomaticDashSubstitution:) ||
        action == @selector(toggleAutomaticLinkDetection:) ||
        action == @selector(toggleAutomaticDataDetection:) ||
        action == @selector(toggleAutomaticTextReplacement:) ||
        action == @selector(toggleAutomaticSpellingCorrection:) ||
        action == @selector(toggleSmartInsertDelete:) ||
        action == @selector(toggleGrammarChecking:)) {
        BOOL on = NO;
        if (action == @selector(toggleAutomaticQuoteSubstitution:))
            on = [self isAutomaticQuoteSubstitutionEnabled];
        else if (action == @selector(toggleAutomaticDashSubstitution:))
            on = [self isAutomaticDashSubstitutionEnabled];
        else if (action == @selector(toggleAutomaticLinkDetection:))
            on = [self isAutomaticLinkDetectionEnabled];
        else if (action == @selector(toggleAutomaticDataDetection:))
            on = [self isAutomaticDataDetectionEnabled];
        else if (action == @selector(toggleAutomaticTextReplacement:))
            on = [self isAutomaticTextReplacementEnabled];
        else if (action == @selector(toggleAutomaticSpellingCorrection:))
            on = [self isAutomaticSpellingCorrectionEnabled];
        else if (action == @selector(toggleSmartInsertDelete:))
            on = [self smartInsertDeleteEnabled];
        else
            on = [self isGrammarCheckingEnabled];
        if ([(id) item respondsToSelector: @selector(setState:)])
            [(NSMenuItem *) item setState: on ? NSOnState : NSOffState];
        return NS_EXTRA(NSTextView, self)->_isEditable;
    }
    if (action == @selector(turnOffKerning:) || action == @selector(tightenKerning:) ||
        action == @selector(loosenKerning:) || action == @selector(useStandardKerning:) ||
        action == @selector(turnOffLigatures:) || action == @selector(useStandardLigatures:) ||
        action == @selector(useAllLigatures:) || action == @selector(raiseBaseline:) ||
        action == @selector(lowerBaseline:) || action == @selector(outline:) ||
        action == @selector(superscript:) || action == @selector(subscript:) ||
        action == @selector(unscript:) || action == @selector(pasteAsPlainText:) ||
        action == @selector(pasteAsRichText:))
        return NS_EXTRA(NSTextView, self)->_isEditable;
    return YES;
}

- (BOOL) validateMenuItem: (NSMenuItem *) item {
    return [self validateUserInterfaceItem: item];
}

- (void) orderFrontFindPanel: (id) sender {
    [self performFindPanelAction: sender];
}

// The text finder, with the scroll view that shows its find bar as it is now.
- (NSTextFinder *) _textFinderForAction {
    NSTextFinder *finder = NS_EXTRA(NSTextView, self)->_textFinder;

    if (finder == nil) {
        finder = NS_EXTRA(NSTextView, self)->_textFinder = [[NSTextFinder alloc] init];
        [finder setClient: (id) self];
    }
    [finder setFindBarContainer: [self enclosingScrollView]];
    [finder setIncrementalSearchingEnabled: NS_EXTRA(NSTextView, self)->_incrementalSearchingEnabled];
    return finder;
}

- (void) performTextFinderAction: (id) sender {
    NSInteger action = [sender respondsToSelector: @selector(tag)] ? [sender tag] : NSTextFinderActionShowFindInterface;

    if (NS_EXTRA(NSTextView, self)->_usesFindBar)
        [[self _textFinderForAction] performAction: action];
    else
        [self performFindPanelAction: sender];
}

- (NSRange) firstSelectedRange {
    return [self selectedRange];
}

- (BOOL) allowsMultipleSelection {
    return YES;
}

- (NSView *) contentViewAtIndex: (NSUInteger) index effectiveCharacterRange: (NSRangePointer) outRange {
    if (outRange != NULL)
        *outRange = NSMakeRange(0, [NS_EXTRA(NSTextView, self)->_textStorage length]);
    return self;
}

- (NSArray *) rectsForCharacterRange: (NSRange) range {
    NSLayoutManager *layoutManager = [self _backingLayoutManager];
    NSTextContainer *container = NS_EXTRA(NSTextView, self)->_textContainer;
    NSPoint origin = [self textContainerOrigin];
    NSMutableArray *rects = [NSMutableArray array];
    NSUInteger count = 0;
    NSRect *rectArray = [layoutManager rectArrayForCharacterRange: range
                                     withinSelectedCharacterRange: NSMakeRange(NSNotFound, 0)
                                                  inTextContainer: container
                                                        rectCount: &count];

    for (NSUInteger i = 0; i < count; i++)
        [rects addObject: [NSValue valueWithRect: NSOffsetRect(rectArray[i], origin.x, origin.y)]];
    return rects;
}

- (BOOL) shouldReplaceCharactersInRanges: (NSArray *) ranges withStrings: (NSArray *) strings {
    return [self shouldChangeTextInRanges: ranges replacementStrings: strings];
}

- (void) didReplaceCharacters {
    [self didChangeText];
}

- (void) performFindPanelAction: (id) sender {
    NSInteger action = [sender respondsToSelector: @selector(tag)] ? [sender tag] : NSFindPanelActionShowFindPanel;

    // The find panel's actions have the numbers of the text finder's.
    if (NS_EXTRA(NSTextView, self)->_usesFindBar) {
        [[self _textFinderForAction] performAction: action];
        return;
    }
    // The field editor of the find bar's search field passes the action on to the bar, not to the find panel.
    if (NS_EXTRA(NSTextView, self)->_isFieldEditor && [[self nextResponder] tryToPerform: @selector(performTextFinderAction:) with: sender])
        return;
    NSPasteboard *findPboard = [NSPasteboard pasteboardWithName: NSFindPboard];

    if (action == NSFindPanelActionSetFindString) { // Use Selection for Find
        if ([self selectedRange].length > 0) {
            NSString *str = [[self string] substringWithRange: [self selectedRange]];
            [findPboard declareTypes: [NSArray arrayWithObject: NSStringPboardType] owner: nil];
            [findPboard setString: str forType: NSStringPboardType];
        }
        return;
    }

    if (action == NSFindPanelActionShowFindPanel) {
        [_NSFindPanelController showFindPanelForTarget: self];
        return;
    }

    if (action == NSFindPanelActionNext || action == NSFindPanelActionPrevious) {
        NSRange found;
        if (_NSFindPanelSearch([self string], [self selectedRange], action == NSFindPanelActionPrevious, &found)) {
            [self setSelectedRange: found];
            [self scrollRangeToVisible: found];
        }
    }
}

- (NSImage *) dragImageForSelectionWithEvent: (NSEvent *) event origin: (NSPoint *) origin {
    NSRange selection = [self selectedRange];
    if (selection.length == 0)
        return nil;

    NSLayoutManager *layout = [self _backingLayoutManager];
    NSRange glyphs = [layout glyphRangeForCharacterRange: selection actualCharacterRange: NULL];
    NSRect rect = [layout boundingRectForGlyphRange: glyphs inTextContainer: [self textContainer]];
    if (NSIsEmptyRect(rect))
        return nil;

    NSImage *image = [[[NSImage alloc] initWithSize: rect.size] autorelease];
    [image lockFocusFlipped: [self isFlipped]];
    @try {
        [layout drawGlyphsForGlyphRange: glyphs atPoint: NSMakePoint(-NSMinX(rect), -NSMinY(rect))];
    } @finally {
        [image unlockFocus];
    }
    // The lower left corner of the image, which is where it is dragged from.
    if (origin != NULL) {
        NSPoint containerOrigin = [self textContainerOrigin];
        *origin = NSMakePoint(NSMinX(rect) + containerOrigin.x,
                              ([self isFlipped] ? NSMaxY(rect) : NSMinY(rect)) + containerOrigin.y);
    }
    return image;
}

- (BOOL) dragSelectionWithEvent: (NSEvent *) event offset: (NSSize) offset slideBack: (BOOL) slideBack {
    if (event == nil || [self window] == nil)
        return NO;
    NSPoint origin;
    NSImage *image = [self dragImageForSelectionWithEvent: event origin: &origin];
    if (image == nil)
        return NO;
    NSPasteboard *pasteboard = [NSPasteboard pasteboardWithName: NSPasteboardNameDrag];
    if (![self writeSelectionToPasteboard: pasteboard types: [self writablePasteboardTypes]])
        return NO;
    [self dragImage: image at: origin offset: offset event: event pasteboard: pasteboard
              source: self slideBack: slideBack];
    return YES;
}

- (void) orderFrontSharingServicePicker: (id) sender {
    NSRange range = [self selectedRange];
    NSString *string = [self string];
    if ([self window] == nil || range.length == 0 || range.location > [string length] ||
        range.length > [string length] - range.location)
        return;
    NSArray *items = [NSArray arrayWithObject: [string substringWithRange: range]];
    NSSharingServicePicker *picker = [[[NSSharingServicePicker alloc] initWithItems: items] autorelease];
    id<NSTextViewDelegate> delegate = [self delegate];
    if ([delegate respondsToSelector: @selector(textView:willShowSharingServicePicker:forItems:)])
        picker = [delegate textView: self willShowSharingServicePicker: picker forItems: items];

    NSArray *rects = [self rectsForCharacterRange: range];
    NSRect rect = [rects count] == 0 ? [self bounds] : [[rects objectAtIndex: 0] rectValue];
    [picker showRelativeToRect: rect ofView: self preferredEdge: NSMaxYEdge];
}

- (NSArray *) quickLookPreviewableItemsInRanges: (NSArray *) ranges {
    NSMutableArray *items = [NSMutableArray array];
    NSTextStorage *storage = [self textStorage];
    id<NSTextViewDelegate> delegate = [self delegate];
    if (![delegate respondsToSelector: @selector(textView:URLForContentsOfTextAttachment:atIndex:)])
        return items;
    for (NSValue *value in ranges) {
        NSRange range = [value rangeValue];
        NSUInteger length = [storage length];
        if (range.location > length || range.length > length - range.location)
            continue;
        for (NSUInteger i = range.location; i < NSMaxRange(range);) {
            NSRange run;
            NSTextAttachment *attachment = [storage attribute: NSAttachmentAttributeName atIndex: i
                                         longestEffectiveRange: &run inRange: range];
            if (attachment != nil) {
                NSURL *url = [delegate textView: self URLForContentsOfTextAttachment: attachment atIndex: i];
                if (url != nil && ![items containsObject: url])
                    [items addObject: url];
            }
            i = NSMaxRange(run);
        }
    }
    return items;
}

- (void) toggleQuickLookPreviewPanel: (id) sender {
    // The text view has no Quick Look panel to present.
}

- (void) updateQuickLookPreviewPanel {
    // The text view has no Quick Look panel to reload.
}

- (void) startSpeaking: (id) sender {
    NSString *string = [self string];
    NSRange range = [self selectedRange];
    if (range.length > 0 && range.location <= [string length] && range.length <= [string length] - range.location)
        string = [string substringWithRange: range];
    if ([string length] > 0)
        [NSApp speakString: string];
}

- (void) stopSpeaking: (id) sender {
    [NSApp stopSpeaking: sender];
}

- (NSDragOperation) draggingUpdated: (id<NSDraggingInfo>) sender {
    if (![self isEditable])
        return NSDragOperationNone;

    NSPoint point = [self convertPoint: [sender draggingLocation]
                              fromView: nil];
    NSUInteger location = [self _insertionIndexForPoint: point];

    if (location == NSNotFound)
        return NO;

    [NS_EXTRA(NSTextView, self)->_selectedRanges removeAllObjects];
    [NS_EXTRA(NSTextView, self)->_selectedRanges
            addObject: [NSValue valueWithRange: NSMakeRange(location, 0)]];
    [self setNeedsDisplay: YES];

    if ([sender draggingSourceOperationMask] & NSDragOperationGeneric)
        return NSDragOperationGeneric;

    if ([sender draggingSourceOperationMask] & NSDragOperationCopy)
        return NSDragOperationCopy;

    return NSDragOperationNone;
}

- (NSUInteger) draggingEntered: (id<NSDraggingInfo>) sender {
    return [self draggingUpdated: sender];
}

- (BOOL) prepareForDragOperation: (id<NSDraggingInfo>) sender {
    return [self isEditable];
}

- (BOOL) performDragOperation: (id<NSDraggingInfo>) sender {
    NSPoint point = [self convertPoint: [sender draggingLocation]
                              fromView: nil];
    NSString *string =
            [[sender draggingPasteboard] stringForType: NSStringPboardType];
    NSUInteger location = [self _insertionIndexForPoint: point];

    if (location == NSNotFound || string == nil)
        return NO;

    // As on macOS, a refused drop counts as done, and the dropped text is selected.
    if (![self _commandShouldChangeTextInRange: NSMakeRange(location, 0) replacementString: string])
        return YES;
    [self _replaceCharactersInRange: NSMakeRange(location, 0)
                         withString: string];
    [self setSelectedRange: NSMakeRange(location, [string length])];
    [self didChangeText];

    return YES;
}

- (NSRect) firstRectForCharacterRange: (NSRange) range {
    return [self _viewRectForCharacterRange: range];
}

- (NSDragOperation) dragOperationForDraggingInfo: (id<NSDraggingInfo>) info
                                            type: (NSString *) type
{
    NSUnimplementedMethod();
    return 0;
}

- (void) cleanUpAfterDragOperation {
    NSUnimplementedMethod();
}

- (NSUInteger) characterIndexForPoint: (NSPoint) point {
    NSWindow *window = [self window];
    NSUInteger length = [[self string] length];
    if (window == nil || length == 0)
        return NSNotFound;

    point = [self convertPoint: [window convertScreenToBase: point]
                     fromView: nil];
    NSPoint origin = [self textContainerOrigin];
    point.x -= origin.x;
    point.y -= origin.y;

    NSLayoutManager *manager = [self _backingLayoutManager];
    NSTextContainer *container = [self textContainer];
    CGFloat fraction = 0;
    NSUInteger glyph = [manager glyphIndexForPoint: point
                                  inTextContainer: container
                   fractionOfDistanceThroughGlyph: &fraction];
    if (glyph >= [manager numberOfGlyphs])
        return NSNotFound;

    // Glyph lookup also returns nearby insertion positions for padding. Text
    // input hit testing requires an actual character under the screen point.
    NSRect bounds = [manager boundingRectForGlyphRange: NSMakeRange(glyph, 1)
                                      inTextContainer: container];
    if (!NSPointInRect(point, bounds))
        return NSNotFound;
    NSUInteger character = [manager characterIndexForGlyphAtIndex: glyph];
    return character < length ? character : NSNotFound;
}

- (void) _setFieldEditorUndoManager: (NSUndoManager *) undoManager {
    [NS_EXTRA(NSTextView, self)->_fieldEditorUndoManager autorelease];
    NS_EXTRA(NSTextView, self)->_fieldEditorUndoManager = [undoManager retain];
}

- (void) breakUndoCoalescing {
    [NS_EXTRA(NSTextView, self)->_undoTyping release];
    NS_EXTRA(NSTextView, self)->_undoTyping = nil;
}

// Editing begins with the first change by the user, not when the view becomes the first responder. The delegate can refuse it
// with textShouldBeginEditing: (https://developer.apple.com/documentation/appkit/nstextdelegate/textshouldbeginediting(_:)).
// QUIRK: a delegate that refused is asked again before the next change. This comes before the question whether the text may
// change. Methods with which the program changes the text or its attributes, such as setString:, do not begin editing. Evidence:
// black-box observation on macOS 26.7.3 (tier 2). Test: tests/appkit-text-begin-editing.m
- (BOOL) _beginEditing {
    if (NS_EXTRA(NSTextView, self)->_editing)
        return YES;

    id delegate = NS_EXTRA(NSTextView, self)->_delegate;
    if ([delegate respondsToSelector: @selector(textShouldBeginEditing:)] && ![delegate textShouldBeginEditing: self])
        return NO;

    NS_EXTRA(NSTextView, self)->_editing = YES;
    [[NSNotificationCenter defaultCenter] postNotificationName: NSTextDidBeginEditingNotification object: self];
    return YES;
}

// Asked only after editing began. Evidence and test as above.
- (BOOL) _delegateAllowsEndEditing {
    id delegate = NS_EXTRA(NSTextView, self)->_delegate;

    return !NS_EXTRA(NSTextView, self)->_editing || ![delegate respondsToSelector: @selector(textShouldEndEditing:)] ||
           [delegate textShouldEndEditing: self];
}

// textView:shouldChangeTextInRanges:replacementStrings: supersedes the single
// range method: a delegate that has both is asked only the first (observed on
// macOS 10.14.4 and 26.7.3).
// Test: appkit-textview-editing-api.m (delegate prefers the multiple-range form)
- (BOOL) _delegateChangeTextInRanges: (NSArray *) ranges
                   replacementStrings: (NSArray *) strings
{
    if (![self _beginEditing])
        return NO;

    id delegate = NS_EXTRA(NSTextView, self)->_delegate;
    if ([delegate respondsToSelector: @selector
                  (textView:shouldChangeTextInRanges:replacementStrings:)])
        return [delegate textView: self
                shouldChangeTextInRanges: ranges
                      replacementStrings: strings];

    if ([delegate respondsToSelector: @selector
                  (textView:shouldChangeTextInRange:replacementString:)]) {
        NSRange range = [[ranges objectAtIndex: 0] rangeValue];
        NSString *string = strings != nil ? [strings objectAtIndex: 0] : nil;
        return [delegate textView: self
                shouldChangeTextInRange: range
                      replacementString: string];
    }

    return YES;
}

- (NSArray *) _delegateChangeSelectionFromRanges: (NSArray *) from
                                        toRanges: (NSArray *) to
{
    NSArray *result = to;
    if ([NS_EXTRA(NSTextView, self)->_delegate
                respondsToSelector: @selector
                (textView:
                        willChangeSelectionFromCharacterRanges:toCharacterRanges
                                                              :)])
        result = [NS_EXTRA(NSTextView, self)->_delegate textView: self
                willChangeSelectionFromCharacterRanges: from
                                     toCharacterRanges: to];
    else if ([NS_EXTRA(NSTextView, self)->_delegate respondsToSelector: @selector
                        (textView:
                                willChangeSelectionFromCharacterRange:
                                toCharacterRange:)]) {
        NSRange fromRange = [[from objectAtIndex: 0] rangeValue];
        NSRange toRange = [[to objectAtIndex: 0] rangeValue];
        NSRange resultRange = [NS_EXTRA(NSTextView, self)->_delegate textView: self
                willChangeSelectionFromCharacterRange: fromRange
                                     toCharacterRange: toRange];

        result = [NSArray
                arrayWithObject: [NSValue valueWithRange: resultRange]];
    }

    return result;
}

// The attributedString binding sets the text through this: a nil value (no null placeholder) shows no text, as on
// macOS, and a controller marker shows the empty placeholder.
- (void) setAttributedString: (NSAttributedString *) attrString {
    if (attrString != nil && !NSIsControllerMarker(attrString)) {
        [NS_EXTRA(NSTextView, self)->_textStorage setAttributedString: attrString];
    } else {
        [NS_EXTRA(NSTextView, self)->_textStorage
                setAttributedString:
                        [[[NSAttributedString alloc]
                                initWithString:
                                        NSLocalizedStringFromTableInBundle(
                                                @"", nil,
                                                [NSBundle
                                                        bundleForClass:
                                                                [NSTextView
                                                                        class]],
                                                @"")
                                    attributes: nil] autorelease]];
    }
}

- (NSAttributedString *) attributedString {
    return [[NS_EXTRA(NSTextView, self)->_textStorage copy] autorelease];
}

- (void) changeSpelling: sender {
    NSString *correction = [[sender selectedCell] stringValue];
    NSRange selectedRange = [self selectedRange];

    if (![self _commandShouldChangeTextInRange: selectedRange replacementString: correction])
        return;

    [self _replaceCharactersInRange: selectedRange
                         withString: correction
                useTypingAttributes: NO];
    [self didChangeText];
}

- (void) _changeSpellingFromMenuItem: sender {
    NSString *correction = [sender title];
    NSRange selectedRange = [self selectedRange];

    if (![self _commandShouldChangeTextInRange: selectedRange replacementString: correction])
        return;

    [self _replaceCharactersInRange: selectedRange
                         withString: correction
                useTypingAttributes: NO];
    [self didChangeText];
}

- (void) ignoreSpelling: sender {
    [[NSSpellChecker sharedSpellChecker]
                        ignoreWord: [[sender selectedCell] stringValue]
            inSpellDocumentWithTag: [self spellCheckerDocumentTag]];
}

- (void) showGuessPanel: sender {
    [self moveToBeginningOfDocument: sender];
    [[[NSSpellChecker sharedSpellChecker] spellingPanel]
            makeKeyAndOrderFront: self];
}

- (void) _continuousSpellCheckWithInvalidatedRange: (NSRange) invalidatedRange {
    NSString *string = [self string];
    NSUInteger start, end;
    // TODO, truncate invalidated range to string size if needed
    // round range to nearest paragraphs

    [string getParagraphStart: &start
                          end: &end
                  contentsEnd: NULL
                     forRange: invalidatedRange];
    invalidatedRange = NSMakeRange(start, end - start);
    if (invalidatedRange.length > 0) {
        [[self _backingLayoutManager]
                removeTemporaryAttribute: NSSpellingStateAttributeName
                       forCharacterRange: invalidatedRange];
    }
    if (NS_EXTRA(NSTextView, self)->_isContinuousSpellCheckingEnabled) {
        NSSpellChecker *checker = [NSSpellChecker sharedSpellChecker];

        NSArray *checking = [checker _misspellingsInString: string
                                                     range: invalidatedRange
                                                   options: nil
                                    inSpellDocumentWithTag: [self spellCheckerDocumentTag]
                                                 wordCount: NULL];

        NSUInteger selectionLocation = [self selectedRange].location;

        for (NSTextCheckingResult *result in checking) {
            NSRange range = [result range];

            // inclusive of max range if the selection is sitting at the end of
            // the word
            BOOL doNotMark = (selectionLocation >= range.location &&
                              selectionLocation <= NSMaxRange(range));

            if (!doNotMark)
                [self setSpellingState: NSSpellingStateSpellingFlag
                                 range: range];
        }
    }
}

- (void) _continuousSpellCheck {
    NSRange invalidatedRange = NSMakeRange(0, [[self string] length]);
    [self _continuousSpellCheckWithInvalidatedRange: invalidatedRange];
}

- (void) checkSpelling: sender {
    NSString *string = [self string];
    NSRange selection = [self selectedRange];

    // If we're at the end start over again
    if (NSMaxRange(selection) == [string length]) {
        [self moveToBeginningOfDocument: sender];
        selection = [self selectedRange];
    } else if (selection.length < [string length]) {
        selection.location += selection.length;
        if (NSMaxRange(selection) > [string length]) {
            selection.length = [string length] - selection.location;
        }
    }

    NSRange range = NSMakeRange(selection.location,
                                [string length] - selection.location);

    NSSpellChecker *checker = [NSSpellChecker sharedSpellChecker];
    NSArray *checking = [checker _misspellingsInString: string
                                                 range: range
                                               options: nil
                                inSpellDocumentWithTag: [self spellCheckerDocumentTag]
                                             wordCount: NULL];

    if ([checking count] == 0) {
        [checker updateSpellingPanelWithMisspelledWord: @""];
    } else {
        NSTextCheckingResult *result = [checking objectAtIndex: 0];
        NSRange range = [result range];

        [self setSelectedRange: range]; // this will clear the current spelling
                                        // attributes

        [self setSpellingState: NSSpellingStateSpellingFlag range: range];

        NSString *word = [string substringWithRange: range];

        [checker updateSpellingPanelWithMisspelledWord: word];
    }
}

- (NSMenu *) menuForEvent: (NSEvent *) event {
    NSRange glyphRange;

    NSPoint point = [self convertPoint: [event locationInWindow] fromView: nil];
    CGFloat fraction;

    NSMenu *menu = [[[NSMenu alloc] initWithTitle: @""] autorelease];
    NSUInteger clickedIndex = NSNotFound;

    @try {
        clickedIndex = [self glyphIndexForPoint: point
                    fractionOfDistanceThroughGlyph: &fraction];
        NSRange range = [NS_EXTRA(NSTextView, self)->_textStorage doubleClickAtIndex: clickedIndex];

        // A contextual click inside an existing selection should operate on
        // that selection (as on macOS). Only move the selection to the word
        // under the pointer when the click is outside it or there is no
        // selection yet.
        NSRange selection = [self selectedRange];
        BOOL clickInSelection = selection.length != 0 &&
                clickedIndex >= selection.location &&
                clickedIndex < NSMaxRange(selection);
        if (!clickInSelection) {
            [self setSelectedRange: range];

            NSSpellChecker *checker = [NSSpellChecker sharedSpellChecker];
            NSArray *guesses =
                [checker guessesForWordRange: range
                                      inString: [self string]
                                      language: [[NSLocale currentLocale]
                                                        localeIdentifier]
                        inSpellDocumentWithTag: [self spellCheckerDocumentTag]];

            if ([guesses count] == 0) {
                NSMenuItem *item = [menu
                    addItemWithTitle:
                            NSLocalizedStringFromTableInBundle(
                                    @"No Guesses Found", nil,
                                    [NSBundle
                                            bundleForClass: [NSTextView class]],
                                    @"Spell checker guesses")
                              action: @selector(cut:)
                       keyEquivalent: @""];
                [item setEnabled: NO];
            } else {
                for (NSString *guess in guesses) {
                    [menu addItemWithTitle: guess
                                action: @selector(_changeSpellingFromMenuItem:)
                         keyEquivalent: @""];
                }
            }
        }
        [menu addItem: [NSMenuItem separatorItem]];
    } @catch (NSException *e) {
        // Ignore - doubleClickAtIndex: can throw a range exception - which
        // means there's nothing to spellcheck
    }
    [menu addItemWithTitle: NSLocalizedStringFromTableInBundle(
                                    @"Cut", nil,
                                    [NSBundle
                                            bundleForClass: [NSTextView class]],
                                    @"Cut the selection")
                    action: @selector(cut:)
             keyEquivalent: @""];
    [menu addItemWithTitle: NSLocalizedStringFromTableInBundle(
                                    @"Copy", nil,
                                    [NSBundle
                                            bundleForClass: [NSTextView class]],
                                    @"Copy the selection")
                    action: @selector(copy:)
             keyEquivalent: @""];
    [menu addItemWithTitle: NSLocalizedStringFromTableInBundle(
                                    @"Paste", nil,
                                    [NSBundle
                                            bundleForClass: [NSTextView class]],
                                    @"Paste the selection")
                    action: @selector(paste:)
             keyEquivalent: @""];
    [menu addItem: [NSMenuItem separatorItem]];
    [menu addItemWithTitle: NSLocalizedStringFromTableInBundle(
                                    @"Select All", nil,
                                    [NSBundle
                                            bundleForClass: [NSTextView class]],
                                    @"Select all the content")
                    action: @selector(selectAll:)
             keyEquivalent: @""];

    // The delegate may adjust or replace the menu.
    if ([NS_EXTRA(NSTextView, self)->_delegate respondsToSelector: @selector
                  (textView:menu:forEvent:atIndex:)])
        menu = [NS_EXTRA(NSTextView, self)->_delegate textView: self
                                                          menu: menu
                                                      forEvent: event
                                                       atIndex: clickedIndex];

    return menu;
}

- (NSInteger) spellCheckerDocumentTag {
    /* There is no explicity invalid document tag, this is indirectly documented
     as zero in the full checkSpellingOfString: method. and supported by
     behavior. */
    if (NS_EXTRA(NSTextView, self)->_spellCheckerDocumentTag == 0) {

        /* Check if any other text view in the group has a document tag and use
         * it. */
        /* We could put this in the text storage, but there are no provisions
         * for that. */
        for (NSLayoutManager *checkLayout in
             [[self textStorage] layoutManagers])
            for (NSTextContainer *checkContainer in
                 [checkLayout textContainers])
                // A container need not have a text view.
                if ([checkContainer textView] != nil &&
                    NS_EXTRA(NSTextView, [checkContainer textView])->_spellCheckerDocumentTag != 0) {
                    // Direct access the ivar to avoid the method logic here.
                    NS_EXTRA(NSTextView, self)->_spellCheckerDocumentTag =
                            NS_EXTRA(NSTextView, [checkContainer textView])->_spellCheckerDocumentTag;
                }

        if (NS_EXTRA(NSTextView, self)->_spellCheckerDocumentTag == 0)
            NS_EXTRA(NSTextView, self)->_spellCheckerDocumentTag = [NSSpellChecker uniqueSpellDocumentTag];
    }

    return NS_EXTRA(NSTextView, self)->_spellCheckerDocumentTag;
}

- (BOOL) isContinuousSpellCheckingEnabled {
    return NS_EXTRA(NSTextView, self)->_isContinuousSpellCheckingEnabled;
}

- (void) setContinuousSpellCheckingEnabled: (BOOL) value {
    NS_EXTRA(NSTextView, self)->_isContinuousSpellCheckingEnabled = value;

    [self _continuousSpellCheck];
}

- (void) toggleContinuousSpellChecking: sender {
    NS_EXTRA(NSTextView, self)->_isContinuousSpellCheckingEnabled = !NS_EXTRA(NSTextView, self)->_isContinuousSpellCheckingEnabled;

    [self _continuousSpellCheck];
}

- (BOOL) isAutomaticSpellingCorrectionEnabled {
    return NS_EXTRA(NSTextView, self)->_isAutomaticSpellingCorrectionEnabled;
}

- (void) setAutomaticSpellingCorrectionEnabled: (BOOL) value {
    NS_EXTRA(NSTextView, self)->_isAutomaticSpellingCorrectionEnabled = value;
}

- (void) toggleAutomaticSpellingCorrection: sender {
    NS_EXTRA(NSTextView, self)->_isAutomaticSpellingCorrectionEnabled =
            !NS_EXTRA(NSTextView, self)->_isAutomaticSpellingCorrectionEnabled;
}

// The checking types are the substitution and checking switches plus a few
// bits that no switch covers. _enabledTextCheckingTypes holds only those other
// bits; the switches are folded in when the types are read and split out when
// they are set. Layout read off a text view whose switches and types were set
// one at a time (black-box observation on macOS 10.14.4 and 26.7.3, same on
// both): spelling 0x2 is continuous checking, grammar 0x4 only shows while
// spelling is on, link 0x20, quote 0x40, dash 0x80, replacement 0x100,
// correction 0x200, date/address 0x18 together with 0x1800 mean data
// detection. A fresh text view has 0x2001 as the other bits.
// Test: appkit-textview-api-defaults.m (text checking types)
enum {
    _NSTextViewTypeSpelling = 0x2,
    _NSTextViewTypeGrammar = 0x4,
    _NSTextViewTypeLink = 0x20,
    _NSTextViewTypeQuote = 0x40,
    _NSTextViewTypeDash = 0x80,
    _NSTextViewTypeReplacement = 0x100,
    _NSTextViewTypeCorrection = 0x200,
    _NSTextViewTypeDataDetection = 0x18,
    _NSTextViewTypeDataDetectionExtra = 0x1800,
    _NSTextViewTypesWithSwitch = 0x2 | 0x4 | 0x20 | 0x40 | 0x80 | 0x100 | 0x200,
    _NSTextViewDefaultOtherTypes = 0x2001,
};

- (NSTextCheckingTypes) enabledTextCheckingTypes {
    NSTextCheckingTypes types = NS_EXTRA(NSTextView, self)->_enabledTextCheckingTypes;
    if (NS_EXTRA(NSTextView, self)->_isContinuousSpellCheckingEnabled) {
        types |= _NSTextViewTypeSpelling;
        if (NS_EXTRA(NSTextView, self)->_grammarCheckingEnabled)
            types |= _NSTextViewTypeGrammar;
    }
    if (NS_EXTRA(NSTextView, self)->_automaticLinkDetectionEnabled)
        types |= _NSTextViewTypeLink;
    if (NS_EXTRA(NSTextView, self)->_automaticQuoteSubstitutionEnabled)
        types |= _NSTextViewTypeQuote;
    if (NS_EXTRA(NSTextView, self)->_automaticDashSubstitutionEnabled)
        types |= _NSTextViewTypeDash;
    if (NS_EXTRA(NSTextView, self)->_automaticTextReplacementEnabled)
        types |= _NSTextViewTypeReplacement;
    if (NS_EXTRA(NSTextView, self)->_isAutomaticSpellingCorrectionEnabled)
        types |= _NSTextViewTypeCorrection;
    // Data detection reads back with the date/address bits that were set; with none set, both
    if (NS_EXTRA(NSTextView, self)->_automaticDataDetectionEnabled && (types & _NSTextViewTypeDataDetection) == 0)
        types |= _NSTextViewTypeDataDetection;
    return types;
}

- (void) setEnabledTextCheckingTypes: (NSTextCheckingTypes) checkingTypes {
    BOOL wasChecking = NS_EXTRA(NSTextView, self)->_isContinuousSpellCheckingEnabled;
    NS_EXTRA(NSTextView, self)->_isContinuousSpellCheckingEnabled = (checkingTypes & _NSTextViewTypeSpelling) != 0;
    NS_EXTRA(NSTextView, self)->_grammarCheckingEnabled = (checkingTypes & _NSTextViewTypeGrammar) != 0;
    NS_EXTRA(NSTextView, self)->_automaticLinkDetectionEnabled = (checkingTypes & _NSTextViewTypeLink) != 0;
    NS_EXTRA(NSTextView, self)->_automaticQuoteSubstitutionEnabled = (checkingTypes & _NSTextViewTypeQuote) != 0;
    NS_EXTRA(NSTextView, self)->_automaticDashSubstitutionEnabled = (checkingTypes & _NSTextViewTypeDash) != 0;
    NS_EXTRA(NSTextView, self)->_automaticTextReplacementEnabled = (checkingTypes & _NSTextViewTypeReplacement) != 0;
    NS_EXTRA(NSTextView, self)->_isAutomaticSpellingCorrectionEnabled = (checkingTypes & _NSTextViewTypeCorrection) != 0;
    NS_EXTRA(NSTextView, self)->_automaticDataDetectionEnabled = (checkingTypes & _NSTextViewTypeDataDetection) != 0;

    NSTextCheckingTypes other = checkingTypes & ~(NSTextCheckingTypes) _NSTextViewTypesWithSwitch;
    if (NS_EXTRA(NSTextView, self)->_automaticDataDetectionEnabled)
        other |= _NSTextViewTypeDataDetectionExtra;
    NS_EXTRA(NSTextView, self)->_enabledTextCheckingTypes = other;
    if (wasChecking != NS_EXTRA(NSTextView, self)->_isContinuousSpellCheckingEnabled)
        [self _continuousSpellCheck];
}

- (BOOL) smartInsertDeleteEnabled {
    return NS_EXTRA(NSTextView, self)->_smartInsertDeleteEnabled;
}

- (void) setSmartInsertDeleteEnabled: (BOOL) boolForKey {
    NS_EXTRA(NSTextView, self)->_smartInsertDeleteEnabled = boolForKey;
}

- (BOOL) allowsDocumentBackgroundColorChange {
    return NS_EXTRA(NSTextView, self)->_allowsDocumentBackgroundColorChange;
}

- (void) setAllowsDocumentBackgroundColorChange: (BOOL) value {
    NS_EXTRA(NSTextView, self)->_allowsDocumentBackgroundColorChange = value;
}

- (void) setSpellingState: (NSInteger) value range: (NSRange) characterRange {
    id delegate = NS_EXTRA(NSTextView, self)->_delegate;
    if ([delegate respondsToSelector: @selector
                  (textView:shouldSetSpellingState:range:)])
        value = [delegate textView: self
                shouldSetSpellingState: value
                                 range: characterRange];
    [[self _backingLayoutManager]
            addTemporaryAttribute: NSSpellingStateAttributeName
                            value: [NSNumber numberWithLong: value]
                forCharacterRange: characterRange];
}

#pragma mark Ruler client view
- (void) rulerView: (NSRulerView *) rulerView
        willSetClientView: (NSView *) clientView
{
}

- (void) rulerView: (NSRulerView *) rulerView
        handleMouseDown: (NSEvent *) event
{
    // Add a new tab stop
    NSPoint point = [self convertPoint: event.locationInWindow fromView: nil];
    CGFloat delta = rulerView.originOffset;
    NSRulerMarker *marker =
            [NSRulerMarker leftTabMarkerWithRulerView: rulerView
                                             location: point.x + delta];
    NSTextTab *tabstop =
            [[[NSTextTab alloc] initWithType: NSLeftTabStopType
                                    location: point.x] autorelease];
    [marker setRepresentedObject: tabstop];
    [rulerView trackMarker: marker withMouseEvent: event];
}

- (BOOL) rulerView: (NSRulerView *) rulerView
        shouldMoveMarker: (NSRulerMarker *) marker
{
    return YES;
}

- (CGFloat) rulerView: (NSRulerView *) rulerView
        willMoveMarker: (NSRulerMarker *) marker
            toLocation: (CGFloat) location
{
    if (location < rulerView.originOffset) {
        location = rulerView.originOffset;
    }
    if (location > self.textContainer.containerSize.width -
                           self.textContainer.lineFragmentPadding) {
        location = self.textContainer.containerSize.width -
                   self.textContainer.lineFragmentPadding;
    }
    return location;
}

- (void) rulerView: (NSRulerView *) rulerView
        didMoveMarker: (NSRulerMarker *) marker
{
    CGFloat delta = rulerView.originOffset;
    CGFloat location = marker.markerLocation - delta;

    id representedObject = marker.representedObject;
    if ([representedObject isKindOfClass: [NSTextTab class]]) {
        NSTextTab *textTab = (NSTextTab *) representedObject;
        NSTextTab *newTab =
                [[[NSTextTab alloc] initWithType: [textTab tabStopType]
                                        location: location] autorelease];

        // We need to expand the range to full paragraphs
        NSRange range = [self rangeForUserParagraphAttributeChange];

        // Change the tab stop value for all of the selection
        NSUInteger location = range.location;
        [NS_EXTRA(NSTextView, self)->_textStorage beginEditing];
        while (location < NSMaxRange(range)) {
            NSRange effectiveRange;
            NSParagraphStyle *style =
                    [NS_EXTRA(NSTextView, self)->_textStorage attribute: NSParagraphStyleAttributeName
                                    atIndex: location
                             effectiveRange: &effectiveRange];
            NSRange rangeToChange = NSIntersectionRange(effectiveRange, range);
            if (style == nil) {
                style = [NSParagraphStyle defaultParagraphStyle];
            }
            // Copy the paragraph style, changing only the tab
            NSMutableParagraphStyle *newStyle =
                    [[style mutableCopy] autorelease];
            NSMutableArray *tabstops =
                    [[[newStyle tabStops] mutableCopy] autorelease];
            [tabstops addObject: newTab];
            [tabstops removeObject: textTab];
            // keep the tabstops sorted
            [tabstops
                    sortUsingDescriptors:
                            [NSArray arrayWithObject:
                                             [NSSortDescriptor
                                                     sortDescriptorWithKey:
                                                             @"location"
                                                                 ascending:
                                                                         YES]]];
            [newStyle setTabStops: tabstops];
            [NS_EXTRA(NSTextView, self)->_textStorage addAttribute: NSParagraphStyleAttributeName
                                 value: newStyle
                                 range: rangeToChange];
            location = NSMaxRange(effectiveRange);
        }
        [NS_EXTRA(NSTextView, self)->_textStorage endEditing];
        [self didChangeText];

        // Update the typing attributes too
        NSParagraphStyle *style =
                [NS_EXTRA(NSTextView, self)->_typingAttributes objectForKey: NSParagraphStyleAttributeName];
        if (style == nil) {
            style = [NSParagraphStyle defaultParagraphStyle];
        }
        // Copy the paragraph style, changing only the tab
        NSMutableParagraphStyle *newStyle = [[style mutableCopy] autorelease];
        NSMutableArray *tabstops =
                [[[newStyle tabStops] mutableCopy] autorelease];
        [tabstops addObject: newTab];
        [tabstops removeObject: textTab];
        // keep the tabstops sorted
        [tabstops
                sortUsingDescriptors:
                        [NSArray arrayWithObject:
                                         [NSSortDescriptor
                                                 sortDescriptorWithKey:
                                                         @"location"
                                                             ascending: YES]]];
        [newStyle setTabStops: tabstops];
        if (![NS_EXTRA(NSTextView, self)->_typingAttributes isKindOfClass: [NSMutableDictionary class]]) {
            NSDictionary *dict = [NS_EXTRA(NSTextView, self)->_typingAttributes mutableCopy];
            [NS_EXTRA(NSTextView, self)->_typingAttributes release];
            NS_EXTRA(NSTextView, self)->_typingAttributes = dict;
        }
        [(NSMutableDictionary *) NS_EXTRA(NSTextView, self)->_typingAttributes
                setObject: newStyle
                   forKey: NSParagraphStyleAttributeName];

        marker.representedObject = newTab;
    } else if ([representedObject isEqual: @"NSHeadIndentRulerMarkerTag"] ||
               [representedObject isEqual: @"NSTailIndentRulerMarkerTag"] ||
               [representedObject
                       isEqual: @"NSFirstLineHeadIndentRulerMarkerTag"]) {
        // TODO
        // style.headIndent = location
        // style.tailIndent = view.textContainer.containerSize.width - location
        // style.firstLineHeadIndent = location
    }
}

- (BOOL) rulerView: (NSRulerView *) rulerView
        shouldAddMarker: (NSRulerMarker *) marker
{
    return YES;
}

- (CGFloat) rulerView: (NSRulerView *) rulerView
        willAddMarker: (NSRulerMarker *) marker
           atLocation: (CGFloat) location
{
    if (location < rulerView.originOffset) {
        location = rulerView.originOffset;
    }
    if (location > self.textContainer.containerSize.width -
                           self.textContainer.lineFragmentPadding) {
        location = self.textContainer.containerSize.width -
                   self.textContainer.lineFragmentPadding;
    }
    return location;
}

- (void) rulerView: (NSRulerView *) rulerView
        didAddMarker: (NSRulerMarker *) marker
{
    CGFloat delta = rulerView.originOffset;

    CGFloat location = marker.markerLocation - delta;

    id representedObject = marker.representedObject;
    if ([representedObject isKindOfClass: [NSTextTab class]]) {
        NSTextTab *textTab = (NSTextTab *) representedObject;
        NSTextTab *newTab =
                [[[NSTextTab alloc] initWithType: [textTab tabStopType]
                                        location: location] autorelease];

        // Change the tab stop value for all of the selection
        NSRange range = [self rangeForUserParagraphAttributeChange];
        NSUInteger location = range.location;
        [NS_EXTRA(NSTextView, self)->_textStorage beginEditing];
        while (location < NSMaxRange(range)) {
            NSRange effectiveRange;
            NSParagraphStyle *style =
                    [NS_EXTRA(NSTextView, self)->_textStorage attribute: NSParagraphStyleAttributeName
                                    atIndex: location
                             effectiveRange: &effectiveRange];
            NSRange rangeToChange = NSIntersectionRange(effectiveRange, range);
            if (style == nil) {
                style = [NSParagraphStyle defaultParagraphStyle];
            }
            // Copy the paragraph style, changing only the tab
            NSMutableParagraphStyle *newStyle =
                    [[style mutableCopy] autorelease];
            NSMutableArray *tabstops =
                    [[[newStyle tabStops] mutableCopy] autorelease];
            [tabstops addObject: newTab];
            // keep the tabstops sorted
            [tabstops
                    sortUsingDescriptors:
                            [NSArray arrayWithObject:
                                             [NSSortDescriptor
                                                     sortDescriptorWithKey:
                                                             @"location"
                                                                 ascending:
                                                                         YES]]];
            [newStyle setTabStops: tabstops];
            [NS_EXTRA(NSTextView, self)->_textStorage addAttribute: NSParagraphStyleAttributeName
                                 value: newStyle
                                 range: rangeToChange];
            location = NSMaxRange(effectiveRange);
        }
        [NS_EXTRA(NSTextView, self)->_textStorage endEditing];

        // Update the typing attributes too
        NSParagraphStyle *style =
                [NS_EXTRA(NSTextView, self)->_typingAttributes objectForKey: NSParagraphStyleAttributeName];
        if (style == nil) {
            style = [NSParagraphStyle defaultParagraphStyle];
        }
        // Copy the paragraph style, changing only the tab
        NSMutableParagraphStyle *newStyle = [[style mutableCopy] autorelease];
        NSMutableArray *tabstops =
                [[[newStyle tabStops] mutableCopy] autorelease];
        [tabstops addObject: newTab];
        // keep the tabstops sorted
        [tabstops
                sortUsingDescriptors:
                        [NSArray arrayWithObject:
                                         [NSSortDescriptor
                                                 sortDescriptorWithKey:
                                                         @"location"
                                                             ascending: YES]]];
        [newStyle setTabStops: tabstops];
        if (![NS_EXTRA(NSTextView, self)->_typingAttributes isKindOfClass: [NSMutableDictionary class]]) {
            NSDictionary *dict = [NS_EXTRA(NSTextView, self)->_typingAttributes mutableCopy];
            [NS_EXTRA(NSTextView, self)->_typingAttributes release];
            NS_EXTRA(NSTextView, self)->_typingAttributes = dict;
        }
        [(NSMutableDictionary *) NS_EXTRA(NSTextView, self)->_typingAttributes
                setObject: newStyle
                   forKey: NSParagraphStyleAttributeName];

        marker.representedObject = newTab;

        [self didChangeText];
    }
}

- (BOOL) rulerView: (NSRulerView *) rulerView
        shouldRemoveMarker: (NSRulerMarker *) marker
{
    return [(NSObject *) marker.representedObject
            isKindOfClass: [NSTextTab class]];
}

- (void) rulerView: (NSRulerView *) rulerView
        didRemoveMarker: (NSRulerMarker *) marker
{
    id representedObject = marker.representedObject;
    if ([representedObject isKindOfClass: [NSTextTab class]]) {
        NSTextTab *textTab = (NSTextTab *) representedObject;

        // Change the tab stop value for all of the selection
        NSRange range = [self rangeForUserParagraphAttributeChange];
        NSUInteger location = range.location;

        [NS_EXTRA(NSTextView, self)->_textStorage beginEditing];
        while (location < NSMaxRange(range)) {
            NSRange effectiveRange;
            NSParagraphStyle *style =
                    [NS_EXTRA(NSTextView, self)->_textStorage attribute: NSParagraphStyleAttributeName
                                    atIndex: location
                             effectiveRange: &effectiveRange];
            NSRange rangeToChange = NSIntersectionRange(effectiveRange, range);
            if (style == nil) {
                style = [NSParagraphStyle defaultParagraphStyle];
            }
            // Copy the paragraph style, changing only the tab
            NSMutableParagraphStyle *newStyle =
                    [[style mutableCopy] autorelease];
            NSMutableArray *tabstops =
                    [[[newStyle tabStops] mutableCopy] autorelease];
            [tabstops removeObject: textTab];
            [newStyle setTabStops: tabstops];
            [NS_EXTRA(NSTextView, self)->_textStorage addAttribute: NSParagraphStyleAttributeName
                                 value: newStyle
                                 range: rangeToChange];
            location = NSMaxRange(effectiveRange);
        }
        [NS_EXTRA(NSTextView, self)->_textStorage endEditing];

        // Update the typing attributes
        NSParagraphStyle *style =
                [NS_EXTRA(NSTextView, self)->_typingAttributes objectForKey: NSParagraphStyleAttributeName];
        if (style == nil) {
            style = [NSParagraphStyle defaultParagraphStyle];
        }
        // Copy the paragraph style, changing only the tab
        NSMutableParagraphStyle *newStyle = [[style mutableCopy] autorelease];
        NSMutableArray *tabstops =
                [[[newStyle tabStops] mutableCopy] autorelease];
        [tabstops removeObject: textTab];
        [newStyle setTabStops: tabstops];
        if (![NS_EXTRA(NSTextView, self)->_typingAttributes isKindOfClass: [NSMutableDictionary class]]) {
            NSDictionary *dict = [NS_EXTRA(NSTextView, self)->_typingAttributes mutableCopy];
            [NS_EXTRA(NSTextView, self)->_typingAttributes release];
            NS_EXTRA(NSTextView, self)->_typingAttributes = dict;
        }
        [(NSMutableDictionary *) NS_EXTRA(NSTextView, self)->_typingAttributes
                setObject: newStyle
                   forKey: NSParagraphStyleAttributeName];

        marker.representedObject = nil;

        [self didChangeText];
    }
}

- (id) replacementObjectForKeyedArchiver {
    NSUnimplementedMethod();
    return self;
}
- (NSTextLayoutOrientation) layoutOrientation {
    return NS_EXTRA(NSTextView, self)->_layoutOrientation;
}

- (void) setLayoutOrientation: (NSTextLayoutOrientation) orientation {
    NS_EXTRA(NSTextView, self)->_layoutOrientation = orientation;
}

- (BOOL) isIncrementalSearchingEnabled {
    return NS_EXTRA(NSTextView, self)->_incrementalSearchingEnabled;
}

- (BOOL) usesFindBar {
    return NS_EXTRA(NSTextView, self)->_usesFindBar;
}

// The text views of one layout manager, such as the pages of a document, share usesInspectorBar: Darling's own choice.
- (NSArray *) _textViewsSharingLayoutManager {
    NSMutableArray *views = [NSMutableArray arrayWithObject: self];

    // A TextKit 2 client's container may forbid -layoutManager.
    if ([self _usesClientTextKit2Stack])
        return views;
    for (NSTextContainer *container in [[NS_EXTRA(NSTextView, self)->_textContainer layoutManager] textContainers]) {
        NSTextView *view = [container textView];
        if (view != nil && view != self)
            [views addObject: view];
    }
    return views;
}

// A view that joins a layout manager takes the setting of the views already there; with none it keeps its own.
- (void) _takeInspectorBarSetting {
    // Not left to the caller's pool: the list holds this view, which can be released right after it is set up.
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    NSArray *views = [self _textViewsSharingLayoutManager];

    if ([views count] > 1)
        NS_EXTRA(NSTextView, self)->_usesInspectorBar = NS_EXTRA(NSTextView, [views objectAtIndex: 1])->_usesInspectorBar;
    [self _updateInspectorBar];
    [pool drain];
}

- (BOOL) usesInspectorBar {
    return NS_EXTRA(NSTextView, self)->_usesInspectorBar;
}

- (void) setIncrementalSearchingEnabled: (BOOL) value {
    NS_EXTRA(NSTextView, self)->_incrementalSearchingEnabled = value;
}

- (void) setUsesFindBar: (BOOL) value {
    NS_EXTRA(NSTextView, self)->_usesFindBar = value;
    // The bar of a view that no longer uses one goes away.
    if (!value && NS_EXTRA(NSTextView, self)->_textFinder != nil)
        [[self _textFinderForAction] performAction: NSTextFinderActionHideFindInterface];
}

- (void) setUsesInspectorBar: (BOOL) value {
    NSArray *views = [self _textViewsSharingLayoutManager];

    for (NSTextView *view in views)
        NS_EXTRA(NSTextView, view)->_usesInspectorBar = value;
    for (NSTextView *view in views)
        [view _updateInspectorBar];
}

- (void) _detachInspectorBar {
    _NSTextInspectorBarView *bar = NS_EXTRA(NSTextView, self)->_inspectorBarView;
    if (bar == nil)
        return;

    NS_EXTRA(NSTextView, self)->_inspectorBarView = nil;
    [bar removeTextView: self];
    // The bar passes to another text view of the scroll view that uses it, and goes away with the last one.
    if ([bar client] == nil) {
        if ([bar anyTextView] != nil)
            [bar setClient: [bar anyTextView]];
        else if ([[bar superview] isKindOfClass: [NSScrollView class]])
            [(NSScrollView *) [bar superview] _setInspectorBarView: nil];
    }
    [bar release];
}

// One bar per scroll view. Of several text views in it, the one that last became first responder drives it.
- (void) _updateInspectorBar {
    NSScrollView *scrollView = [self enclosingScrollView];
    _NSTextInspectorBarView *bar = [scrollView _inspectorBarView];

    if (scrollView == nil || [self isFieldEditor] || ![self usesInspectorBar]) {
        [self _detachInspectorBar];
        return;
    }
    if (bar == nil) {
        bar = [[[_NSTextInspectorBarView alloc]
                initWithFrame: NSMakeRect(0, 0, 0, [_NSTextInspectorBarView barHeight])] autorelease];
        [scrollView _setInspectorBarView: bar];
    }
    if (NS_EXTRA(NSTextView, self)->_inspectorBarView != bar) {
        [self _detachInspectorBar];
        NS_EXTRA(NSTextView, self)->_inspectorBarView = [bar retain];
        [bar addTextView: self];
    }
    if ([bar client] == nil || [[self window] firstResponder] == self)
        [bar setClient: self];
    [bar update];
}

- (void) viewDidMoveToSuperview {
    [super viewDidMoveToSuperview];
    [self _updateInspectorBar];
}

// A window that is deallocated takes its views out when their text storage may be gone already. With no window, a view
// that keeps its bar must therefore not update it.
- (void) viewDidMoveToWindow {
    [super viewDidMoveToWindow];
    _NSTextInspectorBarView *bar = NS_EXTRA(NSTextView, self)->_inspectorBarView;

    if ([self window] != nil || [[self enclosingScrollView] _inspectorBarView] != bar)
        [self _updateInspectorBar];
}

- (void) viewWillMoveToSuperview: (NSView *) superview {
    if (superview == nil)
        [self _detachInspectorBar];
    [super viewWillMoveToSuperview: superview];
}

- (BOOL) isGrammarCheckingEnabled {
    return NS_EXTRA(NSTextView, self)->_grammarCheckingEnabled;
}

- (BOOL) isAutomaticQuoteSubstitutionEnabled {
    return NS_EXTRA(NSTextView, self)->_automaticQuoteSubstitutionEnabled;
}

- (BOOL) isAutomaticDashSubstitutionEnabled {
    return NS_EXTRA(NSTextView, self)->_automaticDashSubstitutionEnabled;
}

- (BOOL) isAutomaticLinkDetectionEnabled {
    return NS_EXTRA(NSTextView, self)->_automaticLinkDetectionEnabled;
}

- (BOOL) isAutomaticDataDetectionEnabled {
    return NS_EXTRA(NSTextView, self)->_automaticDataDetectionEnabled;
}

- (BOOL) isAutomaticTextReplacementEnabled {
    return NS_EXTRA(NSTextView, self)->_automaticTextReplacementEnabled;
}

- (void) setGrammarCheckingEnabled: (BOOL) value {
    NS_EXTRA(NSTextView, self)->_grammarCheckingEnabled = value;
}

- (void) setAutomaticQuoteSubstitutionEnabled: (BOOL) value {
    NS_EXTRA(NSTextView, self)->_automaticQuoteSubstitutionEnabled = value;
}

- (void) setAutomaticDashSubstitutionEnabled: (BOOL) value {
    NS_EXTRA(NSTextView, self)->_automaticDashSubstitutionEnabled = value;
}

- (void) setAutomaticLinkDetectionEnabled: (BOOL) value {
    NS_EXTRA(NSTextView, self)->_automaticLinkDetectionEnabled = value;
}

- (void) setAutomaticDataDetectionEnabled: (BOOL) value {
    NS_EXTRA(NSTextView, self)->_automaticDataDetectionEnabled = value;
    if (value)
        NS_EXTRA(NSTextView, self)->_enabledTextCheckingTypes |= _NSTextViewTypeDataDetectionExtra;
    else
        NS_EXTRA(NSTextView, self)->_enabledTextCheckingTypes &= ~(NSTextCheckingTypes) (_NSTextViewTypeDataDetectionExtra | _NSTextViewTypeDataDetection);
}

- (void) setAutomaticTextReplacementEnabled: (BOOL) value {
    NS_EXTRA(NSTextView, self)->_automaticTextReplacementEnabled = value;
}

// The bit positions of NSFlags were read off keyed archives of text views whose
// settings were changed one at a time (black-box observation on macOS 10.14.4
// and 26.7.3, same layout on both): selectable 0x1, editable 0x2, rich text 0x4,
// imports graphics 0x8, field editor 0x10, uses font panel 0x20, uses ruler 0x40,
// continuous spell checking 0x80, draws background 0x100, smart insert/delete
// 0x200, allows undo 0x400, uses find panel 0x2000, allows document background
// colour change 0x4000, grammar checking 0x8000, allows image editing 0x10000,
// quote substitution 0x20000, link detection 0x40000, link tool tips off
// 0x80000, ruler visible 0x100000, orthography checking off 0x200000, data
// detection 0xC00000, dash substitution 0x1000000, text replacement 0x2000000,
// spelling correction 0x4000000, incremental searching 0x40000000, inspector
// bar 0x80000000. NSMoreFlags: bit 0 rollover button on, bit 1 character picker
// item off. Not applied: the ruler bits and the field editor bit (the text view
// derives the ruler state from its scroll view, and field editors are made by
// their owner), and the text replacement and spelling correction bits, which
// are written but not read back: a text view made from an archive has both on
// whatever the bits say (observed on both systems).
// Test: appkit-textview-archive-flags.m
- (void) _applySharedData: (NSTextViewSharedData *) sharedData {
    unsigned f = [sharedData flags];

    NS_EXTRA(NSTextView, self)->_importsGraphics = (f & 0x8) != 0;
    NS_EXTRA(NSTextView, self)->_usesFontPanel = (f & 0x20) != 0;
    NS_EXTRA(NSTextView, self)->_isContinuousSpellCheckingEnabled = (f & 0x80) != 0;
    NS_EXTRA(NSTextView, self)->_smartInsertDeleteEnabled = (f & 0x200) != 0;
    NS_EXTRA(NSTextView, self)->_usesFindPanel = (f & 0x2000) != 0;
    NS_EXTRA(NSTextView, self)->_allowsDocumentBackgroundColorChange = (f & 0x4000) != 0;
    NS_EXTRA(NSTextView, self)->_grammarCheckingEnabled = (f & 0x8000) != 0;
    NS_EXTRA(NSTextView, self)->_allowsImageEditing = (f & 0x10000) != 0;
    NS_EXTRA(NSTextView, self)->_automaticQuoteSubstitutionEnabled = (f & 0x20000) != 0;
    NS_EXTRA(NSTextView, self)->_automaticLinkDetectionEnabled = (f & 0x40000) != 0;
    NS_EXTRA(NSTextView, self)->_displaysLinkToolTipsDisabled = (f & 0x80000) != 0;
    NS_EXTRA(NSTextView, self)->_automaticDataDetectionEnabled = (f & 0xC00000) != 0;
    NS_EXTRA(NSTextView, self)->_automaticDashSubstitutionEnabled = (f & 0x1000000) != 0;
    if (f & 0x200000)
        NS_EXTRA(NSTextView, self)->_enabledTextCheckingTypes &= ~(NSTextCheckingTypes) 0x1;
    NS_EXTRA(NSTextView, self)->_incrementalSearchingEnabled = (f & 0x40000000) != 0;
    NS_EXTRA(NSTextView, self)->_usesInspectorBar = (f & 0x80000000) != 0;

    if ([sharedData hasMoreFlags]) {
        NS_EXTRA(NSTextView, self)->_usesRolloverButtonDisabled = ([sharedData moreFlags] & 0x1) == 0;
        NS_EXTRA(NSTextView, self)->_allowsCharacterPickerDisabled = ([sharedData moreFlags] & 0x2) != 0;
        NS_EXTRA(NSTextView, self)->_inlinePredictionType = ([sharedData moreFlags] >> 3) & 0x3;
    }
    NS_EXTRA(NSTextView, self)->_allowedWritingToolsResultOptions = [sharedData writingToolsFlags] & 0xFF;
    if ([sharedData textHighlightAttributes] != nil)
        [self setTextHighlightAttributes: [sharedData textHighlightAttributes]];
    // NSPreferredTextFinderStyle: 1 find panel, 2 find bar (observed alongside the flag above)
    if ([sharedData finderStyle] == 2)
        NS_EXTRA(NSTextView, self)->_usesFindBar = YES;
    NS_EXTRA(NSTextView, self)->_automaticTextCompletionDisabled = [sharedData automaticTextCompletionDisabled];

    if ([sharedData linkAttributes] != nil) {
        [NS_EXTRA(NSTextView, self)->_linkTextAttributes release];
        NS_EXTRA(NSTextView, self)->_linkTextAttributes = [[sharedData linkAttributes] copy];
    }
    if ([sharedData markedAttributes] != nil) {
        [NS_EXTRA(NSTextView, self)->_markedTextAttributes release];
        NS_EXTRA(NSTextView, self)->_markedTextAttributes = [[sharedData markedAttributes] copy];
    }
    if ([sharedData selectedAttributes] != nil) {
        [NS_EXTRA(NSTextView, self)->_selectedTextAttributes release];
        NS_EXTRA(NSTextView, self)->_selectedTextAttributes = [[sharedData selectedAttributes] retain];
    }
}

// Settings a text view starts with. Found on a fresh text view on macOS
// 10.14.4 and 26.7.3 (black-box observation, MAC-EVIDENCE V613): rulers
// allowed, smart insert/delete, text replacement and spelling correction on, quote
// and dash substitution, link and data detection and grammar checking off.
// macOS 26.7.3 differs from 10.14.4 in having quote and dash substitution and
// grammar checking on; the older values are used here. usesRuler is YES
// (it only allows a ruler; isRulerVisible stays NO).
// Test: appkit-textview-api-defaults.m
- (void) _setDefaultSettings {
    NS_EXTRA(NSTextView, self)->_usesRuler = YES;
    NS_EXTRA(NSTextView, self)->_smartInsertDeleteEnabled = YES;
    NS_EXTRA(NSTextView, self)->_automaticTextReplacementEnabled = YES;
    NS_EXTRA(NSTextView, self)->_isAutomaticSpellingCorrectionEnabled = YES;
    NS_EXTRA(NSTextView, self)->_enabledTextCheckingTypes = _NSTextViewDefaultOtherTypes;
    // markedTextAttributes: the fixed defaults of a text view
    NS_EXTRA(NSTextView, self)->_markedTextAttributes = [[NSDictionary
            dictionaryWithObjectsAndKeys: [NSColor textColor],
                                          NSForegroundColorAttributeName,
                                          [NSColor yellowColor],
                                          NSBackgroundColorAttributeName, nil]
            retain];
}

- (NSSelectionAffinity) selectionAffinity {
    return NS_EXTRA(NSTextView, self)->_selectionAffinity;
}

- (NSSelectionGranularity) selectionGranularity {
    return NS_EXTRA(NSTextView, self)->_selectionGranularity;
}

- (void) setSelectionGranularity: (NSSelectionGranularity) granularity {
    NS_EXTRA(NSTextView, self)->_selectionGranularity = granularity;
}

- (BOOL) displaysLinkToolTips {
    return !NS_EXTRA(NSTextView, self)->_displaysLinkToolTipsDisabled;
}

- (void) setDisplaysLinkToolTips: (BOOL) value {
    NS_EXTRA(NSTextView, self)->_displaysLinkToolTipsDisabled = !value;
}

// Stored only: there is no image editing UI.
- (BOOL) allowsImageEditing {
    return NS_EXTRA(NSTextView, self)->_allowsImageEditing;
}

- (void) setAllowsImageEditing: (BOOL) value {
    NS_EXTRA(NSTextView, self)->_allowsImageEditing = value;
}

// Stored only: there are no extension services to offer in a selection.
- (BOOL) usesRolloverButtonForSelection {
    return !NS_EXTRA(NSTextView, self)->_usesRolloverButtonDisabled;
}

- (void) setUsesRolloverButtonForSelection: (BOOL) value {
    NS_EXTRA(NSTextView, self)->_usesRolloverButtonDisabled = !value;
}

// GUESS: private query an application sends (macOS 15+); there are no Writing Tools here.
+ (BOOL) _supportsWritingTools {
    return NO;
}

// The default is NSWritingToolsBehaviorDefault, also for a field editor (observed black-box on macOS 26.7.3, tier 2; probe
// cr1201c/probe1.m "tv"); the setter stores the value and nothing acts on it. Test: appkit-textview-writing-tools-behavior.
- (NSWritingToolsBehavior) writingToolsBehavior {
    return NS_EXTRA(NSTextView, self)->_writingToolsBehavior;
}

- (void) setWritingToolsBehavior: (NSWritingToolsBehavior) behavior {
    NS_EXTRA(NSTextView, self)->_writingToolsBehavior = behavior;
}

- (BOOL) isWritingToolsActive {
    // No Writing Tools session service is available.
    return NO;
}

- (NSWritingToolsResultOptions) allowedWritingToolsResultOptions {
    return NS_EXTRA(NSTextView, self)->_allowedWritingToolsResultOptions;
}

- (void) setAllowedWritingToolsResultOptions: (NSWritingToolsResultOptions) options {
    NS_EXTRA(NSTextView, self)->_allowedWritingToolsResultOptions = options;
}

- (NSTextInputTraitType) inlinePredictionType {
    return NS_EXTRA(NSTextView, self)->_inlinePredictionType;
}

- (void) setInlinePredictionType: (NSTextInputTraitType) predictionType {
    // Remember the preference even when the spell engine does not predict text.
    NS_EXTRA(NSTextView, self)->_inlinePredictionType = predictionType;
}

- (NSCandidateListTouchBarItem *) candidateListTouchBarItem {
    // The Touch Bar has no candidate-list presentation backend.
    return nil;
}

- (void) updateCandidates {
    // A view with no candidate-list item has nothing to repopulate.
}

- (void) updateTextTouchBarItems {
    [self updateTouchBarItemIdentifiers];
    [self updateCandidates];
}

- (void) updateTouchBarItemIdentifiers {
    NSTouchBar *bar = [self touchBar];
    id<NSTextViewDelegate> delegate = [self delegate];
    if (bar != nil && [delegate respondsToSelector: @selector(textView:shouldUpdateTouchBarItemIdentifiers:)]) {
        NSArray *identifiers = [delegate textView: self shouldUpdateTouchBarItemIdentifiers: [bar defaultItemIdentifiers]];
        if (identifiers != nil)
            [bar setDefaultItemIdentifiers: identifiers];
    }
}

- (NSUInteger) writingToolsAllowedInputOptions {
    return NS_EXTRA(NSTextView, self)->_writingToolsAllowedInputOptions;
}

- (void) setWritingToolsAllowedInputOptions: (NSUInteger) options {
    NS_EXTRA(NSTextView, self)->_writingToolsAllowedInputOptions = options;
}

- (NSInteger) mathExpressionCompletionType {
    return NS_EXTRA(NSTextView, self)->_mathExpressionCompletionType;
}

- (void) setMathExpressionCompletionType: (NSInteger) type {
    NS_EXTRA(NSTextView, self)->_mathExpressionCompletionType = type;
}

- (NSTextContentType) contentType {
    return NS_EXTRA(NSTextView, self)->_contentType;
}

- (void) setContentType: (NSTextContentType) value {
    NSString *copy = [value copy];
    [NS_EXTRA(NSTextView, self)->_contentType release];
    NS_EXTRA(NSTextView, self)->_contentType = copy;
}

// Stored only: there is no Touch Bar.
- (BOOL) isAutomaticTextCompletionEnabled {
    return !NS_EXTRA(NSTextView, self)->_automaticTextCompletionDisabled;
}

- (void) setAutomaticTextCompletionEnabled: (BOOL) value {
    NS_EXTRA(NSTextView, self)->_automaticTextCompletionDisabled = !value;
}

- (void) toggleAutomaticTextCompletion: (id) sender {
    [self setAutomaticTextCompletionEnabled: ![self isAutomaticTextCompletionEnabled]];
}

- (BOOL) allowsCharacterPickerTouchBarItem {
    return !NS_EXTRA(NSTextView, self)->_allowsCharacterPickerDisabled;
}

- (void) setAllowsCharacterPickerTouchBarItem: (BOOL) value {
    NS_EXTRA(NSTextView, self)->_allowsCharacterPickerDisabled = !value;
}

// Stored only: input sources are not switched per text view. The view's input context is given the same
// locales, as on macOS; setting them on the context leaves the view's alone.
- (NSArray *) allowedInputSourceLocales {
    return NS_EXTRA(NSTextView, self)->_allowedInputSourceLocales;
}

- (void) setAllowedInputSourceLocales: (NSArray *) locales {
    NSArray *copy = [locales copy];
    [NS_EXTRA(NSTextView, self)->_allowedInputSourceLocales release];
    NS_EXTRA(NSTextView, self)->_allowedInputSourceLocales = copy;
    [[self inputContext] setAllowedInputSourceLocales: copy];
}

// Stored only: the find bar is not shown; find actions use the find panel.
- (BOOL) usesFindPanel {
    return NS_EXTRA(NSTextView, self)->_usesFindPanel;
}

- (void) setUsesFindPanel: (BOOL) value {
    NS_EXTRA(NSTextView, self)->_usesFindPanel = value;
}

- (BOOL) isCoalescingUndo {
    return NS_EXTRA(NSTextView, self)->_undoTyping != nil;
}

// Stored only: dropped or pasted graphics aren't handled differently.
- (BOOL) importsGraphics {
    return NS_EXTRA(NSTextView, self)->_importsGraphics;
}

- (void) setImportsGraphics: (BOOL) value {
    NS_EXTRA(NSTextView, self)->_importsGraphics = value;
}

@end

@implementation NSTextView (NSTextViewLayoutOrientationAndHighlights)

+ (NSArray *) _textHighlightMenuItems {
    return [NSArray array];
}

- (BOOL) usesAdaptiveColorMappingForDarkAppearance {
    return NS_EXTRA(NSTextView, self)->_usesAdaptiveColorMappingForDarkAppearance;
}

- (void) setUsesAdaptiveColorMappingForDarkAppearance: (BOOL) flag {
    NS_EXTRA(NSTextView, self)->_usesAdaptiveColorMappingForDarkAppearance = flag;
}

- (NSDictionary *) textHighlightAttributes {
    NSDictionary *attributes = NS_EXTRA(NSTextView, self)->_textHighlightAttributes;
    if (attributes == nil)
        return [NSDictionary dictionaryWithObject: [NSColor controlAccentColor] forKey: NSForegroundColorAttributeName];
    return [[attributes retain] autorelease];
}

- (void) setTextHighlightAttributes: (NSDictionary *) attributes {
    NSDictionary *copy = [attributes copy];
    [NS_EXTRA(NSTextView, self)->_textHighlightAttributes release];
    NS_EXTRA(NSTextView, self)->_textHighlightAttributes = copy;
}

// Takes the highlight of the selection away when it starts with one and sets the default one otherwise (macOS 27.3).
// Known gap, not macOS behaviour: the attributes are set, but text with them is not drawn differently.
- (void) highlight: (id) sender {
    if (![self isEditable])
        return;
    NSRange range = [self rangeForUserCharacterAttributeChange];
    if (range.location == NSNotFound || ![self shouldChangeTextInRange: range replacementString: nil])
        return;
    NSTextStorage *storage = [self textStorage];
    NSMutableDictionary *typing = [NSMutableDictionary dictionaryWithDictionary: [self typingAttributes]];
    id current = range.length > 0
            ? [storage attribute: NSTextHighlightStyleAttributeName atIndex: range.location effectiveRange: NULL]
            : [typing objectForKey: NSTextHighlightStyleAttributeName];
    NSDictionary *attributes = [NSDictionary dictionaryWithObjectsAndKeys:
            NSTextHighlightStyleDefault, NSTextHighlightStyleAttributeName,
            NSTextHighlightColorSchemeDefault, NSTextHighlightColorSchemeAttributeName, nil];
    if (current != nil)
        [typing removeObjectsForKeys: [attributes allKeys]];
    else
        [typing addEntriesFromDictionary: attributes];
    [self _applyTypingAttributesWithUndo: typing];
    if (range.length > 0) {
        if (current != nil) {
            [storage removeAttribute: NSTextHighlightStyleAttributeName range: range];
            [storage removeAttribute: NSTextHighlightColorSchemeAttributeName range: range];
        } else {
            [storage addAttributes: attributes range: range];
        }
        [self didChangeText];
    }
}

- (void) drawTextHighlightBackgroundForTextRange: (NSTextRange *) range origin: (NSPoint) origin {
#if __BLOCKS__
    NSTextContentManager *content = [[self textLayoutManager] textContentManager];
    if (content == nil || range == nil)
        return;
    NSInteger index = [content offsetFromLocation: [[content documentRange] location] toLocation: [range location]];
    NSInteger length = [content offsetFromLocation: [range location] toLocation: [range endLocation]];
    if (index < 0 || length <= 0)
        return;
    NSPoint viewOrigin = [self textContainerOrigin];
    NSColor *color = [[self textHighlightAttributes] objectForKey: NSBackgroundColorAttributeName]
            ?: [[NSColor controlAccentColor] colorWithAlphaComponent: 0.2];
    [color setFill];
    for (NSValue *rect in [self rectsForCharacterRange: NSMakeRange(index, length)])
        NSRectFillUsingOperation(NSOffsetRect([rect rectValue], origin.x - viewOrigin.x, origin.y - viewOrigin.y),
                                 NSCompositingOperationSourceOver);
#else
    // TextKit 2 locations are unavailable in this slice.
#endif
}

- (void) toggleBaseWritingDirection: (id) sender {
    NSRange range = [self rangeForUserParagraphAttributeChange];
    if (range.location == NSNotFound ||
        ![self _commandShouldChangeTextInRange: range replacementString: nil])
        return;
    // The text is aligned to the side its direction then starts at (macOS 10.14.4 and 27.3).
    BOOL toLeft = [self baseWritingDirection] != NSWritingDirectionRightToLeft;
    [self setBaseWritingDirection: toLeft ? NSWritingDirectionRightToLeft : NSWritingDirectionLeftToRight range: range];
    [self setAlignment: toLeft ? NSRightTextAlignment : NSLeftTextAlignment range: range];
    if (range.length > 0)
        [self didChangeText];
}

- (void) changeLayoutOrientation: (id) sender {
    [self setLayoutOrientation: [self layoutOrientation] ==
                                                NSTextLayoutOrientationVertical
                                        ? NSTextLayoutOrientationHorizontal
                                        : NSTextLayoutOrientationVertical];
}

// Sets the paragraph styles' writing direction over the range, with undo, and
// in the typing attributes when the insertion point is in the range.
- (void) setBaseWritingDirection: (NSWritingDirection) direction
                           range: (NSRange) range
{
    NSTextStorage *storage = [self textStorage];
    if (NSMaxRange(range) > [storage length])
        [NSException raise: NSRangeException
                    format: @"%@: range %@ beyond length %lu",
                            NSStringFromSelector(_cmd),
                            NSStringFromRange(range),
                            (unsigned long) [storage length]];

    // A change by the program: the delegate is neither asked nor told. Evidence and test: see -_beginEditing. Whether macOS
    // records it for undo was not measured.
    if (range.length > 0) {
        [self _registerAttributesUndoForRange: range];
        [storage setBaseWritingDirection: direction range: range];
    }

    NSRange selection = [self selectedRange];
    if (selection.location >= range.location &&
        selection.location <= NSMaxRange(range)) {
        NSMutableDictionary *attributes =
                [[[self typingAttributes] mutableCopy] autorelease];
        if (attributes == nil)
            attributes = [NSMutableDictionary dictionary];
        NSParagraphStyle *style =
                [attributes objectForKey: NSParagraphStyleAttributeName];
        NSMutableParagraphStyle *changed =
                [[(style ? style : [NSParagraphStyle defaultParagraphStyle])
                        mutableCopy] autorelease];
        [changed setBaseWritingDirection: direction];
        [attributes setObject: changed forKey: NSParagraphStyleAttributeName];
        [self setTypingAttributes: attributes];
    }
}

@end

@implementation NSTextView (NSFindIndicatorAndPasteboard)

// There's no find indicator animation; make the range visible instead.
- (void) showFindIndicatorForRange: (NSRange) range {
    [self scrollRangeToVisible: range];
}

// No link panel in Cocotron.
- (void) orderFrontLinkPanel: (id) sender {
}

// Replaces the selection with the pasteboard's contents of the given type:
// RTF/RTFD as attributed text, anything string-like as plain text.
- (BOOL) readSelectionFromPasteboard: (NSPasteboard *) pasteboard
                                type: (NSString *) type
{
    NSData *data = nil;
    NSAttributedString *attributed = nil;

    if ([type isEqualToString: NSPasteboardTypeRTFD] || [type isEqualToString: NSRTFDPboardType]) {
        data = [pasteboard dataForType: type];
        if (data != nil)
            attributed = [[[NSAttributedString alloc] initWithRTFD: data documentAttributes: NULL] autorelease];
    } else if ([type isEqualToString: NSPasteboardTypeRTF] || [type isEqualToString: NSRTFPboardType]) {
        data = [pasteboard dataForType: type];
        if (data != nil)
            attributed = [[[NSAttributedString alloc] initWithRTF: data documentAttributes: NULL] autorelease];
    }

    if (attributed != nil) {
        NSRange selection = [self selectedRange];
        if (![self shouldChangeTextInRange: selection replacementString: [attributed string]])
            return NO;
        [[self textStorage] replaceCharactersInRange: selection withAttributedString: attributed];
        [self setSelectedRange: NSMakeRange(selection.location + [attributed length], 0)];
        [self didChangeText];
        return YES;
    }

    NSString *string = [pasteboard stringForType: type];
    if (string == nil)
        return NO;
    // This is a step of its own, not typing.
    [self breakUndoCoalescing];
    [self insertText: string];
    [self breakUndoCoalescing];
    return YES;
}

@end

// Values observed on macOS 26.1 (black-box probe of the exported symbols).
NSString *const _NSTextFormattingViewControllerFontAttributesBoldComponentKey = @"_NSTextFormattingViewControllerFontAttributesBoldComponent";
NSString *const _NSTextFormattingViewControllerFontAttributesItalicComponentKey = @"_NSTextFormattingViewControllerFontAttributesItalicComponent";
NSString *const _NSTextFormattingViewControllerFontAttributesStrikethroughComponentKey = @"_NSTextFormattingViewControllerFontAttributesStrikethroughComponent";
NSString *const _NSTextFormattingViewControllerFontAttributesUnderlineComponentKey = @"_NSTextFormattingViewControllerFontAttributesUnderlineComponent";
NSString *const _NSTextFormattingViewControllerFontPickerComponentKey = @"_NSTextFormattingViewControllerFontPickerComponent";
NSString *const _NSTextFormattingViewControllerFontPointSizeComponentKey = @"_NSTextFormattingViewControllerFontPointSizeComponent";
NSString *const _NSTextFormattingViewControllerLineHeightComponentKey = @"_NSTextFormattingViewControllerLineHeightComponent";
NSString *const _NSTextFormattingViewControllerTextAlignmentAndJustificationComponentKey = @"_NSTextFormattingViewControllerTextAlignmentAndJustificationComponent";
NSString *const _NSTextFormattingViewControllerTextColorComponentKey = @"_NSTextFormattingViewControllerTextColorComponent";
