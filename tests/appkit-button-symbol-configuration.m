// CFLAGS: -fno-objc-arc -framework Foundation -framework AppKit
//
// NSButton's public symbolConfiguration property: nil by default, reads back what was set, nil clears it, is held
// per button and stays valid after the caller releases its own reference. The configuration is only stored: the
// image the button shows is the one that was set, whatever the configuration says.
// The name, type and read/write access come from the public documentation of NSButton; that -image keeps returning
// the image that was set was observed on macOS 26.7.3. Sizing and drawing with the configuration are not implemented
// (see the note in NSButton.m), so nothing here checks them.
// Build: clang -fno-objc-arc -framework Foundation -framework AppKit appkit-button-symbol-configuration.m
// No display needed. Prints PASS/FAIL lines, then ALL PASSED or FAILED n.
#import <AppKit/AppKit.h>
#include <stdarg.h>
#include <stdio.h>

static int failures;
static void expect(BOOL ok, const char *format, ...) __attribute__((format(printf, 2, 3)));
static void expect(BOOL ok, const char *format, ...)
{
    va_list ap;
    va_start(ap, format);
    printf("%s ", ok ? "PASS" : "FAIL");
    vprintf(format, ap);
    printf("\n");
    va_end(ap);
    if (!ok)
        failures++;
}

int main(void)
{
    @autoreleasepool {
        NSButton *button = [[NSButton alloc] initWithFrame:NSMakeRect(0, 0, 80, 24)];
        NSButton *other = [[NSButton alloc] initWithFrame:NSMakeRect(0, 0, 80, 24)];
        expect([button symbolConfiguration] == nil, "defaults: a new button has no symbol configuration");

        NSImage *image = [[NSImage alloc] initWithSize:NSMakeSize(10, 10)];
        [button setImage:image];
        NSImageSymbolConfiguration *large = [NSImageSymbolConfiguration configurationWithPointSize:30
                                                                                            weight:NSFontWeightRegular];
        [button setSymbolConfiguration:large];
        expect([button symbolConfiguration] != nil, "set: the configuration reads back non-nil");
        expect([button image] == image, "set: the button keeps the image that was set");
        expect([other symbolConfiguration] == nil, "per instance: another button is untouched");

        // The button holds its own reference to what it was given; an autorelease pool drain must not free it.
        @autoreleasepool {
            [other setSymbolConfiguration:[NSImageSymbolConfiguration configurationWithScale:NSImageSymbolScaleLarge]];
        }
        expect([other symbolConfiguration] != nil && [[other symbolConfiguration] isKindOfClass:[NSImageSymbolConfiguration class]],
               "the stored configuration outlives the caller's autoreleased one");
        expect([button symbolConfiguration] != [other symbolConfiguration], "per instance: the two buttons hold different ones");

        [button setSymbolConfiguration:nil];
        expect([button symbolConfiguration] == nil, "nil clears the configuration");
        expect([other symbolConfiguration] != nil, "clearing one button leaves the other's");

        [button release];
        [other release];
        [image release];
        expect(YES, "releasing buttons that hold a configuration survives");
    }
    if (failures) {
        printf("FAILED %d\n", failures);
        return 1;
    }
    printf("ALL PASSED\n");
    return 0;
}
