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

#import <objc/runtime.h>
#import <AppKit/NSApplication.h>
#import <AppKit/NSDisplay.h>
#import "DarlingPortalFileChooser.h"
#import <AppKit/NSOpenPanel.h>
#import <Foundation/NSURL.h>
#import "_NSSavePanelNavigation.h"

@interface NSSavePanel (Private)
- (void) _centerOnScreen;
- (void) _setFilename: (NSString *) filename;
- (NSArray *) _selectedPaths;
- (void) _setAcceptedPaths: (NSArray *) paths;
- (id) resetToDefaultValues;
@end

@implementation NSOpenPanel

// QUIRK: an open panel's title is hidden although the window has one, its prompt is "Open", its message is
// empty and its style mask is 0x8109: titled and resizable with two bits that have no public name. Not
// documented. Evidence: black-box observation of -title, -prompt, -message, -styleMask and
// -titleVisibility of a new open panel on macOS 10.14.4 (tier 2). Test: appkit-panel-default-values.m
- (id) resetToDefaultValues {
    self = [super resetToDefaultValues];
    _filenames = [NSArray new];
    NSString *open = NSLocalizedStringFromTableInBundle(
            @"Open", nil, [NSBundle bundleForClass: [NSOpenPanel class]],
            @"The title of the open panel");
    [self setStyleMask: 0x8109];
    [self setTitleVisibility: NSWindowTitleHidden];
    [self setTitle: open];
    [self setPrompt: open];
    _allowsMultipleSelection = NO;
    _canChooseDirectories = NO;
    _canChooseFiles = YES;
    _resolvesAliases = YES;
    // QUIRK: unlike a save panel, a new open panel does not allow making folders
    // (canCreateDirectories is NO). Not documented. Evidence: black-box observation on macOS
    // 10.14.4 and 26.7.3 (tier 2). Test: appkit-panel-create-directories.m
    _canCreateDirectories = NO;
    objc_setAssociatedObject(self, @selector(canDownloadUbiquitousContents), nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(self, @selector(canResolveUbiquitousConflicts), nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return self;
}

static NSOpenPanel *_newPanel = nil;

+ (void) set_newPanel: (NSOpenPanel *) newPanel {
    _newPanel = newPanel;
}

+ (NSSavePanel *) openPanel {
    if ([[NSDisplay currentDisplay] implementsCustomPanelForClass: self]) {
        _newPanel = [[self alloc]
                initWithContentRect: NSMakeRect(0, 0, 1, 1)
                          styleMask: NSTitledWindowMask | NSResizableWindowMask
                            backing: NSBackingStoreBuffered
                              defer: YES];
    } else {
        [NSBundle loadNibNamed: @"NSOpenPanel" owner: self];
        [_newPanel _installNavigation];
    }
    // The caller gets a panel of its own, which goes away with the autorelease pool unless the caller retains it.
    NSOpenPanel *panel = [_newPanel autorelease];
    _newPanel = nil;
    [panel setReleasedWhenClosed: NO];
    return [panel resetToDefaultValues];
}

- init {
    [self release];
    return [[NSOpenPanel openPanel] retain];
}

- (void) dealloc {
    [_filenames release];
    [super dealloc];
}

- (NSArray *) filenames {
    id ret = nil;
    @synchronized(self) {
        ret = [[_filenames copy] autorelease];
    }
    return ret;
}

- (NSArray *) URLs {
    NSArray *paths = [self filenames];
    NSMutableArray *result = [NSMutableArray arrayWithCapacity: [paths count]];
    int i, count = [paths count];

    for (i = 0; i < count; i++)
        [result addObject: [NSURL fileURLWithPath: [paths objectAtIndex: i]]];

    return result;
}

- (void) _setFilename: (NSString *) filename {
    [self _setAcceptedPaths: [filename length] > 0 ? [NSArray arrayWithObject: filename] : [NSArray array]];
}

- (void) _setAcceptedPaths: (NSArray *) paths {
    if (!_allowsMultipleSelection && [paths count] > 1)
        paths = [NSArray arrayWithObject: [paths firstObject]];
    @synchronized(self) {
        NSArray *copy = [paths copy];
        [_filenames release];
        _filenames = copy;
    }
    [super _setFilename: [paths firstObject]];
}

- (BOOL) _canChooseURL: (NSURL *) url isDirectory: (BOOL) isDirectory {
    BOOL package = isDirectory && [self _packageAtURL: url];
    if (isDirectory && !package)
        return _canChooseDirectories;
    BOOL fileAllowed = _canChooseFiles && [self _fileURLMatchesAllowedTypes: url];
    return package ? (fileAllowed || _canChooseDirectories) : fileAllowed;
}

// What the file list lets the user select: folders can always be entered;
// files need canChooseFiles and a matching allowed type; a package counts as
// a file, or as a folder when folders may be chosen.
- (BOOL) _canSelectURL: (NSURL *) url isDirectory: (BOOL) isDirectory {
    if (isDirectory && ![self _packageAtURL: url])
        return YES;
    return [self _canChooseURL: url isDirectory: isDirectory];
}

// Open accepts only what the panel may choose. With nothing selected, a
// panel that may choose directories accepts the directory it shows.
- (NSArray *) _acceptablePaths {
    NSFileManager *manager = [NSFileManager defaultManager];
    NSArray *selected = [self _selectedPaths];
    NSMutableArray *result = [NSMutableArray array];
    id delegate = [self delegate];
    BOOL checksEnable = [delegate respondsToSelector: @selector(panel:shouldEnableURL:)];
    for (NSString *path in selected) {
        BOOL isDirectory = NO;
        if (![manager fileExistsAtPath: path isDirectory: &isDirectory])
            continue;
        NSURL *url = [NSURL fileURLWithPath: path isDirectory: isDirectory];
        if (![self _canChooseURL: url isDirectory: isDirectory])
            continue;
        if (checksEnable && ![delegate panel: self shouldEnableURL: url])
            continue;
        [result addObject: path];
    }
    if ([selected count] == 0 && _canChooseDirectories &&
        [[self directory] length] > 0) {
        NSString *dir = [self directory];
        NSURL *dirURL = [NSURL fileURLWithPath: dir isDirectory: YES];
        if ([self _canChooseURL: dirURL isDirectory: YES] &&
            (!checksEnable || [delegate panel: self shouldEnableURL: dirURL]))
            [result addObject: dir];
    }
    return result;
}

- (NSInteger) runModalForDirectory: (NSString *) directory
                              file: (NSString *) file
                             types: (NSArray *) types
{
    [self _setFilename: file];
    [self setDirectory: directory];
    [self setAllowedFileTypes: types];
    return [self runModal];
}

- (NSInteger) runModalForTypes: (NSArray *) types {
    [self setAllowedFileTypes: types];
    return [self runModal];
}

- (NSInteger) runModalForDirectory: (NSString *) directory
                              file: (NSString *) file
{
    [self setDirectory: directory];
    [self _setFilename: file];
    return [self runModal];
}

- (NSInteger) runModal {
    NSInteger res;
    if ([[NSDisplay currentDisplay]
                implementsCustomPanelForClass: [self class]]) {
        res = [[NSDisplay currentDisplay] openPanel: self
                               runModalForDirectory: [self directory]
                                               file: [self filename]
                                              types: [self allowedFileTypes]];
    } else if (DarlingPortalRunModal(self, &res)) {
        // The desktop's file chooser ran it.
    } else {
        [[_NSSavePanelNavigation navigationForPanel: self] panelWillShow];
        // Like macOS, show the panel centered rather than at the (screen-clamped) origin saved in its nib.
        [self _centerOnScreen];
        res = [NSApp runModalForWindow: self];
        [self close];
    }
    return res;
}

- (BOOL) allowsMultipleSelection {
    return _allowsMultipleSelection;
}

- (BOOL) canChooseDirectories {
    return _canChooseDirectories;
}

- (BOOL) canChooseFiles {
    return _canChooseFiles;
}

- (BOOL) isAccessoryViewDisclosed {
    return [[_NSSavePanelNavigation navigationForPanel: self] accessoryViewDisclosed];
}

- (void) setAccessoryViewDisclosed: (BOOL) disclosed {
    [[_NSSavePanelNavigation navigationForPanel: self] setAccessoryViewDisclosed: disclosed];
}

- (BOOL) resolvesAliases {
    return _resolvesAliases;
}

- (void) setAllowsMultipleSelection: (BOOL) flag {
    _allowsMultipleSelection = flag;
}

- (void) setCanChooseDirectories: (BOOL) flag {
    _canChooseDirectories = flag;
}

- (void) setCanChooseFiles: (BOOL) flag {
    _canChooseFiles = flag;
}

- (void) setResolvesAliases: (BOOL) value {
    _resolvesAliases = value;
}

#pragma mark -
#pragma mark Sheet methods
- (void) beginSheetForDirectory: (NSString *) path
                           file: (NSString *) name
                          types: (NSArray *) fileTypes
                 modalForWindow: (NSWindow *) docWindow
                  modalDelegate: (id) modalDelegate
                 didEndSelector: (SEL) didEndSelector
                    contextInfo: (void *) contextInfo
{
    id inv = [NSInvocation
            invocationWithMethodSignature:
                    [self methodSignatureForSelector: @selector
                            (_background_beginSheetForDirectory:
                                                           file:types
                                                               :modalForWindow
                                                               :modalDelegate
                                                               :didEndSelector
                                                               :contextInfo:)]];
    [inv setTarget: self];
    [inv setSelector: @selector
            (_background_beginSheetForDirectory:
                                           file:types:modalForWindow
                                               :modalDelegate:didEndSelector
                                               :contextInfo:)];
    [inv setArgument: &path atIndex: 2];
    [inv setArgument: &name atIndex: 3];
    [inv setArgument: &fileTypes atIndex: 4];
    [inv setArgument: &docWindow atIndex: 5];
    [inv setArgument: &modalDelegate atIndex: 6];
    [inv setArgument: &didEndSelector atIndex: 7];
    [inv setArgument: &contextInfo atIndex: 8];
    [inv retainArguments];
    [inv performSelectorInBackground: @selector(invoke) withObject: nil];
}

- (void) _background_beginSheetForDirectory: (NSString *) path
                                       file: (NSString *) name
                                      types: (NSArray *) fileTypes
                             modalForWindow: (NSWindow *) docWindow
                              modalDelegate: (id) modalDelegate
                             didEndSelector: (SEL) didEndSelector
                                contextInfo: (void *) contextInfo
{
    id pool = [NSAutoreleasePool new];
    int ret = [self runModalForDirectory: path file: name types: fileTypes];

    id inv = [NSInvocation
            invocationWithMethodSignature:
                    [self methodSignatureForSelector: @selector
                            (_selector_savePanelDidEnd:
                                            returnCode:contextInfo:)]];

    [inv setTarget: modalDelegate];
    [inv setSelector: didEndSelector];
    [inv setArgument: &self atIndex: 2];
    [inv setArgument: &ret atIndex: 3];
    [inv setArgument: &contextInfo atIndex: 4];
    [inv retainArguments];

    [inv performSelectorOnMainThread: @selector(invoke)
                          withObject: nil
                       waitUntilDone: NO];
    [pool release];
}

- (BOOL) canDownloadUbiquitousContents {
    NSNumber *value = objc_getAssociatedObject(self, @selector(canDownloadUbiquitousContents));
    return value != nil ? [value boolValue] : YES;
}

- (void) setCanDownloadUbiquitousContents: (BOOL) flag {
    // Only local files are presented.
    objc_setAssociatedObject(self, @selector(canDownloadUbiquitousContents),
            [NSNumber numberWithBool: flag], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

- (BOOL) canResolveUbiquitousConflicts {
    NSNumber *value = objc_getAssociatedObject(self, @selector(canResolveUbiquitousConflicts));
    return value != nil ? [value boolValue] : YES;
}

- (void) setCanResolveUbiquitousConflicts: (BOOL) flag {
    objc_setAssociatedObject(self, @selector(canResolveUbiquitousConflicts),
            [NSNumber numberWithBool: flag], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

- (BOOL) isExpanded {
    return YES;
}

- (void) beginForDirectory: (NSString *) path
                     file: (NSString *) name
                    types: (NSArray *) fileTypes
         modelessDelegate: (id) delegate
           didEndSelector: (SEL) selector
              contextInfo: (void *) contextInfo {
#if __BLOCKS__
    if (path != nil)
        [self setDirectoryURL: [NSURL fileURLWithPath: path isDirectory: YES]];
    [self setNameFieldStringValue: name != nil ? name : @""];
    [self setAllowedFileTypes: fileTypes];
    [self beginWithCompletionHandler: ^(NSModalResponse result) {
        if ([delegate respondsToSelector: selector])
            ((void (*)(id, SEL, NSOpenPanel *, NSInteger, void *)) [delegate methodForSelector: selector])(
                    delegate, selector, self, result, contextInfo);
    }];
#else
    [self beginSheetForDirectory: path file: name types: fileTypes modalForWindow: nil
                   modalDelegate: delegate didEndSelector: selector contextInfo: contextInfo];
#endif
}

@end
