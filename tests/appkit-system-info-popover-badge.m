// Copyright (C) 2026 Darling Developers
//
// NSSystemInfoPanel exported ivars (QuickTime Player.app) and
// NSPopoverAnimationController / NSToolbarItemBadge stubs (Calendar.app).
// Build: clang -framework AppKit appkit-system-info-popover-badge.m

#import <AppKit/AppKit.h>
#include <dlfcn.h>
#include <objc/runtime.h>
#include <stdio.h>
#include <string.h>

@interface NSObject (DarlingStubTest)
- (id)darlingStubInstanceProbe;
@end

static int g_failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); g_failures++; } } while (0)

static void check_ivar(Class cls, const char *name, const char *expectedEncoding)
{
    Ivar ivar = class_getInstanceVariable(cls, name);
    CHECK(ivar != NULL);
    if (ivar != NULL) {
        const char *encoding = ivar_getTypeEncoding(ivar);
        CHECK(encoding != NULL && strcmp(encoding, expectedEncoding) == 0);
    }
}

int main(void)
{
    @autoreleasepool {
        Class infoPanel = NSClassFromString(@"NSSystemInfoPanel");
        CHECK(infoPanel != Nil);
        if (infoPanel != Nil) {
            check_ivar(infoPanel, "_optionsDictionary", "@\"NSMutableDictionary\"");
            check_ivar(infoPanel, "copyrightView", "@\"NSTextView\"");
        }
#if __OBJC2__
        CHECK(dlsym(RTLD_DEFAULT, "OBJC_IVAR_$_NSSystemInfoPanel._optionsDictionary") != NULL);
        CHECK(dlsym(RTLD_DEFAULT, "OBJC_IVAR_$_NSSystemInfoPanel.copyrightView") != NULL);
#endif

        Class popoverAnim = NSClassFromString(@"NSPopoverAnimationController");
        CHECK(popoverAnim != Nil);
        if (popoverAnim != Nil) {
            CHECK([popoverAnim superclass] == [NSObject class]);
            CHECK(![popoverAnim conformsToProtocol:@protocol(NSSecureCoding)]);
            CHECK(![popoverAnim conformsToProtocol:@protocol(NSCopying)]);
            id inst = [[popoverAnim alloc] init];
            CHECK(inst != nil);
            if (inst != nil) {
                CHECK(![inst respondsToSelector:@selector(darlingStubInstanceProbe)]);
                CHECK([inst performSelector:@selector(darlingStubInstanceProbe)] == nil);
#if !__has_feature(objc_arc)
                [inst release];
#endif
            }
        }

        Class toolbarBadge = NSClassFromString(@"NSToolbarItemBadge");
        CHECK(toolbarBadge != Nil);
        if (toolbarBadge != Nil) {
            CHECK([toolbarBadge superclass] == [NSItemBadge class]);
            CHECK(![toolbarBadge conformsToProtocol:@protocol(NSSecureCoding)]);
            NSItemBadge *badge = [toolbarBadge badgeWithText:@"3"];
            CHECK(badge != nil && [badge isKindOfClass:toolbarBadge]);
            if (badge != nil) {
                CHECK([badge.text isEqualToString:@"3"]);
                CHECK(![badge respondsToSelector:@selector(darlingStubInstanceProbe)]);
                CHECK([badge performSelector:@selector(darlingStubInstanceProbe)] == nil);
            }
        }

        printf("%d failure(s)\n", g_failures);
    }
    return g_failures == 0 ? 0 : 1;
}
