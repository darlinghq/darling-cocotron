/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// The views are drawn in the order of the view tree, whatever their kind: an OpenGL view that is above a
// layer-backed view in the view tree is in front of it, also when the layer-backed view got its native window
// after the OpenGL view did (it is added below it later). The window has a layer-backed view filled blue and, above
// it, an OpenGL view that draws red: the window shows red.
// The program shows the window and keeps it for a few seconds for the screenshot of the script that runs it
// (appkit-opengl-above-layer-view.sh), which checks the pixels. Needs a display. No ARC.
#import <Cocoa/Cocoa.h>
#import <OpenGL/gl.h>

@interface RedView : NSOpenGLView
@end

@implementation RedView
- (id) initWithFrame: (NSRect) frame {
    NSOpenGLPixelFormatAttribute attributes[] = { NSOpenGLPFADoubleBuffer, NSOpenGLPFAColorSize, 24, NSOpenGLPFAAlphaSize, 8, 0 };
    NSOpenGLPixelFormat *format = [[[NSOpenGLPixelFormat alloc] initWithAttributes: attributes] autorelease];
    return [super initWithFrame: frame pixelFormat: format];
}
- (void) drawRect: (NSRect) rect {
    [[self openGLContext] makeCurrentContext];
    glViewport(0, 0, NSWidth([self bounds]), NSHeight([self bounds]));
    glClearColor(1, 0, 0, 1);
    glClear(GL_COLOR_BUFFER_BIT);
    [[self openGLContext] flushBuffer];
}
@end

int main(int argc, char **argv) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    [NSApplication sharedApplication];
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 300, 200)
                                                   styleMask: NSWindowStyleMaskTitled
                                                     backing: NSBackingStoreBuffered
                                                       defer: NO];
    NSView *content = [window contentView];
    RedView *gl = [[RedView alloc] initWithFrame: [content bounds]];
    [content addSubview: gl];
    [window makeKeyAndOrderFront: nil];
    // The layer-backed view is added when the OpenGL view has its window already, below it.
    NSView *blue = [[NSView alloc] initWithFrame: [content bounds]];
    [blue setWantsLayer: YES];
    [[blue layer] setBackgroundColor: [[NSColor blueColor] CGColor]];
    [content addSubview: blue positioned: NSWindowBelow relativeTo: gl];
    [window display];
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow: argc > 1 ? atof(argv[1]) : 10];
    while ([end timeIntervalSinceNow] > 0)
        [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.1]];
    [pool release];
    return 0;
}
