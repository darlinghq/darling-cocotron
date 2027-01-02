/*
 * This file is part of Darling.
 *
 * Copyright (C) 2024 Darling Developers
 *
 * Darling is free software: you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation, either version 3 of the License, or
 * (at your option) any later version.
 *
 * Darling is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with Darling.  If not, see <http://www.gnu.org/licenses/>.
 */

#pragma once

#import <AppKit/NSView.h>
#import <AppKit/AppKitIvarLayout.h>
#import <AppKit/NSImageView.h>

@class NSScrubberLayoutAttributes, NSTextField;

NS_ASSUME_NONNULL_BEGIN

API_AVAILABLE(macos(10.12.2))
@interface NSScrubberArrangedView : NSView {
    @private
    BOOL _selected;
    BOOL _highlighted;
    NS_LEGACY_IVAR_PAD(_NSScrubberArrangedViewReserved, 18)
}
@property(getter=isSelected) BOOL selected;
@property(getter=isHighlighted) BOOL highlighted;
- (void) applyLayoutAttributes: (NSScrubberLayoutAttributes *) layoutAttributes;
@end

API_AVAILABLE(macos(10.12.2))
@interface NSScrubberItemView : NSScrubberArrangedView {
    NS_LEGACY_IVAR_PAD(_NSScrubberItemViewReserved, 32)
}
- (void) prepareForReuse;
@end

API_AVAILABLE(macos(10.12.2))
@interface NSScrubberTextItemView : NSScrubberItemView {
    @private
    NSTextField *_textField;
    NS_LEGACY_IVAR_PAD(_NSScrubberTextItemViewReserved, 16)
}
@property(copy) NSString *title;
@property(readonly, retain) NSTextField *textField;
@end

API_AVAILABLE(macos(10.12.2))
@interface NSScrubberImageItemView : NSScrubberItemView {
    @private
    NSImageView *_imageView;
    NS_LEGACY_IVAR_PAD(_NSScrubberImageItemViewReserved, 20)
}
@property(nullable, copy) NSImage *image;
@property NSImageAlignment imageAlignment;
@property(readonly, retain) NSImageView *imageView;
@end

NS_ASSUME_NONNULL_END
