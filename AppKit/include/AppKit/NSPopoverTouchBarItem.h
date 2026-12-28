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

#import <AppKit/NSTouchBarItem.h>
#import <AppKit/AppKitIvarLayout.h>
#import <Foundation/Foundation.h>

@class NSGestureRecognizer, NSImage, NSTouchBar, NSView;

// A touch bar item that opens another bar (macOS 10.12.2). The state is kept; nothing is shown, since there is no
// touch bar.
@interface NSPopoverTouchBarItem : NSTouchBarItem {
    NSTouchBar *_popoverTouchBar;
    NSTouchBar *_pressAndHoldTouchBar;
    NSView *_collapsedRepresentation;
    NSImage *_collapsedRepresentationImage;
    NSString *_collapsedRepresentationLabel;
    NSString *_customizationLabel;
    BOOL _usesDefaultRepresentation;
    BOOL _showsCloseButton;
    NS_LEGACY_IVAR_PAD(_NSPopoverTouchBarItemReserved, 16)
}

@property(retain) NSTouchBar *popoverTouchBar;
@property(retain) NSTouchBar *pressAndHoldTouchBar;
@property(retain) __kindof NSView *collapsedRepresentation;
@property(nonatomic, retain) NSImage *collapsedRepresentationImage;
@property(nonatomic, retain) NSString *collapsedRepresentationLabel;
@property(copy) NSString *customizationLabel;
@property BOOL showsCloseButton;
@property(readonly) NSView *view;

- (void) showPopover: (id) sender;
- (void) dismissPopover: (id) sender;
- (NSGestureRecognizer *) makeStandardActivatePopoverGestureRecognizer;

@end
