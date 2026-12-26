// CFLAGS: -framework Foundation -framework AppKit
// A keyed archive of a view with a safe area layout guide: the decoded guide is the view's -safeAreaLayoutGuide, held
// once, with its constraints made once (observed on macOS 26.7.3).
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
static void expect(BOOL ok, const char *what)
{
    printf("%s %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok)
        failures++;
}

@interface GuideView : NSView
@end
@implementation GuideView
@end
@interface FlippedView : NSView
@end
@implementation FlippedView
- (BOOL) isFlipped { return YES; }
@end

static id roundTrip(id root)
{
    NSData *data = [NSKeyedArchiver archivedDataWithRootObject: root requiringSecureCoding: NO error: NULL];
    NSKeyedUnarchiver *unarchiver = [[[NSKeyedUnarchiver alloc] initForReadingFromData: data error: NULL] autorelease];
    unarchiver.requiresSecureCoding = NO;
    return [unarchiver decodeObjectForKey: NSKeyedArchiveRootObjectKey];
}

static void run(Class cls)
{
    printf("%s\n", [NSStringFromClass(cls) UTF8String]);
    NSView *source = [[[cls alloc] initWithFrame: NSMakeRect(0, 0, 100, 50)] autorelease];
    NSLayoutGuide *made = source.safeAreaLayoutGuide;
    NSView *child = [[[NSView alloc] initWithFrame: NSZeroRect] autorelease];
    child.translatesAutoresizingMaskIntoConstraints = NO;
    [source addSubview: child];
    NSArray *pins = @[[child.topAnchor constraintEqualToAnchor: made.topAnchor],
        [child.leftAnchor constraintEqualToAnchor: made.leftAnchor],
        [child.bottomAnchor constraintEqualToAnchor: made.bottomAnchor],
        [child.rightAnchor constraintEqualToAnchor: made.rightAnchor]];
    for (NSLayoutConstraint *pin in pins)
        pin.shouldBeArchived = YES;
    [NSLayoutConstraint activateConstraints: pins];

    // Twice: the decoded view archives as the original does.
    NSView *view = roundTrip(roundTrip(source));
    expect(view.layoutGuides.count == 1 && view.constraints.count == 8, "one guide, eight constraints before access");
    NSLayoutGuide *guide = view.safeAreaLayoutGuide;
    expect(view.layoutGuides.count == 1 && view.layoutGuides.firstObject == guide, "the decoded guide is the view's");
    expect(guide.owningView == view && [guide.identifier isEqual: @"NSViewSafeAreaLayoutGuide"], "owner and identifier");
    expect(view.constraints.count == 8, "access adds no constraint");

    view.additionalSafeAreaInsets = NSEdgeInsetsMake(5, 10, 15, 20);
    [view layoutSubtreeIfNeeded];
    expect(NSEqualRects(guide.frame, NSMakeRect(10, 15, 70, 30)), "the guide follows the insets");
    expect(NSEqualRects([view.subviews.firstObject frame], guide.frame), "the decoded constraints hold");
    view.additionalSafeAreaInsets = NSEdgeInsetsMake(1, 2, 3, 4);
    [view layoutSubtreeIfNeeded];
    expect(NSEqualRects(guide.frame, NSMakeRect(2, 3, 94, 46)), "the guide follows changed insets");

    BOOL raised = NO;
    @try {
        [view removeLayoutGuide: guide];
    } @catch (NSException *exception) {
        raised = [exception.name isEqual: NSInternalInconsistencyException];
    }
    expect(raised && view.layoutGuides.count == 1, "the decoded guide cannot be removed");
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        @autoreleasepool {
            run([NSView class]);
            run([GuideView class]);
        }

        NSView *root = [[[FlippedView alloc] initWithFrame: NSMakeRect(0, 0, 300, 200)] autorelease];
        NSView *offset = [[[NSView alloc] initWithFrame: NSMakeRect(30, 40, 200, 100)] autorelease];
        NSView *inner = [[[NSView alloc] initWithFrame: NSMakeRect(5, 7, 100, 50)] autorelease];
        [root addSubview: offset];
        [offset addSubview: inner];
        (void) inner.safeAreaLayoutGuide;
        NSView *copy = [[[roundTrip(root) subviews] firstObject] subviews].firstObject;
        expect(NSEqualPoints([copy convertPoint: NSZeroPoint toView: nil], [inner convertPoint: NSZeroPoint toView: nil]),
               "a nested view keeps its place after decoding");

        NSView *plain = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 100, 50)] autorelease];
        NSLayoutGuide *own = [[[NSLayoutGuide alloc] init] autorelease];
        own.identifier = @"OwnGuide";
        [plain addLayoutGuide: own];
        NSView *decoded = roundTrip(plain);
        expect(decoded.layoutGuides.count == 1 && decoded.constraints.count == 0, "an ordinary guide is archived");
        expect(decoded.safeAreaLayoutGuide != decoded.layoutGuides.firstObject && decoded.layoutGuides.count == 2,
               "an ordinary guide is not the safe area guide");
        printf("failures=%d\n", failures);
    }
    return failures != 0;
}
