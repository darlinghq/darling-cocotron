/*
 * Copyright (C) 2027 Lubos Dolezel
 *
 * Darling is free software: you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation, either version 3 of the License, or
 * (at your option) any later version.
 */
// The values of the Symbols framework, and what is left of an effect on an image view when it is over.
#import <AppKit/AppKit.h>
#import <Symbols/Symbols.h>
#include <objc/runtime.h>
#include <stdio.h>

static int checks, failures;
#define CHECK(condition, ...) do { \
    checks++; \
    if (!(condition)) { failures++; printf("FAIL line %d: ", __LINE__); printf(__VA_ARGS__); printf("\n"); } \
} while (0)

static void checkValue(id value, Class expected)
{
    CHECK([value isKindOfClass:expected], "%s: not made", class_getName(expected));
    id copy = [[value copy] autorelease];
    CHECK([copy isKindOfClass:expected], "%s: not copied", class_getName(expected));
    NSError *error = nil;
    NSData *archive = [NSKeyedArchiver archivedDataWithRootObject:value requiringSecureCoding:YES error:&error];
    id decoded = archive != nil ? [NSKeyedUnarchiver unarchivedObjectOfClass:[value class] fromData:archive error:&error] : nil;
    CHECK([decoded isKindOfClass:expected], "%s: not archived: %s", class_getName(expected), [[error description] UTF8String]);
}

static void checkValues(void) API_AVAILABLE(macos(14.0));
static void checkValues(void)
{
#define EFFECT(name, method) checkValue([name method], [name class])
    EFFECT(NSSymbolAppearEffect, effect);
    checkValue([[NSSymbolAppearEffect appearDownEffect] effectWithByLayer], [NSSymbolAppearEffect class]);
    checkValue([[NSSymbolAppearEffect appearUpEffect] effectWithWholeSymbol], [NSSymbolAppearEffect class]);
    checkValue([[NSSymbolDisappearEffect disappearDownEffect] effectWithByLayer], [NSSymbolDisappearEffect class]);
    checkValue([[NSSymbolDisappearEffect disappearUpEffect] effectWithWholeSymbol], [NSSymbolDisappearEffect class]);
    checkValue([[NSSymbolBounceEffect bounceUpEffect] effectWithByLayer], [NSSymbolBounceEffect class]);
    checkValue([[NSSymbolBounceEffect bounceDownEffect] effectWithWholeSymbol], [NSSymbolBounceEffect class]);
    checkValue([[NSSymbolPulseEffect effect] effectWithByLayer], [NSSymbolPulseEffect class]);
    checkValue([[NSSymbolScaleEffect scaleUpEffect] effectWithByLayer], [NSSymbolScaleEffect class]);
    checkValue([[NSSymbolScaleEffect scaleDownEffect] effectWithWholeSymbol], [NSSymbolScaleEffect class]);
    checkValue([[[[NSSymbolVariableColorEffect effect] effectWithCumulative] effectWithDimInactiveLayers] effectWithReversing], [NSSymbolVariableColorEffect class]);
    checkValue([[[[NSSymbolVariableColorEffect effect] effectWithIterative] effectWithHideInactiveLayers] effectWithNonReversing], [NSSymbolVariableColorEffect class]);
    EFFECT(NSSymbolAutomaticContentTransition, transition);
    EFFECT(NSSymbolReplaceContentTransition, transition);
    checkValue([[NSSymbolReplaceContentTransition replaceDownUpTransition] transitionWithByLayer], [NSSymbolReplaceContentTransition class]);
    checkValue([[NSSymbolReplaceContentTransition replaceOffUpTransition] transitionWithWholeSymbol], [NSSymbolReplaceContentTransition class]);
    EFFECT(NSSymbolReplaceContentTransition, replaceUpUpTransition);

    Class options = [NSSymbolEffectOptions class];
    checkValue([NSSymbolEffectOptions options], options);
    checkValue([[NSSymbolEffectOptions optionsWithRepeating] optionsWithSpeed:1.5], options);
    checkValue([[NSSymbolEffectOptions optionsWithSpeed:0.5] optionsWithRepeatCount:3], options);
    checkValue([[NSSymbolEffectOptions optionsWithRepeatCount:3] optionsWithNonRepeating], options);
    checkValue([[NSSymbolEffectOptions optionsWithNonRepeating] optionsWithRepeating], options);

    if (@available(macOS 15.0, *))
    {
        checkValue([[NSSymbolBreatheEffect breathePlainEffect] effectWithByLayer], [NSSymbolBreatheEffect class]);
        EFFECT(NSSymbolBreatheEffect, breathePulseEffect);
        checkValue([[NSSymbolRotateEffect rotateClockwiseEffect] effectWithByLayer], [NSSymbolRotateEffect class]);
        EFFECT(NSSymbolRotateEffect, rotateCounterClockwiseEffect);
        EFFECT(NSSymbolWiggleEffect, wiggleBackwardEffect);
        EFFECT(NSSymbolWiggleEffect, wiggleClockwiseEffect);
        EFFECT(NSSymbolWiggleEffect, wiggleCounterClockwiseEffect);
        EFFECT(NSSymbolWiggleEffect, wiggleCustomAngleEffect:37.5);
        EFFECT(NSSymbolWiggleEffect, wiggleDownEffect);
        EFFECT(NSSymbolWiggleEffect, wiggleForwardEffect);
        EFFECT(NSSymbolWiggleEffect, wiggleLeftEffect);
        EFFECT(NSSymbolWiggleEffect, wiggleRightEffect);
        checkValue([[NSSymbolWiggleEffect wiggleUpEffect] effectWithWholeSymbol], [NSSymbolWiggleEffect class]);
        Class behavior = [NSSymbolEffectOptionsRepeatBehavior class];
        checkValue([NSSymbolEffectOptionsRepeatBehavior behaviorContinuous], behavior);
        checkValue([NSSymbolEffectOptionsRepeatBehavior behaviorPeriodic], behavior);
        checkValue([NSSymbolEffectOptionsRepeatBehavior behaviorPeriodicWithCount:2], behavior);
        checkValue([NSSymbolEffectOptionsRepeatBehavior behaviorPeriodicWithDelay:1.25], behavior);
        checkValue([NSSymbolEffectOptions optionsWithRepeatBehavior:[NSSymbolEffectOptionsRepeatBehavior behaviorPeriodicWithCount:2 delay:1.25]], options);
        // the class that makes it is not the class of the result
        checkValue([NSSymbolReplaceContentTransition magicTransitionWithFallback:[NSSymbolReplaceContentTransition transition]], [NSSymbolContentTransition class]);
    }
    if (@available(macOS 26.0, *))
    {
        checkValue([[NSSymbolDrawOnEffect effect] effectWithIndividually], [NSSymbolDrawOnEffect class]);
        checkValue([[[NSSymbolDrawOffEffect effect] effectWithByLayer] effectWithReversed], [NSSymbolDrawOffEffect class]);
        checkValue([[NSSymbolDrawOffEffect effect] effectWithNonReversed], [NSSymbolDrawOffEffect class]);
    }
}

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

static void checkImageView(void) API_AVAILABLE(macos(14.0));
static void checkImageView(void)
{
    NSImage *star = [NSImage imageWithSystemSymbolName:@"star" accessibilityDescription:nil];
    NSImage *heart = [NSImage imageWithSystemSymbolName:@"heart" accessibilityDescription:nil];
    CHECK(star != nil && heart != nil, "no symbols");
    NSWindow *window = [[[NSWindow alloc] initWithContentRect:NSMakeRect(200, 200, 100, 100) styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO] autorelease];
    [window setReleasedWhenClosed:NO];
    NSImageView *view = [NSImageView imageViewWithImage:star];
    [view setFrame:NSMakeRect(0, 0, 50, 50)];
    [[window contentView] addSubview:view];
    [window orderFrontRegardless];
    NSSymbolEffectOptions *options = [NSSymbolEffectOptions options];
    NSSymbolDisappearEffect *disappear = [NSSymbolDisappearEffect effect];
    CHECK(draws(view), "no symbol to begin with");

    [view addSymbolEffect:disappear options:options animated:NO];
    CHECK(!draws(view) && ![view isHidden] && [view image] == star, "disappear");
    [view addSymbolEffect:[NSSymbolAppearEffect effect] options:options animated:NO];
    CHECK(draws(view), "appear");
    [view addSymbolEffect:disappear options:options animated:NO];
    [view addSymbolEffect:[NSSymbolBounceEffect effect] options:options animated:NO];
    CHECK(draws(view), "bounce after disappear");

    // quirk: neither removing the effect nor another image brings the symbol back
    [view addSymbolEffect:disappear options:options animated:NO];
    [view removeSymbolEffectOfType:disappear options:options animated:NO];
    CHECK(!draws(view), "disappear removed by type");
    [view setSymbolImage:heart withContentTransition:[NSSymbolReplaceContentTransition transition]];
    CHECK([view image] == heart && !draws(view), "another symbol after disappear");
    [view removeAllSymbolEffectsWithOptions:options animated:NO];
    CHECK(draws(view), "all effects removed");

    if (@available(macOS 26.0, *))
    {
        [view addSymbolEffect:[NSSymbolDrawOffEffect effect] options:options animated:NO];
        CHECK(!draws(view), "draw off");
        [view addSymbolEffect:[NSSymbolDrawOnEffect effect] options:options animated:NO];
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
    if (@available(macOS 14.0, *))
    {
        checkValues();
        checkImageView();
    }
    [pool drain];
    printf("%d checks, %d failures\n", checks, failures);
    return failures != 0;
}
