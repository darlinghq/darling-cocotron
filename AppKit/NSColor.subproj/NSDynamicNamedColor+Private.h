/*
 This file is part of Darling.

 Copyright (C) 2021 Lubos Dolezel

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

#import <AppKit/AppKitExport.h>
#import <Foundation/Foundation.h>
#import <AppKit/NSColor_dynamic.h>

// Private: not shipped in the SDK headers. A named color whose value is its -resolvedColor, which a subclass overrides. It shares NSColor_dynamic's
// forwarding of the NSColor primitives and its archiving.
// Superclass: unverified. The 2021 stub had NSCatalogColor; no macOS host was available to observe Apple's chain.
@interface NSDynamicNamedColor : NSColor_dynamic

// No caller observed (Xcode's subclasses may leave the name nil); for subclasses that name their color.
- (instancetype) initWithName: (NSColorName) name;
- (NSColor *) resolvedColor;

@end

// What +colorWithName:dynamicProvider: returns: a named color whose value comes from the provider it was made with.
// QUIRK: a subclass of NSDynamicNamedColor, as on macOS 26.7.3 (class chain NSCustomDynamicColor > NSDynamicNamedColor),
// so that a check for NSDynamicNamedColor holds. Evidence: black-box observation (tier 2, mac-probes p1788).
// Test: tests/appkit-color-dynamic-provider.m (test_quirk_custom_dynamic_color_is_a_dynamic_named_color)
@interface NSCustomDynamicColor : NSDynamicNamedColor
@end
