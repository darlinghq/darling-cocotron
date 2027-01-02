// Copyright (C) 2027 Marco Rolappe
//
// The colour space and the ColorSync profile of a display, and CGColorCreate without a colour space or components.
// QUIRK test, observed on macOS 15.8.3 (arm64 and x86_64): a display has a profile and its colour space has ICC
// data; an id that names no display has the sRGB colour space; CGColorCreate gives NULL for either argument that is
// NULL. A line is "note" where a value is only observed.
// The CGColorCreate cases run in a process of their own, so that a crash is a result and not the end of the test.
#include <ApplicationServices/ApplicationServices.h>
#include <spawn.h>
#include <stdio.h>
#include <string.h>
#include <sys/wait.h>
#include <unistd.h>

extern char **environ;
extern CGColorSpaceRef CGColorSpaceCreateWithPlatformColorSpace(const void *);

static int failures;

static void note(const char *what, const char *value)
{
    printf("note %s: %s\n", what, value);
}

static void expect(const char *what, const char *value, const char *wanted)
{
    if (strcmp(value, wanted) == 0) {
        printf("ok %s: %s\n", what, value);
    } else {
        printf("FAIL %s: %s (expected %s)\n", what, value, wanted);
        failures++;
    }
}

static const char *yesNo(int value)
{
    return value ? "yes" : "no";
}

static void text(CFStringRef string, char *out, size_t size)
{
    if (string == NULL || !CFStringGetCString(string, out, (CFIndex) size, kCFStringEncodingUTF8))
        snprintf(out, size, "NULL");
}

static void drawn(CGColorRef color, char *out, size_t size)
{
    unsigned char pixel[4] = {0, 0, 0, 0};
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(pixel, 1, 1, 8, 4, rgb, kCGImageAlphaPremultipliedLast);
    if (context != NULL && color != NULL) {
        CGContextSetFillColorWithColor(context, color);
        CGContextFillRect(context, CGRectMake(0, 0, 1, 1));
        snprintf(out, size, "%u %u %u %u", pixel[0], pixel[1], pixel[2], pixel[3]);
    } else {
        snprintf(out, size, "NULL");
    }
    CGContextRelease(context);
    CGColorSpaceRelease(rgb);
}

// `known` is set for the main display and the id 0, where values are expected; other ids are only observed.
static void display(const char *label, uint32_t id, int known)
{
    char what[96], value[512];
#define NAME(suffix) (snprintf(what, sizeof what, "%s %s", label, suffix), what)
    ColorSyncProfileRef profile = ColorSyncProfileCreateWithDisplayID(id);
    if (known)
        expect(NAME("profile"), yesNo(profile != NULL), "yes");
    else
        note(NAME("profile"), yesNo(profile != NULL));

    CGColorSpaceRef space = CGDisplayCopyColorSpace(id);
    expect(NAME("colour space"), yesNo(space != NULL), "yes");

    if (space != NULL) {
        snprintf(value, sizeof value, "%d", (int) CGColorSpaceGetModel(space));
        expect(NAME("model"), value, "1");
        snprintf(value, sizeof value, "%zu", CGColorSpaceGetNumberOfComponents(space));
        expect(NAME("components"), value, "3");

        CFDataRef icc = CGColorSpaceCopyICCData(space);
        expect(NAME("ICC data"), yesNo(icc != NULL), "yes");

        CFStringRef name = CGColorSpaceCopyName(space);
        text(name, value, sizeof value);
        note(NAME("name"), value);
        if (name != NULL)
            CFRelease(name);

        CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
        note(NAME("equals device RGB"), yesNo(CFEqual(space, rgb)));
        CGColorSpaceRelease(rgb);
        CGColorSpaceRef srgb = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
        // A display has its own space; an id that names no display has sRGB.
        if (known)
            note(NAME("equals sRGB"), yesNo(srgb != NULL && CFEqual(space, srgb)));
        else
            expect(NAME("equals sRGB"), yesNo(srgb != NULL && CFEqual(space, srgb)), "yes");
        CGColorSpaceRelease(srgb);
        CGColorSpaceRef again = CGDisplayCopyColorSpace(id);
        note(NAME("equals a second copy"), yesNo(again != NULL && CFEqual(space, again)));
        CGColorSpaceRelease(again);
        note(NAME("supports output"), yesNo(CGColorSpaceSupportsOutput(space)));
        note(NAME("wide gamut"), yesNo(CGColorSpaceIsWideGamutRGB(space)));

        if (profile != NULL) {
            CFDataRef data = ColorSyncProfileCopyData(profile, NULL);
            note(NAME("ICC data is that of the profile"), yesNo(icc != NULL && data != NULL && CFEqual(icc, data)));
            if (data != NULL)
                CFRelease(data);
        }
        if (icc != NULL)
            CFRelease(icc);
    }

    if (profile != NULL) {
        CFStringRef description = ColorSyncProfileCopyDescriptionString(profile);
        text(description, value, sizeof value);
        note(NAME("profile description"), value);
        if (description != NULL)
            CFRelease(description);

        // The way of a program that draws in the colour space of the display.
        CGColorSpaceRef fromProfile = CGColorSpaceCreateWithPlatformColorSpace(profile);
        expect(NAME("space from the profile"), yesNo(fromProfile != NULL), "yes");
        if (fromProfile != NULL) {
            const CGFloat components[4] = {1.0, 0.5, 0.25, 1.0};
            CGColorRef color = CGColorCreate(fromProfile, components);
            expect(NAME("colour in it"), yesNo(color != NULL), "yes");
            drawn(color, value, sizeof value);
            note(NAME("1 0.5 0.25 in it, drawn into device RGB"), value);
            CGColorRelease(color);
            CGColorSpaceRelease(fromProfile);
        }
        CFRelease(profile);
    }
#undef NAME
}

static int create(const char *which)
{
    const CGFloat components[4] = {1.0, 0.5, 0.25, 1.0};
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGColorSpaceRef space = strcmp(which, "components") == 0 ? rgb : NULL;
    const CGFloat *given = strcmp(which, "space") == 0 ? components : NULL;
    CGColorRef color = CGColorCreate(space, given);
    CGColorSpaceRelease(rgb);
    return color == NULL ? 10 : 11;
}

static void createInChild(const char *program, const char *which, const char *what)
{
    char *arguments[] = {(char *) program, (char *) which, NULL};
    char value[32] = "not started";
    pid_t pid;
    int status;
    fflush(stdout);
    if (posix_spawn(&pid, program, NULL, NULL, arguments, environ) == 0 && waitpid(pid, &status, 0) == pid) {
        if (WIFSIGNALED(status))
            snprintf(value, sizeof value, "signal %d", WTERMSIG(status));
        else if (WEXITSTATUS(status) == 10)
            snprintf(value, sizeof value, "NULL");
        else if (WEXITSTATUS(status) == 11)
            snprintf(value, sizeof value, "a colour");
        else
            snprintf(value, sizeof value, "exit %d", WEXITSTATUS(status));
    }
    expect(what, value, "NULL");
}

int main(int argc, char **argv)
{
    if (argc > 1)
        return create(argv[1]);

    uint32_t count = 0;
    CGGetActiveDisplayList(0, NULL, &count);
    printf("note active displays: %u\n", count);

    CGDirectDisplayID main_display = CGMainDisplayID();
    display("main display", main_display, 1);
    display("display 0", 0, 1);
    display("display 12345", 12345, 0);

    createInChild(argv[0], "space", "CGColorCreate(NULL, components)");
    createInChild(argv[0], "components", "CGColorCreate(device RGB, NULL)");
    createInChild(argv[0], "nothing", "CGColorCreate(NULL, NULL)");

    printf("%s coregraphics-display-color-space: %d failures\n", failures ? "FAIL" : "PASS", failures);
    printf("end of probe\n");
    return failures ? 1 : 0;
}
