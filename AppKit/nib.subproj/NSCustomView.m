/* Copyright (c) 2006-2007 Dr. Rolf Jansen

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
#import "NSCustomView.h"
#import <Foundation/NSKeyedArchiver.h>
#import <Foundation/NSString.h>
#import <objc/runtime.h>

@interface NSView (NSCustomViewAutoLayoutState)
- (void) _decodeAutoLayoutStateFromKeyedCoder: (NSKeyedUnarchiver *) coder;
@end

@implementation NSCustomView

- (id) initWithCoder: (NSCoder *) coder {
    if ([coder allowsKeyedCoding]) {
        NSString *className = [(NSKeyedUnarchiver *) coder
                decodeObjectForKey: @"NSClassName"];
        Class class = NSClassFromString(className);
        if (class == nil || ![class isSubclassOfClass: [NSView class]]) {
            NSLog(@"NSCustomView: %@ is not a known NSView subclass, using NSView",
                  className);
            object_setClass(self, [NSView class]);
            return [super initWithCoder: coder];
        } else {
            NSRect frame = NSZeroRect;
            if ([coder containsValueForKey: @"NSFrame"])
                frame = [coder decodeRectForKey: @"NSFrame"];
            else if ([coder containsValueForKey: @"NSFrameSize"])
                frame.size = [coder decodeSizeForKey: @"NSFrameSize"];

            NSView *newView = [[class alloc] initWithFrame: frame];
            if (newView == nil) {
                NSLog(@"NSCustomView: -[%@ initWithFrame:] returned nil, using NSView",
                      className);
                object_setClass(self, [NSView class]);
                return [super initWithCoder: coder];
            }
            // Subviews' NSNextKeyView references to this view must resolve to newView.
            [(id) coder replaceObject: self withObject: newView];

            if ([coder containsValueForKey: @"NSvFlags"]) {
                unsigned vFlags = [coder decodeIntForKey: @"NSvFlags"];

                NS_EXTRA(NSView, newView)->_autoresizingMask = vFlags & 0x3F;
                NS_EXTRA(NSView, newView)->_autoresizesSubviews = (vFlags & 0x100) ? YES : NO;
                NS_EXTRA(NSView, newView)->_NSViewHiddenFlag = (vFlags & 0x80000000) ? YES : NO;
            }
            // Despite the fact it appears _autoresizesSubviews is encoded in
            // the flags, it should always be on
            NS_EXTRA(NSView, newView)->_autoresizesSubviews = YES;

            if ([coder containsValueForKey: @"NSTag"])
                NS_EXTRA(NSView, newView)->_tag = [coder decodeIntForKey: @"NSTag"];
            NSArray *subviews = [coder decodeObjectForKey: @"NSSubviews"];

            // For some unknown reason custom view subviews are presented in
            // reverse order in the nib - so we need to add them in reverse -
            // this matches Cocoa behaviour
            NSEnumerator *reverseEnum = [subviews reverseObjectEnumerator];
            NSView *subview = nil;
            while ((subview = [reverseEnum nextObject])) {
                [newView->_subviews addObject: subview];
            }

            [newView->_subviews
                    makeObjectsPerformSelector: @selector(_setSuperview:)
                                    withObject: newView];
            [_subviews removeAllObjects];

            // The view of the custom class takes the Auto Layout state of the archive too: the
            // constraints of a view are decoded with their items resolving to newView.
            [newView _decodeAutoLayoutStateFromKeyedCoder: (NSKeyedUnarchiver *) coder];

            [newView setWantsLayer: [coder decodeBoolForKey:
                                                    @"NSViewIsLayerTreeHost"]];
            if ([coder containsValueForKey: @"NSViewLayerContentsRedrawPolicy"])
                [newView setLayerContentsRedrawPolicy:
                                 [coder decodeIntegerForKey: @"NSViewLayerContentsRedrawPolicy"]];
            [self release];
            return (NSCustomView*)newView;
        }
    } else {
        // The NSView part comes first, then the class name and an extension
        // object; the class name is a C string in the oldest layout.
        NSInteger version = [coder versionForClassName: @"NSCustomView"];
        NSString *className = nil;
        id viewExtension = nil;

        self = [super initWithCoder: coder];
        if (self == nil) {
            return nil;
        }

        if (version == 0) {
            char *cName = NULL;

            [coder decodeValuesOfObjCTypes: "*@", &cName, &viewExtension];
            if (cName != NULL) {
                className = [[[NSString alloc]
                        initWithBytesNoCopy: cName
                                     length: strlen(cName)
                                   encoding: NSNEXTSTEPStringEncoding
                               freeWhenDone: YES] autorelease];
            }
        } else if (version <= 16 || version > 40) {
            [coder decodeValuesOfObjCTypes: "@@", &className, &viewExtension];
            [className autorelease];
        } else {
            className = [coder decodeObject];
            viewExtension = [[coder decodeObject] retain];
        }
        [viewExtension release];

        if (className != nil) {
            NSString *mapped = [NSUnarchiver classNameDecodedForArchiveClassName: className];
            if (mapped != nil) {
                className = mapped;
            }
        }

        Class class = NSClassFromString(className);
        if (class == nil || ![class isSubclassOfClass: [NSView class]]) {
            NSLog(@"NSCustomView: %@ is not a known NSView subclass, using NSView",
                  className);
            object_setClass(self, [NSView class]);
            return self;
        }

        NSView *newView = [[class alloc] initWithFrame: _frame];
        if (newView == nil) {
            NSLog(@"NSCustomView: -[%@ initWithFrame:] returned nil, using NSView",
                  className);
            object_setClass(self, [NSView class]);
            return self;
        }
        // References decoded after this point (and by the unarchiver's table)
        // must resolve to the real view.
        if ([coder isKindOfClass: [NSUnarchiver class]]) {
            [(NSUnarchiver *) coder replaceObject: self withObject: newView];
        }

        NS_EXTRA(NSView, newView)->_autoresizingMask = NS_EXTRA(NSView, self)->_autoresizingMask;
        NS_EXTRA(NSView, newView)->_autoresizesSubviews = YES;
        NS_EXTRA(NSView, newView)->_draggedTypes = [NS_EXTRA(NSView, self)->_draggedTypes retain];

        [newView->_subviews addObjectsFromArray: _subviews];
        [newView->_subviews
                makeObjectsPerformSelector: @selector(_setSuperview:)
                                withObject: newView];
        [_subviews removeAllObjects];

        [self release];
        return (NSCustomView *) newView;
    }

    return self;
}

@end
