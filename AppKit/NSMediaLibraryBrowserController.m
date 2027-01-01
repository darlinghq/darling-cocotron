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

#import <AppKit/NSMediaLibraryBrowserController.h>
#import "NSStubForwarding-Private.h"
#import <Foundation/NSLegacyIvarAccess.h>

// There is no media browser panel: it is never visible, and showing or
// toggling it is logged once.
@implementation NSMediaLibraryBrowserController
NS_EXTRA_SYNTHESIZE_ASSIGN(NSMediaLibraryBrowserController, frame, _frame, NSRect, frame, setFrame:)
NS_EXTRA_SYNTHESIZE_ASSIGN(NSMediaLibraryBrowserController, mediaLibraries, _mediaLibraries, NSMediaLibrary, mediaLibraries, setMediaLibraries:)

+ (NSMediaLibraryBrowserController *) sharedMediaLibraryBrowserController {
    static NSMediaLibraryBrowserController *shared;
    @synchronized(self) {
        if (shared == nil)
            shared = [[self alloc] init];
    }
    return shared;
}

- (BOOL) isVisible {
    return NO;
}

- (void) setVisible: (BOOL) visible {
    if (visible)
        NSStubLogUnimplementedOnce([self class], _cmd);
}

- (void) togglePanel: (id) sender {
    NSStubLogUnimplementedOnce([self class], _cmd);
}

NS_EXTRA_DEALLOC(NSMediaLibraryBrowserController)

@end
