/*
 This file is part of Darling.

 Copyright (C) 2027 Lubos Dolezel

 Darling is free software: you can redistribute it and/or modify
 it under the terms of the GNU General Public License as published by
 the Free Software Foundation, either version 3 of the License, or
 (at your option) any later version.

 Darling is distributed in the hope that it will be useful,
 but WITHOUT ANY WARRANTY; without even the implied warranty of
 MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 GNU General Public License for more details.

 You should have received a copy of the GNU General Public License
 along with Darling.  If not, see <http://www.gnu.org/licenses/>.
*/

#import <AppKit/AppKit.h>
#include <stdio.h>

struct SelectorCase {
    const char *className;
    const char *selector;
    BOOL isClassMethod;
    BOOL expected; // NO for those that only programs implement
};

static const struct SelectorCase inventory[] = {
    {"NSButton", "activeCompressionOptions", NO, YES},
    {"NSButton", "compressWithPrioritizedCompressionOptions:", NO, YES},
    {"NSButton", "maxAcceleratorLevel", NO, YES},
    {"NSButton", "minimumSizeWithPrioritizedCompressionOptions:", NO, YES},
    {"NSButton", "setMaxAcceleratorLevel:", NO, YES},
    {"NSButtonCell", "alternateMnemonic", NO, YES},
    {"NSButtonCell", "alternateMnemonicLocation", NO, YES},
    {"NSButtonCell", "setAlternateMnemonicLocation:", NO, YES},
    {"NSButtonCell", "setAlternateTitleWithMnemonic:", NO, YES},
    {"NSButtonCell", "setTitleWithMnemonic:", NO, YES},
    {"NSCell", "_bulletStringForString:bulletCharacter:", YES, YES},
    {"NSCell", "acceptsFirstResponder", NO, YES},
    {"NSCell", "calcDrawInfo:", NO, YES},
    {"NSCell", "compare:", NO, YES},
    {"NSCell", "draggingImageComponentsWithFrame:inView:", NO, YES},
    {"NSCell", "drawWithExpansionFrame:inView:", NO, YES},
    {"NSCell", "expansionFrameWithFrame:inView:", NO, YES},
    {"NSCell", "fieldEditorForView:", NO, YES},
    {"NSCell", "getPeriodicDelay:interval:", NO, YES},
    {"NSCell", "highlightColorWithFrame:inView:", NO, YES},
    {"NSCell", "hitTestForEvent:inRect:ofView:", NO, YES},
    {"NSCell", "importsGraphics", NO, YES},
    {"NSCell", "isEntryAcceptable:", NO, YES},
    {"NSCell", "isOpaque", NO, YES},
    {"NSCell", "keyEquivalent", NO, YES},
    {"NSCell", "mnemonic", NO, YES},
    {"NSCell", "mnemonicLocation", NO, YES},
    {"NSCell", "mouseDownFlags", NO, YES},
    {"NSCell", "performClick:", NO, YES},
    {"NSCell", "setImportsGraphics:", NO, YES},
    {"NSCell", "setMnemonicLocation:", NO, YES},
    {"NSCell", "setTitleWithMnemonic:", NO, YES},
    {"NSCell", "wantsNotificationForMarkedText", NO, YES},
    {"NSControl", "drawWithExpansionFrame:inView:", NO, YES},
    {"NSControl", "editWithFrame:editor:delegate:event:", NO, YES},
    {"NSControl", "endEditing:", NO, YES},
    {"NSControl", "expansionFrameWithFrame:", NO, YES},
    {"NSControl", "selectWithFrame:editor:delegate:start:length:", NO, YES},
    {"NSImageView", "addSymbolEffect:", NO, YES},
    {"NSImageView", "addSymbolEffect:options:", NO, YES},
    {"NSImageView", "addSymbolEffect:options:animated:", NO, YES},
    {"NSImageView", "removeAllSymbolEffects", NO, YES},
    {"NSImageView", "removeAllSymbolEffectsWithOptions:", NO, YES},
    {"NSImageView", "removeAllSymbolEffectsWithOptions:animated:", NO, YES},
    {"NSImageView", "removeSymbolEffectOfType:", NO, YES},
    {"NSImageView", "removeSymbolEffectOfType:options:", NO, YES},
    {"NSImageView", "removeSymbolEffectOfType:options:animated:", NO, YES},
    {"NSImageView", "setSymbolImage:withContentTransition:", NO, YES},
    {"NSImageView", "setSymbolImage:withContentTransition:options:", NO, YES},
    {"NSLayoutAnchor", "constraintsAffectingLayout", NO, YES},
    {"NSLayoutAnchor", "hasAmbiguousLayout", NO, YES},
    {"NSLayoutGuide", "constraintsAffectingLayoutForOrientation:", NO, YES},
    {"NSLayoutGuide", "hasAmbiguousLayout", NO, YES},
    {"NSResponder", "allowedClassesForRestorableStateKeyPath:", YES, YES},
    {"NSResponder", "changeModeWithEvent:", NO, YES},
    {"NSResponder", "contextMenuKeyDown:", NO, YES},
    {"NSResponder", "flushBufferedKeyEvents", NO, YES},
    {"NSResponder", "helpRequested:", NO, YES},
    {"NSResponder", "mouseCancelled:", NO, YES},
    {"NSResponder", "newWindowForTab:", NO, NO},
    {"NSResponder", "performMnemonic:", NO, YES},
    {"NSResponder", "performTextFinderAction:", NO, NO},
    {"NSResponder", "quickLookWithEvent:", NO, YES},
    {"NSResponder", "shouldBeTreatedAsInkEvent:", NO, YES},
    {"NSResponder", "showContextHelp:", NO, YES},
    {"NSResponder", "showWritingTools:", NO, NO},
    {"NSResponder", "smartMagnifyWithEvent:", NO, YES},
    {"NSResponder", "validateProposedFirstResponder:forEvent:", NO, YES},
    {"NSResponder", "wantsForwardedScrollEventsForAxis:", NO, YES},
    {"NSResponder", "wantsScrollEventsForSwipeTrackingOnAxis:", NO, YES},
    {"NSScroller", "isCompatibleWithOverlayScrollers", YES, YES},
    {"NSScroller", "scrollerWidthForControlSize:", YES, YES},
    {"NSSplitView", "isPaneSplitter", NO, YES},
    {"NSSplitView", "setIsPaneSplitter:", NO, YES},
    {"NSSplitViewController", "minimumThicknessForInlineSidebars", NO, YES},
    {"NSSplitViewController", "setMinimumThicknessForInlineSidebars:", NO, YES},
    {"NSSplitViewController", "splitView:shouldCollapseSubview:forDoubleClickOnDividerAtIndex:", NO, YES},
    {"NSSplitViewController", "toggleInspector:", NO, YES},
    {"NSSplitViewController", "validateUserInterfaceItem:", NO, YES},
    {"NSSplitViewItem", "automaticMaximumThickness", NO, YES},
    {"NSSplitViewItem", "canCollapseFromWindowResize", NO, YES},
    {"NSSplitViewItem", "preferredThicknessFraction", NO, YES},
    {"NSSplitViewItem", "setAutomaticMaximumThickness:", NO, YES},
    {"NSSplitViewItem", "setCanCollapseFromWindowResize:", NO, YES},
    {"NSSplitViewItem", "setPreferredThicknessFraction:", NO, YES},
    {"NSSplitViewItemAccessoryViewController", "preferredScrollEdgeEffectStyle", NO, YES},
    {"NSSplitViewItemAccessoryViewController", "setPreferredScrollEdgeEffectStyle:", NO, YES},
    {"NSStackView", "hasEqualSpacing", NO, YES},
    {"NSStackView", "setHasEqualSpacing:", NO, YES},
    {"NSTabView", "controlTint", NO, YES},
    {"NSTabView", "selectNextTabViewItem:", NO, YES},
    {"NSTabView", "selectPreviousTabViewItem:", NO, YES},
    {"NSTabView", "setControlTint:", NO, YES},
    {"NSTabView", "setTabViewItems:", NO, YES},
    {"NSTextField", "importsGraphics", NO, YES},
    {"NSTextField", "lineBreakStrategy", NO, YES},
    {"NSTextField", "placeholderAttributedStrings", NO, YES},
    {"NSTextField", "placeholderStrings", NO, YES},
    {"NSTextField", "resolvesNaturalAlignmentWithBaseWritingDirection", NO, YES},
    {"NSTextField", "setImportsGraphics:", NO, YES},
    {"NSTextField", "setLineBreakStrategy:", NO, YES},
    {"NSTextField", "setPlaceholderAttributedStrings:", NO, YES},
    {"NSTextField", "setPlaceholderStrings:", NO, YES},
    {"NSTextField", "setResolvesNaturalAlignmentWithBaseWritingDirection:", NO, YES},
    {"NSView", "candidateListTouchBarItem", NO, YES},
    {"NSView", "constraintsAffectingLayoutForOrientation:", NO, YES},
    {"NSView", "edgeInsetsForLayoutRegion:", NO, YES},
    {"NSView", "exerciseAmbiguityInLayout", NO, YES},
    {"NSView", "hasAmbiguousLayout", NO, YES},
    {"NSView", "isHorizontalContentSizeConstraintActive", NO, YES},
    {"NSView", "isVerticalContentSizeConstraintActive", NO, YES},
    {"NSView", "layoutGuideForLayoutRegion:", NO, YES},
    {"NSView", "layoutMarginsGuide", NO, YES},
    {"NSView", "pressureConfiguration", NO, YES},
    {"NSView", "rectForLayoutRegion:", NO, YES},
    {"NSView", "rulerView:didAddMarker:", NO, NO},
    {"NSView", "rulerView:didMoveMarker:", NO, NO},
    {"NSView", "rulerView:didRemoveMarker:", NO, NO},
    {"NSView", "rulerView:handleMouseDown:", NO, NO},
    {"NSView", "rulerView:locationForPoint:", NO, NO},
    {"NSView", "rulerView:pointForLocation:", NO, NO},
    {"NSView", "rulerView:shouldAddMarker:", NO, NO},
    {"NSView", "rulerView:shouldMoveMarker:", NO, NO},
    {"NSView", "rulerView:shouldRemoveMarker:", NO, NO},
    {"NSView", "rulerView:willAddMarker:atLocation:", NO, NO},
    {"NSView", "rulerView:willMoveMarker:toLocation:", NO, NO},
    {"NSView", "rulerView:willSetClientView:", NO, NO},
    {"NSView", "setHorizontalContentSizeConstraintActive:", NO, YES},
    {"NSView", "setPressureConfiguration:", NO, YES},
    {"NSView", "setVerticalContentSizeConstraintActive:", NO, YES},
    {"NSViewController", "extensionContext", NO, YES},
    {"NSViewController", "preferredContentSizeDidChangeForViewController:", NO, YES},
    {"NSViewController", "preferredMaximumSize", NO, YES},
    {"NSViewController", "preferredMinimumSize", NO, YES},
    {"NSViewController", "preferredScreenOrigin", NO, YES},
    {"NSViewController", "presentViewController:asPopoverRelativeToRect:ofView:preferredEdge:behavior:hasFullSizeContent:", NO, YES},
    {"NSViewController", "setPreferredScreenOrigin:", NO, YES},
    {"NSViewController", "setSourceItemView:", NO, YES},
    {"NSViewController", "sourceItemView", NO, YES},
    {"NSViewController", "viewIfLoaded", NO, YES},
    {"NSViewController", "viewWillTransitionToSize:", NO, YES},
    {"NSVisualEffectView", "interiorBackgroundStyle", NO, YES},
    {"NSWindow", "beginDraggingSessionWithItems:event:source:", NO, YES},
    {"NSWindow", "handleCloseScriptCommand:", NO, YES},
    {"NSWindow", "handlePrintScriptCommand:", NO, YES},
    {"NSWindow", "handleSaveScriptCommand:", NO, YES},
    {"NSWindow", "hasActiveWindowSharingSession", NO, YES},
    {"NSWindow", "isFloatingPanel", NO, YES},
    {"NSWindow", "isModalPanel", NO, YES},
    {"NSWindow", "isZoomable", NO, YES},
#if __BLOCKS__
    {"NSWindow", "requestSharingOfWindow:completionHandler:", NO, YES},
    {"NSWindow", "requestSharingOfWindowUsingPreview:title:completionHandler:", NO, YES},
#endif
    {"NSWindow", "setIsZoomed:", NO, YES},
    {"NSWindow", "setOrderedIndex:", NO, YES},
    {"NSWindow", "setTitlebarAccessoryViewControllers:", NO, NO},
#if __BLOCKS__
    {"NSWindow", "transferWindowSharingToWindow:completionHandler:", NO, YES},
#endif
    {"NSWindow", "visualizeConstraints:", NO, YES},
    {"NSWindowController", "dismissController:", NO, YES},
    {"NSWindowController", "previewRepresentableActivityItems", NO, YES},
    {"NSWindowController", "setPreviewRepresentableActivityItems:", NO, YES},
};

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    unsigned failures = 0;
    [NSApplication sharedApplication];
    Class previous = Nil;
    id object = nil;
    for (size_t i = 0; i < sizeof(inventory) / sizeof(*inventory); ++i) {
        const struct SelectorCase *entry = &inventory[i];
        Class cls = NSClassFromString([NSString stringWithUTF8String: entry->className]);
        SEL selector = NSSelectorFromString([NSString stringWithUTF8String: entry->selector]);
        if (previous != cls) {
            [object release];
            previous = cls;
            if (cls == [NSWindow class]) {
                NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 100, 100)
                        styleMask: NSWindowStyleMaskTitled backing: NSBackingStoreBuffered defer: YES];
                [window setReleasedWhenClosed: NO];
                object = window;
            } else {
                object = [[cls alloc] init];
            }
        }
        BOOL responds = entry->isClassMethod ? [cls respondsToSelector: selector] : [object respondsToSelector: selector];
        if (responds != entry->expected) {
            printf("%s %c[%s %s]\n", responds ? "Unexpected" : "Missing", entry->isClassMethod ? '+' : '-', entry->className, entry->selector);
            ++failures;
        }
    }
    [object release];
    puts(failures ? "FAIL AppKit selector coverage" : "PASS AppKit selector coverage");
    [pool drain];
    return failures != 0;
}
