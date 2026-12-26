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

// AppKit's use of the layout engine of CoreAutoLayout.
#import <AppKit/NSView.h>
#import <AppKit/NSWindow.h>
#import "DarlingLayoutEngine.h"

static inline void DarlingLayoutInputsChangedInWindow(NSWindow *window) {
    DarlingLayoutInputsChangedInTree([window contentView]);
}

// Apple's CoreAutoLayout (NSISEngine) calls nsli_layoutEngine on layout items, so only items that answer it may be constrained.
static inline BOOL DarlingLayoutCanConstrain(id guide, id host) {
    return NSClassFromString(@"NSISEngine") == Nil ||
           ([guide respondsToSelector: @selector(nsli_layoutEngine)] &&
            [host respondsToSelector: @selector(nsli_layoutEngine)]);
}
