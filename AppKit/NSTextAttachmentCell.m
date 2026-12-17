/* Copyright (c) 2007 Christopher J. W. Lloyd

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
#import <AppKit/NSAttributedString.h>
#import <AppKit/NSColor.h>
#import <AppKit/NSGraphicsContext.h>
#import <AppKit/NSImage.h>
#import <AppKit/NSLayoutManager.h>
#import <AppKit/NSRaise.h>
#import <AppKit/NSTextAttachment.h>
#import <AppKit/NSTextAttachmentCell.h>
#import <AppKit/NSTextStorage.h>
#import <objc/runtime.h>
#import "NSImage+TemplateDrawing.h"

static const char cachedContentsKey;

@implementation NSTextAttachmentCell

/* Resolve in order: cell's own image (initImageCell:/setImage:), NSTextAttachment.image,
 * and decoded NSTextAttachment.contents (cached because -cellSize runs per fragment). */
- (NSImage *) attachmentImage {
    NSImage *image = [super image];
    if (image != nil)
        return image;
    if ([_attachment respondsToSelector: @selector(image)]) {
        image = [_attachment image];
        if (image != nil)
            return image;
    }
    NSData *contents = [_attachment contents];
    if (contents == nil || [contents length] == 0) {
        [NS_EXTRA(NSTextAttachmentCell, self)->_attachmentImage release];
        NS_EXTRA(NSTextAttachmentCell, self)->_attachmentImage = nil;
        objc_setAssociatedObject(self, &cachedContentsKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return nil;
    }
    NSData *cached = objc_getAssociatedObject(self, &cachedContentsKey);
    if (NS_EXTRA(NSTextAttachmentCell, self)->_attachmentImage == nil ||
        (contents != cached && ![contents isEqualToData: cached])) {
        [NS_EXTRA(NSTextAttachmentCell, self)->_attachmentImage release];
        NS_EXTRA(NSTextAttachmentCell, self)->_attachmentImage = [[NSImage alloc] initWithData: contents];
        objc_setAssociatedObject(self, &cachedContentsKey, contents, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return NS_EXTRA(NSTextAttachmentCell, self)->_attachmentImage;
}

- (void) setAttachment: (NSTextAttachment *) attachment {
    if (attachment != _attachment) {
        [NS_EXTRA(NSTextAttachmentCell, self)->_attachmentImage release];
        NS_EXTRA(NSTextAttachmentCell, self)->_attachmentImage = nil;
        objc_setAssociatedObject(self, &cachedContentsKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    /* Unretained on purpose: the attachment owns the cell, so a strong reference back would be a
     * retain cycle and -dealloc would never run. The cell only reads the attachment while the
     * attachment is alive, during layout and drawing. */
    _attachment = attachment;
}

- (NSTextAttachment *) attachment {
    return _attachment;
}

// The size of the image; the attachment's bounds apply only when there is no image to show. The bounds of an
// attachment do not change the size or the baseline offset of a cell that is set on it (observed on macOS 10.14.4
// and 26.7.3).
- (NSSize) cellSize {
    NSImage *image = [self attachmentImage];
    if (image != nil)
        return [image size];
    if (_attachment != nil)
        return [_attachment bounds].size;
    return NSZeroSize;
}

- (NSPoint) cellBaselineOffset {
    return NSMakePoint(0, 0);
}

- (NSRect) cellFrameForTextContainer: (NSTextContainer *) textContainer
                proposedLineFragment: (NSRect) proposedRect
                       glyphPosition: (NSPoint) glyphPoint
                      characterIndex: (unsigned) characterIndex
{
    /* Attachments lay out inline at the proposed origin; height comes from the cell, width from the
     * fragment so a wide image does not run past the container. */
    NSSize size = [self cellSize];
    CGFloat width = size.width;
    if (proposedRect.size.width > 0 && width > proposedRect.size.width)
        width = proposedRect.size.width;
    return NSMakeRect(NSMinX(proposedRect), NSMinY(proposedRect), width, size.height);
}

- (BOOL) wantsToTrackMouse {
    return YES;
}

- (BOOL) wantsToTrackMouseForEvent: (NSEvent *) event
                            inRect: (NSRect) rect
                            ofView: (NSView *) view
                  atCharacterIndex: (unsigned) characterIndex
{
    return [self wantsToTrackMouse];
}

- (BOOL) trackMouse: (NSEvent *) event
                  inRect: (NSRect) rect
                  ofView: (NSView *) view
        atCharacterIndex: (unsigned) characterIndex
            untilMouseUp: (BOOL) untilMouseUp
{
    return NO;
}

- (BOOL) trackMouse: (NSEvent *) event
              inRect: (NSRect) rect
              ofView: (NSView *) view
        untilMouseUp: (BOOL) untilMouseUp
{
    return NO;
}

- (void) highlight: (BOOL) highlight
         withFrame: (NSRect) frame
            inView: (NSView *) view
{
    /* Deliberately a no-op: selection highlighting for attachments is drawn by the layout manager's
     * own highlight pass, and painting here would double-draw it. */
}

- (void) drawWithFrame: (NSRect) frame
                inView: (NSView *) view
        characterIndex: (unsigned) characterIndex
         layoutManager: (NSLayoutManager *) layoutManager
{
    NSImage *image = [self attachmentImage];
    NSGraphicsContext *gc = [NSGraphicsContext currentContext];
    if (image == nil || NSIsEmptyRect(frame) || gc == nil)
        return;

    if ([image isTemplate]) {
        NSColor *color = nil;
        NSTextStorage *storage = [layoutManager textStorage];
        if (storage != nil && characterIndex < [storage length]) {
            id attr = [storage attribute: NSForegroundColorAttributeName
                                 atIndex: characterIndex
                          effectiveRange: NULL];
            if ([attr isKindOfClass: [NSColor class]])
                color = (NSColor *) attr;
        }
        if (color == nil)
            color = [NSColor textColor];

        if ([gc isFlipped]) {
            CGContextRef ctx = [gc graphicsPort];
            CGContextSaveGState(ctx);
            CGContextTranslateCTM(ctx, 0, NSMinY(frame) + NSMaxY(frame));
            CGContextScaleCTM(ctx, 1, -1);
            [image _drawTemplateInRect: frame color: color fraction: 1.0];
            CGContextRestoreGState(ctx);
        } else {
            [image _drawTemplateInRect: frame color: color fraction: 1.0];
        }
    } else {
        [image drawInRect: frame
                 fromRect: NSZeroRect
                operation: NSCompositeSourceOver
                 fraction: 1.0
           respectFlipped: YES
                    hints: nil];
    }
}

- (void) drawWithFrame: (NSRect) frame
                inView: (NSView *) view
        characterIndex: (unsigned) characterIndex
{
    [self drawWithFrame: frame inView: view characterIndex: characterIndex layoutManager: nil];
}

- (void) drawWithFrame: (NSRect) frame inView: (NSView *) view {
    [self drawWithFrame: frame inView: view characterIndex: 0 layoutManager: nil];
}

- copyWithZone: (NSZone *) zone {
    NSTextAttachmentCell *copy = [super copyWithZone: zone];

    // the extra state is not shared between the copies
    NS_EXTRA_COPY(NSTextAttachmentCell, copy, self);
    [NS_EXTRA(NSTextAttachmentCell, copy)->_attachmentImage retain];
    return copy;
}

- (void) dealloc {
    [NS_EXTRA(NSTextAttachmentCell, self)->_attachmentImage release];
    NS_EXTRA_FREE(NSTextAttachmentCell, self);
    [super dealloc];
}

@end
