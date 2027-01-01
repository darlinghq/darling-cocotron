#import <AppKit/AppKit.h>
#include <dlfcn.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

@interface AXEntryPointTestView : NSView {
    NSInteger _settableCalls;
    NSInteger _attributeNamesCalls;
    NSInteger _performActionCalls;
    NSString *_lastAction;
    BOOL _filterSelectors;
    BOOL _allowSettable;
    BOOL _allowAttributeNames;
    BOOL _allowPerformAction;
}
- (void) setFilterSelectors: (BOOL) filter;
- (void) setAllowSettable: (BOOL) allow;
- (void) setAllowAttributeNames: (BOOL) allow;
- (void) setAllowPerformAction: (BOOL) allow;
- (NSInteger) settableCalls;
- (NSInteger) attributeNamesCalls;
- (NSInteger) performActionCalls;
- (NSString *) lastAction;
@end

@implementation AXEntryPointTestView

- (void) dealloc {
    [_lastAction release];
    [super dealloc];
}

- (void) setFilterSelectors: (BOOL) filter {
    _filterSelectors = filter;
}

- (void) setAllowSettable: (BOOL) allow {
    _allowSettable = allow;
}

- (void) setAllowAttributeNames: (BOOL) allow {
    _allowAttributeNames = allow;
}

- (void) setAllowPerformAction: (BOOL) allow {
    _allowPerformAction = allow;
}

- (NSInteger) settableCalls {
    return _settableCalls;
}

- (NSInteger) attributeNamesCalls {
    return _attributeNamesCalls;
}

- (NSInteger) performActionCalls {
    return _performActionCalls;
}

- (NSString *) lastAction {
    return _lastAction;
}

- (BOOL) isAccessibilitySelectorAllowed: (SEL) selector {
    if (!_filterSelectors)
        return YES;
    if (selector == @selector(accessibilityIsAttributeSettable:))
        return _allowSettable;
    if (selector == @selector(accessibilityAttributeNames))
        return _allowAttributeNames;
    if (selector == @selector(accessibilityPerformAction:))
        return _allowPerformAction;
    return YES;
}

- (NSArray *) accessibilityAttributeNames {
    _attributeNamesCalls++;
    return [NSArray arrayWithObjects: NSAccessibilityRoleAttribute, NSAccessibilityValueAttribute, nil];
}

- (BOOL) accessibilityIsAttributeSettable: (NSString *) attribute {
    _settableCalls++;
    return [attribute isEqualToString: NSAccessibilityValueAttribute];
}

- (void) accessibilityPerformAction: (NSString *) action {
    _performActionCalls++;
    NSString *copy = [action copy];
    [_lastAction release];
    _lastAction = copy;
}

@end

@interface AXEntryPointTestElement : NSAccessibilityElement {
    NSInteger _performActionCalls;
    NSString *_lastAction;
}
- (NSInteger) performActionCalls;
- (NSString *) lastAction;
@end

@implementation AXEntryPointTestElement

- (void) dealloc {
    [_lastAction release];
    [super dealloc];
}

- (NSInteger) performActionCalls {
    return _performActionCalls;
}

- (NSString *) lastAction {
    return _lastAction;
}

- (BOOL) accessibilityIsAttributeSettable: (NSString *) attribute {
    return [attribute isEqualToString: NSAccessibilityFocusedAttribute];
}

- (void) accessibilityPerformAction: (NSString *) action {
    _performActionCalls++;
    NSString *copy = [action copy];
    [_lastAction release];
    _lastAction = copy;
}

@end

@interface AXModernButtonMock : NSObject <NSAccessibilityButton> {
    NSInteger _pressCalls;
    NSInteger _incrementCalls;
    BOOL _allowPress;
}
- (void) setAllowPress: (BOOL) allow;
- (NSInteger) pressCalls;
- (NSInteger) incrementCalls;
- (BOOL) accessibilityPerformIncrement;
@end

@implementation AXModernButtonMock

- (id) init {
    self = [super init];
    if (self != nil)
        _allowPress = YES;
    return self;
}

- (void) setAllowPress: (BOOL) allow {
    _allowPress = allow;
}

- (NSInteger) pressCalls {
    return _pressCalls;
}

- (NSInteger) incrementCalls {
    return _incrementCalls;
}

- (NSRect) accessibilityFrame {
    return NSMakeRect(0, 0, 10, 10);
}

- (id) accessibilityParent {
    return nil;
}

- (NSString *) accessibilityLabel {
    return @"ModernButton";
}

- (BOOL) isAccessibilitySelectorAllowed: (SEL) selector {
    if (selector == @selector(accessibilityPerformPress))
        return _allowPress;
    return YES;
}

- (BOOL) accessibilityPerformPress {
    _pressCalls++;
    return YES;
}

- (BOOL) accessibilityPerformIncrement {
    _incrementCalls++;
    return YES;
}

@end

@interface AXModernSettableMock : NSObject {
    BOOL _focused;
    BOOL _selected;
    id _value;
    BOOL _allowFocusedSetter;
}
- (void) setAllowFocusedSetter: (BOOL) allow;
- (void) setAccessibilityFocused: (BOOL) focused;
- (void) setAccessibilityValue: (id) value;
- (void) setAccessibilitySelected: (BOOL) selected;
@end

@implementation AXModernSettableMock

- (id) init {
    self = [super init];
    if (self != nil)
        _allowFocusedSetter = YES;
    return self;
}

- (void) dealloc {
    [_value release];
    [super dealloc];
}

- (void) setAllowFocusedSetter: (BOOL) allow {
    _allowFocusedSetter = allow;
}

- (BOOL) isAccessibilitySelectorAllowed: (SEL) selector {
    if (selector == @selector(setAccessibilityFocused:))
        return _allowFocusedSetter;
    return YES;
}

- (void) setAccessibilityFocused: (BOOL) focused {
    _focused = focused;
}

- (void) setAccessibilityValue: (id) value {
    id retained = [value retain];
    [_value release];
    _value = retained;
}

- (void) setAccessibilitySelected: (BOOL) selected {
    _selected = selected;
}

@end

@interface AXNilAttributesMock : NSObject {
    NSInteger _attributeNamesCalls;
}
- (NSInteger) attributeNamesCalls;
@end

@implementation AXNilAttributesMock

- (NSInteger) attributeNamesCalls {
    return _attributeNamesCalls;
}

- (NSArray *) accessibilityAttributeNames {
    _attributeNamesCalls++;
    return nil;
}

@end

int main(void) {
    @autoreleasepool {
        CHECK(dlsym(RTLD_DEFAULT, "NSAccessibilityEntryPointIsAttributeSettable") != NULL);
        CHECK(dlsym(RTLD_DEFAULT, "NSAccessibilityEntryPointIsAttributeSupported") != NULL);
        CHECK(dlsym(RTLD_DEFAULT, "NSAccessibilityEntryPointPerformAction") != NULL);

        // Nil argument safety.
        CHECK(NSAccessibilityEntryPointIsAttributeSettable(nil, NSAccessibilityValueAttribute) == NO);
        CHECK(NSAccessibilityEntryPointIsAttributeSupported(nil, NSAccessibilityRoleAttribute) == NO);
        NSAccessibilityEntryPointPerformAction(nil, NSAccessibilityPressAction);

        // Plain NSObject without accessibility methods.
        NSObject *plain = [[[NSObject alloc] init] autorelease];
        CHECK(NSAccessibilityEntryPointIsAttributeSettable(plain, NSAccessibilityValueAttribute) == NO);
        CHECK(NSAccessibilityEntryPointIsAttributeSupported(plain, NSAccessibilityRoleAttribute) == NO);
        NSAccessibilityEntryPointPerformAction(plain, NSAccessibilityPressAction);

        // NSView subclass: settable, supported, perform action, nil attribute/action, selector filtering.
        AXEntryPointTestView *view = [[[AXEntryPointTestView alloc] initWithFrame: NSMakeRect(0, 0, 20, 20)] autorelease];

        CHECK(NSAccessibilityEntryPointIsAttributeSettable(view, nil) == NO);
        CHECK([view settableCalls] == 0);
        CHECK(NSAccessibilityEntryPointIsAttributeSettable(view, NSAccessibilityValueAttribute) == YES);
        CHECK([view settableCalls] == 1);
        CHECK(NSAccessibilityEntryPointIsAttributeSettable(view, NSAccessibilityRoleAttribute) == NO);
        CHECK([view settableCalls] == 2);

        CHECK(NSAccessibilityEntryPointIsAttributeSupported(view, nil) == NO);
        CHECK([view attributeNamesCalls] == 0);
        CHECK(NSAccessibilityEntryPointIsAttributeSupported(view, NSAccessibilityRoleAttribute) == YES);
        CHECK([view attributeNamesCalls] == 1);
        CHECK(NSAccessibilityEntryPointIsAttributeSupported(view, @"AXMissingAttribute") == NO);
        CHECK([view attributeNamesCalls] == 2);

        NSAccessibilityEntryPointPerformAction(view, nil);
        CHECK([view performActionCalls] == 0);
        NSAccessibilityEntryPointPerformAction(view, NSAccessibilityPressAction);
        CHECK([view performActionCalls] == 1);
        CHECK([[view lastAction] isEqualToString: NSAccessibilityPressAction]);

        // Selector filtering suppresses underlying invocations when returning NO.
        [view setFilterSelectors: YES];
        [view setAllowSettable: NO];
        [view setAllowAttributeNames: NO];
        [view setAllowPerformAction: NO];

        CHECK(NSAccessibilityEntryPointIsAttributeSettable(view, NSAccessibilityValueAttribute) == NO);
        CHECK([view settableCalls] == 2);
        CHECK(NSAccessibilityEntryPointIsAttributeSupported(view, NSAccessibilityRoleAttribute) == NO);
        CHECK([view attributeNamesCalls] == 2);
        NSAccessibilityEntryPointPerformAction(view, NSAccessibilityConfirmAction);
        // The new method is still allowed. The one of NSResponder calls the old one (macOS 26.7.3).
        CHECK([view performActionCalls] == 2);
        CHECK([[view lastAction] isEqualToString: NSAccessibilityConfirmAction]);

        // Re-enabling selectors via isAccessibilitySelectorAllowed: allows calls again.
        [view setAllowSettable: YES];
        [view setAllowAttributeNames: YES];
        [view setAllowPerformAction: YES];

        CHECK(NSAccessibilityEntryPointIsAttributeSettable(view, NSAccessibilityValueAttribute) == YES);
        CHECK([view settableCalls] == 3);
        CHECK(NSAccessibilityEntryPointIsAttributeSupported(view, NSAccessibilityValueAttribute) == YES);
        CHECK([view attributeNamesCalls] == 3);
        NSAccessibilityEntryPointPerformAction(view, NSAccessibilityConfirmAction);
        CHECK([view performActionCalls] == 3);
        CHECK([[view lastAction] isEqualToString: NSAccessibilityConfirmAction]);

        // Modern NSAccessibilityButton protocol mock and NSSwitch control.
        AXModernButtonMock *modernBtn = [[[AXModernButtonMock alloc] init] autorelease];
        NSAccessibilityEntryPointPerformAction(modernBtn, NSAccessibilityPressAction);
        CHECK([modernBtn pressCalls] == 1);
        NSAccessibilityEntryPointPerformAction(modernBtn, NSAccessibilityIncrementAction);
        CHECK([modernBtn incrementCalls] == 1);
        [modernBtn setAllowPress: NO];
        NSAccessibilityEntryPointPerformAction(modernBtn, NSAccessibilityPressAction);
        CHECK([modernBtn pressCalls] == 1);

        NSSwitch *switchCtrl = [[[NSSwitch alloc] initWithFrame: NSMakeRect(0, 0, 40, 24)] autorelease];
        CHECK([switchCtrl state] == NSControlStateValueOff);
        NSAccessibilityEntryPointPerformAction(switchCtrl, NSAccessibilityPressAction);
        CHECK([switchCtrl state] == NSControlStateValueOn);
        CHECK([[switchCtrl accessibilityValue] integerValue] == 1);
        NSAccessibilityEntryPointPerformAction(switchCtrl, NSAccessibilityPressAction);
        CHECK([switchCtrl state] == NSControlStateValueOff);
        CHECK([[switchCtrl accessibilityValue] integerValue] == 0);

        // Modern settable protocol properties without accessibilityIsAttributeSettable:.
        AXModernSettableMock *modernSettable = [[[AXModernSettableMock alloc] init] autorelease];
        CHECK(NSAccessibilityEntryPointIsAttributeSettable(modernSettable, NSAccessibilityFocusedAttribute) == YES);
        CHECK(NSAccessibilityEntryPointIsAttributeSettable(modernSettable, NSAccessibilityValueAttribute) == YES);
        CHECK(NSAccessibilityEntryPointIsAttributeSettable(modernSettable, NSAccessibilitySelectedAttribute) == YES);
        CHECK(NSAccessibilityEntryPointIsAttributeSettable(modernSettable, NSAccessibilityRoleAttribute) == NO);
        [modernSettable setAllowFocusedSetter: NO];
        CHECK(NSAccessibilityEntryPointIsAttributeSettable(modernSettable, NSAccessibilityFocusedAttribute) == NO);
        CHECK(NSAccessibilityEntryPointIsAttributeSettable(modernSettable, NSAccessibilityValueAttribute) == YES);

        // NSAccessibilityElement subclass and plain NSView defaults.
        AXEntryPointTestElement *axElem = [[[AXEntryPointTestElement alloc] init] autorelease];
        CHECK(NSAccessibilityEntryPointIsAttributeSupported(axElem, NSAccessibilityRoleAttribute) == YES);
        CHECK(NSAccessibilityEntryPointIsAttributeSupported(axElem, @"AXMissingAttribute") == NO);
        CHECK(NSAccessibilityEntryPointIsAttributeSettable(axElem, NSAccessibilityFocusedAttribute) == YES);
        CHECK(NSAccessibilityEntryPointIsAttributeSettable(axElem, NSAccessibilityRoleAttribute) == NO);
        NSAccessibilityEntryPointPerformAction(axElem, NSAccessibilityIncrementAction);
        CHECK([axElem performActionCalls] == 1);
        CHECK([[axElem lastAction] isEqualToString: NSAccessibilityIncrementAction]);

        NSView *defaultView = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)] autorelease];
        CHECK(NSAccessibilityEntryPointIsAttributeSupported(defaultView, NSAccessibilityRoleAttribute) == YES);
        CHECK(NSAccessibilityEntryPointIsAttributeSettable(defaultView, NSAccessibilityFocusedAttribute) == NO);
        CHECK(NSAccessibilityEntryPointIsAttributeSettable(defaultView, NSAccessibilityValueAttribute) == NO);
        CHECK(NSAccessibilityEntryPointIsAttributeSettable(defaultView, NSAccessibilityRoleAttribute) == NO);

        // Nil accessibilityAttributeNames array returns NO safely.
        AXNilAttributesMock *nilAttrs = [[[AXNilAttributesMock alloc] init] autorelease];
        CHECK(NSAccessibilityEntryPointIsAttributeSupported(nilAttrs, NSAccessibilityRoleAttribute) == NO);
        CHECK([nilAttrs attributeNamesCalls] == 1);
    }
    if (failures == 0) {
        printf("PASS: appkit-accessibility-entry-points\n");
        return 0;
    }
    return 1;
}
