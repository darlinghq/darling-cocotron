// AppKit constants that Mail and Shortcuts import: each has the value measured on macOS 26.7.3 and comes
// from AppKit, or on macOS also from UIFoundation, which AppKit re-exports. No window server needed.
// Build: clang appkit-mail-constants.m -framework AppKit -framework Foundation
#import <AppKit/AppKit.h>
#include <dlfcn.h>
#include <stdio.h>
#include <string.h>

static const struct { const char *name, *value; } strings[] = {
    {"NSReaderDelegateDocumentOption", "ReaderDelegate"},
    {"NSSharingServiceMailExportFileKey", "file"},
    {"NSSharingServiceMailExportFileObjectsKey", "fileObjects"},
    {"NSSharingServiceMailExportFilesKey", "files"},
    {"NSSharingServiceMailExportImageObjectsKey", "imageObjects"},
    {"NSSharingServiceMailExportImagesKey", "images"},
    {"NSSharingServiceMailExportTextKey", "text"},
    {"NSSharingServiceMailExportTextObjectKey", "textObject"},
    {"NSSharingServiceMailExportURLObjectKey", "URLObject"},
    {"NSSharingServiceMailExportWebArchiveObjectKey", "webArchiveObject"},
    {"_NSTextFormattingViewControllerFontAttributesComponentKey", "_NSTextFormattingViewControllerFontAttributesComponent"},
    {"_NSTextFormattingViewControllerFontSizeComponentKey", "_NSTextFormattingViewControllerFontSizeComponent"},
    {"_NSTextFormattingViewControllerTextAlignmentComponentKey", "_NSTextFormattingViewControllerTextAlignmentComponent"},
    {"_NSTextFormattingViewControllerTextBackgroundColorComponentKey", "_NSTextFormattingViewControllerTextBackgroundComponent"},
    {"NSWindowsMenuName", "NSWindowsMenu"},
};

int main(void) {
    int failures = 0;
    for (size_t i = 0; i < sizeof(strings) / sizeof(strings[0]); i++) {
        NSString **found = dlsym(RTLD_DEFAULT, strings[i].name);
        Dl_info info = {0};
        const char *file = found && dladdr(found, &info) && strrchr(info.dli_fname, '/') ? strrchr(info.dli_fname, '/') + 1 : "";
        if (found == NULL || strcmp([*found UTF8String], strings[i].value) != 0 ||
            (strcmp(file, "AppKit") != 0 && strcmp(file, "UIFoundation") != 0)) {
            printf("FAIL %s is %s in %s\n", strings[i].name, found ? [*found UTF8String] : "missing", file);
            failures++;
        }
    }
    if (failures == 0)
        printf("PASS\n");
    return failures != 0;
}
