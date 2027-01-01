/* Copyright (C) 2027 Lubos Dolezel
   SPDX-License-Identifier: MIT */

#ifndef DARLING_MENU_PRESENTER_H
#define DARLING_MENU_PRESENTER_H

#import <Foundation/Foundation.h>
#import <AppKit/NSMenu.h>

@class NSEvent, NSView;

@protocol DarlingMenuPresenter <NSObject>
- (NSMenuItem *)trackMenu:(NSMenu *)menu positioningItem:(NSMenuItem *)item
        atScreenPoint:(NSPoint)point cellSize:(NSSize)cellSize inView:(NSView *)view
        event:(NSEvent *)event skipFirstItem:(BOOL)skipFirst trackingSession:(id)session;
@end

// Main-thread only. The client owns the presenter while it is installed.
APPKIT_EXPORT void DarlingSetMenuPresenter(id<DarlingMenuPresenter> presenter);
APPKIT_EXPORT id<DarlingMenuPresenter> DarlingGetMenuPresenter(void);
APPKIT_EXPORT BOOL DarlingMenuPresentationCancelled(id session);

@interface NSMenu (DarlingMenuPresentation)
- (void)_updateWithoutSubmenus;
- (NSMenuItem *)_trackPositioningItem:(NSMenuItem *)item atScreenPoint:(NSPoint)point
                          cellHeight:(CGFloat)height inView:(NSView *)view;
@end

#endif
