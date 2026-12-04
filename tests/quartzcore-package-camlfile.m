/*
 * This file is part of Darling.
 *
 * Copyright (C) 2026 Darling Developers
 *
 * Darling is free software: you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation, either version 3 of the License, or
 * (at your option) any later version.
 *
 * Darling is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with Darling.  If not, see <http://www.gnu.org/licenses/>.
 */

#import <QuartzCore/QuartzCore.h>
#include <dlfcn.h>
#include <stdio.h>
#include <string.h>

#define EXPECT(cond, msg) do { if (!(cond)) { printf("FAIL: %s\n", msg); return 1; } } while (0)

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];

    NSString *const *camlFile = (NSString *const *) dlsym(RTLD_DEFAULT, "kCAPackageTypeCAMLFile");
    EXPECT(camlFile != NULL, "kCAPackageTypeCAMLFile is exported");
    EXPECT([*camlFile isKindOfClass: [NSString class]] && strcmp([*camlFile UTF8String], "com.apple.coreanimation-xml") == 0,
           "kCAPackageTypeCAMLFile has expected value");

    NSString *const *camlBundle = (NSString *const *) dlsym(RTLD_DEFAULT, "kCAPackageTypeCAMLBundle");
    EXPECT(camlBundle != NULL, "kCAPackageTypeCAMLBundle is exported");
    EXPECT([*camlBundle isKindOfClass: [NSString class]] && strcmp([*camlBundle UTF8String], "com.apple.coreanimation-bundle") == 0,
           "kCAPackageTypeCAMLBundle keeps its value");

    EXPECT(NSClassFromString(@"CAPackage") != Nil, "CAPackage class is present");

    [pool drain];
    printf("PASS: kCAPackageTypeCAMLFile\n");
    return 0;
}
