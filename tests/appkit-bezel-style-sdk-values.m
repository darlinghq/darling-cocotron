// Copyright (C) 2026 Lubos Dolezel
//
// NSBezelStyle, NSButtonType and NSControlSize have the names and values of the macOS 26.2 SDK (NSButtonCell.h, NSCell.h): the modern
// bezel names (Automatic, Push, FlexiblePush, Toolbar, AccessoryBarAction, AccessoryBar, PushDisclosure, Badge, Glass), the older
// spellings as aliases of the same values, and ControlSizeLarge / ExtraLarge. Compile-and-value test; no display needed. No ARC.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

int main(void) {
    CHECK(NSBezelStyleAutomatic == 0);
    CHECK(NSBezelStylePush == 1);
    CHECK(NSBezelStyleFlexiblePush == 2);
    CHECK(NSBezelStyleDisclosure == 5);
    CHECK(NSBezelStyleShadowlessSquare == 6);
    CHECK(NSBezelStyleCircular == 7);
    CHECK(NSBezelStyleTexturedSquare == 8);
    CHECK(NSBezelStyleHelpButton == 9);
    CHECK(NSBezelStyleSmallSquare == 10);
    CHECK(NSBezelStyleToolbar == 11);
    CHECK(NSBezelStyleAccessoryBarAction == 12);
    CHECK(NSBezelStyleAccessoryBar == 13);
    CHECK(NSBezelStylePushDisclosure == 14);
    CHECK(NSBezelStyleBadge == 15);
    CHECK(NSBezelStyleGlass == 16);

    // the older spellings keep their values
    CHECK(NSBezelStyleRounded == NSBezelStylePush);
    CHECK(NSBezelStyleRegularSquare == NSBezelStyleFlexiblePush);
    CHECK(NSBezelStyleTexturedRounded == NSBezelStyleToolbar);
    CHECK(NSBezelStyleRoundRect == NSBezelStyleAccessoryBarAction);
    CHECK(NSBezelStyleRecessed == NSBezelStyleAccessoryBar);
    CHECK(NSBezelStyleRoundedDisclosure == NSBezelStylePushDisclosure);
    CHECK(NSBezelStyleInline == NSBezelStyleBadge);

    CHECK(NSButtonTypeMomentaryLight == 0 && NSButtonTypePushOnPushOff == 1 && NSButtonTypeToggle == 2 && NSButtonTypeSwitch == 3);
    CHECK(NSButtonTypeRadio == 4 && NSButtonTypeMomentaryChange == 5 && NSButtonTypeOnOff == 6 && NSButtonTypeMomentaryPushIn == 7);
    CHECK(NSButtonTypeAccelerator == 8 && NSButtonTypeMultiLevelAccelerator == 9);

    CHECK(NSControlSizeRegular == 0 && NSControlSizeSmall == 1 && NSControlSizeMini == 2);
    CHECK(NSControlSizeLarge == 3 && NSControlSizeExtraLarge == 4);

    // the glass style is accepted and read back like any other
    NSButtonCell *cell = [[[NSButtonCell alloc] initTextCell: @"x"] autorelease];
    [cell setBezelStyle: NSBezelStyleGlass];
    CHECK([cell bezelStyle] == NSBezelStyleGlass);
    [cell setControlSize: NSControlSizeExtraLarge];
    CHECK([cell controlSize] == NSControlSizeExtraLarge);

    printf(failures ? "FAILED\n" : "PASS\n");
    return failures ? 1 : 0;
}
