// Copyright (C) 2026 Lubos Dolezel
//
// kCTFontManagerBundleIdentifier has the value of macOS 26.7.3. Prints PASS.
// CFLAGS: -framework CoreText -framework CoreFoundation
#include <CoreText/CoreText.h>
#include <stdio.h>

int main(void) {
    int passed = CFEqual(kCTFontManagerBundleIdentifier, CFSTR("com.apple.CoreText"));

    printf("%s: coretext_font_manager_bundle_identifier\n", passed ? "PASS" : "FAIL");
    return passed ? 0 : 1;
}
