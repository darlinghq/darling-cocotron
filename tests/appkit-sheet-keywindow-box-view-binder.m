// Regression tests for:
//  1. NSBox setContentView: sizing/autoresizing and suppressing title drawing for NSBoxCustom/NSBoxSeparator.
//  2. NSView nil-subview guards, preserving layers under a layer-backed superview, and re-entrant keyed decode.
//  3. NSWindow sheet canBecomeKeyWindow / canBecomeMainWindow and routing platformWindowActivated: to attachedSheet.
//  4. _NSBinder one-way bindings avoiding reverse KVC writes and isDisplayPatternBinding matching displayPatternTitle*.
//  5. Exported private titlebar classes NSTitlebarContainerView and NSTitlebarView.
#import <AppKit/AppKit.h>
#include <stdio.h>

// One pixel per point on any display: -bitmapImageRepForCachingDisplayInRect: sizes the bitmap in backing pixels
// (twice the points with backing scale 2), and the checks below name pixels as points.
static NSBitmapImageRep *bitmapRepOnePixelPerPoint(NSRect rect) {
    return [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL
                                                   pixelsWide: (NSInteger) ceil(NSWidth(rect))
                                                   pixelsHigh: (NSInteger) ceil(NSHeight(rect))
                                                bitsPerSample: 8
                                              samplesPerPixel: 4
                                                     hasAlpha: YES
                                                     isPlanar: NO
                                               colorSpaceName: NSDeviceRGBColorSpace
                                                  bytesPerRow: 0
                                                 bitsPerPixel: 0] autorelease];
}

static int failures;
#define CHECK(cond, ...) do { if (!(cond)) { fprintf(stderr, "FAIL line %d: ", __LINE__); fprintf(stderr, __VA_ARGS__); fprintf(stderr, "\n"); failures++; } } while (0)

@interface NSWindow (TestPrivate)
- (id) platformWindow;
- (void) platformWindowActivated: (id) window displayIfNeeded: (BOOL) displayIfNeeded;
@end

@interface NSObject (BinderTestPrivate)
- (NSArray *) _allUsedBinders;
@end

@interface ReadOnlyBindingModel : NSObject {
    BOOL _proceedFlag, _hiddenFlag;
    NSString *_headerTitle, *_subtitle;
    double _writableLevel;
}
@property(nonatomic, assign) double writableLevel;
- (void) setProceedFlag: (BOOL) flag;
- (void) setHiddenFlag: (BOOL) flag;
- (void) setHeaderTitle: (NSString *) title;
- (void) setSubtitle: (NSString *) subtitle;
- (BOOL) canProceed;
- (BOOL) isHiddenFlag;
- (NSString *) headerTitle;
- (NSString *) subtitle;
@end

@implementation ReadOnlyBindingModel
@synthesize writableLevel = _writableLevel;
- (void) dealloc { [_headerTitle release]; [_subtitle release]; [super dealloc]; }
- (void) setProceedFlag: (BOOL) flag { [self willChangeValueForKey: @"canProceed"]; _proceedFlag = flag; [self didChangeValueForKey: @"canProceed"]; }
- (void) setHiddenFlag: (BOOL) flag { [self willChangeValueForKey: @"isHiddenFlag"]; _hiddenFlag = flag; [self didChangeValueForKey: @"isHiddenFlag"]; }
- (void) setHeaderTitle: (NSString *) title { [self willChangeValueForKey: @"headerTitle"]; [_headerTitle release]; _headerTitle = [title copy]; [self didChangeValueForKey: @"headerTitle"]; }
- (void) setSubtitle: (NSString *) subtitle { [self willChangeValueForKey: @"subtitle"]; [_subtitle release]; _subtitle = [subtitle copy]; [self didChangeValueForKey: @"subtitle"]; }
- (BOOL) canProceed { return _proceedFlag; }
- (BOOL) isHiddenFlag { return _hiddenFlag; }
- (NSString *) headerTitle { return _headerTitle; }
- (NSString *) subtitle { return _subtitle; }
@end

// Encodes as an NSView with no subviews so an archive can decode the parent before a child referencing NSSuperview.
@interface DetachedSuperview : NSView
@end
@implementation DetachedSuperview
- (void) encodeWithCoder: (NSCoder *) coder {
    NSMutableArray *saved = _subviews;
    _subviews = [[NSMutableArray alloc] init];
    [super encodeWithCoder: coder];
    [_subviews release];
    _subviews = saved;
}
- (Class) classForKeyedArchiver { return [NSView class]; }
@end

@interface DisplayPatternTitleButton : NSButton
@end
@implementation DisplayPatternTitleButton
- (id) _replacementKeyPathForBinding: (id) binding {
    if ([binding hasPrefix: @"displayPatternTitle"])
        return @"title";
    return [super _replacementKeyPathForBinding: binding];
}
@end

static void spin(NSTimeInterval seconds) {
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: seconds]];
}

static BOOL bitmapHasNonWhitePixel(NSBitmapImageRep *rep, int x0, int y0, int x1, int y1) {
    for (int y = y0; y < y1; y++) {
        for (int x = x0; x < x1; x++) {
            NSColor *c = [[rep colorAtX: x y: y] colorUsingColorSpace: [NSColorSpace sRGBColorSpace]];
            if ([c alphaComponent] > 0.05 && ([c redComponent] < 0.9 || [c greenComponent] < 0.9 || [c blueComponent] < 0.9))
                return YES;
        }
    }
    return NO;
}

static void test_box_content_view_and_custom_title(void) {
    NSBox *box = [[[NSBox alloc] initWithFrame: NSMakeRect(0, 0, 200, 100)] autorelease];
    NSRect initialContentFrame = [[box contentView] frame];
    CHECK(NSEqualRects(initialContentFrame, NSMakeRect(8, 8, 184, 77)),
          "unexpected initial NSBox contentView frame: %s", [NSStringFromRect(initialContentFrame) UTF8String]);

    NSView *replacement = [[[NSView alloc] initWithFrame: NSZeroRect] autorelease];
    [replacement setAutoresizingMask: NSViewNotSizable];
    [box setContentView: replacement];
    CHECK([box contentView] == replacement, "setContentView: did not install replacement");
    CHECK(NSEqualRects([replacement frame], initialContentFrame), "replacement frame %s != %s",
          [NSStringFromRect([replacement frame]) UTF8String], [NSStringFromRect(initialContentFrame) UTF8String]);
    CHECK(([replacement autoresizingMask] & (NSViewWidthSizable | NSViewHeightSizable)) ==
                  (NSViewWidthSizable | NSViewHeightSizable),
          "replacement autoresizingMask missing width/height sizable: %lu", (unsigned long) [replacement autoresizingMask]);

    [box setFrameSize: NSMakeSize(300, 150)];
    CHECK(NSEqualRects([replacement frame], NSMakeRect(8, 8, 284, 127)),
          "resized contentView frame %s != (8, 8, 284, 127)", [NSStringFromRect([replacement frame]) UTF8String]);

    [box setContentView: replacement];
    CHECK([box contentView] == replacement, "idempotent setContentView: changed contentView");
    [box setContentView: nil];
    CHECK([box contentView] == nil, "setContentView:nil did not clear subviews");

    NSView *afterNil = [[[NSView alloc] initWithFrame: NSZeroRect] autorelease];
    [box setContentView: afterNil];
    CHECK(NSEqualRects([afterNil frame], [box bounds]), "post-nil frame %s != bounds %s",
          [NSStringFromRect([afterNil frame]) UTF8String], [NSStringFromRect([box bounds]) UTF8String]);

    [afterNil setFrame: NSZeroRect];
    NSView *afterEmpty = [[[NSView alloc] initWithFrame: NSZeroRect] autorelease];
    [box setContentView: afterEmpty];
    CHECK(NSEqualRects([afterEmpty frame], [box bounds]), "post-empty frame %s != bounds %s",
          [NSStringFromRect([afterEmpty frame]) UTF8String], [NSStringFromRect([box bounds]) UTF8String]);

    NSBox *custom = [[[NSBox alloc] initWithFrame: NSMakeRect(0, 0, 200, 60)] autorelease];
    [custom setBoxType: NSBoxCustom];
    [custom setBorderType: NSNoBorder];
    [custom setFillColor: [NSColor whiteColor]];
    [custom setTitle: @"Box"];
    [custom setTitlePosition: NSAtTop];
    NSBitmapImageRep *customRep = bitmapRepOnePixelPerPoint([custom bounds]);
    [custom cacheDisplayInRect: [custom bounds] toBitmapImageRep: customRep];
    CHECK(!bitmapHasNonWhitePixel(customRep, 0, 0, 200, 60), "NSBoxCustom drew title text");

    NSBox *primary = [[[NSBox alloc] initWithFrame: NSMakeRect(0, 0, 200, 60)] autorelease];
    [primary setBoxType: NSBoxPrimary];
    [primary setTitle: @"Box"];
    [primary setTitlePosition: NSAtTop];
    NSBitmapImageRep *primaryRep = bitmapRepOnePixelPerPoint([primary bounds]);
    [primary cacheDisplayInRect: [primary bounds] toBitmapImageRep: primaryRep];
    CHECK(bitmapHasNonWhitePixel(primaryRep, 0, 0, 200, 20), "NSBoxPrimary did not draw title");

    NSBox *sep = [[[NSBox alloc] initWithFrame: NSMakeRect(0, 0, 200, 60)] autorelease];
    [sep setBoxType: NSBoxSeparator];
    [sep setTitle: @"Box"];
    [sep setTitlePosition: NSAtTop];
    NSBitmapImageRep *sepRep = bitmapRepOnePixelPerPoint([sep bounds]);
    [sep cacheDisplayInRect: [sep bounds] toBitmapImageRep: sepRep];
    BOOL sepTitlePixel = NO;
    for (int y = 0; y < 12; y++)
        for (int x = 10; x < 40; x++)
            if ([[sepRep colorAtX: x y: y] alphaComponent] > 0.05)
                sepTitlePixel = YES;
    CHECK(!sepTitlePixel, "NSBoxSeparator drew title text in top title area");

    // Standard 5pt-tall horizontal separator must still draw inside bounds (not offset by title height).
    NSBox *thinSep = [[[NSBox alloc] initWithFrame: NSMakeRect(0, 0, 200, 5)] autorelease];
    [thinSep setBoxType: NSBoxSeparator];
    NSBitmapImageRep *thinRep = bitmapRepOnePixelPerPoint([thinSep bounds]);
    [thinSep cacheDisplayInRect: [thinSep bounds] toBitmapImageRep: thinRep];
    BOOL thinDrew = NO;
    for (int y = 0; y < 5; y++)
        if ([[thinRep colorAtX: 100 y: y] alphaComponent] > 0.05)
            thinDrew = YES;
    CHECK(thinDrew, "5pt-tall NSBoxSeparator failed to draw inside bounds");
}

static void test_view_nil_subview_and_layers(void) {
    NSView *host = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 200, 200)] autorelease];
    NSView *existing = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 50, 50)] autorelease];
    [host addSubview: existing];

    @try {
        [host addSubview: nil positioned: NSWindowAbove relativeTo: existing];
        [host addSubview: nil positioned: NSWindowBelow relativeTo: nil];
        [host replaceSubview: existing with: nil];
    } @catch (NSException *e) {
        CHECK(NO, "nil subview operation raised %s", [[e description] UTF8String]);
    }
    CHECK([[host subviews] count] == 0, "replaceSubview:existing with:nil left %lu subviews",
          (unsigned long) [[host subviews] count]);

    NSView *superV = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 120, 120)] autorelease];
    NSView *midV = [[[NSView alloc] initWithFrame: NSMakeRect(10, 10, 80, 80)] autorelease];
    NSView *leafV = [[[NSView alloc] initWithFrame: NSMakeRect(5, 5, 30, 30)] autorelease];
    [midV addSubview: leafV];
    [superV addSubview: midV];
    [superV setWantsLayer: YES];
    CHECK([superV layer] != nil && [midV layer] != nil && [leafV layer] != nil,
          "superview wantsLayer:YES did not layer-back tree");

    [midV setWantsLayer: YES];
    [midV setWantsLayer: NO];
    CHECK(![midV wantsLayer], "midV wantsLayer should be NO");
    CHECK([midV layer] != nil && [[midV layer] superlayer] == [superV layer],
          "midV lost layer while superview remained layer-backed");
    CHECK([leafV layer] != nil && [[leafV layer] superlayer] == [midV layer],
          "leafV lost layer while superview remained layer-backed");

    [superV setWantsLayer: NO];
    CHECK([superV layer] == nil && [midV layer] == nil && [leafV layer] == nil,
          "turning off superview wantsLayer did not clear descendant layers");

    // 1) Superview decoded first with wantsLayer=YES, then child decodes NSSuperview.
    DetachedSuperview *archParent = [[[DetachedSuperview alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)] autorelease];
    [archParent setWantsLayer: YES];
    NSView *archChild = [[[NSView alloc] initWithFrame: NSMakeRect(5, 5, 40, 40)] autorelease];
    [archParent addSubview: archChild];
    NSMutableData *data1 = [NSMutableData data];
    NSKeyedArchiver *arch1 = [[[NSKeyedArchiver alloc] initForWritingWithMutableData: data1] autorelease];
    [arch1 encodeObject: archParent forKey: @"parent"];
    [arch1 encodeObject: archChild forKey: @"child"];
    [arch1 finishEncoding];
    NSKeyedUnarchiver *unarch1 = [[[NSKeyedUnarchiver alloc] initForReadingWithData: data1] autorelease];
    NSView *decParent1 = [unarch1 decodeObjectForKey: @"parent"];
    NSView *decChild1 = [unarch1 decodeObjectForKey: @"child"];
    [unarch1 finishDecoding];
    CHECK([decParent1 layer] != nil && [decChild1 superview] == decParent1,
          "decoded parent/child missing layer or superview");
    CHECK([decChild1 layer] != nil && [[decChild1 layer] superlayer] == [decParent1 layer],
          "child decoded under layer-backed superview missing layer/superlayer");

    // 2) Child decoded first, triggering re-entrant decode of parent via NSSuperview/NSNextResponder.
    NSView *archParent2 = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)] autorelease];
    [archParent2 setWantsLayer: YES];
    NSView *archChild2 = [[[NSView alloc] initWithFrame: NSMakeRect(5, 5, 40, 40)] autorelease];
    [archChild2 setHidden: YES];
    NSView *archGrand2 = [[[NSView alloc] initWithFrame: NSMakeRect(2, 2, 15, 15)] autorelease];
    [archChild2 addSubview: archGrand2];
    [archParent2 addSubview: archChild2];
    NSMutableData *data2 = [NSMutableData data];
    NSKeyedArchiver *arch2 = [[[NSKeyedArchiver alloc] initForWritingWithMutableData: data2] autorelease];
    [arch2 encodeObject: archChild2 forKey: @"child"];
    [arch2 encodeObject: archParent2 forKey: @"parent"];
    [arch2 finishEncoding];
    NSKeyedUnarchiver *unarch2 = [[[NSKeyedUnarchiver alloc] initForReadingWithData: data2] autorelease];
    NSView *decChild2 = [unarch2 decodeObjectForKey: @"child"];
    NSView *decParent2 = [unarch2 decodeObjectForKey: @"parent"];
    [unarch2 finishDecoding];
    NSView *decGrand2 = [[decChild2 subviews] firstObject];
    CHECK([decParent2 layer] != nil && [decChild2 layer] != nil && [decGrand2 layer] != nil,
          "re-entrant keyed decode missed layer in tree");
    CHECK([[decChild2 layer] superlayer] == [decParent2 layer] && [[decGrand2 layer] superlayer] == [decChild2 layer],
          "re-entrant keyed decode superlayer hierarchy broken");
    CHECK(NSEqualRects(NSRectFromCGRect([[decChild2 layer] frame]), NSMakeRect(5, 5, 40, 40)),
          "re-entrant keyed decode layer frame stale: %s", [NSStringFromRect(NSRectFromCGRect([[decChild2 layer] frame])) UTF8String]);
    CHECK([[decChild2 layer] isHidden] && [[decGrand2 layer] isHidden],
          "re-entrant keyed decode did not sync hidden state to layers");
}

static void test_window_sheet_key_and_main(void) {
    NSWindow *docModal = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 200, 100)
                                                     styleMask: NSWindowStyleMaskDocModalWindow
                                                       backing: NSBackingStoreBuffered
                                                         defer: NO];
    CHECK([docModal isSheet], "NSWindowStyleMaskDocModalWindow window should report isSheet");
    CHECK([docModal canBecomeKeyWindow], "doc-modal sheet must allow canBecomeKeyWindow");
    CHECK(![docModal canBecomeMainWindow], "doc-modal sheet must refuse canBecomeMainWindow");
    [docModal setReleasedWhenClosed: NO];
    [docModal close];
    [docModal release];

    [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
    [NSApp activateIgnoringOtherApps: YES];
    NSWindow *parent = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 300, 400, 300)
            styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskClosable backing: NSBackingStoreBuffered defer: NO];
    [parent setReleasedWhenClosed: NO];
    [parent makeKeyAndOrderFront: nil];
    spin(0.3);

    NSWindow *sheet = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 240, 120)
            styleMask: NSWindowStyleMaskTitled backing: NSBackingStoreBuffered defer: NO];
    [sheet setReleasedWhenClosed: NO];
    [parent beginSheet: sheet completionHandler: ^(NSModalResponse code) { (void) code; }];
    spin(0.5);
    CHECK([parent attachedSheet] == sheet, "sheet was not attached");
    CHECK([sheet isSheet], "attached sheet must report isSheet");
    CHECK([sheet canBecomeKeyWindow], "attached sheet canBecomeKeyWindow must be YES");
    CHECK(![sheet canBecomeMainWindow], "attached sheet canBecomeMainWindow must be NO");
    [parent platformWindowActivated: [parent platformWindow] displayIfNeeded: NO];
    CHECK(![parent isKeyWindow], "parent window must not become key while sheet is attached");
    [sheet platformWindowActivated: [sheet platformWindow] displayIfNeeded: NO];
    CHECK([NSApp keyWindow] == sheet, "activating sheet gave keyWindow=%p instead of sheet=%p", [NSApp keyWindow], sheet);
    [parent endSheet: sheet returnCode: NSModalResponseOK];
    spin(0.5);
    [sheet close]; [sheet release];
    [parent close]; [parent release];
}

static void test_binder_read_only_bindings(void) {
    ReadOnlyBindingModel *model = [[[ReadOnlyBindingModel alloc] init] autorelease];
    [model setProceedFlag: YES];
    [model setHiddenFlag: NO];
    [model setHeaderTitle: @"Step 1"];
    [model setSubtitle: @"Details"];
    [model setWritableLevel: 0.1];

    NSButton *button = [[[NSButton alloc] initWithFrame: NSMakeRect(0, 0, 120, 24)] autorelease];
    [button bind: @"enabled" toObject: model withKeyPath: @"canProceed" options: nil];
    CHECK([button isEnabled], "enabled binding did not apply initial YES");
    [model setProceedFlag: NO];
    CHECK(![button isEnabled], "enabled binding did not propagate model NO");
    [model setProceedFlag: YES];
    CHECK([button isEnabled], "enabled binding did not propagate model YES");
    @try {
        [button setEnabled: NO];
        [button setEnabled: YES];
    } @catch (NSException *e) {
        CHECK(NO, "programmatic setEnabled: on bound button threw %s", [[e description] UTF8String]);
    }

    DisplayPatternTitleButton *patternBtn =
            [[[DisplayPatternTitleButton alloc] initWithFrame: NSMakeRect(0, 0, 160, 24)] autorelease];
    NSDictionary *opts = @{NSDisplayPatternBindingOption : @"%{title1}@: %{title2}@"};
    [patternBtn bind: @"displayPatternTitle1" toObject: model withKeyPath: @"headerTitle" options: opts];
    [patternBtn bind: @"displayPatternTitle2" toObject: model withKeyPath: @"subtitle" options: opts];
    [patternBtn bind: @"hidden" toObject: model withKeyPath: @"isHiddenFlag" options: nil];
    [patternBtn bind: @"toolTip" toObject: model withKeyPath: @"headerTitle" options: nil];
    [patternBtn bind: @"fontBold" toObject: model withKeyPath: @"canProceed" options: nil];

    CHECK([[patternBtn title] isEqualToString: @"Step 1: Details"],
          "displayPatternTitle got '%s'", [[patternBtn title] UTF8String]);
    for (id binder in [patternBtn _allUsedBinders]) {
        CHECK(![binder allowsReverseTransformation],
              "read-only binder %s returned YES for allowsReverseTransformation",
              [[binder binding] UTF8String]);
        if ([[binder binding] hasPrefix: @"displayPatternTitle"])
            CHECK([binder isDisplayPatternBinding], "isDisplayPatternBinding NO for %s", [[binder binding] UTF8String]);
    }

    @try {
        [patternBtn setTitle: @"Manual"];
        [patternBtn setHidden: YES];
        [patternBtn setToolTip: @"Other"];
    } @catch (NSException *e) {
        CHECK(NO, "programmatic mutation of one-way bound control threw %s", [[e description] UTF8String]);
    }
    CHECK([[model headerTitle] isEqualToString: @"Step 1"],
          "read-only headerTitle was mutated to '%s'", [[model headerTitle] UTF8String]);

    NSSlider *slider = [[[NSSlider alloc] initWithFrame: NSMakeRect(0, 0, 140, 22)] autorelease];
    [slider bind: @"value" toObject: model withKeyPath: @"writableLevel" options: nil];
    [slider setObjectValue: @0.75];
    CHECK([model writableLevel] == 0.75, "two-way value binding did not update model, got %g", [model writableLevel]);

    // NSArrayController contentArray must remain two-way.
    NSMutableDictionary *container = [NSMutableDictionary dictionaryWithObject: [NSMutableArray arrayWithObject: @"a"]
                                                                        forKey: @"items"];
    NSArrayController *ac = [[[NSArrayController alloc] init] autorelease];
    [ac bind: @"contentArray" toObject: container withKeyPath: @"items" options: nil];
    for (id binder in [ac _allUsedBinders])
        CHECK([binder allowsReverseTransformation], "NSArrayController contentArray became read-only");
    [ac addObject: @"b"];
    CHECK([[container objectForKey: @"items"] count] == 2,
          "NSArrayController addObject: did not push back to bound model array");
    [ac unbind: @"contentArray"];

    [slider unbind: @"value"];
    [patternBtn unbind: @"fontBold"];
    [patternBtn unbind: @"toolTip"];
    [patternBtn unbind: @"hidden"];
    [patternBtn unbind: @"displayPatternTitle2"];
    [patternBtn unbind: @"displayPatternTitle1"];
    [button unbind: @"enabled"];
}

static void test_titlebar_classes_exported(void) {
    Class container = NSClassFromString(@"NSTitlebarContainerView");
    Class titlebar = NSClassFromString(@"NSTitlebarView");
    CHECK(container != Nil && [container isSubclassOfClass: [NSView class]],
          "NSTitlebarContainerView missing or not an NSView subclass (%p)", container);
    CHECK(titlebar != Nil && [titlebar isSubclassOfClass: [NSView class]],
          "NSTitlebarView missing or not an NSView subclass (%p)", titlebar);
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    @autoreleasepool {
        [NSApplication sharedApplication];
        test_box_content_view_and_custom_title(); printf("OK box\n");
        test_view_nil_subview_and_layers(); printf("OK view\n");
        test_window_sheet_key_and_main(); printf("OK sheet\n");
        test_binder_read_only_bindings(); printf("OK binder\n");
        test_titlebar_classes_exported(); printf("OK titlebar\n");
    }
    if (failures) { printf("FAIL (%d failure(s))\n", failures); return 1; }
    printf("PASS\n");
    return 0;
}
