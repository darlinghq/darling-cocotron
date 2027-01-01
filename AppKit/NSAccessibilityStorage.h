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

// Shared by the accessibility implementations of AppKit's classes
// (NSAccessibilityProtocols.m, NSAccessibilityElement.m); not installed.

#import <AppKit/NSAccessibility.h>
#import <AppKit/NSAccessibilityConstants.h>
#import <AppKit/NSApplication.h>
#import <Foundation/NSValue.h>

// Values set through the setters, by attribute name. An explicit nil is kept as NSNull,
// so that it still replaces the default.
__attribute__((visibility("hidden"))) BOOL _NSAccessibilityStoredValue(id element, NSString *key, id *value);
__attribute__((visibility("hidden"))) void _NSAccessibilitySetStoredValue(id element, NSString *key, id value);
__attribute__((visibility("hidden"))) void _NSAccessibilityRemoveStoredValue(id element, NSString *key);
__attribute__((visibility("hidden"))) id _NSAccessibilityStoredObject(id element, NSString *key, id fallback);
__attribute__((visibility("hidden"))) BOOL _NSAccessibilityStoredBool(id element, NSString *key, BOOL fallback);
__attribute__((visibility("hidden"))) NSRect _NSAccessibilityStoredRect(id element, NSString *key, NSRect fallback);
// What -accessibilityDocument answers while nothing has been set: nil, except for a window.
__attribute__((visibility("hidden"))) NSString *_NSAccessibilityDefaultDocument(id element);
// What -accessibilitySubrole, -isAccessibilityFocused and -isAccessibilityHidden answer while nothing has been set. Setting
// the last two acts on an object that has the focus or can be hidden, and is stored for any other.
__attribute__((visibility("hidden"))) NSString *_NSAccessibilityDefaultSubrole(id element);
__attribute__((visibility("hidden"))) BOOL _NSAccessibilityDefaultFocused(id element);
__attribute__((visibility("hidden"))) void _NSAccessibilitySetFocused(id element, BOOL value);
__attribute__((visibility("hidden"))) void _NSAccessibilitySetHidden(id element, BOOL value);

// The legacy attribute methods read and write through the protocol's methods, so that a
// subclass overriding either kind is seen by both.
__attribute__((visibility("hidden"))) NSArray *_NSAccessibilityLegacyAttributeNames(id element);
__attribute__((visibility("hidden"))) id _NSAccessibilityLegacyAttributeValue(id element, NSString *attribute);
__attribute__((visibility("hidden"))) BOOL _NSAccessibilityLegacyIsAttributeSettable(id element, NSString *attribute);
__attribute__((visibility("hidden"))) SEL _NSAccessibilityModernSetterForAttribute(NSString *attribute);
// Whether a method comes from AppKit and not from a subclass elsewhere.
__attribute__((visibility("hidden"))) BOOL _NSAccessibilityIsOwnMethod(id element, SEL selector);
// The old action methods, on top of the -accessibilityPerform... ones
__attribute__((visibility("hidden"))) NSArray *_NSAccessibilityLegacyActionNames(id element);
__attribute__((visibility("hidden"))) void _NSAccessibilityLegacyPerformAction(id element, NSString *action);
// Answers NO, and does nothing, for an attribute that is not one of the element's own or cannot be set.
__attribute__((visibility("hidden"))) BOOL _NSAccessibilitySetOwnAttributeValue(id element, NSString *attribute, id value);
__attribute__((visibility("hidden"))) void _NSAccessibilityLegacySetAttributeValue(id element, NSString *attribute, id value);

// What a class of AppKit can say about itself (all optional).
@interface NSObject (NSAccessibilityDefaults)
- (NSString *) _accessibilityDefaultSubrole;
// The names of the attributes it has besides the common ones
- (NSArray *) _accessibilityOwnAttributeNames;
- (BOOL) _accessibilityCanSetAttribute: (NSString *) attribute;
- (NSArray *) _accessibilityOwnActionNames;
@end

// Keys for properties without an attribute constant of their own.
#define _NSAccessibilityElementKey @"_NSAccessibilityElement"
#define _NSAccessibilityFrameKey @"_NSAccessibilityFrame"
#define _NSAccessibilityCustomActionsKey @"_NSAccessibilityCustomActions"

// The setters, and the properties that only hold what was set, are the same for every class.
#define ACCESSIBILITY_OBJECT(type, getter, setter, key, fallback)                                   \
    - (type) getter {                                                                               \
        return _NSAccessibilityStoredObject(self, key, fallback);                                   \
    }                                                                                               \
    - (void) setter (type) value {                                                                  \
        _NSAccessibilitySetStoredValue(self, key, value);                                           \
    }

#define ACCESSIBILITY_STORED_OBJECT(type, getter, setter, key) ACCESSIBILITY_OBJECT(type, getter, setter, key, nil)

#define ACCESSIBILITY_STORED_BOOL(getter, setter, key)                                              \
    - (BOOL) getter {                                                                               \
        return _NSAccessibilityStoredBool(self, key, NO);                                           \
    }                                                                                               \
    - (void) setter (BOOL) value {                                                                  \
        _NSAccessibilitySetStoredValue(self, key, [NSNumber numberWithBool: value]);                \
    }

#define ACCESSIBILITY_SETTER(type, setter, key)                                                     \
    - (void) setter (type) value {                                                                  \
        _NSAccessibilitySetStoredValue(self, key, value);                                           \
    }

#define ACCESSIBILITY_COMMON_METHODS                                                                \
    - (NSAccessibilitySubrole) accessibilitySubrole {                                               \
        id value;                                                                                   \
        if (_NSAccessibilityStoredValue(self, NSAccessibilitySubroleAttribute, &value))             \
            return value;                                                                           \
        return _NSAccessibilityDefaultSubrole(self);                                                \
    }                                                                                               \
    ACCESSIBILITY_SETTER(NSAccessibilitySubrole, setAccessibilitySubrole:,                          \
                         NSAccessibilitySubroleAttribute)                                           \
    ACCESSIBILITY_STORED_OBJECT(NSString *, accessibilityIdentifier, setAccessibilityIdentifier:,   \
                                NSAccessibilityIdentifierAttribute)                                 \
    ACCESSIBILITY_STORED_OBJECT(NSString *, accessibilityHelp, setAccessibilityHelp:,               \
                                NSAccessibilityHelpAttribute)                                       \
    ACCESSIBILITY_STORED_OBJECT(NSString *, accessibilityValueDescription,                          \
                                setAccessibilityValueDescription:,                                  \
                                NSAccessibilityValueDescriptionAttribute)                           \
    ACCESSIBILITY_STORED_OBJECT(NSString *, accessibilityPlaceholderValue,                          \
                                setAccessibilityPlaceholderValue:,                                  \
                                NSAccessibilityPlaceholderValueAttribute)                           \
    - (NSString *) accessibilityDocument {                                                          \
        id value;                                                                                   \
        if (_NSAccessibilityStoredValue(self, NSAccessibilityDocumentAttribute, &value))            \
            return value;                                                                           \
        return _NSAccessibilityDefaultDocument(self);                                               \
    }                                                                                               \
    - (void) setAccessibilityDocument: (NSString *) value {                                         \
        _NSAccessibilitySetStoredValue(self, NSAccessibilityDocumentAttribute,                      \
                                       [[value copy] autorelease]);                                 \
    }                                                                                               \
    ACCESSIBILITY_STORED_OBJECT(NSArray *, accessibilitySelectedChildren,                           \
                                setAccessibilitySelectedChildren:,                                  \
                                NSAccessibilitySelectedChildrenAttribute)                           \
    ACCESSIBILITY_STORED_OBJECT(NSArray *, accessibilityRows, setAccessibilityRows:,               \
                                NSAccessibilityRowsAttribute)                                       \
    ACCESSIBILITY_STORED_OBJECT(NSArray *, accessibilityColumns, setAccessibilityColumns:,          \
                                NSAccessibilityColumnsAttribute)                                    \
    - (BOOL) isAccessibilityHidden {                                                                \
        return _NSAccessibilityStoredBool(self, NSAccessibilityHiddenAttribute,                     \
                                          (id) self == NSApp && [NSApp isHidden]);                  \
    }                                                                                               \
    - (void) setAccessibilityHidden: (BOOL) value {                                                 \
        _NSAccessibilitySetHidden(self, value);                                                     \
    }                                                                                               \
    - (NSInteger) accessibilityOrientation {                                                        \
        id value = _NSAccessibilityStoredObject(self, NSAccessibilityOrientationAttribute, nil);    \
        return value ? [value integerValue]                                                         \
                     : NSAccessibilityOrientationUnknown;                                           \
    }                                                                                               \
    - (void) setAccessibilityOrientation: (NSInteger) value {                                       \
        _NSAccessibilitySetStoredValue(self, NSAccessibilityOrientationAttribute,                   \
                                       [NSNumber numberWithInteger: value]);                        \
    }                                                                                               \
    ACCESSIBILITY_STORED_OBJECT(NSArray *, accessibilityVisibleChildren,                            \
                                setAccessibilityVisibleChildren:,                                   \
                                NSAccessibilityVisibleChildrenAttribute)                            \
    ACCESSIBILITY_STORED_OBJECT(NSArray *, accessibilityContents, setAccessibilityContents:,        \
                                NSAccessibilityContentsAttribute)                                   \
    ACCESSIBILITY_STORED_OBJECT(NSArray *, accessibilityLinkedUIElements,                           \
                                setAccessibilityLinkedUIElements:,                                  \
                                NSAccessibilityLinkedUIElementsAttribute)                           \
    ACCESSIBILITY_STORED_OBJECT(NSArray *, accessibilitySharedFocusElements,                        \
                                setAccessibilitySharedFocusElements:,                               \
                                NSAccessibilitySharedFocusElementsAttribute)                        \
    ACCESSIBILITY_STORED_OBJECT(NSArray *, accessibilityServesAsTitleForUIElements,                 \
                                setAccessibilityServesAsTitleForUIElements:,                        \
                                NSAccessibilityServesAsTitleForUIElementsAttribute)                 \
    ACCESSIBILITY_STORED_OBJECT(id, accessibilityTitleUIElement, setAccessibilityTitleUIElement:,   \
                                NSAccessibilityTitleUIElementAttribute)                             \
    ACCESSIBILITY_STORED_OBJECT(NSArray *, accessibilityCustomActions,                              \
                                setAccessibilityCustomActions:, _NSAccessibilityCustomActionsKey)   \
    - (BOOL) isAccessibilityFocused {                                                               \
        return _NSAccessibilityStoredBool(self, NSAccessibilityFocusedAttribute,                    \
                                          _NSAccessibilityDefaultFocused(self));                    \
    }                                                                                               \
    - (void) setAccessibilityFocused: (BOOL) value {                                                \
        _NSAccessibilitySetFocused(self, value);                                                    \
    }                                                                                               \
    ACCESSIBILITY_STORED_BOOL(isAccessibilitySelected, setAccessibilitySelected:,                   \
                              NSAccessibilitySelectedAttribute)                                     \
    ACCESSIBILITY_STORED_BOOL(isAccessibilityRequired, setAccessibilityRequired:,                   \
                              NSAccessibilityRequiredAttribute)                                     \
    ACCESSIBILITY_STORED_BOOL(isAccessibilityExpanded, setAccessibilityExpanded:,                   \
                              NSAccessibilityExpandedAttribute)                                     \
    ACCESSIBILITY_SETTER(NSAccessibilityRole, setAccessibilityRole:, NSAccessibilityRoleAttribute)  \
    ACCESSIBILITY_SETTER(NSString *, setAccessibilityLabel:, NSAccessibilityDescriptionAttribute)   \
    ACCESSIBILITY_SETTER(NSString *, setAccessibilityTitle:, NSAccessibilityTitleAttribute)         \
    ACCESSIBILITY_SETTER(id, setAccessibilityValue:, NSAccessibilityValueAttribute)                 \
    ACCESSIBILITY_SETTER(id, setAccessibilityMinValue:, NSAccessibilityMinValueAttribute)           \
    ACCESSIBILITY_SETTER(id, setAccessibilityMaxValue:, NSAccessibilityMaxValueAttribute)           \
    ACCESSIBILITY_SETTER(NSArray *, setAccessibilityChildren:, NSAccessibilityChildrenAttribute)    \
    ACCESSIBILITY_SETTER(id, setAccessibilityParent:, NSAccessibilityParentAttribute)               \
    ACCESSIBILITY_SETTER(id, setAccessibilityWindow:, NSAccessibilityWindowAttribute)               \
    ACCESSIBILITY_SETTER(id, setAccessibilityTopLevelUIElement:,                                    \
                         NSAccessibilityTopLevelUIElementAttribute)                                 \
    ACCESSIBILITY_SETTER(NSString *, setAccessibilityRoleDescription:,                              \
                         NSAccessibilityRoleDescriptionAttribute)                                   \
    - (NSString *) accessibilityRoleDescription {                                                   \
        id value;                                                                                   \
        if (_NSAccessibilityStoredValue(self, NSAccessibilityRoleDescriptionAttribute, &value))     \
            return value;                                                                           \
        return NSAccessibilityRoleDescription([self accessibilityRole],                             \
                                              [self accessibilitySubrole]);                         \
    }                                                                                               \
    - (id) accessibilityMinValue {                                                                  \
        return _NSAccessibilityStoredObject(self, NSAccessibilityMinValueAttribute, nil);           \
    }                                                                                               \
    - (id) accessibilityMaxValue {                                                                  \
        return _NSAccessibilityStoredObject(self, NSAccessibilityMaxValueAttribute, nil);           \
    }                                                                                               \
    - (void) setAccessibilityEnabled: (BOOL) value {                                                \
        _NSAccessibilitySetStoredValue(self, NSAccessibilityEnabledAttribute, [NSNumber numberWithBool: value]); \
    }                                                                                               \
    - (BOOL) accessibilityIsIgnored {                                                               \
        return ![self isAccessibilityElement];                                                      \
    }                                                                                               \
    - (NSArray *) accessibilityAttributeNames {                                                     \
        return _NSAccessibilityLegacyAttributeNames(self);                                          \
    }                                                                                               \
    - (id) accessibilityAttributeValue: (NSString *) attribute {                                    \
        return _NSAccessibilityLegacyAttributeValue(self, attribute);                               \
    }                                                                                               \
    - (BOOL) accessibilityIsAttributeSettable: (NSString *) attribute {                             \
        return _NSAccessibilityLegacyIsAttributeSettable(self, attribute);                          \
    }                                                                                               \
    - (void) accessibilitySetValue: (id) value forAttribute: (NSString *) attribute {               \
        if (!_NSAccessibilitySetOwnAttributeValue(self, attribute, value))                          \
            _NSAccessibilityLegacySetAttributeValue(self, attribute, value);                        \
    }                                                                                               \
    - (NSArray *) accessibilityParameterizedAttributeNames {                                        \
        return [NSArray array];                                                                     \
    }                                                                                               \
    - (NSArray *) accessibilityActionNames {                                                        \
        return _NSAccessibilityLegacyActionNames(self);                                             \
    }                                                                                               \
    - (NSString *) accessibilityActionDescription: (NSString *) action {                            \
        return NSAccessibilityActionDescription(action);                                            \
    }                                                                                               \
    - (void) accessibilityPerformAction: (NSString *) action {                                      \
        _NSAccessibilityLegacyPerformAction(self, action);                                          \
    }
