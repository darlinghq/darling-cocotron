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

// Original - Christopher Lloyd <cjwl@objc.net>
#import <AppKit/NSCustomImageRep.h>
#import <AppKit/NSGraphicsContext.h>
#import <AppKit/NSView.h>

@interface NSCustomImageRepFocusView : NSView {
    BOOL _handlerFlipped;
}
- (instancetype) initWithFlipped: (BOOL) flipped;
@end

@implementation NSCustomImageRepFocusView
- (instancetype) initWithFlipped: (BOOL) flipped {
    if ((self = [super initWithFrame: NSZeroRect]))
        _handlerFlipped = flipped;
    return self;
}
- (BOOL) isFlipped { return _handlerFlipped; }
@end

@implementation NSCustomImageRep

// After the image rep part an NSArchiver archive holds the delegate and the draw selector.
- (instancetype) initWithCoder: (NSCoder *) coder {
    if ((self = [super initWithCoder: coder]) == nil)
        return nil;
    NS_EXTRA(NSCustomImageRep, self)->_delegate = [coder decodeObject];
    [coder decodeValuesOfObjCTypes: ":", &NS_EXTRA(NSCustomImageRep, self)->_drawSelector];
    return self;
}

#if __BLOCKS__
- (instancetype) initWithSize: (NSSize) size
                     flipped: (BOOL) flipped
              drawingHandler: (BOOL (^)(NSRect)) handler {
    if ((self = [super init])) {
        [self setSize: size];
        NS_EXTRA(NSCustomImageRep, self)->_drawingHandler = [handler copy];
        NS_EXTRA(NSCustomImageRep, self)->_drawingHandlerFlipped = flipped;
    }
    return self;
}

- (BOOL (^)(NSRect)) drawingHandler {
    return NS_EXTRA(NSCustomImageRep, self)->_drawingHandler;
}
#endif /* __BLOCKS__ */

- (id) copyWithZone: (NSZone *) zone {
    NSCustomImageRep *result = [super copyWithZone: zone];
    NS_EXTRA_COPY(NSCustomImageRep, result, self);
    // NSImageRep uses NSCopyObject; balance this subclass's copied pointer.
    NS_EXTRA(NSCustomImageRep, result)->_drawingHandler = [NS_EXTRA(NSCustomImageRep, self)->_drawingHandler copy];
    return result;
}

- (void) dealloc {
    [NS_EXTRA(NSCustomImageRep, self)->_drawingHandler release];
    NS_EXTRA_FREE(NSCustomImageRep, self);
    [super dealloc];
}

- initWithDrawSelector: (SEL) selector delegate: delegate {
    NS_EXTRA(NSCustomImageRep, self)->_drawSelector = selector;
    NS_EXTRA(NSCustomImageRep, self)->_delegate = delegate;
    return self;
}

- (SEL) drawSelector {
    return NS_EXTRA(NSCustomImageRep, self)->_drawSelector;
}

- delegate {
    return NS_EXTRA(NSCustomImageRep, self)->_delegate;
}

- (BOOL) draw {
#if __BLOCKS__
    if (NS_EXTRA(NSCustomImageRep, self)->_drawingHandler != nil) {
        NSGraphicsContext *context = [NSGraphicsContext currentContext];
        if (context == nil)
            return NO;
        NSSize size = [self size];
        BOOL flip = [context isFlipped] != NS_EXTRA(NSCustomImageRep, self)->_drawingHandlerFlipped;
        NSCustomImageRepFocusView *focus = [[[NSCustomImageRepFocusView alloc]
                initWithFlipped: NS_EXTRA(NSCustomImageRep, self)->_drawingHandlerFlipped] autorelease];
        [NSGraphicsContext saveGraphicsState];
        [[context focusStack] addObject: focus];
        @try {
            if (flip) {
                CGContextTranslateCTM([context graphicsPort], 0, size.height);
                CGContextScaleCTM([context graphicsPort], 1, -1);
            }
            return NS_EXTRA(NSCustomImageRep, self)->_drawingHandler(NSMakeRect(0, 0, size.width, size.height));
        } @finally {
            [[context focusStack] removeLastObject];
            [NSGraphicsContext restoreGraphicsState];
        }
    }
#endif /* __BLOCKS__ */
    [NS_EXTRA(NSCustomImageRep, self)->_delegate performSelector: NS_EXTRA(NSCustomImageRep, self)->_drawSelector withObject: self];
    return YES;
}

@end
