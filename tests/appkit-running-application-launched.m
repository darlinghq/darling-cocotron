// Copyright (C) 2027 Lubos Dolezel
//
// NSRunningApplication lists an application that was launched although its
// program never starts NSApplication.
#import <AppKit/AppKit.h>
#import <CoreServices/CoreServices.h>
#include <stdio.h>
#include <unistd.h>

static NSString *const kIdentifier = @"org.darlinghq.test.listed-instance";

static unsigned long starts(NSString *log) {
    NSString *text = [NSString stringWithContentsOfFile: log encoding: NSUTF8StringEncoding error: NULL];
    return [[text componentsSeparatedByString: @"\n"] count] - 1;
}

int main(int argc, char **argv) {
    @autoreleasepool {
        NSString *own = [[NSBundle mainBundle] bundlePath];
        if ([own hasSuffix: @".app"]) {
            FILE *f = fopen([[[own stringByDeletingLastPathComponent] stringByAppendingPathComponent: @"starts"] fileSystemRepresentation], "a");
            fprintf(f, "%d\n", getpid());
            fclose(f);
            sleep(60);
            return 0;
        }

        NSFileManager *files = [NSFileManager defaultManager];
        NSString *dir = [NSString stringWithFormat: @"/tmp/listed-instance-%d", getpid()];
        NSString *app = [dir stringByAppendingPathComponent: @"Launched.app"];
        NSString *macos = [app stringByAppendingPathComponent: @"Contents/MacOS"];
        NSString *log = [dir stringByAppendingPathComponent: @"starts"];
        [files createDirectoryAtPath: macos withIntermediateDirectories: YES attributes: nil error: NULL];
        [files copyItemAtPath: @(argv[0]) toPath: [macos stringByAppendingPathComponent: @"launched"] error: NULL];
        [@{ @"CFBundleExecutable": @"launched", @"CFBundleIdentifier": kIdentifier, @"CFBundlePackageType": @"APPL", @"LSUIElement": @YES }
            writeToFile: [app stringByAppendingPathComponent: @"Contents/Info.plist"] atomically: YES];

        NSURL *url = [NSURL fileURLWithPath: app];
        OSStatus first = LSOpenCFURLRef((CFURLRef) url, NULL);
        for (int i = 0; i < 100 && starts(log) == 0; i++)
            usleep(100000);
        sleep(2);
        NSArray *listed = [NSRunningApplication runningApplicationsWithBundleIdentifier: kIdentifier];
        unsigned long count = starts(log), found = [listed count];

        NSString *text = [NSString stringWithContentsOfFile: log encoding: NSUTF8StringEncoding error: NULL];
        for (NSString *line in [text componentsSeparatedByString: @"\n"])
            if ([line intValue] > 1)
                kill([line intValue], SIGKILL);
        [files removeItemAtPath: dir error: NULL];

        if (first != noErr || count != 1 || found != 1) {
            printf("FAIL first=%d instances=%lu listed=%lu\n", (int) first, count, found);
            return 1;
        }
        printf("PASS\n");
    }
    return 0;
}
