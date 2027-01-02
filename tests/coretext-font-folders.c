// Copyright (C) 2027 Lubos Dolezel
// Fonts in ~/Library/Fonts and /Library/Fonts are installed fonts: Core Text lists them, with their files there, and a font
// that is also in a later folder is one font, that of the first folder (the user's, the computer's, the system's; Apple's
// support documents give this order). The test installs a copy of a system font for a moment. Each look is that of a new
// process.
//
// Written from the documentation and run in Darling only, as it changes the user's fonts.
#include <CoreText/CoreText.h>
#include <copyfile.h>
#include <limits.h>
#include <pwd.h>
#include <spawn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>

extern char **environ;

static const char systemFont[] = "/System/Library/Fonts/HelveticaNeue.ttc";
static const char faceName[] = "HelveticaNeue-Bold";

// Exit status: 0 if the family has each face once and all of them in the file, and the font of the name is from there
static int look(const char *expected) {
    CFStringRef family = CFSTR("Helvetica Neue");
    CFDictionaryRef attributes = CFDictionaryCreate(NULL, (const void **) &kCTFontFamilyNameAttribute, (const void **) &family, 1,
                                                    &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    CFArrayRef faces = CTFontDescriptorCreateMatchingFontDescriptors(CTFontDescriptorCreateWithAttributes(attributes), NULL);
    CFMutableSetRef names = CFSetCreateMutable(NULL, 0, &kCFTypeSetCallBacks);
    int status = faces == NULL || CFArrayGetCount(faces) == 0;
    for (CFIndex i = 0; faces != NULL && i < CFArrayGetCount(faces); i++) {
        CTFontDescriptorRef face = CFArrayGetValueAtIndex(faces, i);
        CFStringRef name = CTFontDescriptorCopyAttribute(face, kCTFontNameAttribute);
        CFURLRef url = CTFontDescriptorCopyAttribute(face, kCTFontURLAttribute);
        char path[PATH_MAX] = "";
        CFURLGetFileSystemRepresentation(url, true, (UInt8 *) path, sizeof(path));
        if (CFSetContainsValue(names, name) || strcmp(path, expected) != 0) {
            printf("  a face is in %s\n", path);
            status = 1;
        }
        CFSetAddValue(names, name);
    }
    CFStringRef name = CFStringCreateWithCString(NULL, faceName, kCFStringEncodingUTF8);
    CTFontRef font = CTFontCreateWithName(name, 12, NULL);
    CFURLRef url = CTFontCopyAttribute(font, kCTFontURLAttribute);
    char path[PATH_MAX] = "";
    if (url == NULL || !CFURLGetFileSystemRepresentation(url, true, (UInt8 *) path, sizeof(path)) || strcmp(path, expected) != 0) {
        printf("  %s is in %s\n", faceName, path);
        status = 1;
    }
    return status;
}

static int expect(const char *self, const char *what, const char *expected) {
    char *arguments[] = {(char *) self, (char *) expected, NULL};
    pid_t child;
    int status = 1;
    fflush(stdout);
    if (posix_spawn(&child, self, NULL, NULL, arguments, environ) == 0)
        waitpid(child, &status, 0);
    if (status != 0)
        printf("FAIL: %s: expected the font in %s\n", what, expected);
    return status != 0;
}

int main(int argc, char *argv[]) {
    if (argc > 1)
        return look(argv[1]);
    if (access(systemFont, R_OK) != 0) {
        printf("SKIP: no %s\n", systemFont);
        return 77;
    }
    char user[PATH_MAX], computer[PATH_MAX], folder[PATH_MAX];
    const char *home = getpwuid(getuid())->pw_dir;
    snprintf(folder, sizeof(folder), "%s/Library/Fonts", home);
    mkdir(folder, 0755);
    snprintf(user, sizeof(user), "%s/font-folders-%d.ttc", folder, getpid());
    snprintf(computer, sizeof(computer), "/Library/Fonts/font-folders-%d.ttc", getpid());

    int failures = expect(argv[0], "installed by the system", systemFont);
    if (copyfile(systemFont, computer, NULL, COPYFILE_DATA) != 0) {
        perror(computer);
        return 1;
    }
    failures += expect(argv[0], "installed for the computer too", computer);
    if (copyfile(systemFont, user, NULL, COPYFILE_DATA) != 0) {
        perror(user);
        failures++;
    } else {
        failures += expect(argv[0], "installed for the user too", user);
    }
    unlink(computer);
    unlink(user);
    failures += expect(argv[0], "removed again", systemFont);
    if (failures == 0)
        printf("PASS\n");
    return failures != 0;
}
