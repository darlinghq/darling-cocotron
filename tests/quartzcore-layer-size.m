/*
 This file is part of Darling.

 Copyright (C) 2026 Darling developers

 Darling is free software: you can redistribute it and/or modify
 it under the terms of the GNU General Public License as published by
 the Free Software Foundation, either version 3 of the License, or
 (at your option) any later version.

 Darling is distributed in the hope that it will be useful,
 but WITHOUT ANY WARRANTY; without even the implied warranty of
 MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 GNU General Public License for more details.

 You should have received a copy of the GNU General Public License
 along with Darling.  If not, see <http://www.gnu.org/licenses/>.
*/

// Standalone guest test for -[CALayer size] SPI.
// Build: clang -DDARLING=1 -fno-objc-arc -framework Foundation -framework CoreGraphics -framework QuartzCore tests/quartzcore-layer-size.m
#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#ifdef DARLING
#import <objc/runtime.h>
#include <dlfcn.h>
#include <string.h>
#endif
#include <stdio.h>

#ifdef DARLING
@interface CALayer (SizeSPI)
- (CGSize) size;
@end

@interface TestSizeLayerSubclass : CALayer
@end

@implementation TestSizeLayerSubclass
@end
#endif

static int failures;

static void report(const char *name, BOOL ok)
{
    printf("%s: %s\n", ok ? "PASS" : "FAIL", name);
    if (!ok)
        failures++;
}

int main(void)
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];

    report("NSObject does not respond to size",
           ![NSObject instancesRespondToSelector: @selector(size)]);

#ifdef DARLING
    // Unmeasured on real macOS: CALayer vs category ownership, QuartzCore IMP
    // residency, CGSize return encoding, default CGSizeZero, tracking bounds.size,
    // transform invariance, and KVC valueForKey:@"size".
    report("CALayer responds to size",
           [CALayer instancesRespondToSelector: @selector(size)]);
    report("CALayer subclass responds to size",
           [TestSizeLayerSubclass instancesRespondToSelector: @selector(size)]);

    Method m = class_getInstanceMethod([CALayer class], @selector(size));
    IMP imp = m != NULL ? method_getImplementation(m) : NULL;
    Dl_info info;
    BOOL inQuartzCore = imp != NULL && dladdr((const void *) imp, &info) != 0 &&
                        info.dli_fname != NULL && strstr(info.dli_fname, "QuartzCore") != NULL;
    report("size lives in QuartzCore", inQuartzCore);

    char retType[64] = {0};
    if (m != NULL)
        method_getReturnType(m, retType, sizeof(retType));
    report("size return encoding matches CGSize",
           strcmp(retType, @encode(CGSize)) == 0);

    TestSizeLayerSubclass *layer = [[TestSizeLayerSubclass alloc] init];
    report("default size is CGSizeZero",
           CGSizeEqualToSize([layer size], CGSizeZero));

    [layer setBounds: CGRectMake(5, 10, 320, 240)];
    report("size matches bounds.size after setBounds:",
           CGSizeEqualToSize([layer size], CGSizeMake(320, 240)));

    [layer setFrame: CGRectMake(12, 34, 640, 480)];
    report("size matches bounds.size after setFrame:",
           CGSizeEqualToSize([layer size], CGSizeMake(640, 480)));

    [layer setTransform: CATransform3DMakeScale(2.0, 2.0, 1.0)];
    report("size tracks bounds.size (not scaled frame.size)",
           CGSizeEqualToSize([layer size], CGSizeMake(640, 480)));

    id kvcSize = [layer valueForKey: @"size"];
    report("valueForKey:@\"size\" returns NSValue matching bounds.size",
           [kvcSize isKindOfClass: [NSValue class]] &&
           NSEqualSizes([kvcSize sizeValue], NSMakeSize(640, 480)));

    [layer release];
#endif

    [pool release];
    return failures != 0;
}
