/*
 This file is part of Darling.

 Darling is free software; you can redistribute it and/or modify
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

#import <AppKit/NSColor.h>
#import <AppKit/NSView.h>
#import <objc/runtime.h>

static char backgroundColorKey;

// GUESS, not in the public documentation: NSView has no background color. an application references the selector
// (a rescan of its selector references; the receiver class is not narrower than NSView). The color is kept and
// returned but the view does not paint it, and every view now answers setBackgroundColor:.
@interface NSView (NSViewBackgroundColor)
- (NSColor *) backgroundColor;
- (void) setBackgroundColor: (NSColor *) color;
@end

@implementation NSView (NSViewBackgroundColor)

- (NSColor *) backgroundColor {
    return objc_getAssociatedObject(self, &backgroundColorKey);
}

- (void) setBackgroundColor: (NSColor *) color {
    objc_setAssociatedObject(self, &backgroundColorKey, color, OBJC_ASSOCIATION_RETAIN);
}

@end
