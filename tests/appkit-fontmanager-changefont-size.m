/*
Guest test: -[NSFontManager modifyFont:] with NSSizeUpFontAction / NSSizeDownFontAction
(Bigger / Smaller) and trait actions against NSTextView -changeFont:.

Verifies that NSFontManager does not double-convert _selectedFont when -sendAction
updates the selected font via -[NSTextView updateFontPanel], that plain-text
NSTextView -changeFont: updates the font panel without double-converting
typingAttributes or _selectedFont, that non-editable views and no-op conversions
do not mutate or record undo, and that _udpdateSelectedFont still runs when a
target does not update the font panel.
*/
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures = 0;

static void expect(BOOL pass, const char *name) {
    fprintf(stderr, "%s %s\n", pass ? "PASS" : "FAIL", name);
    if (!pass)
        failures++;
}

@interface PassiveFontTarget : NSObject
- (void) changeFont: (id) sender;
@end

@implementation PassiveFontTarget
- (void) changeFont: (id) sender {
    (void) sender;
}
@end

@interface ChangeFontUndoDelegate : NSObject {
    NSUndoManager *_undoManager;
    BOOL _allowChange;
    NSUInteger _didChangeCount;
}
- (NSUndoManager *) undoManager;
- (void) setAllowChange: (BOOL) allow;
- (NSUInteger) didChangeCount;
@end

@implementation ChangeFontUndoDelegate
- (id) init {
    if ((self = [super init])) {
        _undoManager = [[NSUndoManager alloc] init];
        [_undoManager setGroupsByEvent: NO];
        _allowChange = YES;
    }
    return self;
}
- (void) dealloc {
    [_undoManager release];
    [super dealloc];
}
- (NSUndoManager *) undoManager {
    return _undoManager;
}
- (NSUndoManager *) undoManagerForTextView: (NSTextView *) textView {
    (void) textView;
    return _undoManager;
}
- (void) setAllowChange: (BOOL) allow {
    _allowChange = allow;
}
- (NSUInteger) didChangeCount {
    return _didChangeCount;
}
- (BOOL) textView: (NSTextView *) textView shouldChangeTextInRange: (NSRange) affectedCharRange replacementString: (NSString *) replacementString {
    (void) textView;
    (void) affectedCharRange;
    (void) replacementString;
    return _allowChange;
}
- (void) textDidChange: (NSNotification *) notification {
    (void) notification;
    _didChangeCount++;
}
@end

static NSMenuItem *makeMenuItem(SEL action, NSInteger tag) {
    NSMenuItem *item = [[[NSMenuItem alloc] initWithTitle: @"FontAction"
                                                   action: action
                                            keyEquivalent: @""] autorelease];
    [item setTag: tag];
    return item;
}

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];

    NSFontManager *fm = [NSFontManager sharedFontManager];
    NSFont *helv12 = [NSFont fontWithName: @"Helvetica" size: 12];
    NSFont *helv20 = [NSFont fontWithName: @"Helvetica" size: 20];
    NSMenuItem *upItem = makeMenuItem(@selector(modifyFont:), NSSizeUpFontAction);
    NSMenuItem *downItem = makeMenuItem(@selector(modifyFont:), NSSizeDownFontAction);
    NSMenuItem *boldItem = makeMenuItem(@selector(addFontTrait:), NSBoldFontMask);
    NSMenuItem *unboldItem = makeMenuItem(@selector(removeFontTrait:), NSBoldFontMask);

    // 1. Plain-text NSTextView: pre-load fm with a stale font (20pt, isMultiple=YES) to prove
    //    updateFontPanel runs and neither typingAttributes nor _selectedFont double-converts.
    NSTextView *plain = [[[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, 200, 100)] autorelease];
    ChangeFontUndoDelegate *plainDelegate = [[[ChangeFontUndoDelegate alloc] init] autorelease];
    [plain setDelegate: plainDelegate];
    [plain setRichText: NO];
    [plain setEditable: YES];
    [plain setUsesFontPanel: YES];
    [plain setString: @"hello"];
    [plain setFont: helv12];
    [plain setSelectedRange: NSMakeRange(0, 5)];
    [fm setTarget: plain];
    [fm setSelectedFont: helv20 isMultiple: YES];

    [fm modifyFont: upItem];
    NSFont *plainTypingUp = [[plain typingAttributes] objectForKey: NSFontAttributeName];
    expect([[plain font] pointSize] == 13, "plain textView font steps 12 -> 13");
    expect([plainTypingUp pointSize] == 13, "plain typingAttributes font steps 12 -> 13 (no double convert)");
    expect([[fm selectedFont] pointSize] == 13 && ![fm isMultiple],
           "plain NSFontManager selectedFont syncs to 13, isMultiple=NO");
    expect([plainDelegate didChangeCount] == 1, "plain changeFont: posts didChangeText");
    [plain setDelegate: nil];

    [fm modifyFont: downItem];
    NSFont *plainTypingDown = [[plain typingAttributes] objectForKey: NSFontAttributeName];
    expect([[plain font] pointSize] == 12, "plain textView font steps 13 -> 12");
    expect([plainTypingDown pointSize] == 12, "plain typingAttributes font steps 13 -> 12");
    expect([[fm selectedFont] pointSize] == 12, "plain NSFontManager selectedFont steps 13 -> 12");

    // Non-editable plain-text view must not mutate and must keep fm synced to 12pt.
    [plain setEditable: NO];
    [fm modifyFont: upItem];
    expect([[plain font] pointSize] == 12, "non-editable plain textView font stays 12");
    expect([[fm selectedFont] pointSize] == 12, "non-editable plain textView keeps fm selectedFont at 12");

    // 2. Rich-text NSTextView with selection: updateFontPanel runs, and NSFontManager does not double-convert.
    NSTextView *rich = [[[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, 200, 100)] autorelease];
    [rich setRichText: YES];
    [rich setEditable: YES];
    [rich setUsesFontPanel: YES];
    NSDictionary *attrs12 = [NSDictionary dictionaryWithObject: helv12 forKey: NSFontAttributeName];
    NSAttributedString *richText = [[[NSAttributedString alloc] initWithString: @"hello" attributes: attrs12] autorelease];
    [[rich textStorage] setAttributedString: richText];
    [rich setTypingAttributes: attrs12];
    [rich setSelectedRange: NSMakeRange(0, 5)];
    [fm setTarget: rich];
    [fm setSelectedFont: helv12 isMultiple: NO];

    [fm modifyFont: upItem];
    NSFont *richRunUp = [[rich textStorage] attribute: NSFontAttributeName atIndex: 0 effectiveRange: NULL];
    NSFont *richTypingUp = [[rich typingAttributes] objectForKey: NSFontAttributeName];
    expect([richRunUp pointSize] == 13, "rich selection run steps 12 -> 13");
    expect([richTypingUp pointSize] == 13, "rich typingAttributes steps 12 -> 13");
    expect([[fm selectedFont] pointSize] == 13, "rich NSFontManager selectedFont steps 12 -> 13");

    [fm modifyFont: downItem];
    NSFont *richRunDown = [[rich textStorage] attribute: NSFontAttributeName atIndex: 0 effectiveRange: NULL];
    expect([richRunDown pointSize] == 12, "rich selection run steps 13 -> 12");
    expect([[fm selectedFont] pointSize] == 12, "rich NSFontManager selectedFont steps 13 -> 12");

    // addFontTrait: / removeFontTrait: also use _sendActionAndUpdateSelectedFont (pre-load stale 20pt).
    [fm setSelectedFont: helv20 isMultiple: YES];
    [fm addFontTrait: boldItem];
    NSFont *richBold = [[rich textStorage] attribute: NSFontAttributeName atIndex: 0 effectiveRange: NULL];
    expect(([fm traitsOfFont: richBold] & NSBoldFontMask) != 0, "addFontTrait: bolds selection");
    expect(([fm traitsOfFont: [fm selectedFont]] & NSBoldFontMask) != 0 && [[fm selectedFont] pointSize] == 12 && ![fm isMultiple],
           "addFontTrait: syncs fm selectedFont to 12pt bold");
    [fm setSelectedFont: helv20 isMultiple: YES];
    [fm removeFontTrait: unboldItem];
    NSFont *richUnbold = [[rich textStorage] attribute: NSFontAttributeName atIndex: 0 effectiveRange: NULL];
    expect(([fm traitsOfFont: richUnbold] & NSBoldFontMask) == 0, "removeFontTrait: unbolds selection");
    expect(([fm traitsOfFont: [fm selectedFont]] & NSBoldFontMask) == 0 && [[fm selectedFont] pointSize] == 12 && ![fm isMultiple],
           "removeFontTrait: syncs fm selectedFont to 12pt unbold");

    // 3. Rich-text NSTextView with caret (length == 0): typingAttributes and selectedFont both step once.
    [rich setSelectedRange: NSMakeRange(5, 0)];
    [rich setTypingAttributes: attrs12];
    [fm setSelectedFont: helv12 isMultiple: NO];
    [fm modifyFont: upItem];
    NSFont *caretTypingUp = [[rich typingAttributes] objectForKey: NSFontAttributeName];
    expect([caretTypingUp pointSize] == 13, "rich caret typingAttributes steps 12 -> 13");
    expect([[fm selectedFont] pointSize] == 13, "rich caret NSFontManager selectedFont steps 12 -> 13");

    // 4. Rich-text NSTextView with mixed-size selection: each run steps once and isMultiple is preserved.
    NSMutableAttributedString *mixed = [[[NSMutableAttributedString alloc] initWithString: @"aaa bbb"
                                                                               attributes: attrs12] autorelease];
    [mixed addAttribute: NSFontAttributeName value: helv20 range: NSMakeRange(4, 3)];
    [[rich textStorage] setAttributedString: mixed];
    [rich setSelectedRange: NSMakeRange(0, 7)];
    [fm setSelectedFont: helv12 isMultiple: YES];
    [fm modifyFont: upItem];
    NSFont *mixedFirst = [[rich textStorage] attribute: NSFontAttributeName atIndex: 0 effectiveRange: NULL];
    NSFont *mixedSecond = [[rich textStorage] attribute: NSFontAttributeName atIndex: 6 effectiveRange: NULL];
    expect([mixedFirst pointSize] == 13 && [mixedSecond pointSize] == 21, "mixed runs step 12->13 and 20->21");
    expect([[fm selectedFont] pointSize] == 13 && [fm isMultiple], "mixed selection updates font panel with isMultiple=YES");

    // 5. No-op conversion (1pt SizeDown) must not record undo.
    NSFont *helv1 = [NSFont fontWithName: @"Helvetica" size: 1];
    NSDictionary *attrs1 = [NSDictionary dictionaryWithObject: helv1 forKey: NSFontAttributeName];
    NSAttributedString *onePt = [[[NSAttributedString alloc] initWithString: @"x" attributes: attrs1] autorelease];
    [[rich textStorage] setAttributedString: onePt];
    ChangeFontUndoDelegate *undoDelegate = [[[ChangeFontUndoDelegate alloc] init] autorelease];
    [rich setDelegate: undoDelegate];
    [rich setAllowsUndo: YES];
    [rich setSelectedRange: NSMakeRange(0, 1)];
    [fm setSelectedFont: helv1 isMultiple: NO];
    [[undoDelegate undoManager] beginUndoGrouping];
    [fm modifyFont: downItem];
    [[undoDelegate undoManager] endUndoGrouping];
    expect(![[undoDelegate undoManager] canUndo], "1pt SizeDown no-op records no undo");

    // Delegate veto must leave both text and fm.selectedFont unchanged.
    [rich setAllowsUndo: NO];
    [[rich textStorage] setAttributedString: richText];
    [rich setSelectedRange: NSMakeRange(0, 5)];
    [fm setSelectedFont: helv12 isMultiple: NO];
    [undoDelegate setAllowChange: NO];
    [fm modifyFont: upItem];
    NSFont *vetoRun = [[rich textStorage] attribute: NSFontAttributeName atIndex: 0 effectiveRange: NULL];
    expect([vetoRun pointSize] == 12 && [[fm selectedFont] pointSize] == 12,
           "delegate veto leaves rich run and fm selectedFont at 12");
    [rich setDelegate: nil];

    // 6. Passive target that does not call setSelectedFont:isMultiple: still updates via _udpdateSelectedFont.
    PassiveFontTarget *passive = [[[PassiveFontTarget alloc] init] autorelease];
    [fm setTarget: passive];
    [fm setSelectedFont: helv12 isMultiple: NO];
    [fm modifyFont: upItem];
    expect([[fm selectedFont] pointSize] == 13, "passive target still updates NSFontManager selectedFont 12 -> 13");

    fprintf(stderr, "RESULT failures=%d\n", failures);
    [pool release];
    return failures ? 1 : 0;
}
