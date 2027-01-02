/*
 This file is part of Darling.

 Copyright (C) 2026 Darling contributors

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

// The accessibility server of the application (NSAccessibilityServer.m); not installed.

#import <Foundation/Foundation.h>

@class NSCell, NSWindow;

// Lets other processes ask NSApp and the objects it leads to; called once, when launching is done
__attribute__((visibility("hidden"))) void _NSAccessibilityStartServer(void);

// Set when a setter of AppKit did nothing because it does not know the attribute or the value has the wrong class
__attribute__((visibility("hidden"))) extern BOOL _NSAccessibilitySetIgnored;

// Private functions of AppKit (NSAccessibility.m)
extern NSArray *NSAccessibilityEntryPointActionNames(id element);
extern NSArray *NSAccessibilityEntryPointAttributeNames(id element);
extern id NSAccessibilityEntryPointValueForAttribute(id element, NSString *attribute);
extern BOOL NSAccessibilityEntryPointIsAttributeSettable(id element, NSString *attribute);
extern CFTypeRef NSAccessibilityCreateAXUIElementRef(id element);
extern void NSAccessibilityUnregisterUniqueIdForUIElement(id element);

// Whether another process wants to know when values change
__attribute__((visibility("hidden"))) BOOL _NSAccessibilityValueIsObserved(void);

// Tells observers about the new value of a cell, if it is the one of its control and not used to draw many values
__attribute__((visibility("hidden"))) void _NSAccessibilityCellValueChanged(NSCell *cell);

// Tells observers that the window has another first responder
__attribute__((visibility("hidden"))) void _NSAccessibilityFirstResponderChanged(NSWindow *window);

// Whether the element has the protocol's method for the attribute, and allows it
__attribute__((visibility("hidden"))) BOOL _NSAccessibilityHasModernGetter(id element, NSString *attribute);

// The frame of an element on the screen. NO if it has none.
__attribute__((visibility("hidden"))) BOOL _NSAccessibilityGetFrame(id element, NSRect *frame);

// NO if the element has no method for the action, or its method of the protocol answered NO
__attribute__((visibility("hidden"))) BOOL _NSAccessibilityPerformAction(id element, NSString *action);

// Whether the element's method is AppKit's, and not one of the program
__attribute__((visibility("hidden"))) BOOL _NSAccessibilityIsImplementedByAppKit(id element, SEL selector);
