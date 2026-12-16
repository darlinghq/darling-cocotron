// Regression test for CAMetalLayer compositing orientation under geometryFlipped
// and opaque default / forwarding on CAMetalLayer subclasses.
//
// Matches macOS 26.1 (arm64) black-box observation:
//   1. [CAMetalLayer layer] and subclasses default to isOpaque == YES (plain CALayer == NO).
//   2. A Metal drawable's top rows (row 0) stay on the visual top regardless of
//      parent.geometryFlipped and metalLayer.geometryFlipped parity, matching a
//      CGImage-backed CALayer in the same parent.
//   3. A clear (0,0,0,0) drawable over a white parent composites as BLACK when
//      opaque == YES and WHITE when opaque == NO, for both CAMetalLayer and a
//      CAMetalLayer subclass (including runtime opaque toggles after attachment).
//
// Needs a display and a Metal device; prints SKIP and exits 0 without a device.
#define GL_GLEXT_PROTOTYPES 1
#import <AppKit/AppKit.h>
#import <Metal/Metal.h>
#import <OpenGL/OpenGL.h>
#import <OpenGL/gl.h>
#import <OpenGL/glext.h>
#import <QuartzCore/QuartzCore.h>
#include <stdio.h>
#include <stdlib.h>

@interface SubMetalLayer : CAMetalLayer @end
@implementation SubMetalLayer @end

@interface CALayer (MetalFlipTestPrivate)
- (id) _context;
@end
@interface NSObject (MetalFlipTestContext)
- (CGLContextObj) glContext;
- (void) prepareRender;
@end

static int gFailures = 0;
static id<MTLDevice> gDevice = nil;
static id<MTLCommandQueue> gQueue = nil;

static void expect(BOOL ok, const char *what) {
    printf("%s %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok)
        gFailures++;
}

static void spin(NSTimeInterval seconds) {
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: seconds]];
}

static id<MTLTexture> makeSourceTexture(BOOL clearOnly) {
    MTLTextureDescriptor *desc = [MTLTextureDescriptor
            texture2DDescriptorWithPixelFormat: MTLPixelFormatBGRA8Unorm width: 64 height: 64 mipmapped: NO];
    desc.storageMode = MTLStorageModeShared;
    desc.usage = MTLTextureUsageShaderRead;
    id<MTLTexture> tex = [gDevice newTextureWithDescriptor: desc];
    uint8_t px[64 * 64 * 4];
    for (int y = 0; y < 64; y++) {
        for (int x = 0; x < 64; x++) {
            uint8_t *p = px + (y * 64 + x) * 4;
            if (clearOnly) {
                p[0] = p[1] = p[2] = p[3] = 0;
            } else {
                p[0] = (y < 32) ? 0 : 255; p[1] = 0; p[2] = (y < 32) ? 255 : 0; p[3] = 255;
            }
        }
    }
    [tex replaceRegion: MTLRegionMake2D(0, 0, 64, 64) mipmapLevel: 0 withBytes: px bytesPerRow: 64 * 4];
    return [tex autorelease];
}

static CGImageRef makeRefImage(void) {
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    uint8_t px[64 * 64 * 4];
    for (int y = 0; y < 64; y++) {
        for (int x = 0; x < 64; x++) {
            uint8_t *p = px + (y * 64 + x) * 4;
            p[0] = (y < 32) ? 255 : 0; p[1] = 0; p[2] = (y < 32) ? 0 : 255; p[3] = 255;
        }
    }
    CGContextRef ctx = CGBitmapContextCreate(px, 64, 64, 8, 64 * 4, cs, kCGImageAlphaPremultipliedLast);
    CGImageRef img = CGBitmapContextCreateImage(ctx);
    CGContextRelease(ctx);
    CGColorSpaceRelease(cs);
    return img;
}

static void configureMetalLayer(CAMetalLayer *ml, CGRect frame) {
    ml.device = gDevice;
    ml.pixelFormat = MTLPixelFormatBGRA8Unorm;
    ml.framebufferOnly = NO;
    ml.drawableSize = CGSizeMake(64, 64);
    ml.frame = frame;
}

static BOOL presentSource(CAMetalLayer *ml, id<MTLTexture> src) {
    id<CAMetalDrawable> dr = [ml nextDrawable];
    if (dr == nil)
        return NO;
    id<MTLCommandBuffer> cb = [gQueue commandBuffer];
    id<MTLBlitCommandEncoder> bl = [cb blitCommandEncoder];
    [bl copyFromTexture: src sourceSlice: 0 sourceLevel: 0 sourceOrigin: MTLOriginMake(0, 0, 0)
             sourceSize: MTLSizeMake(64, 64, 1) toTexture: dr.texture
       destinationSlice: 0 destinationLevel: 0 destinationOrigin: MTLOriginMake(0, 0, 0)];
    [bl endEncoding];
    [cb presentDrawable: dr];
    [cb commit];
    [cb waitUntilCompleted];
    return YES;
}

static id gPrevForceGL = nil;

static void restoreForceGLDefault(void) {
    @autoreleasepool {
        NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
        if (gPrevForceGL != nil)
            [ud setObject: gPrevForceGL forKey: @"CAMetalLayerForceOpenGL"];
        else
            [ud removeObjectForKey: @"CAMetalLayerForceOpenGL"];
        [ud synchronize];
        [gPrevForceGL release];
        gPrevForceGL = nil;
    }
}

static BOOL renderTreeIntoBufferExt(CALayer *root, CAMetalLayer *ml, uint8_t *outRGBA,
                                    BOOL forceReplaceEnv, GLint *outEnvAfter) {
    id layerCtx = [root _context];
    if (layerCtx == nil)
        return NO;
    CGLContextObj glCtx = [layerCtx glContext];
    if (glCtx == NULL)
        return NO;

    CGLContextObj prev = CGLGetCurrentContext();
    CGLSetCurrentContext(glCtx);

    if ([ml respondsToSelector: @selector(prepareRender)])
        [ml prepareRender];

    GLuint fbo = 0, rbo = 0;
    GLint prevFBO = 0, prevViewport[4] = {0, 0, 0, 0};
    glGetIntegerv(GL_FRAMEBUFFER_BINDING, &prevFBO);
    glGetIntegerv(GL_VIEWPORT, prevViewport);

    glGenFramebuffers(1, &fbo);
    glBindFramebuffer(GL_FRAMEBUFFER, fbo);
    glGenRenderbuffers(1, &rbo);
    glBindRenderbuffer(GL_RENDERBUFFER, rbo);
    glRenderbufferStorage(GL_RENDERBUFFER, GL_RGBA8, 128, 128);
    glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_RENDERBUFFER, rbo);

    if (glCheckFramebufferStatus(GL_FRAMEBUFFER) != GL_FRAMEBUFFER_COMPLETE) {
        glBindFramebuffer(GL_FRAMEBUFFER, prevFBO);
        glDeleteRenderbuffers(1, &rbo); glDeleteFramebuffers(1, &fbo);
        CGLSetCurrentContext(prev);
        return NO;
    }

    glViewport(0, 0, 128, 128);
    glMatrixMode(GL_PROJECTION); glPushMatrix(); glLoadIdentity(); glOrtho(0, 128, 0, 128, -1, 1);
    glMatrixMode(GL_MODELVIEW);  glPushMatrix(); glLoadIdentity();

    GLint savedEnvMode = GL_MODULATE;
    glGetTexEnviv(GL_TEXTURE_ENV, GL_TEXTURE_ENV_MODE, &savedEnvMode);
    if (forceReplaceEnv)
        glTexEnvi(GL_TEXTURE_ENV, GL_TEXTURE_ENV_MODE, GL_REPLACE);

    CARenderer *renderer = [CARenderer rendererWithCGLContext: glCtx options: nil];
    renderer.bounds = CGRectMake(0, 0, 128, 128);
    renderer.layer = root;
    [renderer render];
    glFinish();

    if (outEnvAfter != NULL)
        glGetTexEnviv(GL_TEXTURE_ENV, GL_TEXTURE_ENV_MODE, outEnvAfter);
    glTexEnvi(GL_TEXTURE_ENV, GL_TEXTURE_ENV_MODE, savedEnvMode);

    glPixelStorei(GL_PACK_ALIGNMENT, 1);
    glReadPixels(0, 0, 128, 128, GL_RGBA, GL_UNSIGNED_BYTE, outRGBA);

    glMatrixMode(GL_MODELVIEW); glPopMatrix();
    glMatrixMode(GL_PROJECTION); glPopMatrix();
    glViewport(prevViewport[0], prevViewport[1], prevViewport[2], prevViewport[3]);
    glBindFramebuffer(GL_FRAMEBUFFER, prevFBO);
    glDeleteRenderbuffers(1, &rbo); glDeleteFramebuffers(1, &fbo);
    CGLSetCurrentContext(prev);
    return YES;
}

static BOOL renderTreeIntoBuffer(CALayer *root, CAMetalLayer *ml, uint8_t *outRGBA) {
    return renderTreeIntoBufferExt(root, ml, outRGBA, NO, NULL);
}

// OpenGL glReadPixels row 0 is the visual bottom; row 127 is the visual top.
static const uint8_t *pxAt(const uint8_t *rgba, int x, int yFromVisualTop) {
    int glY = 127 - yFromVisualTop;
    return rgba + (glY * 128 + x) * 4;
}

static BOOL isRed(const uint8_t *p)   { return p[0] > 200 && p[1] < 40 && p[2] < 40 && p[3] > 200; }
static BOOL isBlue(const uint8_t *p)  { return p[0] < 40 && p[1] < 40 && p[2] > 200 && p[3] > 200; }
static BOOL isWhite(const uint8_t *p) { return p[0] > 200 && p[1] > 200 && p[2] > 200 && p[3] > 200; }
static BOOL isBlack(const uint8_t *p) { return p[0] < 40 && p[1] < 40 && p[2] < 40 && p[3] > 200; }

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    @autoreleasepool {
        // Force OpenGL compositing path so the test exercises _drawLayerContents even on EGL/Vulkan displays.
        NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
        gPrevForceGL = [[ud objectForKey: @"CAMetalLayerForceOpenGL"] retain];
        atexit(restoreForceGLDefault);
        [ud setBool: YES forKey: @"CAMetalLayerForceOpenGL"];
        [ud synchronize];

        // (1) isOpaque & defaults across +layer, -init, and -initWithLayer: (no GPU needed)
        CAMetalLayer *base = [CAMetalLayer layer];
        SubMetalLayer *sub = [SubMetalLayer layer];
        CALayer *plain = [CALayer layer];
        plain.opaque = NO;
        CAMetalLayer *baseInit = [[[CAMetalLayer alloc] init] autorelease];
        SubMetalLayer *subInit = [[[SubMetalLayer alloc] init] autorelease];
        CAMetalLayer *baseCopy = [[[CAMetalLayer alloc] initWithLayer: plain] autorelease];
        SubMetalLayer *subCopy = [[[SubMetalLayer alloc] initWithLayer: plain] autorelease];
        expect([base isOpaque] == YES && [baseInit isOpaque] == YES && [baseCopy isOpaque] == YES,
               "CAMetalLayer +layer/-init/-initWithLayer: default to isOpaque == YES");
        expect([sub isOpaque] == YES && [subInit isOpaque] == YES && [subCopy isOpaque] == YES,
               "CAMetalLayer subclass +layer/-init/-initWithLayer: default to isOpaque == YES");
        expect([plain isOpaque] == NO, "plain CALayer defaults to isOpaque == NO");
        expect([baseCopy pixelFormat] == MTLPixelFormatBGRA8Unorm &&
               [baseCopy maximumDrawableCount] == 3 &&
               [baseCopy framebufferOnly] == YES,
               "CAMetalLayer -initWithLayer: initializes Metal defaults");
        base.opaque = NO;
        sub.opaque = NO;
        expect([base isOpaque] == NO && [sub isOpaque] == NO, "opaque = NO round-trips on base and subclass");
        base.opaque = YES;
        sub.opaque = YES;
        expect([base isOpaque] == YES && [sub isOpaque] == YES, "opaque = YES round-trips on base and subclass");

        gDevice = MTLCreateSystemDefaultDevice();
        if (gDevice == nil) {
            printf("SKIP: no Metal device\n");
            return gFailures ? 1 : 0;
        }
        gQueue = [gDevice newCommandQueue];

        [NSApplication sharedApplication];
        NSWindow *win = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 128, 128)
                                                    styleMask: NSWindowStyleMaskBorderless
                                                      backing: NSBackingStoreBuffered
                                                        defer: NO];
        [win setReleasedWhenClosed: NO];
        NSView *host = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 128, 128)];
        [host setWantsLayer: YES];
        [win setContentView: host];
        [win orderFront: nil];
        spin(0.15);

        id<MTLTexture> redBlueSrc = makeSourceTexture(NO);
        id<MTLTexture> clearSrc = makeSourceTexture(YES);
        CGImageRef refImg = makeRefImage();
        CGColorRef white = CGColorCreateGenericRGB(1, 1, 1, 1);
        static uint8_t buf[128 * 128 * 4];

        // (2) Orientation parity across parent.geometryFlipped x metal.geometryFlipped
        const struct {
            const char *name;
            BOOL parentFlipped;
            BOOL metalFlipped;
            BOOL useSubclass;
        } orientCases[] = {
            { "base parent=0 metal=0", NO,  NO,  NO  },
            { "base parent=1 metal=0", YES, NO,  NO  },
            { "base parent=0 metal=1", NO,  YES, NO  },
            { "base parent=1 metal=1", YES, YES, NO  },
            { "sub  parent=0 metal=0", NO,  NO,  YES },
            { "sub  parent=1 metal=0", YES, NO,  YES },
        };
        for (size_t i = 0; i < sizeof(orientCases) / sizeof(orientCases[0]); i++) {
            CALayer *root = [CALayer layer];
            root.frame = CGRectMake(0, 0, 128, 128);
            root.backgroundColor = white;

            CALayer *pm = [CALayer layer];
            pm.frame = CGRectMake(0, 32, 64, 64);
            pm.geometryFlipped = orientCases[i].parentFlipped;

            CAMetalLayer *ml = orientCases[i].useSubclass ? [SubMetalLayer layer] : [CAMetalLayer layer];
            configureMetalLayer(ml, CGRectMake(0, 0, 64, 64));
            ml.geometryFlipped = orientCases[i].metalFlipped;
            ml.opaque = YES;
            [pm addSublayer: ml];
            [root addSublayer: pm];

            CALayer *pr = [CALayer layer];
            pr.frame = CGRectMake(64, 32, 64, 64);
            pr.geometryFlipped = orientCases[i].parentFlipped;
            CALayer *ref = [CALayer layer];
            ref.frame = CGRectMake(0, 0, 64, 64);
            ref.geometryFlipped = orientCases[i].metalFlipped;
            ref.contents = (id) refImg;
            [pr addSublayer: ref];
            [root addSublayer: pr];

            [host setLayer: root];
            spin(0.15);

            BOOL presented = presentSource(ml, redBlueSrc);
            BOOL rendered = presented && renderTreeIntoBuffer(root, ml, buf);
            // Layer occupies visual y in [32, 96): top half = y 48, bottom half = y 80.
            const uint8_t *mTop = pxAt(buf, 32, 48);
            const uint8_t *mBot = pxAt(buf, 32, 80);
            const uint8_t *rTop = pxAt(buf, 96, 48);
            const uint8_t *rBot = pxAt(buf, 96, 80);
            char msg[192];
            snprintf(msg, sizeof(msg),
                     "orient %s: metal top=(%u,%u,%u) bot=(%u,%u,%u) ref top=(%u,%u,%u) bot=(%u,%u,%u)",
                     orientCases[i].name,
                     mTop[0], mTop[1], mTop[2], mBot[0], mBot[1], mBot[2],
                     rTop[0], rTop[1], rTop[2], rBot[0], rBot[1], rBot[2]);
            expect(rendered && isRed(mTop) && isBlue(mBot) && isRed(rTop) && isBlue(rBot), msg);
        }

        // (3) Opacity on CAMetalLayer and SubMetalLayer (untouched default, explicit, and runtime YES<->NO)
        Class classes[2] = { [CAMetalLayer class], [SubMetalLayer class] };
        const char *cnames[2] = { "CAMetalLayer", "SubMetalLayer" };
        for (int c = 0; c < 2; c++) {
            for (int op = 0; op < 2; op++) {
                CALayer *root = [CALayer layer];
                root.frame = CGRectMake(0, 0, 128, 128);
                root.backgroundColor = white;

                CAMetalLayer *ml = [classes[c] layer];
                // When op == 1, leave default opaque untouched to prove default renders BLACK.
                if (op == 0)
                    ml.opaque = NO;
                configureMetalLayer(ml, CGRectMake(32, 32, 64, 64));
                [root addSublayer: ml];
                [host setLayer: root];
                spin(0.15);

                BOOL presented = presentSource(ml, clearSrc);
                BOOL rendered = presented && renderTreeIntoBuffer(root, ml, buf);
                const uint8_t *mid = pxAt(buf, 64, 64);
                char msg[160];
                snprintf(msg, sizeof(msg), "%s opaque=%d clear over white -> (%u,%u,%u,%u)",
                         cnames[c], op, mid[0], mid[1], mid[2], mid[3]);
                expect(rendered && (op ? isBlack(mid) : isWhite(mid)), msg);

                // Runtime toggle after _metalInternal already exists and rendered once (both YES->NO and NO->YES).
                ml.opaque = op ? NO : YES;
                BOOL rendered2 = renderTreeIntoBuffer(root, ml, buf);
                const uint8_t *mid2 = pxAt(buf, 64, 64);
                char msg2[160];
                snprintf(msg2, sizeof(msg2), "%s runtime opaque %d->%d -> (%u,%u,%u,%u)",
                         cnames[c], op, !op, mid2[0], mid2[1], mid2[2], mid2[3]);
                expect(rendered2 && (op ? isWhite(mid2) : isBlack(mid2)), msg2);
            }
        }

        // (4) Layer opacity < 1 under GL_REPLACE env mode (proves GL_MODULATE + env state restore)
        {
            CALayer *root = [CALayer layer];
            root.frame = CGRectMake(0, 0, 128, 128);
            root.backgroundColor = white;
            // Deliberately do NOT override pixelFormat on initWithLayer: copy to prove defaults work for nextDrawable.
            CAMetalLayer *ml = [[[CAMetalLayer alloc] initWithLayer: plain] autorelease];
            ml.device = gDevice;
            ml.framebufferOnly = NO;
            ml.drawableSize = CGSizeMake(64, 64);
            ml.frame = CGRectMake(32, 32, 64, 64);
            ml.opacity = 0.5f;
            [root addSublayer: ml];
            [host setLayer: root];
            spin(0.15);

            GLint envAfter = 0;
            BOOL presented = presentSource(ml, redBlueSrc);
            BOOL rendered = presented && renderTreeIntoBufferExt(root, ml, buf, YES, &envAfter);
            const uint8_t *top = pxAt(buf, 64, 48);
            BOOL blendedPink = top[0] > 200 && top[1] > 90 && top[1] < 170 && top[2] > 90 && top[2] < 170;
            expect(rendered && blendedPink && envAfter == GL_REPLACE,
                   "initWithLayer: + opacity 0.5 modulates under GL_REPLACE and restores GL_TEXTURE_ENV_MODE");
        }

        [host setLayer: nil];
        [win close];
        [host release];
        [win release];
        CGColorRelease(white);
        CGImageRelease(refImg);
        [gQueue release];
        [gDevice release];
    }
    printf(gFailures ? "FAILED: %d\n" : "ALL-PASS\n", gFailures);
    return gFailures ? 1 : 0;
}
