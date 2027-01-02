// Copyright (C) 2026 Lubos Dolezel
//
// A secure text field keeps the typed text in its value but shows a bullet (U+2022) for every character, in the field
// and in the field editor while editing, and refuses to copy the text out. -echosBullets defaults to YES. A
// secure field decoded from a keyed archive in which its cell is a plain NSTextFieldCell (as nib compilers write it)
// still gets a secure cell. Black-box behavior of macOS 10.14.4 (cell class and -echosBullets of a field loaded
// from such a nib; bullet U+2022 as in the NSSecureTextFieldCell documentation).
// Reading the plain cell of the secure field as a secure cell does not reach the other views decoded along with it:
// decoding a field also decodes its superview and with it the sibling views, and a plain text field among them (a
// label) keeps its plain cell and draws its text. Tested in keyed archives and compiled nibs, where the secure field
// is decoded before or after the label, for NSSecureTextField and for a subclass of it, and with the cell archived
// as a plain, a secure or a subclass cell.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <unistd.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static NSData *render(NSView *view) {
    NSBitmapImageRep *rep = [view bitmapImageRepForCachingDisplayInRect: [view bounds]];
    [view cacheDisplayInRect: [view bounds] toBitmapImageRep: rep];
    return [NSData dataWithBytes: [rep bitmapData] length: [rep bytesPerRow] * [rep pixelsHigh]];
}

// The number of separate groups of columns holding dark pixels, which is the number of glyphs drawn when they do
// not touch.
static int glyphs(NSView *view) {
    NSBitmapImageRep *rep = [view bitmapImageRepForCachingDisplayInRect: [view bounds]];
    [view cacheDisplayInRect: [view bounds] toBitmapImageRep: rep];
    int runs = 0;
    BOOL inRun = NO;
    for (NSInteger x = 3; x < [rep pixelsWide] - 3; x++) {
        BOOL dark = NO;
        for (NSInteger y = 3; y < [rep pixelsHigh] - 3; y++) {
            NSColor *c = [[rep colorAtX: x y: y] colorUsingColorSpaceName: NSCalibratedWhiteColorSpace];
            if ([c whiteComponent] < 0.5)
                dark = YES;
        }
        if (dark && !inRun)
            runs++;
        inRun = dark;
    }
    return runs;
}

static NSTextField *plainField(NSString *s) {
    NSTextField *f = [[NSTextField alloc] initWithFrame: NSMakeRect(0, 0, 140, 22)];
    [f setStringValue: s];
    return f;
}

// The keyed archive of root with the class of every cell archived as `from` archived as `to`.
static NSData *renameCellClass(id root, NSString *from, NSString *to) {
    NSData *data = [NSKeyedArchiver archivedDataWithRootObject: root];
    NSMutableDictionary *plist = CFBridgingRelease(CFPropertyListCreateWithData(NULL, (__bridge CFDataRef) data,
                                                                                kCFPropertyListMutableContainers, NULL, NULL));
    for (NSMutableDictionary *o in plist[@"$objects"]) {
        if (![o isKindOfClass: [NSMutableDictionary class]])
            continue;
        if ([o[@"$classname"] isEqual: from]) {
            o[@"$classname"] = to;
            o[@"$classes"] = @[to, @"NSActionCell", @"NSCell", @"NSObject"];
        }
    }
    return CFBridgingRelease(CFPropertyListCreateData(NULL, (__bridge CFPropertyListRef) plist,
                                                      kCFPropertyListBinaryFormat_v1_0, 0, NULL));
}

// An archive of a secure field with its cell written as a plain text field cell.
static NSSecureTextField *fieldFromPlainCellArchive(void) {
    NSSecureTextField *src = [[NSSecureTextField alloc] initWithFrame: NSMakeRect(0, 0, 140, 22)];
    [src setStringValue: @"secret"];
    NSData *data = renameCellClass(src, @"NSSecureTextFieldCell", @"NSTextFieldCell");
    NSKeyedUnarchiver *u = [[NSKeyedUnarchiver alloc] initForReadingWithData: data];
    NSSecureTextField *field = [u decodeObjectForKey: NSKeyedArchiveRootObjectKey];
    [field setStringValue: @"secret"];  // a secure field's text is not part of its archive
    return field;
}

@interface TestSecureField : NSSecureTextField
@end
@implementation TestSecureField
@end

@interface TestSecureCell : NSSecureTextFieldCell
@end
@implementation TestSecureCell
@end

// A cell that cannot be decoded.
@interface TestRaisingCell : NSSecureTextFieldCell
@end
@implementation TestRaisingCell
- (id) initWithCoder: (NSCoder *) coder {
    [NSException raise: NSInvalidArchiveOperationException format: @"TestRaisingCell"];
    return nil;
}
@end

static void checkSecure(NSSecureTextField *secure, const char *what) {
    fprintf(stderr, "-- %s\n", what);
    CHECK([secure isKindOfClass: [NSSecureTextField class]]);
    CHECK([[secure cell] isKindOfClass: [NSSecureTextFieldCell class]]);
    if (![[secure cell] isKindOfClass: [NSSecureTextFieldCell class]])
        return;  // the checks below need a secure cell; a plain one is a failure, not an exception
    CHECK([[secure cell] echosBullets] == YES);
    CHECK([[secure stringValue] isEqualToString: @"secret"]);

    // drawn as six bullets, not as the text, and independent of which characters they hide
    NSData *drawn = render(secure);
    NSTextField *plain = plainField(@"secret");
    CHECK(glyphs(secure) == 6);
    CHECK(![drawn isEqual: render(plain)]);
    [secure setStringValue: @"abc"];
    CHECK(glyphs(secure) == 3);
    [secure setStringValue: @"abcdef"];
    CHECK([render(secure) isEqual: drawn]);
    [secure setStringValue: @"secret"];
    CHECK([[secure stringValue] isEqualToString: @"secret"]);

    // echosBullets off hides the length too
    [[secure cell] setEchosBullets: NO];
    CHECK(![render(secure) isEqual: drawn]);
    [[secure cell] setEchosBullets: YES];

    // while editing, the field editor hides the text and does not hand it out
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 200, 60)
                                                   styleMask: NSWindowStyleMaskTitled backing: NSBackingStoreBuffered defer: NO];
    [[window contentView] addSubview: secure];
    [secure setFrame: NSMakeRect(10, 10, 140, 22)];
    [window makeFirstResponder: secure];
    NSTextView *editor = (NSTextView *) [secure currentEditor];
    CHECK(editor != nil);
    CHECK([[editor string] isEqualToString: @"secret"]);
    [editor setSelectedRange: NSMakeRange(0, 6)];

    NSPasteboard *pb = [NSPasteboard generalPasteboard];
    [pb clearContents];
    [pb setString: @"before" forType: NSPasteboardTypeString];
    [editor copy: nil];
    CHECK([[pb stringForType: NSPasteboardTypeString] isEqualToString: @"before"]);
    [editor cut: nil];
    CHECK([[pb stringForType: NSPasteboardTypeString] isEqualToString: @"before"]);
    CHECK([editor isKindOfClass: NSClassFromString(@"NSSecureTextView")]);

    [editor setString: @"secret"];
    [editor setSelectedRange: NSMakeRange(6, 0)];
    CHECK(glyphs(secure) == 6);
}

@interface AuthoredNibObject : NSObject <NSCoding>
@end
@implementation AuthoredNibObject
- (id) initWithCoder: (NSCoder *) coder { return [self init]; }
- (void) encodeWithCoder: (NSCoder *) coder {}
@end

// A compiled (NIBArchive) nib, authored from the documented layout, whose only top-level object is an
// NSSecureTextField with a plain NSTextFieldCell, as ibtool writes password fields. Nibs are decoded by a
// decoder that is not an NSKeyedUnarchiver.
static void varint(NSMutableData *data, uint32_t value) {
    do {
        uint8_t byte = value & 0x7f;
        value >>= 7;
        if (!value) byte |= 0x80;
        [data appendBytes: &byte length: 1];
    } while (value);
}
static void word(NSMutableData *data, uint32_t value) {
    uint8_t bytes[4] = {value, value >> 8, value >> 16, value >> 24};
    [data appendBytes: bytes length: 4];
}
static void object(NSMutableData *data, uint32_t cls, uint32_t first, uint32_t count) {
    varint(data, cls); varint(data, first); varint(data, count);
}
static void reference(NSMutableData *data, uint32_t key, uint32_t target) {
    varint(data, key);
    uint8_t type = 10; [data appendBytes: &type length: 1]; word(data, target);
}
// A compiled nib from a list of objects, each @[class index, @[@[key, @"ref", object index] or @[key, @"int", n], ...]],
// in the order of the documented layout: the objects, the key names, the values and the class names.
static NSData *nibArchive(NSArray *classNames, NSArray *objectList) {
    NSMutableArray *names = [NSMutableArray array];
    NSMutableData *objects = [NSMutableData data], *values = [NSMutableData data];
    uint32_t valueCount = 0;
    for (NSArray *entry in objectList) {
        object(objects, [entry[0] unsignedIntValue], valueCount, (uint32_t) [entry[1] count]);
        for (NSArray *v in entry[1]) {
            if (![names containsObject: v[0]])
                [names addObject: v[0]];
            uint32_t key = (uint32_t) [names indexOfObject: v[0]];
            if ([v[1] isEqual: @"ref"]) {
                reference(values, key, [v[2] unsignedIntValue]);
            } else {
                varint(values, key); uint8_t type = 2;
                [values appendBytes: &type length: 1]; word(values, [v[2] unsignedIntValue]);
            }
            valueCount++;
        }
    }
    NSMutableData *keys = [NSMutableData data];
    for (NSString *name in names) {
        NSData *bytes = [name dataUsingEncoding: NSUTF8StringEncoding];
        varint(keys, (uint32_t) [bytes length]); [keys appendData: bytes];
    }
    NSMutableData *classes = [NSMutableData data];
    for (NSString *name in classNames) {
        NSData *bytes = [name dataUsingEncoding: NSUTF8StringEncoding];
        varint(classes, (uint32_t) [bytes length] + 1); varint(classes, 0);
        [classes appendData: bytes]; uint8_t zero = 0;
        [classes appendBytes: &zero length: 1];
    }
    NSMutableData *archive = [NSMutableData dataWithBytes: "NIBArchive" length: 10];
    uint32_t objectsAt = 50, keysAt = objectsAt + (uint32_t) [objects length],
             valuesAt = keysAt + (uint32_t) [keys length], classesAt = valuesAt + (uint32_t) [values length];
    word(archive, 1); word(archive, 1);
    word(archive, (uint32_t) [objectList count]); word(archive, objectsAt);
    word(archive, (uint32_t) [names count]); word(archive, keysAt);
    word(archive, valueCount); word(archive, valuesAt);
    word(archive, (uint32_t) [classNames count]); word(archive, classesAt);
    [archive appendData: objects]; [archive appendData: keys];
    [archive appendData: values]; [archive appendData: classes];
    return archive;
}

#define REF(key, target) @[key, @"ref", @(target)]

// The objects every nib below starts with: 0 the root, 1 the object data, 2 File's Owner, 3 and 4 the objects
// and their parents (filled in by the caller), 5 the connections.
static NSMutableArray *nibObjects(NSArray *objectKeys, NSArray *parents) {
    NSMutableArray *keyRefs = [NSMutableArray array], *parentRefs = [NSMutableArray array];
    for (NSNumber *n in objectKeys) [keyRefs addObject: REF(@"UINibEncoderEmptyKey", [n intValue])];
    for (NSNumber *n in parents) [parentRefs addObject: REF(@"UINibEncoderEmptyKey", [n intValue])];
    return [NSMutableArray arrayWithArray: @[
        @[@0, @[REF(@"IB.objectdata", 1)]],
        @[@1, @[REF(@"NSRoot", 2), REF(@"NSObjectsKeys", 3), REF(@"NSObjectsValues", 4),
                REF(@"NSConnections", 5), @[@"NSNextOid", @"int", @17]]],
        @[@0, @[]],
        @[@2, keyRefs],
        @[@2, parentRefs],
        @[@3, @[]]]];
}

// A nib whose only top-level object is an NSSecureTextField with a plain NSTextFieldCell, as ibtool writes
// password fields. Nibs are decoded by a decoder that is not an NSKeyedUnarchiver.
static NSData *secureFieldNib(void) {
    NSMutableArray *objects = nibObjects(@[@6], @[@2]);
    [objects addObject: @[@4, @[REF(@"NSCell", 7)]]];   // 6 the secure text field
    [objects addObject: @[@5, @[]]];                    // 7 its plain cell
    return nibArchive(@[@"AuthoredNibObject", @"NSIBObjectData", @"NSArray", @"NSMutableArray",
                        @"NSSecureTextField", @"NSTextFieldCell"], objects);
}

// A nib whose only top-level object is a view holding a secure text field and a plain text field (6 and 7 are
// the fields, 8 the view). The secure field is the first of the objects, so it is decoded first and decodes its
// superview, the view, and through it the plain field, before it has its own cell.
static NSData *siblingFieldsNib(NSString *fieldClass, NSString *cellClass, BOOL labelFirst) {
    NSMutableArray *objects = nibObjects(@[@6, @7, @8], @[@8, @8, @2]);
    [objects addObject: @[@4, @[REF(@"NSCell", 9), REF(@"NSSuperview", 8)]]];                    // 6
    [objects addObject: @[@7, @[REF(@"NSCell", 10), REF(@"NSSuperview", 8)]]];                  // 7
    [objects addObject: @[@6, @[REF(@"NSSubviews", 11)]]];                                       // 8
    [objects addObject: @[@8, @[]]];                                                             // 9 the secure cell
    [objects addObject: @[@5, @[]]];                                                             // 10 the plain cell
    [objects addObject: @[@2, labelFirst ? @[REF(@"UINibEncoderEmptyKey", 7), REF(@"UINibEncoderEmptyKey", 6)]
                                         : @[REF(@"UINibEncoderEmptyKey", 6), REF(@"UINibEncoderEmptyKey", 7)]]]; // 11
    return nibArchive(@[@"AuthoredNibObject", @"NSIBObjectData", @"NSArray", @"NSMutableArray", fieldClass,
                        @"NSTextFieldCell", @"NSView", @"NSTextField", cellClass], objects);
}

static NSArray *topLevelObjectsOfNib(NSData *data) {
    NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:
            [NSString stringWithFormat: @"secure-field-nib-%d", getpid()]];
    [[NSFileManager defaultManager] createDirectoryAtPath: dir withIntermediateDirectories: YES
                                               attributes: nil error: NULL];
    [data writeToFile: [dir stringByAppendingPathComponent: @"Secure.nib"] atomically: NO];
    NSNib *nib = [[NSNib alloc] initWithNibNamed: @"Secure" bundle: [NSBundle bundleWithPath: dir]];
    [[NSFileManager defaultManager] removeItemAtPath: dir error: NULL];
    NSArray *top = nil;
    BOOL loaded = [nib instantiateNibWithOwner: nil topLevelObjects: &top];
    CHECK(loaded);
    return loaded ? top : nil;
}

static NSSecureTextField *fieldFromCompiledNib(void) {
    NSArray *top = topLevelObjectsOfNib(secureFieldNib());
    CHECK([top count] == 1);
    return [top count] == 1 ? top[0] : nil;
}

// The secure text field and the plain one in the view, which keeps its plain cell: not secure, not drawn as bullets.
static void checkSiblings(NSView *view, Class fieldClass, Class cellClass, const char *what) {
    fprintf(stderr, "-- %s\n", what);
    CHECK([[view subviews] count] == 2);
    NSTextField *plain = nil;
    NSSecureTextField *secure = nil;
    for (NSView *v in [view subviews]) {
        if ([v isKindOfClass: [NSSecureTextField class]]) secure = (NSSecureTextField *) v;
        else if ([v isKindOfClass: [NSTextField class]]) plain = (NSTextField *) v;
    }
    CHECK(secure != nil && [secure isMemberOfClass: fieldClass]);
    CHECK([[secure cell] isMemberOfClass: cellClass]);
    CHECK([[secure cell] respondsToSelector: @selector(echosBullets)] && [[secure cell] echosBullets]);
    CHECK(plain != nil && [plain isMemberOfClass: [NSTextField class]]);
    CHECK([[plain cell] isMemberOfClass: [NSTextFieldCell class]]);
    CHECK(![[plain cell] respondsToSelector: @selector(echosBullets)]);
}

// Decoding a secure field raises while its cell is decoded. The decoder is still used afterwards, and its next plain
// field keeps a plain cell: the cell mapping of the secure field is gone with the exception.
static void checkDecoderAfterRaise(void) {
    fprintf(stderr, "-- keyed archive, a cell that raises while decoded, then a plain field\n");
    NSSecureTextField *bad = [[NSSecureTextField alloc] initWithFrame: NSMakeRect(0, 0, 140, 22)];
    [bad setCell: [[TestRaisingCell alloc] initTextCell: @""]];
    NSMutableData *data = [NSMutableData data];
    NSKeyedArchiver *a = [[NSKeyedArchiver alloc] initForWritingWithMutableData: data];
    [a encodeObject: bad forKey: @"bad"];
    [a encodeObject: plainField(@"Model:") forKey: @"good"];
    [a finishEncoding];
    NSKeyedUnarchiver *u = [[NSKeyedUnarchiver alloc] initForReadingWithData: data];
    BOOL raised = NO;
    @try {
        [u decodeObjectForKey: @"bad"];
    } @catch (NSException *e) {
        raised = [[e reason] isEqualToString: @"TestRaisingCell"];
    }
    CHECK(raised);
    NSTextField *good = [u decodeObjectForKey: @"good"];
    CHECK(good != nil && [good isMemberOfClass: [NSTextField class]]);
    CHECK([[good cell] isMemberOfClass: [NSTextFieldCell class]]);
}

static void checkNibSiblings(NSString *fieldClass, NSString *cellClass, Class expectedCell, BOOL labelFirst,
                             const char *what) {
    NSArray *top = topLevelObjectsOfNib(siblingFieldsNib(fieldClass, cellClass, labelFirst));
    CHECK([top count] == 1);
    if ([top count] == 1)
        checkSiblings(top[0], NSClassFromString(fieldClass), expectedCell, what);
}

// A view holding a labelled pair, archived as a keyed archive. The cell of the secure field is archived under the
// class name `cell` when that is not nil (the archive of a field with a secure cell is renamed). `rootIsField`:
// the archive starts at the secure field, which decodes its superview, the view, with the plain field in it, while
// it has no cell yet. The view has to be archived too: a field does not take its superview along.
static NSView *viewFromKeyedArchive(Class fieldClass, Class cellClass, NSString *cell, BOOL labelFirst,
                                    BOOL rootIsField) {
    NSView *view = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 200, 60)];
    NSSecureTextField *secure = [[fieldClass alloc] initWithFrame: NSMakeRect(0, 0, 140, 22)];
    if (cellClass != [NSSecureTextFieldCell class])
        [secure setCell: [[cellClass alloc] initTextCell: @""]];
    NSTextField *plain = plainField(@"Model:");
    if (labelFirst) { [view addSubview: plain]; [view addSubview: secure]; }
    else { [view addSubview: secure]; [view addSubview: plain]; }
    id root = rootIsField ? (id) @[secure, view] : (id) view;
    NSData *data = cell ? renameCellClass(root, NSStringFromClass(cellClass), cell)
                        : [NSKeyedArchiver archivedDataWithRootObject: root];
    NSKeyedUnarchiver *u = [[NSKeyedUnarchiver alloc] initForReadingWithData: data];
    id decoded = [u decodeObjectForKey: NSKeyedArchiveRootObjectKey];
    return rootIsField ? [(NSView *) decoded[0] superview] : decoded;
}

static void checkKeyedSiblings(Class fieldClass, Class cellClass, NSString *cell, Class expectedCell, BOOL labelFirst,
                               BOOL rootIsField, const char *what) {
    NSView *view = viewFromKeyedArchive(fieldClass, cellClass, cell, labelFirst, rootIsField);
    CHECK(view != nil);
    if (!view)
        return;
    checkSiblings(view, fieldClass, expectedCell, what);
    for (NSView *v in [view subviews]) {
        if ([v isMemberOfClass: [NSTextField class]]) {
            // drawn as its text, as a plain field of the same text is, not as bullets
            [v setFrame: NSMakeRect(0, 0, 140, 22)];
            CHECK([render(v) isEqual: render(plainField(@"Model:"))]);
        }
    }
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];

        NSSecureTextField *secure = [[NSSecureTextField alloc] initWithFrame: NSMakeRect(0, 0, 140, 22)];
        [secure setStringValue: @"secret"];
        checkSecure(secure, "programmatic");

        NSSecureTextField *decoded = fieldFromPlainCellArchive();
        CHECK(decoded != nil);
        checkSecure(decoded, "keyed archive with a plain cell");

        NSSecureTextField *fromNib = fieldFromCompiledNib();
        CHECK([fromNib isKindOfClass: [NSSecureTextField class]]);
        CHECK([[fromNib cell] isKindOfClass: [NSSecureTextFieldCell class]]);
        CHECK([[fromNib cell] respondsToSelector: @selector(echosBullets)] && [[fromNib cell] echosBullets]);

        checkDecoderAfterRaise();

        Class secureCell = [NSSecureTextFieldCell class];
        for (int labelFirst = 0; labelFirst < 2; labelFirst++) {
            const char *order = labelFirst ? "plain field first in the subviews" : "secure field first in the subviews";
            char what[160];
            snprintf(what, sizeof what, "keyed archive, plain cell, from the secure field, %s", order);
            checkKeyedSiblings([NSSecureTextField class], secureCell, @"NSTextFieldCell", secureCell, labelFirst, YES, what);
            snprintf(what, sizeof what, "keyed archive, plain cell, from the view, %s", order);
            checkKeyedSiblings([NSSecureTextField class], secureCell, @"NSTextFieldCell", secureCell, labelFirst, NO, what);
            snprintf(what, sizeof what, "keyed archive, subclass of the field, plain cell, %s", order);
            checkKeyedSiblings([TestSecureField class], secureCell, @"NSTextFieldCell", secureCell, labelFirst, YES, what);
            snprintf(what, sizeof what, "keyed archive, secure cell, %s", order);
            checkKeyedSiblings([NSSecureTextField class], secureCell, nil, secureCell, labelFirst, YES, what);
            snprintf(what, sizeof what, "keyed archive, subclass of the cell, %s", order);
            checkKeyedSiblings([NSSecureTextField class], [TestSecureCell class], nil, [TestSecureCell class], labelFirst, YES, what);

            snprintf(what, sizeof what, "nib, plain cell, %s", order);
            checkNibSiblings(@"NSSecureTextField", @"NSTextFieldCell", secureCell, labelFirst, what);
            snprintf(what, sizeof what, "nib, subclass of the field, plain cell, %s", order);
            checkNibSiblings(@"TestSecureField", @"NSTextFieldCell", secureCell, labelFirst, what);
            snprintf(what, sizeof what, "nib, secure cell, %s", order);
            checkNibSiblings(@"NSSecureTextField", @"NSSecureTextFieldCell", secureCell, labelFirst, what);
            snprintf(what, sizeof what, "nib, subclass of the cell, %s", order);
            checkNibSiblings(@"NSSecureTextField", @"TestSecureCell", [TestSecureCell class], labelFirst, what);
        }
    }
    if (failures)
        printf("FAIL secure-text-field (%d)\n", failures);
    else
        printf("PASS secure-text-field\n");
    return failures != 0;
}
