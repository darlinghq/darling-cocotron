// CFLAGS: -framework Foundation -framework AppKit -framework CoreGraphics -framework CoreFoundation
// Copyright (C) 2027 Cristian Magherusan-Stanciu
//
// NSImageView cut/copy/paste/delete, allowsCutCopyPaste (including keyed
// archive NSAllowsCutCopyPaste decoding), menu/UI item validation, action
// dispatch, and first-responder behavior.
// Uses a uniquely named pasteboard and private helpers; never touches generalPasteboard.
// Prints PASS or FAIL lines, then ALL PASSED or FAILED n.
#import <AppKit/AppKit.h>
#include <stdarg.h>
#include <stdio.h>
#include <string.h>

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

@interface NSImageView (CutCopyPastePrivate)
- (BOOL) _copyToPasteboard: (NSPasteboard *) pasteboard;
- (BOOL) _pasteFromPasteboard: (NSPasteboard *) pasteboard;
- (BOOL) _cutToPasteboard: (NSPasteboard *) pasteboard;
- (BOOL) _deleteImage;
- (BOOL) _validateAction: (SEL) action pasteboard: (NSPasteboard *) pasteboard;
@end

@interface ActionRecorder : NSObject {
    NSInteger _count;
    id _lastSender;
}
@property (nonatomic, readonly) NSInteger count;
@property (nonatomic, readonly) id lastSender;
- (void) imageChanged: (id) sender;
@end

@implementation ActionRecorder
@synthesize count = _count, lastSender = _lastSender;
- (void) imageChanged: (id) sender {
    _count++;
    _lastSender = sender;
}
@end

static NSImage *makeTestImage(NSInteger w, NSInteger h) {
    NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc]
            initWithBitmapDataPlanes: NULL pixelsWide: w pixelsHigh: h bitsPerSample: 8
                     samplesPerPixel: 4 hasAlpha: YES isPlanar: NO
                      colorSpaceName: NSDeviceRGBColorSpace bytesPerRow: w * 4 bitsPerPixel: 32] autorelease];
    memset([rep bitmapData], 0xA0, (size_t) (w * h * 4));
    NSImage *img = [[[NSImage alloc] initWithSize: NSMakeSize(w, h)] autorelease];
    [img addRepresentation: rep];
    return img;
}

static NSEvent *makeMouse(NSEventType type, NSWindow *win, NSInteger num) {
    return [NSEvent mouseEventWithType: type location: NSMakePoint(20, 20) modifierFlags: 0
                             timestamp: 0 windowNumber: [win windowNumber] context: nil
                           eventNumber: num clickCount: 1 pressure: 1];
}

static NSMenuItem *makeItem(SEL action) {
    return [[[NSMenuItem alloc] initWithTitle: @"Item" action: action keyEquivalent: @""] autorelease];
}

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];

    NSPasteboard *pb = [NSPasteboard pasteboardWithUniqueName];
    NSImage *img4 = makeTestImage(4, 4);
    NSImage *img8 = makeTestImage(8, 8);
    NSData *img8TIFF = [img8 TIFFRepresentation];
    expect([img8TIFF length] > 0, "generated 8x8 test image TIFF data");

    NSImageView *view = [[[NSImageView alloc] initWithFrame: NSMakeRect(0, 0, 64, 64)] autorelease];
    ActionRecorder *rec = [[[ActionRecorder alloc] init] autorelease];
    [view setTarget: rec];
    [view setAction: @selector(imageChanged:)];

    NSMenuItem *copyItem = makeItem(@selector(copy:));
    NSMenuItem *cutItem = makeItem(@selector(cut:));
    NSMenuItem *pasteItem = makeItem(@selector(paste:));
    NSMenuItem *deleteItem = makeItem(@selector(delete:));
    NSMenuItem *otherItem = makeItem(@selector(noop:));

    // 1. Defaults and allowsCutCopyPaste == NO gates.
    expect([view allowsCutCopyPaste], "allowsCutCopyPaste defaults to YES");
    [view setAllowsCutCopyPaste: NO];
    [view setEditable: YES];
    [view setImage: img4];
    [pb clearContents];
    [pb setData: img8TIFF forType: NSPasteboardTypeTIFF];
    expect(![view _copyToPasteboard: pb] && ![view _cutToPasteboard: pb] &&
           ![view _pasteFromPasteboard: pb] && ![view _deleteImage],
           "all cut/copy/paste/delete ops refused when allowsCutCopyPaste is NO");
    expect(![view validateMenuItem: copyItem] && ![view validateMenuItem: cutItem] &&
           ![view validateMenuItem: pasteItem] && ![view validateMenuItem: deleteItem],
           "validateMenuItem: returns NO for all four when allowsCutCopyPaste is NO");
    expect([view validateMenuItem: otherItem], "validateMenuItem: returns YES for unrelated action");
    expect([view image] == img4 && rec.count == 0, "image and action count unchanged when disallowed");

    // 2. allowsCutCopyPaste == YES, non-editable: copy allowed, mutating ops refused.
    [view setAllowsCutCopyPaste: YES];
    [view setEditable: NO];
    expect([view validateMenuItem: copyItem] && ![view validateMenuItem: cutItem] &&
           ![view validateMenuItem: pasteItem] && ![view validateMenuItem: deleteItem],
           "non-editable view with allowsCutCopyPaste validates copy: only");
    expect([view _copyToPasteboard: pb], "non-editable view copies image to pasteboard");
    NSImage *copied = [[[NSImage alloc] initWithData: [pb dataForType: NSPasteboardTypeTIFF]] autorelease];
    expect(copied != nil && NSEqualSizes([copied size], NSMakeSize(4, 4)),
           "copied TIFF data reconstructs 4x4 image");
    expect(![view _pasteFromPasteboard: pb] && ![view _cutToPasteboard: pb] && ![view _deleteImage],
           "non-editable view refuses paste/cut/delete");
    expect(rec.count == 0, "copy and refused ops do not send action");

    // 3. Editable but disabled: copy allowed, mutating ops refused.
    [view setEditable: YES];
    [view setEnabled: NO];
    expect([view validateMenuItem: copyItem] && ![view validateMenuItem: cutItem] &&
           ![view validateMenuItem: pasteItem] && ![view validateMenuItem: deleteItem],
           "disabled editable view validates copy: only");
    expect(![view _pasteFromPasteboard: pb] && ![view _cutToPasteboard: pb] && ![view _deleteImage],
           "disabled editable view refuses paste/cut/delete");
    [view setEnabled: YES];

    // 4. Editable and enabled: paste, cut, delete, validation, and action dispatch.
    [pb clearContents];
    [pb setString: @"plain text" forType: NSPasteboardTypeString];
    expect(![view _validateAction: @selector(paste:) pasteboard: pb] && ![view _pasteFromPasteboard: pb],
           "paste refused and invalid for non-image pasteboard");
    expect(rec.count == 0, "refused paste does not send action");

    [pb clearContents];
    [pb setData: img8TIFF forType: NSPasteboardTypeTIFF];
    expect([view _validateAction: @selector(paste:) pasteboard: pb],
           "paste validates YES when pasteboard has image");
    expect([view _pasteFromPasteboard: pb], "paste succeeds on editable enabled view");
    expect([view image] != nil && NSEqualSizes([[view image] size], NSMakeSize(8, 8)) &&
           rec.count == 1 && rec.lastSender == view,
           "paste updates image to 8x8 and sends action");

    expect([view validateMenuItem: cutItem] && [view validateMenuItem: deleteItem],
           "cut: and delete: validate YES with image present");
    [pb clearContents];
    expect([view _cutToPasteboard: pb], "cut succeeds");
    NSImage *cutImg = [[[NSImage alloc] initWithData: [pb dataForType: NSPasteboardTypeTIFF]] autorelease];
    expect([view image] == nil && cutImg != nil && NSEqualSizes([cutImg size], NSMakeSize(8, 8)) &&
           rec.count == 2,
           "cut copies 8x8 TIFF, clears image, and sends action");

    expect(![view validateMenuItem: copyItem] && ![view validateMenuItem: cutItem] &&
           ![view validateMenuItem: deleteItem],
           "copy/cut/delete validate NO when image is nil");
    expect(![view _copyToPasteboard: pb] && ![view _cutToPasteboard: pb] && ![view _deleteImage] &&
           rec.count == 2,
           "copy/cut/delete refused when image is nil");

    [view setImage: img4];
    expect([view _deleteImage] && [view image] == nil && rec.count == 3,
           "delete clears image and sends action");

    // 4b. Empty NSImage (nil TIFFRepresentation) preserves pasteboard and does not clear image on cut.
    NSImage *emptyImg = [[[NSImage alloc] initWithSize: NSMakeSize(4, 4)] autorelease];
    [view setImage: emptyImg];
    [pb clearContents];
    [pb setData: [img4 TIFFRepresentation] forType: NSPasteboardTypeTIFF];
    expect(![view _copyToPasteboard: pb] && [pb dataForType: NSPasteboardTypeTIFF] != nil,
           "copy with nil TIFFRepresentation fails without clearing pasteboard");
    expect(![view _cutToPasteboard: pb] && [view image] == emptyImg && rec.count == 3,
           "cut with nil TIFFRepresentation fails without clearing image or sending action");

    // 5. First responder behavior and mouseDown: focus.
    [view setEditable: NO];
    expect(![view acceptsFirstResponder] && [view refusesFirstResponder],
           "non-editable view refuses first responder even with allowsCutCopyPaste YES");
    [view setEditable: YES];
    [view setEnabled: NO];
    expect(![view acceptsFirstResponder], "disabled editable view refuses first responder");
    [view setEnabled: YES];
    expect([view acceptsFirstResponder] && ![view refusesFirstResponder],
           "enabled editable view accepts first responder");

    NSWindow *win = [[[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 120, 120)
                                                 styleMask: NSWindowStyleMaskBorderless
                                                   backing: NSBackingStoreBuffered
                                                     defer: NO] autorelease];
    [[win contentView] addSubview: view];
    [view setRefusesFirstResponder: YES];
    expect(![view acceptsFirstResponder] && [view refusesFirstResponder],
           "explicit setRefusesFirstResponder:YES overrides editable enabled state");
    [win makeFirstResponder: nil];
    [NSApp postEvent: makeMouse(NSEventTypeLeftMouseUp, win, 2) atStart: NO];
    [view mouseDown: makeMouse(NSEventTypeLeftMouseDown, win, 1)];
    expect([win firstResponder] != view, "mouseDown: does not steal first responder when refusesFirstResponder YES");
    [view setRefusesFirstResponder: NO];
    [NSApp postEvent: makeMouse(NSEventTypeLeftMouseUp, win, 4) atStart: NO];
    [view mouseDown: makeMouse(NSEventTypeLeftMouseDown, win, 3)];
    expect([win firstResponder] == view, "mouseDown: makes editable enabled view first responder");

    // 6. Plain NSImageView keyed archive round-trip of NSAllowsCutCopyPaste.
    NSImageView *plainYes = [[[NSImageView alloc] initWithFrame: NSMakeRect(0, 0, 20, 20)] autorelease];
    [plainYes setAllowsCutCopyPaste: YES];
    NSImageView *decodedYes = [NSKeyedUnarchiver unarchiveObjectWithData:
                               [NSKeyedArchiver archivedDataWithRootObject: plainYes]];
    expect([decodedYes allowsCutCopyPaste], "plain NSImageView keyed archive preserves allowsCutCopyPaste YES");

    NSImageView *plainNo = [[[NSImageView alloc] initWithFrame: NSMakeRect(0, 0, 20, 20)] autorelease];
    [plainNo setAllowsCutCopyPaste: NO];
    NSImageView *decodedNo = [NSKeyedUnarchiver unarchiveObjectWithData:
                              [NSKeyedArchiver archivedDataWithRootObject: plainNo]];
    expect(![decodedNo allowsCutCopyPaste], "plain NSImageView keyed archive preserves allowsCutCopyPaste NO");

    [pb releaseGlobally];
    [pool release];

    if (failures == 0) {
        printf("ALL PASSED\n");
        return 0;
    }
    printf("FAILED %d\n", failures);
    return 1;
}
