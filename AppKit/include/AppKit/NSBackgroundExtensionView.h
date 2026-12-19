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

#import <AppKit/NSView.h>

NS_ASSUME_NONNULL_BEGIN

// Public API: macOS 26. Behaviour from the public NSBackgroundExtensionView.h and documentation.
@interface NSBackgroundExtensionView : NSView {
    NSView *_contentView;
    BOOL _automaticallyPlacesContentView;
}

@property(nullable, strong) NSView *contentView;
@property(nonatomic, assign) BOOL automaticallyPlacesContentView;

@end

NS_ASSUME_NONNULL_END
