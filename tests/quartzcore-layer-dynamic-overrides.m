// CFLAGS: -fno-objc-arc -framework Foundation -framework QuartzCore -framework CoreGraphics
// Dynamic properties of a CALayer subclass whose own subclass overrides accessors, and which of
// them are archived. The expected values were observed on macOS 26.7.3.
#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#include <stdio.h>

static int failures;
#define EXPECT(condition)                                                                          \
    do {                                                                                           \
        if (!(condition)) {                                                                        \
            printf("FAIL line %d: %s\n", __LINE__, #condition);                                    \
            failures++;                                                                            \
        }                                                                                          \
    } while (0)

@protocol Marker
@end

@interface Plain : NSObject
@end
@implementation Plain
@end

@interface Secure : NSObject <NSSecureCoding, Marker>
@end
@implementation Secure
+ (BOOL) supportsSecureCoding {
    return YES;
}
- (void) encodeWithCoder: (NSCoder *) coder {
}
- (id) initWithCoder: (NSCoder *) coder {
    return [super init];
}
@end

@interface BaseLayer : CALayer
@property double progress, other, limited;
@property CGRect area;
@property(retain) id kept;
@property(retain) Secure<Marker> *marked;
@property(assign) id owner;
@property CGColorRef color;
@property CGColorSpaceRef space;
@property CGPoint *points;
@end

@implementation BaseLayer
@dynamic progress, other, limited, area, kept, marked, owner, color, space, points;
@end

static int asked, sets;

@interface SubLayer : BaseLayer
@end

@implementation SubLayer
- (double) progress {
    return MAX(0, [super progress]);
}
- (void) setOther: (double) value {
    sets++;
    [super setOther: value];
}
- (void) setLimited: (double) value {
    sets++;
}
- (void) setColor: (CGColorRef) value {
    sets++;
    [super setColor: value];
}
- (id<CAAction>) actionForKey: (NSString *) key {
    asked++;
    return (id) [NSNull null];
}
@end

@interface Watcher : NSObject {
@public
    int seen;
}
@end

@implementation Watcher
- (void) observeValueForKeyPath: (NSString *) path
                       ofObject: (id) object
                         change: (NSDictionary *) change
                        context: (void *) context {
    seen++;
}
@end

static int ownersLeft;

// Has a layer that points back to it, and reads that pointer while it goes away
@interface Owner : NSObject {
@public
    BaseLayer *layer;
}
@end

@implementation Owner
- (void) dealloc {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    EXPECT(layer.owner == self);
    [pool drain];
    layer.owner = nil;
    ownersLeft--;
    [super dealloc];
}
@end

static void testObservers(void) {
    for (NSString *key in @[ @"progress", @"other" ]) {
        SubLayer *layer = [SubLayer layer];
        Watcher *watcher = [[Watcher alloc] init];
        int own = [key isEqual: @"other"];

        [layer addObserver: watcher forKeyPath: key options: 0 context: NULL];
        asked = sets = 0;
        if (own)
            layer.other = 3;
        else
            layer.progress = 3;
        EXPECT(watcher->seen == 1 && asked == 1 && sets == own);
        [layer setValue: @4 forKey: key];
        EXPECT(watcher->seen == 2 && asked == 2 && sets == 2 * own);
        EXPECT([[layer valueForKey: key] doubleValue] == 4);
        [layer removeObserver: watcher forKeyPath: key];
        [watcher release];
    }
}

static void testValueCoding(void) {
    SubLayer *layer = [SubLayer layer];
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGFloat components[] = {1, 0, 0, 1};
    CGColorRef red = CGColorCreate(space, components);

    sets = 0;
    [layer setValue: nil forKey: @"limited"];
    EXPECT(sets == 1);
    layer.progress = 3;
    [layer setValue: nil forKey: @"progress"];
    EXPECT(layer.progress == 0);
    sets = 0;
    [layer setValue: (id) red forKey: @"color"];
    EXPECT(sets == 1 && layer.color == red);
    EXPECT([layer valueForKey: @"color"] == (id) red);
    CGColorRelease(red);
    CGColorSpaceRelease(space);
}

static BaseLayer *copyByArchive(BaseLayer *layer) {
    return [NSKeyedUnarchiver unarchiveObjectWithData: [NSKeyedArchiver archivedDataWithRootObject: layer]];
}

static void testArchive(void) {
    SubLayer *sub = [SubLayer layer];
    sub.progress = 3;
    sub.other = 4;
    BaseLayer *copy = copyByArchive(sub);
    EXPECT(copy.progress == 3 && copy.other == 4);

    BaseLayer *layer = [BaseLayer layer];
    layer.kept = [[[Secure alloc] init] autorelease];
    layer.marked = [[[Secure alloc] init] autorelease];
    copy = copyByArchive(layer);
    EXPECT([copy.kept isKindOfClass: [Secure class]] && [copy.marked isKindOfClass: [Secure class]]);
    layer.kept = @[ @1, @"x" ];
    EXPECT([copyByArchive(layer).kept isEqual: (@[ @1, @"x" ])]);

    // An object that cannot be archived does not keep the layer from it.
    layer.kept = [[[Plain alloc] init] autorelease];
    layer.progress = 2;
    EXPECT(copyByArchive(layer).progress == 2);
    layer.kept = @[ @1, [[[Plain alloc] init] autorelease] ];
    EXPECT(copyByArchive(layer).progress == 2);
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    layer.space = space;
    EXPECT(layer.space == space);
    EXPECT(copyByArchive(layer).progress == 2);
    CGColorSpaceRelease(space);
}

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];

    testObservers();
    testValueCoding();
    testArchive();

    Owner *owner = [[Owner alloc] init];
    ownersLeft = 1;
    owner->layer = [BaseLayer layer];
    owner->layer.owner = owner;
    [owner release];
    EXPECT(ownersLeft == 0);
    printf("pointer to a struct has an accessor: %d\n", [[BaseLayer layer] respondsToSelector: @selector(setPoints:)]);

    [pool drain];
    printf(failures ? "FAILED\n" : "PASSED\n");
    return failures != 0;
}
