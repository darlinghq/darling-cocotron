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

#import <AppKit/NSImageRep.h>
#import <AppKit/NSTableView.h>
#import <AppKit/NSTextView.h>
#import <AppKit/NSView.h>
#import <AppKit/NSWindow.h>

@interface NSToolbarItemViewer : NSView
@end

@implementation NSToolbarItemViewer
@end

@interface NSSymbolImageRep : NSImageRep
@end

@implementation NSSymbolImageRep
@end

// Three more private AppKit classes, which an application does not look up by name but links against: DEVONthink subclasses them (its
// binary imports _OBJC_CLASS_$_NSBrowserTableView, _OBJC_CLASS_$_NSTokenTextView and _OBJC_CLASS_$_NSTextViewCompletionWindow), so
// without them the application does not load. On macOS they are the table view of a browser column, the field editor of a token field
// and the window of a text view's completion list. GUESS (the superclasses are not confirmed on a Mac; they follow what the names and
// their use in the public NSBrowser, NSTokenField and NSTextView suggest): NSTableView, NSTextView and NSWindow. Darling does not create
// them and they have none of the macOS methods; a subclass behaves as its superclass does. NSBrowser lays out its columns in
// NSMatrix here, and NSTokenField draws in its own text view.

@interface NSBrowserTableView : NSTableView
@end

@implementation NSBrowserTableView
@end

@interface NSTokenTextView : NSTextView
@end

@implementation NSTokenTextView
@end

@interface NSTextViewCompletionWindow : NSWindow
@end

@implementation NSTextViewCompletionWindow
@end
