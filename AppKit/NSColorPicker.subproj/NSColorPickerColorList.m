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

// Original - David Young <daver@geeks.org>
#import <AppKit/AppKit.h>
#import <AppKit/NSBrowserCellColorList.h>
#import <AppKit/NSColorPickerColorList.h>

@implementation NSColorPickerColorList

- initWithPickerMask: (NSUInteger) mask
          colorPanel: (NSColorPanel *) colorPanel
{
    NSEnumerator *colorListsEnumerator =
            [[NSColorList availableColorLists] objectEnumerator];
    NSColorList *colorList;

    [super initWithPickerMask: mask colorPanel: colorPanel];
    [colorBrowser setCellClass: [NSBrowserCellColorList class]];

    [colorListPopUp removeAllItems];
    while ((colorList = [colorListsEnumerator nextObject]) != nil)
        [self attachColorList: colorList];

    if (_pickedColorList == nil)
        [self colorListPopUpClicked: colorListPopUp];

    return self;
}

- (void) dealloc {
    [_pickedColorList release];
    [super dealloc];
}

- (void) attachColorList: (NSColorList *) colorList {
    NSArray *items;
    NSUInteger i, count;
    NSString *title;
    NSMenuItem *existing;
    BOOL replacedSelected;

    if (colorList == nil)
        return;

    items = [colorListPopUp itemArray];
    count = [items count];
    for (i = 0; i < count; i++) {
        if ([[items objectAtIndex: i] representedObject] == colorList)
            return;
    }

    title = [colorList name];
    if (title == nil)
        title = @"";

    existing = [title length] > 0 ? [colorListPopUp itemWithTitle: title] : nil;
    if (existing != nil) {
        replacedSelected = ([existing representedObject] == _pickedColorList ||
                [colorListPopUp selectedItem] == existing);
        [existing setRepresentedObject: colorList];
    } else {
        replacedSelected = NO;
        [colorListPopUp addItemWithTitle: title];
        [[colorListPopUp lastItem] setRepresentedObject: colorList];
    }

    if ((_pickedColorList == nil && [colorListPopUp numberOfItems] > 0) ||
            replacedSelected)
        [self colorListPopUpClicked: colorListPopUp];
}

- (void) detachColorList: (NSColorList *) colorList {
    NSArray *items;
    NSUInteger i, count;
    NSInteger matchIdx = -1;
    BOOL wasSelected;
    NSMenuItem *prevItem;

    if (colorList == nil)
        return;

    items = [colorListPopUp itemArray];
    count = [items count];
    for (i = 0; i < count; i++) {
        if ([[items objectAtIndex: i] representedObject] == colorList) {
            matchIdx = (NSInteger) i;
            break;
        }
    }
    if (matchIdx < 0) {
        NSString *name = [colorList name];

        if ([name length] > 0) {
            for (i = 0; i < count; i++) {
                if ([[[items objectAtIndex: i] title] isEqualToString: name]) {
                    matchIdx = (NSInteger) i;
                    break;
                }
            }
        }
    }
    if (matchIdx < 0)
        return;

    prevItem = [colorListPopUp selectedItem];
    wasSelected = (_pickedColorList == colorList) ||
            ([colorListPopUp indexOfSelectedItem] == matchIdx);
    [colorListPopUp removeItemAtIndex: matchIdx];
    if (wasSelected) {
        NSInteger remaining = [colorListPopUp numberOfItems];

        if (remaining > 0) {
            if ([colorListPopUp indexOfSelectedItem] < 0) {
                NSInteger nextIdx = (matchIdx < remaining) ? matchIdx : remaining - 1;

                [colorListPopUp selectItemAtIndex: nextIdx];
            }
            [self colorListPopUpClicked: colorListPopUp];
        } else {
            [_pickedColorList release];
            _pickedColorList = nil;
            [colorBrowser reloadColumn: 0];
        }
    } else if (prevItem != nil) {
        [colorListPopUp selectItem: prevItem];
    }
}

- (void) colorListPopUpClicked: (id) sender {
    NSInteger idx = [sender indexOfSelectedItem];
    NSMenuItem *item = (idx >= 0 && idx < [sender numberOfItems])
            ? [sender itemAtIndex: idx]
            : nil;
    NSColorList *selected = [item representedObject];

    if (selected == nil && item != nil)
        selected = [NSColorList colorListNamed: [item title]];

    if (selected != _pickedColorList) {
        [selected retain];
        [_pickedColorList release];
        _pickedColorList = selected;
    }

    [colorBrowser reloadColumn: 0];
}

- (void) colorListBrowserClicked: (id) sender {
    NSString *key = [[sender selectedCell] stringValue];
    NSColor *color = (key != nil) ? [_pickedColorList colorWithKey: key] : nil;

    if (color != nil)
        [[NSColorPanel sharedColorPanel] setColor: color];
}

- (NSInteger) browser: (NSBrowser *) sender
        numberOfRowsInColumn: (NSInteger) column
{
    return [[_pickedColorList allKeys] count];
}

- (NSImage *) provideNewButtonImage {
    return [NSImage imageNamed: @"NSColorPickerListIcon"];
}

- (void) browser: (NSBrowser *) sender
        willDisplayCell: (id) cell
                  atRow: (NSInteger) row
                 column: (NSInteger) column
{
    [cell setStringValue: [[_pickedColorList allKeys] objectAtIndex: row]];
    [cell setLeaf: YES];
    [cell setLoaded: YES];
    [cell setColor: [_pickedColorList
                            colorWithKey: [[_pickedColorList allKeys]
                                                  objectAtIndex: row]]];
}

- (NSColorPanelMode) currentMode {
    return NSColorListModeColorPanel;
}

- (BOOL) supportsMode: (NSColorPanelMode) mode {
    return mode == NSColorListModeColorPanel;
}

- (void) setMode: (NSColorPanelMode) mode {
}

- (void) setColor: (NSColor *) color {
}

@end
