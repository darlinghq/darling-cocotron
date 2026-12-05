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

// Original - Christopher Lloyd <cjwl@objc.net>
#import <AppKit/NSSecureTextField.h>
#import <AppKit/NSSecureTextFieldCell.h>
#import <AppKit/NSTextFieldCell.h>

@implementation NSSecureTextField

+ (Class) cellClass {
    return [NSSecureTextFieldCell class];
}

- initWithCoder: (NSCoder *) coder {
    self = [super initWithCoder: coder];
    if (self == nil || [[self cell] isKindOfClass: [NSSecureTextFieldCell class]])
        return self;

    NSCell *sourceCell = [self cell];
    NSTextFieldCell *source = [sourceCell isKindOfClass: [NSTextFieldCell class]]
            ? (NSTextFieldCell *) sourceCell
            : nil;
    NSSecureTextFieldCell *secureCell = [[NSSecureTextFieldCell alloc]
            initTextCell: sourceCell != nil ? [sourceCell stringValue] : @""];
    if (source != nil) {
        [secureCell setFont: [source font]];
        [secureCell setAlignment: [source alignment]];
        [secureCell setLineBreakMode: [source lineBreakMode]];
        [secureCell setWraps: [source wraps]];
        [secureCell setEditable: [source isEditable]];
        [secureCell setSelectable: [source isSelectable]];
        [secureCell setBordered: [source isBordered]];
        [secureCell setBezeled: [source isBezeled]];
        [secureCell setDrawsBackground: [source drawsBackground]];
        [secureCell setTextColor: [source textColor]];
        [secureCell setBackgroundColor: [source backgroundColor]];
        [secureCell setBezelStyle: [source bezelStyle]];
        [secureCell setPlaceholderString: [source placeholderString]];
        [secureCell setPlaceholderAttributedString:
                [source placeholderAttributedString]];
    }
    [self setCell: secureCell];
    [secureCell release];
    return self;
}

- (BOOL) echosBullets {
    return [[self cell] echosBullets];
}

- (void) setEchosBullets: (BOOL) yorn {
    return [[self cell] setEchosBullets: yorn];
}

@end
