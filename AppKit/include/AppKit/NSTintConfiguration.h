/*
 This file is part of Darling.

 Copyright (C) 2019 Lubos Dolezel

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

@class NSColor;

// How content such as a source list icon is tinted (macOS 11)
@interface NSTintConfiguration : NSObject <NSCopying, NSSecureCoding> {
    NSInteger _kind;
    NSColor *_baseColor;
}

// The system default for the context of the content (the Accent Color for a source list icon)
@property(class, readonly, retain) NSTintConfiguration *defaultTintConfiguration;
// Prefers a monochrome appearance, whatever the Accent Color is
@property(class, readonly, retain) NSTintConfiguration *monochromeTintConfiguration;
// The color, whenever the app's preferred Accent Color is in use (the Accent Color otherwise)
+ (instancetype) tintConfigurationWithPreferredColor: (NSColor *) color;
// The color, whatever the Accent Color is
+ (instancetype) tintConfigurationWithFixedColor: (NSColor *) color;

// The color the configuration was created with, nil for the default and the monochrome configuration
@property(readonly, retain) NSColor *baseTintColor;
// The color that matches the effective tint, nil when it cannot be represented by one color
@property(readonly, retain) NSColor *equivalentContentTintColor;
// Whether the effect depends on the user's preferred Accent Color
@property(readonly) BOOL adaptsToUserAccentColor;

@end
