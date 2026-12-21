/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * Unarchiving objects of nibs written by Mac OS X 10.2 to 10.4 (typedstream
 * archives): a progress indicator (version 41 of NSView, version 220 of
 * NSProgressIndicator) whose draw matrix is an NSPSMatrix object (version 17:
 * twelve floats and three flag bytes), a drawer (version 1) and a view template
 * that stands for a view of an application class.
 *
 * The archive is built here, byte by byte, by a small typedstream writer: the
 * layout of the NSView and NSProgressIndicator parts is the one the existing
 * decoders in AppKit read (see appkit-nonkeyed-controls). Observed on Mac OS X
 * 10.14.4 with public runtime calls: NSPSMatrix is a class (it is realized when
 * an archive names it), its version is 17 and its superclass is NSObject; an
 * archive that names a class the process does not have makes NSUnarchiver
 * raise NSArchiverArchiveInconsistency, "*** class error for '<name>': class
 * not loaded".
 *
 * Usage: appkit-typedstream-legacy-nib-objects
 */
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <string.h>

static int failures;

static void expect(BOOL ok, const char *what)
{
    if (!ok) {
        fprintf(stderr, "FAIL: %s\n", what);
        failures++;
    }
}

// A big-endian typedstream writer. Strings (type encodings and class names)
// and objects/classes have their own label tables, as in the format: a label
// is referenced as an integer biased by -110.
typedef struct {
    unsigned char buf[4096];
    size_t len;
    const char *strings[64];
    int nstrings;
    const char *objects[64]; // the class name that holds each slot, objects have NULL
    int nobjects;
} Writer;

static void wbyte(Writer *w, int b)
{
    w->buf[w->len++] = (unsigned char) b;
}

static void wint(Writer *w, int v)
{
    if (v >= -110 && v <= 127) {
        wbyte(w, v);
    } else if (v >= -32768 && v <= 32767) {
        wbyte(w, 0x81);
        wbyte(w, (v >> 8) & 0xff);
        wbyte(w, v & 0xff);
    } else {
        wbyte(w, 0x82);
        wbyte(w, (v >> 24) & 0xff);
        wbyte(w, (v >> 16) & 0xff);
        wbyte(w, (v >> 8) & 0xff);
        wbyte(w, v & 0xff);
    }
}

// An atom: a type encoding or a class name.
static void watom(Writer *w, const char *s)
{
    for (int i = 0; i < w->nstrings; i++) {
        if (strcmp(w->strings[i], s) == 0) {
            wint(w, i - 110);
            return;
        }
    }
    wbyte(w, 0x84);
    wint(w, (int) strlen(s));
    memcpy(w->buf + w->len, s, strlen(s));
    w->len += strlen(s);
    w->strings[w->nstrings++] = s;
}

static void wnil(Writer *w)
{
    wbyte(w, 0x85);
}

static void wend(Writer *w)
{
    wbyte(w, 0x86);
}

// A float value: the archive writes whole numbers as integers.
static void wfloat(Writer *w, float f)
{
    if (f == (float) (int) f) {
        wint(w, (int) f);
    } else {
        union { float f; unsigned int u; } c = { f };
        wbyte(w, 0x83);
        for (int shift = 24; shift >= 0; shift -= 8) {
            wbyte(w, (c.u >> shift) & 0xff);
        }
    }
}

static void wdouble(Writer *w, double d)
{
    if (d == (double) (int) d) {
        wint(w, (int) d);
    } else {
        union { double d; unsigned long long u; } c = { d };
        wbyte(w, 0x83);
        for (int shift = 56; shift >= 0; shift -= 8) {
            wbyte(w, (int) ((c.u >> shift) & 0xff));
        }
    }
}

// The start of an object of the given class chain (names and versions,
// subclass first; the last one has no archived superclass). The object takes
// a label before its classes do; a class takes one when it is first written.
static void wobject(Writer *w, const char *const *names, const int *versions, int n)
{
    wbyte(w, 0x84);
    w->objects[w->nobjects++] = NULL;
    for (int i = 0; i < n; i++) {
        int known = -1;

        for (int j = 0; j < w->nobjects; j++) {
            if (w->objects[j] != NULL && strcmp(w->objects[j], names[i]) == 0) {
                known = j;
            }
        }
        if (known >= 0) {
            wint(w, known - 110);
            return;
        }
        wbyte(w, 0x84);
        w->objects[w->nobjects++] = names[i];
        watom(w, names[i]);
        wint(w, versions[i]);
    }
    wnil(w);
}

static NSData *progressIndicatorArchive(const char *matrixClassName, BOOL withMatrix)
{
    static Writer w;
    static const char *const piChain[] = { "NSProgressIndicator", "NSView", "NSResponder", "NSObject" };
    static const int piVersions[] = { 220, 41, 0, 0 };
    static const int matrixVersions[] = { 17, 0 };
    const char *matrixNames[2] = { matrixClassName, "NSObject" };

    memset(&w, 0, sizeof(w));
    wbyte(&w, 4);
    wbyte(&w, 11);
    memcpy(w.buf + w.len, "typedstream", 11);
    w.len += 11;
    wint(&w, 1000);

    watom(&w, "@");
    wobject(&w, piChain, piVersions, 4);

    // NSResponder: the next responder.
    watom(&w, "@");
    wnil(&w);

    // NSView: the view flags, then subviews, draw matrix, frame matrix and
    // dragged types, the frame and bounds, the superview, window, next key view
    // and one more object.
    watom(&w, "i");
    wint(&w, 0x61000000);
    watom(&w, "@@@@ffffffff");
    wnil(&w);
    if (withMatrix) {
        wobject(&w, matrixNames, matrixVersions, 2);
        watom(&w, "[12f]");
        static const float identity[12] = { 1, 0, 0, 1, 0, 0, 0, 0, 1, 1, 1, 0 };
        for (int i = 0; i < 12; i++) {
            wfloat(&w, identity[i]);
        }
        watom(&w, "c");
        wint(&w, 1);
        watom(&w, "c");
        wint(&w, 0);
        watom(&w, "c");
        wint(&w, 0);
        wend(&w);
    } else {
        wnil(&w);
    }
    wnil(&w);
    wnil(&w);
    wfloat(&w, 359);
    wfloat(&w, 21);
    wfloat(&w, 100.5f);
    wfloat(&w, 12);
    wfloat(&w, 0);
    wfloat(&w, 0);
    wfloat(&w, 100.5f);
    wfloat(&w, 12);
    for (int i = 0; i < 4; i++) {
        watom(&w, "@");
        wnil(&w);
    }

    // NSProgressIndicator (version 220): bezeled, indeterminate, minimum,
    // maximum (doubles) and a byte with the control size in bits 2-3.
    watom(&w, "ccddc");
    wint(&w, 0);
    wint(&w, 0);
    wdouble(&w, 0);
    wdouble(&w, 100);
    wint(&w, 4);
    wend(&w);

    return [NSData dataWithBytes: w.buf length: w.len];
}

// A view template is a placeholder: unarchiving it gives the view of the class
// it names, which the unarchiver owns once. A view that is released early or
// leaked is seen by the deallocation count of the class.
static int trackedDeallocs;

@interface TrackedTemplateView : NSView
@end

@implementation TrackedTemplateView
- (void) dealloc
{
    trackedDeallocs++;
    [super dealloc];
}
@end

static void wstring(Writer *w, const char *s)
{
    static const char *const chain[] = { "NSString", "NSObject" };
    static const int versions[] = { 1, 0 };

    wobject(w, chain, versions, 2);
    watom(w, "+");
    wint(w, (int) strlen(s));
    memcpy(w->buf + w->len, s, strlen(s));
    w->len += strlen(s);
    wend(w);
}

static NSData *viewTemplateArchive(void)
{
    static Writer w;
    static const char *const chain[] = { "NSViewTemplate", "NSView", "NSResponder", "NSObject" };
    static const int versions[] = { 46, 41, 0, 0 };

    memset(&w, 0, sizeof(w));
    wbyte(&w, 4);
    wbyte(&w, 11);
    memcpy(w.buf + w.len, "typedstream", 11);
    w.len += 11;
    wint(&w, 1000);

    watom(&w, "@");
    wobject(&w, chain, versions, 4);
    watom(&w, "@");
    wnil(&w);
    watom(&w, "i");
    wint(&w, 0);
    watom(&w, "@@@@ffffffff");
    wnil(&w);
    wnil(&w);
    wnil(&w);
    wnil(&w);
    for (int i = 0; i < 4; i++) {
        wfloat(&w, i == 2 ? 80 : (i == 3 ? 24 : 5));
    }
    for (int i = 0; i < 4; i++) {
        wfloat(&w, i == 2 ? 80 : (i == 3 ? 24 : 0));
    }
    for (int i = 0; i < 4; i++) {
        watom(&w, "@");
        wnil(&w);
    }
    // NSViewTemplate: the name of the class of the real view.
    watom(&w, "@");
    wstring(&w, "TrackedTemplateView");
    wend(&w);

    return [NSData dataWithBytes: w.buf length: w.len];
}

static NSData *drawerArchive(void)
{
    static Writer w;
    static const char *const chain[] = { "NSDrawer", "NSResponder", "NSObject" };
    static const int versions[] = { 1, 0, 0 };

    memset(&w, 0, sizeof(w));
    wbyte(&w, 4);
    wbyte(&w, 11);
    memcpy(w.buf + w.len, "typedstream", 11);
    w.len += 11;
    wint(&w, 1000);

    watom(&w, "@");
    wobject(&w, chain, versions, 3);

    // NSResponder: the next responder.
    watom(&w, "@");
    wnil(&w);

    // NSDrawer: content, minimum and maximum content sizes; the preferred edge
    // and a state, the leading and trailing offsets; three objects.
    watom(&w, "ff");
    wfloat(&w, 434);
    wfloat(&w, 100);
    watom(&w, "ff");
    wfloat(&w, 50);
    wfloat(&w, 60);
    watom(&w, "ff");
    wfloat(&w, 100);
    wfloat(&w, 600);
    watom(&w, "IIff");
    wint(&w, 1);
    wint(&w, 0);
    wfloat(&w, 15);
    wfloat(&w, 7);
    for (int i = 0; i < 3; i++) {
        watom(&w, "@");
        wnil(&w);
    }
    wend(&w);

    return [NSData dataWithBytes: w.buf length: w.len];
}

int main(void)
{
    {
        NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
        [NSApplication sharedApplication];

        // The class the archive names exists, with the archived version.
        Class matrix = NSClassFromString(@"NSPSMatrix");
        expect(matrix != Nil, "NSPSMatrix is a class");
        expect([matrix version] == 17, "NSPSMatrix has version 17");
        expect([matrix superclass] == [NSObject class], "NSPSMatrix derives from NSObject");

        // A progress indicator whose draw matrix is archived decodes, and the
        // values around the matrix land where the archive put them.
        NSProgressIndicator *indicator = [NSUnarchiver unarchiveObjectWithData: progressIndicatorArchive("NSPSMatrix", YES)];
        expect([indicator isKindOfClass: [NSProgressIndicator class]], "archived progress indicator decodes");
        expect(NSEqualRects([indicator frame], NSMakeRect(359, 21, 100.5, 12)), "frame after the draw matrix");
        expect(NSEqualRects([indicator bounds], NSMakeRect(0, 0, 100.5, 12)), "bounds after the draw matrix");
        expect([indicator minValue] == 0 && [indicator maxValue] == 100, "range after the draw matrix");
        expect(![indicator isIndeterminate], "indeterminate flag after the draw matrix");
        expect([indicator controlSize] == NSSmallControlSize, "control size after the draw matrix");

        // Without the matrix (the matrix slot nil) the same values decode.
        indicator = [NSUnarchiver unarchiveObjectWithData: progressIndicatorArchive("NSPSMatrix", NO)];
        expect(NSEqualRects([indicator frame], NSMakeRect(359, 21, 100.5, 12)), "frame without a draw matrix");

        // An archive that names a class the process does not have raises the
        // archive error of NSUnarchiver, naming the class.
        BOOL raised = NO;
        NSString *name = nil, *reason = nil;
        @try {
            [NSUnarchiver unarchiveObjectWithData: progressIndicatorArchive("NSNoSuchMatrixClassForTest", YES)];
        } @catch (NSException *e) {
            raised = YES;
            name = [e name];
            reason = [e reason];
        }
        expect(raised, "an archive naming a missing class raises");
        expect([name isEqualToString: @"NSArchiverArchiveInconsistency"], "the exception is NSArchiverArchiveInconsistency");
        expect([reason isEqualToString: @"*** class error for 'NSNoSuchMatrixClassForTest': class not loaded"],
               "the reason names the missing class");

        // A drawer archived by an old nib decodes with its sizes, edge and
        // offsets, and the object slots after them.
        NSDrawer *drawer = [NSUnarchiver unarchiveObjectWithData: drawerArchive()];
        expect([drawer isKindOfClass: [NSDrawer class]], "archived drawer decodes");
        expect(NSEqualSizes([drawer contentSize], NSMakeSize(434, 100)), "drawer content size");
        expect([drawer preferredEdge] == NSMinYEdge, "drawer preferred edge");
        expect([drawer leadingOffset] == 15 && [drawer trailingOffset] == 7, "drawer offsets");
        expect([drawer parentWindow] == nil && [drawer delegate] == nil, "drawer without parent window or delegate");

        // A view template decodes to a view of the class it names, with the
        // template's geometry; the view is the caller's alone after the
        // unarchiver and its autorelease pool are gone.
        NSAutoreleasePool *inner = [[NSAutoreleasePool alloc] init];
        NSView *templated = [[NSUnarchiver unarchiveObjectWithData: viewTemplateArchive()] retain];
        [inner release];
        expect([templated isKindOfClass: [TrackedTemplateView class]], "view template decodes to the view of its class");
        expect(NSEqualRects([templated frame], NSMakeRect(5, 5, 80, 24)), "view template geometry");
        expect(trackedDeallocs == 0, "the view made from a template is not released early");
        [templated release];
        expect(trackedDeallocs == 1, "the view made from a template is released once");
        [pool release];
    }
    if (failures == 0) {
        printf("PASS\n");
    }
    return failures != 0;
}
