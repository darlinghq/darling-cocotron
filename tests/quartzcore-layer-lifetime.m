// Copyright (C) 2026 Lubos Dolezel
//
// When a layer taken out of a tree goes away: at once when nothing is being drawn, after the frame when it is taken out
// during one, and on the main thread when the main thread took it out while another thread drew. A dealloc may call
// layer setters.
#define GL_SILENCE_DEPRECATION 1
#define GL_GLEXT_PROTOTYPES 1
#import <Foundation/Foundation.h>
#import <OpenGL/OpenGL.h>
#import <OpenGL/gl.h>
#import <OpenGL/glext.h>
#import <QuartzCore/QuartzCore.h>
#include <objc/runtime.h>
#include <pthread.h>
#include <stdio.h>
#include <unistd.h>

id objc_initWeak(id *location, id value);
id objc_loadWeakRetained(id *location);
void objc_destroyWeak(id *location);

static int failures, deallocs, deallocsOffMain;
static CALayer *bystander;

static void expect(BOOL ok, const char *what) {
    printf("%s: %s\n", ok ? "PASS" : "FAIL", what);
    failures += !ok;
}

@interface CountedLayer : CALayer
@end
@implementation CountedLayer
- (void) dealloc {
    deallocs++;
    if (![NSThread isMainThread])
        deallocsOffMain++;
    // Setters and tree changes from a dealloc must not deadlock.
    CGColorRef color = CGColorCreateGenericRGB(0, 0, 1, 1);
    [bystander setBackgroundColor: color];
    CGColorRelease(color);
    [bystander setSublayers: [NSArray arrayWithObject: [CALayer layer]]];
    [bystander setSublayers: nil];
    [super dealloc];
}
@end

@interface DrawingDelegate : NSObject <CALayerDelegate> {
  @public
    void (^inFrame)(void);
}
@end
@implementation DrawingDelegate
- (void) drawLayer: (CALayer *) layer inContext: (CGContextRef) context {
    if (inFrame != nil)
        inFrame();
}
@end

static CGLContextObj makeContext(void) {
    CGLPixelFormatAttribute attributes[] = {0};
    CGLPixelFormatObj format = NULL;
    CGLContextObj context = NULL;
    GLint count = 0;
    GLuint framebuffer, renderbuffer;

    CGLChoosePixelFormat(attributes, &format, &count);
    CGLCreateContext(format, NULL, &context);
    CGLReleasePixelFormat(format);
    CGLSetCurrentContext(context);
    glGenFramebuffers(1, &framebuffer);
    glBindFramebuffer(GL_FRAMEBUFFER, framebuffer);
    glGenRenderbuffers(1, &renderbuffer);
    glBindRenderbuffer(GL_RENDERBUFFER, renderbuffer);
    glRenderbufferStorage(GL_RENDERBUFFER, GL_RGBA8, 64, 64);
    glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_RENDERBUFFER, renderbuffer);
    return context;
}

static void draw(CARenderer *renderer) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [renderer beginFrameAtTime: CACurrentMediaTime() timeStamp: NULL];
    [renderer render];
    [renderer endFrame];
    [pool drain];
}

static CARenderer *makeRenderer(CGLContextObj context, CALayer *root) {
    CARenderer *renderer = [CARenderer rendererWithCGLContext: context options: nil];
    [renderer setLayer: root];
    [renderer setBounds: CGRectMake(0, 0, 64, 64)];
    return renderer;
}

// A counted sublayer of root, owned by it alone.
static CALayer *addVictim(CALayer *root) {
    CALayer *victim = [[CountedLayer alloc] init];
    [victim setFrame: CGRectMake(0, 0, 8, 8)];
    [root addSublayer: victim];
    [victim release];
    return victim;
}

static void removeAndDrain(CALayer *layer) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [layer removeFromSuperlayer];
    [pool drain];
}

static pthread_mutex_t mutex = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t condition = PTHREAD_COND_INITIALIZER;
static int stage;

static void setStage(int value) {
    pthread_mutex_lock(&mutex);
    stage = value;
    pthread_cond_broadcast(&condition);
    pthread_mutex_unlock(&mutex);
}

static void waitForStage(int value) {
    pthread_mutex_lock(&mutex);
    while (stage < value)
        pthread_cond_wait(&condition, &mutex);
    pthread_mutex_unlock(&mutex);
}

static void *drawOnSecondThread(void *argument) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    CALayer *root = argument;
    draw(makeRenderer(makeContext(), root));
    [pool drain];
    setStage(3);
    return NULL;
}

static volatile int stopDrawing;

static void *drawRepeatedly(void *argument) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    CARenderer *renderer = makeRenderer(makeContext(), (CALayer *) argument);
    while (!stopDrawing)
        draw(renderer);
    [pool drain];
    return NULL;
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    CGLContextObj context = makeContext();
    bystander = [[CALayer alloc] init];
    CALayer *root = [[CALayer alloc] init];
    [root setFrame: CGRectMake(0, 0, 64, 64)];
    DrawingDelegate *delegate = [[DrawingDelegate alloc] init];
    CALayer *drawn = [CALayer layer];
    [drawn setFrame: CGRectMake(0, 0, 32, 32)];
    [drawn setDelegate: delegate];
    [root addSublayer: drawn];
    CARenderer *renderer = makeRenderer(context, root);
    draw(renderer);

    NSAutoreleasePool *inner = [[NSAutoreleasePool alloc] init];
    CALayer *victim = addVictim(root);
    [inner drain];
    id weak = nil;
    objc_initWeak(&weak, victim);
    removeAndDrain(victim);
    expect(deallocs == 1, "taken out between frames: deallocated at once");
    id loaded = objc_loadWeakRetained(&weak);
    expect(loaded == nil, "  and a weak reference is nil");
    [loaded release];
    objc_destroyWeak(&weak);

    inner = [[NSAutoreleasePool alloc] init];
    victim = addVictim(root);
    [inner drain];
    __block CALayer *unowned = victim; // a block retains the objects it captures, except __block ones
    __block int duringFrame = -1;
    __block BOOL superlayerGone = NO, ran = NO;
    delegate->inFrame = Block_copy(^{
        if (ran)
            return;
        ran = YES;
        NSAutoreleasePool *p = [[NSAutoreleasePool alloc] init];
        CALayer *held = [unowned retain];
        [held removeFromSuperlayer];
        superlayerGone = [held superlayer] == nil && [[root sublayers] count] == 1;
        [held release];
        [p drain];
        duringFrame = deallocs;
    });
    [drawn setNeedsDisplay];
    draw(renderer);
    expect(ran && superlayerGone, "taken out during a frame: out of the tree at once");
    expect(duringFrame == 1, "  still there while the frame runs");
    expect(deallocs == 2, "  and deallocated when it has ended");
    Block_release(delegate->inFrame);
    delegate->inFrame = nil;

    // The main thread takes a layer out while another thread draws the tree.
    inner = [[NSAutoreleasePool alloc] init];
    victim = addVictim(root);
    [inner drain];
    __block BOOL waited = NO;
    delegate->inFrame = Block_copy(^{
        if (waited || [NSThread isMainThread])
            return;
        waited = YES;
        setStage(1);
        waitForStage(2);
    });
    [drawn setNeedsDisplay];
    pthread_t thread;
    pthread_create(&thread, NULL, drawOnSecondThread, root);
    waitForStage(1);
    removeAndDrain(victim);
    expect(deallocs == 2, "taken out on the main thread during another thread's frame: still there");
    setStage(2);
    waitForStage(3);
    pthread_join(thread, NULL);
    for (int i = 0; i < 100 && deallocs == 2; i++)
        [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode
                                 beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]];
    expect(deallocs == 3, "  deallocated afterwards");
    expect(deallocsOffMain == 0, "  on the main thread");

    // The main thread changes layers in its own loop, never running the run loop, while another thread draws: what it
    // gave up must not pile up.
    pthread_create(&thread, NULL, drawRepeatedly, root);
    const int before = deallocs, total = 4000;
    int most = 0;
    for (int i = 0; i < total; i++) {
        NSAutoreleasePool *p = [[NSAutoreleasePool alloc] init];
        CALayer *layer = [[CountedLayer alloc] init];
        [layer setFrame: CGRectMake(i % 16, 0, 8, 8)];
        [root setSublayers: [NSArray arrayWithObjects: drawn, layer, nil]];
        [layer release];
        [p drain];
        const int waiting = i - (deallocs - before);
        if (waiting > most)
            most = waiting;
        usleep(500);
    }
    stopDrawing = 1;
    pthread_join(thread, NULL);
    removeAndDrain([[root sublayers] lastObject]);
    printf("%d replaced, at most %d waiting, %d left\n", total, most, total - (deallocs - before));
    expect(most < total / 4, "no run loop on the main thread: what waits stays bounded");
    expect(total - (deallocs - before) == 0, "  and all of it is gone at the next change");
    expect(deallocsOffMain == 0, "  deallocated on the main thread");

    printf("%s\n", failures == 0 ? "ALL PASSED" : "FAILED");
    [pool drain];
    return failures != 0;
}
