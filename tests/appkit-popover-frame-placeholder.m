// Copyright (C) 2026 Cristian Magherusan-Stanciu
//
// NSPopoverFrame, a private AppKit class that QuickLookUI subclasses (QLPreviewBackgroundView), exists with the superclass
// NSVisualEffectView and is exported: the subclass below links against _OBJC_CLASS_$_NSPopoverFrame as QuickLookUI does, and
// initializes as a view, and takes the messages QuickLookUI sends while it creates its preview panel.
// Build: clang -framework AppKit appkit-popover-frame-placeholder.m
// Not covered: the macOS methods of NSPopoverFrame, which Darling does not have.
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#include <stdio.h>

@interface NSPopoverFrame : NSVisualEffectView
- (void)setUsesLayerMasking:(BOOL)usesLayerMasking;
- (void)setContentInset:(CGFloat)contentInset;
- (void)setAnchorEdge:(NSRectEdge)anchorEdge;
- (void)setShouldInsetForAnchor:(BOOL)shouldInsetForAnchor;
- (id)openGLContext;
@end

@interface TestBackgroundView : NSPopoverFrame
@end
@implementation TestBackgroundView
@end

static int checks, failures;
#define CHECK(c) do { checks++; if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        Class frame = NSClassFromString(@"NSPopoverFrame");
        CHECK(frame != Nil);
        CHECK(class_getSuperclass(frame) == [NSVisualEffectView class]);
        CHECK(class_getSuperclass([TestBackgroundView class]) == frame);

        TestBackgroundView *view = [[TestBackgroundView alloc] initWithFrame:NSMakeRect(0, 0, 120, 80)];
        CHECK([view isKindOfClass:[NSVisualEffectView class]]);
        CHECK(NSEqualRects([view frame], NSMakeRect(0, 0, 120, 80)));
        // what QuickLookUI sends while it creates its preview panel
        @try {
            [view setUsesLayerMasking:YES];
            [view setContentInset:0];
            [view setAnchorEdge:NSRectEdgeMinY];
            [view setShouldInsetForAnchor:NO];
            CHECK([view openGLContext] == nil);
        } @catch (NSException *e) {
            CHECK(!"the preview panel's NSPopoverFrame messages raise");
        }
        [view release];
        printf("popover frame checks=%d failures=%d\n", checks, failures);
    }
    return failures != 0;
}
