/* Copyright (C) 2026 fr4nck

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

// Two AppKit class names that are not in the public documentation or headers and that applications look up by name
// (NSClassFromString) to test what a view or an image representation is. Without them the lookup answers nil, which applications log
// ("Class X not found.") and which, for NSToolbarItemViewer, one application repeated every 250 ms.
//
// Both classes exist on macOS with the superclasses below (NSToolbarItemViewer on macOS 26.7.3 and Mac OS X 10.14.4, NSSymbolImageRep
// on macOS 26.7.3 only; observed through the Objective-C runtime). On macOS they hold the layout of toolbar items and the rendering of
// symbol images. Darling lays out toolbar items and renders symbol images in other classes, so nothing here creates an instance and a
// test of membership answers NO for every object Darling hands out. The classes have none of the macOS methods: sending one of those
// to an instance an application made itself raises "unrecognized selector" instead of pretending to work. NSCGImageRep, the third name
// of this kind, has behaviour and is in NSCGImageRep.m.

#import <AppKit/NSButton.h>
#import <AppKit/NSImageRep.h>
#import <AppKit/NSMenu.h>
#import <AppKit/NSTableView.h>
#import <AppKit/NSTextView.h>
#import <AppKit/NSView.h>
#import <AppKit/NSVisualEffectView.h>
#import <AppKit/NSWindow.h>

@interface NSToolbarItemViewer : NSView
@end

@implementation NSToolbarItemViewer
@end

@interface NSSymbolImageRep : NSImageRep
@end

@implementation NSSymbolImageRep
@end

// Three more private AppKit classes, which an application links against as the superclasses of its own classes (they are in the
// symbol table of its binary), so without them it does not load. On macOS 26.7.3 and Mac OS X 10.14.4 (observed through the
// Objective-C runtime and on instances; identical on both except where noted):
//  - NSBrowserTableView is an NSTableView, the table of one column of a view-based NSBrowser. It has four instance variables (five on
//    10.14.4) and about 48 methods, of which -browser answers the browser through the column controller (NSBrowserColumnViewController,
//    not in Darling) and nil when there is none, also for a table put into a browser as an ordinary subview.
//  - NSTokenTextView is an NSTextView, the field editor of a token field, with no instance variables of its own; it is a field
//    editor from the start and has 23 methods (tokenizing, pasteboard types, mouse handling) and two class methods.
//  - NSTextViewCompletionWindow is an NSWindow, the window of the completion list of a text view, with four accessibility and login
//    window methods.
// Darling's NSBrowser lays out its columns in NSMatrix and NSTokenField has no such field editor, so nothing in Darling creates these
// classes. What they hold is the part that stands on its own: the real superclasses, the instance variables, the browser, the
// drop-highlight and selection-colour state of the table, the field-editor state of the token text view and the answers of the
// completion window. The other macOS methods are absent: sending one raises "unrecognized selector" instead of pretending to work.
// Test: appkit-private-class-placeholders-subclassable.

@interface NSBrowserTableView : NSTableView {
    id _columnController;   // not retained: the controller owns its tables
    BOOL _shouldSuppressDropHighlight:1;
    BOOL _usePrimaryColorForSelection:1;
}
@end

@implementation NSBrowserTableView

- (id) columnController {
    return _columnController;
}

- (void) setColumnController: (id) controller {
    _columnController = controller;
}

- (id) browser {
    return [_columnController respondsToSelector: @selector(browser)] ? [_columnController browser] : nil;
}

- (BOOL) shouldSuppressDropHighlight {
    return _shouldSuppressDropHighlight;
}

- (void) setShouldSuppressDropHighlight: (BOOL) flag {
    _shouldSuppressDropHighlight = flag;
}

- (BOOL) selectionShouldUsePrimaryColor {
    return _usePrimaryColorForSelection;
}

- (void) _setUsePrimaryColorForSelection: (BOOL) flag {
    _usePrimaryColorForSelection = flag;
}

@end

@interface NSTokenTextView : NSTextView
@end

@implementation NSTokenTextView

- (instancetype) initWithFrame: (NSRect) frame {
    if ((self = [super initWithFrame: frame]) != nil)
        [self setFieldEditor: YES];
    return self;
}

- (instancetype) initWithCoder: (NSCoder *) coder {
    if ((self = [super initWithCoder: coder]) != nil)
        [self setFieldEditor: YES];
    return self;
}

- (BOOL) acceptsFirstMouse: (NSEvent *) event {
    return NO;
}

@end

@interface NSTextViewCompletionWindow : NSWindow
@end

@implementation NSTextViewCompletionWindow

- (BOOL) accessibilityIsIgnored {
    return YES;
}

- (BOOL) accessibilityIsChildOfApp {
    return NO;
}

- (id) accessibilityParentAttribute {
    return nil;
}

- (BOOL) canBecomeVisibleWithoutLogin {
    return YES;
}

@end

// NSPopoverFrame, the private frame view of a popover: QuickLookUI's QLPreviewBackgroundView subclasses it (superclass
// NSVisualEffectView, observed in a Darling guest through the Objective-C runtime). Without the export, the cache's QuickLookUI keeps
// Apple's unregistered AppKit chain and +[QLPreviewPanel sharedPreviewPanel] raises on -initWithFrame:. A subclass behaves as
// NSVisualEffectView. Test: tests/appkit-popover-frame-placeholder.m

// The methods are those sent to it while QuickLookUI creates its preview panel (checked on macOS 26.7.3: all four are understood by
// the original, while -openGLContext is not, so it is not defined here). Darling's popover frame draws nothing, so the setters
// keep no state. GUESS: the argument types (the selectors were observed in a Darling guest, not their types).
@interface NSPopoverFrame : NSVisualEffectView
- (void) setUsesLayerMasking: (BOOL) usesLayerMasking;
- (void) setContentInset: (CGFloat) contentInset;
- (void) setAnchorEdge: (NSRectEdge) anchorEdge;
- (void) setShouldInsetForAnchor: (BOOL) shouldInsetForAnchor;
@end

@implementation NSPopoverFrame

- (void) setUsesLayerMasking: (BOOL) usesLayerMasking {
}

- (void) setContentInset: (CGFloat) contentInset {
}

- (void) setAnchorEdge: (NSRectEdge) anchorEdge {
}

- (void) setShouldInsetForAnchor: (BOOL) shouldInsetForAnchor {
}

@end

// Electron/Chromium weak-links _OBJC_CLASS_$__NSThemeWidget from AppKit.
// Observed via black-box runtime probe (07r / in6-probe2-20261226 / p-themewidget) on macOS 26.1 arm64:
// _NSThemeWidget -> NSButton -> NSControl -> NSView -> NSResponder -> NSObject.
// Darling's own window buttons remain NSStandardWindowButton (: NSButton), so nothing here creates
// instances and no private methods are added (unrecognized selectors fail loud).
// Test: tests/appkit-theme-widget-placeholder.m
@interface _NSThemeWidget : NSButton
@end

@implementation _NSThemeWidget
@end

// Two private classes behind the Services menu. Applications look them up by name, check that they implement the methods below and
// exchange the implementation of -populateMenu:withServiceEntries:forDisplay: to filter the entries; some do not start when the
// check fails. Observed on macOS 26.7.3 through the Objective-C runtime and on instances: both are subclasses of NSObject, the
// methods have these types, a new entry has no bundle identifier, and populating a menu with an empty array removes the items it had.
//
// Darling has no Services registry (see NSUpdateDynamicServices), so there are no entries to put into a menu, nothing here creates an
// instance, and an exchanged implementation is never called. The other macOS methods are absent and raise "unrecognized selector".
// Test: tests/appkit-services-menu-updater.m
@interface _NSServiceEntry : NSObject
- (NSString *) bundleIdentifier;
@end

@implementation _NSServiceEntry

// An entry that stands for no service, the only kind there is here.
- (NSString *) bundleIdentifier {
    return nil;
}

@end

@interface _NSServicesMenuUpdater : NSObject
- (void) populateMenu: (NSMenu *) menu withServiceEntries: (NSArray *) entries forDisplay: (BOOL) forDisplay;
@end

@implementation _NSServicesMenuUpdater

// STUB: adds no items, whatever the entries are, as none of them can stand for a service.
- (void) populateMenu: (NSMenu *) menu withServiceEntries: (NSArray *) entries forDisplay: (BOOL) forDisplay {
    [menu removeAllItems];
}

@end
