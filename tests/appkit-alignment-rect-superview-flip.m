// Which vertical inset lies at the low-y edge follows the SUPERVIEW's isFlipped, never the view's own.
// Reference: macOS 26.1 black-box probe P10 (insets top 6, left 7, bottom 10, right 7), same numbers below.
// Refs darlinghq/darling#4496
// Build: clang -fobjc-arc -framework AppKit appkit-alignment-rect-superview-flip.m
#import <AppKit/AppKit.h>
#include <stdlib.h>

static void expect(BOOL condition, NSString *message)
{
    if (!condition)
    {
        NSLog(@"FAIL: %@", message);
        exit(1);
    }
}

@interface FlipView : NSView {
    BOOL _flip;
}
@property BOOL flip;
@end
@implementation FlipView
@synthesize flip = _flip;
- (BOOL)isFlipped { return self.flip; }
- (NSEdgeInsets)alignmentRectInsets { return NSEdgeInsetsMake(6, 7, 10, 7); }
@end

// A superview without insets of its own, like a window's content view.
@interface FlatView : NSView {
    BOOL _flip;
}
@property BOOL flip;
@end
@implementation FlatView
@synthesize flip = _flip;
- (BOOL)isFlipped { return self.flip; }
@end

static void checkInsets(NSView *view, NSString *what, NSRect alignment, NSRect frame)
{
    NSRect box = NSMakeRect(0, 0, 100, 100);
    NSRect gotAlignment = [view alignmentRectForFrame:box], gotFrame = [view frameForAlignmentRect:box];
    NSString *m1 = [NSString stringWithFormat:@"%@: alignmentRectForFrame %@", what, NSStringFromRect(gotAlignment)];
    NSString *m2 = [NSString stringWithFormat:@"%@: frameForAlignmentRect %@", what, NSStringFromRect(gotFrame)];
    expect(NSEqualRects(gotAlignment, alignment), m1);
    expect(NSEqualRects(gotFrame, frame), m2);
}

// P10 case 4: leading 20, top 12, width 562, height 262 to the alignment rect, in a 700x500 content view.
static NSRect autoLayoutFrame(BOOL flippedSuper)
{
    FlatView *content = [[FlatView alloc] initWithFrame:NSMakeRect(0, 0, 700, 500)];
    content.flip = flippedSuper;
    FlipView *view = [[FlipView alloc] initWithFrame:NSMakeRect(13, 142, 576, 278)];
    view.flip = YES;
    view.translatesAutoresizingMaskIntoConstraints = NO;
    [content addSubview:view];
    NSLayoutAttribute attributes[] = {NSLayoutAttributeLeading, NSLayoutAttributeTop};
    CGFloat constants[] = {20, 12};
    for (int i = 0; i < 2; i++)
        [content addConstraint:[NSLayoutConstraint constraintWithItem:view attribute:attributes[i]
                                                            relatedBy:NSLayoutRelationEqual toItem:content
                                                            attribute:attributes[i] multiplier:1 constant:constants[i]]];
    [view addConstraint:[NSLayoutConstraint constraintWithItem:view attribute:NSLayoutAttributeWidth relatedBy:NSLayoutRelationEqual
                                                        toItem:nil attribute:NSLayoutAttributeNotAnAttribute multiplier:1 constant:562]];
    [view addConstraint:[NSLayoutConstraint constraintWithItem:view attribute:NSLayoutAttributeHeight relatedBy:NSLayoutRelationEqual
                                                        toItem:nil attribute:NSLayoutAttributeNotAnAttribute multiplier:1 constant:262]];
    [content layoutSubtreeIfNeeded];
    return view.frame;
}

int main(void)
{
    @autoreleasepool
    {
        [NSApplication sharedApplication];
        NSRect low = NSMakeRect(7, 10, 86, 84), lowFrame = NSMakeRect(-7, -10, 114, 116);
        NSRect high = NSMakeRect(7, 6, 86, 84), highFrame = NSMakeRect(-7, -6, 114, 116);

        for (int own = 0; own < 2; own++)
        {
            FlipView *view = [[FlipView alloc] initWithFrame:NSZeroRect];
            view.flip = own;
            NSString *tag = own ? @"flipped view" : @"unflipped view";
            // macOS 26.1 black-box probe P12: no superview maps as unflipped (bottom inset), also after removeFromSuperview.
            checkInsets(view, [tag stringByAppendingString:@", no superview"], low, lowFrame);
            for (int sup = 0; sup < 2; sup++)
            {
                FlipView *parent = [[FlipView alloc] initWithFrame:NSMakeRect(0, 0, 300, 300)];
                parent.flip = sup;
                [parent addSubview:view];
                checkInsets(view, [NSString stringWithFormat:@"%@ in %@ superview", tag, sup ? @"flipped" : @"unflipped"],
                      sup ? high : low, sup ? highFrame : lowFrame);
                [view removeFromSuperview];
                // P12: nothing is remembered from the old superview.
                checkInsets(view, [tag stringByAppendingString:@", after removeFromSuperview"], low, lowFrame);
            }
        }

        // P10 case 1/2: frame (13,142,576,278) round-trips to alignment (20,152|148,562,262).
        FlipView *tab = [[FlipView alloc] initWithFrame:NSMakeRect(13, 142, 576, 278)];
        tab.flip = YES;
        FlipView *plain = [[FlipView alloc] initWithFrame:NSMakeRect(0, 0, 700, 500)];
        [plain addSubview:tab];
        expect(NSEqualRects([tab alignmentRectForFrame:tab.frame], NSMakeRect(20, 152, 562, 262)), @"tab in unflipped superview");
        plain.flip = YES;
        expect(NSEqualRects([tab alignmentRectForFrame:tab.frame], NSMakeRect(20, 148, 562, 262)), @"tab in flipped superview");
        expect(NSEqualRects([tab frameForAlignmentRect:NSMakeRect(20, 152, 562, 262)], NSMakeRect(13, 146, 576, 278)),
               @"tab frame for alignment rect in flipped superview");

        NSRect unflipped = autoLayoutFrame(NO), flipped = autoLayoutFrame(YES);
        NSString *m3 = [@"auto layout, unflipped content view: " stringByAppendingString:NSStringFromRect(unflipped)];
        NSString *m4 = [@"auto layout, flipped content view: " stringByAppendingString:NSStringFromRect(flipped)];
        expect(NSEqualRects(unflipped, NSMakeRect(13, 216, 576, 278)), m3);
        expect(NSEqualRects(flipped, NSMakeRect(13, 6, 576, 278)), m4);
    }
    NSLog(@"PASS");
    return 0;
}
