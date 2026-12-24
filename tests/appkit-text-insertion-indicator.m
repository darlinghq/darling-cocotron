/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// NSTextInsertionIndicator stores its documented properties, defaults to the insertion point colour, the automatic
// mode and showing the effects view, and the font variation axis keys match those CoreText puts in its axis dictionaries.
#import <AppKit/AppKit.h>
#import <CoreText/CoreText.h>
#include <stdio.h>

static int failures;
static void expect(BOOL condition, const char *label)
{
    if (!condition)
        printf("FAIL %s\n", label);
    failures += !condition;
}

int main(void)
{
    // Unbuffered, so that a crash does not lose the failures already found.
    setvbuf(stdout, NULL, _IONBF, 0);
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    [NSApplication sharedApplication];

    NSTextInsertionIndicator *indicator =
        [[NSTextInsertionIndicator alloc] initWithFrame: NSMakeRect(0, 0, 2, 16)];
    expect([indicator isKindOfClass: [NSView class]], "is a view");
    expect([indicator automaticModeOptions] == NSTextInsertionIndicatorAutomaticModeOptionsShowEffectsView,
           "default options");
    // macOS 26.7.3 answers 100, which the enumeration does not have, until the indicator's window has been
    // shown. Darling does not copy that, so the mode is checked in a shown window.
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 300, 200)
                                                   styleMask: NSWindowStyleMaskTitled
                                                     backing: NSBackingStoreBuffered
                                                       defer: NO];
    [[window contentView] addSubview: indicator];
    [window makeKeyAndOrderFront: nil];
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.5]];
    expect([indicator displayMode] == NSTextInsertionIndicatorDisplayModeAutomatic, "automatic by default");
    expect([[indicator color] isEqual: [NSColor textInsertionPointColor]], "default colour");
    [indicator setColor: [NSColor redColor]];
    expect([[indicator color] isEqual: [NSColor redColor]], "set colour");
    [indicator setColor: nil];
    expect([[indicator color] isEqual: [NSColor textInsertionPointColor]], "nil resets the colour");
    [indicator setDisplayMode: NSTextInsertionIndicatorDisplayModeHidden];
    expect([indicator displayMode] == NSTextInsertionIndicatorDisplayModeHidden, "hidden");
    [indicator setAutomaticModeOptions: NSTextInsertionIndicatorAutomaticModeOptionsShowWhileTracking];
    expect([indicator automaticModeOptions] == NSTextInsertionIndicatorAutomaticModeOptionsShowWhileTracking,
           "options");
    [indicator setEffectsViewInserter: ^(NSView *view) {}];
    expect([indicator effectsViewInserter] != nil, "inserter is kept");
    [indicator removeFromSuperview];
    [indicator release];
    [window orderOut: nil];

    expect([NSFontVariationAxisIdentifierKey isEqualToString: (NSString *) kCTFontVariationAxisIdentifierKey],
           "identifier key");
    expect([NSFontVariationAxisMinimumValueKey isEqualToString: (NSString *) kCTFontVariationAxisMinimumValueKey],
           "minimum key");
    expect([NSFontVariationAxisMaximumValueKey isEqualToString: (NSString *) kCTFontVariationAxisMaximumValueKey],
           "maximum key");
    expect([NSFontVariationAxisDefaultValueKey isEqualToString: (NSString *) kCTFontVariationAxisDefaultValueKey],
           "default key");
    expect([NSFontVariationAxisNameKey isEqualToString: (NSString *) kCTFontVariationAxisNameKey], "name key");

    printf("%s\n", failures ? "FAILED" : "PASSED");
    [pool drain];
    return failures != 0;
}
