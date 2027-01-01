// Copyright (C) 2027 Lubos Dolezel
//
// The methods of the text system that programs send are there.

#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static const struct {
    const char *className;
    const char *selector;
    BOOL classMethod;
} inventory[] = {
    {"NSATSTypesetter", "sharedTypesetter", YES},
    {"NSATSTypesetter", "lineFragmentRectForProposedRect:remainingRect:", NO},
    {"NSAttributedString", "initWithAttributedString:", NO},
    {"NSAttributedString", "initWithString:attributes:", NO},
    {"NSFont", "fontWithDescriptor:textTransform:", YES},
    {"NSFont", "systemFontOfSize:weight:width:", YES},
    {"NSFont", "advancementForCGGlyph:", NO},
    {"NSFont", "boundingRectForCGGlyph:", NO},
    {"NSFont", "getAdvancements:forCGGlyphs:count:", NO},
    {"NSFont", "getBoundingRects:forCGGlyphs:count:", NO},
    {"NSFont", "isVertical", NO},
    {"NSFont", "verticalFont", NO},
    {"NSFontAssetRequest", "downloadFontAssetsWithCompletionHandler:", NO},
    {"NSFontAssetRequest", "downloadedFontDescriptors", NO},
    {"NSFontAssetRequest", "initWithFontDescriptors:options:", NO},
    {"NSFontAssetRequest", "progress", NO},
    {"NSFontDescriptor", "postscriptName", NO},
    {"NSFontDescriptor", "requiresFontAssetRequest", NO},
    {"NSFontManager", "convertFontTraits:", NO},
    {"NSFontManager", "removeFontDescriptor:fromCollection:", NO},
    {"NSGlyphInfo", "glyphInfoWithCGGlyph:forFont:baseString:", YES},
    {"NSGlyphInfo", "baseString", NO},
    {"NSGlyphInfo", "glyphID", NO},
    {"NSLayoutManager", "boundsRectForTextBlock:atIndex:effectiveRange:", NO},
    {"NSLayoutManager", "boundsRectForTextBlock:glyphRange:", NO},
    {"NSLayoutManager", "intAttribute:forGlyphAtIndex:", NO},
    {"NSLayoutManager", "invalidateGlyphsOnLayoutInvalidationForGlyphRange:", NO},
    {"NSLayoutManager", "layoutRectForTextBlock:atIndex:effectiveRange:", NO},
    {"NSLayoutManager", "layoutRectForTextBlock:glyphRange:", NO},
    {"NSLayoutManager", "setBoundsRect:forTextBlock:glyphRange:", NO},
    {"NSLayoutManager", "setLayoutRect:forTextBlock:glyphRange:", NO},
    {"NSLayoutManager", "setLocations:startingGlyphIndexes:count:forGlyphRange:", NO},
    {"NSLayoutManager", "setTypesetterBehavior:", NO},
    {"NSLayoutManager", "showCGGlyphs:positions:count:font:matrix:attributes:inContext:", NO},
    {"NSLayoutManager", "substituteFontForFont:", NO},
    {"NSLayoutManager", "textContainerChangedTextView:", NO},
    {"NSLayoutManager", "typesetterBehavior", NO},
    {"NSMutableAttributedString", "fixAttachmentAttributeInRange:", NO},
    {"NSMutableAttributedString", "readFromData:options:documentAttributes:", NO},
    {"NSMutableAttributedString", "readFromURL:options:documentAttributes:", NO},
    {"NSMutableAttributedString", "subscriptRange:", NO},
    {"NSMutableAttributedString", "superscriptRange:", NO},
    {"NSMutableAttributedString", "unscriptRange:", NO},
    {"NSMutableAttributedString", "updateAttachmentsFromPath:", NO},
    {"NSRulerMarker", "initWithCoder:", NO},
    {"NSSpellChecker", "isAutomaticInlinePredictionEnabled", YES},
    {"NSSpellChecker", "deletesAutospaceBetweenString:andString:language:", NO},
    {"NSSpellChecker", "forgetWord:", NO},
    {"NSSpellChecker", "guessesForWord:", NO},
    {"NSSpellChecker", "languageForWordRange:inString:orthography:", NO},
    {"NSSpellChecker", "preventsAutocorrectionBeforeString:language:", NO},
    {"NSSpellChecker", "showInlinePredictionForCandidates:client:", NO},
    {"NSText", "copy:", NO},
    {"NSText", "copyFont:", NO},
    {"NSText", "cut:", NO},
    {"NSText", "isRulerVisible", NO},
    {"NSText", "paste:", NO},
    {"NSText", "pasteFont:", NO},
    {"NSText", "subscript:", NO},
    {"NSText", "superscript:", NO},
    {"NSText", "unscript:", NO},
    {"NSTextFinder", "isIncrementalSearchingEnabled", NO},
    {"NSTextTable", "boundsRectForBlock:contentRect:inRect:textContainer:characterRange:", NO},
    {"NSTextTable", "drawBackgroundForBlock:withFrame:inView:characterRange:layoutManager:", NO},
    {"NSTextTable", "rectForBlock:layoutAtPoint:inRect:textContainer:characterRange:", NO},
    {"NSTextView", "allowedWritingToolsResultOptions", NO},
    {"NSTextView", "candidateListTouchBarItem", NO},
    {"NSTextView", "dragImageForSelectionWithEvent:origin:", NO},
    {"NSTextView", "dragSelectionWithEvent:offset:slideBack:", NO},
    {"NSTextView", "drawTextHighlightBackgroundForTextRange:origin:", NO},
    {"NSTextView", "highlight:", NO},
    {"NSTextView", "inlinePredictionType", NO},
    {"NSTextView", "isWritingToolsActive", NO},
    {"NSTextView", "orderFrontSharingServicePicker:", NO},
    {"NSTextView", "quickLookPreviewableItemsInRanges:", NO},
    {"NSTextView", "setAllowedWritingToolsResultOptions:", NO},
    {"NSTextView", "setInlinePredictionType:", NO},
    {"NSTextView", "setTextHighlightAttributes:", NO},
    {"NSTextView", "startSpeaking:", NO},
    {"NSTextView", "stopSpeaking:", NO},
    {"NSTextView", "textHighlightAttributes", NO},
    {"NSTextView", "toggleBaseWritingDirection:", NO},
    {"NSTextView", "toggleQuickLookPreviewPanel:", NO},
    {"NSTextView", "updateCandidates", NO},
    {"NSTextView", "updateQuickLookPreviewPanel", NO},
    {"NSTextView", "updateTextTouchBarItems", NO},
    {"NSTextView", "updateTouchBarItemIdentifiers", NO},
    {"NSTypesetter", "layoutCharactersInRange:forLayoutManager:maximumNumberOfLineFragments:", NO},
};

static void checkSelectors(void) {
    // The initializers of a class cluster can be those of what +alloc returns.
    id value = [NSAttributedString alloc];
    for (NSUInteger i = 0; i < sizeof(inventory) / sizeof(*inventory); i++) {
        Class cls = NSClassFromString([NSString stringWithUTF8String: inventory[i].className]);
        SEL selector = NSSelectorFromString([NSString stringWithUTF8String: inventory[i].selector]);
        BOOL responds;
        if (inventory[i].classMethod)
            responds = [cls respondsToSelector: selector];
        else if (cls == [NSAttributedString class])
            responds = [value respondsToSelector: selector];
        else
            responds = [cls instancesRespondToSelector: selector];
        if (!responds) {
            fprintf(stderr, "%s does not answer %s\n", inventory[i].className, inventory[i].selector);
            failures++;
        }
    }
}

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    checkSelectors();
    [pool drain];
    if (failures == 0)
        puts("PASS");
    return failures != 0;
}
