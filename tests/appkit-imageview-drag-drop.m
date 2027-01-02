// CFLAGS: -framework Foundation -framework AppKit -framework CoreGraphics -framework CoreFoundation
// Copyright (C) 2027 Cristian Magherusan-Stanciu
//
// NSImageView drag-and-drop destination behavior: editable vs non-editable,
// GIF/PNG/TIFF pasteboard data (with GIF preferred over TIFF), file URLs vs
// directories and non-image files, own-drag refusal, preservation of custom
// registeredDraggedTypes, highlight clearing on exit/drop, action dispatch,
// and keyed-archive NSEditable decoding.
// Uses a stub NSDraggingInfo and a uniquely named pasteboard.
// Prints PASS or FAIL lines, then ALL PASSED or FAILED n.
#import <AppKit/AppKit.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

static int failures;

static void expect(BOOL ok, const char *fmt, ...) __attribute__((format(printf, 2, 3)));
static void expect(BOOL ok, const char *fmt, ...) {
    va_list args;
    va_start(args, fmt);
    printf(ok ? "PASS: " : "FAIL: ");
    vprintf(fmt, args);
    printf("\n");
    va_end(args);
    if (!ok)
        failures++;
}

@interface StubDragInfo : NSObject <NSDraggingInfo> {
    NSPasteboard *_pasteboard;
    id _source;
    NSDragOperation _mask;
    NSDraggingFormation _formation;
    BOOL _animates;
    NSInteger _validItems;
}
@property (nonatomic, retain) NSPasteboard *pasteboard;
@property (nonatomic, assign) id source;
@property (nonatomic, assign) NSDragOperation mask;
@end

@implementation StubDragInfo
@synthesize pasteboard = _pasteboard, source = _source, mask = _mask;
@synthesize draggingFormation = _formation, animatesToDestination = _animates, numberOfValidItemsForDrop = _validItems;
- (id) init {
    if ((self = [super init]) != nil)
        _mask = NSDragOperationEvery;
    return self;
}
- (void) dealloc {
    [_pasteboard release];
    [super dealloc];
}
- (NSWindow *) draggingDestinationWindow { return nil; }
- (NSDragOperation) draggingSourceOperationMask { return _mask; }
- (NSPoint) draggingLocation { return NSZeroPoint; }
- (NSPoint) draggedImageLocation { return NSZeroPoint; }
- (NSImage *) draggedImage { return nil; }
- (NSPasteboard *) draggingPasteboard { return _pasteboard; }
- (id) draggingSource { return _source; }
- (NSInteger) draggingSequenceNumber { return 1; }
- (void) slideDraggedImageTo: (NSPoint) point {}
- (NSArray *) namesOfPromisedFilesDroppedAtDestination: (NSURL *) destination { return nil; }
#if __BLOCKS__
- (void) enumerateDraggingItemsWithOptions: (NSDraggingItemEnumerationOptions) options
                                   forView: (NSView *) view
                                   classes: (NSArray *) classes
                             searchOptions: (NSDictionary *) searchOptions
                                usingBlock: (void (^)(NSDraggingItem *, NSInteger, BOOL *)) block {}
#endif
- (NSSpringLoadingHighlight) springLoadingHighlight { return NSSpringLoadingHighlightNone; }
- (void) resetSpringLoading {}
@end

@interface ActionRecorder : NSObject {
    NSInteger _count;
    id _lastSender;
}
@property (nonatomic, readonly) NSInteger count;
@property (nonatomic, readonly) id lastSender;
- (void) imageDropped: (id) sender;
@end

@implementation ActionRecorder
@synthesize count = _count, lastSender = _lastSender;
- (void) imageDropped: (id) sender {
    _count++;
    _lastSender = sender;
}
@end

@interface EditableEncodedImageView : NSImageView
@end

@implementation EditableEncodedImageView
- (void) encodeWithCoder: (NSCoder *) coder {
    [super encodeWithCoder: coder];
    [coder encodeBool: YES forKey: @"NSEditable"];
}
@end

static NSData *makeBitmapData(NSInteger width, NSInteger height, NSBitmapImageFileType type) {
    NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc]
            initWithBitmapDataPlanes: NULL
                          pixelsWide: width
                          pixelsHigh: height
                       bitsPerSample: 8
                     samplesPerPixel: 4
                            hasAlpha: YES
                            isPlanar: NO
                      colorSpaceName: NSDeviceRGBColorSpace
                         bytesPerRow: width * 4
                        bitsPerPixel: 32] autorelease];
    memset([rep bitmapData], 0x80, (size_t) (width * height * 4));
    return [rep representationUsingType: type properties: [NSDictionary dictionary]];
}

static NSData *make2x2GIFData(void) {
    static const unsigned char gif[] = {
        'G','I','F','8','9','a',
        0x02, 0x00, 0x02, 0x00, 0x80, 0x00, 0x00,
        0xFF, 0x00, 0x00, 0x00, 0x00, 0xFF,
        0x2C, 0x00, 0x00, 0x00, 0x00, 0x02, 0x00, 0x02, 0x00, 0x00,
        0x02, 0x02, 0x04, 0x5C, 0x00,
        0x3B
    };
    return [NSData dataWithBytes: gif length: sizeof(gif)];
}

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];

    NSPasteboard *pb = [NSPasteboard pasteboardWithUniqueName];
    NSData *gifData = make2x2GIFData();
    NSData *pngData = makeBitmapData(4, 4, NSBitmapImageFileTypePNG);
    NSData *tiffData = makeBitmapData(6, 6, NSBitmapImageFileTypeTIFF);
    expect([pngData length] > 0 && [tiffData length] > 0 && [gifData length] > 0,
           "generated test PNG, TIFF, and GIF data");

    NSImageView *view = [[[NSImageView alloc] initWithFrame: NSMakeRect(0, 0, 64, 64)] autorelease];
    ActionRecorder *recorder = [[[ActionRecorder alloc] init] autorelease];
    [view setTarget: recorder];
    [view setAction: @selector(imageDropped:)];

    StubDragInfo *info = [[[StubDragInfo alloc] init] autorelease];
    info.pasteboard = pb;

    // 1. Default non-editable view and custom dragged types preservation.
    NSString *customType = @"org.darlinghq.test.custom-image-drop";
    [view registerForDraggedTypes: [NSArray arrayWithObject: customType]];
    expect(![view isEditable], "new NSImageView is not editable by default");
    expect([[view registeredDraggedTypes] containsObject: customType] &&
           ![[view registeredDraggedTypes] containsObject: NSPasteboardTypePNG],
           "non-editable view keeps only app custom dragged types");

    [pb declareTypes: [NSArray arrayWithObject: NSPasteboardTypePNG] owner: nil];
    [pb setData: pngData forType: NSPasteboardTypePNG];
    expect([view draggingEntered: info] == NSDragOperationNone,
           "non-editable view refuses draggingEntered:");
    expect([view draggingUpdated: info] == NSDragOperationNone,
           "non-editable view refuses draggingUpdated:");
    expect(![view performDragOperation: info] && [view image] == nil && recorder.count == 0,
           "non-editable view refuses performDragOperation: without changing image or sending action");

    // 2. Enabling editable adds image types without losing app custom types; disabling preserves custom types.
    [view setEditable: YES];
    NSArray *editableTypes = [view registeredDraggedTypes];
    expect([editableTypes containsObject: customType] &&
           [editableTypes containsObject: @"com.compuserve.gif"] &&
           [editableTypes containsObject: NSPasteboardTypePNG] &&
           [editableTypes containsObject: NSPasteboardTypeTIFF] &&
           [editableTypes containsObject: NSPasteboardTypeFileURL],
           "editable view adds image dragged types while preserving custom type");
    [view setEditable: NO];
    expect([[view registeredDraggedTypes] containsObject: customType] &&
           ![[view registeredDraggedTypes] containsObject: NSPasteboardTypePNG],
           "toggling editable back to NO preserves app custom type");
    [view setEditable: YES];

    // 3. PNG data drop + action dispatch.
    expect([view draggingEntered: info] == NSDragOperationCopy,
           "editable view accepts PNG data in draggingEntered:");
    expect([view draggingUpdated: info] == NSDragOperationCopy,
           "editable view accepts PNG data in draggingUpdated:");
    expect([view prepareForDragOperation: info], "prepareForDragOperation: accepts valid PNG");
    expect([view performDragOperation: info], "performDragOperation: succeeds for PNG");
    expect([view image] != nil && NSEqualSizes([[view image] size], NSMakeSize(4, 4)),
           "PNG drop sets 4x4 image");
    expect(recorder.count == 1 && recorder.lastSender == view,
           "PNG drop sends action to target");

    // 4. TIFF data drop.
    [pb declareTypes: [NSArray arrayWithObject: NSPasteboardTypeTIFF] owner: nil];
    [pb setData: tiffData forType: NSPasteboardTypeTIFF];
    expect([view draggingEntered: info] == NSDragOperationCopy && [view performDragOperation: info],
           "TIFF data drop succeeds");
    expect(NSEqualSizes([[view image] size], NSMakeSize(6, 6)) && recorder.count == 2,
           "TIFF drop sets 6x6 image and sends action");

    // 5. GIF preferred over TIFF when both are on pasteboard.
    [pb declareTypes: [NSArray arrayWithObjects: NSPasteboardTypeTIFF, @"com.compuserve.gif", nil] owner: nil];
    [pb setData: tiffData forType: NSPasteboardTypeTIFF];
    [pb setData: gifData forType: @"com.compuserve.gif"];
    expect([view draggingEntered: info] == NSDragOperationCopy && [view performDragOperation: info],
           "GIF+TIFF pasteboard drop succeeds");
    expect(NSEqualSizes([[view image] size], NSMakeSize(2, 2)) && recorder.count == 3,
           "GIF data is preferred over TIFF (2x2 image loaded)");

    // 6. Highlight cleared on draggingExited:.
    [view setNeedsDisplay: NO];
    expect([view draggingEntered: info] == NSDragOperationCopy && [view needsDisplay],
           "draggingEntered: sets highlight and marks view for display");
    [view setNeedsDisplay: NO];
    [view draggingExited: info];
    expect([view needsDisplay], "draggingExited: clears highlight and marks view for display");
    [view setNeedsDisplay: NO];
    [view draggingExited: info];
    expect(![view needsDisplay], "second draggingExited: does not redraw again once cleared");

    // 7. Own drag refusal.
    info.source = view;
    expect([view draggingEntered: info] == NSDragOperationNone,
           "draggingEntered: refuses own drag");
    expect(![view performDragOperation: info] && recorder.count == 3,
           "performDragOperation: refuses own drag without sending action");
    info.source = nil;

    // 8. File URL vs directory vs non-image file.
    char tmpl[] = "/tmp/appkit-imageview-drop-XXXXXX";
    char *tmpDir = mkdtemp(tmpl);
    expect(tmpDir != NULL, "created temporary directory for file URL tests");
    if (tmpDir != NULL) {
        NSString *dirPath = [NSString stringWithUTF8String: tmpDir];
        NSString *pngPath = [dirPath stringByAppendingPathComponent: @"sample.png"];
        NSString *txtPath = [dirPath stringByAppendingPathComponent: @"notes.txt"];
        [pngData writeToFile: pngPath atomically: YES];
        [@"not an image" writeToFile: txtPath atomically: YES encoding: NSUTF8StringEncoding error: NULL];

        [pb clearContents];
        [pb writeObjects: [NSArray arrayWithObject: [NSURL fileURLWithPath: dirPath]]];
        expect([view draggingEntered: info] == NSDragOperationNone && ![view performDragOperation: info],
               "directory file URL is refused");

        [pb clearContents];
        [pb writeObjects: [NSArray arrayWithObject: [NSURL fileURLWithPath: txtPath]]];
        expect([view draggingEntered: info] == NSDragOperationNone && ![view performDragOperation: info],
               "non-image file URL is refused");

        [pb clearContents];
        [pb writeObjects: [NSArray arrayWithObject: [NSURL fileURLWithPath: pngPath]]];
        expect([view draggingEntered: info] == NSDragOperationCopy && [view performDragOperation: info],
               "valid image file URL drop succeeds");
        expect(NSEqualSizes([[view image] size], NSMakeSize(4, 4)) && recorder.count == 4,
               "valid image file URL updates image and sends action");

        // NSFilenamesPboardType drop (Wayland/X11 file-manager wire path).
        [pb declareTypes: [NSArray arrayWithObject: NSFilenamesPboardType] owner: nil];
        [pb setPropertyList: [NSArray arrayWithObject: pngPath] forType: NSFilenamesPboardType];
        expect([view draggingEntered: info] == NSDragOperationCopy && [view performDragOperation: info],
               "NSFilenamesPboardType drop succeeds");
        expect(recorder.count == 5, "NSFilenamesPboardType drop sends action");

        [[NSFileManager defaultManager] removeItemAtPath: dirPath error: NULL];
    }

    // 8b. Disabled editable view refuses drops and actions.
    [pb clearContents];
    [pb setData: pngData forType: NSPasteboardTypePNG];
    [view setEnabled: NO];
    expect([view draggingEntered: info] == NSDragOperationNone,
           "disabled editable view refuses draggingEntered:");
    expect(![view prepareForDragOperation: info] && ![view performDragOperation: info] && recorder.count == 5,
           "disabled editable view refuses drop and does not send action");
    [view setEnabled: YES];

    // 8c. draggingUpdated: recovers after transient modifier-key mask drop, and accepts NSDragOperationGeneric.
    info.mask = NSDragOperationCopy;
    expect([view draggingEntered: info] == NSDragOperationCopy,
           "draggingEntered: accepts Copy before mask change");
    info.mask = NSDragOperationLink;
    expect([view draggingUpdated: info] == NSDragOperationNone,
           "draggingUpdated: returns None when mask drops Copy/Generic");
    info.mask = NSDragOperationCopy;
    expect([view draggingUpdated: info] == NSDragOperationCopy,
           "draggingUpdated: recovers Copy after mask is restored");
    info.mask = NSDragOperationGeneric;
    expect([view draggingUpdated: info] == NSDragOperationGeneric,
           "draggingUpdated: accepts NSDragOperationGeneric");
    [view draggingExited: info];
    info.mask = NSDragOperationCopy;

    // 9. Keyed archive NSEditable decoding.
    NSImageView *plain = [[[NSImageView alloc] initWithFrame: NSMakeRect(0, 0, 20, 20)] autorelease];
    NSData *plainArchive = [NSKeyedArchiver archivedDataWithRootObject: plain];
    NSImageView *plainDecoded = [NSKeyedUnarchiver unarchiveObjectWithData: plainArchive];
    expect(![plainDecoded isEditable], "plain archived NSImageView decodes non-editable");

    EditableEncodedImageView *ed = [[[EditableEncodedImageView alloc] initWithFrame: NSMakeRect(0, 0, 20, 20)] autorelease];
    NSData *edArchive = [NSKeyedArchiver archivedDataWithRootObject: ed];
    NSKeyedUnarchiver *unarchiver = [[[NSKeyedUnarchiver alloc] initForReadingWithData: edArchive] autorelease];
    [unarchiver setClass: [NSImageView class] forClassName: @"EditableEncodedImageView"];
    NSImageView *edDecoded = [unarchiver decodeObjectForKey: NSKeyedArchiveRootObjectKey];
    [unarchiver finishDecoding];
    expect([edDecoded isEditable] && [[edDecoded registeredDraggedTypes] containsObject: NSPasteboardTypePNG],
           "keyed archive with NSEditable=YES decodes editable with image dragged types");

    [pb releaseGlobally];
    [pool release];

    if (failures == 0) {
        printf("ALL PASSED\n");
        return 0;
    }
    printf("FAILED %d\n", failures);
    return 1;
}
