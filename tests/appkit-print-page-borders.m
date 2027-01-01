// Copyright (C) 2026 Lubos Dolezel
//
// The pages of a printing operation: the border a view draws around them, the scale of what the view draws, its
// subviews, and the parts of it that the screen does not show. Passes on macOS 26.7.3.
//
//   clang -w -o appkit-print-page-borders appkit-print-page-borders.m -framework AppKit -framework CoreGraphics
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>
#include <unistd.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static CGAffineTransform currentTransform(void)
{
    return CGContextGetCTM([[NSGraphicsContext currentContext] graphicsPort]);
}

static BOOL near(double a, double b)
{
    return fabs(a - b) < 0.01;
}

@interface Child : NSView {
@public
    int drawn;
    CGAffineTransform transform;
}
@end

@implementation Child
- (void)drawRect:(NSRect)rect
{
    drawn++;
    transform = currentTransform();
}
@end

// A flipped view of 150 x 400, in two pages of its own if asked
@interface PageView : NSView {
@public
    BOOL ownPages;
    int borders, drawn;
    BOOL borderFirst, borderFlipped;
    NSSize borderSize;
    CGAffineTransform borderTransform, transform;
    NSRect rect;
    BOOL askedRects;
}
@end

@implementation PageView
- (BOOL)isFlipped
{
    return YES;
}
- (BOOL)knowsPageRange:(NSRangePointer)range
{
    *range = NSMakeRange(1, 2);
    return ownPages;
}
- (NSRect)rectForPage:(NSInteger)page
{
    return NSMakeRect(0, (page - 1) * 200, 150, 200);
}
- (void)drawPageBorderWithSize:(NSSize)size
{
    [super drawPageBorderWithSize:size];
    borders++;
    borderFirst = borders == drawn + 1;
    borderFlipped = [[NSGraphicsContext currentContext] isFlipped];
    borderSize = size;
    borderTransform = currentTransform();
}
- (void)drawRect:(NSRect)dirty
{
    const NSRect *rects;
    NSInteger count = 0;
    drawn++;
    rect = dirty;
    transform = currentTransform();
    [self getRectsBeingDrawn:&rects count:&count];
    askedRects = count == 1 && NSEqualRects(rects[0], dirty) && [self needsToDrawRect:dirty];
}
@end

@interface ScaledView : PageView
@end

@implementation ScaledView
- (CGFloat)_provideTotalScaleFactorForPrintOperation:(NSPrintOperation *)operation
{
    return 0.8;
}
@end

static NSString *path;

static NSPrintInfo *printInfo(double scale)
{
    NSPrintInfo *info = [[[NSPrintInfo alloc] initWithDictionary:[NSDictionary dictionaryWithObjectsAndKeys:
        NSPrintSaveJob, NSPrintJobDisposition, path, NSPrintSavePath, [NSNumber numberWithDouble:scale], NSPrintScalingFactor, nil]]
        autorelease];
    [info setPaperSize:NSMakeSize(400, 500)];
    [info setLeftMargin:50];
    [info setRightMargin:40];
    [info setTopMargin:30];
    [info setBottomMargin:20];
    [info setHorizontallyCentered:NO];
    [info setVerticallyCentered:NO];
    return info;
}

static void print(PageView *view, double scale)
{
    NSPrintOperation *operation = [NSPrintOperation printOperationWithView:view printInfo:printInfo(scale)];
    [operation setShowsPrintPanel:NO];
    [operation setShowsProgressPanel:NO];
    view->borders = view->drawn = 0;
    CHECK([operation runOperation]);
}

int main(void)
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    PageView *view, *scaled;
    Child *child;
    NSWindow *window;
    NSScrollView *scroll;
    NSData *data;

    [NSApplication sharedApplication];
    path = [NSString stringWithFormat:@"%@/print-page-borders.%d.pdf", NSTemporaryDirectory(), getpid()];

    // The border: once a page, before the view draws, on the whole paper with its origin in the lower left corner
    view = [[PageView alloc] initWithFrame:NSMakeRect(0, 0, 150, 400)];
    child = [[Child alloc] initWithFrame:NSMakeRect(20, 250, 50, 50)];
    [view addSubview:child];
    view->ownPages = YES;
    print(view, 1);
    CHECK(view->borders == 2 && view->drawn == 2 && view->borderFirst);
    CHECK(NSEqualSizes(view->borderSize, NSMakeSize(400, 500)) && !view->borderFlipped);
    CHECK(CGAffineTransformIsIdentity(view->borderTransform));
    CHECK(NSEqualRects(view->rect, NSMakeRect(0, 200, 150, 200)) && view->askedRects);
    CHECK(near(view->transform.a, 1) && near(view->transform.d, -1) && near(view->transform.tx, 50) && near(view->transform.ty, 670));
    // the subview, on the second page
    CHECK(child->drawn == 1);
    CHECK(near(child->transform.tx, 70) && near(child->transform.ty, 370) && near(child->transform.d, 1));

    // The scaling factor is the border's; a view with pages of its own is not scaled
    print(view, 0.5);
    CHECK(near(view->borderTransform.a, 0.5) && near(view->borderTransform.d, 0.5) && near(view->borderTransform.ty, 0));
    CHECK(near(view->transform.a, 1) && near(view->transform.ty, 670));

    // AppKit's pages are scaled
    view->ownPages = NO;
    print(view, 0.5);
    CHECK(view->borders == 1 && view->drawn == 1);
    CHECK(near(view->transform.a, 0.5) && near(view->transform.d, -0.5) && near(view->transform.ty, 470));

    // A view can provide the scale (QUIRK, see NSView.m)
    scaled = [[ScaledView alloc] initWithFrame:NSMakeRect(0, 0, 150, 400)];
    scaled->ownPages = YES;
    print(scaled, 1);
    CHECK(near(scaled->borderTransform.a, 1));
    CHECK(near(scaled->transform.a, 0.8) && near(scaled->transform.d, -0.8) && near(scaled->transform.ty, 630));

    // PDF data has no border, and the parts of the view the window does not show
    window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 100, 100) styleMask:NSBorderlessWindowMask
        backing:NSBackingStoreBuffered defer:YES];
    scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, 100, 100)];
    [window setContentView:scroll];
    [scroll setDocumentView:view];
    view->borders = view->drawn = child->drawn = 0;
    data = [view dataWithPDFInsideRect:NSMakeRect(10, 240, 100, 80)];
    CHECK([data length] != 0 && view->drawn == 1 && view->borders == 0 && child->drawn == 1);
    CHECK(NSEqualRects(view->rect, NSMakeRect(10, 240, 100, 80)));
    CHECK(near(view->transform.d, -1) && near(view->transform.tx, -10) && near(view->transform.ty, 320));

    // A job is saved to the URL, also when there is a path too
    {
        NSString *other = [path stringByAppendingPathExtension:@"2"];
        NSPrintInfo *info = printInfo(1);
        NSPrintOperation *operation;
        unlink([path fileSystemRepresentation]);
        [[info dictionary] setObject:[NSURL fileURLWithPath:other] forKey:NSPrintJobSavingURL];
        operation = [NSPrintOperation printOperationWithView:view printInfo:info];
        [operation setShowsPrintPanel:NO];
        [operation setShowsProgressPanel:NO];
        CHECK([operation runOperation]);
        CHECK(access([other fileSystemRepresentation], F_OK) == 0 && access([path fileSystemRepresentation], F_OK) != 0);
        unlink([other fileSystemRepresentation]);
    }

    unlink([path fileSystemRepresentation]);
    printf("%s, %d failures\n", failures ? "FAIL" : "PASS", failures);
    [pool release];
    return failures != 0;
}
