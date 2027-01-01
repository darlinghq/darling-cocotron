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

#import <AppKit/NSImage.h>
#import <AppKit/NSScrubberItemView.h>
#import <AppKit/NSScrubberLayout.h>
#import <AppKit/NSTextField.h>

@implementation NSScrubberArrangedView

- (BOOL) isSelected {
    return _selected;
}

- (BOOL) isHighlighted {
    return _highlighted;
}

- (void) setSelected: (BOOL) selected {
    if (_selected != selected) {
        _selected = selected;
        [self setNeedsDisplay: YES];
    }
}

- (void) setHighlighted: (BOOL) highlighted {
    if (_highlighted != highlighted) {
        _highlighted = highlighted;
        [self setNeedsDisplay: YES];
    }
}

- (void) applyLayoutAttributes: (NSScrubberLayoutAttributes *) attributes {
    [self setFrame: [attributes frame]];
    [self setAlphaValue: [attributes alpha]];
}

- (instancetype) initWithCoder: (NSCoder *) coder {
    if ((self = [super initWithCoder: coder]) && [coder allowsKeyedCoding]) {
        _selected = [coder decodeBoolForKey: @"NSScrubberSelected"];
        _highlighted = [coder decodeBoolForKey: @"NSScrubberHighlighted"];
    }
    return self;
}

- (void) encodeWithCoder: (NSCoder *) coder {
    [super encodeWithCoder: coder];
    if ([coder allowsKeyedCoding]) {
        [coder encodeBool: _selected forKey: @"NSScrubberSelected"];
        [coder encodeBool: _highlighted forKey: @"NSScrubberHighlighted"];
    }
}

@end

@implementation NSScrubberItemView

- (void) prepareForReuse {
    [self setSelected: NO];
    [self setHighlighted: NO];
}

@end

@implementation NSScrubberTextItemView

- (NSTextField *) textField {
    if (_textField == nil) {
        _textField = [[NSTextField alloc] initWithFrame: [self bounds]];
        [_textField setBordered: NO];
        [_textField setBezeled: NO];
        [_textField setDrawsBackground: NO];
        [_textField setEditable: NO];
        [_textField setSelectable: NO];
        [_textField setAlignment: NSTextAlignmentCenter];
        [_textField setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
        [self addSubview: _textField];
    }
    return _textField;
}

- (NSString *) title {
    return [[self textField] stringValue];
}

- (void) setTitle: (NSString *) title {
    [[self textField] setStringValue: title ?: @""];
}

- (instancetype) initWithCoder: (NSCoder *) coder {
    if ((self = [super initWithCoder: coder]) && [coder allowsKeyedCoding])
        _textField = [[coder decodeObjectForKey: @"NSScrubberTextItemViewField"] retain];
    return self;
}

- (void) encodeWithCoder: (NSCoder *) coder {
    [super encodeWithCoder: coder];
    if ([coder allowsKeyedCoding])
        [coder encodeObject: _textField forKey: @"NSScrubberTextItemViewField"];
}

- (void) dealloc {
    [_textField release];
    [super dealloc];
}

@end

@implementation NSScrubberImageItemView

- (NSImageView *) imageView {
    if (_imageView == nil) {
        _imageView = [[NSImageView alloc] initWithFrame: [self bounds]];
        [_imageView setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
        [self addSubview: _imageView];
    }
    return _imageView;
}

- (NSImage *) image {
    return [[self imageView] image];
}

- (void) setImage: (NSImage *) image {
    image = [image copy];
    [[self imageView] setImage: image];
    [image release];
}

- (NSImageAlignment) imageAlignment {
    return [[self imageView] imageAlignment];
}

- (void) setImageAlignment: (NSImageAlignment) alignment {
    [[self imageView] setImageAlignment: alignment];
}

- (instancetype) initWithCoder: (NSCoder *) coder {
    if ((self = [super initWithCoder: coder]) && [coder allowsKeyedCoding])
        _imageView = [[coder decodeObjectForKey: @"NSScrubberImageView"] retain];
    return self;
}

- (void) encodeWithCoder: (NSCoder *) coder {
    [super encodeWithCoder: coder];
    if ([coder allowsKeyedCoding])
        [coder encodeObject: _imageView forKey: @"NSScrubberImageView"];
}

- (void) dealloc {
    [_imageView release];
    [super dealloc];
}

@end
