// Regression test for -[NSTableView _styleData] and -[NSTableView _setStyleData:]
// matching macOS 26.1 NSTableViewStyleData metrics across table styles.
//
// Build: clang -framework AppKit appkit-table-view-style-data-accessor.m
#import <AppKit/AppKit.h>
#import <objc/message.h>
#include <math.h>
#include <stdio.h>

static int gFailures;

#define CHECK(cond, fmt, ...)                                                   \
    do {                                                                        \
        if (!(cond)) {                                                          \
            printf("FAIL line %d: " fmt "\n", __LINE__, ##__VA_ARGS__);        \
            gFailures++;                                                        \
        }                                                                       \
    } while (0)

@protocol TableStyleDataAccessor <NSObject>
@property (readonly) NSInteger effectiveStyle;
@property (readonly) CGFloat rowHeight;
@property (readonly) CGFloat groupRowHeight;
@property (readonly) CGFloat topPadding;
@property (readonly) CGFloat bottomPadding;
@property (readonly) NSSize intercellSpacing;
@property (readonly) NSTableViewRowSizeStyle rowSizeStyle;
@end

static id<TableStyleDataAccessor> getStyleData(NSTableView *tv) {
    SEL sel = sel_registerName("_styleData");
    return ((id (*)(id, SEL)) objc_msgSend)(tv, sel);
}

static void setStyleData(NSTableView *tv, id sd) {
    SEL sel = sel_registerName("_setStyleData:");
    ((void (*)(id, SEL, id)) objc_msgSend)(tv, sel, sd);
}

static BOOL nearVal(CGFloat a, CGFloat b) {
    return fabs(a - b) < 1e-4;
}

static void checkMetricsObject(const char *tag, NSTableViewStyle style, id<TableStyleDataAccessor> sd,
                               NSInteger eff, CGFloat rh, CGFloat grh,
                               CGFloat top, CGFloat bot, CGFloat spW, CGFloat spH) {
    CHECK(sd != nil, "%s style=%ld _styleData is nil", tag, (long) style);
    if (sd == nil)
        return;
    Class sdCls = NSClassFromString(@"NSTableViewStyleData");
    CHECK([sd isKindOfClass: sdCls],
          "%s unexpected class %s", tag, object_getClassName(sd));
    if (![sd isKindOfClass: sdCls])
        return;
    CHECK(sd.effectiveStyle == eff,
          "%s style=%ld effectiveStyle expected %ld got %ld",
          tag, (long) style, (long) eff, (long) sd.effectiveStyle);
    CHECK(nearVal(sd.rowHeight, rh) && nearVal(sd.groupRowHeight, grh),
          "%s style=%ld rh/grh expected (%.1f,%.1f) got (%.1f,%.1f)",
          tag, (long) style, rh, grh, sd.rowHeight, sd.groupRowHeight);
    CHECK(nearVal(sd.topPadding, top) && nearVal(sd.bottomPadding, bot),
          "%s style=%ld top/bot expected (%.1f,%.1f) got (%.1f,%.1f)",
          tag, (long) style, top, bot, sd.topPadding, sd.bottomPadding);
    NSSize sp = sd.intercellSpacing;
    CHECK(nearVal(sp.width, spW) && nearVal(sp.height, spH),
          "%s style=%ld spacing expected (%.1f,%.1f) got (%.1f,%.1f)",
          tag, (long) style, spW, spH, sp.width, sp.height);
}

static void checkStyleMetrics(const char *tag, NSTableView *tv, NSTableViewStyle style,
                              NSInteger eff, CGFloat rh, CGFloat grh,
                              CGFloat top, CGFloat bot, CGFloat spW, CGFloat spH) {
    [tv setStyle: style];
    checkMetricsObject(tag, style, getStyleData(tv), eff, rh, grh, top, bot, spW, spH);
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];

        /* 1. Initial default _styleData before any setStyle:, then all styles + Automatic + out-of-range. */
        NSTableView *tv = [[[NSTableView alloc] initWithFrame: NSMakeRect(0, 0, 200, 100)] autorelease];
        NSOutlineView *ov = [[[NSOutlineView alloc] initWithFrame: NSMakeRect(0, 0, 200, 100)] autorelease];

        id<TableStyleDataAccessor> tvDef = getStyleData(tv);
        id<TableStyleDataAccessor> ovDef = getStyleData(ov);
        checkMetricsObject("TV-default", NSTableViewStyleAutomatic, tvDef, 1, 17.0, 25.0, 0.0, 0.0, 3.0, 2.0);
        checkMetricsObject("OV-default", NSTableViewStyleAutomatic, ovDef, 1, 17.0, 25.0, 0.0, 0.0, 3.0, 2.0);
        CHECK(tvDef.rowSizeStyle == NSTableViewRowSizeStyleCustom,
              "TV default rowSizeStyle expected 0 got %ld", (long) tvDef.rowSizeStyle);

        const struct {
            NSTableViewStyle style;
            NSInteger eff;
            CGFloat rh, grh, top, bot, spW, spH;
        } cases[] = {
            {NSTableViewStylePlain, 1, 17.0, 25.0, 0.0, 0.0, 3.0, 2.0},
            {NSTableViewStyleFullWidth, 2, 24.0, 28.0, 0.0, 0.0, 17.0, 0.0},
            {NSTableViewStyleInset, 3, 24.0, 28.0, 5.0, 10.0, 17.0, 0.0},
            {NSTableViewStyleSourceList, 5, 24.0, 19.0, 10.0, 10.0, 17.0, 0.0},
            {NSTableViewStyleAutomatic, 1, 17.0, 25.0, 0.0, 0.0, 3.0, 2.0},
            {(NSTableViewStyle) 99, 1, 17.0, 25.0, 0.0, 0.0, 3.0, 2.0},
        };
        for (size_t i = 0; i < sizeof(cases) / sizeof(cases[0]); i++) {
            checkStyleMetrics("TV", tv, cases[i].style, cases[i].eff, cases[i].rh,
                              cases[i].grh, cases[i].top, cases[i].bot, cases[i].spW, cases[i].spH);
            checkStyleMetrics("OV", ov, cases[i].style, cases[i].eff, cases[i].rh,
                              cases[i].grh, cases[i].top, cases[i].bot, cases[i].spW, cases[i].spH);
        }

        /* 2. Dynamic updates via setStyle: and setRowSizeStyle: (after and before _styleData allocation). */
        [ov setStyle: NSTableViewStyleSourceList];
        id<TableStyleDataAccessor> ovSD = getStyleData(ov);
        [ov setRowSizeStyle: NSTableViewRowSizeStyleLarge];
        CHECK(ovSD.rowSizeStyle == NSTableViewRowSizeStyleLarge && nearVal(ovSD.rowHeight, 32.0),
              "OV Large SourceList expected (rowSize=3, rh=32.0) got (%ld, %.1f)",
              (long) ovSD.rowSizeStyle, ovSD.rowHeight);
        [ov setStyle: NSTableViewStylePlain];
        CHECK(ovSD.effectiveStyle == 1 && nearVal(ovSD.rowHeight, 17.0),
              "OV setStyle(Plain) did not update existing _styleData");

        /* Default (-1 -> Medium=2) and out-of-range rowSizeStyle clamping set before _styleData is read. */
        NSTableView *tvPre = [[[NSTableView alloc] initWithFrame: NSMakeRect(0, 0, 200, 100)] autorelease];
        [tvPre setStyle: NSTableViewStyleSourceList];
        [tvPre setRowSizeStyle: NSTableViewRowSizeStyleDefault];
        id<TableStyleDataAccessor> preDefSD = getStyleData(tvPre);
        CHECK(preDefSD.rowSizeStyle == NSTableViewRowSizeStyleMedium && nearVal(preDefSD.rowHeight, 28.0),
              "Pre-read Default SourceList expected Medium(2)/28.0 got (%ld, %.1f)",
              (long) preDefSD.rowSizeStyle, preDefSD.rowHeight);

        NSTableView *tvClamp = [[[NSTableView alloc] initWithFrame: NSMakeRect(0, 0, 200, 100)] autorelease];
        [tvClamp setStyle: NSTableViewStyleSourceList];
        [tvClamp setRowSizeStyle: (NSTableViewRowSizeStyle) 99];
        id<TableStyleDataAccessor> clampSD = getStyleData(tvClamp);
        CHECK(clampSD.rowSizeStyle == NSTableViewRowSizeStyleLarge && nearVal(clampSD.rowHeight, 32.0),
              "Clamped out-of-range rowSize expected Large(3)/32.0 got (%ld, %.1f)",
              (long) clampSD.rowSizeStyle, clampSD.rowHeight);

        /* 3. _setStyleData: round-trip, nil reset, and non-NSTableViewStyleData guard. */
        Class sdCls = NSClassFromString(@"NSTableViewStyleData");
        CHECK(sdCls != Nil && [tv respondsToSelector: sel_registerName("_setStyleData:")],
              "NSTableView missing _setStyleData:");
        id custom = [[[sdCls alloc] init] autorelease];
        setStyleData(tv, custom);
        CHECK(getStyleData(tv) == custom, "_setStyleData roundtrip failed");
        setStyleData(tv, @"nonStyleDataSentinel");
        [tv setStyle: NSTableViewStyleInset];
        [tv setRowSizeStyle: NSTableViewRowSizeStyleSmall];
        CHECK([getStyleData(tv) isKindOfClass: [NSString class]] &&
              [(NSString *) getStyleData(tv) isEqualToString: @"nonStyleDataSentinel"],
              "setStyle/setRowSizeStyle disturbed non-NSTableViewStyleData object");
        setStyleData(tv, nil);
        id recreated = getStyleData(tv);
        CHECK(recreated != nil && recreated != custom && [recreated isKindOfClass: sdCls],
              "_setStyleData:nil reset failed");
    }

    if (gFailures == 0) {
        printf("PASS\n");
        return 0;
    }
    return 1;
}
