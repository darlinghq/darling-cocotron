/*
 This file is part of Darling.

 Copyright (C) 2021 Lubos Dolezel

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

#import <AppKit/NSStoryboard.h>
#import <AppKit/NSWindowController.h>

// Name-table key for the object a scene's external placeholders stand for. NSStoryboard's API
// gives callers no way to pass external objects, so the only one a scene can ask for is its storyboard.
static NSString *const NSStoryboardSceneExternalObjectKey = @"NSStoryboardSceneExternalObject";

@interface NSStoryboard (NSStoryboard_private)
// The storyboard whose scene is being decoded on this thread, for controllers to record.
+ (NSStoryboard *) _instantiatingStoryboard;
- (NSString *) _pathForNibNamed: (NSString *) name;
- (void) _instantiateAsMainStoryboard;
- (id) _instantiateControllerWithIdentifier: (NSStoryboardSceneIdentifier) identifier creatorBlock: (id) creator;
@end

@interface NSWindowController (NSStoryboard_private)
- (void) _installStoryboardContentViewController;
@end

// File's Owner of a scene nib; compiled scenes connect its sceneController outlet to the scene's own controller.
@interface NSStoryboardSceneOwner : NSObject {
@public
    id _sceneController;
    // A creator block's state for one load; the caller holds the block, and none of these are retained but the exception.
    id _creator;
    NSCoder *_creatorCoder;
    id _standIn; // what the decoder currently hands out for the controller while the block runs
    BOOL _creatorCalled;
    id _creatorException;
}
- (void) setSceneController: (id) controller;
@end

#if __BLOCKS__
// First thing in -initWithCoder: of a class swapper (base Nil) or controller. Non-nil replaces self, which is released.
id _NSStoryboardControllerFromCreator(id self, Class base, NSCoder *coder);
#endif
