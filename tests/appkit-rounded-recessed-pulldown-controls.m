// Verifies selected recessed button keeps bezel when showsBorderOnlyWhileMouseInside
// is YES, pull-down NSPopUpButtonCell reserves arrow space in cellSize, and
// NSDatePickerCell fills its bezel white and uses the background colour when drawsBackground is YES, and the NSScrollView bezel border
// keeps the background colour and transparency.
// Built without ARC: clang -framework AppKit appkit-recessed-pulldown-aqua-controls.m
#import <AppKit/AppKit.h>
#include "appkit-rounded-look.h"
#include <stdio.h>

static int g_failures;
#define EXPECT(cond) do { \
        if (!(cond)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #cond); g_failures++; } \
    } while (0)

@interface SolidColorView : NSView {
@public
    NSColor *fillColor;
}
@end
@implementation SolidColorView
- (void)drawRect:(NSRect)dirtyRect {
    [fillColor setFill];
    NSRectFill(dirtyRect);
}
- (void)dealloc {
    [fillColor release];
    [super dealloc];
}
@end

static NSBitmapImageRep *renderBitmap(NSView *v) {
    NSBitmapImageRep *rep = [v bitmapImageRepForCachingDisplayInRect:[v bounds]];
    [v cacheDisplayInRect:[v bounds] toBitmapImageRep:rep];
    return rep;
}

static NSColor *samplePoint(NSBitmapImageRep *rep, NSView *v, CGFloat ptX, CGFloat ptY) {
    CGFloat sx = (CGFloat)[rep pixelsWide] / NSWidth([v bounds]);
    CGFloat sy = (CGFloat)[rep pixelsHigh] / NSHeight([v bounds]);
    NSInteger px = (NSInteger)floor(ptX * sx);
    NSInteger py = (NSInteger)floor(ptY * sy);
    return [[rep colorAtX:px y:py] colorUsingColorSpaceName:NSCalibratedRGBColorSpace];
}

static NSData *renderView(NSView *v) {
    NSBitmapImageRep *rep = renderBitmap(v);
    return [NSData dataWithBytes:[rep bitmapData] length:[rep bytesPerRow] * [rep pixelsHigh]];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *win = [[[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 420, 320)
                                                     styleMask:NSWindowStyleMaskTitled
                                                       backing:NSBackingStoreBuffered
                                                         defer:NO] autorelease];

        // 1. Recessed button with showsBorderOnlyWhileMouseInside=YES hides bezel when OFF,
        // but draws its bezel when ON (selected scope button).
        NSButton *btn = [[[NSButton alloc] initWithFrame:NSMakeRect(10, 10, 100, 24)] autorelease];
        [btn setTitle:@""];
        [btn setBezelStyle:NSRecessedBezelStyle];
        [btn setButtonType:NSPushOnPushOffButton];
        [btn setShowsBorderOnlyWhileMouseInside:YES];
        [[win contentView] addSubview:btn];

        [btn setBordered:NO];
        NSData *unbordered = renderView(btn);
        [btn setBordered:YES];
        [btn setState:NSOffState];
        NSData *offOutside = renderView(btn);
        EXPECT([offOutside isEqual:unbordered]);

        [btn setState:NSOnState];
        NSData *onOutside = renderView(btn);
        EXPECT(![onOutside isEqual:unbordered]);

        // 2. Pull-down NSPopUpButtonCell cellSize leaves room for titleRectForBounds:.
        NSPopUpButton *pd = [[[NSPopUpButton alloc] initWithFrame:NSMakeRect(10, 44, 10, 22) pullsDown:YES] autorelease];
        [pd setBordered:NO];
        [pd addItemWithTitle:@"Sort"];
        [pd addItemWithTitle:@"By Name"];
        NSSize pdSize = [[pd cell] cellSize];
        NSRect titleRect = [[pd cell] titleRectForBounds:NSMakeRect(0, 0, pdSize.width, pdSize.height)];
        CGFloat textWidth = [[[pd cell] attributedTitle] size].width;
        EXPECT(titleRect.size.width + 0.5 >= textWidth);

        NSPopUpButton *pdBordered = [[[NSPopUpButton alloc] initWithFrame:NSMakeRect(10, 74, 10, 22) pullsDown:YES] autorelease];
        [pdBordered setBordered:YES];
        [pdBordered addItemWithTitle:@"Actions"];
        [pdBordered addItemWithTitle:@"Run"];
        NSSize pdbSize = [[pdBordered cell] cellSize];
        NSRect pdbTitleRect = [[pdBordered cell] titleRectForBounds:NSMakeRect(0, 0, pdbSize.width, pdbSize.height)];
        CGFloat pdbTextWidth = [[[pdBordered cell] attributedTitle] size].width;
        EXPECT(pdbTitleRect.size.width + 0.5 >= pdbTextWidth);

        // 3. Aqua NSDatePicker: drawsBackground is NO by default and the bezel is still filled white (macOS 10.14.4; macOS 26.7.3
        // half transparent white); a background colour replaces the fill when drawsBackground is YES; tiny frames are handled.
        SolidColorView *defaultHost = [[[SolidColorView alloc] initWithFrame:NSMakeRect(10, 102, 160, 32)] autorelease];
        defaultHost->fillColor = [[NSColor colorWithCalibratedRed:1.0 green:0.0 blue:1.0 alpha:1.0] retain];
        NSDatePicker *dpDefault = [[[NSDatePicker alloc] initWithFrame:NSMakeRect(10, 4, 140, 24)] autorelease];
        [dpDefault setDatePickerStyle:NSTextFieldAndStepperDatePickerStyle];
        [dpDefault setDateValue:[NSDate date]];
        [defaultHost addSubview:dpDefault];
        [[win contentView] addSubview:defaultHost];
        EXPECT([dpDefault drawsBackground] == NO);
        NSBitmapImageRep *dpDefRep = renderBitmap(defaultHost);
        NSColor *dpDefPx = samplePoint(dpDefRep, defaultHost, 100, 16);
        EXPECT(dpDefPx != nil && [dpDefPx greenComponent] > 0.8);

        NSDatePicker *dp = [[[NSDatePicker alloc] initWithFrame:NSMakeRect(10, 110, 140, 24)] autorelease];
        [dp setDatePickerStyle:NSTextFieldAndStepperDatePickerStyle];
        [dp setDateValue:[NSDate date]];
        [dp setDrawsBackground:YES];
        [dp setBackgroundColor:[NSColor colorWithCalibratedRed:1.0 green:0.0 blue:0.0 alpha:1.0]];
        [[win contentView] addSubview:dp];
        NSBitmapImageRep *dpRep = renderBitmap(dp);
        // GUESS: a text-style date picker shares the macOS 27 field outline.
        EXPECT([samplePoint(dpRep, dp, 0, 1) alphaComponent] < 0.02);
        EXPECT(fabs([samplePoint(dpRep, dp, 60, 1) alphaComponent] * 255 - 38) <= 2);
        // Sample the right side of the date bezel (away from the digits and the stepper).
        NSColor *dpBg = samplePoint(dpRep, dp, 100, 12);
        EXPECT(dpBg != nil && [dpBg redComponent] > 0.8 && [dpBg greenComponent] < 0.2);

        SolidColorView *greenHost = [[[SolidColorView alloc] initWithFrame:NSMakeRect(170, 110, 160, 32)] autorelease];
        greenHost->fillColor = [[NSColor colorWithCalibratedRed:0.0 green:1.0 blue:0.0 alpha:1.0] retain];
        NSDatePicker *dpTrans = [[[NSDatePicker alloc] initWithFrame:NSMakeRect(10, 4, 140, 24)] autorelease];
        [dpTrans setDatePickerStyle:NSTextFieldAndStepperDatePickerStyle];
        [dpTrans setDateValue:[NSDate date]];
        [dpTrans setDrawsBackground:NO];
        [greenHost addSubview:dpTrans];
        [[win contentView] addSubview:greenHost];
        NSBitmapImageRep *dpTransRep = renderBitmap(greenHost);
        NSColor *dpTransPx = samplePoint(dpTransRep, greenHost, 100, 16);
        EXPECT(dpTransPx != nil && [dpTransPx greenComponent] > 0.8 && [dpTransPx redComponent] > 0.8 && [dpTransPx blueComponent] > 0.8);

        NSDatePicker *dpTiny = [[[NSDatePicker alloc] initWithFrame:NSMakeRect(10, 142, 8, 1)] autorelease];
        [dpTiny setDatePickerStyle:NSTextFieldAndStepperDatePickerStyle];
        [[win contentView] addSubview:dpTiny];
        EXPECT([renderView(dpTiny) length] > 0);

        // 4. NSBezelBorder NSScrollView preserves custom backgroundColor and drawsBackground=NO.
        NSScrollView *sv = [[[NSScrollView alloc] initWithFrame:NSMakeRect(10, 160, 140, 60)] autorelease];
        [sv setBorderType:NSBezelBorder];
        [sv setDrawsBackground:YES];
        [sv setBackgroundColor:[NSColor colorWithCalibratedRed:1.0 green:0.0 blue:0.0 alpha:1.0]];
        [[win contentView] addSubview:sv];
        NSBitmapImageRep *svRep = renderBitmap(sv);
        NSColor *svBg = samplePoint(svRep, sv, 70, 30);
        EXPECT(svBg != nil && [svBg redComponent] > 0.8 && [svBg greenComponent] < 0.2);

        SolidColorView *blueHost = [[[SolidColorView alloc] initWithFrame:NSMakeRect(170, 160, 160, 70)] autorelease];
        blueHost->fillColor = [[NSColor colorWithCalibratedRed:0.0 green:0.0 blue:1.0 alpha:1.0] retain];
        NSScrollView *svTrans = [[[NSScrollView alloc] initWithFrame:NSMakeRect(10, 5, 140, 60)] autorelease];
        [svTrans setBorderType:NSBezelBorder];
        [svTrans setDrawsBackground:NO];
        [blueHost addSubview:svTrans];
        [[win contentView] addSubview:blueHost];
        NSBitmapImageRep *svTransRep = renderBitmap(blueHost);
        NSColor *svTransPx = samplePoint(svTransRep, blueHost, 80, 35);
        EXPECT(svTransPx != nil && [svTransPx blueComponent] > 0.8 && [svTransPx redComponent] < 0.2);

        // GUESS: scroll views keep square corners, with the same bezel ink
        // as fields. A plain line uses secondary ink in either appearance.
        for (int dark = 0; dark <= 1; dark++) {
            [svTrans setAppearance:[NSAppearance appearanceNamed:dark ? NSAppearanceNameDarkAqua : NSAppearanceNameAqua]];
            for (int line = 0; line <= 1; line++) {
                [svTrans setBorderType:line ? NSLineBorder : NSBezelBorder];
                NSBitmapImageRep *rep = renderBitmap(svTrans);
                NSColor *edge = samplePoint(rep, svTrans, 70, 0);
                int ink = line ? 128 : (dark ? 23 : 38);
                EXPECT(fabs([edge alphaComponent] * 255 - ink) <= 2);
                EXPECT(dark ? [edge redComponent] > 0.95 : [edge redComponent] < 0.05);
                EXPECT(fabs([samplePoint(rep, svTrans, 0, 0) alphaComponent] * 255 - ink) <= 2);
                EXPECT([samplePoint(rep, svTrans, 70, 1) alphaComponent] == 0);
            }
        }

        // 5. setShowsToolbarButton: does not throw and has no effect; the getter keeps answering NO (macOS 10.14.4 and 26.7.3).
        [win setShowsToolbarButton:YES];
        EXPECT([win showsToolbarButton] == NO);
        [win setShowsToolbarButton:NO];
        EXPECT([win showsToolbarButton] == NO);
    }
    if (g_failures) {
        fprintf(stderr, "FAIL: %d failure(s)\n", g_failures);
        return 1;
    }
    printf("PASS\n");
    return 0;
}
