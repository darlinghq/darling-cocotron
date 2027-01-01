/*
 This file is part of Darling.

 Copyright (C) 2026 Lubos Dolezel

 Darling is free software: you can redistribute it and/or modify
 it under the terms of the GNU General Public License as published by
 the Free Software Foundation, either version 3 of the License, or
 (at your option) any later version.

 Darling is distributed in the hope that it will be useful,
 but WITHOUT ANY WARRANTY; without even the implied warranty of
 MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 GNU General Public License for more details.

 You should have received a copy of the GNU General Public License
 along with Darling.  If not, see <http://www.gnu.org/licenses/>.
*/

// The NSAccessibility protocol (macOS 10.10) for NSView, NSControl, NSCell and its
// control cells, NSMenuItem, NSWindow and NSApplication, and the legacy attribute methods
// (accessibilityAttributeValue: and friends) on top of it. NSAccessibilityElement.m
// uses the same storage and methods.
//
// Every property can be set; a set value replaces the computed default and is kept
// per object. The defaults are those of macOS 10.14 and 26: views are not elements
// and stand for their unignored descendants, controls stand for their cells, cells,
// text views and windows are elements, and parents are the nearest unignored ancestor. The
// NSMenuItem defaults are observations, see the QUIRK comment there.
//
// Nothing here talks to an assistive-technology service: there is no such backend.

#import <AppKit/NSAccessibility.h>
#import <AppKit/NSAccessibilityConstants.h>
#import <AppKit/NSAccessibilityElement.h>
#import <AppKit/NSApplication.h>
#import <AppKit/NSButton.h>
#import <AppKit/NSButtonCell.h>
#import <AppKit/NSCell.h>
#import <AppKit/NSComboBoxCell.h>
#import <AppKit/NSControl.h>
#import <AppKit/NSImage.h>
#import <AppKit/NSImageCell.h>
#import <AppKit/NSMenu.h>
#import <AppKit/NSMenuItem.h>
#import <AppKit/NSPopUpButton.h>
#import <AppKit/NSPopUpButtonCell.h>
#import <AppKit/NSSearchFieldCell.h>
#import <AppKit/NSSecureTextField.h>
#import <AppKit/NSSecureTextFieldCell.h>
#import <AppKit/NSSecureTextView.h>
#import <AppKit/NSSlider.h>
#import <AppKit/NSSliderCell.h>
#import <AppKit/NSStepper.h>
#import <AppKit/NSStepperCell.h>
#import <AppKit/NSText.h>
#import <AppKit/NSTextFieldCell.h>
#import <AppKit/NSTextView.h>
#import <AppKit/NSView.h>
#import <AppKit/NSWindow.h>
#import <objc/runtime.h>
#import "NSAccessibilityServer.h"
#import "NSAccessibilityStorage.h"

static char storedValuesKey;

// Holds a value that the element does not own.
@interface _NSAccessibilityWeakValue : NSObject {
  @public
    id _value;
}
@end

@implementation _NSAccessibilityWeakValue
- (void) dealloc {
    objc_storeWeak(&_value, nil);
    [super dealloc];
}
@end

BOOL _NSAccessibilityStoredValue(id element, NSString *key, id *value) {
    NSDictionary *values = objc_getAssociatedObject(element, &storedValuesKey);
    id stored = [values objectForKey: key];

    if (stored == nil)
        return NO;
    if ([stored isKindOfClass: [_NSAccessibilityWeakValue class]])
        stored = objc_loadWeak(&((_NSAccessibilityWeakValue *) stored)->_value);
    *value = (stored == [NSNull null]) ? nil : stored;
    return YES;
}

void _NSAccessibilitySetStoredValue(id element, NSString *key, id value) {
    NSMutableDictionary *values = objc_getAssociatedObject(element, &storedValuesKey);

    if (values == nil) {
        values = [NSMutableDictionary dictionary];
        objc_setAssociatedObject(element, &storedValuesKey, values,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    // The parent of an NSAccessibilityElement is a weak property (NSAccessibilityElement.h): the parent commonly owns the
    // element. Test: tests/appkit-segmented-cell-accessibility-children.m
    if (value != nil && [element isKindOfClass: [NSAccessibilityElement class]] &&
        [key isEqualToString: NSAccessibilityParentAttribute]) {
        _NSAccessibilityWeakValue *weak = [[[_NSAccessibilityWeakValue alloc] init] autorelease];
        objc_storeWeak(&weak->_value, value);
        value = weak;
    }
    [values setObject: value ? value : [NSNull null] forKey: key];
}

void _NSAccessibilityRemoveStoredValue(id element, NSString *key) {
    [objc_getAssociatedObject(element, &storedValuesKey) removeObjectForKey: key];
}

// QUIRK: a window that has not been given a document answers the URL string of its represented URL (nil when it has
// none); a value set explicitly, nil and the empty string included, replaces it, and clearing the represented URL
// afterwards does not restore it. Not documented (the documentation gives no default). Evidence: black-box
// observation on macOS 26.7.3 and 10.14.4 (x86_64 and i386) (tier 2), probe p764.m of batch 12a in
// mac-probes/cristim. Every other class answers nil.
// Test: appkit-window-accessibility-document (test_quirk_window_document_defaults_to_represented_url)
NSString *_NSAccessibilityDefaultDocument(id element) {
    if (![element isKindOfClass: [NSWindow class]])
        return nil;
    return [[(NSWindow *) element representedURL] absoluteString];
}

id _NSAccessibilityStoredObject(id element, NSString *key, id fallback) {
    id value;
    return _NSAccessibilityStoredValue(element, key, &value) ? value : fallback;
}

BOOL _NSAccessibilityStoredBool(id element, NSString *key, BOOL fallback) {
    id value;
    return _NSAccessibilityStoredValue(element, key, &value) ? [value boolValue] : fallback;
}

NSRect _NSAccessibilityStoredRect(id element, NSString *key, NSRect fallback) {
    id value;
    return _NSAccessibilityStoredValue(element, key, &value) ? [value rectValue] : fallback;
}

NSString *_NSAccessibilityDefaultSubrole(id element) {
    return [element respondsToSelector: @selector(_accessibilityDefaultSubrole)] ? [element _accessibilityDefaultSubrole] : nil;
}

// The view that an element shows itself in: its own, or the control whose cell it is
static NSView *viewOfElement(id element) {
    if ([element isKindOfClass: [NSView class]])
        return element;
    if (![element isKindOfClass: [NSCell class]])
        return nil;

    NSView *view = [element controlView];
    return [view isKindOfClass: [NSControl class]] && [(NSControl *) view cell] == element ? view : nil;
}

// The key window has the focus, and in it the first responder, or the text field that is being edited.
BOOL _NSAccessibilityDefaultFocused(id element) {
    if ([element isKindOfClass: [NSWindow class]])
        return [element isKeyWindow];

    NSView *view = viewOfElement(element);
    NSWindow *window = [view window];
    if (![window isKeyWindow])
        return NO;
    return [window firstResponder] == view || ([view isKindOfClass: [NSControl class]] && [(NSControl *) view currentEditor] != nil);
}

void _NSAccessibilitySetFocused(id element, BOOL value) {
    if (!_NSAccessibilityLegacyIsAttributeSettable(element, NSAccessibilityFocusedAttribute))
        _NSAccessibilitySetStoredValue(element, NSAccessibilityFocusedAttribute, [NSNumber numberWithBool: value]);
    else if (value)
        [[viewOfElement(element) window] makeFirstResponder: viewOfElement(element)];
}

void _NSAccessibilitySetHidden(id element, BOOL value) {
    if (element != NSApp)
        _NSAccessibilitySetStoredValue(element, NSAccessibilityHiddenAttribute, [NSNumber numberWithBool: value]);
    else if (value)
        [NSApp hide: nil];
    else
        [NSApp unhide: nil];
}

// The attributes that only some classes have, with the methods that answer them
static const struct {
    NSString *const *name;
    const char *getter;
    BOOL isBool;
} ownAttributes[] = {
    {&NSAccessibilityValueDescriptionAttribute, "accessibilityValueDescription"},
    {&NSAccessibilityPlaceholderValueAttribute, "accessibilityPlaceholderValue"},
    {&NSAccessibilityMinValueAttribute, "accessibilityMinValue"},
    {&NSAccessibilityMaxValueAttribute, "accessibilityMaxValue"},
    {&NSAccessibilityDocumentAttribute, "accessibilityDocument"},
    {&NSAccessibilityMainAttribute, "isAccessibilityMain", YES},
    {&NSAccessibilityMinimizedAttribute, "isAccessibilityMinimized", YES},
    {&NSAccessibilityModalAttribute, "isAccessibilityModal", YES},
    {&NSAccessibilityCloseButtonAttribute, "accessibilityCloseButton"},
    {&NSAccessibilityMinimizeButtonAttribute, "accessibilityMinimizeButton"},
    {&NSAccessibilityZoomButtonAttribute, "accessibilityZoomButton"},
    {&NSAccessibilityDefaultButtonAttribute, "accessibilityDefaultButton"},
    {&NSAccessibilityCancelButtonAttribute, "accessibilityCancelButton"},
    {&NSAccessibilityFrontmostAttribute, "isAccessibilityFrontmost", YES},
    {&NSAccessibilityHiddenAttribute, "isAccessibilityHidden", YES},
    {&NSAccessibilityWindowsAttribute, "accessibilityWindows"},
    {&NSAccessibilityMainWindowAttribute, "accessibilityMainWindow"},
    {&NSAccessibilityFocusedWindowAttribute, "accessibilityFocusedWindow"},
    {&NSAccessibilityFocusedUIElementAttribute, "accessibilityApplicationFocusedUIElement"},
    {&NSAccessibilityMenuBarAttribute, "accessibilityMenuBar"},
    {&NSAccessibilityExtrasMenuBarAttribute, "accessibilityExtrasMenuBar"},
};

NSArray *_NSAccessibilityLegacyAttributeNames(id element) {
    NSArray *names = [NSArray arrayWithObjects:
        NSAccessibilityRoleAttribute, NSAccessibilityRoleDescriptionAttribute,
        NSAccessibilitySubroleAttribute, NSAccessibilityParentAttribute,
        NSAccessibilityChildrenAttribute, NSAccessibilityWindowAttribute,
        NSAccessibilityTopLevelUIElementAttribute, NSAccessibilityEnabledAttribute,
        NSAccessibilityFocusedAttribute, NSAccessibilityDescriptionAttribute,
        NSAccessibilityTitleAttribute, NSAccessibilityValueAttribute,
        NSAccessibilityHelpAttribute, NSAccessibilityIdentifierAttribute, nil];

    if (element != NSApp)
        names = [names arrayByAddingObjectsFromArray: [NSArray arrayWithObjects: NSAccessibilityPositionAttribute,
                                                                                 NSAccessibilitySizeAttribute, nil]];
    if ([element respondsToSelector: @selector(_accessibilityOwnAttributeNames)])
        names = [names arrayByAddingObjectsFromArray: [element _accessibilityOwnAttributeNames]];
    return names;
}

id _NSAccessibilityLegacyAttributeValue(id element, NSString *attribute) {
    if ([attribute isEqualToString: NSAccessibilityRoleAttribute])
        return [element accessibilityRole];
    if ([attribute isEqualToString: NSAccessibilityRoleDescriptionAttribute])
        return [element accessibilityRoleDescription];
    if ([attribute isEqualToString: NSAccessibilitySubroleAttribute])
        return [element accessibilitySubrole];
    if ([attribute isEqualToString: NSAccessibilityParentAttribute])
        return [element accessibilityParent];
    if ([attribute isEqualToString: NSAccessibilityChildrenAttribute])
        return [element accessibilityChildren];
    if ([attribute isEqualToString: NSAccessibilityWindowAttribute])
        return [element accessibilityWindow];
    if ([attribute isEqualToString: NSAccessibilityTopLevelUIElementAttribute])
        return [element accessibilityTopLevelUIElement];
    if ([attribute isEqualToString: NSAccessibilityEnabledAttribute])
        return [NSNumber numberWithBool: [element isAccessibilityEnabled]];
    if ([attribute isEqualToString: NSAccessibilityFocusedAttribute])
        return [NSNumber numberWithBool: [element isAccessibilityFocused]];
    if ([attribute isEqualToString: NSAccessibilityDescriptionAttribute])
        return [element accessibilityLabel];
    if ([attribute isEqualToString: NSAccessibilityTitleAttribute])
        return [element accessibilityTitle];
    if ([attribute isEqualToString: NSAccessibilityValueAttribute])
        return [element accessibilityValue];
    if ([attribute isEqualToString: NSAccessibilityHelpAttribute])
        return [element accessibilityHelp];
    if ([attribute isEqualToString: NSAccessibilityIdentifierAttribute])
        return [element accessibilityIdentifier];
    // In the coordinates of -accessibilityFrame, with the origin at the bottom left, as on macOS inside the process
    if ([attribute isEqualToString: NSAccessibilityPositionAttribute])
        return [NSValue valueWithPoint: [element accessibilityFrame].origin];
    if ([attribute isEqualToString: NSAccessibilitySizeAttribute])
        return [NSValue valueWithSize: [element accessibilityFrame].size];
    if ([attribute isEqualToString: NSAccessibilityOrientationAttribute]) {
        NSInteger orientation = [element accessibilityOrientation];
        return orientation == NSAccessibilityOrientationVertical     ? NSAccessibilityVerticalOrientationValue
               : orientation == NSAccessibilityOrientationHorizontal ? NSAccessibilityHorizontalOrientationValue
                                                                     : NSAccessibilityUnknownOrientationValue;
    }
    for (size_t i = 0; i < sizeof(ownAttributes) / sizeof(ownAttributes[0]); i++) {
        if (![attribute isEqualToString: *ownAttributes[i].name])
            continue;
        SEL getter = sel_registerName(ownAttributes[i].getter);
        if (![element respondsToSelector: getter])
            return nil;
        IMP method = [element methodForSelector: getter];
        return ownAttributes[i].isBool ? [NSNumber numberWithBool: ((BOOL (*)(id, SEL)) method)(element, getter)]
                                       : ((id (*)(id, SEL)) method)(element, getter);
    }
    return nil;
}

BOOL _NSAccessibilityLegacyIsAttributeSettable(id element, NSString *attribute) {
    return [element respondsToSelector: @selector(_accessibilityCanSetAttribute:)] &&
           [element _accessibilityCanSetAttribute: attribute];
}

SEL _NSAccessibilityModernSetterForAttribute(NSString *attribute) {
    if ([attribute isEqualToString: NSAccessibilityFocusedAttribute])
        return @selector(setAccessibilityFocused:);
    if ([attribute isEqualToString: NSAccessibilityValueAttribute])
        return @selector(setAccessibilityValue:);
    if ([attribute isEqualToString: NSAccessibilitySelectedAttribute])
        return @selector(setAccessibilitySelected:);
    if ([attribute isEqualToString: NSAccessibilitySelectedChildrenAttribute])
        return @selector(setAccessibilitySelectedChildren:);
    if ([attribute isEqualToString: NSAccessibilityExpandedAttribute])
        return @selector(setAccessibilityExpanded:);
    return NULL;
}

// Moves or sizes a window. The top left corner stays where it is when the size changes.
static void setWindowGeometry(NSWindow *window, NSString *attribute, id value) {
    BOOL isSize = [attribute isEqualToString: NSAccessibilitySizeAttribute];
    NSRect frame = [window frame];

    if (![value isKindOfClass: [NSValue class]] || strcmp([value objCType], isSize ? @encode(NSSize) : @encode(NSPoint)) != 0) {
        NSAccessibilityRaiseBadArgumentException(window, attribute, value);
        return;
    }
    if (isSize) {
        NSSize size = [value sizeValue];
        frame.origin.y += frame.size.height - size.height;
        frame.size = size;
    } else
        frame.origin = [value pointValue];
    [window setFrame: frame display: YES];
}

// The attributes that only a window or the application has.
BOOL _NSAccessibilitySetOwnAttributeValue(id element, NSString *attribute, id value) {
    BOOL isWindow = [element isKindOfClass: [NSWindow class]];

    if ((!isWindow && element != NSApp) || ![element accessibilityIsAttributeSettable: attribute])
        return NO;
    if (isWindow && ([attribute isEqualToString: NSAccessibilityPositionAttribute] ||
                     [attribute isEqualToString: NSAccessibilitySizeAttribute]))
        setWindowGeometry(element, attribute, value);
    else if (isWindow && [attribute isEqualToString: NSAccessibilityMainAttribute])
        [element setAccessibilityMain: [value boolValue]];
    else if (isWindow && [attribute isEqualToString: NSAccessibilityMinimizedAttribute])
        [element setAccessibilityMinimized: [value boolValue]];
    else if (!isWindow && [attribute isEqualToString: NSAccessibilityFrontmostAttribute])
        [element setAccessibilityFrontmost: [value boolValue]];
    else if (!isWindow && [attribute isEqualToString: NSAccessibilityHiddenAttribute])
        [element setAccessibilityHidden: [value boolValue]];
    else
        return NO;
    return YES;
}

void _NSAccessibilityLegacySetAttributeValue(id element, NSString *attribute, id value) {
    SEL setter = _NSAccessibilityModernSetterForAttribute(attribute);
    if (setter == @selector(setAccessibilityFocused:))
        [element setAccessibilityFocused: [value boolValue]];
    else if (setter == @selector(setAccessibilityValue:))
        [element setAccessibilityValue: value];
    else if (setter == @selector(setAccessibilitySelected:))
        [element setAccessibilitySelected: [value boolValue]];
    else if (setter == @selector(setAccessibilitySelectedChildren:))
        [element setAccessibilitySelectedChildren: value];
    else if (setter == @selector(setAccessibilityExpanded:))
        [element setAccessibilityExpanded: [value boolValue]];
    else
        _NSAccessibilitySetIgnored = YES;
}

// QUIRK: setting a value of another class than the element takes does nothing and raises nothing. A text does not take an
// attributed string, nor a slider a string. Only a client in another process is told (kAXErrorIllegalArgument). Not
// documented. Evidence: black-box observation on macOS 26.7.3 (tier 2). Tests: tests/appkit-accessibility-value-types.m,
// tests/appkit-accessibility-server.m
static BOOL hasClass(id value, Class class) {
    if ([value isKindOfClass: class])
        return YES;
    _NSAccessibilitySetIgnored = YES;
    return NO;
}

// The children of a view: its shown subviews, each ignored one replaced by its own
// unignored children.
static NSArray *viewChildren(NSView *view) {
    NSMutableArray *shown = [NSMutableArray array];

    for (NSView *subview in [view subviews]) {
        if (![subview isHidden])
            [shown addObject: subview];
    }
    return NSAccessibilityUnignoredChildren(shown);
}

// QUIRK: the methods an NSResponder has for the actions send the old -accessibilityPerformAction: and answer NO also when
// that did something. A responder without the old method raises for it. Not documented. Evidence: black-box observation on
// macOS 26.7.3 (tier 2). Test: tests/appkit-responder-accessibility-actions.m
// The old methods of AppKit's own classes are for the actions those classes have themselves.
static BOOL performOldAction(NSResponder *responder, NSString *action) {
    SEL old = @selector(accessibilityPerformAction:);

    if (![responder respondsToSelector: old] || !_NSAccessibilityIsOwnMethod(responder, old))
        [responder accessibilityPerformAction: action];
    return NO;
}

@implementation NSResponder (NSAccessibility)

// QUIRK: accessibility clients may use everything but the setters that the class has from AppKit. Of those,
// -setAccessibilityElement: is allowed, and the ones for the focus and the value where they change the view. Not
// documented. Evidence: black-box observation on macOS 26.7.3 (tier 2).
// Test: tests/appkit-responder-accessibility-actions.m
- (BOOL) isAccessibilitySelectorAllowed: (SEL) selector {
    if (selector == NULL)
        return NO;
    if (strncmp(sel_getName(selector), "setAccessibility", 16) != 0 || selector == @selector(setAccessibilityElement:))
        return YES;
    if ([self respondsToSelector: selector] && !_NSAccessibilityIsOwnMethod(self, selector))
        return YES;
    return (selector == @selector(setAccessibilityFocused:) &&
            _NSAccessibilityLegacyIsAttributeSettable(self, NSAccessibilityFocusedAttribute)) ||
           (selector == @selector(setAccessibilityValue:) &&
            _NSAccessibilityLegacyIsAttributeSettable(self, NSAccessibilityValueAttribute));
}

- (BOOL) accessibilityPerformCancel {
    return performOldAction(self, NSAccessibilityCancelAction);
}

- (BOOL) accessibilityPerformConfirm {
    return performOldAction(self, NSAccessibilityConfirmAction);
}

- (BOOL) accessibilityPerformDecrement {
    return performOldAction(self, NSAccessibilityDecrementAction);
}

- (BOOL) accessibilityPerformDelete {
    return performOldAction(self, NSAccessibilityDeleteAction);
}

- (BOOL) accessibilityPerformIncrement {
    return performOldAction(self, NSAccessibilityIncrementAction);
}

- (BOOL) accessibilityPerformPick {
    return performOldAction(self, NSAccessibilityPickAction);
}

- (BOOL) accessibilityPerformPress {
    return performOldAction(self, NSAccessibilityPressAction);
}

- (BOOL) accessibilityPerformRaise {
    return performOldAction(self, NSAccessibilityRaiseAction);
}

- (BOOL) accessibilityPerformShowAlternateUI {
    return performOldAction(self, NSAccessibilityShowAlternateUIAction);
}

- (BOOL) accessibilityPerformShowDefaultUI {
    return performOldAction(self, NSAccessibilityShowDefaultUIAction);
}

- (BOOL) accessibilityPerformShowMenu {
    return performOldAction(self, NSAccessibilityShowMenuAction);
}

@end

@implementation NSView (NSAccessibility)

ACCESSIBILITY_COMMON_METHODS

- (BOOL) isAccessibilityElement {
    return _NSAccessibilityStoredBool(self, _NSAccessibilityElementKey, NO);
}

- (void) setAccessibilityElement: (BOOL) value {
    _NSAccessibilitySetStoredValue(self, _NSAccessibilityElementKey, [NSNumber numberWithBool: value]);
}

- (void) setAccessibilityFrame: (NSRect) value {
    _NSAccessibilitySetStoredValue(self, _NSAccessibilityFrameKey, [NSValue valueWithRect: value]);
}

- (NSAccessibilityRole) accessibilityRole {
    return _NSAccessibilityStoredObject(self, NSAccessibilityRoleAttribute, NSAccessibilityUnknownRole);
}

- (NSArray *) accessibilityChildren {
    id value;
    if (_NSAccessibilityStoredValue(self, NSAccessibilityChildrenAttribute, &value))
        return value;
    return viewChildren(self);
}

- (id) accessibilityParent {
    id value;
    if (_NSAccessibilityStoredValue(self, NSAccessibilityParentAttribute, &value))
        return value;

    NSWindow *window = [self window];
    NSView *superview = [self superview];

    // The content view, and the views of the window frame around it, belong to the window.
    if (superview == nil || superview == [[window contentView] superview])
        return window;
    return NSAccessibilityUnignoredAncestor(superview);
}

- (id) accessibilityWindow {
    return _NSAccessibilityStoredObject(self, NSAccessibilityWindowAttribute, [self window]);
}

- (id) accessibilityTopLevelUIElement {
    return _NSAccessibilityStoredObject(self, NSAccessibilityTopLevelUIElementAttribute, [self window]);
}

- (NSRect) accessibilityFrame {
    return _NSAccessibilityStoredRect(self, _NSAccessibilityFrameKey, NSAccessibilityFrameInView(self, [self bounds]));
}

- (NSString *) accessibilityLabel {
    return _NSAccessibilityStoredObject(self, NSAccessibilityDescriptionAttribute, nil);
}

- (NSString *) accessibilityTitle {
    return _NSAccessibilityStoredObject(self, NSAccessibilityTitleAttribute, nil);
}

- (id) accessibilityValue {
    return _NSAccessibilityStoredObject(self, NSAccessibilityValueAttribute, nil);
}

- (BOOL) isAccessibilityEnabled {
    return _NSAccessibilityStoredBool(self, NSAccessibilityEnabledAttribute, NO);
}

@end

@implementation NSControl (NSAccessibility)

// A control stands for its cell, which is the element.
- (NSArray *) accessibilityChildren {
    id value;
    if (_NSAccessibilityStoredValue(self, NSAccessibilityChildrenAttribute, &value))
        return value;

    // The view in which the text of a cell is edited is not told of besides the cell.
    NSCell *cell = [self cell];
    NSMutableArray *children = [NSMutableArray arrayWithArray: viewChildren(self)];
    if ([self currentEditor] != nil)
        [children removeObjectIdenticalTo: [self currentEditor]];
    if (cell != nil)
        [children insertObject: cell atIndex: 0];
    return children;
}

- (NSString *) accessibilityLabel {
    return _NSAccessibilityStoredObject(self, NSAccessibilityDescriptionAttribute, [[self cell] accessibilityLabel]);
}

- (NSString *) accessibilityTitle {
    return _NSAccessibilityStoredObject(self, NSAccessibilityTitleAttribute, [[self cell] accessibilityTitle]);
}

- (id) accessibilityValue {
    return _NSAccessibilityStoredObject(self, NSAccessibilityValueAttribute, [[self cell] accessibilityValue]);
}

- (BOOL) isAccessibilityEnabled {
    return _NSAccessibilityStoredBool(self, NSAccessibilityEnabledAttribute, [self isEnabled]);
}

// The value is set on the cell.
- (BOOL) _accessibilityCanSetAttribute: (NSString *) attribute {
    return [attribute isEqualToString: NSAccessibilityFocusedAttribute] && [self isEnabled] && [self acceptsFirstResponder];
}

@end

@implementation NSTextView (NSAccessibility)

- (BOOL) isAccessibilityElement {
    return _NSAccessibilityStoredBool(self, _NSAccessibilityElementKey, YES);
}

- (NSAccessibilityRole) accessibilityRole {
    return _NSAccessibilityStoredObject(self, NSAccessibilityRoleAttribute, NSAccessibilityTextAreaRole);
}

// The text of a secure text view is never given out, also not a value that was set for accessibility.
- (id) accessibilityValue {
    if ([self isKindOfClass: [NSSecureTextView class]])
        return @"";
    return _NSAccessibilityStoredObject(self, NSAccessibilityValueAttribute, [self string]);
}

- (BOOL) _accessibilityCanSetAttribute: (NSString *) attribute {
    if ([attribute isEqualToString: NSAccessibilityValueAttribute])
        return [self isEditable];
    return [attribute isEqualToString: NSAccessibilityFocusedAttribute] && [self isSelectable] && [self acceptsFirstResponder];
}

// Replaces the text as an application does for its user: the delegate can refuse it, and it can be undone.
- (void) setAccessibilityValue: (id) value {
    if (![self isEditable]) {
        [super setAccessibilityValue: value];
        return;
    }
    NSRange range = NSMakeRange(0, [[self string] length]);
    if (!hasClass(value, [NSString class]) || ![self shouldChangeTextInRange: range replacementString: value])
        return;
    _NSAccessibilityRemoveStoredValue(self, NSAccessibilityValueAttribute);
    [self replaceCharactersInRange: range withString: value];
    [self didChangeText];
}

@end

@implementation NSCell (NSAccessibility)

ACCESSIBILITY_COMMON_METHODS

- (BOOL) isAccessibilityElement {
    return _NSAccessibilityStoredBool(self, _NSAccessibilityElementKey, YES);
}

- (void) setAccessibilityElement: (BOOL) value {
    _NSAccessibilitySetStoredValue(self, _NSAccessibilityElementKey, [NSNumber numberWithBool: value]);
}

- (void) setAccessibilityFrame: (NSRect) value {
    _NSAccessibilitySetStoredValue(self, _NSAccessibilityFrameKey, [NSValue valueWithRect: value]);
}

- (NSAccessibilityRole) accessibilityRole {
    return _NSAccessibilityStoredObject(self, NSAccessibilityRoleAttribute, [self _accessibilityDefaultRole]);
}

- (NSAccessibilityRole) _accessibilityDefaultRole {
    return NSAccessibilityUnknownRole;
}

- (NSArray *) accessibilityChildren {
    return _NSAccessibilityStoredObject(self, NSAccessibilityChildrenAttribute, nil);
}

- (id) accessibilityParent {
    return _NSAccessibilityStoredObject(self, NSAccessibilityParentAttribute,
                        NSAccessibilityUnignoredAncestor([self controlView]));
}

- (id) accessibilityWindow {
    return _NSAccessibilityStoredObject(self, NSAccessibilityWindowAttribute, [[self controlView] window]);
}

- (id) accessibilityTopLevelUIElement {
    return _NSAccessibilityStoredObject(self, NSAccessibilityTopLevelUIElementAttribute,
                        [[self controlView] window]);
}

- (NSRect) accessibilityFrame {
    NSView *controlView = [self controlView];
    return _NSAccessibilityStoredRect(self, _NSAccessibilityFrameKey, controlView ? [controlView accessibilityFrame] : NSZeroRect);
}

- (NSString *) accessibilityLabel {
    return _NSAccessibilityStoredObject(self, NSAccessibilityDescriptionAttribute, [self _accessibilityDefaultTitle]);
}

- (NSString *) accessibilityTitle {
    return _NSAccessibilityStoredObject(self, NSAccessibilityTitleAttribute, [self _accessibilityDefaultTitle]);
}

- (NSString *) _accessibilityDefaultTitle {
    return nil;
}

- (id) accessibilityValue {
    return _NSAccessibilityStoredObject(self, NSAccessibilityValueAttribute, [self _accessibilityDefaultValue]);
}

- (id) _accessibilityDefaultValue {
    return nil;
}

- (BOOL) isAccessibilityEnabled {
    return _NSAccessibilityStoredBool(self, NSAccessibilityEnabledAttribute, [self isEnabled]);
}

- (BOOL) _accessibilityCanSetAttribute: (NSString *) attribute {
    return [attribute isEqualToString: NSAccessibilityFocusedAttribute] && [self isEnabled] &&
           [viewOfElement(self) acceptsFirstResponder];
}

@end

// Clicks the control of a cell, if it can be clicked. A cell that shares its control with others, as in a matrix, has no
// control of its own to click.
static BOOL performClick(NSCell *cell) {
    NSControl *control = (NSControl *) viewOfElement(cell);
    if (control == nil || ![cell isEnabled])
        return NO;
    [control performClick: nil];
    return YES;
}

// The old action methods are for the cells, which are the elements. The views have only these.
@implementation NSButton (NSAccessibility)

- (BOOL) accessibilityPerformPress {
    return [[self cell] accessibilityPerformPress];
}

@end

@implementation NSSlider (NSAccessibility)

- (BOOL) accessibilityPerformIncrement {
    return [[self cell] accessibilityPerformIncrement];
}

- (BOOL) accessibilityPerformDecrement {
    return [[self cell] accessibilityPerformDecrement];
}

@end

@implementation NSStepper (NSAccessibility)

- (BOOL) accessibilityPerformIncrement {
    return [[self cell] accessibilityPerformIncrement];
}

- (BOOL) accessibilityPerformDecrement {
    return [[self cell] accessibilityPerformDecrement];
}

@end

@implementation NSButtonCell (NSAccessibility)

- (NSArray *) _accessibilityOwnActionNames {
    return [NSArray arrayWithObject: NSAccessibilityPressAction];
}

// macOS 26.7.3 answers NO from the methods of its own cells also when it has performed the action. This follows the
// documentation: YES when the action was performed.
- (BOOL) accessibilityPerformPress {
    return performClick(self);
}

static BOOL imageIsNamed(NSImage *image, NSString *name, NSString *highlightedName) {
    NSString *imageName = [image name];
    return [imageName isEqualToString: name] || [imageName isEqualToString: highlightedName];
}

// Check boxes and radio buttons are the button types that draw the stock toggle images.
- (NSAccessibilityRole) _accessibilityDefaultRole {
    if (imageIsNamed([self image], @"NSSwitch", @"NSHighlightedSwitch"))
        return NSAccessibilityCheckBoxRole;
    if (imageIsNamed([self image], @"NSRadioButton", @"NSHighlightedRadioButton"))
        return NSAccessibilityRadioButtonRole;
    return NSAccessibilityButtonRole;
}

- (NSString *) _accessibilityDefaultTitle {
    return [self title];
}

- (id) _accessibilityDefaultValue {
    NSAccessibilityRole role = [self _accessibilityDefaultRole];

    // The mixed state is 2 (documented for NSAccessibilityValueAttribute)
    if (role == NSAccessibilityCheckBoxRole || role == NSAccessibilityRadioButtonRole)
        return [NSNumber numberWithInteger: [self state] == NSControlStateValueMixed ? 2 : [self state]];
    return nil;
}

@end

@implementation NSPopUpButtonCell (NSAccessibility)

- (NSArray *) _accessibilityOwnActionNames {
    return [NSArray arrayWithObjects: NSAccessibilityShowMenuAction, NSAccessibilityPressAction, nil];
}

// Returns when the menu has been closed, as a click from code does.
- (BOOL) accessibilityPerformShowMenu {
    return performClick(self);
}

- (NSAccessibilityRole) _accessibilityDefaultRole {
    return [self pullsDown] ? NSAccessibilityMenuButtonRole : NSAccessibilityPopUpButtonRole;
}

- (id) _accessibilityDefaultValue {
    return [self titleOfSelectedItem];
}

@end

@implementation NSTextFieldCell (NSAccessibility)

- (NSAccessibilityRole) _accessibilityDefaultRole {
    return [self isEditable] ? NSAccessibilityTextFieldRole : NSAccessibilityStaticTextRole;
}

- (id) _accessibilityDefaultValue {
    return [self stringValue];
}

- (NSString *) accessibilityPlaceholderValue {
    return _NSAccessibilityStoredObject(self, NSAccessibilityPlaceholderValueAttribute, [self placeholderString]);
}

- (NSArray *) _accessibilityOwnAttributeNames {
    return [NSArray arrayWithObject: NSAccessibilityPlaceholderValueAttribute];
}

- (BOOL) _accessibilityCanSetAttribute: (NSString *) attribute {
    if ([attribute isEqualToString: NSAccessibilityValueAttribute])
        return [self isEnabled] && [self isEditable];
    return [super _accessibilityCanSetAttribute: attribute];
}

// Sets the text of a field that the user could edit too; no action is sent (observed on macOS 26.7.3).
- (void) setAccessibilityValue: (id) value {
    if (![self _accessibilityCanSetAttribute: NSAccessibilityValueAttribute]) {
        _NSAccessibilitySetStoredValue(self, NSAccessibilityValueAttribute, value);
        return;
    }
    if (!hasClass(value, [NSString class]))
        return;
    _NSAccessibilityRemoveStoredValue(self, NSAccessibilityValueAttribute);

    NSControl *control = (NSControl *) viewOfElement(self);
    if (control != nil)
        [control setStringValue: value];
    else
        [self setStringValue: value];
}

@end

@implementation NSTextFieldCell (NSAccessibilityActions)

- (NSArray *) _accessibilityOwnActionNames {
    return [self isEditable] ? [NSArray arrayWithObject: NSAccessibilityConfirmAction] : [NSArray array];
}

- (BOOL) isAccessibilitySelectorAllowed: (SEL) selector {
    return selector != @selector(accessibilityPerformConfirm) || [self isEditable];
}

// Sends the action with the text as it has been typed so far, as Return does.
- (BOOL) accessibilityPerformConfirm {
    NSControl *control = (NSControl *) viewOfElement(self);
    if (control == nil || ![self isEnabled] || ![self isEditable])
        return NO;
    [control validateEditing];
    return [control sendAction: [control action] to: [control target]];
}

@end

@implementation NSSecureTextFieldCell (NSAccessibility)

- (NSString *) _accessibilityDefaultSubrole {
    return NSAccessibilitySecureTextFieldSubrole;
}

// The text is never given out, also not a value that was set for accessibility. macOS 26.7.3 answers with a placeholder
// character for each one of the text; here the length is not told either.
- (id) accessibilityValue {
    return @"";
}

@end

@implementation NSSecureTextField (NSAccessibility)

- (id) accessibilityValue {
    return [[self cell] accessibilityValue];
}

@end

@implementation NSSearchFieldCell (NSAccessibility)

- (NSString *) _accessibilityDefaultSubrole {
    return NSAccessibilitySearchFieldSubrole;
}

@end

@interface NSStepperCell (NSPrivate)
- (void) _incrementAndConstrainBy: (double) delta;
@end

@implementation NSStepperCell (NSAccessibility)

- (NSAccessibilityRole) _accessibilityDefaultRole {
    return NSAccessibilityIncrementorRole;
}

- (id) _accessibilityDefaultValue {
    return [NSNumber numberWithDouble: [self doubleValue]];
}

- (id) accessibilityMinValue {
    return _NSAccessibilityStoredObject(self, NSAccessibilityMinValueAttribute, [NSNumber numberWithDouble: [self minValue]]);
}

- (id) accessibilityMaxValue {
    return _NSAccessibilityStoredObject(self, NSAccessibilityMaxValueAttribute, [NSNumber numberWithDouble: [self maxValue]]);
}

- (NSArray *) _accessibilityOwnAttributeNames {
    return [NSArray arrayWithObjects: NSAccessibilityMinValueAttribute, NSAccessibilityMaxValueAttribute, nil];
}

- (NSArray *) _accessibilityOwnActionNames {
    return [NSArray arrayWithObjects: NSAccessibilityIncrementAction, NSAccessibilityDecrementAction, nil];
}

- (BOOL) _accessibilityStepBy: (double) delta {
    NSControl *control = (NSControl *) viewOfElement(self);
    if (![self isEnabled])
        return NO;
    [self _incrementAndConstrainBy: delta];
    [control setNeedsDisplay: YES];
    [control sendAction: [control action] to: [control target]];
    return YES;
}

- (BOOL) accessibilityPerformIncrement {
    return [self _accessibilityStepBy: [self increment]];
}

- (BOOL) accessibilityPerformDecrement {
    return [self _accessibilityStepBy: -[self increment]];
}

@end

@implementation NSComboBoxCell (NSAccessibility)

- (NSAccessibilityRole) _accessibilityDefaultRole {
    return NSAccessibilityComboBoxRole;
}

@end

@implementation NSSliderCell (NSAccessibility)

- (NSArray *) _accessibilityOwnActionNames {
    return [NSArray arrayWithObjects: NSAccessibilityIncrementAction, NSAccessibilityDecrementAction, nil];
}

// QUIRK: the step is the slider's alternate increment, or a twentieth of its range without one, and the distance of two
// tick marks when only those can be chosen. At the end of the range the action is still sent. Not documented. Evidence:
// black-box observation on macOS 26.7.3 (tier 2). Test: tests/appkit-accessibility-actions.m
- (BOOL) _accessibilityStep: (int) direction {
    double range = [self maxValue] - [self minValue];
    double step = [self altIncrementValue] > 0 ? [self altIncrementValue] : range / 20;
    if (![self isEnabled])
        return NO;
    if ([self allowsTickMarkValuesOnly] && [self numberOfTickMarks] > 1)
        step = range / ([self numberOfTickMarks] - 1);
    [self setAccessibilityValue: [NSNumber numberWithDouble: [self doubleValue] + direction * step]];
    return YES;
}

- (BOOL) accessibilityPerformIncrement {
    return [self _accessibilityStep: 1];
}

- (BOOL) accessibilityPerformDecrement {
    return [self _accessibilityStep: -1];
}

- (NSAccessibilityRole) _accessibilityDefaultRole {
    return NSAccessibilitySliderRole;
}

- (id) _accessibilityDefaultValue {
    return [NSNumber numberWithDouble: [self doubleValue]];
}

- (id) accessibilityMinValue {
    return _NSAccessibilityStoredObject(self, NSAccessibilityMinValueAttribute,
                        [NSNumber numberWithDouble: [self minValue]]);
}

- (id) accessibilityMaxValue {
    return _NSAccessibilityStoredObject(self, NSAccessibilityMaxValueAttribute,
                        [NSNumber numberWithDouble: [self maxValue]]);
}

- (NSInteger) accessibilityOrientation {
    id value = _NSAccessibilityStoredObject(self, NSAccessibilityOrientationAttribute, nil);
    return value ? [value integerValue]
                 : [self isVertical] == 1 ? NSAccessibilityOrientationVertical : NSAccessibilityOrientationHorizontal;
}

- (NSArray *) _accessibilityOwnAttributeNames {
    return [NSArray arrayWithObjects: NSAccessibilityMinValueAttribute, NSAccessibilityMaxValueAttribute,
                                      NSAccessibilityOrientationAttribute, nil];
}

- (BOOL) _accessibilityCanSetAttribute: (NSString *) attribute {
    if ([attribute isEqualToString: NSAccessibilityValueAttribute])
        return [self isEnabled];
    return [super _accessibilityCanSetAttribute: attribute];
}

// Moves the knob as the user would: the value stays in the slider's range, on a tick mark if only those can be chosen, and
// the action is sent.
// QUIRK: that the action is sent is not documented. Evidence: black-box observation on macOS 26.7.3 (tier 2). Test:
// tests/appkit-accessibility-value-types.m
- (void) setAccessibilityValue: (id) value {
    if (![self isEnabled] || !hasClass(value, [NSNumber class]))
        return;

    NSControl *control = (NSControl *) viewOfElement(self);
    double position = MIN(MAX([value doubleValue], [self minValue]), [self maxValue]);
    if ([self allowsTickMarkValuesOnly] && [self numberOfTickMarks] > 0)
        position = [self closestTickMarkValueToValue: position];
    [self setDoubleValue: position];
    [control setNeedsDisplay: YES];
    [control sendAction: [control action] to: [control target]];
}

@end

@implementation NSImageCell (NSAccessibility)

- (NSAccessibilityRole) _accessibilityDefaultRole {
    return NSAccessibilityImageRole;
}

@end

@implementation NSMenuItem (NSAccessibility)

- (NSArray *) _accessibilityOwnActionNames {
    return [NSArray arrayWithObjects: NSAccessibilityPressAction, NSAccessibilityPickAction, nil];
}

// Chooses the item, which its menu enables or disables first, as when it opens. Opening a submenu is not implemented.
- (BOOL) accessibilityPerformPress {
    NSMenu *menu = [self menu];
    [menu update];
    if (menu == nil || ![self isEnabled] || [self isSeparatorItem] || [self hasSubmenu] || [self action] == NULL)
        return NO;
    [menu performActionForItemAtIndex: [menu indexOfItem: self]];
    return YES;
}

- (BOOL) accessibilityPerformPick {
    return [self accessibilityPerformPress];
}

ACCESSIBILITY_COMMON_METHODS

// Stored values are kept per object, so a copy of an item starts without them, except for the label
// (see -copyWithZone: in NSMenuItem.m). The documentation lists NSMenuItem as conforming to NSAccessibility and
// NSAccessibilityElement but gives no defaults for it.
//
// QUIRK: the defaults of an item are the following, none of them documented. Evidence: black-box observation of
// NSMenuItem on macOS 26.7.3 (tier 2; a probe on 10.14.4 without a window server answered nil for the role, title
// and label, so that Mojave has no usable observation): an item is an element, with the menu item role (a separator
// too), the item's title as title and as label (an empty string for a separator), no help, identifier or value,
// no window or top level element, a zero frame, the owning menu as parent, no children (the submenu, if there is
// one, is the only child) and -isEnabled as enabled state.
// Test: appkit-menuitem-accessibility (quirk: defaults of a menu item)
- (BOOL) isAccessibilityElement {
    return _NSAccessibilityStoredBool(self, _NSAccessibilityElementKey, YES);
}

- (void) setAccessibilityElement: (BOOL) value {
    _NSAccessibilitySetStoredValue(self, _NSAccessibilityElementKey, [NSNumber numberWithBool: value]);
}

- (void) setAccessibilityFrame: (NSRect) value {
    _NSAccessibilitySetStoredValue(self, _NSAccessibilityFrameKey, [NSValue valueWithRect: value]);
}

- (NSAccessibilityRole) accessibilityRole {
    return _NSAccessibilityStoredObject(self, NSAccessibilityRoleAttribute, NSAccessibilityMenuItemRole);
}

- (NSArray *) accessibilityChildren {
    NSMenu *submenu = [self submenu];

    return _NSAccessibilityStoredObject(self, NSAccessibilityChildrenAttribute,
                                        submenu != nil ? [NSArray arrayWithObject: submenu] : [NSArray array]);
}

- (id) accessibilityParent {
    return _NSAccessibilityStoredObject(self, NSAccessibilityParentAttribute, [self menu]);
}

- (id) accessibilityWindow {
    return _NSAccessibilityStoredObject(self, NSAccessibilityWindowAttribute, nil);
}

- (id) accessibilityTopLevelUIElement {
    return _NSAccessibilityStoredObject(self, NSAccessibilityTopLevelUIElementAttribute, nil);
}

- (NSRect) accessibilityFrame {
    return _NSAccessibilityStoredRect(self, _NSAccessibilityFrameKey, NSZeroRect);
}

- (NSString *) accessibilityLabel {
    return _NSAccessibilityStoredObject(self, NSAccessibilityDescriptionAttribute, [self title]);
}

- (NSString *) accessibilityTitle {
    return _NSAccessibilityStoredObject(self, NSAccessibilityTitleAttribute, [self title]);
}

- (id) accessibilityValue {
    return _NSAccessibilityStoredObject(self, NSAccessibilityValueAttribute, nil);
}

- (BOOL) isAccessibilityEnabled {
    return _NSAccessibilityStoredBool(self, NSAccessibilityEnabledAttribute, [self isEnabled]);
}

@end

@implementation NSMenu (NSAccessibility)

ACCESSIBILITY_COMMON_METHODS

// The documentation gives no accessibility defaults for NSMenu. Black-box observation of a new menu on macOS 10.14.4
// (x86_64): an element, no role, not enabled, no children, no parent, window or top level element, a zero frame, no
// identifier, label or title; set values are read back. macOS 26.7.3 answers more (the menu or menu bar role,
// enabled, its items as children, the supermenu's item or the application as parent); the older answers are
// followed. Values are kept per object, so a copy of a menu starts without them (also observed on both).
// Test: tests/appkit-menu-accessibility.m
- (BOOL) isAccessibilityElement {
    return _NSAccessibilityStoredBool(self, _NSAccessibilityElementKey, YES);
}

- (void) setAccessibilityElement: (BOOL) value {
    _NSAccessibilitySetStoredValue(self, _NSAccessibilityElementKey, [NSNumber numberWithBool: value]);
}

- (void) setAccessibilityFrame: (NSRect) value {
    _NSAccessibilitySetStoredValue(self, _NSAccessibilityFrameKey, [NSValue valueWithRect: value]);
}

- (NSAccessibilityRole) accessibilityRole {
    return _NSAccessibilityStoredObject(self, NSAccessibilityRoleAttribute, nil);
}

- (NSArray *) accessibilityChildren {
    return _NSAccessibilityStoredObject(self, NSAccessibilityChildrenAttribute, [NSArray array]);
}

- (id) accessibilityParent {
    return _NSAccessibilityStoredObject(self, NSAccessibilityParentAttribute, nil);
}

- (id) accessibilityWindow {
    return _NSAccessibilityStoredObject(self, NSAccessibilityWindowAttribute, nil);
}

- (id) accessibilityTopLevelUIElement {
    return _NSAccessibilityStoredObject(self, NSAccessibilityTopLevelUIElementAttribute, nil);
}

- (NSRect) accessibilityFrame {
    return _NSAccessibilityStoredRect(self, _NSAccessibilityFrameKey, NSZeroRect);
}

- (NSString *) accessibilityLabel {
    return _NSAccessibilityStoredObject(self, NSAccessibilityDescriptionAttribute, nil);
}

- (NSString *) accessibilityTitle {
    return _NSAccessibilityStoredObject(self, NSAccessibilityTitleAttribute, nil);
}

- (id) accessibilityValue {
    return _NSAccessibilityStoredObject(self, NSAccessibilityValueAttribute, nil);
}

- (BOOL) isAccessibilityEnabled {
    return _NSAccessibilityStoredBool(self, NSAccessibilityEnabledAttribute, NO);
}

@end

// The button that Escape presses
static NSCell *cancelButtonCell(NSView *view) {
    if ([view isKindOfClass: [NSButton class]] && [[(NSButton *) view keyEquivalent] isEqualToString: @"\e"])
        return [(NSButton *) view cell];
    for (NSView *subview in [view subviews]) {
        NSCell *cell = cancelButtonCell(subview);
        if (cell != nil)
            return cell;
    }
    return nil;
}

@implementation NSWindow (NSAccessibility)

ACCESSIBILITY_COMMON_METHODS

- (BOOL) isAccessibilityElement {
    return _NSAccessibilityStoredBool(self, _NSAccessibilityElementKey, YES);
}

- (void) setAccessibilityElement: (BOOL) value {
    _NSAccessibilitySetStoredValue(self, _NSAccessibilityElementKey, [NSNumber numberWithBool: value]);
}

- (void) setAccessibilityFrame: (NSRect) value {
    _NSAccessibilitySetStoredValue(self, _NSAccessibilityFrameKey, [NSValue valueWithRect: value]);
}

- (NSAccessibilityRole) accessibilityRole {
    return _NSAccessibilityStoredObject(self, NSAccessibilityRoleAttribute, NSAccessibilityWindowRole);
}

- (NSArray *) accessibilityChildren {
    id value;
    if (_NSAccessibilityStoredValue(self, NSAccessibilityChildrenAttribute, &value))
        return value;

    NSMutableArray *children = [NSMutableArray arrayWithArray: NSAccessibilityUnignoredChildrenForOnlyChild([self contentView])];
    static const NSWindowButton buttons[] = {NSWindowCloseButton, NSWindowZoomButton, NSWindowMiniaturizeButton};
    for (int i = 0; i < 3; i++) {
        NSCell *cell = [[self standardWindowButton: buttons[i]] cell];
        if (cell != nil)
            [children addObject: cell];
    }
    return children;
}

// The subrole of a window. Observed on macOS 26.7.3 with windows of every style: a window that has neither a title bar nor
// one of the title bar's buttons is unknown, a utility panel floats, one that can become the main window is a standard
// window, and any other is a dialog.
- (NSString *) _accessibilityDefaultSubrole {
    NSWindowStyleMask style = [self styleMask];

    if (!(style & (NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable)))
        return NSAccessibilityUnknownSubrole;
    if (style & NSWindowStyleMaskUtilityWindow)
        return NSAccessibilityFloatingWindowSubrole;
    return [self canBecomeMainWindow] ? NSAccessibilityStandardWindowSubrole : NSAccessibilityDialogSubrole;
}

- (NSArray *) _accessibilityOwnAttributeNames {
    return [NSArray arrayWithObjects:
        NSAccessibilityMainAttribute, NSAccessibilityMinimizedAttribute, NSAccessibilityModalAttribute,
        NSAccessibilityCloseButtonAttribute, NSAccessibilityZoomButtonAttribute, NSAccessibilityMinimizeButtonAttribute,
        NSAccessibilityDefaultButtonAttribute, NSAccessibilityCancelButtonAttribute, NSAccessibilityDocumentAttribute, nil];
}

- (BOOL) _accessibilityCanSetAttribute: (NSString *) attribute {
    if ([attribute isEqualToString: NSAccessibilityPositionAttribute])
        return YES;
    if ([attribute isEqualToString: NSAccessibilitySizeAttribute])
        return ([self styleMask] & NSWindowStyleMaskResizable) != 0;
    if ([attribute isEqualToString: NSAccessibilityMainAttribute])
        return [self canBecomeMainWindow];
    if ([attribute isEqualToString: NSAccessibilityMinimizedAttribute])
        return ([self styleMask] & NSWindowStyleMaskMiniaturizable) != 0;
    return NO;
}

- (NSArray *) _accessibilityOwnActionNames {
    return [NSArray arrayWithObject: NSAccessibilityRaiseAction];
}

// As far as the window system lets the application raise its own window: a Wayland compositor can refuse it.
- (BOOL) accessibilityPerformRaise {
    [self makeKeyAndOrderFront: nil];
    return YES;
}

- (BOOL) isAccessibilityMain {
    return _NSAccessibilityStoredBool(self, NSAccessibilityMainAttribute, [self isMainWindow]);
}

// Another window has to become the main one for this one not to be.
- (void) setAccessibilityMain: (BOOL) value {
    if (value)
        [self makeKeyAndOrderFront: nil];
}

- (BOOL) isAccessibilityMinimized {
    return _NSAccessibilityStoredBool(self, NSAccessibilityMinimizedAttribute, [self isMiniaturized]);
}

- (void) setAccessibilityMinimized: (BOOL) value {
    if (value)
        [self miniaturize: nil];
    else
        [self deminiaturize: nil];
}

- (BOOL) isAccessibilityModal {
    return _NSAccessibilityStoredBool(self, NSAccessibilityModalAttribute, [NSApp modalWindow] == self);
}

- (void) setAccessibilityModal: (BOOL) value {
    _NSAccessibilitySetStoredValue(self, NSAccessibilityModalAttribute, [NSNumber numberWithBool: value]);
}

ACCESSIBILITY_OBJECT(id, accessibilityCloseButton, setAccessibilityCloseButton:, NSAccessibilityCloseButtonAttribute,
                     [[self standardWindowButton: NSWindowCloseButton] cell])
ACCESSIBILITY_OBJECT(id, accessibilityMinimizeButton, setAccessibilityMinimizeButton:,
                     NSAccessibilityMinimizeButtonAttribute, [[self standardWindowButton: NSWindowMiniaturizeButton] cell])
ACCESSIBILITY_OBJECT(id, accessibilityZoomButton, setAccessibilityZoomButton:, NSAccessibilityZoomButtonAttribute,
                     [[self standardWindowButton: NSWindowZoomButton] cell])
ACCESSIBILITY_OBJECT(id, accessibilityDefaultButton, setAccessibilityDefaultButton:, NSAccessibilityDefaultButtonAttribute,
                     [self defaultButtonCell])
ACCESSIBILITY_OBJECT(id, accessibilityCancelButton, setAccessibilityCancelButton:, NSAccessibilityCancelButtonAttribute,
                     cancelButtonCell([self contentView]))

- (id) accessibilityParent {
    return _NSAccessibilityStoredObject(self, NSAccessibilityParentAttribute, NSApp);
}

- (id) accessibilityWindow {
    return _NSAccessibilityStoredObject(self, NSAccessibilityWindowAttribute, nil);
}

- (id) accessibilityTopLevelUIElement {
    return _NSAccessibilityStoredObject(self, NSAccessibilityTopLevelUIElementAttribute, nil);
}

// The window's frame in screen coordinates.
- (NSRect) accessibilityFrame {
    return _NSAccessibilityStoredRect(self, _NSAccessibilityFrameKey, [self frame]);
}

- (NSString *) accessibilityLabel {
    return _NSAccessibilityStoredObject(self, NSAccessibilityDescriptionAttribute, [self title]);
}

- (NSString *) accessibilityTitle {
    return _NSAccessibilityStoredObject(self, NSAccessibilityTitleAttribute, [self title]);
}

- (id) accessibilityValue {
    return _NSAccessibilityStoredObject(self, NSAccessibilityValueAttribute, nil);
}

- (BOOL) isAccessibilityEnabled {
    return _NSAccessibilityStoredBool(self, NSAccessibilityEnabledAttribute, NO);
}

@end

@implementation NSApplication (NSAccessibility)

ACCESSIBILITY_COMMON_METHODS

- (BOOL) isAccessibilityElement {
    return _NSAccessibilityStoredBool(self, _NSAccessibilityElementKey, YES);
}

- (void) setAccessibilityElement: (BOOL) value {
    _NSAccessibilitySetStoredValue(self, _NSAccessibilityElementKey, [NSNumber numberWithBool: value]);
}

- (void) setAccessibilityFrame: (NSRect) value {
    _NSAccessibilitySetStoredValue(self, _NSAccessibilityFrameKey, [NSValue valueWithRect: value]);
}

- (NSAccessibilityRole) accessibilityRole {
    return _NSAccessibilityStoredObject(self, NSAccessibilityRoleAttribute, NSAccessibilityApplicationRole);
}

- (NSArray *) accessibilityChildren {
    id value;
    if (_NSAccessibilityStoredValue(self, NSAccessibilityChildrenAttribute, &value))
        return value;

    NSArray *windows = [self accessibilityWindows];
    id menuBar = [self accessibilityMenuBar];
    return menuBar != nil ? [windows arrayByAddingObject: menuBar] : windows;
}

// The windows on the screen and the miniaturized ones
- (NSArray *) accessibilityWindows {
    id value;
    if (_NSAccessibilityStoredValue(self, NSAccessibilityWindowsAttribute, &value))
        return value;

    NSMutableArray *windows = [NSMutableArray array];
    for (NSWindow *window in [self windows]) {
        if ([window isVisible] || [window isMiniaturized])
            [windows addObject: window];
    }
    return NSAccessibilityUnignoredChildren(windows);
}

- (void) setAccessibilityWindows: (NSArray *) value {
    _NSAccessibilitySetStoredValue(self, NSAccessibilityWindowsAttribute, value);
}

- (NSArray *) _accessibilityOwnAttributeNames {
    return [NSArray arrayWithObjects:
        NSAccessibilityMenuBarAttribute, NSAccessibilityExtrasMenuBarAttribute, NSAccessibilityWindowsAttribute,
        NSAccessibilityFrontmostAttribute, NSAccessibilityHiddenAttribute, NSAccessibilityMainWindowAttribute,
        NSAccessibilityFocusedWindowAttribute, NSAccessibilityFocusedUIElementAttribute, nil];
}

- (BOOL) _accessibilityCanSetAttribute: (NSString *) attribute {
    return [attribute isEqualToString: NSAccessibilityFrontmostAttribute] ||
           [attribute isEqualToString: NSAccessibilityHiddenAttribute];
}

- (BOOL) isAccessibilityFrontmost {
    return _NSAccessibilityStoredBool(self, NSAccessibilityFrontmostAttribute, [self isActive]);
}

- (void) setAccessibilityFrontmost: (BOOL) value {
    if (value)
        [self activateIgnoringOtherApps: YES];
}

// The element with the keyboard focus. A text field that is being edited has it, not the editor it shares with others.
- (id) accessibilityApplicationFocusedUIElement {
    id value;
    if (_NSAccessibilityStoredValue(self, NSAccessibilityFocusedUIElementAttribute, &value))
        return value;

    id element = [self accessibilityFocusedUIElement];
    if ([element isKindOfClass: [NSText class]] && [element isFieldEditor] && [[element delegate] isKindOfClass: [NSControl class]])
        element = [element delegate];
    if ([element isKindOfClass: [NSControl class]] && ![element isAccessibilityElement] && [element cell] != nil)
        element = [element cell];
    return NSAccessibilityUnignoredAncestor(element);
}

- (void) setAccessibilityApplicationFocusedUIElement: (id) value {
    _NSAccessibilitySetStoredValue(self, NSAccessibilityFocusedUIElementAttribute, value);
}

ACCESSIBILITY_OBJECT(id, accessibilityMainWindow, setAccessibilityMainWindow:, NSAccessibilityMainWindowAttribute, [self mainWindow])
ACCESSIBILITY_OBJECT(id, accessibilityFocusedWindow, setAccessibilityFocusedWindow:, NSAccessibilityFocusedWindowAttribute,
                     [self keyWindow])
ACCESSIBILITY_OBJECT(id, accessibilityMenuBar, setAccessibilityMenuBar:, NSAccessibilityMenuBarAttribute, [self mainMenu])
ACCESSIBILITY_STORED_OBJECT(id, accessibilityExtrasMenuBar, setAccessibilityExtrasMenuBar:, NSAccessibilityExtrasMenuBarAttribute)

- (id) accessibilityParent {
    return _NSAccessibilityStoredObject(self, NSAccessibilityParentAttribute, nil);
}

- (id) accessibilityWindow {
    return _NSAccessibilityStoredObject(self, NSAccessibilityWindowAttribute, nil);
}

- (id) accessibilityTopLevelUIElement {
    return _NSAccessibilityStoredObject(self, NSAccessibilityTopLevelUIElementAttribute, nil);
}

- (NSRect) accessibilityFrame {
    return _NSAccessibilityStoredRect(self, _NSAccessibilityFrameKey, NSZeroRect);
}

- (NSString *) accessibilityLabel {
    return _NSAccessibilityStoredObject(self, NSAccessibilityDescriptionAttribute, nil);
}

- (NSString *) accessibilityTitle {
    return _NSAccessibilityStoredObject(self, NSAccessibilityTitleAttribute, nil);
}

- (id) accessibilityValue {
    return _NSAccessibilityStoredObject(self, NSAccessibilityValueAttribute, nil);
}

- (BOOL) isAccessibilityEnabled {
    return _NSAccessibilityStoredBool(self, NSAccessibilityEnabledAttribute, NO);
}

@end
