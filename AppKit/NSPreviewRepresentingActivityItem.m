/* Copyright (c) 2026 Darling Developers

Permission is hereby granted, free of charge, to any person obtaining a copy of
this software and associated documentation files (the "Software"), to deal in
the Software without restriction, including without limitation the rights to
use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of
the Software, and to permit persons to whom the Software is furnished to do so,
subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS
FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR
COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER
IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN
CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE. */

#import <AppKit/NSPreviewRepresentingActivityItem.h>
#import <AppKit/NSImage.h>
#import <Foundation/NSItemProvider.h>
#import <Foundation/NSString.h>

@implementation NSPreviewRepresentingActivityItem

@synthesize item = _item;
@synthesize title = _title;
@synthesize imageProvider = _imageProvider;
@synthesize iconProvider = _iconProvider;

// QUIRK: there always is a provider, one that provides nothing for a nil image. Documented as optional. Evidence:
// black-box observation on macOS 26.7.3 and 27.3 (tier 2). Test: test_quirk_preview_item_providers in
// tests/appkit-controls-properties.m
static NSItemProvider *providerForImage(NSImage *image) {
#if __OBJC2__
    return [(image != nil ? [[NSItemProvider alloc] initWithObject: image] : [[NSItemProvider alloc] init]) autorelease];
#else
    return nil; // the class is for the 64-bit runtime only
#endif
}

- (instancetype) initWithItem: (id) item
                        title: (NSString *) title
                        image: (NSImage *) image
                         icon: (NSImage *) icon
{
    return [self initWithItem: item title: title imageProvider: providerForImage(image) iconProvider: providerForImage(icon)];
}

- (instancetype) initWithItem: (id) item
                        title: (NSString *) title
                imageProvider: (NSItemProvider *) imageProvider
                 iconProvider: (NSItemProvider *) iconProvider
{
    if ((self = [super init]) != nil) {
        _item = [item retain];
        _title = [title copy];
        _imageProvider = [imageProvider retain];
        _iconProvider = [iconProvider retain];
    }
    return self;
}

- (void) dealloc {
    [_imageProvider release];
    [_iconProvider release];
    [_item release];
    [_title release];
    [super dealloc];
}

- (NSString *) description {
    return [NSString stringWithFormat: @"<%@[%p] title: %@ item: %@>",
                                       [self class], self, _title, _item];
}

@end
