// CFLAGS: -fno-objc-arc -framework AppKit -framework QuartzCore
//
// A subclass of CALayer can declare properties and leave them @dynamic: the layer supplies the
// accessors. The expected values were observed on macOS 26.7.3.
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#include <stdio.h>

static int failures;
static NSMutableArray *events;

#define EXPECT(condition)                                                                                              \
    do {                                                                                                               \
        if (!(condition)) {                                                                                            \
            failures++;                                                                                                \
            printf("FAIL line %d: %s\n", __LINE__, #condition);                                                        \
        }                                                                                                              \
    } while (0)

typedef struct {
    int a;
    double b;
} Pair;

@interface Copied : NSObject <NSCopying>
@end

static int copies;
static double limit;

@implementation Copied
- (id) copyWithZone: (NSZone *) zone {
    copies++;
    return [[Copied alloc] init];
}
@end

@interface TestLayer : CALayer {
    double _seenByInit;
}
@property char aChar;
@property unsigned char anUnsignedChar;
@property short aShort;
@property unsigned short anUnsignedShort;
@property int anInt;
@property unsigned int anUnsignedInt;
@property long aLong;
@property unsigned long anUnsignedLong;
@property long long aLongLong;
@property float aFloat;
@property (nonatomic) double progress;
@property BOOL aBool;
@property bool aCBool;
@property unsigned long long anUnsignedLongLong;
@property CGPoint point;
@property double limited;
@property float opacity;
@property CGRect rect;
@property CATransform3D transform3D;
@property CGAffineTransform affine;
@property Pair pair;
@property (retain) id kept;
@property (copy) id copied;
@property (assign) id assigned;
@property CGColorRef color;
@property CGPathRef path;
@property (getter=isOn, setter=turnOn:) BOOL on;
@property (readonly) double fixed;
@property double withDefault;
@property (copy) NSString *word;
@property (readonly) double seenByInit;
@end

@implementation TestLayer
@dynamic aChar, anUnsignedChar, aShort, anUnsignedShort, anInt, anUnsignedInt, aLong, anUnsignedLong, aLongLong;
@dynamic aFloat, progress, aBool, aCBool, point, rect, transform3D, affine, pair, kept, copied, assigned, color, on;
@dynamic fixed, withDefault, word, anUnsignedLongLong, limited, opacity, path;
@synthesize seenByInit = _seenByInit;

- (id) initWithLayer: (id) layer {
    self = [super initWithLayer: layer];
    if (self != nil)
        _seenByInit = self.progress;
    return self;
}

- (void) setLimited: (double) value {
    limit = value > 1 ? 1 : value;
}

// The values are not kept through these
- (id) valueForUndefinedKey: (NSString *) key {
    return nil;
}

+ (BOOL) needsDisplayForKey: (NSString *) key {
    return [key isEqualToString: @"progress"] || [super needsDisplayForKey: key];
}

+ (id) defaultValueForKey: (NSString *) key {
    if ([key isEqualToString: @"withDefault"])
        return @7.5;
    if ([key isEqualToString: @"word"])
        return @"word";
    return [super defaultValueForKey: key];
}

- (id<CAAction>) actionForKey: (NSString *) key {
    [events addObject: [NSString stringWithFormat: @"action %@ %g", key, self.progress]];
    return [super actionForKey: key];
}

- (void) willChangeValueForKey: (NSString *) key {
    [events addObject: [NSString stringWithFormat: @"will %@", key]];
    [super willChangeValueForKey: key];
}

- (void) didChangeValueForKey: (NSString *) key {
    [events addObject: [NSString stringWithFormat: @"did %@ %g", key, self.progress]];
    [super didChangeValueForKey: key];
}
@end

@interface SubLayer : TestLayer
@property double more;
@end

@implementation SubLayer
@dynamic more;
@end

@interface Observer : NSObject {
@public
    int count;
    double before, after;
}
@end

@implementation Observer
- (void) observeValueForKeyPath: (NSString *) path
                       ofObject: (id) object
                         change: (NSDictionary *) change
                        context: (void *) context {
    count++;
    before = [[change objectForKey: NSKeyValueChangeOldKey] doubleValue];
    after = [[change objectForKey: NSKeyValueChangeNewKey] doubleValue];
}
@end

#define NUMBER(property, number)                                                                                       \
    do {                                                                                                               \
        EXPECT(layer.property == 0);                                                                                   \
        layer.property = number;                                                                                       \
        EXPECT(layer.property == number);                                                                              \
        EXPECT([[layer valueForKey: @#property] doubleValue] == (double) number);                                      \
    } while (0)

static void testTypes(void) {
    TestLayer *layer = [TestLayer layer];

    EXPECT([layer respondsToSelector: @selector(progress)]);
    EXPECT([TestLayer instancesRespondToSelector: @selector(setProgress:)]);
    EXPECT(![layer respondsToSelector: NSSelectorFromString(@"setFixed:")]);
    EXPECT(![layer respondsToSelector: NSSelectorFromString(@"undeclared")]);
    NUMBER(aChar, 5);
    NUMBER(anUnsignedChar, 200);
    NUMBER(aShort, -300);
    NUMBER(anUnsignedShort, 60000);
    NUMBER(anInt, -70000);
    NUMBER(anUnsignedInt, 4000000000u);
    NUMBER(aLong, -70000L);
    NUMBER(anUnsignedLong, 4000000000ul);
    NUMBER(aLongLong, -6000000000ll);
    NUMBER(anUnsignedLongLong, 6000000000ull);
    NUMBER(aFloat, 1.25f);
    NUMBER(progress, 2.5);
    NUMBER(aBool, YES);
    NUMBER(aCBool, true);
    EXPECT(layer.fixed == 0);
    [layer setValue: @3 forKey: @"fixed"];
    EXPECT(layer.fixed == 0 && [[layer valueForKey: @"fixed"] doubleValue] == 0);
    [layer setValue: @2.75 forKey: @"anInt"];
    EXPECT([[layer valueForKey: @"anInt"] doubleValue] == 2);

    // An accessor of the class, or of CALayer, is the one that is used
    [layer setValue: @5 forKey: @"limited"];
    EXPECT(limit == 1 && layer.limited == 0);
    [layer setValue: @0.25 forKey: @"opacity"];
    EXPECT(layer.opacity == 0.25f && ((CALayer *) layer).opacity == 0.25f);
    layer.opacity = 0.5f;
    EXPECT([[layer valueForKey: @"opacity"] floatValue] == 0.5f);

    EXPECT(!layer.isOn);
    layer.on = YES;
    EXPECT(layer.isOn);
    EXPECT([[layer valueForKey: @"on"] boolValue]);

    EXPECT(CGPointEqualToPoint(layer.point, CGPointZero));
    layer.point = CGPointMake(3, 4);
    EXPECT(CGPointEqualToPoint(layer.point, CGPointMake(3, 4)));
    EXPECT([[layer valueForKeyPath: @"point.x"] doubleValue] == 3);
    [layer setValue: @9 forKeyPath: @"point.x"];
    EXPECT(CGPointEqualToPoint(layer.point, CGPointMake(9, 4)));
    layer.rect = CGRectMake(5, 6, 7, 8);
    EXPECT([[layer valueForKeyPath: @"rect.size.width"] doubleValue] == 7);
    [layer setValue: @1 forKeyPath: @"rect.origin.y"];
    EXPECT(CGRectEqualToRect(layer.rect, CGRectMake(5, 1, 7, 8)));
    layer.rect = CGRectMake(5, 6, 7, 8);
    EXPECT(CGRectEqualToRect(layer.rect, CGRectMake(5, 6, 7, 8)));
    EXPECT(CGRectEqualToRect(NSRectToCGRect([[layer valueForKey: @"rect"] rectValue]), layer.rect));
    EXPECT(CATransform3DIsIdentity(layer.transform3D));
    layer.transform3D = CATransform3DMakeScale(2, 3, 4);
    EXPECT(layer.transform3D.m11 == 2 && layer.transform3D.m22 == 3 && layer.transform3D.m44 == 1);
    EXPECT(CGAffineTransformIsIdentity(layer.affine));
    layer.affine = CGAffineTransformMakeScale(2, 3);
    EXPECT(layer.affine.a == 2 && layer.affine.d == 3);

    BOOL raised = NO;
    @try {
        layer.pair = (Pair){1, 2};
    } @catch (NSException *exception) {
        raised = YES;
    }
    EXPECT(raised); // a layer cannot hold a struct of the program
}

static void testObjects(void) {
    TestLayer *layer = [TestLayer layer];
    Copied *object = [[Copied alloc] init];
    NSUInteger count = [object retainCount];

    EXPECT(layer.kept == nil);
    layer.assigned = object;
    EXPECT(layer.assigned == object && [layer valueForKey: @"assigned"] == object);
    EXPECT([object retainCount] == count);
    layer.kept = object;
    EXPECT(layer.kept == object && copies == 0);
    EXPECT([object retainCount] > count);
    layer.copied = object;
    EXPECT(layer.copied != object && layer.copied != nil && copies == 1);
    layer.kept = nil;
    EXPECT(layer.kept == nil);

    // Equal objects: kept ones are not replaced, others are
    NSMutableArray *first = [NSMutableArray array], *second = [NSMutableArray array];
    layer.kept = first;
    layer.kept = second;
    EXPECT(layer.kept == first);
    layer.assigned = first;
    layer.assigned = second;
    EXPECT(layer.assigned == second);
    NSObject *gone = [[NSObject alloc] init];
    layer.assigned = gone;
    [gone release];
    layer.assigned = nil;
    EXPECT(layer.assigned == nil);
    layer.kept = [NSNull null];
    EXPECT(layer.kept == [NSNull null]);

    CGPathRef path = CGPathCreateWithRect(CGRectMake(0, 0, 1, 1), NULL);
    layer.path = path;
    CGPathRelease(path);
    EXPECT(layer.path == path && [layer valueForKey: @"path"] == (id) path);

    CGColorRef red = CGColorCreateGenericRGB(1, 0, 0, 1);
    layer.color = red;
    CGColorRelease(red);
    EXPECT(layer.color == red && [layer valueForKey: @"color"] == (id) red);
    layer.color = NULL;
    EXPECT(layer.color == NULL);
    [object release];
}

static void testDefaults(void) {
    TestLayer *layer = [TestLayer layer];

    EXPECT(layer.withDefault == 7.5 && [layer.word isEqualToString: @"word"]);
    // Setting nil is not a return to the default
    layer.word = nil;
    EXPECT(layer.word == nil);
    [layer setValue: nil forKey: @"withDefault"];
    EXPECT(layer.withDefault == 0);
    EXPECT([layer valueForKey: @"progress"] != nil && [layer valueForKey: @"kept"] == nil);
    [layer setValue: @"12" forKey: @"progress"];
    EXPECT(layer.progress == 12);

    SubLayer *sub = [SubLayer layer];
    sub.more = 1;
    sub.progress = 2;
    EXPECT(sub.more == 1 && sub.progress == 2);
}

static void testChanges(void) {
    TestLayer *layer = [TestLayer layer];
    NSArray *expected = @[@"action progress 1", @"will progress", @"did progress 2"];

    layer.progress = 0;
    EXPECT(!layer.needsDisplay);
    layer.anInt = 1;
    EXPECT(!layer.needsDisplay);
    layer.progress = 1;
    EXPECT(layer.needsDisplay);

    events = [NSMutableArray array];
    layer.progress = 2;
    EXPECT([events isEqual: expected]);
    [events removeAllObjects];
    layer.progress = 2;
    EXPECT([events count] == 0);
    [layer setValue: @1 forKey: @"progress"];
    EXPECT([events count] == 3);
    events = nil;

    Observer *observer = [[Observer alloc] init];
    [layer addObserver: observer
            forKeyPath: @"progress"
               options: NSKeyValueObservingOptionNew | NSKeyValueObservingOptionOld
               context: NULL];
    layer.progress = 3;
    EXPECT(observer->count == 1 && observer->before == 1 && observer->after == 3);
    [layer setValue: @4 forKey: @"progress"];
    EXPECT(observer->count == 2 && observer->before == 3 && observer->after == 4);
    [layer removeObserver: observer forKeyPath: @"progress"];
    [observer release];
}

static void testCopies(void) {
    TestLayer *layer = [TestLayer layer];

    layer.progress = 5;
    TestLayer *copy = [[TestLayer alloc] initWithLayer: layer];
    EXPECT(copy.progress == 0 && copy.withDefault == 7.5);
    [copy release];

    layer.point = CGPointMake(1, 2);
    layer.affine = CGAffineTransformMakeScale(2, 3);
    layer.kept = @"kept";
    layer.assigned = @"assigned";
    copy = [NSKeyedUnarchiver unarchiveObjectWithData: [NSKeyedArchiver archivedDataWithRootObject: layer]];
    EXPECT(copy.progress == 5 && copy.point.y == 2 && copy.affine.d == 3);
    EXPECT([copy.kept isEqual: @"kept"] && copy.assigned == nil && copy.withDefault == 7.5);

    // A presentation layer has the values, already in -initWithLayer:
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 50, 50)
                                                   styleMask: NSWindowStyleMaskBorderless
                                                     backing: NSBackingStoreBuffered
                                                       defer: NO];
    NSView *view = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 50, 50)] autorelease];
    view.layer = [CALayer layer];
    view.wantsLayer = YES;
    window.contentView = view;
    [window orderFront: nil];
    [view.layer addSublayer: layer];
    [CATransaction flush];

    TestLayer *shown = [layer presentationLayer];
    EXPECT(shown != nil && shown != layer && shown.progress == 5 && shown.seenByInit == 5);
    copy = [[TestLayer alloc] initWithLayer: layer];
    EXPECT(copy.progress == 0);
    [copy release];
    copy = [[TestLayer alloc] initWithLayer: shown];
    EXPECT(copy.progress == 0);
    [copy release];
    layer.progress = 6;
    EXPECT(shown.progress == 5);
    EXPECT([[layer animationKeys] count] == 0); // no implicit animation
    [window close];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        testTypes();
        testObjects();
        testDefaults();
        testChanges();
        testCopies();
    }
    puts(failures == 0 ? "PASSED" : "FAILED");
    return failures != 0;
}
