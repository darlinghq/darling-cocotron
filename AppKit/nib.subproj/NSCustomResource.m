/* Copyright (c) 2006-2007 Christopher J. W. Lloyd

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

#import "NSCustomResource.h"
#import <AppKit/NSImage.h>
#import <AppKit/NSNibLoading.h>
#import <Foundation/NSBundle.h>
#import <Foundation/NSException.h>
#import <Foundation/NSKeyedArchiver.h>
#import <Foundation/NSString.h>

@implementation NSCustomResource

- initWithCoder: (NSCoder *) coder {
    if ([coder allowsKeyedCoding]) {
        NSKeyedUnarchiver *keyed = (NSKeyedUnarchiver *) coder;

        _className = [[keyed decodeObjectForKey: @"NSClassName"] retain];
        _resourceName = [[keyed decodeObjectForKey: @"NSResourceName"] retain];
        _catalogName = [[keyed decodeObjectForKey: @"NSCatalogName"] retain];
        _symbolConfiguration = [[keyed decodeObjectForKey: @"NSImageSymbolConfiguration"] retain];
    } else {
        [coder decodeValuesOfObjCTypes:"@@", &_className, &_resourceName];
    }

    return self;
}

// Writes the keys -initWithCoder: reads; a value the resource does not have is left out.
- (void) encodeWithCoder: (NSCoder *) coder {
    if ([coder allowsKeyedCoding]) {
        if (_className != nil)
            [coder encodeObject: _className forKey: @"NSClassName"];
        if (_resourceName != nil)
            [coder encodeObject: _resourceName forKey: @"NSResourceName"];
        if (_catalogName != nil)
            [coder encodeObject: _catalogName forKey: @"NSCatalogName"];
        if (_symbolConfiguration != nil)
            [coder encodeObject: _symbolConfiguration forKey: @"NSImageSymbolConfiguration"];
    } else {
        [coder encodeValuesOfObjCTypes:"@@", &_className, &_resourceName];
    }
}

- (void) dealloc {
    [_className release];
    [_resourceName release];
    [_catalogName release];
    [_symbolConfiguration release];
    [super dealloc];
}

// A reference to a system symbol gives the image of
// +imageWithSystemSymbolName:accessibilityDescription: with the configuration
// of the reference applied; other image references are looked up by name.
- (NSImage *) _systemSymbolImage {
    NSImage *image = [NSImage imageWithSystemSymbolName: _resourceName accessibilityDescription: nil];
    if (image != nil && [_symbolConfiguration isKindOfClass: [NSImageSymbolConfiguration class]])
        image = [image imageWithSymbolConfiguration: _symbolConfiguration];
    return image;
}

// An image that +imageNamed: does not find is looked up in the bundle that holds the nib, so a plug-in bundle
// (a preference pane) finds its own images. Observed on macOS 26.7.3 and 10.14.4 with a plug-in bundle whose
// nib names an image only the bundle has and an image both AppKit and the bundle have: the bundle's image is
// found by -loadNibNamed:owner:topLevelObjects: on both and by +loadNibFile:externalNameTable:withZone: on 26.7.3
// only (10.14.4 leaves that image empty, which this goes beyond), and the AppKit image wins for the name both
// have, which is the order here. Test: tests/appkit-nib-custom-resource-bundle.m.
- (NSImage *) _imageInNibBundle {
    return [[NSBundle currentNibLoadingBundle] imageForResource: _resourceName];
}

- awakeAfterUsingCoder: (NSCoder *) coder {
    if ([_className isEqualToString: @"NSImage"] && [_catalogName isEqualToString: @"system"]) {
        NSImage *image = [self _systemSymbolImage];
        if (image != nil) {
            [self release];
            return [image retain];
        }
    } else if ([_className isEqualToString: @"NSImage"]) {
        NSImage *image = [NSImage imageNamed: _resourceName];

        if (image == nil)
            image = [self _imageInNibBundle];

        if ([_resourceName hasSuffix: @"Template"])
            [image setTemplate: YES];

        if (image != nil) {
            [self release];
            return [image retain];
        }
    }

    NSLog(@"Could not find image named '%@'", _resourceName);

    return [[NSImage alloc] init];
}

@end
