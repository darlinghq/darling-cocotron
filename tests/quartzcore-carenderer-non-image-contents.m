// CARenderer with layer contents that are not images, and with NSImage contents. -[CALayer setContents:] keeps any object, and CARenderer
// draws nothing for one that is neither a CGImage nor an IOSurface, instead of reading an image and a data provider
// out of it. The object here is filled with 0xA5 bytes, so reading a data provider out of it as if it were an image
// dereferences a bad pointer and the test crashes. A CGImage as contents is drawn with its pixels, as the control.
// NSImage contents are drawn through -layerContentsForContentsScale: (or -CGImageForProposedRect:context:hints:), at
// the layer's scale. Whether SwiftUI's private proxy image answers those
// selectors is unverified; ProxyImage below only stands in for an object that answers the second one.
// The render checks draw into an offscreen framebuffer, so they need a GL display (Wayland or X11). Exits 1 on the
// first failure.
#define GL_GLEXT_PROTOTYPES
#import <AppKit/AppKit.h>
#import <OpenGL/OpenGL.h>
#import <OpenGL/gl.h>
#import <OpenGL/glext.h>
#import <QuartzCore/QuartzCore.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

enum { kSize = 16, kImage = 4 };

static void expect(BOOL condition, const char *message)
{
    if (!condition) {
        fprintf(stderr, "FAIL: %s\n", message);
        exit(1);
    }
}

// 4 x 4 pixels BGRA, premultiplied, opaque red.
static const uint8_t redPixels[kImage * kImage * 4] = {
    0, 0, 255, 255, 0, 0, 255, 255, 0, 0, 255, 255, 0, 0, 255, 255,
    0, 0, 255, 255, 0, 0, 255, 255, 0, 0, 255, 255, 0, 0, 255, 255,
    0, 0, 255, 255, 0, 0, 255, 255, 0, 0, 255, 255, 0, 0, 255, 255,
    0, 0, 255, 255, 0, 0, 255, 255, 0, 0, 255, 255, 0, 0, 255, 255,
};

static CGImageRef redImage(void)
{
    CFDataRef data = CFDataCreate(NULL, redPixels, sizeof(redPixels));
    CGDataProviderRef provider = CGDataProviderCreateWithCFData(data);
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGImageRef image = CGImageCreate(kImage, kImage, 8, 32, kImage * 4, space,
                                     kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little, provider, NULL,
                                     false, kCGRenderingIntentDefault);
    CGColorSpaceRelease(space);
    CGDataProviderRelease(provider);
    CFRelease(data);
    expect(image != NULL, "CGImageCreate gives an image");
    return image;
}

// What an object that is not an image looks like to code that takes it for one: all ivar space is 0xA5.
@interface FilledObject : NSObject {
    char filler[512];
}
@end

@implementation FilledObject
- (id) init
{
    self = [super init];
    memset(filler, 0xA5, sizeof(filler));
    return self;
}
@end

// Not a CGImage; gives its image only through the public selector.
@interface ProxyImage : NSObject {
    CGImageRef image;
}
- (id) initWithImage: (CGImageRef) anImage;
@end

@implementation ProxyImage
- (id) initWithImage: (CGImageRef) anImage
{
    self = [super init];
    image = anImage;
    return self;
}

- (CGImageRef) CGImageForProposedRect: (NSRect *) rect context: (id) context hints: (NSDictionary *) hints
{
    return image;
}
@end

static CALayer *layerWithFrame(CGRect frame, CGFloat r, CGFloat g, CGFloat b)
{
    CALayer *layer = [CALayer layer];
    CGColorRef color = CGColorCreateGenericRGB(r, g, b, 1);

    layer.anchorPoint = CGPointZero;
    layer.position = frame.origin;
    layer.bounds = CGRectMake(0, 0, frame.size.width, frame.size.height);
    layer.backgroundColor = color;
    CGColorRelease(color);
    return layer;
}

static BOOL isColor(const GLubyte *p, int r, int g, int b)
{
    return abs(p[0] - r) < 8 && abs(p[1] - g) < 8 && abs(p[2] - b) < 8;
}

static void renderTree(CARenderer *renderer, CALayer *root, int x, int y, GLubyte pixel[4])
{
    glClearColor(0, 0, 0, 0);
    glClear(GL_COLOR_BUFFER_BIT);
    glMatrixMode(GL_PROJECTION);
    glLoadIdentity();
    glOrtho(0, kSize, 0, kSize, -1, 1);
    renderer.layer = root;
    [renderer render];
    glFinish();
    glReadPixels(x, y, 1, 1, GL_RGBA, GL_UNSIGNED_BYTE, pixel);
}

static CALayer *treeWithContents(id contents, CGFloat scale, NSString *gravity)
{
    CALayer *root = layerWithFrame(CGRectMake(0, 0, kSize, kSize), 0, 0, 1);
    CALayer *child = layerWithFrame(CGRectMake(4, 4, 8, 8), 0, 1, 0);
    child.magnificationFilter = kCAFilterNearest;
    child.contentsScale = scale;
    child.contentsGravity = gravity;
    child.contents = contents;
    [root addSublayer: child];
    return root;
}

// Renders a blue root with an 8 x 8 green-backed child showing contents, and returns the centre pixel.
static void renderContents(CARenderer *renderer, id contents, GLubyte centre[4])
{
    renderTree(renderer, treeWithContents(contents, 1, kCAGravityResize), kSize / 2, kSize / 2, centre);
}

static void checkRenderer(CGImageRef image)
{
    [NSApplication sharedApplication]; // registers the window system's display with CGL

    CGLPixelFormatAttribute attributes[] = {0};
    CGLPixelFormatObj format;
    GLint screens;
    CGLContextObj context;

    expect(CGLChoosePixelFormat(attributes, &format, &screens) == kCGLNoError, "CGLChoosePixelFormat");
    expect(CGLCreateContext(format, NULL, &context) == kCGLNoError, "CGLCreateContext");
    expect(CGLSetCurrentContext(context) == kCGLNoError, "surfaceless CGLSetCurrentContext");

    GLuint framebuffer, colorbuffer;
    glGenFramebuffers(1, &framebuffer);
    glBindFramebuffer(GL_FRAMEBUFFER, framebuffer);
    glGenRenderbuffers(1, &colorbuffer);
    glBindRenderbuffer(GL_RENDERBUFFER, colorbuffer);
    glRenderbufferStorage(GL_RENDERBUFFER, GL_RGBA8, kSize, kSize);
    glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_RENDERBUFFER, colorbuffer);
    expect(glCheckFramebufferStatus(GL_FRAMEBUFFER) == GL_FRAMEBUFFER_COMPLETE, "offscreen framebuffer");
    glViewport(0, 0, kSize, kSize);

    CARenderer *renderer = [CARenderer rendererWithCGLContext: context options: nil];
    renderer.bounds = CGRectMake(0, 0, kSize, kSize);
    GLubyte centre[4];

    renderContents(renderer, (id) image, centre);
    expect(isColor(centre, 255, 0, 0), "an image is drawn with its pixels");

    // Not an image: nothing is drawn, so the layer's own green background shows.
    FilledObject *filled = [[FilledObject alloc] init];
    renderContents(renderer, filled, centre);
    expect(isColor(centre, 0, 255, 0), "contents that are not an image are not drawn");
    [filled release];
    NSString *text = [NSString stringWithFormat: @"not an image %d", 1];
    renderContents(renderer, text, centre);
    expect(isColor(centre, 0, 255, 0), "contents that are a string are not drawn");

    ProxyImage *proxy = [[ProxyImage alloc] initWithImage: image];
    renderContents(renderer, proxy, centre);
    expect(isColor(centre, 255, 0, 0), "contents that give an image are drawn with its pixels");
    [proxy release];

    ProxyImage *empty = [[ProxyImage alloc] initWithImage: NULL];
    renderContents(renderer, empty, centre);
    expect(isColor(centre, 0, 255, 0), "contents that give no image are not drawn");
    [empty release];

    NSImage *nsImage = [[NSImage alloc] initWithCGImage: image size: NSMakeSize(kImage, kImage)];
    renderContents(renderer, nsImage, centre);
    expect(isColor(centre, 255, 0, 0), "an NSImage as contents is drawn with its pixels");
    [nsImage release];

    // At scale 2 a 2 x 2 point image centred in the child covers 2 x 2 units (7 to 9), not 4 x 4.
    NSImage *small = [[NSImage alloc] initWithCGImage: image size: NSMakeSize(2, 2)];
    renderTree(renderer, treeWithContents(small, 2, kCAGravityCenter), kSize / 2, kSize / 2, centre);
    expect(isColor(centre, 255, 0, 0), "a scale 2 NSImage is drawn at the centre");
    renderTree(renderer, treeWithContents(small, 2, kCAGravityCenter), 6, kSize / 2, centre);
    expect(isColor(centre, 0, 255, 0), "a scale 2 NSImage is drawn at its point size");
    [small release];

    CGLSetCurrentContext(NULL);
}

int main(void)
{
    @autoreleasepool {
        CGImageRef image = redImage();
        checkRenderer(image);
        CGImageRelease(image);
    }
    puts("PASS: CARenderer draws images and NSImage contents and skips contents that are not images");
    return 0;
}
