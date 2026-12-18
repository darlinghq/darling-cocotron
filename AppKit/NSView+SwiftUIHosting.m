/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * Private NSView hooks that SwiftUI-hosted views are sent. The semantics are inferred from the
 * selector names; the values are stored and returned, nothing else reads them yet.
 * -_vibrantBlendingStyleForSubtree lives in NSView.m and reads the value stored here.
 */
#import <AppKit/NSView.h>
#import <objc/runtime.h>

static const char hostsAutolayoutKey;
static const char glassMaterialKey;

@interface NSView (SwiftUIHosting)
- (BOOL) _wantsConstraintBasedLayout;
- (void) _setWantsToHostAutolayoutEngine:(BOOL)flag;
- (BOOL) _wantsToHostAutolayoutEngine;
- (void) _setVibrantBlendingStyleForSubtree:(NSInteger)style;
- (void) set_glassMaterialContext:(NSInteger)context;
- (NSInteger) _glassMaterialContext;
@end

@implementation NSView (SwiftUIHosting)

// A view that never opted in answers the class-level answer, NO unless a subclass overrides it.
- (BOOL) _wantsConstraintBasedLayout {
    return [[self class] requiresConstraintBasedLayout];
}

- (void) _setWantsToHostAutolayoutEngine:(BOOL)flag {
    objc_setAssociatedObject(self, &hostsAutolayoutKey, flag ? [NSNumber numberWithBool: YES] : nil,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

- (BOOL) _wantsToHostAutolayoutEngine {
    return [objc_getAssociatedObject(self, &hostsAutolayoutKey) boolValue];
}

- (void) _setVibrantBlendingStyleForSubtree:(NSInteger)style {
    objc_setAssociatedObject(self, @selector(_setVibrantBlendingStyleForSubtree:),
                             [NSNumber numberWithInteger: style], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

- (void) set_glassMaterialContext:(NSInteger)context {
    objc_setAssociatedObject(self, &glassMaterialKey, [NSNumber numberWithInteger: context],
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

- (NSInteger) _glassMaterialContext {
    return [objc_getAssociatedObject(self, &glassMaterialKey) integerValue];
}

@end
