#import <AppKit/NSPathControl.h>

#import <AppKit/NSApplication.h>
#import <AppKit/NSControl.h>
#import <AppKit/NSEvent.h>
#import <AppKit/NSImage.h>
#import <AppKit/NSMenu.h>
#import <AppKit/NSMenuItem.h>
#import <AppKit/NSOpenPanel.h>
#import <AppKit/NSPasteboard.h>
#import <AppKit/NSPathComponentCell.h>
#import <AppKit/NSPathControlItem-Private.h>
#import <AppKit/NSWorkspace.h>
#import <objc/runtime.h>

@interface NSPathCell (PathControlSelection)
- (void) _setClickedPathComponentCell: (NSPathComponentCell *) cell;
@end

@implementation NSPathControl

- (void) _registerPathDragTypes {
    [self registerForDraggedTypes: [NSArray arrayWithObjects: NSFilenamesPboardType, NSURLPboardType, nil]];
}

- (instancetype) initWithFrame: (NSRect) frame {
    if ((self = [super initWithFrame: frame]) != nil)
        [self _registerPathDragTypes];
    return self;
}

- (instancetype) initWithCoder: (NSCoder *) coder {
    if ((self = [super initWithCoder: coder]) != nil) {
        [self _registerPathDragTypes];
        if ([coder allowsKeyedCoding]) {
            NS_EXTRA(NSPathControl, self)->_notEditable = [coder containsValueForKey: @"DarlingEditable"]
                    ? ![coder decodeBoolForKey: @"DarlingEditable"] : ![[self cell] isEditable];
        }
    }
    return self;
}

- (void) encodeWithCoder: (NSCoder *) coder {
    [super encodeWithCoder: coder];
    [coder encodeBool: [self isEditable] forKey: @"DarlingEditable"];
}

// Documented as YES by default. It is about dropping and choosing a path, not about editing text, so the cell does not
// have it.
- (BOOL) isEditable {
    return !NS_EXTRA(NSPathControl, self)->_notEditable;
}

- (void) setEditable: (BOOL) editable {
    NS_EXTRA(NSPathControl, self)->_notEditable = !editable;
}

- (NSArray *) allowedTypes {
    return [[self cell] allowedTypes];
}

- (void) setAllowedTypes: (NSArray *) types {
    [[self cell] setAllowedTypes: types];
}

- (NSString *) placeholderString {
    return [[self cell] placeholderString];
}

- (void) setPlaceholderString: (NSString *) string {
    [[self cell] setPlaceholderString: string];
    [self setNeedsDisplay: YES];
}

- (NSAttributedString *) placeholderAttributedString {
    return [[self cell] placeholderAttributedString];
}

- (void) setPlaceholderAttributedString: (NSAttributedString *) string {
    [[self cell] setPlaceholderAttributedString: string];
    [self setNeedsDisplay: YES];
}

- (void) _rememberPathItems: (NSArray *) items forCells: (NSArray *) cells {
    NSArray *copy = [items copy];
    [cells retain];
    [NS_EXTRA(NSPathControl, self)->_pathItems release];
    [NS_EXTRA(NSPathControl, self)->_itemCells release];
    NS_EXTRA(NSPathControl, self)->_pathItems = copy;
    NS_EXTRA(NSPathControl, self)->_itemCells = cells;
}

- (NSArray *) pathItems {
    NSArray *cells = [self pathComponentCells];
    if (NS_EXTRA(NSPathControl, self)->_itemCells != cells || NS_EXTRA(NSPathControl, self)->_pathItems == nil) {
        NSMutableArray *items = [NSMutableArray arrayWithCapacity: [cells count]];
        for (NSPathComponentCell *cell in cells) {
            NSPathControlItem *item = [[[NSPathControlItem alloc] _initWithURL: [cell URL]] autorelease];
            [item setImage: [cell image]];
            [item setAttributedTitle: [cell attributedStringValue]];
            [item _setComponentCell: cell];
            [items addObject: item];
        }
        [self _rememberPathItems: items forCells: cells];
    }
    return NS_EXTRA(NSPathControl, self)->_pathItems;
}

// QUIRK: the URL stays what it was when items are set, and a change of an item shows in the component cell. Not
// documented. Evidence: black-box observation on macOS 26.7.3 and 27.3 (tier 2). Test: test_quirk_path_items in
// tests/appkit-controls-properties.m
- (void) setPathItems: (NSArray *) items {
    NSMutableArray *cells = [NSMutableArray arrayWithCapacity: [items count]];
    Class cellClass = [[[self cell] class] pathComponentCellClass];
    for (NSPathControlItem *item in items) {
        NSPathComponentCell *cell = [[[cellClass alloc] initTextCell: [item title]] autorelease];
        [cell setAttributedStringValue: [item attributedTitle]];
        [cell setImage: [item image]];
        [cell setURL: [item URL]];
        [cell setControlView: self];
        [item _setComponentCell: cell];
        [cells addObject: cell];
    }
    [self setPathComponentCells: cells];
    [self _rememberPathItems: items ?: [NSArray array] forCells: [self pathComponentCells]];
    [self setNeedsDisplay: YES];
}

- (NSPathControlItem *) _itemForComponentCell: (NSPathComponentCell *) cell {
    if (cell == nil)
        return nil;
    NSUInteger index = [[self pathComponentCells] indexOfObjectIdenticalTo: cell];
    return index == NSNotFound ? nil : [[self pathItems] objectAtIndex: index];
}

- (NSPathControlItem *) clickedPathItem {
    return [self _itemForComponentCell: [self clickedPathComponentCell]];
}

// Operated at once: the click that activates the window is delivered to it
// (see -[NSWindow sendEvent:]).
- (BOOL) acceptsFirstMouse: (NSEvent *) event {
    return YES;
}

- (BOOL) isFlipped {
    return YES;
}

- (NSPathStyle) pathStyle; {
    NSPathCell *cell = [self cell];
    return [cell pathStyle];
}

- (void) setPathStyle: (NSPathStyle) style; {
    NSPathCell *cell = [self cell];
    [cell setPathStyle: style];
}

- (NSColor *) backgroundColor; {
    NSPathCell *cell = [self cell];
    return [cell backgroundColor];
}

- (void) setBackgroundColor: (NSColor *) color; {
    NSPathCell *cell = [self cell];
    [cell setBackgroundColor: color];
}

- (NSPathComponentCell *) clickedPathComponentCell {
    NSPathCell *cell = [self cell];
    return [cell clickedPathComponentCell];
}

- (NSArray *) pathComponentCells; {
    NSPathCell *cell = [self cell];
    return [cell pathComponentCells];
}

- (void) setPathComponentCells: (NSArray *) cells; {
    NSPathCell *cell = [self cell];
    [cell setPathComponentCells: cells];
}

- (SEL) doubleAction; {
    NSPathCell *cell = [self cell];
    return [cell doubleAction];
}

- (void) setDoubleAction: (SEL) action; {
    NSPathCell *cell = [self cell];
    [cell setDoubleAction: action];
}

- (NSURL *) URL; {
    NSPathCell *cell = [self cell];
    return [cell URL];
}

- (void) setURL: (NSURL *) url; {
    NSPathCell *cell = [self cell];
    [cell setURL: url];
}

// Apple's SDK declares the delegate property weak, so it is kept as a zeroing
// weak reference in the extra ivars and cannot dangle.
- (id<NSPathControlDelegate>) delegate; {
    return objc_loadWeak(&NS_EXTRA(NSPathControl, self)->_delegate);
}

- (void) setDelegate: (id<NSPathControlDelegate>) delegate; {
    objc_storeWeak(&NS_EXTRA(NSPathControl, self)->_delegate, delegate);
}

- (void) dealloc {
    // A weak slot has to be unregistered before the memory holding it goes.
    if (NS_EXTRA_ALLOCATED(NSPathControl, self)) {
        objc_storeWeak(&NS_EXTRA(NSPathControl, self)->_delegate, nil);
        [NS_EXTRA(NSPathControl, self)->_pathItems release];
        [NS_EXTRA(NSPathControl, self)->_itemCells release];
    }
    NS_EXTRA_FREE(NSPathControl, self);
    [super dealloc];
}

- (void) setDraggingSourceOperationMask: (NSDragOperation) mask forLocal: (BOOL) isLocal {
    if (isLocal) {
        NS_EXTRA(NSPathControl, self)->_localDragOperation = mask;
        NS_EXTRA(NSPathControl, self)->_localDragOperationSet = YES;
    } else {
        NS_EXTRA(NSPathControl, self)->_remoteDragOperation = mask;
        NS_EXTRA(NSPathControl, self)->_remoteDragOperationSet = YES;
    }
}

- (NSDragOperation) draggingSourceOperationMaskForLocal: (BOOL) local {
    if (local && NS_EXTRA(NSPathControl, self)->_localDragOperationSet)
        return NS_EXTRA(NSPathControl, self)->_localDragOperation;
    if (!local && NS_EXTRA(NSPathControl, self)->_remoteDragOperationSet)
        return NS_EXTRA(NSPathControl, self)->_remoteDragOperation;
    // Documented: everything within the application and nothing outside of it
    return local ? NSDragOperationEvery : NSDragOperationNone;
}

- (BOOL) _beginPathDragForComponent: (NSPathComponentCell *) component event: (NSEvent *) event {
    NSURL *url = [component URL];
    if (url == nil)
        return NO;

    NSPasteboard *pasteboard = [NSPasteboard pasteboardWithName: NSPasteboardNameDrag];
    if ([url isFileURL]) {
        [pasteboard declareTypes: [NSArray arrayWithObjects: NSFilenamesPboardType, NSURLPboardType, NSStringPboardType, nil]
                           owner: nil];
        [pasteboard setPropertyList: [NSArray arrayWithObject: [url path]] forType: NSFilenamesPboardType];
        [pasteboard setString: [url path] forType: NSStringPboardType];
    } else {
        [pasteboard declareTypes: [NSArray arrayWithObjects: NSURLPboardType, NSStringPboardType, nil] owner: nil];
        [pasteboard setString: [url absoluteString] forType: NSStringPboardType];
    }
    [url writeToPasteboard: pasteboard];

    id<NSPathControlDelegate> delegate = [self delegate];
    if ([delegate respondsToSelector: @selector(pathControl:shouldDragItem:withPasteboard:)]) {
        if (![delegate pathControl: self shouldDragItem: [self _itemForComponentCell: component] withPasteboard: pasteboard])
            return NO;
    } else if ([delegate respondsToSelector: @selector(pathControl:shouldDragPathComponentCell:withPasteboard:)] &&
               ![delegate pathControl: self shouldDragPathComponentCell: component withPasteboard: pasteboard]) {
        return NO;
    }

    NSImage *image = [component image];
    if (image == nil)
        image = [NSImage imageNamed: NSImageNameMultipleDocuments];
    if (image == nil)
        return NO;

    NSPoint location = [self convertPoint: [event locationInWindow] fromView: nil];
    [self dragImage: image at: location offset: NSZeroSize event: event
         pasteboard: pasteboard source: self slideBack: YES];
    return YES;
}

- (NSURL *) _pathURLFromDrag: (id<NSDraggingInfo>) info {
    NSPasteboard *pasteboard = [info draggingPasteboard];
    NSArray *urls = [pasteboard readObjectsForClasses: [NSArray arrayWithObject: [NSURL class]] options: nil];
    NSURL *url = [urls firstObject];
    if (url == nil) {
        id files = [pasteboard propertyListForType: NSFilenamesPboardType];
        if ([files isKindOfClass: [NSArray class]] && [[files firstObject] isKindOfClass: [NSString class]])
            url = [NSURL fileURLWithPath: [files firstObject]];
    }
    return url;
}

// No list allows everything, an empty one nothing. A type may also be a filename extension.
- (BOOL) _allowsPathURL: (NSURL *) url {
    NSArray *allowed = [self allowedTypes];
    if (url == nil)
        return NO;
    if (allowed == nil)
        return YES;

    NSWorkspace *workspace = [NSWorkspace sharedWorkspace];
    NSString *type = [url isFileURL] ? [workspace typeOfFile: [url path] error: NULL] : @"public.url";
    for (NSString *candidate in allowed) {
        if (type != nil && [workspace type: type conformsToType: candidate])
            return YES;
        if ([[url pathExtension] length] > 0 && [[url pathExtension] caseInsensitiveCompare: candidate] == NSOrderedSame)
            return YES;
    }
    return NO;
}

- (NSDragOperation) draggingEntered: (id<NSDraggingInfo>) info {
    id<NSPathControlDelegate> delegate = [self delegate];
    if ([delegate respondsToSelector: @selector(pathControl:validateDrop:)])
        return [delegate pathControl: self validateDrop: info];
    if (![self isEnabled] || ![self isEditable] || ![self _allowsPathURL: [self _pathURLFromDrag: info]])
        return NSDragOperationNone;
    // The path is only shown, so any operation that the source allows will do.
    NSDragOperation mask = [info draggingSourceOperationMask];
    return (mask & NSDragOperationCopy) ? NSDragOperationCopy
         : (mask & NSDragOperationLink) ? NSDragOperationLink : (mask & NSDragOperationGeneric);
}

- (NSDragOperation) draggingUpdated: (id<NSDraggingInfo>) info {
    return [self draggingEntered: info];
}

// The action follows with no item being clicked.
- (void) _takePathURL: (NSURL *) url {
    [self setURL: url];
    [[self cell] _setClickedPathComponentCell: nil];
    [self sendAction: [self action] to: [self target]];
}

- (BOOL) performDragOperation: (id<NSDraggingInfo>) info {
    NSURL *url = [self _pathURLFromDrag: info];
    id<NSPathControlDelegate> delegate = [self delegate];

    if ([delegate respondsToSelector: @selector(pathControl:acceptDrop:)]) {
        if (![delegate pathControl: self acceptDrop: info])
            return NO;
    } else if (![self isEnabled] || ![self isEditable] || ![self _allowsPathURL: url]) {
        return NO;
    }
    if (url == nil)
        return NO;
    [self _takePathURL: url];
    return YES;
}

- (void) _choosePath: (id) sender {
    NSOpenPanel *panel = [NSOpenPanel openPanel];
    [panel setCanChooseDirectories: YES];
    [panel setAllowedFileTypes: [self allowedTypes]];
    id<NSPathControlDelegate> delegate = [self delegate];
    if ([delegate respondsToSelector: @selector(pathControl:willDisplayOpenPanel:)])
        [delegate pathControl: self willDisplayOpenPanel: panel];
    if ([panel runModal] == NSModalResponseOK)
        [self _takePathURL: [panel URL]];
}

- (void) _selectPathComponent: (NSMenuItem *) item {
    [[self cell] _setClickedPathComponentCell: [item representedObject]];
    [self sendAction: [self action] to: [self target]];
}

- (void) mouseDown: (NSEvent *) event {
    if ([self pathStyle] != NSPathStylePopUp || ![self isEnabled]) {
        [super mouseDown: event];
        return;
    }

    // Documented: a menu of the program's replaces the one made of the path.
    if ([self menu] != nil) {
        [NSMenu popUpContextMenu: [self menu] withEvent: event forView: self];
        return;
    }

    NSMenu *menu = [[[NSMenu alloc] initWithTitle: @""] autorelease];
    for (NSPathComponentCell *cell in [[self pathComponentCells] reverseObjectEnumerator]) {
        NSMenuItem *item = [menu addItemWithTitle: [cell stringValue] action: @selector(_selectPathComponent:)
                                  keyEquivalent: @""];
        [item setTarget: self];
        [item setImage: [cell image]];
        [item setRepresentedObject: cell];
    }
    if ([self isEditable]) {
        NSMenuItem *choose = [NSMenuItem separatorItem];

        if ([menu numberOfItems] > 0)
            [menu addItem: choose];
        choose = [menu addItemWithTitle: NSLocalizedStringFromTableInBundle(@"Choose...", nil,
                                                 [NSBundle bundleForClass: [NSPathControl class]], nil)
                                 action: @selector(_choosePath:) keyEquivalent: @""];
        [choose setTarget: self];
    }
    id<NSPathControlDelegate> delegate = [self delegate];
    if ([delegate respondsToSelector: @selector(pathControl:willPopUpMenu:)])
        [delegate pathControl: self willPopUpMenu: menu];
    [NSMenu popUpContextMenu: menu withEvent: event forView: self];
}

+ (void) initialize; {
    if (self == [NSPathControl class]) {
        [self setCellClass: [NSPathCell class]];
    }
}

@end
