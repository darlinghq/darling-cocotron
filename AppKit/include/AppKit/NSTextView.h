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

/*****************************************************************************************
 * Note to programmers modifying or subclassing NSTextView: *
 *                                                                                       *
 * NSTextView uses undo coalescing to join adjacent keystrokes into one undo
 *operation.  * So you need to call breakUndoCoalescing before registering any
 *other undo operations. *
 *****************************************************************************************/

#import <AppKit/AppKitIvarLayout.h>
#import <AppKit/NSDragging.h>
#import <AppKit/NSParagraphStyle.h>
#import <AppKit/NSText.h>
#import <AppKit/NSTextContent.h>
#import <AppKit/NSTextInput.h>
#import <AppKit/NSTextInputClient.h>
#import <AppKit/NSLayoutManager.h>
#import <AppKit/NSUserInterfaceValidation.h>

#import <Foundation/NSTextCheckingResult.h>

NS_ASSUME_NONNULL_BEGIN

@class NSTextFinder, NSTextStorage, NSLayoutManager, NSTextContainer, NSUndoManager;
@class NSRulerView, NSRulerMarker, NSOrthography, NSSharingServicePicker, NSTextAttachment, NSMenu, NSEvent;
@class NSCandidateListTouchBarItem, NSTextRange;
@protocol QLPreviewItem;
@protocol NSTextAttachmentCell;

typedef NS_ENUM(NSUInteger, NSTextViewSelectionGranularity) {
    NSSelectByCharacter = 0,
    NSSelectByWord = 1,
    NSSelectByParagraph = 2,
};
typedef NSTextViewSelectionGranularity NSSelectionGranularity;

typedef NS_ENUM(NSUInteger, NSSelectionAffinity) {
    NSSelectionAffinityUpstream = 0,
    NSSelectionAffinityDownstream = 1,
};

// Other names Darling has had for them; plain constants, so Swift does not see them.
enum {
    NSTextViewSelectionAffinityUpstream = NSSelectionAffinityUpstream,
    NSTextViewSelectionAffinityDownstream = NSSelectionAffinityDownstream,
};
typedef NSSelectionAffinity NSTextViewSelectionAffinity;

typedef enum {
    NSFindPanelActionShowFindPanel = 1,
    NSFindPanelActionNext,
    NSFindPanelActionPrevious,
    NSFindPanelActionReplaceAll,
    NSFindPanelActionReplace,
    NSFindPanelActionReplaceAndFind,
    NSFindPanelActionSetFindString,
    NSFindPanelActionReplaceAllInSelection,
    NSFindPanelActionSelectAll,
    NSFindPanelActionSelectAllInSelection
} NSFindPanelAction;

APPKIT_EXPORT NSString *const NSTextViewDidChangeSelectionNotification;
APPKIT_EXPORT NSString *const NSOldSelectedCharacterRange;
APPKIT_EXPORT NSString *const NSTextViewDidChangeTypingAttributesNotification;
APPKIT_EXPORT NSString *const NSAllRomanInputSourcesLocaleIdentifier;

APPKIT_EXPORT NSString *const NSTouchBarItemIdentifierTextStyle;
APPKIT_EXPORT NSString *const NSTouchBarItemIdentifierTextAlignment;
APPKIT_EXPORT NSString *const NSTouchBarItemIdentifierTextColorPicker;
APPKIT_EXPORT NSString *const NSTouchBarItemIdentifierTextList;
APPKIT_EXPORT NSString *const NSTouchBarItemIdentifierTextFormat;

@class NSUndoTyping;

// How Writing Tools may act on a text view (macOS 15). Only stored and returned: there are no Writing Tools in Darling.
// The cases and their values are those of the macOS 26.7.3 SDK header (NSTextCheckingClient.h).
typedef NS_ENUM(NSInteger, NSWritingToolsBehavior) {
    NSWritingToolsBehaviorNone = -1,
    NSWritingToolsBehaviorDefault = 0,
    NSWritingToolsBehaviorComplete = 1,
    NSWritingToolsBehaviorLimited = 2,
} API_AVAILABLE(macos(15.0));

typedef NSUInteger NSWritingToolsResultOptions API_AVAILABLE(macos(15.0));

typedef NS_ENUM(NSInteger, NSTextInputTraitType) {
    NSTextInputTraitTypeDefault = 0,
    NSTextInputTraitTypeNo = 1,
    NSTextInputTraitTypeYes = 2,
};

typedef NS_ENUM(NSUInteger, NSFindPanelSubstringMatchType) {
    NSFindPanelSubstringMatchTypeContains = 0,
    NSFindPanelSubstringMatchTypeStartsWith = 1,
    NSFindPanelSubstringMatchTypeFullWord = 2,
    NSFindPanelSubstringMatchTypeEndsWith = 3,
};

// Legacy ObjC ABI (i386): instance size must stay 0x54, Apple's. All state
// is in the extra struct, which NSText holds the pointer to. Add new state to
// the extra struct, never as an ivar.
@interface NSTextView : NSText <NSTextInput, NSTextInputClient, NSTextLayoutOrientationProvider, NSUserInterfaceValidations,
        NSTextContent> {
    NS_EXTRA_IVARS_BEGIN(NSTextView)
        NSTextStorage *_textStorage;
        NSTextContainer *_textContainer;
        NSSize _textContainerInset;
        BOOL _ownsTextStorage;
        NSDictionary *_typingAttributes;

        id _delegate;
        BOOL _isEditable;
        BOOL _isSelectable;
        BOOL _isRichText;
        NSColor *_backgroundColor;
        BOOL _drawsBackground;
        NSFont *_font;
        NSColor *_textColor;
        NSTextAlignment _textAlignment;

        NSColor *_insertionPointColor;
        NSRect _insertionPointRect;
        BOOL _insertionPointOn;
        NSTimer *_insertionPointTimer;

        BOOL _isFieldEditor;
        NSSize _maxSize;
        NSSize _minSize;
        BOOL _isHorizontallyResizable;
        BOOL _isVerticallyResizable;
        BOOL _usesRuler;
        BOOL _rulerVisible;
        BOOL _usesFontPanel;
        BOOL _usesFindBar;
        BOOL _allowsUndo;
        // Set while a method changes the text for the application, which records no undo
        int _programmaticChange;
        BOOL _commandRecordsUndo;

        NSMutableArray *_selectedRanges;
        NSArray *_initialRanges; // selected ranges at the start of a selection
                                 // change
        NSSelectionAffinity _selectionAffinity;
        NSSelectionGranularity _selectionGranularity;
        NSDictionary *_selectedTextAttributes;
        NSDictionary *_linkTextAttributes;
        NSDictionary *_markedTextAttributes;
        NSParagraphStyle *_defaultParagraphStyle;

        BOOL _didSendTextDidEndNotification;
        NSUInteger _selectionOrigin; // for keyboard selection sanity.
        BOOL _hasVerticalGoal; // the last command moved up or down
        CGFloat _verticalGoal; // the x position it keeps on the way
        NSInteger _killSequenceKind; // the last kill command's kind, 0 after anything else
        NSUInteger _killSequenceLocation; // insertion point it left behind

        NSRange _rangeForUserCompletion; // range of original user completion text.
        NSString *_userCompletionHint;   // original "hint" text which started
                                         // completion
        NSArray *_userCompletions; // current list of completions. shouldn't change
                                   // while modal
        NSInteger _userCompletionSelectedItem; // index within completion array

        NSUndoManager *_fieldEditorUndoManager;
        BOOL _processingKeyEvent;
        BOOL _editing; // the user has begun to edit: see -_beginEditing

        NSInteger _spellCheckerDocumentTag;
        BOOL _isContinuousSpellCheckingEnabled;
        BOOL _isAutomaticSpellingCorrectionEnabled;
        NSTextCheckingTypes _enabledTextCheckingTypes;
        BOOL _smartInsertDeleteEnabled;

        BOOL _allowsDocumentBackgroundColorChange;

        NSUndoTyping *_undoTyping;
        NSTextLayoutOrientation _layoutOrientation;

        BOOL _incrementalSearchingEnabled;
        BOOL _grammarCheckingEnabled;
        BOOL _automaticQuoteSubstitutionEnabled;
        BOOL _automaticDashSubstitutionEnabled;
        BOOL _automaticLinkDetectionEnabled;
        BOOL _automaticDataDetectionEnabled;
        BOOL _automaticTextReplacementEnabled;

        BOOL _usesInspectorBar;
        BOOL _acceptsGlyphInfo;
        BOOL _usesAdaptiveColorMappingForDarkAppearance;
        BOOL _importsGraphics;

        // New state sits here, inverted where the documented default is YES, so that
        // zero-filled storage means the default.
        BOOL _displaysLinkToolTipsDisabled;
        BOOL _usesRolloverButtonDisabled;
        BOOL _allowsImageEditing;
        BOOL _usesFindPanel;
        BOOL _automaticTextCompletionDisabled;
        BOOL _allowsCharacterPickerDisabled;
        NSArray *_allowedInputSourceLocales;
        BOOL _hasMarkedText;
        NSRange _markedRange;
        BOOL _updatingMarkedText;
        BOOL _pendingTypedRangeValid;
        NSRange _pendingTypedRange;
        BOOL _applyAllTextCheckingResults;
        NSInteger _writingToolsBehavior;
        NSUInteger _writingToolsAllowedInputOptions;
        NSUInteger _allowedWritingToolsResultOptions;
        NSInteger _inlinePredictionType;
        NSDictionary *_textHighlightAttributes;
        NSInteger _mathExpressionCompletionType;
        NSTextFinder *_textFinder;
        NSAttributedString *_placeholderForEmptyText;
        NSString *_contentType;
        id _inspectorBarView; // the bar this view drives, retained
    NS_EXTRA_IVARS_END_IN_SUPER(NSTextView)
}

- initWithFrame: (NSRect) frame textContainer: (NSTextContainer *) container;

- initWithFrame: (NSRect) frame;
// TextKit 2 backing is not available; both values give the TextKit 1 network.
- (instancetype) initUsingTextLayoutManager: (BOOL) usingTextLayoutManager;

@property(nonatomic) BOOL acceptsGlyphInfo;

// Stored only: there are no Writing Tools. The default is NSWritingToolsBehaviorDefault (also on a field editor).
@property(nonatomic) NSWritingToolsBehavior writingToolsBehavior API_AVAILABLE(macos(15.0));
// Private AppKit query (macOS 15+); Writing Tools are unsupported.
+ (BOOL) _supportsWritingTools;
// Stored only, default 0: an NSWritingToolsAllowedInputOptions set and an NSTextView.MathExpressionCompletionType (GUESS: the first is an NS_OPTIONS set, so NSUInteger; the second is an NSInteger-sized enum).
@property(nonatomic) NSUInteger writingToolsAllowedInputOptions API_AVAILABLE(macos(15.0));
@property(nonatomic) NSInteger mathExpressionCompletionType API_AVAILABLE(macos(15.0));

- (void) setNeedsDisplayInRect: (NSRect) rect avoidAdditionalLayout: (BOOL) avoidLayout;

- (void) _setTextStorage: (NSTextStorage *) storage;
- (void) replaceTextStorage: (NSTextStorage *) textStorage;

@property(nonatomic, retain) NSTextContainer *textContainer;
// Swaps the container, keeping the layout manager and text storage.
- (void) replaceTextContainer: (NSTextContainer *) newContainer;
- (void) invalidateTextContainerOrigin;

@property(nonatomic) NSSize textContainerInset;
@property(nonatomic, readonly) NSPoint textContainerOrigin;

@property(nonatomic, readonly) NSLayoutManager *layoutManager;
@property(nonatomic, readonly) NSTextStorage *textStorage;

- (void) insertText: (id) string;
- (void) insertText: (id) string replacementRange: (NSRange) replacementRange;

// Sets the frame size, limited by minSize and maxSize in the directions the
// view may resize in.
- (void) setConstrainedFrameSize: (NSSize) desiredSize;
- (void) setAlignment: (NSTextAlignment) alignment range: (NSRange) range;

// Font menu commands
- (void) turnOffKerning: (nullable id) sender;
- (void) tightenKerning: (nullable id) sender;
- (void) loosenKerning: (nullable id) sender;
- (void) useStandardKerning: (nullable id) sender;
- (void) turnOffLigatures: (nullable id) sender;
- (void) useStandardLigatures: (nullable id) sender;
- (void) useAllLigatures: (nullable id) sender;
- (void) raiseBaseline: (nullable id) sender;
- (void) lowerBaseline: (nullable id) sender;
- (void) outline: (nullable id) sender;
- (void) toggleTraditionalCharacterShape: (nullable id) sender;

// Text commands
- (void) changeColor: (nullable id) sender;
- (void) changeAttributes: (nullable id) sender;
- (void) changeDocumentBackgroundColor: (nullable id) sender;
// No spacing, list or table panels exist: these do nothing.
- (void) orderFrontSpacingPanel: (nullable id) sender;
- (void) orderFrontListPanel: (nullable id) sender;
- (void) orderFrontTablePanel: (nullable id) sender;

// Writing direction commands
- (void) makeBaseWritingDirectionNatural: (nullable id) sender;
- (void) makeBaseWritingDirectionLeftToRight: (nullable id) sender;
- (void) makeBaseWritingDirectionRightToLeft: (nullable id) sender;
- (void) makeTextWritingDirectionNatural: (nullable id) sender;
- (void) makeTextWritingDirectionLeftToRight: (nullable id) sender;
- (void) makeTextWritingDirectionRightToLeft: (nullable id) sender;

// Override points
- (void) drawViewBackgroundInRect: (NSRect) rect;
- (void) updateDragTypeRegistration;
- (void) clickedOnLink: (id) link atIndex: (NSUInteger) charIndex;
- (NSUInteger) characterIndexForInsertionAtPoint: (NSPoint) point;
+ (BOOL) stronglyReferencesTextStorage;
- (BOOL) performValidatedReplacementInRange: (NSRange) range
                       withAttributedString: (NSAttributedString *) attributedString;

@property(nonatomic) BOOL usesRuler;
@property(nonatomic, getter=isRulerVisible) BOOL rulerVisible;
@property(nonatomic) BOOL allowsUndo;
@property(nonatomic, retain) NSColor *insertionPointColor;
@property(nonatomic, copy) NSDictionary *typingAttributes;
@property(nonatomic, copy) NSDictionary *selectedTextAttributes;
@property(nonatomic, copy) NSDictionary *linkTextAttributes;
@property(nonatomic, copy) NSDictionary *markedTextAttributes;
@property(nonatomic, copy) NSArray *selectedRanges;
@property(nonatomic, retain) NSParagraphStyle *defaultParagraphStyle;



- (NSRange) selectionRangeForProposedRange: (NSRange) range
                               granularity:
                                       (NSSelectionGranularity) granularity;

- (void) setSelectedRange: (NSRange) range
                 affinity: (NSSelectionAffinity) affinity
           stillSelecting: (BOOL) stillSelecting;
- (void) setSelectedRanges: (NSArray *) ranges
                  affinity: (NSSelectionAffinity) affinity
            stillSelecting: (BOOL) stillSelecting;


@property(nonatomic, readonly) NSRange rangeForUserCompletion;
- (NSArray *) completionsForPartialWordRange: (NSRange) range
                         indexOfSelectedItem: (NSInteger *) index;
- (void) insertCompletion: (NSString *) string
        forPartialWordRange: (NSRange) range
                   movement: (NSInteger) movement
                    isFinal: (BOOL) isFinal;

@property(nonatomic, readonly) NSArray *writablePasteboardTypes;
- (BOOL) writeSelectionToPasteboard: (NSPasteboard *) pasteboard
                               type: (NSString *) type;
- (BOOL) writeSelectionToPasteboard: (NSPasteboard *) pasteboard
                              types: (NSArray *) types;

@property(nonatomic, readonly) NSRange rangeForUserTextChange;
@property(nonatomic, readonly) NSRange rangeForUserCharacterAttributeChange;
@property(nonatomic, readonly) NSRange rangeForUserParagraphAttributeChange;

- (BOOL) shouldChangeTextInRange: (NSRange) changeInRange
               replacementString: (nullable NSString *) replacementString;
- (void) didChangeText;

- (BOOL) shouldDrawInsertionPoint;
- (void) drawInsertionPointInRect: (NSRect) rect
                            color: (NSColor *) color
                         turnedOn: (BOOL) turnedOn;
- (void) updateInsertionPointStateAndRestartTimer: (BOOL) restart;

- (void) updateRuler;

- (void) alignJustified: sender;

- (void) cut: sender;
- (void) copy: sender;
- (void) paste: sender;
- (void) selectAll: sender;

- (void) moveLeft: sender;
- (void) moveRight: sender;
- (void) moveForward: sender;
- (void) moveBackward: sender;
- (void) moveToBeginningOfLine: sender;
- (void) moveToEndOfLine: sender;

- (void) deleteForward: sender;
- (void) deleteBackward: sender;

- (void) pageUp: sender;
- (void) pageDown: sender;

- (NSDragOperation) dragOperationForDraggingInfo: (id<NSDraggingInfo>) info
                                            type: (NSString *) type;
- (void) cleanUpAfterDragOperation;

- (void) _setFieldEditorUndoManager: (NSUndoManager *) undoManager;
- (void) breakUndoCoalescing;

@property(nonatomic, readonly) NSInteger spellCheckerDocumentTag;

@property(nonatomic, getter=isContinuousSpellCheckingEnabled) BOOL continuousSpellCheckingEnabled;
- (void) toggleContinuousSpellChecking: sender;

@property(nonatomic, getter=isAutomaticSpellingCorrectionEnabled) BOOL automaticSpellingCorrectionEnabled;
- (void) toggleAutomaticSpellingCorrection: sender;

@property(nonatomic) NSTextCheckingTypes enabledTextCheckingTypes;
- (void) toggleAutomaticQuoteSubstitution: (nullable id) sender;
- (void) toggleAutomaticLinkDetection: (nullable id) sender;
- (void) toggleAutomaticDataDetection: (nullable id) sender;
- (void) toggleAutomaticDashSubstitution: (nullable id) sender;
- (void) toggleAutomaticTextReplacement: (nullable id) sender;
- (void) toggleAutomaticTextCompletion: (nullable id) sender;
- (void) checkTextInRange: (NSRange) range
                    types: (NSTextCheckingTypes) checkingTypes
                  options: (NSDictionary *) options;
- (void) handleTextCheckingResults: (NSArray *) results
                          forRange: (NSRange) range
                             types: (NSTextCheckingTypes) checkingTypes
                           options: (NSDictionary *) options
                       orthography: (nullable NSOrthography *) orthography
                         wordCount: (NSInteger) wordCount;
// No substitutions panel exists: does nothing.
- (void) orderFrontSubstitutionsPanel: (nullable id) sender;
- (void) checkTextInSelection: (nullable id) sender;
- (void) checkTextInDocument: (nullable id) sender;
@property(nonatomic) BOOL usesFindPanel;

@property(nonatomic) BOOL smartInsertDeleteEnabled;
- (NSRange) smartDeleteRangeForProposedRange: (NSRange) proposedCharRange;
- (void) toggleSmartInsertDelete: (nullable id) sender;
- (void) smartInsertForString: (NSString *) pasteString
               replacingRange: (NSRange) charRangeToReplace
                 beforeString: (NSString *_Nullable *_Nullable) beforeString
                  afterString: (NSString *_Nullable *_Nullable) afterString;
- (nullable NSString *) smartInsertBeforeStringForString: (NSString *) pasteString
                                          replacingRange: (NSRange) charRangeToReplace;
- (nullable NSString *) smartInsertAfterStringForString: (NSString *) pasteString
                                         replacingRange: (NSRange) charRangeToReplace;

@property(nonatomic) BOOL allowsDocumentBackgroundColorChange;

- (void) setSpellingState: (NSInteger) value range: (NSRange) characterRange;
- (void) toggleGrammarChecking: (nullable id) sender;

@property(nonatomic, readonly) NSSelectionAffinity selectionAffinity;
@property(nonatomic) NSSelectionGranularity selectionGranularity;
// If set, link attributes act as implicit tool tips. Default YES.
@property(nonatomic) BOOL displaysLinkToolTips;
@property(nonatomic) BOOL allowsImageEditing;
@property(nonatomic) BOOL usesRolloverButtonForSelection;
@property(nonatomic, getter=isAutomaticTextCompletionEnabled) BOOL automaticTextCompletionEnabled;
@property(nonatomic) NSWritingToolsResultOptions allowedWritingToolsResultOptions API_AVAILABLE(macos(15.2));
@property(nonatomic, readonly, getter=isWritingToolsActive) BOOL writingToolsActive API_AVAILABLE(macos(15.0));
@property(nonatomic) NSTextInputTraitType inlinePredictionType API_AVAILABLE(macos(14.0));
- (nullable NSImage *) dragImageForSelectionWithEvent: (NSEvent *) event origin: (NSPoint *) origin;
- (BOOL) dragSelectionWithEvent: (NSEvent *) event offset: (NSSize) offset slideBack: (BOOL) slideBack;
- (void) orderFrontSharingServicePicker: (nullable id) sender API_AVAILABLE(macos(10.13));
- (NSArray<id<QLPreviewItem>> *) quickLookPreviewableItemsInRanges: (NSArray<NSValue *> *) ranges;
- (void) toggleQuickLookPreviewPanel: (nullable id) sender;
- (void) updateQuickLookPreviewPanel;
- (void) startSpeaking: (nullable id) sender;
- (void) stopSpeaking: (nullable id) sender;

@property(nullable, nonatomic, readonly) NSCandidateListTouchBarItem *candidateListTouchBarItem API_AVAILABLE(macos(10.12.2));
- (void) updateCandidates API_AVAILABLE(macos(10.12.2));
- (void) updateTextTouchBarItems API_AVAILABLE(macos(10.12.2));
- (void) updateTouchBarItemIdentifiers API_AVAILABLE(macos(10.12.2));

@property(nonatomic) BOOL allowsCharacterPickerTouchBarItem;
@property(nonatomic, copy, nullable) NSArray<NSString *> *allowedInputSourceLocales;
@property(nonatomic, readonly, getter=isCoalescingUndo) BOOL coalescingUndo;
// The multiple-range forms; nil when the change is not permitted.
- (BOOL) shouldChangeTextInRanges: (NSArray *) affectedRanges
                replacementStrings: (nullable NSArray *) replacementStrings;
@property(nonatomic, readonly, copy, nullable) NSArray *rangesForUserTextChange;
@property(nonatomic, readonly, copy, nullable) NSArray *rangesForUserCharacterAttributeChange;
@property(nonatomic, readonly, copy, nullable) NSArray *rangesForUserParagraphAttributeChange;

@property(nonatomic, getter=isIncrementalSearchingEnabled) BOOL incrementalSearchingEnabled;
@property(nonatomic) BOOL usesFindBar;
@property(nonatomic) BOOL usesInspectorBar;
- (void) performFindPanelAction: (id) sender;
// With usesFindBar the sender's tag is an NSTextFinderAction and the find bar of the enclosing scroll view is used;
// without it the find panel.
- (void) performTextFinderAction: (nullable id) sender;

// The NSTextFinderClient methods that NSText does not already have.
@property(nonatomic, readonly) NSRange firstSelectedRange;
@property(nonatomic, readonly) BOOL allowsMultipleSelection;
- (NSView *) contentViewAtIndex: (NSUInteger) index effectiveCharacterRange: (nullable NSRangePointer) outRange;
- (NSArray<NSValue *> *) rectsForCharacterRange: (NSRange) range;
- (BOOL) shouldReplaceCharactersInRanges: (NSArray<NSValue *> *) ranges withStrings: (NSArray<NSString *> *) strings;
- (void) didReplaceCharacters;

- (void) setLayoutOrientation:(NSTextLayoutOrientation)orientation;

@property(nonatomic, getter=isGrammarCheckingEnabled) BOOL grammarCheckingEnabled;
@property(nonatomic, getter=isAutomaticQuoteSubstitutionEnabled) BOOL automaticQuoteSubstitutionEnabled;
@property(nonatomic, getter=isAutomaticDashSubstitutionEnabled) BOOL automaticDashSubstitutionEnabled;
@property(nonatomic, getter=isAutomaticLinkDetectionEnabled) BOOL automaticLinkDetectionEnabled;
@property(nonatomic, getter=isAutomaticDataDetectionEnabled) BOOL automaticDataDetectionEnabled;
@property(nonatomic, getter=isAutomaticTextReplacementEnabled) BOOL automaticTextReplacementEnabled;

// An NSTextView wrapped in a configured, vertically-scrolling NSScrollView (10.14)
+ (NSScrollView *) scrollableTextView;
// A text view configured as a field editor (10.14)
+ (instancetype) fieldEditor;
// Text views for document contents, rich and plain, in a scroll view (10.14)
+ (NSScrollView *) scrollableDocumentContentTextView;
+ (NSScrollView *) scrollablePlainDocumentContentTextView;

@end

@protocol NSTextViewDelegate <NSTextDelegate>
@optional
- (BOOL) textView: (NSTextView *) textView clickedOnLink: (id) link atIndex: (NSUInteger) charIndex;
- (void) textView: (NSTextView *) textView
        clickedOnCell: (id<NSTextAttachmentCell>) cell
               inRect: (NSRect) cellFrame
              atIndex: (NSUInteger) charIndex;
- (void) textView: (NSTextView *) textView
        doubleClickedOnCell: (id<NSTextAttachmentCell>) cell
                     inRect: (NSRect) cellFrame
                    atIndex: (NSUInteger) charIndex;
- (void) textView: (NSTextView *) view
        draggedCell: (id<NSTextAttachmentCell>) cell
             inRect: (NSRect) rect
              event: (NSEvent *) event
            atIndex: (NSUInteger) charIndex;
- (NSArray *) textView: (NSTextView *) view
        writablePasteboardTypesForCell: (id<NSTextAttachmentCell>) cell
                               atIndex: (NSUInteger) charIndex;
- (BOOL) textView: (NSTextView *) view
          writeCell: (id<NSTextAttachmentCell>) cell
            atIndex: (NSUInteger) charIndex
       toPasteboard: (NSPasteboard *) pboard
               type: (NSString *) type;
- (NSRange) textView: (NSTextView *) textView
        willChangeSelectionFromCharacterRange: (NSRange) oldSelectedCharRange
                             toCharacterRange: (NSRange) newSelectedCharRange;
- (NSArray *) textView: (NSTextView *) textView
        willChangeSelectionFromCharacterRanges: (NSArray *) oldSelectedCharRanges
                             toCharacterRanges: (NSArray *) newSelectedCharRanges;
- (BOOL) textView: (NSTextView *) textView
        shouldChangeTextInRanges: (NSArray *) affectedRanges
               replacementStrings: (nullable NSArray *) replacementStrings;
- (NSDictionary *) textView: (NSTextView *) textView
        shouldChangeTypingAttributes: (NSDictionary *) oldTypingAttributes
                        toAttributes: (NSDictionary *) newTypingAttributes;
- (void) textViewDidChangeSelection: (NSNotification *) notification;
- (void) textViewDidChangeTypingAttributes: (NSNotification *) notification;
- (nullable NSString *) textView: (NSTextView *) textView
                willDisplayToolTip: (NSString *) tooltip
              forCharacterAtIndex: (NSUInteger) characterIndex;
- (NSArray *) textView: (NSTextView *) textView
                completions: (NSArray *) words
        forPartialWordRange: (NSRange) charRange
        indexOfSelectedItem: (nullable NSInteger *) index;
- (BOOL) textView: (NSTextView *) textView
        shouldChangeTextInRange: (NSRange) affectedCharRange
              replacementString: (nullable NSString *) replacementString;
- (BOOL) textView: (NSTextView *) textView doCommandBySelector: (SEL) commandSelector;
- (NSInteger) textView: (NSTextView *) textView
        shouldSetSpellingState: (NSInteger) value
                         range: (NSRange) affectedCharRange;
- (nullable NSMenu *) textView: (NSTextView *) view
                          menu: (NSMenu *) menu
                      forEvent: (NSEvent *) event
                       atIndex: (NSUInteger) charIndex;
- (NSDictionary *) textView: (NSTextView *) view
        willCheckTextInRange: (NSRange) range
                     options: (NSDictionary *) options
                       types: (NSTextCheckingTypes *) checkingTypes;
- (NSArray *) textView: (NSTextView *) view
        didCheckTextInRange: (NSRange) range
                      types: (NSTextCheckingTypes) checkingTypes
                    options: (NSDictionary *) options
                    results: (NSArray *) results
                orthography: (NSOrthography *) orthography
                  wordCount: (NSInteger) wordCount;
- (nullable NSURL *) textView: (NSTextView *) textView
        URLForContentsOfTextAttachment: (NSTextAttachment *) textAttachment
                               atIndex: (NSUInteger) charIndex;
- (nullable NSSharingServicePicker *) textView: (NSTextView *) textView
                  willShowSharingServicePicker: (NSSharingServicePicker *) servicePicker
                                      forItems: (NSArray *) items;
- (nullable NSUndoManager *) undoManagerForTextView: (NSTextView *) view;
// Candidate callbacks apply when the system has a candidate list.
- (NSArray *) textView: (NSTextView *) textView
        shouldUpdateTouchBarItemIdentifiers: (NSArray *) identifiers;
- (nullable NSArray *) textView: (NSTextView *) textView
                candidatesForSelectedRange: (NSRange) selectedRange;
- (NSArray *) textView: (NSTextView *) textView
                candidates: (NSArray *) candidates
          forSelectedRange: (NSRange) selectedRange;
- (BOOL) textView: (NSTextView *) textView shouldSelectCandidateAtIndex: (NSUInteger) index;
// The forms that predate the character index.
- (BOOL) textView: (NSTextView *) textView clickedOnLink: (id) link;
- (void) textView: (NSTextView *) textView clickedOnCell: (id<NSTextAttachmentCell>) cell inRect: (NSRect) cellFrame;
- (void) textView: (NSTextView *) textView doubleClickedOnCell: (id<NSTextAttachmentCell>) cell inRect: (NSRect) cellFrame;
- (void) textView: (NSTextView *) view draggedCell: (id<NSTextAttachmentCell>) cell inRect: (NSRect) rect event: (NSEvent *) event;
@end

NS_ASSUME_NONNULL_END

@interface NSTextView (NSTextViewLayoutOrientationAndHighlights)
@property(nullable, nonatomic, copy) NSDictionary<NSAttributedStringKey, id> *textHighlightAttributes API_AVAILABLE(macos(15.0));
- (void) highlight: (nullable id) sender API_AVAILABLE(macos(15.0));
- (void) drawTextHighlightBackgroundForTextRange: (NSTextRange *) range
                                           origin: (NSPoint) origin API_AVAILABLE(macos(15.0));

- (void) toggleBaseWritingDirection: (nullable id) sender;
// Private AppKit: the Highlight menu items AppKit adds to text menus. None here.
+ (NSArray *) _textHighlightMenuItems;
// Stored only: there's no dark appearance.
@property BOOL usesAdaptiveColorMappingForDarkAppearance;
// Switches between horizontal and vertical layout.
- (void) changeLayoutOrientation: (id) sender;
@end

@class NSPasteboard;

@interface NSTextView (NSFindIndicatorAndPasteboard)
- (void) showFindIndicatorForRange: (NSRange) range;
- (void) orderFrontLinkPanel: (id) sender;
- (BOOL) readSelectionFromPasteboard: (NSPasteboard *) pasteboard type: (NSString *) type;
@end


@interface NSTextView (NSPasteboard)
@property(nonatomic, readonly, copy) NSArray *readablePasteboardTypes;
- (NSString *) preferredPasteboardTypeFromArray: (NSArray *) availableTypes
                     restrictedToTypesFromArray: (NSArray *) allowedTypes;
- (BOOL) readSelectionFromPasteboard: (NSPasteboard *) pasteboard;
+ (void) registerForServices;
- (id) validRequestorForSendType: (NSString *) sendType returnType: (NSString *) returnType;
- (void) pasteAsPlainText: (id) sender;
- (void) pasteAsRichText: (id) sender;
@end

@interface NSTextView (NSDragging)
@property(nonatomic, readonly, copy) NSArray *acceptableDragTypes;
@end
