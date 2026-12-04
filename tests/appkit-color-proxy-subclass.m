/*
 * Copyright (C) 2026 Darling Developers
 *
 * Regression test for NSDynamicNamedColor delegation, NSColor colorUsingColorSpaceName:device:
 * bridge, +contentBackgroundColor, and +scrubberTexturedBackgroundColor.
 */
#import <AppKit/AppKit.h>
#import <objc/message.h>
#import <objc/runtime.h>
#include <math.h>
#include <stdio.h>
#include <string.h>

@interface NSColor (ProxySubclassTestCompat)
+ (NSColor *) contentBackgroundColor;
+ (NSColor *) scrubberTexturedBackgroundColor;
- (NSColor *) _resolvedColor;
@end

@interface NSObject (DynamicTargetCustomSelectorTest)
- (NSString *) proxyTestCustomSelector;
@end

@interface CustomTargetColorForForwardTest : NSColor {
    NSColor *_inner;
}
- (instancetype) initWithInner: (NSColor *) inner;
@end

@implementation CustomTargetColorForForwardTest
- (instancetype) initWithInner: (NSColor *) inner {
    self = [super init];
    if (self != nil)
        _inner = [inner retain];
    return self;
}
- (void) dealloc {
    [_inner release];
    [super dealloc];
}
- (NSColorSpaceName) colorSpaceName { return [_inner colorSpaceName]; }
- (CGColorRef) CGColor { return [_inner CGColor]; }
- (void) getRed: (CGFloat *) r green: (CGFloat *) g blue: (CGFloat *) b alpha: (CGFloat *) a {
    [_inner getRed: r green: g blue: b alpha: a];
}
- (NSColor *) colorUsingColorSpaceName: (NSColorSpaceName) cs device: (NSDictionary *) dev {
    return [_inner colorUsingColorSpaceName: cs device: dev];
}
- (void) setFill { [_inner setFill]; }
- (void) setStroke { [_inner setStroke]; }
- (NSString *) proxyTestCustomSelector { return @"forwarded-ok"; }
@end

static int gFailures = 0;

#define CHECK(cond, ...) \
    do { \
        if (!(cond)) { \
            gFailures++; \
            printf("FAIL line %d: ", __LINE__); \
            printf(__VA_ARGS__); \
            printf("\n"); \
        } \
    } while (0)

static BOOL near(CGFloat a, CGFloat b, CGFloat tol) {
    return fabs((double)(a - b)) <= (double)tol;
}

static BOOL checkRGBA(NSColor *c, CGFloat er, CGFloat eg, CGFloat eb, CGFloat ea) {
    if (c == nil)
        return NO;
    CGFloat r = -1, g = -1, b = -1, a = -1;
    [c getRed: &r green: &g blue: &b alpha: &a];
    return near(r, er, 0.002) && near(g, eg, 0.002) &&
           near(b, eb, 0.002) && near(a, ea, 0.002);
}

static BOOL raisesException(void (^block)(void), NSString *expectedName) {
    @try {
        block();
    }
    @catch (NSException *ex) {
        if (expectedName != nil)
            return [[ex name] isEqualToString: expectedName];
        return YES;
    }
    return NO;
}

static void renderFillStrokeAndSetCheck(NSColor *color, uint8_t *outFillPixel,
                                        uint8_t *outStrokePixel, uint8_t *outSetPixel)
{
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    uint8_t buf[4 * 4 * 4];
    memset(buf, 0, sizeof(buf));
    CGContextRef ctx = CGBitmapContextCreate(buf, 4, 4, 8, 16, cs,
                                             kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    NSGraphicsContext *gc = [NSGraphicsContext graphicsContextWithGraphicsPort: ctx flipped: NO];
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext: gc];

    [[NSColor blackColor] setFill];
    [color setFill];
    CGContextFillRect(ctx, CGRectMake(0, 0, 4, 4));
    memcpy(outFillPixel, &buf[0], 4);

    memset(buf, 0, sizeof(buf));
    [[NSColor blackColor] setStroke];
    [color setStroke];
    CGContextSetLineWidth(ctx, 2.0);
    CGContextStrokeRect(ctx, CGRectMake(0.5, 0.5, 3.0, 3.0));
    memcpy(outStrokePixel, &buf[0], 4);

    memset(buf, 0, sizeof(buf));
    [[NSColor blackColor] set];
    [color set];
    CGContextFillRect(ctx, CGRectMake(0, 0, 4, 4));
    memcpy(outSetPixel, &buf[0], 4);

    [NSGraphicsContext restoreGraphicsState];
    CGContextRelease(ctx);
    CGColorSpaceRelease(cs);
}

static const void *kResolverBlockKey = &kResolverBlockKey;
static const void *kCatalogNameKey = &kCatalogNameKey;
static const void *kColorNameKey = &kColorNameKey;

static id dynamicResolvedColorIMP(id self, SEL _cmd) {
    (void) _cmd;
    NSColor *(^block)(id) = objc_getAssociatedObject(self, kResolverBlockKey);
    return block != nil ? block(self) : nil;
}

static id dynamicCatalogNameIMP(id self, SEL _cmd) {
    id val = objc_getAssociatedObject(self, kCatalogNameKey);
    if (val != nil)
        return val;
    struct objc_super sup = { self, class_getSuperclass(object_getClass(self)) };
    return ((id (*)(struct objc_super *, SEL))objc_msgSendSuper)(&sup, _cmd);
}

static id dynamicColorNameIMP(id self, SEL _cmd) {
    id val = objc_getAssociatedObject(self, kColorNameKey);
    if (val != nil)
        return val;
    struct objc_super sup = { self, class_getSuperclass(object_getClass(self)) };
    return ((id (*)(struct objc_super *, SEL))objc_msgSendSuper)(&sup, _cmd);
}

static Class ensureDynamicNamedSubclass(void) {
    static Class subCls = Nil;
    if (subCls != Nil)
        return subCls;
    Class base = NSClassFromString(@"NSDynamicNamedColor");
    if (base == Nil)
        return Nil;
    subCls = objc_allocateClassPair(base, "TestDynamicNamedColorSubclass", 0);
    class_addMethod(subCls, sel_registerName("resolvedColor"), (IMP) dynamicResolvedColorIMP, "@@:");
    class_addMethod(subCls, sel_registerName("catalogNameComponent"), (IMP) dynamicCatalogNameIMP, "@@:");
    class_addMethod(subCls, sel_registerName("colorNameComponent"), (IMP) dynamicColorNameIMP, "@@:");
    objc_registerClassPair(subCls);
    return subCls;
}

static NSColor *makeDynamicNamedColor(NSColor *(^resolver)(id selfObj)) {
    Class cls = ensureDynamicNamedSubclass();
    if (cls == Nil)
        return nil;
    NSColor *obj = [[[cls alloc] init] autorelease];
    objc_setAssociatedObject(obj, kResolverBlockKey, resolver, OBJC_ASSOCIATION_COPY_NONATOMIC);
    return obj;
}

@interface OnlyColorUsingSpaceColor : NSColor
@end

@implementation OnlyColorUsingSpaceColor
- (NSColor *) colorUsingColorSpace: (NSColorSpace *) space {
    if ([[space CGColorSpace] ? space : nil colorSpaceModel] == NSColorSpaceModelCMYK)
        return nil;
    return [NSColor colorWithSRGBRed: 0.25 green: 0.50 blue: 0.75 alpha: 0.80];
}
@end

@interface RecursiveSuperSpaceColor : NSColor
@end

@implementation RecursiveSuperSpaceColor
- (NSColor *) colorUsingColorSpace: (NSColorSpace *) space {
    return [super colorUsingColorSpace: space];
}
@end

@interface BrokenAbstractColor : NSColor
@end

@implementation BrokenAbstractColor
@end

static void testDynamicNamedColorDelegation(void) {
    CHECK(NSClassFromString(@"NSDynamicNamedColor") != Nil, "NSDynamicNamedColor class exists");
    CHECK(NSClassFromString(@"NSCatalogColor") != Nil, "NSCatalogColor class exists");

    NSColor *dyn = makeDynamicNamedColor(^NSColor *(id selfObj) {
        (void) selfObj;
        NSAppearance *app = [NSAppearance currentAppearance];
        if ([[app name] isEqualToString: NSAppearanceNameDarkAqua])
            return [NSColor colorWithSRGBRed: 0.1 green: 0.2 blue: 0.9 alpha: 0.5];
        return [NSColor colorWithSRGBRed: 0.9 green: 0.3 blue: 0.1 alpha: 0.8];
    });
    CHECK(dyn != nil, "created NSDynamicNamedColor subclass instance");
    CHECK([dyn type] == NSColorTypeCatalog, "NSDynamicNamedColor type is catalog");

    [NSAppearance setCurrentAppearance: [NSAppearance appearanceNamed: NSAppearanceNameAqua]];
    CHECK(checkRGBA(dyn, 0.9, 0.3, 0.1, 0.8), "Aqua getRed:green:blue:alpha:");
    CHECK(near([dyn redComponent], 0.9, 0.002), "Aqua redComponent");
    CHECK(near([dyn greenComponent], 0.3, 0.002), "Aqua greenComponent");
    CHECK(near([dyn blueComponent], 0.1, 0.002), "Aqua blueComponent");
    CHECK(near([dyn alphaComponent], 0.8, 0.002), "Aqua alphaComponent");
    CHECK([[dyn colorSpaceName] isEqualToString: [[NSColor colorWithSRGBRed: 0.9 green: 0.3 blue: 0.1 alpha: 0.8] colorSpaceName]],
          "Aqua colorSpaceName");
    CHECK([dyn colorSpace] != nil, "Aqua colorSpace");
    CHECK([dyn CGColor] != NULL, "Aqua CGColor");
    CHECK([dyn numberOfComponents] == 4, "Aqua numberOfComponents");
    CHECK([dyn catalogNameComponent] == nil, "sRGB target does not return empty catalogNameComponent");
    CHECK([dyn colorNameComponent] == nil, "sRGB target returns nil colorNameComponent");
    CHECK([dyn _resolvedColor] != nil && checkRGBA([dyn _resolvedColor], 0.9, 0.3, 0.1, 0.8),
          "Aqua _resolvedColor");
    CHECK([dyn colorWithSystemEffect: NSColorSystemEffectDisabled] != nil,
          "NSDynamicNamedColor colorWithSystemEffect:");
    CHECK([dyn blendedColorWithFraction: 0.5 ofColor: [NSColor whiteColor]] != nil,
          "NSDynamicNamedColor blendedColorWithFraction:ofColor:");

    CGFloat comps[4] = {0};
    [dyn getComponents: comps];
    CHECK(near(comps[0], 0.9, 0.002) && near(comps[3], 0.8, 0.002), "Aqua getComponents:");

    CGFloat h = -1, s = -1, b = -1, a = -1;
    [dyn getHue: &h saturation: &s brightness: &b alpha: &a];
    CHECK(h >= 0.0 && s > 0.0 && b > 0.0 && near(a, 0.8, 0.002), "Aqua getHue:");
    CHECK(near([dyn hueComponent], h, 0.002), "Aqua hueComponent");
    CHECK(near([dyn saturationComponent], s, 0.002), "Aqua saturationComponent");
    CHECK(near([dyn brightnessComponent], b, 0.002), "Aqua brightnessComponent");

    CHECK(checkRGBA([dyn colorUsingColorSpace: [NSColorSpace sRGBColorSpace]], 0.9, 0.3, 0.1, 0.8),
          "Aqua colorUsingColorSpace:");
    CHECK(checkRGBA([dyn colorUsingColorSpaceName: NSCalibratedRGBColorSpace], 0.9, 0.3, 0.1, 0.8),
          "Aqua colorUsingColorSpaceName:");
    CHECK(checkRGBA([dyn colorUsingColorSpaceName: NSDeviceRGBColorSpace device: nil], 0.9, 0.3, 0.1, 0.8),
          "Aqua colorUsingColorSpaceName:device:");
    CHECK(checkRGBA([dyn colorUsingType: NSColorTypeComponentBased], 0.9, 0.3, 0.1, 0.8),
          "Aqua colorUsingType:component");
    CHECK([dyn colorUsingType: NSColorTypeCatalog] == dyn, "colorUsingType:catalog returns self");
    CHECK(checkRGBA([dyn colorWithAlphaComponent: 0.25], 0.9, 0.3, 0.1, 0.25),
          "Aqua colorWithAlphaComponent:0.25");
    CHECK(checkRGBA([dyn colorWithAlphaComponent: 1.0], 0.9, 0.3, 0.1, 1.0),
          "Aqua colorWithAlphaComponent:1.0");

    // Keyed archive round-trip for sRGB target
    NSData *srgbArch = [NSKeyedArchiver archivedDataWithRootObject: dyn];
    NSColor *srgbUnarch = [NSKeyedUnarchiver unarchiveObjectWithData: srgbArch];
    CHECK(checkRGBA(srgbUnarch, 0.9, 0.3, 0.1, 0.8), "keyed archive round-trip for sRGB NSDynamicNamedColor");

    // Switch to DarkAqua dynamically
    [NSAppearance setCurrentAppearance: [NSAppearance appearanceNamed: NSAppearanceNameDarkAqua]];
    CHECK(checkRGBA(dyn, 0.1, 0.2, 0.9, 0.5), "DarkAqua dynamic resolution");
    CHECK(near([dyn alphaComponent], 0.5, 0.002), "DarkAqua alphaComponent");
    CHECK(checkRGBA([dyn colorUsingColorSpaceName: NSCalibratedRGBColorSpace device: nil], 0.1, 0.2, 0.9, 0.5),
          "DarkAqua colorUsingColorSpaceName:device:");
    [NSAppearance setCurrentAppearance: [NSAppearance appearanceNamed: NSAppearanceNameAqua]];

    // set / setFill / setStroke rendering
    NSColor *opaqueRedDyn = makeDynamicNamedColor(^NSColor *(id selfObj) {
        (void) selfObj;
        return [NSColor colorWithDeviceRed: 1.0 green: 0.0 blue: 0.0 alpha: 1.0];
    });
    uint8_t fillPx[4] = {0}, strokePx[4] = {0}, setPx[4] = {0};
    renderFillStrokeAndSetCheck(opaqueRedDyn, fillPx, strokePx, setPx);
    CHECK(fillPx[0] > 240 && fillPx[1] < 10 && fillPx[2] < 10 && fillPx[3] > 240,
          "dynamic setFill rendered red (%u,%u,%u,%u)", fillPx[0], fillPx[1], fillPx[2], fillPx[3]);
    CHECK(strokePx[0] > 240 && strokePx[1] < 10 && strokePx[2] < 10 && strokePx[3] > 240,
          "dynamic setStroke rendered red (%u,%u,%u,%u)", strokePx[0], strokePx[1], strokePx[2], strokePx[3]);
    CHECK(setPx[0] > 240 && setPx[1] < 10 && setPx[2] < 10 && setPx[3] > 240,
          "dynamic set rendered red (%u,%u,%u,%u)", setPx[0], setPx[1], setPx[2], setPx[3]);

    // Grayscale + CMYK delegation
    NSColor *grayDyn = makeDynamicNamedColor(^NSColor *(id selfObj) {
        (void) selfObj;
        return [NSColor colorWithDeviceWhite: 0.4 alpha: 0.9];
    });
    CGFloat w = -1, wa = -1;
    [grayDyn getWhite: &w alpha: &wa];
    CHECK(near(w, 0.4, 0.002) && near(wa, 0.9, 0.002), "dynamic getWhite:alpha:");
    CHECK(near([grayDyn whiteComponent], 0.4, 0.002), "dynamic whiteComponent");

    NSColor *cmykDyn = makeDynamicNamedColor(^NSColor *(id selfObj) {
        (void) selfObj;
        return [NSColor colorWithDeviceCyan: 0.1 magenta: 0.2 yellow: 0.3 black: 0.4 alpha: 0.9];
    });
    CGFloat cc = -1, mm = -1, yy = -1, kk = -1, ca = -1;
    [cmykDyn getCyan: &cc magenta: &mm yellow: &yy black: &kk alpha: &ca];
    CHECK(near(cc, 0.1, 0.002) && near(mm, 0.2, 0.002) && near(yy, 0.3, 0.002) &&
          near(kk, 0.4, 0.002) && near(ca, 0.9, 0.002), "dynamic getCyan:...");
    CHECK(near([cmykDyn cyanComponent], 0.1, 0.002), "dynamic cyanComponent");
    CHECK(near([cmykDyn magentaComponent], 0.2, 0.002), "dynamic magentaComponent");
    CHECK(near([cmykDyn yellowComponent], 0.3, 0.002), "dynamic yellowComponent");
    CHECK(near([cmykDyn blackComponent], 0.4, 0.002), "dynamic blackComponent");

    // Pattern delegation
    NSImage *img = [[[NSImage alloc] initWithSize: NSMakeSize(2, 2)] autorelease];
    NSColor *patDyn = makeDynamicNamedColor(^NSColor *(id selfObj) {
        (void) selfObj;
        return [NSColor colorWithPatternImage: img];
    });
    CHECK([patDyn patternImage] == img, "dynamic patternImage");
    CHECK([patDyn CGColor] != NULL, "dynamic pattern CGColor");
    CHECK([patDyn colorUsingColorSpaceName: NSCalibratedRGBColorSpace device: nil] == nil,
          "dynamic pattern colorUsingColorSpaceName: returns nil");
    CHECK([patDyn colorUsingColorSpace: [NSColorSpace sRGBColorSpace]] == nil,
          "dynamic pattern colorUsingColorSpace: returns nil");

    // Catalog backing ([NSColor textColor]) + archiving
    NSColor *catDyn = makeDynamicNamedColor(^NSColor *(id selfObj) {
        (void) selfObj;
        return [NSColor textColor];
    });
    CHECK([[catDyn catalogNameComponent] isEqualToString: @"System"], "catalog target catalogNameComponent");
    CHECK([[catDyn colorNameComponent] isEqualToString: @"textColor"], "catalog target colorNameComponent");
    CHECK([[catDyn localizedCatalogNameComponent] isEqualToString: @"Developer"],
          "catalog target localizedCatalogNameComponent");
    CHECK([[catDyn localizedColorNameComponent] isEqualToString: @"textColor"],
          "catalog target localizedColorNameComponent");
    CHECK([catDyn colorUsingType: NSColorTypeComponentBased] != nil,
          "catalog target colorUsingType:component");
    CHECK([catDyn CGColor] != NULL, "catalog target CGColor");
    NSData *catArch = [NSKeyedArchiver archivedDataWithRootObject: catDyn];
    NSColor *catUnarch = [NSKeyedUnarchiver unarchiveObjectWithData: catArch];
    CHECK(catUnarch != nil && [[catUnarch colorNameComponent] isEqualToString: @"textColor"],
          "catalog target keyed archive round-trip");

    // Named NSDynamicNamedColor subclass resolving to component RGB preserves catalog/color names
    NSColor *namedDyn = makeDynamicNamedColor(^NSColor *(id selfObj) {
        (void) selfObj;
        return [NSColor redColor];
    });
    objc_setAssociatedObject(namedDyn, kCatalogNameKey, @"MyCatalog", OBJC_ASSOCIATION_COPY_NONATOMIC);
    objc_setAssociatedObject(namedDyn, kColorNameKey, @"BrandRed", OBJC_ASSOCIATION_COPY_NONATOMIC);
    CHECK([[namedDyn localizedCatalogNameComponent] isEqualToString: @"MyCatalog"],
          "named dynamic localizedCatalogNameComponent");
    CHECK([[namedDyn localizedColorNameComponent] isEqualToString: @"BrandRed"],
          "named dynamic localizedColorNameComponent");
    NSData *namedArch = [NSKeyedArchiver archivedDataWithRootObject: namedDyn];
    NSColor *namedUnarch = [NSKeyedUnarchiver unarchiveObjectWithData: namedArch];
    CHECK(namedUnarch != nil && [[namedUnarch catalogNameComponent] isEqualToString: @"MyCatalog"] &&
          [[namedUnarch colorNameComponent] isEqualToString: @"BrandRed"],
          "named dynamic keyed archive preserves catalog/color names");

    // NSColor_dynamic wrapping NSDynamicNamedColor and vice versa
    NSColor *innerDyn = makeDynamicNamedColor(^NSColor *(id selfObj) {
        (void) selfObj;
        return [NSColor colorWithSRGBRed: 0.2 green: 0.7 blue: 0.5 alpha: 0.9];
    });
    NSColor *providerWrappingDyn = [NSColor colorWithName: @"wrappedDyn"
                                          dynamicProvider: ^NSColor *(NSAppearance *app) {
                                              (void) app;
                                              return innerDyn;
                                          }];
    CHECK([providerWrappingDyn _resolvedColor] != nil &&
          checkRGBA([providerWrappingDyn _resolvedColor], 0.2, 0.7, 0.5, 0.9),
          "NSColor_dynamic unwraps NSDynamicNamedColor in _resolvedColor");
    CHECK(checkRGBA([providerWrappingDyn colorUsingType: NSColorTypeComponentBased], 0.2, 0.7, 0.5, 0.9),
          "NSColor_dynamic wrapping NSDynamicNamedColor colorUsingType:component");

    NSColor *dynWrappingProvider = makeDynamicNamedColor(^NSColor *(id selfObj) {
        (void) selfObj;
        return [NSColor colorWithName: @"innerProvider"
                      dynamicProvider: ^NSColor *(NSAppearance *app) {
                          return [[app name] isEqualToString: NSAppearanceNameDarkAqua]
                                     ? [NSColor colorWithSRGBRed: 0.3 green: 0.4 blue: 0.5 alpha: 1.0]
                                     : [NSColor colorWithSRGBRed: 0.7 green: 0.6 blue: 0.5 alpha: 1.0];
                      }];
    });
    CHECK([[dynWrappingProvider colorNameComponent] isEqualToString: @"innerProvider"],
          "NSDynamicNamedColor wrapping NSColor_dynamic colorNameComponent");
    CHECK([dynWrappingProvider catalogNameComponent] == nil,
          "NSDynamicNamedColor wrapping NSColor_dynamic catalogNameComponent is nil");
    NSData *provArch = [NSKeyedArchiver archivedDataWithRootObject: dynWrappingProvider];
    NSColor *provUnarch = [NSKeyedUnarchiver unarchiveObjectWithData: provArch];
    CHECK(checkRGBA([provUnarch colorUsingColorSpaceName: NSCalibratedRGBColorSpace], 0.7, 0.6, 0.5, 1.0),
          "NSDynamicNamedColor wrapping NSColor_dynamic archive round-trip");

    // respondsToSelector: and forwardingTargetForSelector:
    CustomTargetColorForForwardTest *customTarget =
        [[[CustomTargetColorForForwardTest alloc] initWithInner: [NSColor redColor]] autorelease];
    NSColor *fwdDyn = makeDynamicNamedColor(^NSColor *(id selfObj) {
        (void) selfObj;
        return customTarget;
    });
    CHECK([fwdDyn respondsToSelector: @selector(proxyTestCustomSelector)],
          "NSDynamicNamedColor respondsToSelector: forwards to resolved target");
    CHECK([[fwdDyn proxyTestCustomSelector] isEqualToString: @"forwarded-ok"],
          "NSDynamicNamedColor forwardingTargetForSelector: forwards custom selector");
}

static void testDynamicNamedColorEdgeCases(void) {
    NSColor *nilDyn = makeDynamicNamedColor(^NSColor *(id selfObj) {
        (void) selfObj;
        return nil;
    });
    CHECK([nilDyn colorSpaceName] == nil, "nil resolvedColor colorSpaceName");
    CHECK([nilDyn colorSpace] == nil, "nil resolvedColor colorSpace");
    CHECK([nilDyn CGColor] == NULL, "nil resolvedColor CGColor");
    CHECK([nilDyn numberOfComponents] == 0, "nil resolvedColor numberOfComponents");
    CHECK([nilDyn alphaComponent] == 0.0, "nil resolvedColor alphaComponent");
    CHECK([nilDyn redComponent] == 0.0, "nil resolvedColor redComponent");
    CGFloat r = 9.0, g = 9.0, b = 9.0, a = 9.0;
    [nilDyn getRed: &r green: &g blue: &b alpha: &a];
    CHECK(r == 0.0 && g == 0.0 && b == 0.0 && a == 0.0, "nil resolvedColor getRed: zeroes out-pointers");
    CHECK([nilDyn colorUsingColorSpace: [NSColorSpace sRGBColorSpace]] == nil,
          "nil resolvedColor colorUsingColorSpace:");
    CHECK([nilDyn colorUsingColorSpaceName: NSCalibratedRGBColorSpace device: nil] == nil,
          "nil resolvedColor colorUsingColorSpaceName:device:");
    CHECK([nilDyn colorUsingType: NSColorTypeComponentBased] == nil,
          "nil resolvedColor colorUsingType:component");
    CHECK([nilDyn colorWithAlphaComponent: 0.5] == nil, "nil resolvedColor colorWithAlphaComponent:");
    CHECK(![nilDyn respondsToSelector: @selector(proxyTestCustomSelector)],
          "nil resolvedColor respondsToSelector: returns NO");
    [nilDyn set];
    [nilDyn setFill];
    [nilDyn setStroke];
    CHECK(raisesException(^{ (void)[nilDyn performSelector: @selector(proxyTestCustomSelector)]; },
                          NSInvalidArgumentException),
          "nil resolvedColor unrecognized selector raises doesNotRecognizeSelector");
    CHECK(raisesException(^{ (void)[NSKeyedArchiver archivedDataWithRootObject: nilDyn]; },
                          NSInvalidArgumentException),
          "nil resolvedColor encodeWithCoder raises NSInvalidArgumentException");

    // self-returning resolvedColor recursion guard
    NSColor *selfDyn = makeDynamicNamedColor(^NSColor *(id selfObj) {
        return (NSColor *) selfObj;
    });
    CHECK([selfDyn colorSpaceName] == nil, "self resolvedColor colorSpaceName guarded");
    CHECK([selfDyn CGColor] == NULL, "self resolvedColor CGColor guarded");
    CHECK([selfDyn colorUsingColorSpaceName: NSCalibratedRGBColorSpace device: nil] == nil,
          "self resolvedColor colorUsingColorSpaceName: guarded");

    // Two-node and tail cycle A -> B -> C -> B recursion guard
    __block NSColor *tailC = nil;
    NSColor *tailB = makeDynamicNamedColor(^NSColor *(id selfObj) {
        (void) selfObj;
        return tailC;
    });
    tailC = makeDynamicNamedColor(^NSColor *(id selfObj) {
        (void) selfObj;
        return tailB;
    });
    NSColor *tailA = makeDynamicNamedColor(^NSColor *(id selfObj) {
        (void) selfObj;
        return tailB;
    });
    CHECK([tailA CGColor] == NULL, "tail cycle A -> B -> C -> B guarded");
    CHECK([tailA colorUsingColorSpaceName: NSCalibratedRGBColorSpace device: nil] == nil,
          "tail cycle colorUsingColorSpaceName guarded");

    // Cross-class cycle: NSDynamicNamedColor -> NSColor_dynamic -> NSDynamicNamedColor
    __block NSColor *crossDyn = nil;
    NSColor *crossProvider = [NSColor colorWithName: @"crossCycle"
                                    dynamicProvider: ^NSColor *(NSAppearance *app) {
                                        (void) app;
                                        return crossDyn;
                                    }];
    crossDyn = makeDynamicNamedColor(^NSColor *(id selfObj) {
        (void) selfObj;
        return crossProvider;
    });
    CHECK([crossDyn _resolvedColor] == nil, "cross-class cycle _resolvedColor returns nil cleanly");
    CHECK([crossDyn CGColor] == NULL, "cross-class cycle CGColor returns NULL cleanly");
    CHECK([crossDyn redComponent] == 0.0, "cross-class cycle redComponent returns 0.0 cleanly");

    // Chained NSDynamicNamedColor -> NSDynamicNamedColor -> concrete
    NSColor *innerDyn = makeDynamicNamedColor(^NSColor *(id selfObj) {
        (void) selfObj;
        return [NSColor colorWithSRGBRed: 0.2 green: 0.8 blue: 0.4 alpha: 0.7];
    });
    NSColor *outerDyn = makeDynamicNamedColor(^NSColor *(id selfObj) {
        (void) selfObj;
        return innerDyn;
    });
    CHECK(checkRGBA(outerDyn, 0.2, 0.8, 0.4, 0.7), "chained NSDynamicNamedColor resolution");

    // Throwing resolvedColor must unwind active stack cleanly
    NSColor *throwDyn = makeDynamicNamedColor(^NSColor *(id selfObj) {
        (void) selfObj;
        [NSException raise: @"DynamicResolveTestException" format: @"boom"];
        return nil;
    });
    CHECK(raisesException(^{ (void)[throwDyn CGColor]; }, @"DynamicResolveTestException"),
          "throwing resolvedColor propagates exception");
    CHECK(checkRGBA(outerDyn, 0.2, 0.8, 0.4, 0.7),
          "NSDynamicNamedColor active stack unwound cleanly after exception");

    // Base NSDynamicNamedColor and NSCatalogColor have no bogus "v@:" stub
    Class dynClass = NSClassFromString(@"NSDynamicNamedColor");
    Class catClass = NSClassFromString(@"NSCatalogColor");
    NSColor *baseDyn = [[[dynClass alloc] init] autorelease];
    NSColor *baseCat = [[[catClass alloc] init] autorelease];
    CHECK([baseDyn methodSignatureForSelector: @selector(proxyTestCustomSelector)] == nil,
          "NSDynamicNamedColor has no bogus v@: signature");
    CHECK([baseCat methodSignatureForSelector: @selector(proxyTestCustomSelector)] == nil,
          "NSCatalogColor has no bogus v@: signature");
}

static void testColorSpaceBridgeAndBrokenSubclasses(void) {
    OnlyColorUsingSpaceColor *onlyCS = [[[OnlyColorUsingSpaceColor alloc] init] autorelease];
    NSColor *calRGB = [onlyCS colorUsingColorSpaceName: NSCalibratedRGBColorSpace device: nil];
    CHECK(calRGB != nil && [[calRGB colorSpaceName] isEqualToString: NSCalibratedRGBColorSpace],
          "colorUsingColorSpace: bridge normalizes colorSpaceName to NSCalibratedRGBColorSpace");
    CHECK(checkRGBA(calRGB, 0.25, 0.50, 0.75, 0.80),
          "colorUsingColorSpace: bridge preserves RGBA in NSCalibratedRGBColorSpace");

    NSColor *devRGB = [onlyCS colorUsingColorSpaceName: NSDeviceRGBColorSpace device: nil];
    CHECK(devRGB != nil && [[devRGB colorSpaceName] isEqualToString: NSDeviceRGBColorSpace],
          "colorUsingColorSpace: bridge normalizes colorSpaceName to NSDeviceRGBColorSpace");
    CHECK([onlyCS colorUsingColorSpaceName: @"NoSuchColorSpaceName" device: nil] == nil,
          "colorUsingColorSpace: bridge returns nil for unknown space name");
    CHECK([onlyCS colorUsingColorSpaceName: nil device: nil] == onlyCS,
          "colorUsingColorSpace: bridge returns self for nil space name");
    CHECK([onlyCS colorUsingColorSpaceName: NSDeviceCMYKColorSpace device: nil] == nil,
          "colorUsingColorSpace: bridge respects subclass nil for unsupported CMYK");

    RecursiveSuperSpaceColor *recSuper = [[[RecursiveSuperSpaceColor alloc] init] autorelease];
    CHECK(raisesException(^{ (void)[recSuper colorUsingColorSpace: [NSColorSpace deviceRGBColorSpace]]; },
                          NSInvalidArgumentException),
          "super colorUsingColorSpace: loop terminates with NSInvalidArgumentException");

    BrokenAbstractColor *broken = [[[BrokenAbstractColor alloc] init] autorelease];
    CHECK(raisesException(^{ (void)[broken colorSpaceName]; }, NSInvalidArgumentException),
          "broken subclass colorSpaceName raises");
    CHECK(raisesException(^{ (void)[broken colorSpace]; }, NSInvalidArgumentException),
          "broken subclass colorSpace raises");
    CHECK(raisesException(^{ (void)[broken numberOfComponents]; }, NSInvalidArgumentException),
          "broken subclass numberOfComponents raises");
    CHECK(raisesException(^{ CGFloat c[4]; [broken getComponents: c]; }, NSInvalidArgumentException),
          "broken subclass getComponents: raises");
    CHECK(raisesException(^{ CGFloat w = 0; [broken getWhite: &w alpha: NULL]; }, NSInvalidArgumentException),
          "broken subclass getWhite: raises");
    CHECK(raisesException(^{ CGFloat r = 0; [broken getRed: &r green: NULL blue: NULL alpha: NULL]; },
                          NSInvalidArgumentException),
          "broken subclass getRed: raises");
    CHECK(raisesException(^{ CGFloat h = 0; [broken getHue: &h saturation: NULL brightness: NULL alpha: NULL]; },
                          NSInvalidArgumentException),
          "broken subclass getHue: raises");
    CHECK(raisesException(^{ CGFloat c = 0; [broken getCyan: &c magenta: NULL yellow: NULL black: NULL alpha: NULL]; },
                          NSInvalidArgumentException),
          "broken subclass getCyan: raises");
    CHECK(raisesException(^{ (void)[broken patternImage]; }, NSInvalidArgumentException),
          "broken subclass patternImage raises");
    CHECK(raisesException(^{ (void)[broken catalogNameComponent]; }, NSInvalidArgumentException),
          "broken subclass catalogNameComponent raises");
    CHECK(raisesException(^{ (void)[broken colorNameComponent]; }, NSInvalidArgumentException),
          "broken subclass colorNameComponent raises");
    CHECK(raisesException(^{ (void)[broken CGColor]; }, NSInvalidArgumentException),
          "broken subclass CGColor raises");
    CHECK(raisesException(^{ (void)[broken colorUsingColorSpaceName: NSCalibratedRGBColorSpace device: nil]; },
                          NSInvalidArgumentException),
          "broken subclass colorUsingColorSpaceName: raises");
    CHECK(raisesException(^{ (void)[broken colorUsingColorSpace: [NSColorSpace sRGBColorSpace]]; },
                          NSInvalidArgumentException),
          "broken subclass colorUsingColorSpace: raises");
    CHECK(raisesException(^{ [broken setFill]; }, NSInvalidArgumentException),
          "broken subclass setFill raises");
    CHECK(raisesException(^{ [broken setStroke]; }, NSInvalidArgumentException),
          "broken subclass setStroke raises");
    CHECK([broken colorUsingType: NSColorTypeComponentBased] == broken,
          "broken subclass colorUsingType:component returns self");
    CHECK([broken colorUsingType: NSColorTypeCatalog] == nil,
          "broken subclass colorUsingType:catalog returns nil");
}

static void testNewSystemColors(void) {
    [NSAppearance setCurrentAppearance: [NSAppearance appearanceNamed: NSAppearanceNameAqua]];
    NSColor *contentBg = [NSColor contentBackgroundColor];
    CHECK(contentBg != nil, "contentBackgroundColor non-nil");
    CHECK([contentBg type] == NSColorTypeCatalog, "contentBackgroundColor is catalog color");
    CHECK([[contentBg catalogNameComponent] isEqualToString: @"System"], "contentBackgroundColor catalog");
    CHECK([[contentBg colorNameComponent] isEqualToString: @"contentBackgroundColor"], "contentBackgroundColor name");
    CHECK(checkRGBA([contentBg colorUsingColorSpace: [NSColorSpace sRGBColorSpace]], 1.0, 1.0, 1.0, 1.0),
          "contentBackgroundColor light sRGB");

    NSColor *scrubberBg = [NSColor scrubberTexturedBackgroundColor];
    CHECK(scrubberBg != nil, "scrubberTexturedBackgroundColor non-nil");
    CHECK([scrubberBg type] == NSColorTypeCatalog, "scrubberTexturedBackgroundColor is catalog color");
    CHECK([[scrubberBg catalogNameComponent] isEqualToString: @"System"], "scrubberTexturedBackgroundColor catalog");
    CHECK([[scrubberBg colorNameComponent] isEqualToString: @"scrubberTexturedBackgroundColor"],
          "scrubberTexturedBackgroundColor name");
    CHECK(checkRGBA([scrubberBg colorUsingColorSpace: [NSColorSpace sRGBColorSpace]], 0.925, 0.925, 0.925, 1.0),
          "scrubberTexturedBackgroundColor light sRGB");

    [NSAppearance setCurrentAppearance: [NSAppearance appearanceNamed: NSAppearanceNameDarkAqua]];
    CHECK(checkRGBA([contentBg colorUsingColorSpace: [NSColorSpace sRGBColorSpace]], 0.118, 0.118, 0.118, 1.0),
          "contentBackgroundColor dark sRGB");
    CHECK(checkRGBA([scrubberBg colorUsingColorSpace: [NSColorSpace sRGBColorSpace]], 0.196, 0.196, 0.196, 1.0),
          "scrubberTexturedBackgroundColor dark sRGB");
    [NSAppearance setCurrentAppearance: [NSAppearance appearanceNamed: NSAppearanceNameAqua]];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        testDynamicNamedColorDelegation();
        testDynamicNamedColorEdgeCases();
        testColorSpaceBridgeAndBrokenSubclasses();
        testNewSystemColors();
    }
    if (gFailures > 0) {
        printf("FAIL: %d failure(s)\n", gFailures);
        return 1;
    }
    printf("PASS: appkit-color-proxy-subclass\n");
    return 0;
}
