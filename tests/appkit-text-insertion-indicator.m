/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// NSTextInsertionIndicator stores its documented properties, defaults to the insertion point colour and the automatic
// mode, and the font variation axis keys match those CoreText puts in its axis dictionaries.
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
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    [NSApplication sharedApplication];

    NSTextInsertionIndicator *indicator =
        [[NSTextInsertionIndicator alloc] initWithFrame: NSMakeRect(0, 0, 2, 16)];
    expect([indicator isKindOfClass: [NSView class]], "is a view");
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
    [indicator release];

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
