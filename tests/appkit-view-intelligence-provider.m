// Copyright (C) 2026 Lubos Dolezel
//
// -[NSView _internalAppIntentsIntelligenceProvider] and -_setInternalAppIntentsIntelligenceProvider:, methods that are not in
// the public headers. The AppIntents glue that Apple Notes loads sends the getter to a view; without it the call is an unrecognized
// selector and Notes aborts.
//
// Observed on macOS 26.1 (black-box probe P36): NSView and every subclass tried (plain, in a window, a window's content view, a
// custom subclass, NSTextView) respond to both selectors and the getter returns nil for a view that was never given a provider;
// NSWindow, NSViewController, NSResponder and NSApplication respond to neither.
// GUESS: after the setter was given an object the getter returns that same object, the setter retains it and releases the one it
// replaces. The probe never set a provider, so those checks are not backed by an observation on macOS.
//
// Needs a display. No ARC. Prints PASS/FAIL lines.
#import <AppKit/AppKit.h>
#include <stdio.h>

@interface NSView (IntelligenceProviderTestDeclaration)
- (id) _internalAppIntentsIntelligenceProvider;
- (void) _setInternalAppIntentsIntelligenceProvider: (id) provider;
@end

@interface ProviderView : NSView
@end
@implementation ProviderView
@end

static BOOL gProviderDeallocated;
@interface TrackedProvider : NSObject
@end
@implementation TrackedProvider
- (void) dealloc { gProviderDeallocated = YES; [super dealloc]; }
@end

static unsigned failures;
static void expectResult(BOOL pass, const char *name) {
    printf("%s %s\n", pass ? "PASS" : "FAIL", name); fflush(stdout);
    if (!pass) ++failures;
}

static BOOL respondsToBoth(id object) {
    return [object respondsToSelector: @selector(_internalAppIntentsIntelligenceProvider)] &&
           [object respondsToSelector: @selector(_setInternalAppIntentsIntelligenceProvider:)];
}

static BOOL respondsToNeither(id object) {
    return ![object respondsToSelector: @selector(_internalAppIntentsIntelligenceProvider)] &&
           ![object respondsToSelector: @selector(_setInternalAppIntentsIntelligenceProvider:)];
}

static void expectView(NSView *view, const char *name) {
    char text[128];

    snprintf(text, sizeof text, "%s responds to both selectors", name);
    expectResult(respondsToBoth(view), text);
    snprintf(text, sizeof text, "%s has no provider before one is set", name);
    expectResult(respondsToBoth(view) && [view _internalAppIntentsIntelligenceProvider] == nil, text);
}

int main(void) { @autoreleasepool {
    [NSApplication sharedApplication];
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 100, 100)
        styleMask: NSWindowStyleMaskTitled backing: NSBackingStoreBuffered defer: YES];
    [window setReleasedWhenClosed: NO];
    NSView *plain = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)];
    NSView *inWindow = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)];
    [[window contentView] addSubview: inWindow];

    expectView(plain, "a plain NSView");
    expectView(inWindow, "a view in a window");
    expectView([window contentView], "the content view of a window");
    expectView([[ProviderView alloc] initWithFrame: NSZeroRect], "a custom NSView subclass");
    expectView([[NSTextView alloc] initWithFrame: NSZeroRect], "an NSTextView");

    expectResult(respondsToNeither(window), "NSWindow responds to neither selector");
    expectResult(respondsToNeither([[NSViewController alloc] init]), "NSViewController responds to neither selector");
    expectResult(respondsToNeither([[NSResponder alloc] init]), "NSResponder responds to neither selector");
    expectResult(respondsToNeither(NSApp), "NSApplication responds to neither selector");

    // GUESS (see the header): the getter returns what the setter was given, and setting nil clears it.
    id provider = [[NSObject alloc] init];
    [plain _setInternalAppIntentsIntelligenceProvider: provider];
    expectResult([plain _internalAppIntentsIntelligenceProvider] == provider, "the getter returns the object that was set");
    expectResult([inWindow _internalAppIntentsIntelligenceProvider] == nil, "another view is not affected");
    [plain _setInternalAppIntentsIntelligenceProvider: nil];
    expectResult([plain _internalAppIntentsIntelligenceProvider] == nil, "setting nil returns nil again");

    // GUESS (see the header): the view owns the provider until it is replaced, cleared or the view is deallocated.
    NSView *owner = [[NSView alloc] initWithFrame: NSZeroRect];
    TrackedProvider *tracked = [[TrackedProvider alloc] init];
    [owner _setInternalAppIntentsIntelligenceProvider: tracked];
    [tracked release];
    expectResult(!gProviderDeallocated, "the view keeps the provider alive");
    [owner release];
    expectResult(gProviderDeallocated, "the provider is released when the view is deallocated");

    // GUESS (see the header): the setter releases the provider it replaces, whether by nil or by another object.
    gProviderDeallocated = NO;
    NSView *clearing = [[NSView alloc] initWithFrame: NSZeroRect];
    tracked = [[TrackedProvider alloc] init];
    [clearing _setInternalAppIntentsIntelligenceProvider: tracked];
    [tracked release];
    expectResult(!gProviderDeallocated, "the view keeps the provider alive until it is replaced");
    [clearing _setInternalAppIntentsIntelligenceProvider: nil];
    expectResult(gProviderDeallocated, "setting nil releases the old provider");

    gProviderDeallocated = NO;
    tracked = [[TrackedProvider alloc] init];
    [clearing _setInternalAppIntentsIntelligenceProvider: tracked];
    [tracked release];
    id replacement = [[NSObject alloc] init];
    [clearing _setInternalAppIntentsIntelligenceProvider: replacement];
    expectResult(gProviderDeallocated, "setting another object releases the old provider");
    expectResult([clearing _internalAppIntentsIntelligenceProvider] == replacement, "the replacement is returned");
    [clearing release];
    [replacement release];

    printf("%s\n", failures == 0 ? "ALL PASS" : "SOME FAILED");
    return failures == 0 ? 0 : 1;
} }
