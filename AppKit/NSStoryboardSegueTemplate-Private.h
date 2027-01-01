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

#import <Foundation/Foundation.h>

@class NSStoryboard;
@class NSView;

// A segue as archived in a view controller scene's NSStoryboardSegueTemplates. The scene nib connects the controller
// and storyboard outlets straight to the ivars; the view nib connects containerView.
@interface NSStoryboardSegueTemplate : NSObject {
    NSString *_trigger;
    NSString *_destinationIdentifier;
    NSView *_containerView;
    id _controller;
    NSStoryboard *_storyboard;
}
- (void) setContainerView: (NSView *) view;
// Instantiates the destination scene and performs the segue; the base class has no kind of segue to perform.
- (void) _performFromSource: (id) source;
@end

@interface NSStoryboardEmbedSegueTemplate : NSStoryboardSegueTemplate
@end

// Performs the templates that fire when the source view controller's view has loaded.
void NSStoryboardPerformViewDidLoadSegues(NSArray *templates, id source);
