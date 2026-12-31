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

// Standalone guest test for -[CALayer setMargin:] / -margin SPI.
// Build: clang -DDARLING=1 -fno-objc-arc -framework Foundation -framework CoreGraphics -framework QuartzCore tests/quartzcore-layer-margin.m
#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#ifdef DARLING
#import <objc/runtime.h>
#include <dlfcn.h>
#include <string.h>
#endif
#include <stdio.h>

@interface CALayer (MarginSPI)
@property CGSize margin;
@end

@interface TestMarginTextLayer : CATextLayer
@end

@implementation TestMarginTextLayer
@end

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

    report("CATextLayer responds to setMargin:",
          [CATextLayer instancesRespondToSelector: @selector(setMargin:)]);
    report("CATextLayer subclass responds to setMargin:",
          [TestMarginTextLayer instancesRespondToSelector: @selector(setMargin:)]);
    report("NSObject does not respond to setMargin:",
          ![NSObject instancesRespondToSelector: @selector(setMargin:)]);

#ifdef DARLING
    // Unmeasured on real macOS: CALayer vs CATextLayer ownership, QuartzCore
    // residency, getter existence, CGSize encoding, default value, initWithLayer:
    // reset, round-trip storage, and instance isolation.
    report("CALayer responds to setMargin:",
          [CALayer instancesRespondToSelector: @selector(setMargin:)]);

    Method setMethod = class_getInstanceMethod([CALayer class], @selector(setMargin:));
    IMP setImp = setMethod != NULL ? method_getImplementation(setMethod) : NULL;
    Dl_info info;
    BOOL inQuartzCore = setImp != NULL && dladdr((const void *) setImp, &info) != 0 &&
                        info.dli_fname != NULL && strstr(info.dli_fname, "QuartzCore") != NULL;
    report("setMargin: lives in QuartzCore", inQuartzCore);

    report("CALayer responds to margin",
          [CALayer instancesRespondToSelector: @selector(margin)]);

    Method getMethod = class_getInstanceMethod([CALayer class], @selector(margin));
    char retType[64] = {0};
    char argType[64] = {0};
    char setRetType[64] = {0};
    if (getMethod != NULL)
        method_getReturnType(getMethod, retType, sizeof(retType));
    if (setMethod != NULL) {
        method_getReturnType(setMethod, setRetType, sizeof(setRetType));
        method_getArgumentType(setMethod, 2, argType, sizeof(argType));
    }
    report("margin return encoding matches CGSize",
          strcmp(retType, @encode(CGSize)) == 0);
    report("setMargin: return encoding is void",
          strcmp(setRetType, @encode(void)) == 0);
    report("setMargin: arg encoding matches CGSize",
          strcmp(argType, @encode(CGSize)) == 0);

    CALayer *a = [[CALayer alloc] init];
    CALayer *b = [[CALayer alloc] init];
    TestMarginTextLayer *textLayer = [[TestMarginTextLayer alloc] init];

    report("default margin is CGSizeZero on CALayer",
          CGSizeEqualToSize([a margin], CGSizeZero));
    report("default margin is CGSizeZero on CATextLayer subclass",
          CGSizeEqualToSize([textLayer margin], CGSizeZero));

    CGRect origBounds = CGRectMake(0, 0, 100, 40);
    [a setBounds: origBounds];
    [a setMargin: CGSizeMake(12.5, 7.25)];
    report("round-trip non-zero margin on CALayer",
          CGSizeEqualToSize([a margin], CGSizeMake(12.5, 7.25)));
    report("setting margin leaves bounds unchanged",
          CGRectEqualToRect([a bounds], origBounds));
    report("margin storage is per-instance",
          CGSizeEqualToSize([b margin], CGSizeZero));

    CALayer *copy = [[CALayer alloc] initWithLayer: a];
    report("initWithLayer: resets margin to CGSizeZero",
          CGSizeEqualToSize([copy margin], CGSizeZero));
    [copy release];

    [textLayer setMargin: CGSizeMake(4.0, 2.0)];
    report("round-trip margin on CATextLayer subclass",
          CGSizeEqualToSize([textLayer margin], CGSizeMake(4.0, 2.0)));
    [textLayer setMargin: CGSizeZero];
    report("round-trip back to CGSizeZero",
          CGSizeEqualToSize([textLayer margin], CGSizeZero));

    [textLayer release];
    [b release];
    [a release];
#endif

    [pool release];
    return failures != 0;
}
