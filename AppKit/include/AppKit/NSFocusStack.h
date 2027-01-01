/*
 * This file is part of Darling.
 *
 * Copyright (C) 2026 Lubos Dolezel
 */

#import <Foundation/NSObject.h>

@class NSView;

// The views and other drawables that have the focus, innermost last. Not public AppKit API, but it
// is part of AppKit that programs, and their NSGraphicsContext subclasses, link to.
@interface NSFocusStack : NSObject {
    NSMutableArray *_objects;
}

- (void) addObject: (id) object;
- (void) removeLastObject;
- (id) lastObject;
- (NSView *) focusedView;

@end
