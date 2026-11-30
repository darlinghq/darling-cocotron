// Copyright (C) 2026 Lubos Dolezel
//
// A constraint that a nib installs on a view and that refers to a view its stack view detached when it
// was decoded. NSView -removeFromSuperview documents that it "removes any constraints that refer to the
// view you are removing, or that refer to any view in the subtree of the view you are removing", and a
// stack view's detached view "is not present in the stack view's view hierarchy"
// (developer.apple.com, NSView removeFromSuperview() and NSStackView, "View Detachment and Hiding").
// A nib decodes the stack view, and so detaches the view, before the view that owns the constraint
// installs its constraints, so the constraint is never installed. Laying out the owner must not raise
// "Layout item is outside the view tree", and the constraints between the views that remain stay.
// The archive is written with the hidden view still attached; it is decoded with the stack view's
// detaches-hidden-views setting on, as a nib of a stack view that detaches hidden views says (NSStackView does
// not write that key itself).
// The skipped constraint is logged, so a nib that loses one is noticed.
// Build: clang -framework AppKit appkit-view-decode-constraint-detached-item.m (no ARC)
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

@interface DetachingUnarchiver : NSKeyedUnarchiver
@end

@implementation DetachingUnarchiver
- (BOOL) containsValueForKey: (NSString *) key {
    return [key isEqualToString: @"NSStackViewDetachesHiddenViews"] || [super containsValueForKey: key];
}
- (BOOL) decodeBoolForKey: (NSString *) key {
    if ([key isEqualToString: @"NSStackViewDetachesHiddenViews"])
        return YES;
    return [super decodeBoolForKey: key];
}
@end

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    [NSApplication sharedApplication];

    NSView *owner = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 300, 100)] autorelease];
    NSStackView *stack = [[[NSStackView alloc] initWithFrame: NSMakeRect(0, 0, 300, 100)] autorelease];
    NSView *kept = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)] autorelease];
    NSView *hidden = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)] autorelease];
    [stack setDetachesHiddenViews: NO];
    [owner addSubview: stack];
    [stack addArrangedSubview: kept];
    [stack addArrangedSubview: hidden];
    [hidden setHidden: YES];
    for (NSView *v in [NSArray arrayWithObjects: stack, kept, hidden, nil])
        [v setTranslatesAutoresizingMaskIntoConstraints: NO];
    NSArray *constraints = [NSArray arrayWithObjects:
        [[stack widthAnchor] constraintEqualToConstant: 300],
        [[stack heightAnchor] constraintEqualToConstant: 100],
        [[stack topAnchor] constraintEqualToAnchor: [owner topAnchor]],
        [[stack leadingAnchor] constraintEqualToAnchor: [owner leadingAnchor]],
        [[kept widthAnchor] constraintEqualToConstant: 50],
        [[kept heightAnchor] constraintEqualToConstant: 20],
        // Refers to the view that is detached when the archive is decoded.
        [[hidden centerYAnchor] constraintEqualToAnchor: [owner centerYAnchor]],
        nil];
    [NSLayoutConstraint activateConstraints: constraints];
    for (NSLayoutConstraint *c in constraints)
        [c setShouldBeArchived: YES];

    NSMutableData *data = [NSMutableData data];
    NSKeyedArchiver *archiver = [[NSKeyedArchiver alloc] initForWritingWithMutableData: data];
    [archiver setRequiresSecureCoding: NO];
    [archiver encodeObject: owner forKey: @"root"];
    [archiver finishEncoding];
    [archiver release];

    // The skipped constraint is reported on stderr.
    fflush(stderr);
    int savedStderr = dup(2);
    FILE *capture = tmpfile();
    dup2(fileno(capture), 2);
    DetachingUnarchiver *unarchiver = [[DetachingUnarchiver alloc] initForReadingWithData: data];
    [unarchiver setRequiresSecureCoding: NO];
    NSView *decoded = [[unarchiver decodeObjectForKey: @"root"] retain];
    [unarchiver finishDecoding];
    [unarchiver release];
    fflush(stderr);
    dup2(savedStderr, 2);
    close(savedStderr);
    rewind(capture);
    char logged[4096] = {0};
    fread(logged, 1, sizeof(logged) - 1, capture);
    fclose(capture);
    CHECK(strstr(logged, "Decoded constraint not installed") != NULL);

    NSStackView *decodedStack = (NSStackView *) [[decoded subviews] firstObject];
    CHECK([decodedStack isKindOfClass: [NSStackView class]]);
    CHECK([[decodedStack detachedViews] count] == 1);
    NSView *detached = [[decodedStack detachedViews] firstObject];
    CHECK(detached != nil && [detached superview] == nil);
    for (NSLayoutConstraint *c in [decoded constraints]) {
        CHECK([c firstItem] != detached && [c secondItem] != detached);
        CHECK([c isActive]);
    }
    CHECK([[decoded constraints] count] == 2); // the stack view's top and leading

    @try {
        [decoded layoutSubtreeIfNeeded];
        NSView *decodedKept = [[decodedStack arrangedSubviews] firstObject];
        CHECK([decodedKept frame].size.width == 50 && [decodedKept frame].size.height == 20);
    } @catch (NSException *e) {
        fprintf(stderr, "FAIL exception %s: %s\n", [[e name] UTF8String], [[e reason] UTF8String]);
        failures++;
    }
    [decoded release];
    if (failures == 0)
        printf("PASS appkit-view-decode-constraint-detached-item\n");
    [pool release];
    return failures != 0;
}
