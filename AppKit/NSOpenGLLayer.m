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

#import <AppKit/NSOpenGLLayer.h>
#import <AppKit/NSOpenGLContext.h>
#import <AppKit/NSOpenGLPixelFormat.h>
#import <objc/runtime.h>
#import "NSWeakOwner.h"

@implementation NSOpenGLLayer

NS_EXTRA_SYNTHESIZE_RETAIN(NSOpenGLLayer, openGLContext, _openGLContext,
                           NSOpenGLContext *, openGLContext, setOpenGLContext:)
NS_EXTRA_SYNTHESIZE_RETAIN(NSOpenGLLayer, openGLPixelFormat, _openGLPixelFormat,
                           NSOpenGLPixelFormat *, openGLPixelFormat, setOpenGLPixelFormat:)

- (NSView *) view {
    return objc_loadWeak((id *) &NS_EXTRA(NSOpenGLLayer, self)->_view);
}

- (void) setView: (NSView *) view {
    storeWeakOwner((id *) &NS_EXTRA(NSOpenGLLayer, self)->_view, view);
}

- (NSOpenGLPixelFormat *) openGLPixelFormatForDisplayMask: (uint32_t) mask {
    CGLPixelFormatObj format = [super copyCGLPixelFormatForDisplayMask: mask];
    NSOpenGLPixelFormat *wrapper = [[[NSOpenGLPixelFormat alloc] initWithCGLPixelFormatObj: format] autorelease];
    [super releaseCGLPixelFormat: format];
    return wrapper;
}

- (NSOpenGLContext *) openGLContextForPixelFormat: (NSOpenGLPixelFormat *) format {
    CGLContextObj context = [super copyCGLContextForPixelFormat: [format CGLPixelFormatObj]];
    NSOpenGLContext *wrapper = [[[NSOpenGLContext alloc] initWithCGLContextObj: context] autorelease];
    [super releaseCGLContext: context];
    return wrapper;
}

- (BOOL) canDrawInOpenGLContext: (NSOpenGLContext *) context pixelFormat: (NSOpenGLPixelFormat *) format
                  forLayerTime: (CFTimeInterval) time displayTime: (const CVTimeStamp *) timestamp {
    return [context CGLContextObj] != NULL;
}

- (void) drawInOpenGLContext: (NSOpenGLContext *) context pixelFormat: (NSOpenGLPixelFormat *) format
               forLayerTime: (CFTimeInterval) time displayTime: (const CVTimeStamp *) timestamp {
    [super drawInCGLContext: [context CGLContextObj] pixelFormat: [format CGLPixelFormatObj]
               forLayerTime: time displayTime: timestamp];
}

- (CGLPixelFormatObj) copyCGLPixelFormatForDisplayMask: (uint32_t) mask {
    if ([self openGLPixelFormat] == nil)
        [self setOpenGLPixelFormat: [self openGLPixelFormatForDisplayMask: mask]];
    CGLPixelFormatObj format = [[self openGLPixelFormat] CGLPixelFormatObj];
    return format != NULL ? CGLRetainPixelFormat(format) : NULL;
}

- (CGLContextObj) copyCGLContextForPixelFormat: (CGLPixelFormatObj) format {
    if ([self openGLContext] == nil && format != NULL)
        [self setOpenGLContext: [self openGLContextForPixelFormat: [self openGLPixelFormat]]];
    CGLContextObj context = [[self openGLContext] CGLContextObj];
    return context != NULL ? CGLRetainContext(context) : NULL;
}

- (BOOL) canDrawInCGLContext: (CGLContextObj) context pixelFormat: (CGLPixelFormatObj) format
               forLayerTime: (CFTimeInterval) time displayTime: (const CVTimeStamp *) timestamp {
    return [self canDrawInOpenGLContext: [self openGLContext] pixelFormat: [self openGLPixelFormat]
                          forLayerTime: time displayTime: timestamp];
}

- (void) drawInCGLContext: (CGLContextObj) context pixelFormat: (CGLPixelFormatObj) format
            forLayerTime: (CFTimeInterval) time displayTime: (const CVTimeStamp *) timestamp {
    [self drawInOpenGLContext: [self openGLContext] pixelFormat: [self openGLPixelFormat]
                 forLayerTime: time displayTime: timestamp];
}

- (void) dealloc {
    if (NS_EXTRA_ALLOCATED(NSOpenGLLayer, self)) {
        storeWeakOwner((id *) &NS_EXTRA(NSOpenGLLayer, self)->_view, nil);
        [NS_EXTRA(NSOpenGLLayer, self)->_openGLContext release];
        [NS_EXTRA(NSOpenGLLayer, self)->_openGLPixelFormat release];
    }
    NS_EXTRA_FREE(NSOpenGLLayer, self);
    [super dealloc];
}

@end
