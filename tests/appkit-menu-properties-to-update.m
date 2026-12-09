// -[NSMenu propertiesToUpdate] during -[NSMenu update], -_updateWithoutSubmenus,
// and -[NSMenu performKeyEquivalent:], plus -copyWithZone: reset,
// NSUserInterfaceValidations targets, nested same-menu updates, and
// exception unwinding. Needs no window server. Build without ARC.
#import <AppKit/AppKit.h>
#include <stdio.h>

@interface NSMenu (PrivateForTest)
- (void) _updateWithoutSubmenus;
- (NSMenuProperties) propertiesToUpdate;
@end

static int failures;
static void expect(BOOL condition, const char *what) {
    printf("%s %s\n", condition ? "PASS" : "FAIL", what);
    if (!condition)
        failures++;
}

static const NSMenuProperties kAllProps =
        NSMenuPropertyItemTitle | NSMenuPropertyItemAttributedTitle |
        NSMenuPropertyItemKeyEquivalent | NSMenuPropertyItemImage |
        NSMenuPropertyItemEnabled | NSMenuPropertyItemAccessibilityDescription;
static const NSMenuProperties kKeyProps =
        NSMenuPropertyItemKeyEquivalent | NSMenuPropertyItemEnabled;

@interface PropsObserver : NSObject <NSMenuDelegate, NSMenuItemValidation> {
@public
    NSMenuProperties seenInMenuNeedsUpdate, seenInHasKeyEquiv, seenInValidate;
    NSMenuProperties seenInNestedUpdate, seenAfterNestedUpdate, seenInCopyDuringUpdate;
    BOOL callNestedSelfUpdateOnce, inNestedSelfUpdate, hasKeyEquivResult;
    BOOL throwInNeedsUpdate, throwInValidate;
    int actionCount;
}
@end

@implementation PropsObserver
- (void) menuNeedsUpdate: (NSMenu *) menu {
    seenInMenuNeedsUpdate = [menu propertiesToUpdate];
    if (throwInNeedsUpdate) {
        throwInNeedsUpdate = NO;
        [NSException raise: @"TestMenuException" format: @"menuNeedsUpdate"];
    }
}
- (BOOL) menuHasKeyEquivalent: (NSMenu *) menu forEvent: (NSEvent *) event
                       target: (id *) target action: (SEL *) action {
    seenInHasKeyEquiv = [menu propertiesToUpdate];
    if (hasKeyEquivResult) {
        *target = self;
        *action = @selector(act:);
    }
    return hasKeyEquivResult;
}
- (BOOL) validateMenuItem: (NSMenuItem *) item {
    NSMenu *menu = [item menu];
    NSMenuProperties current = [menu propertiesToUpdate];
    if (throwInValidate) {
        throwInValidate = NO;
        [NSException raise: @"TestMenuException" format: @"validateMenuItem"];
    }
    if (callNestedSelfUpdateOnce) {
        callNestedSelfUpdateOnce = NO;
        seenInValidate = current;
        NSMenu *copied = [[menu copy] autorelease];
        seenInCopyDuringUpdate = [copied propertiesToUpdate];
        inNestedSelfUpdate = YES;
        [menu update];
        inNestedSelfUpdate = NO;
        seenAfterNestedUpdate = [menu propertiesToUpdate];
    } else if (inNestedSelfUpdate) {
        seenInNestedUpdate = current;
    } else {
        seenInValidate = current;
    }
    return YES;
}
- (void) act: (id) sender { actionCount++; }
@end

@interface UIValidator : NSObject <NSUserInterfaceValidations> {
@public
    NSMenu *menu;
    NSMenuProperties seenInValidateUI;
}
@end

@implementation UIValidator
- (BOOL) validateUserInterfaceItem: (id<NSValidatedUserInterfaceItem>) item {
    seenInValidateUI = [menu propertiesToUpdate];
    return YES;
}
- (void) uiAct: (id) sender {}
@end

static NSEvent *keyEvent(NSString *ch, unsigned short code) {
    return [NSEvent keyEventWithType: NSEventTypeKeyDown location: NSZeroPoint
                       modifierFlags: NSEventModifierFlagCommand timestamp: 0
                        windowNumber: 0 context: nil characters: ch
         charactersIgnoringModifiers: ch isARepeat: NO keyCode: code];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];

        PropsObserver *mainObs = [[[PropsObserver alloc] init] autorelease];
        PropsObserver *subObs = [[[PropsObserver alloc] init] autorelease];
        UIValidator *uiVal = [[[UIValidator alloc] init] autorelease];

        NSMenu *menu = [[[NSMenu alloc] initWithTitle: @"Main"] autorelease];
        NSMenu *submenu = [[[NSMenu alloc] initWithTitle: @"Sub"] autorelease];
        [menu setDelegate: mainObs];
        [submenu setDelegate: subObs];
        uiVal->menu = menu;

        NSMenuItem *item = [menu addItemWithTitle: @"First" action: @selector(act:) keyEquivalent: @"a"];
        [item setTarget: mainObs];
        NSMenuItem *uiItem = [menu addItemWithTitle: @"UIItem" action: @selector(uiAct:) keyEquivalent: @""];
        [uiItem setTarget: uiVal];
        NSMenuItem *subItem = [submenu addItemWithTitle: @"Inner" action: @selector(act:) keyEquivalent: @"b"];
        [subItem setTarget: subObs];
        NSMenuItem *host = [menu addItemWithTitle: @"Sub" action: NULL keyEquivalent: @""];
        [menu setSubmenu: submenu forItem: host];

        expect([menu propertiesToUpdate] == 0, "initial propertiesToUpdate is 0");
        expect([submenu propertiesToUpdate] == 0, "initial submenu propertiesToUpdate is 0");

        [menu update];
        expect(mainObs->seenInValidate == kAllProps, "update sets all properties on menu");
        expect(uiVal->seenInValidateUI == kAllProps, "update sets all properties for validateUserInterfaceItem:");
        expect(subObs->seenInValidate == kAllProps, "update sets all properties on submenu");
        expect([menu propertiesToUpdate] == 0, "update restores propertiesToUpdate to 0 on menu");
        expect([submenu propertiesToUpdate] == 0, "update restores propertiesToUpdate to 0 on submenu");

        mainObs->seenInMenuNeedsUpdate = mainObs->seenInValidate = subObs->seenInMenuNeedsUpdate = uiVal->seenInValidateUI = 0;
        [menu _updateWithoutSubmenus];
        expect(mainObs->seenInMenuNeedsUpdate == kAllProps, "_updateWithoutSubmenus sets all properties for menuNeedsUpdate:");
        expect(mainObs->seenInValidate == kAllProps, "_updateWithoutSubmenus sets all properties for validateMenuItem:");
        expect(uiVal->seenInValidateUI == kAllProps, "_updateWithoutSubmenus sets all properties for validateUserInterfaceItem:");
        expect(subObs->seenInMenuNeedsUpdate == 0, "_updateWithoutSubmenus does not touch submenu");
        expect([menu propertiesToUpdate] == 0, "_updateWithoutSubmenus restores propertiesToUpdate to 0");

        NSEvent *miss = keyEvent(@"z", 6);
        mainObs->seenInHasKeyEquiv = subObs->seenInHasKeyEquiv = 0;
        mainObs->seenInValidate = subObs->seenInValidate = uiVal->seenInValidateUI = 0;
        BOOL handled = [menu performKeyEquivalent: miss];
        expect(!handled, "unmatched key equivalent returns NO");
        expect(mainObs->seenInHasKeyEquiv == kKeyProps, "menuHasKeyEquivalent sees key+enabled on menu");
        expect(subObs->seenInHasKeyEquiv == kKeyProps, "menuHasKeyEquivalent sees key+enabled on submenu");
        expect(mainObs->seenInValidate == kKeyProps, "performKeyEquivalent validation sees key+enabled on menu");
        expect(uiVal->seenInValidateUI == kKeyProps, "performKeyEquivalent validateUserInterfaceItem: sees key+enabled");
        expect(subObs->seenInValidate == kKeyProps, "performKeyEquivalent validation sees key+enabled on submenu");
        expect([menu propertiesToUpdate] == 0, "performKeyEquivalent miss restores propertiesToUpdate to 0");
        expect([submenu propertiesToUpdate] == 0, "performKeyEquivalent miss restores submenu propertiesToUpdate to 0");

        NSEvent *hitSub = keyEvent(@"b", 11);
        mainObs->callNestedSelfUpdateOnce = YES;
        mainObs->seenInNestedUpdate = mainObs->seenAfterNestedUpdate = 0;
        mainObs->seenInCopyDuringUpdate = kAllProps;
        handled = [menu performKeyEquivalent: hitSub];
        expect(handled, "matched submenu key equivalent returns YES");
        expect(subObs->actionCount == 1, "submenu item action fires");
        expect(mainObs->seenInCopyDuringUpdate == 0, "copy during active update has propertiesToUpdate == 0");
        expect(mainObs->seenInNestedUpdate == kAllProps, "nested same-menu update inside performKeyEquivalent sees all properties");
        expect(mainObs->seenAfterNestedUpdate == kKeyProps, "nested same-menu update restores outer key+enabled properties");
        expect([menu propertiesToUpdate] == 0, "performKeyEquivalent hit restores propertiesToUpdate to 0");
        expect([submenu propertiesToUpdate] == 0, "performKeyEquivalent hit restores submenu propertiesToUpdate to 0");

        mainObs->hasKeyEquivResult = YES;
        expect([menu performKeyEquivalent: miss], "delegate menuHasKeyEquivalent YES returns YES");
        expect([menu propertiesToUpdate] == 0, "delegate early return restores propertiesToUpdate to 0");
        mainObs->hasKeyEquivResult = NO;

        mainObs->throwInNeedsUpdate = YES;
        @try { [menu _updateWithoutSubmenus]; } @catch (NSException *e) { (void)e; }
        expect([menu propertiesToUpdate] == 0, "exception in menuNeedsUpdate: restores propertiesToUpdate to 0");

        mainObs->throwInValidate = YES;
        @try { [menu performKeyEquivalent: miss]; } @catch (NSException *e) { (void)e; }
        expect([menu propertiesToUpdate] == 0, "exception in performKeyEquivalent: restores propertiesToUpdate to 0");
    }

    printf("%s\n", failures == 0 ? "ALL PASSED" : "FAILED");
    return failures == 0 ? 0 : 1;
}
