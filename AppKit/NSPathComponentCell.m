#import "AppKit/NSRaise.h"
#import <AppKit/NSAttributedString.h>
#import <AppKit/NSImage.h>
#import <AppKit/NSPathComponentCell.h>
#import <AppKit/NSStringDrawing.h>

@implementation NSPathComponentCell

- (NSURL *) URL {
    return _URL;
}

- (void) setURL: (NSURL *) value {
    value = [value retain];
    [_URL release];
    _URL = value;
}

- (NSString *) description {
    return [NSString stringWithFormat: @"<%@: %p %@ URL: %@, Image: %@)>",
                                       [self class], self, [self title], _URL,
                                       [self image]];
}

- (NSDictionary *) textAttributes {
    NSFont *font = [self font];

    return [NSDictionary
            dictionaryWithObjectsAndKeys: font, NSFontAttributeName, nil];
}

- (void) drawWithFrame: (NSRect) frame inView: (NSView *) view {
    NSDictionary *attributes = [self textAttributes];
    NSString *title = [self stringValue];
    NSSize textSize = [title sizeWithAttributes: attributes];

    frame.origin.y += (frame.size.height - textSize.height) / 2.0;
    frame.size.height = textSize.height;

    NSImage *icon = [self image];
    if (icon) {
        NSRect iconRect = frame;
        iconRect.size.width = frame.size.height;

        frame.size.width -= iconRect.size.width + 2;
        frame.origin.x += iconRect.size.width + 2;

        [icon drawInRect: iconRect
                 fromRect: NSZeroRect
                operation: NSCompositeSourceOver
                 fraction: 1.0];
    }

    [title drawAtPoint: frame.origin withAttributes: [self textAttributes]];
}

// -cellSize delegates to -cellSizeForBounds: with the unbounded 40000x40000 rect
// so subclasses overriding only -cellSizeForBounds: drive both -cellSize and
// -[NSPathCell rectOfPathComponentCell:withFrame:inView:].
- (NSSize) cellSizeForBounds: (NSRect) rect {
    NSSize textSize =
            [[self stringValue] sizeWithAttributes: [self textAttributes]];

    if ([self image])
        textSize.width += textSize.height;

    textSize.width += 14;

    CGFloat width = rect.size.width > 0 ? MIN(textSize.width, rect.size.width) : 0;
    CGFloat height = rect.size.height > 0 ? MIN(rect.size.height, (CGFloat) 40000.0) : 0;
    return NSMakeSize(width, height);
}

- (NSSize) cellSize {
    return [self cellSizeForBounds: NSMakeRect(0, 0, 40000, 40000)];
}

@end