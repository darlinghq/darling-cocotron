/*
 * Copyright (C) 2027 Lubos Dolezel
 *
 * Darling is free software: you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation, either version 3 of the License, or
 * (at your option) any later version.
 */
// What is left of an effect on an image view when it is over.
#import <AppKit/AppKit.h>
#include <dlfcn.h>
#include <stdio.h>

#pragma clang diagnostic ignored "-Wunguarded-availability"

static int checks, failures;
#define CHECK(condition, ...) do { \
    checks++; \
    if (!(condition)) { failures++; printf("FAIL line %d: ", __LINE__); printf(__VA_ARGS__); printf("\n"); } \
} while (0)

// The classes are looked up by name: Symbols has no i386 slice, and a build without Swift does not have it.
@protocol SymbolValues
+ (id)effect;
+ (id)transition;
+ (id)options;
@end
#define VALUE(name) ((Class<SymbolValues>)NSClassFromString(name))

static BOOL draws(NSImageView *view)
{
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.3]];
    NSBitmapImageRep *pixels = [view bitmapImageRepForCachingDisplayInRect:[view bounds]];
    [view cacheDisplayInRect:[view bounds] toBitmapImageRep:pixels];
    for (NSInteger y = 0; y < [pixels pixelsHigh]; y++)
    {
        for (NSInteger x = 0; x < [pixels pixelsWide]; x++)
        {
            if ([[pixels colorAtX:x y:y] alphaComponent] > 0.1)
                return YES;
        }
    }
    return NO;
}

static void checkImageView(void)
{
    if (dlopen("/System/Library/Frameworks/Symbols.framework/Symbols", RTLD_NOW) == NULL)
    {
        printf("no Symbols framework, effects not checked\n");
        return;
    }
    NSImage *star = [NSImage imageWithSystemSymbolName:@"star" accessibilityDescription:nil];
    NSImage *heart = [NSImage imageWithSystemSymbolName:@"heart" accessibilityDescription:nil];
    CHECK(star != nil && heart != nil, "no symbols");
    NSWindow *window = [[[NSWindow alloc] initWithContentRect:NSMakeRect(200, 200, 100, 100) styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO] autorelease];
    [window setReleasedWhenClosed:NO];
    NSImageView *view = [NSImageView imageViewWithImage:star];
    [view setFrame:NSMakeRect(0, 0, 50, 50)];
    [[window contentView] addSubview:view];
    [window orderFrontRegardless];
    id options = [VALUE(@"NSSymbolEffectOptions") options];
    id disappear = [VALUE(@"NSSymbolDisappearEffect") effect];
    CHECK(draws(view), "no symbol to begin with");

    [view addSymbolEffect:disappear options:options animated:NO];
    CHECK(!draws(view) && ![view isHidden] && [view image] == star, "disappear");
    [view addSymbolEffect:[VALUE(@"NSSymbolAppearEffect") effect] options:options animated:NO];
    CHECK(draws(view), "appear");
    [view addSymbolEffect:disappear options:options animated:NO];
    [view addSymbolEffect:[VALUE(@"NSSymbolBounceEffect") effect] options:options animated:NO];
    CHECK(draws(view), "bounce after disappear");

    // quirk: neither removing the effect nor another image brings the symbol back
    [view addSymbolEffect:disappear options:options animated:NO];
    [view removeSymbolEffectOfType:disappear options:options animated:NO];
    CHECK(!draws(view), "disappear removed by type");
    [view setSymbolImage:heart withContentTransition:[VALUE(@"NSSymbolReplaceContentTransition") transition]];
    CHECK([view image] == heart && !draws(view), "another symbol after disappear");
    [view removeAllSymbolEffectsWithOptions:options animated:NO];
    CHECK(draws(view), "all effects removed");

    if (NSClassFromString(@"NSSymbolDrawOffEffect") != Nil)
    {
        [view addSymbolEffect:[VALUE(@"NSSymbolDrawOffEffect") effect] options:options animated:NO];
        CHECK(!draws(view), "draw off");
        [view addSymbolEffect:[VALUE(@"NSSymbolDrawOnEffect") effect] options:options animated:NO];
        CHECK(draws(view), "draw on");
    }

    // an image that is no symbol stays
    NSImage *plain = [[[NSImage alloc] initWithSize:NSMakeSize(20, 20)] autorelease];
    [plain lockFocus];
    [[NSColor redColor] set];
    NSRectFill(NSMakeRect(0, 0, 20, 20));
    [plain unlockFocus];
    [view setImage:plain];
    [view addSymbolEffect:disappear options:options animated:NO];
    CHECK(draws(view), "disappear of a plain image");
    [window close];
}

static void checkOtherMethods(void)
{
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    NSFileWrapper *wrapper = [[[NSFileWrapper alloc] initRegularFileWithContents:[NSData data]] autorelease];
    NSImage *icon = [[[NSImage alloc] initWithSize:NSMakeSize(5, 5)] autorelease];
    [wrapper setIcon:icon];
#ifdef DARLING
    // macOS 27.3 no longer keeps it
    CHECK([wrapper icon] == icon, "icon of a file wrapper");
#endif
#pragma clang diagnostic pop
    NSAppleScript *script = [[[NSAppleScript alloc] initWithSource:@"return 1"] autorelease];
    CHECK([script richTextSource] == nil, "richTextSource before compiling");
    [script compileAndReturnError:NULL];
    CHECK([[[script richTextSource] string] isEqual:@"return 1"], "richTextSource: %s", [[[script richTextSource] string] UTF8String]);
    CHECK([[NSBundle mainBundle] contextHelpForKey:@"nothing"] == nil, "help without a help file");

    dispatch_semaphore_t answered = dispatch_semaphore_create(0);
#ifdef DARLING
    // macOS asks the user
    [[NSWorkspace sharedWorkspace] requestAuthorizationOfType:NSWorkspaceAuthorizationTypeReplaceFile completionHandler:^(NSWorkspaceAuthorization *authorization, NSError *error) {
        CHECK(authorization != nil && error == nil, "authorization");
        CHECK([[NSFileManager fileManagerWithAuthorization:authorization] fileExistsAtPath:@"/"], "fileManagerWithAuthorization:");
        dispatch_semaphore_signal(answered);
    }];
    CHECK(dispatch_semaphore_wait(answered, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC)) == 0, "the authorization handler was not called");
#endif
    NSIndexPath *one = [NSIndexPath indexPathForItem:1 inSection:0], *two = [NSIndexPath indexPathForItem:2 inSection:0];
    CHECK([[NSSet setWithCollectionViewIndexPath:one] isEqual:[NSSet setWithObject:one]], "set of an index path");
    NSSet *both = [NSSet setWithCollectionViewIndexPaths:[NSArray arrayWithObjects:one, two, nil]];
    __block NSUInteger seen = 0;
    [both enumerateIndexPathsWithOptions:0 usingBlock:^(NSIndexPath *path, BOOL *stop) { seen += [path item]; }];
    CHECK([both count] == 2 && seen == 3, "set of index paths");
}

int main(void)
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];
    checkOtherMethods();
    if ([NSImageView instancesRespondToSelector:@selector(addSymbolEffect:)])
        checkImageView();
    [pool drain];
    printf("%d checks, %d failures\n", checks, failures);
    return failures != 0;
}
