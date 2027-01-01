// CFLAGS: -framework AppKit -framework Foundation
// The print panel job style hints and the Play and Pause template image names
// are exported by AppKit. The expected values are the ones a program run in a Darling
// guest read from the shared cache of macOS 26.6.2 (25G83).
#import <AppKit/AppKit.h>
#include <dlfcn.h>
#include <stdio.h>

static const struct {
    const char *name;
    const char *value;
} constants[] = {
    {"NSPrintPhotoJobStyleHint", "Photo"},
    {"NSPrintAllPresetsJobStyleHint", "All"},
    {"NSPrintNoPresetsJobStyleHint", "None"},
    {"NSImageNamePlayTemplate", "NSPlayTemplate"},
    {"NSImageNamePauseTemplate", "NSPauseTemplate"},
};

int main(void) {
    int failures = 0;
    @autoreleasepool {
        for (size_t i = 0; i < sizeof(constants) / sizeof(constants[0]); i++) {
            NSString **symbol = (NSString **) dlsym(RTLD_DEFAULT, constants[i].name);
            if (symbol == NULL || ![*symbol isEqualToString: @(constants[i].value)]) {
                printf("FAIL: %s\n", constants[i].name);
                failures++;
            }
        }
    }
    if (failures == 0)
        printf("PASS: appkit-play-pause-photo-names\n");
    return failures != 0;
}
