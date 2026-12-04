#import <AppKit/AppKit.h>
#include <dlfcn.h>
#include <stdio.h>

static int failures;
#define CHECK(cond) do { if (!(cond)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #cond); failures++; } } while (0)

int main(void) {
    @autoreleasepool {
        @try {
        [NSApplication sharedApplication];
        NSWorkspace *ws = [NSWorkspace sharedWorkspace];
        CHECK(ws != nil);
        printf("has_LSCopyIconURLForContentType=%d\n",
               dlsym(RTLD_DEFAULT, "_LSCopyIconURLForContentType") != NULL);

        NSString *nilType = nil;
        CHECK([ws iconForFileType: nilType] == nil);

        NSImage *txtIcon = [ws iconForFileType: @"txt"];
        CHECK(txtIcon != nil);
        CHECK([txtIcon size].width > 0 && [txtIcon size].height > 0);

        NSImage *plainIcon = [ws iconForFileType: @"public.plain-text"];
        CHECK(plainIcon != nil);
        CHECK([plainIcon size].width > 0 && [plainIcon size].height > 0);

        NSImage *unknownIcon = [ws iconForFileType: @"com.example.unregistered-type"];
        CHECK(unknownIcon != nil);
        CHECK([unknownIcon size].width > 0 && [unknownIcon size].height > 0);
        } @catch (NSException *e) {
            fprintf(stderr, "UNCAUGHT %s: %s\n%s\n", [[e name] UTF8String], [[e reason] UTF8String],
                    [[[e callStackSymbols] description] UTF8String]);
            failures++;
        }
    }
    if (failures == 0)
        printf("PASS appkit-workspace-icon-fallback\n");
    return failures != 0;
}
