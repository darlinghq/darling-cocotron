/* Copyright (c) 2006-2007 Christopher J. W. Lloyd <cjwl@objc.net>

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
#import <AppKit/NSApplication.h>
#import <AppKit/NSDocument.h>
#import <AppKit/NSNib.h>
#import <AppKit/NSNibLoading.h>
#import <AppKit/NSStoryboard-Private.h>
#import <AppKit/NSWindow.h>
#import <AppKit/NSWindowController.h>

// The controller is its window's next responder, and whatever followed the window follows the controller.
static void addToResponderChain(NSWindowController *self, NSWindow *window) {
    if (window != nil && [window nextResponder] != self) {
        [self setNextResponder: [window nextResponder]];
        [window setNextResponder: self];
    }
}

static void removeFromResponderChain(NSWindowController *self, NSWindow *window) {
    if (window != nil && [window nextResponder] == self) {
        [window setNextResponder: [self nextResponder]];
        [self setNextResponder: nil];
    }
}

@implementation NSWindowController

// As on macOS, a controller with no nib to load counts as loaded from the start.
static BOOL windowLoaded(NSWindowController *self) {
    return self->_window != nil ||
           ([self windowNibName] == nil && NS_EXTRA(NSWindowController, self)->_nibPath == nil);
}

- initWithWindow: (NSWindow *) window {
    _window = [window retain];
    [_window setWindowController: self];
    addToResponderChain(self, _window);
    [_window setReleasedWhenClosed: NO];

    if (_window != nil)
        [[NSNotificationCenter defaultCenter]
                addObserver: self
                   selector: @selector(_windowWillClose:)
                       name: NSWindowWillCloseNotification
                     object: _window];

    _nibName = nil;
    NS_EXTRA(NSWindowController, self)->_nibPath = nil;
    _owner = self;
    _document = nil;
    NS_EXTRA(NSWindowController, self)->_shouldCloseDocument = NO;
    NS_EXTRA(NSWindowController, self)->_shouldCascadeWindows = YES;
    _windowFrameAutosaveName = nil;
    return self;
}

- initWithWindowNibName: (NSString *) nibName {
    return [self initWithWindowNibName: nibName owner: self];
}

- initWithWindowNibName: (NSString *) nibName owner: owner {
    [self initWithWindow: nil];
    _nibName = [nibName copy];
    NS_EXTRA(NSWindowController, self)->_nibPath = nil;
    _owner = owner;
    return self;
}

- initWithWindowNibPath: (NSString *) nibPath owner: owner {
    [self initWithWindow: nil];
    _nibName =
            [[[nibPath lastPathComponent] stringByDeletingPathExtension] copy];
    NS_EXTRA(NSWindowController, self)->_nibPath = [nibPath copy];
    _owner = owner;
    return self;
}

- init {
    return [self initWithWindow: nil];
}

- initWithCoder: (NSCoder *) coder {
#if __BLOCKS__
    id made = _NSStoryboardControllerFromCreator(self, [NSWindowController class], coder);
    if (made != nil)
        return made;
#endif
    self = [super initWithCoder: coder];
    NS_EXTRA(NSWindowController, self)->_storyboard = [[NSStoryboard _instantiatingStoryboard] retain];
    if ([coder allowsKeyedCoding]) {
        // A storyboard window controller archives its window as a template, which decodes as the window itself.
        NSWindow *window = [coder decodeObjectForKey: @"IBWindowTemplate"];
        if (window != nil)
            [self setWindow: window];
        NS_EXTRA(NSWindowController, self)->_storyboardContentViewController =
                [[coder decodeObjectForKey: @"IBWindowTemplateContentViewController"] retain];
    }
    return self;
}

// The content view controller's outlets are connected once the scene nib has loaded, so it is installed after that,
// inside the same load hooks a nib-loaded window gets.
- (void) _installStoryboardContentViewController {
    [self _performWindowLoadCalling: @selector(_setStoryboardContentViewControllerOnWindow)];
}

- (void) _setStoryboardContentViewControllerOnWindow {
    NSViewController *controller = NS_EXTRA(NSWindowController, self)->_storyboardContentViewController;
    NS_EXTRA(NSWindowController, self)->_storyboardContentViewController = nil;
    if (controller != nil)
        [_window setContentViewController: controller];
    [controller release];
}

- (void) dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver: self];
    // The window must not keep a next responder that is gone.
    removeFromResponderChain(self, _window);
    [_window setWindowController: nil];
    [_window release];
    _window = nil;
    [_nibName release];
    [NS_EXTRA(NSWindowController, self)->_nibPath release];
    [_windowFrameAutosaveName release];
    [NS_EXTRA(NSWindowController, self)->_previewRepresentableActivityItems release];
    [NS_EXTRA(NSWindowController, self)->_storyboard release];
    [NS_EXTRA(NSWindowController, self)->_storyboardContentViewController release];
    [_topLevelObjects makeObjectsPerformSelector: @selector(release)];
    [_topLevelObjects release];
    NS_EXTRA_FREE(NSWindowController, self);
    [super dealloc];
}

- (NSStoryboard *) storyboard {
    return NS_EXTRA(NSWindowController, self)->_storyboard;
}

// Takes a selector, not a block: the ppc slice is built by GCC, which has no Blocks.
- (void) _performWindowLoadCalling: (SEL) load {
    NS_EXTRA(NSWindowController, self)->_loadingWindowLifecycle = YES;
    @try {
        [self windowWillLoad];
        [_document windowControllerWillLoadNib: self];
        [self performSelector: load];
        [self windowDidLoad];
        [_document windowControllerDidLoadNib: self];
    } @finally {
        NS_EXTRA(NSWindowController, self)->_loadingWindowLifecycle = NO;
    }
}

- (NSWindow *) window {
    if (!windowLoaded(self) && !NS_EXTRA(NSWindowController, self)->_loadingWindowLifecycle &&
            !NS_EXTRA(NSWindowController, self)->_loadingWindowNib) {
        [self _performWindowLoadCalling: @selector(loadWindow)];
    }

    return _window;
}

- (void) setWindow: (NSWindow *) window {
    NSNotificationCenter *center = [NSNotificationCenter defaultCenter];

    if (_window)
        [center removeObserver: self
                          name: NSWindowWillCloseNotification
                        object: _window];

    window = [window retain];

    removeFromResponderChain(self, _window);
    [_window setWindowController: nil];
    [_window release];

    _window = window;

    [_window setWindowController: self];
    addToResponderChain(self, _window);
    [_window setReleasedWhenClosed: NO];

    if (_window)
        [center addObserver: self
                   selector: @selector(_windowWillClose:)
                       name: NSWindowWillCloseNotification
                     object: _window];
}

- (NSViewController *) contentViewController {
    return [[self window] contentViewController];
}

- (void) setContentViewController: (NSViewController *) controller {
    [[self window] setContentViewController: controller];
}

// The controller keeps its window when it closes: -window, -close and
// -showWindow: go on using the same window, which is not released when closed.
- (void) _windowWillClose: (NSNotification *) note {
    if (_document) {
        [[self retain] autorelease];

        if ([self shouldCloseDocument] ||
            [[_document windowControllers] count] == 1)
            [_document close];
        else {
            [_document removeWindowController: self];
        }
    }
}

- (BOOL) isWindowLoaded {
    return windowLoaded(self);
}

- (void) loadWindow {
    if (NS_EXTRA(NSWindowController, self)->_loadingWindowNib)
        return;
    NS_EXTRA(NSWindowController, self)->_loadingWindowNib = YES;
    @try {
    if (![self isWindowLoaded]) {
        static NSPoint cascadeTopLeftSavedPoint = {0.0, 0.0};
        NSString *path = [self windowNibPath];
        NSDictionary *nameTable;

        // A previous attempt may have decoded objects without installing a
        // window. Balance both the NIB's ownership and the array's ownership
        // before replacing the attempt's storage, just as dealloc does.
        NSArray *previousObjects = _topLevelObjects;
        _topLevelObjects = nil;
        [previousObjects makeObjectsPerformSelector: @selector(release)];
        [previousObjects release];
        _topLevelObjects = [[NSMutableArray alloc] init];
        nameTable = [NSDictionary
                dictionaryWithObjectsAndKeys: _owner, NSNibOwner,
                                              _topLevelObjects,
                                              NSNibTopLevelObjects, nil];

        if (![NSBundle loadNibFile: path
                    externalNameTable: nameTable
                             withZone: NULL]) {
            NSLog(@"%s: unable to load nib from file '%@'", __PRETTY_FUNCTION__,
                  path);
        }

        [self synchronizeWindowTitleWithDocumentName];

        if (NS_EXTRA(NSWindowController, self)->_shouldCascadeWindows)
            cascadeTopLeftSavedPoint =
                    [_window cascadeTopLeftFromPoint: cascadeTopLeftSavedPoint];
    }
    } @finally {
        NS_EXTRA(NSWindowController, self)->_loadingWindowNib = NO;
    }
}

- (void) windowWillLoad {
    // do nothing
}

- (void) windowDidLoad {
    // do nothing
}

// Presented is a window controller whose content view controller another one presents; any other window stays as it is.
- (void) dismissController: (id) sender {
    [[_window contentViewController] dismissController: sender];
}

- (NSArray *) previewRepresentableActivityItems {
    NSArray *items = NS_EXTRA(NSWindowController, self)->_previewRepresentableActivityItems;
    if (items == nil && [[self document] respondsToSelector: _cmd])
        items = [[self document] previewRepresentableActivityItems];
    return items;
}

- (void) setPreviewRepresentableActivityItems: (NSArray *) items {
    NSArray *copy = [items copy];
    [NS_EXTRA(NSWindowController, self)->_previewRepresentableActivityItems release];
    NS_EXTRA(NSWindowController, self)->_previewRepresentableActivityItems = copy;
}

- (void) showWindow: sender {
    [[self window] makeKeyAndOrderFront: sender];
}

- (void) setDocument: (id) document {
    _document = document;
}

- (id) document {
    return _document;
}

- (void) setDocumentEdited: (BOOL) flag {
    [_window setDocumentEdited: flag];
}

- (void) close {
    [_window close];
}

- (BOOL) shouldCloseDocument {
    return NS_EXTRA(NSWindowController, self)->_shouldCloseDocument;
}

- (void) setShouldCloseDocument: (BOOL) flag {
    NS_EXTRA(NSWindowController, self)->_shouldCloseDocument = flag;
}

- owner {
    return _owner;
}

- (NSString *) windowNibName {
    return _nibName;
}

- (NSString *) windowNibPath {
    if (NS_EXTRA(NSWindowController, self)->_nibPath != nil)
        return NS_EXTRA(NSWindowController, self)->_nibPath;
    else {
        NSString *name = [self windowNibName];
        NSBundle *bundle = [NSBundle bundleForClass: [_owner class]];
        NSString *path = [bundle pathForResource: name ofType: @"nib"];

        if (path == nil)
            path = [[NSBundle mainBundle] pathForResource: name ofType: @"nib"];

        return path;
    }
}

- (void) setShouldCascadeWindows: (BOOL) flag {
    NS_EXTRA(NSWindowController, self)->_shouldCascadeWindows = flag;
}

- (BOOL) shouldCascadeWindows {
    return NS_EXTRA(NSWindowController, self)->_shouldCascadeWindows;
}

- (void) setWindowFrameAutosaveName: (NSString *) name {
    name = [name copy];
    [_windowFrameAutosaveName release];
    _windowFrameAutosaveName = name;
}

- (NSString *) windowFrameAutosaveName {
    return _windowFrameAutosaveName;
}

- (void) synchronizeWindowTitleWithDocumentName {
    if (_document != nil && _window != nil) {
        NSString *displayName = [_document displayName];
        NSString *title = [self windowTitleForDocumentDisplayName: displayName];
        NSString *path = [_document fileName];

        [_window setTitle: title];
    }
}

- (NSString *) windowTitleForDocumentDisplayName: (NSString *) displayName {
    return displayName;
}

- (void) prepareForSegue: (NSStoryboardSegue *) segue sender: (id) sender {
}

// The segue templates of a storyboard are not loaded, so there is never a segue to perform. A controller without a
// matching segue returns without raising on macOS 10.14.4 and 26.7.3, whether or not it came from a storyboard.
- (void) performSegueWithIdentifier: (NSStoryboardSegueIdentifier) identifier sender: (id) sender {
}

- (BOOL) shouldPerformSegueWithIdentifier: (NSStoryboardSegueIdentifier) identifier sender: (id) sender {
    return YES;
}

@end
