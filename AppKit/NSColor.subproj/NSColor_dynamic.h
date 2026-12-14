/*
 This file is part of Darling.

 Copyright (C) 2026 Darling Developers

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

#import <AppKit/NSAppearance.h>
#import <AppKit/NSColor.h>

@interface NSColor (NSAppKitPrivate)
- (NSColor *) _resolvedColor;
@end

@class NSColor_dynamic;

// A color from +colorWithName:dynamicProvider:, resolved against the current appearance each time it is used.
// AppKit's own dynamic colors give a function and an argument for it instead of a Block, so that they exist
// where Blocks do not (the ppc slice).
typedef NSColor *(*NSColorDynamicFunction)(NSAppearance *appearance, id argument);

@interface NSColor_dynamic : NSColor {
#if !__OBJC2__ // NSColor's ivars, see NSColor.h
    NSColorName _colorName;
#endif
#if __BLOCKS__
    NSColor *(^_provider)(NSAppearance *);
#else
    id _provider;
#endif
    NSColorDynamicFunction _function;
    id _argument;
}
@end

// For subclasses, which override -_resolvedColor (the primitives all go through it) and -_colorForAppearance:.
@interface NSColor_dynamic ()
- initWithName: (NSColorName) name function: (NSColorDynamicFunction) function argument: (id) argument;
- (NSColor *) _colorForAppearance: (NSAppearance *) appearance;
@end

// What +colorWithName:dynamicProvider: returns. Observed on macOS 26.1 to be an NSDynamicNamedColor; here it is
// a sibling of NSDynamicNamedColor so that the subclasses of that class keep their own behavior.
@interface NSCustomDynamicColor : NSColor_dynamic
@end
