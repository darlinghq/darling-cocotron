#import <AppKit/AppKit.h>
#include <stdio.h>

// QUIRK test (inference tier): the private NSStringDrawingContext state SwiftUI sets (baseline offsets, scaled baseline
// offset and line height with their "wants" flags, layout, caching flag, active renderers, link attributes provider)
// reads back as set, 0/NO/nil until then.
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

@interface NSStringDrawingContext (Private)
@property BOOL wantsBaselineOffset;
@property CGFloat baselineOffset, firstBaselineOffset, scaledBaselineOffset, scaledLineHeight;
@property BOOL wantsScaledBaselineOffset, wantsScaledLineHeight, cachesLayout;
@property(retain) id layout, activeRenderers;
@property(copy) id linkTextAttributesProvider;
@end

int main(void) {
    int failures = 0;
    @autoreleasepool {
        NSStringDrawingContext *c = [[[NSStringDrawingContext alloc] init] autorelease];
        CHECK(!c.wantsBaselineOffset && c.baselineOffset == 0 && c.firstBaselineOffset == 0 && !c.wantsScaledBaselineOffset);
        CHECK(c.scaledBaselineOffset == 0 && !c.wantsScaledLineHeight && c.scaledLineHeight == 0 && !c.cachesLayout);
        CHECK(c.layout == nil && c.activeRenderers == nil && c.linkTextAttributesProvider == nil);
        c.wantsBaselineOffset = YES; c.baselineOffset = 3.5; c.firstBaselineOffset = 1.25;
        c.wantsScaledBaselineOffset = YES; c.scaledBaselineOffset = 2; c.wantsScaledLineHeight = YES; c.scaledLineHeight = 17;
        c.cachesLayout = YES;
        CHECK(c.wantsBaselineOffset && c.baselineOffset == 3.5 && c.firstBaselineOffset == 1.25);
        CHECK(c.wantsScaledBaselineOffset && c.scaledBaselineOffset == 2 && c.wantsScaledLineHeight && c.scaledLineHeight == 17 && c.cachesLayout);
        NSArray *renderers = @[@"a"]; NSObject *layout = [NSObject new];
        c.layout = layout; c.activeRenderers = renderers;
        id (^provider)(void) = ^{ return (id)@"x"; };
        c.linkTextAttributesProvider = provider;
        CHECK(c.layout == layout && c.activeRenderers == renderers);
        CHECK(c.linkTextAttributesProvider != nil && [((id (^)(void))c.linkTextAttributesProvider)() isEqual:@"x"]);
        c.layout = nil;
        CHECK(c.layout == nil);
        [layout release];
    }
    if (failures == 0) printf("PASS: NSStringDrawingContext private state\n");
    return failures ? 1 : 0;
}
