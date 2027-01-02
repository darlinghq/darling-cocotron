#import <AppKit/NSPathCell.h>

#import <AppKit/AppKit.h>
#import <AppKit/NSPathComponentCell.h>
#import <AppKit/NSPathControl.h>
#import <AppKit/NSStringDrawing.h>

#import "AppKit/NSRaise.h"
#include <math.h>

@interface NSPathControl (PathControlDragging)
- (BOOL) _beginPathDragForComponent: (NSPathComponentCell *) component event: (NSEvent *) event;
@end

@implementation NSPathCell

// Keyed only, like -initWithCoder:.
- (void) encodeWithCoder: (NSCoder *) coder {
    [super encodeWithCoder: coder];
    [coder encodeObject: _placeholder forKey: @"NSPlaceholderString"];
    [coder encodeObject: _backgroundColor forKey: @"NSBackgroundColor"];
    [coder encodeObject: _pathComponentCells forKey: @"NSPathComponentCells"];
    [coder encodeInt: (int) _pathStyle forKey: @"NSPathStyle"];
    [coder encodeConditionalObject: _delegate forKey: @"NSDelegate"];
    [coder encodeObject: _allowedTypes forKey: @"NSAllowedTypes"];
    [coder encodeObject: _URL forKey: @"DarlingURL"];
    if (_doubleAction != NULL)
        [coder encodeObject: NSStringFromSelector(_doubleAction) forKey: @"DarlingDoubleAction"];
}

- initWithCoder: (NSCoder *) coder {
    self = [super initWithCoder: coder];
    if (self) {
        if (![coder allowsKeyedCoding]) {
            [NSException raise: NSInvalidArgumentException
                        format: @"%@ can not initWithCoder:%@", [self class],
                                [coder class]];
        }

        // The one key holds either a plain string or an attributed string, whichever the cell had.
        id placeholder = [coder decodeObjectForKey: @"NSPlaceholderString"];

        if ([placeholder isKindOfClass: [NSAttributedString class]])
            [self setPlaceholderAttributedString: placeholder];
        else
            [self setPlaceholderString: placeholder];
        [self setBackgroundColor:
                        [coder decodeObjectForKey: @"NSBackgroundColor"]];
        [self setPathComponentCells:
                        [coder decodeObjectForKey: @"NSPathComponentCells"]];
        [self setPathStyle: [coder decodeIntForKey: @"NSPathStyle"]];
        _delegate = [coder decodeObjectForKey: @"NSDelegate"];
        [self setAllowedTypes: [coder decodeObjectForKey: @"NSAllowedTypes"]];
        // not -setURL:, which would replace the decoded component cells with ones read from disk
        _URL = [[coder decodeObjectForKey: @"DarlingURL"] copy];
        _doubleAction = NSSelectorFromString([coder decodeObjectForKey: @"DarlingDoubleAction"]);
    }

    return self;
}

- (void) dealloc {
    [_URL release];
    [_pathComponentCells release];
    [_clickPathComponentCell release];
    [_backgroundColor release];
    [_allowedTypes release];
    [_placeholder release];
    [super dealloc];
}

- (void) mouseEntered: (NSEvent *) event
            withFrame: (NSRect) frame
               inView: (NSView *) view
{
    NSUnimplementedMethod();
}

- (void) mouseExited: (NSEvent *) event
           withFrame: (NSRect) frame
              inView: (NSView *) view
{
    NSUnimplementedMethod();
}

- (NSArray *) allowedTypes {
    return _allowedTypes;
}

- (void) setAllowedTypes: (NSArray *) value {
    value = [value copy];
    [_allowedTypes release];
    _allowedTypes = value;
}

- (NSPathStyle) pathStyle {
    return _pathStyle;
}

- (void) setPathStyle: (NSPathStyle) style {
    _pathStyle = style;
    [[self controlView] setNeedsDisplay: YES];
}

- objectValue {
    return [self URL];
}

- (void) setObjectValue: (id<NSCopying>) valueX {
    id value = (id) valueX;

    // nil clears the URL, and another class raises NSInternalInconsistencyException (observed on
    // macOS 26.7.3; test: tests/appkit-pathcell-set-object-value.m).
    if (value == nil || [value isKindOfClass: [NSURL class]])
        [self setURL: value];
    else if ([value isKindOfClass: [NSString class]])
        [self setURL: [NSURL fileURLWithPath: value]];
    else
        [NSException raise: NSInternalInconsistencyException
                    format: @"-[%@ %@] only accepts URL's and strings, class=%@",
                            [self class], NSStringFromSelector(_cmd),
                            [value class]];
}

// A cell has one placeholder, a plain string or an attributed string: setting either replaces what was there (a
// nil clears it whichever kind it was), and each getter answers nil while the placeholder is of the other kind.
// Not documented (the documentation only says the attributed string is drawn when it is not nil and the plain one
// with default attributes otherwise). Evidence: black-box observation on macOS 26.7.3 and 10.14.4 (x86_64 and
// i386) (tier 2), probes p765.m and p765b.m of batch 12a in mac-probes/cristim; the archive holds the one object
// under the key NSPlaceholderString.
// Test: appkit-pathcell-nil-placeholder (test_quirk_pathcell_has_one_placeholder)
- (NSAttributedString *) placeholderAttributedString {
    return [_placeholder isKindOfClass: [NSAttributedString class]] ? _placeholder : nil;
}

- (void) setPlaceholderAttributedString: (NSAttributedString *) value {
    value = [value copy];
    [_placeholder release];
    _placeholder = value;
}

- (NSString *) placeholderString {
    return [_placeholder isKindOfClass: [NSString class]] ? _placeholder : nil;
}

// The documented property is optional: nil clears the placeholder, and it is the
// normal value of a cell decoded from an archive that has none.
- (void) setPlaceholderString: (NSString *) string {
    string = [string copy];
    [_placeholder release];
    _placeholder = string;
}

- (NSColor *) backgroundColor {
    return _backgroundColor;
}

- (void) setBackgroundColor: (NSColor *) color {
    color = [color copy];
    [_backgroundColor release];
    _backgroundColor = color;
}

+ (Class) pathComponentCellClass {
    return [NSPathComponentCell class];
}

static CGFloat sanitizedComponentWidth(NSPathComponentCell *cell) {
    CGFloat w = [cell cellSize].width;
    return (isfinite(w) && w > 0) ? w : 0;
}

- (NSRect) rectOfPathComponentCell: (NSPathComponentCell *) cell
                         withFrame: (NSRect) frame
                            inView: (NSView *) view
{
    if (cell == nil)
        return NSZeroRect;

    // In NSPathStylePopUp only the last component cell has a visible rect;
    // preceding cells return NSZeroRect.
    if ([self pathStyle] == NSPathStylePopUp) {
        NSPathComponentCell *last = [_pathComponentCells lastObject];
        if (cell != last)
            return NSZeroRect;
        NSRect rect = frame;
        rect.size.width = sanitizedComponentWidth(last);
        return rect;
    }

    NSRect rect = frame;

    for (NSPathComponentCell *check in _pathComponentCells) {
        rect.size.width = sanitizedComponentWidth(check);

        if (cell == check)
            return rect;

        rect.origin.x += rect.size.width;
    }

    return NSZeroRect;
}

- (NSPathComponentCell *) pathComponentCellAtPoint: (NSPoint) point
                                         withFrame: (NSRect) frame
                                            inView: (NSView *) view
{

    for (NSPathComponentCell *cell in _pathComponentCells) {
        NSRect checkFrame = [self rectOfPathComponentCell: cell
                                                withFrame: frame
                                                   inView: view];

        if (NSMouseInRect(point, checkFrame, [view isFlipped]))
            return cell;
    }

    return nil;
}

- (BOOL) trackMouse: (NSEvent *) event
              inRect: (NSRect) cellFrame
              ofView: (NSView *) controlView
        untilMouseUp: (BOOL) untilMouseUp
{

    NSPoint start = [event locationInWindow];
    BOOL mayDrag = [controlView isKindOfClass: [NSPathControl class]];

    do {
        NSPoint point = [controlView convertPoint: [event locationInWindow]
                                         fromView: nil];

        [_clickPathComponentCell release];
        _clickPathComponentCell =
                [[self pathComponentCellAtPoint: point
                                      withFrame: cellFrame
                                         inView: controlView] retain];

        [controlView setNeedsDisplay: YES];

        event = [[controlView window]
                nextEventMatchingMask: NSLeftMouseUpMask |
                                       NSLeftMouseDraggedMask];
        if (event == nil)
            break;
        // A few points of movement still are a click. One press starts at most one drag.
        if (mayDrag && [event type] == NSLeftMouseDragged && _clickPathComponentCell != nil &&
            hypot([event locationInWindow].x - start.x, [event locationInWindow].y - start.y) >= 4) {
            mayDrag = NO;
            if ([(NSPathControl *) controlView _beginPathDragForComponent: _clickPathComponentCell event: event])
                return NO;
        }

    } while ([event type] != NSLeftMouseUp);

    return (_clickPathComponentCell != nil);
}

- (void) _setClickedPathComponentCell: (NSPathComponentCell *) cell {
    [cell retain];
    [_clickPathComponentCell release];
    _clickPathComponentCell = cell;
}

- (NSPathComponentCell *) clickedPathComponentCell {
    return _clickPathComponentCell;
}

- (NSArray *) pathComponentCells {
    return _pathComponentCells;
}

- (void) setPathComponentCells: (NSArray *) cells {
    cells = [cells retain];
    [_pathComponentCells release];
    _pathComponentCells = cells;

    [_clickPathComponentCell release];
    _clickPathComponentCell = nil;

    [[self controlView] setNeedsDisplay: YES];
}

- (SEL) doubleAction {
    return _doubleAction;
}

- (void) setDoubleAction: (SEL) action {
    _doubleAction = action;
}

- (NSURL *) URL {
    return _URL;
}

- (void) setURL: (NSURL *) url {
    url = [url copy];
    [_URL release];
    _URL = url;

    NSMutableArray *cells = [NSMutableArray array];

    if (url != nil) {
        NSFileManager *fm = [NSFileManager defaultManager];
        NSWorkspace *ws = [NSWorkspace sharedWorkspace];
        BOOL isFileURL = [url isFileURL];
        NSString *host = [url host];
        NSString *path = [url path];
        NSString *scheme = [url scheme];
        Class pcClass = [[self class] pathComponentCellClass];

        NSArray *pathComponents = [path pathComponents];
        NSMutableString *currentPath = [NSMutableString string];

        for (NSString *path in pathComponents) {
            [currentPath appendString: @"/"];
            [currentPath appendString: path];

            NSURL *currentURL =
                    [[[NSURL alloc] initWithScheme: scheme
                                              host: host
                                              path: currentPath] autorelease];
            NSString *title;
            NSImage *image;

            if (isFileURL) {
                title = [fm displayNameAtPath: currentPath];
                image = [ws iconForFile: currentPath];
            } else {
                title = [path stringByReplacingPercentEscapesUsingEncoding:
                                      NSUTF8StringEncoding];
                image = nil;
            }

            NSPathComponentCell *cell =
                    [[[pcClass alloc] initTextCell: @""] autorelease];
            [cell setURL: currentURL];
            [cell setImage: image];
            [cell setStringValue: title];

            [cells addObject: cell];
        }
    }

    [self setPathComponentCells: cells];
}

- delegate {
    return _delegate;
}

- (void) setDelegate: (id) delegate {
    _delegate = delegate;
}

- (void) drawWithFrame: (NSRect) frame inView: (NSView *) view {
    if (_backgroundColor != nil) {
        [_backgroundColor set];
        [NSBezierPath fillRect: frame];
    }

    // Draw them last to first to get the proper overlapping arrows drawing

    NSInteger count = [_pathComponentCells count];
    if (count == 0) {
        NSRect textRect = NSInsetRect(frame, 3, 0);
        NSAttributedString *attributed = [self placeholderAttributedString];
        if (attributed != nil)
            [attributed drawInRect: textRect];
        else {
            NSDictionary *attributes = [NSDictionary dictionaryWithObjectsAndKeys:
                [self font] ?: [NSFont systemFontOfSize: [NSFont systemFontSize]], NSFontAttributeName,
                [NSColor placeholderTextColor], NSForegroundColorAttributeName, nil];
            [[self placeholderString] drawInRect: textRect withAttributes: attributes];
        }
        return;
    }

    while (--count >= 0) {
        NSPathComponentCell *cell = [_pathComponentCells objectAtIndex: count];
        NSRect cellFrame = [self rectOfPathComponentCell: cell
                                               withFrame: frame
                                                  inView: view];
        if (!NSIsEmptyRect(cellFrame))
            [cell drawWithFrame: cellFrame inView: view];
    }
}

@end