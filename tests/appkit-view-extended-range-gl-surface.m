// CFLAGS: -fno-objc-arc -framework AppKit -framework CoreGraphics
//
// -[NSView wantsExtendedDynamicRangeOpenGLSurface] is NO at first and is archived. In Darling the OpenGL context of
// the view passes it on to the surface it draws on, which a replaced method watches here.
#import <AppKit/AppKit.h>
#include <objc/runtime.h>
#include <stdio.h>

static int failures;
static NSMutableArray *requests;

#define EXPECT(condition)                                                                                              \
    do {                                                                                                               \
        if (!(condition)) {                                                                                            \
            failures++;                                                                                                \
            printf("FAIL line %d: %s\n", __LINE__, #condition);                                                        \
        }                                                                                                              \
    } while (0)

static void note(id self, SEL _cmd, BOOL wants, id layer) {
    if (layer != nil)
        [requests addObject: [NSNumber numberWithBool: wants]];
}

// Puts note() in the place of the method in the class and all its subclasses.
static void watch(Class base, SEL selector) {
    unsigned int count = 0;
    Class *classes = objc_copyClassList(&count);

    for (unsigned int i = 0; i < count; i++) {
        Class class = classes[i];
        while (class != Nil && class != base)
            class = class_getSuperclass(class);
        if (class == base)
            class_replaceMethod(classes[i], selector, (IMP) note, "v@:B@");
    }
    free(classes);
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSRect frame = NSMakeRect(0, 0, 64, 64);
        NSWindow *window = [[NSWindow alloc] initWithContentRect: frame
                                                       styleMask: NSWindowStyleMaskBorderless
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        NSView *view = [[[NSView alloc] initWithFrame: frame] autorelease];
        Class surface = NSClassFromString(@"CGSubWindow");

        EXPECT(!view.wantsExtendedDynamicRangeOpenGLSurface);
        view.wantsExtendedDynamicRangeOpenGLSurface = YES;
        EXPECT(view.wantsExtendedDynamicRangeOpenGLSurface);
        NSView *copy = [NSKeyedUnarchiver unarchiveObjectWithData: [NSKeyedArchiver archivedDataWithRootObject: view]];
        EXPECT(copy.wantsExtendedDynamicRangeOpenGLSurface);
        window.contentView = view;
        [window orderFront: nil];

        if (surface != Nil) {
            requests = [NSMutableArray array];
            watch(surface, NSSelectorFromString(@"setWantsExtendedDynamicRangeContent:forLayer:"));

            NSOpenGLPixelFormatAttribute attributes[] = {NSOpenGLPFADoubleBuffer, 0};
            NSOpenGLPixelFormat *format = [[[NSOpenGLPixelFormat alloc] initWithAttributes: attributes] autorelease];
            NSOpenGLContext *context = [[[NSOpenGLContext alloc] initWithFormat: format shareContext: nil] autorelease];

            context.view = view;
            EXPECT([requests isEqual: @[@YES]]);
            [context update];
            EXPECT([requests count] == 1); // only a change is passed on
            view.wantsExtendedDynamicRangeOpenGLSurface = NO;
            [context update];
            EXPECT(([requests isEqual: @[@YES, @NO]]));

            // Each new surface has to be told
            NSView *other = [[[NSView alloc] initWithFrame: frame] autorelease];
            other.wantsExtendedDynamicRangeOpenGLSurface = view.wantsExtendedDynamicRangeOpenGLSurface = YES;
            [context update];
            window.contentView = other;
            context.view = other;
            EXPECT(([requests isEqual: @[@YES, @NO, @YES, @YES]]));
            [context clearDrawable];
        }
        [window close];
    }
    puts(failures == 0 ? "PASSED" : "FAILED");
    return failures != 0;
}
