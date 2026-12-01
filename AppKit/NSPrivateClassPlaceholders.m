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

// PRIVATE API PLACEHOLDERS, need maintainer approval (AGENTS.md sections 9 and 10). Three AppKit class names that are not in
// the public documentation or headers and that DEVONthink 4 looks up by name (NSClassFromString) to test what a view or an
// image representation is, logging "Class X not found." when the lookup fails (for NSToolbarItemViewer every 250 ms).
// GUESS: the superclasses are the public classes the names suggest (the view a toolbar item draws in, the image representation of
// a symbol image, the image representation of a Core Graphics image). The classes add no methods and nothing in Darling creates an
// instance of them, so a test of membership answers NO, as it did with the lookup failing.

#import <AppKit/NSImageRep.h>
#import <AppKit/NSView.h>

@interface NSToolbarItemViewer : NSView
@end

@implementation NSToolbarItemViewer
@end

@interface NSSymbolImageRep : NSImageRep
@end

@implementation NSSymbolImageRep
@end

@interface NSCGImageRep : NSImageRep
@end

@implementation NSCGImageRep
@end
