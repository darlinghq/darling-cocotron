/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// CFLAGS: -fno-objc-arc -framework AppKit -framework QuartzCore
//
// A layer whose class says YES to +needsDisplayForKey: is redrawn in every frame while that key is
// animated. The presentation copy draws, with the animated value; when the animation is gone the
// layer itself draws once more. The presentation copy has the animated values of @dynamic properties.
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#include <math.h>
#include <stdio.h>
#include <unistd.h>

static int failures;

#define EXPECT(condition)                                                                                              \
    do {                                                                                                               \
        if (!(condition)) {                                                                                            \
            failures++;                                                                                                \
            printf("FAIL line %d: %s\n", __LINE__, #condition);                                                        \
        }                                                                                                              \
    } while (0)

static int draws, copyDraws, between;
static double lastDrawn;
static BOOL lastIsModel;
static double lastScale;

@interface Ring : CALayer
@property (nonatomic) CGFloat progress;
@property (nonatomic) CGFloat quiet;
@property (nonatomic) CGPoint point;
@property (nonatomic) CGRect rect;
@property (nonatomic) CATransform3D turn;
@property (nonatomic) CGColorRef color;
@end

@implementation Ring
@dynamic progress, quiet, point, rect, turn, color;

+ (BOOL) needsDisplayForKey: (NSString *) key {
    return [key isEqualToString: @"progress"] || [super needsDisplayForKey: key];
}

- (void) drawInContext: (CGContextRef) context {
    draws++;
    lastIsModel = self == self.modelLayer;
    copyDraws += !lastIsModel;
    lastDrawn = self.progress;
    lastScale = self.contentsScale;
    between += lastDrawn > 0.01 && lastDrawn < 0.99 && !lastIsModel;
}
@end

// The copy that draws it has its string and the animated value.
@interface Counter : CATextLayer
@property (nonatomic) CGFloat progress;
@end

static int counterDraws, counterStrings, counterBetween;

@implementation Counter
@dynamic progress;

+ (BOOL) needsDisplayForKey: (NSString *) key {
    return [key isEqualToString: @"progress"] || [super needsDisplayForKey: key];
}

- (void) drawInContext: (CGContextRef) context {
    counterDraws++;
    counterStrings += [self.string isEqual: @"text"];
    counterBetween += self != self.modelLayer && self.progress > 0 && self.progress < 1;
    [super drawInContext: context];
}
@end

static void run(double seconds) {
    draws = copyDraws = between = counterDraws = counterStrings = counterBetween = 0;
    [CATransaction flush];
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: seconds]];
}

static CABasicAnimation *animation(NSString *path, id from, id to, double duration) {
    CABasicAnimation *result = [CABasicAnimation animationWithKeyPath: path];
    result.fromValue = from;
    result.toValue = to;
    result.duration = duration;
    return result;
}

// Stands still at a quarter of the way.
static void hold(CALayer *layer, NSString *path, id from, id to) {
    CABasicAnimation *held = animation(path, from, to, 1);
    held.speed = 0;
    held.timeOffset = 0.25;
    [layer addAnimation: held forKey: path];
}

static BOOL near(double a, double b) {
    return fabs(a - b) < 1e-4;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp finishLaunching];
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 200, 200)
                                                       styleMask: NSWindowStyleMaskBorderless
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        NSView *view = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 200, 200)] autorelease];
        CALayer *root = [CALayer layer];
        view.layer = root;
        view.wantsLayer = YES;
        window.contentView = view;
        [window orderFront: nil];

        [CATransaction setDisableActions: YES];
        Ring *ring = [Ring layer];
        ring.frame = CGRectMake(0, 0, 64, 64);
        [root addSublayer: ring];
        ring.progress = 0.5;
        ring.contentsScale = 2;
        run(0.3);
        EXPECT(draws >= 1 && copyDraws == 0 && lastDrawn == 0.5);
        run(0.2);
        EXPECT(draws == 0);

        // Redrawn on the way, and once with the value of the property at the end
        [ring addAnimation: animation(@"progress", @0, @1, 1) forKey: @"p"];
        run(2);
        printf("animated: %d draws, %d by the copy, %d on the way\n", draws, copyDraws, between);
        EXPECT(between >= 2);
        EXPECT(lastIsModel && lastDrawn == 0.5);
        EXPECT(ring.progress == 0.5);
        run(0.2);
        EXPECT(draws == 0);

        // Removed on the way
        [ring addAnimation: animation(@"progress", @0, @1, 100) forKey: @"p"];
        run(0.5);
        EXPECT(copyDraws >= 1 && !lastIsModel && lastScale == 2);
        [ring removeAnimationForKey: @"p"];
        run(0.3);
        EXPECT(draws >= 1 && lastIsModel && lastDrawn == 0.5);
        [ring addAnimation: animation(@"progress", @0, @1, 100) forKey: @"p"];
        run(0.5);
        [ring removeAllAnimations];
        run(0.3);
        EXPECT(draws >= 1 && lastIsModel && lastDrawn == 0.5);

        // Its last value stays, and goes with the animation
        CABasicAnimation *filled = animation(@"progress", @0, @1, 0.2);
        filled.fillMode = kCAFillModeForwards;
        filled.removedOnCompletion = NO;
        filled.beginTime = [ring convertTime: CACurrentMediaTime() fromLayer: nil];
        [ring addAnimation: filled forKey: @"p"];
        run(0.8);
        EXPECT(!lastIsModel && near(lastDrawn, 1));
        run(0.3);
        printf("finished: %d draws\n", draws);
        if (access("/Volumes/SystemRoot", F_OK) == 0)
            EXPECT(draws == 0); // Darling draws the final value once, macOS again and again
        // The clock of the layer goes back into the animation
        ring.timeOffset = [ring animationForKey: @"p"].beginTime + 0.05;
        ring.speed = 0;
        run(0.3);
        EXPECT(!lastIsModel && near(lastDrawn, 0.25));
        ring.speed = 1;
        ring.timeOffset = 0;
        run(0.3);
        EXPECT(!lastIsModel && near(lastDrawn, 1));
        [ring removeAnimationForKey: @"p"];
        run(0.3);
        EXPECT(draws >= 1 && lastIsModel && lastDrawn == 0.5);

        // Attached, but over
        filled = animation(@"progress", @0, @1, 0.2);
        filled.removedOnCompletion = NO;
        [ring addAnimation: filled forKey: @"p"];
        run(0.8);
        EXPECT(lastIsModel && lastDrawn == 0.5);
        [ring removeAllAnimations];
        run(0.3);

        // The end of a group
        CAAnimationGroup *group = [CAAnimationGroup animation];
        group.animations = @[animation(@"progress", @0, @1, 0.2)];
        group.duration = 0.2;
        [ring addAnimation: group forKey: @"g"];
        run(0.8);
        EXPECT(draws >= 1 && lastIsModel && lastDrawn == 0.5);

        // A member that ends before its group (macOS still lets the copy draw until the group ends)
        group.animations = @[animation(@"progress", @0, @1, 0.5)];
        group.duration = 100;
        [ring addAnimation: group forKey: @"g"];
        run(1.2);
        EXPECT(between >= 2 && lastDrawn == 0.5);

        // One that begins later
        CABasicAnimation *late = animation(@"progress", @0, @1, 0.5);
        late.beginTime = CACurrentMediaTime() + 0.3;
        [ring addAnimation: late forKey: @"late"];
        run(1.2);
        EXPECT(between >= 2 && lastDrawn == 0.5);
        [ring removeAllAnimations];
        run(0.3);

        // Other keys do not redraw it in every frame (macOS draws the layer once after the group)
        [ring addAnimation: animation(@"opacity", @0, @1, 0.5) forKey: @"p"];
        run(0.8);
        printf("other key: %d draws\n", draws);
        EXPECT(draws <= 1 && copyDraws == 0);
        [ring addAnimation: animation(@"quiet", @0, @1, 0.5) forKey: @"p"];
        run(0.8);
        printf("other dynamic key: %d draws\n", draws);
        EXPECT(draws <= 1 && copyDraws == 0);

        Counter *counter = [Counter layer];
        counter.frame = CGRectMake(64, 0, 64, 64);
        counter.string = @"text";
        [root addSublayer: counter];
        [counter addAnimation: animation(@"progress", @0, @1, 100) forKey: @"p"];
        run(0);
        NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: 10];
        while (counterBetween < 2 && [deadline timeIntervalSinceNow] > 0)
            [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]];
        printf("text layer: %d draws, %d with the string, %d by the copy on the way\n", counterDraws, counterStrings,
               counterBetween);
        EXPECT(counterStrings >= 2);
        EXPECT(counterBetween >= 2);
        [counter removeAllAnimations];

        // The values of the presentation copy
        CGColorRef from = CGColorCreateGenericRGB(0, 0, 0, 1), to = CGColorCreateGenericRGB(1, 1, 1, 1);
        ring.color = from;
        ring.rect = CGRectMake(1, 2, 3, 4);
        hold(ring, @"progress", @0, @1);
        hold(ring, @"quiet", @0, @4);
        hold(ring, @"point", [NSValue valueWithPoint: NSMakePoint(0, 8)], [NSValue valueWithPoint: NSMakePoint(4, 0)]);
        hold(ring, @"rect.size.width", @0, @8);
        hold(ring, @"turn", [NSValue valueWithCATransform3D: CATransform3DIdentity],
             [NSValue valueWithCATransform3D: CATransform3DMakeTranslation(8, 0, 0)]);
        hold(ring, @"color", (id) from, (id) to);
        run(0.3); // it has what was committed
        Ring *shown = (Ring *) ring.presentationLayer;
        EXPECT(near(shown.progress, 0.25));
        EXPECT(near(shown.quiet, 1));
        EXPECT(near(shown.point.x, 1) && near(shown.point.y, 6));
        EXPECT(near(shown.rect.size.width, 2) && shown.rect.size.height == 4);
        EXPECT(near(shown.turn.m41, 2) && shown.turn.m11 == 1);
        EXPECT(shown.color != NULL && CGColorGetNumberOfComponents(shown.color) == 4);
        if (shown.color != NULL)
            printf("colour: %g\n", CGColorGetComponents(shown.color)[0]);
        EXPECT(shown.color != NULL && CGColorGetComponents(shown.color)[0] > 0.05 &&
               CGColorGetComponents(shown.color)[0] < 0.95);
        EXPECT(ring.progress == 0.5 && ring.quiet == 0 && ring.rect.size.width == 3);
        CGColorRelease(from);
        CGColorRelease(to);
        [window close];
    }
    printf(failures ? "%d failures\n" : "OK\n", failures);
    return failures != 0;
}
