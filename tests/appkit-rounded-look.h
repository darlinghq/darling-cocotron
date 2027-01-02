// Copyright (C) 2026 Lubos Dolezel
//
// Included by the tests of the rounded look of the controls: it chooses that look for this process alone, before AppKit
// reads the setting (tests/appkit-control-look-setting.m tests the setting itself).
#include <CoreFoundation/CoreFoundation.h>

__attribute__((constructor)) static void chooseRoundedLook(void) {
    CFPreferencesSetAppValue(CFSTR("DarlingControlLook"), CFSTR("rounded"), kCFPreferencesCurrentApplication);
}
