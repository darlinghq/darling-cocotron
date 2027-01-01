// Copyright (C) 2026 Darling Developers
//
// -orderFrontStandardAboutPanelWithOptions: accepts partial options dictionaries without
// Copyright or CFBundleShortVersionString: omitting Copyright keeps the default legal text
// instead of raising on nil, and omitting ApplicationVersion without CFBundleShortVersionString
// formats Version cleanly instead of producing "Version (null)".
// Build: clang -framework AppKit appkit-about-panel-options.m
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expect(BOOL ok, const char *what) {
    if (!ok) {
        fprintf(stderr, "FAIL: %s\n", what);
        failures++;
    }
}

static NSTextField *findField(NSView *view, NSString *string) {
    if ([view isKindOfClass: [NSTextField class]] && [[(NSTextField *) view stringValue] isEqualToString: string])
        return (NSTextField *) view;
    for (NSView *sub in [view subviews]) {
        NSTextField *f = findField(sub, string);
        if (f)
            return f;
    }
    return nil;
}

static BOOL anyFieldContains(NSView *view, NSString *needle) {
    if ([view isKindOfClass: [NSTextField class]]) {
        NSString *s = [(NSTextField *) view stringValue];
        if (s != nil && [s rangeOfString: needle].location != NSNotFound)
            return YES;
    }
    for (NSView *sub in [view subviews]) {
        if (anyFieldContains(sub, needle))
            return YES;
    }
    return NO;
}

static NSWindow *aboutWindowShowing(NSString *name) {
    for (NSWindow *w in [NSApp windows]) {
        if (findField([w contentView], name) != nil)
            return w;
    }
    return nil;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];

        // 1. Partial options omitting Copyright and versions (like Notes.app's About Notes).
        BOOL raised = NO;
        @try {
            NSDictionary *opts = [NSDictionary dictionaryWithObject: @"AboutOptTest"
                                                             forKey: NSAboutPanelOptionApplicationName];
            [NSApp orderFrontStandardAboutPanelWithOptions: opts];
        } @catch (NSException *e) {
            raised = YES;
            fprintf(stderr, "exception 1: %s: %s\n", [[e name] UTF8String], [[e reason] UTF8String]);
        }
        expect(!raised, "omitting Copyright does not raise");
        NSWindow *panel = aboutWindowShowing(@"AboutOptTest");
        expect(panel != nil, "panel displays ApplicationName from options");
        if (panel != nil)
            expect(!anyFieldContains([panel contentView], @"(null)"), "missing CFBundleShortVersionString does not show (null)");

        // 2. Version option alone without ApplicationVersion or CFBundleShortVersionString.
        raised = NO;
        @try {
            NSDictionary *opts = [NSDictionary dictionaryWithObjectsAndKeys:
                                                       @"AboutOptTest", NSAboutPanelOptionApplicationName,
                                                       @"42", NSAboutPanelOptionVersion,
                                                       nil];
            [NSApp orderFrontStandardAboutPanelWithOptions: opts];
        } @catch (NSException *e) {
            raised = YES;
            fprintf(stderr, "exception 2: %s: %s\n", [[e name] UTF8String], [[e reason] UTF8String]);
        }
        expect(!raised, "Version option without Copyright does not raise");
        panel = aboutWindowShowing(@"AboutOptTest");
        expect(panel != nil && findField([panel contentView], @"Version 42") != nil, "Version option formats as 'Version 42'");
        if (panel != nil)
            expect(!anyFieldContains([panel contentView], @"(null)"), "Version option does not show (null)");

        // 3. Explicit Copyright option is applied, empty string replaces default " ", and omitting restores " ".
        raised = NO;
        @try {
            NSDictionary *opts = [NSDictionary dictionaryWithObjectsAndKeys:
                                                       @"AboutOptTest", NSAboutPanelOptionApplicationName,
                                                       @"1", NSAboutPanelOptionVersion,
                                                       @"Copyright 2026 Test", @"Copyright",
                                                       nil];
            [NSApp orderFrontStandardAboutPanelWithOptions: opts];
        } @catch (NSException *e) {
            raised = YES;
            fprintf(stderr, "exception 3: %s: %s\n", [[e name] UTF8String], [[e reason] UTF8String]);
        }
        expect(!raised, "explicit Copyright option does not raise");
        panel = aboutWindowShowing(@"AboutOptTest");
        expect(panel != nil && findField([panel contentView], @"Copyright 2026 Test") != nil, "explicit Copyright text is displayed");

        raised = NO;
        @try {
            NSDictionary *opts = [NSDictionary dictionaryWithObjectsAndKeys:
                                                       @"AboutOptTest", NSAboutPanelOptionApplicationName,
                                                       @"1", NSAboutPanelOptionVersion,
                                                       @"", @"Copyright",
                                                       nil];
            [NSApp orderFrontStandardAboutPanelWithOptions: opts];
        } @catch (NSException *e) {
            raised = YES;
            fprintf(stderr, "exception 4: %s: %s\n", [[e name] UTF8String], [[e reason] UTF8String]);
        }
        expect(!raised, "empty Copyright string does not raise");
        panel = aboutWindowShowing(@"AboutOptTest");
        expect(panel != nil && findField([panel contentView], @"Copyright 2026 Test") == nil && findField([panel contentView], @" ") == nil && findField([panel contentView], @"") != nil, "empty Copyright replaces default legal text");

        // 4. Both ApplicationVersion and Version together without Copyright restore default legal text.
        raised = NO;
        @try {
            NSDictionary *opts = [NSDictionary dictionaryWithObjectsAndKeys:
                                                       @"AboutOptTest", NSAboutPanelOptionApplicationName,
                                                       @"2.0", NSAboutPanelOptionApplicationVersion,
                                                       @"99", NSAboutPanelOptionVersion,
                                                       nil];
            [NSApp orderFrontStandardAboutPanelWithOptions: opts];
        } @catch (NSException *e) {
            raised = YES;
            fprintf(stderr, "exception 5: %s: %s\n", [[e name] UTF8String], [[e reason] UTF8String]);
        }
        expect(!raised, "ApplicationVersion + Version without Copyright does not raise");
        panel = aboutWindowShowing(@"AboutOptTest");
        expect(panel != nil && findField([panel contentView], @"2.0 (99)") != nil, "ApplicationVersion + Version formats as '2.0 (99)'");
        expect(panel != nil && findField([panel contentView], @" ") != nil, "omitting Copyright restores default legal text");

        // 5. Empty ApplicationVersion/Version strings do not produce "()" or " (99)".
        raised = NO;
        @try {
            NSDictionary *opts = [NSDictionary dictionaryWithObjectsAndKeys:
                                                       @"AboutOptTest", NSAboutPanelOptionApplicationName,
                                                       @"", NSAboutPanelOptionApplicationVersion,
                                                       @"", NSAboutPanelOptionVersion,
                                                       nil];
            [NSApp orderFrontStandardAboutPanelWithOptions: opts];
        } @catch (NSException *e) {
            raised = YES;
            fprintf(stderr, "exception 6: %s: %s\n", [[e name] UTF8String], [[e reason] UTF8String]);
        }
        expect(!raised, "empty ApplicationVersion + Version does not raise");
        panel = aboutWindowShowing(@"AboutOptTest");
        expect(panel != nil && !anyFieldContains([panel contentView], @"()"), "empty version strings do not produce ()");

        raised = NO;
        @try {
            NSDictionary *opts = [NSDictionary dictionaryWithObjectsAndKeys:
                                                       @"AboutOptTest", NSAboutPanelOptionApplicationName,
                                                       @"", NSAboutPanelOptionApplicationVersion,
                                                       @"99", NSAboutPanelOptionVersion,
                                                       nil];
            [NSApp orderFrontStandardAboutPanelWithOptions: opts];
        } @catch (NSException *e) {
            raised = YES;
            fprintf(stderr, "exception 7: %s: %s\n", [[e name] UTF8String], [[e reason] UTF8String]);
        }
        expect(!raised, "empty ApplicationVersion + non-empty Version does not raise");
        panel = aboutWindowShowing(@"AboutOptTest");
        expect(panel != nil && findField([panel contentView], @"Version 99") != nil, "empty ApplicationVersion falls back to 'Version 99'");
    }
    if (failures > 0)
        return 1;
    puts("PASS");
    return 0;
}
