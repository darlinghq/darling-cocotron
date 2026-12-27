/*
 * This file is part of Darling.
 *
 * Copyright (C) 2026 Lubos Dolezel
 */

#import <AppKit/NSFocusStack.h>
#import <AppKit/NSView.h>
#import <Foundation/NSArray.h>

@implementation NSFocusStack

- (instancetype) init {
    self = [super init];
    if (self != nil)
        _objects = [NSMutableArray new];
    return self;
}

- (void) dealloc {
    [_objects release];
    [super dealloc];
}

- (void) addObject: (id) object {
    [_objects addObject: object];
}

- (void) removeLastObject {
    [_objects removeLastObject];
}

- (id) lastObject {
    return [_objects lastObject];
}

// Images focus themselves too: only a view counts as the focused view.
- (NSView *) focusedView {
    id object = [_objects lastObject];
    return [object isKindOfClass: [NSView class]] ? object : nil;
}

@end
