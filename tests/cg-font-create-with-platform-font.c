// Copyright (C) 2026 Darling Developers

#include <ApplicationServices/ApplicationServices.h>
#include <dlfcn.h>
#include <stdio.h>

// CGFontCreateWithPlatformFont is deprecated and takes a pointer to a legacy ATSFontRef. It must
// be exported (libcairo's quartz backend binds it at load time) and report failure with NULL.
typedef CGFontRef (*CreateFn)(void *);

int main(void) {
    CreateFn create = (CreateFn) dlsym(RTLD_DEFAULT, "CGFontCreateWithPlatformFont");
    if (!create) {
        printf("FAIL: CGFontCreateWithPlatformFont is not exported\n");
        return 1;
    }
    unsigned long atsFont = 1;
    if (create(&atsFont) != NULL || create(NULL) != NULL) {
        printf("FAIL: expected NULL for an unresolvable platform font\n");
        return 1;
    }
    printf("PASS\n");
    return 0;
}
