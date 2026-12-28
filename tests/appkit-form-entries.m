// Copyright (C) 2026 Lubos Dolezel
//
// Entries that a program adds to a form: what a new entry is like, and how the titles and fields line up
// (https://developer.apple.com/documentation/appkit/nsform and /nsformcell). The numbers follow the measured title widths, so they
// do not depend on the font. Observed on macOS 26.7.3. Prints PASS.
// Build: clang -framework AppKit appkit-form-entries.m (no ARC)
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>
#pragma clang diagnostic ignored "-Wdeprecated-declarations"

// A form archived on macOS 26.7.3 by a program of ours: entries "One" and "Longer title", both with a title width of 64.
static const char archivedForm[] =
    "YnBsaXN0MDDUAQIDBAUGpqdYJHZlcnNpb25YJG9iamVjdHNZJGFyY2hpdmVyVCR0b3ASAAGGoK8QHAcIQEFNV1heY2Rqa21yeH+AhIWKjo+TlJWWnJ9VJG51bGzfEB"
    "4JCgsMDQ4PEBESExQVFhcYGRobHB0eHyAhIiMkJSYnKCkqKiwtKSwvMCcpMjM0KSk1Njc4OSw0NCoqLT9fEBVOU0NlbGxCYWNrZ3JvdW5kQ29sb3JYTlN2RmxhZ3Nf"
    "EBdOU0NvbnRyb2xTZW5kQWN0aW9uTWFza18QE05TQ29udHJvbENvbnRpbnVvdXNfEB5OU0FsbG93c0xvZ2ljYWxMYXlvdXREaXJlY3Rpb25fEA9OU05leHRSZXNwb2"
    "5kZXJdTlNTZWxlY3RlZFJvd18QGU5TQ29udHJvbFdyaXRpbmdEaXJlY3Rpb25bTlNQcm90b0NlbGxbTlNDZWxsQ2xhc3NaTlNDZWxsU2l6ZV8QEU5TQmFja2dyb3Vu"
    "ZENvbG9yXU5TQ29udHJvbFNpemVZTlNOdW1Sb3dzViRjbGFzc18QJk5TVmlld1dhbnRzQmVzdFJlc29sdXRpb25PcGVuR0xTdXJmYWNlXxAWTlNDb250cm9sVGV4dE"
    "FsaWdubWVudF8QFk5TQ29udHJvbExpbmVCcmVha01vZGVZTlNOdW1Db2xzXxASTlNJbnRlcmNlbGxTcGFjaW5nV05TRnJhbWVdTlNNYXRyaXhGbGFnc1ZOU0NlbGxd"
    "TlNOaWJUb3VjaEJhcllOU0VuYWJsZWRfEBNOU0NlbGxJc0Rpc2NhcmRhYmxlXxAeTlNDb250cm9sUmVmdXNlc0ZpcnN0UmVzcG9uZGVyXxAbTlNDb250cm9sVXNlc1"
    "NpbmdsZUxpbmVNb2RlXU5TU2VsZWN0ZWRDb2xXTlNDZWxsc4AZEQEAEAAICIAAE///////////gACAGIAWgBkQAoAbCRABgBeAAhIEAAAAgAOAAAkJCAiADV8QFnt7"
    "MTAsIDEwfSwgezIwMCwgMTAwfX3WQhdDREVGR0hJSktMW05TQ2VsbEZsYWdzXE5TQ2VsbEZsYWdzMllOU1N1cHBvcnRcTlNUaXRsZVdpZHRoW05TVGl0bGVDZWxsEh"
    "RAACCADBEgAIAEI7/wAAAAAAAAgAfVTk9QURdSUzRVVlZOU1NpemVYTlNmRmxhZ3NfEBxOU0ZvbnRVc2VzQXBwZWFyYW5jZUZvbnRTaXplVk5TTmFtZSNAKAAAAAAA"
    "ABEBEAmABYAGWUhlbHZldGljYdJZWltcWiRjbGFzc25hbWVYJGNsYXNzZXNWTlNGb250oltdWE5TT2JqZWN01UJDX0QXODhgYWJaTlNDb250ZW50c4AIgAmAC1VUaX"
    "RsZdVOT1BRF2VmNGhWI0AqAAAAAAAAEQQQCYAKgAZfEBIuQXBwbGVTeXN0ZW1VSUZvbnTSWVofbKIfXdJZWm5vWk5TRm9ybUNlbGykcHEfXVpOU0Zvcm1DZWxsXE5T"
    "QWN0aW9uQ2VsbNJzF3R3Wk5TLm9iamVjdHOidXaADoASgBXXQkVGRBdfQ3l6e0pIfikSFEAAACNAUAAAAAAAAIAQgASADIAPUNVCQ19EFzg4gWFigBGACYALU09uZd"
    "dCRUZEF19DeXqGSkh+KYATgASADIAP1UJDX0QXODiLYWKAFIAJgAtcTG9uZ2VyIHRpdGxl0llakJFeTlNNdXRhYmxlQXJyYXmjkJJdV05TQXJyYXlZezIwMCwgMjJ9"
    "VnsxLCAzfVpOU0Zvcm1DZWxs05eYF5mam1dOU1doaXRlXE5TQ29sb3JTcGFjZUIxABAEgBrSWVqdnldOU0NvbG9yop1d0llaoKFWTlNGb3JtpqCio6SlXVhOU01hdH"
    "JpeFlOU0NvbnRyb2xWTlNWaWV3W05TUmVzcG9uZGVyXxAPTlNLZXllZEFyY2hpdmVy0aipVHJvb3SAAQAIABEAGgAjAC0AMgA3AFYAXACbALMAvADWAOwBDQEfAS0B"
    "SQFVAWEBbAGAAY4BmAGfAcgB4QH6AgQCGQIhAi8CNgJEAk4CZAKFAqMCsQK5ArsCvgLAAsECwgLEAs0CzwLRAtMC1QLXAtkC2gLcAt4C4ALlAucC6QLqAusC7ALtAu"
    "8DCAMVAyEDLgM4A0UDUQNWA1gDWwNdA2YDaANzA3oDgwOiA6kDsgO1A7YDuAO6A8QDyQPUA90D5APnA/AD+wQGBAgECgQMBBIEHQQmBCkEKgQsBC4EQwRIBEsEUARb"
    "BGAEawR4BH0EiASLBI0EjwSRBKAEpQSuBLAEsgS0BLYEtwTCBMQExgTIBMwE2wTdBN8E4QTjBO4E8ATyBPQFAQUGBRUFGQUhBSsFMgU9BUQFTAVZBVwFXgVgBWUFbQ"
    "VwBXUFfAWDBYwFlgWdBakFuwW+BcMAAAAAAAACAQAAAAAAAACqAAAAAAAAAAAAAAAAAAAFxQ==";

static int failures;
static NSWindow *window;

static void holds(const char *step, BOOL good) {
    if (!good) {
        printf("FAIL %s\n", step);
        failures++;
    }
}

static CGFloat widthOf(NSString *title) {
    NSDictionary *attributes = [NSDictionary dictionaryWithObject: [[[[NSFormCell alloc] initTextCell: @"x"] autorelease] titleFont]
                                                           forKey: NSFontAttributeName];
    return [title sizeWithAttributes: attributes].width;
}

// Where the text of an entry begins and ends while it is edited
static void expectField(const char *step, NSForm *form, NSInteger index, CGFloat left, CGFloat right) {
    [form selectTextAtIndex: index];
    NSText *editor = [form currentEditor];
    if (editor == nil) {
        printf("FAIL %s: not edited\n", step);
        failures++;
        return;
    }
    NSView *view = [[editor superview] isKindOfClass: [NSClipView class]] ? [editor superview] : editor;
    NSRect frame = [form convertRect: [view bounds] fromView: view];
    if (fabs(NSMinX(frame) - left) > 1 || fabs(NSMaxX(frame) - right) > 1) {
        printf("FAIL %s: from %.2f to %.2f, not from %.2f to %.2f\n", step, NSMinX(frame), NSMaxX(frame), left, right);
        failures++;
    }
    [window makeFirstResponder: nil];
}

static void testCell(void) {
    NSFormCell *cell = [[[NSFormCell alloc] initTextCell: @"One"] autorelease];

    holds("title", [[cell title] isEqual: @"One"] && [[cell stringValue] isEqual: @""]);
    holds("can be edited", [cell isEditable] && [cell isSelectable] && [cell isEnabled] && [cell isBezeled] && ![cell isBordered]);
    holds("title alignment", [cell titleAlignment] == NSRightTextAlignment);
    holds("the width follows the title", fabs([cell titleWidth] - widthOf(@"One") - 4) < 0.1);
    holds("not opaque", ![cell isOpaque]);
    [cell setTitleWidth: 60];
    holds("a width of its own", [cell titleWidth] == 60);
    [cell setTitleWidth: -1];
    [cell setTitle: @"Longer title"];
    holds("follows the title again", fabs([cell titleWidth] - widthOf(@"Longer title") - 4) < 0.1);

    NSFormCell *copy = [[cell copy] autorelease];
    [cell setTitle: @"x"];
    holds("a copy has its own title", [[copy title] isEqual: @"Longer title"]);
    [cell setTitle: @""];
    holds("opaque without a title", [cell isOpaque]);
    holds("init", [[[[NSFormCell alloc] init] autorelease] isEditable]);
}

static void testForm(void) {
    NSForm *form = [[[NSForm alloc] initWithFrame: NSMakeRect(10, 10, 200, 100)] autorelease];

    [[window contentView] addSubview: form];
    [form setCellSize: NSMakeSize(200, 22)];
    holds("mode and spacing", [form mode] == NSTrackModeMatrix && NSEqualSizes([form intercellSpacing], NSMakeSize(1, 3)));
    holds("class of the cells", [form cellClass] == [NSFormCell class]);

    NSFormCell *one = [form addEntry: @"One"];
    holds("entry", [one isKindOfClass: [NSFormCell class]] && [[one title] isEqual: @"One"] && [form numberOfRows] == 1);
    CGFloat narrow = round(widthOf(@"One") + 4), wide = round(widthOf(@"Longer title") + 4);
    expectField("one entry", form, 0, narrow + 6, 197);
    [form addEntry: @"Longer title"];
    expectField("lines up with the longer title", form, 0, wide + 6, 197);
    expectField("the longer title", form, 1, wide + 6, 197);

    [one setTitleWidth: 90];
    expectField("a width of its own", form, 0, 96, 197);
    expectField("leaves the others", form, 1, wide + 6, 197);

    [form addEntry: @"Three"];
    expectField("adding an entry lines all up", form, 0, wide + 6, 197);
    [[form cellAtIndex: 1] setTitleWidth: 90];
    [form removeEntryAtIndex: 2];
    expectField("so does removing one", form, 1, wide + 6, 197);

    holds("inserted", [form insertEntry: @"Zero" atIndex: 0] == [form cellAtIndex: 0] && [form cellAtIndex: 1] == one);
    [one retain];
    [form removeEntryAtIndex: 2];
    [form removeEntryAtIndex: 1];
    holds("a removed entry leaves the form", [one controlView] == nil);
    [one release];
    expectField("the longer title is gone", form, 0, round(widthOf(@"Zero") + 4) + 6, 197);
    holds("no such entry", [form cellAtIndex: 99] == nil && [form cellAtIndex: -1] == nil);

    [form setFrameSize: NSMakeSize(400, 100)];
    holds("as wide as the form", [form cellSize].width == 400);

    // The text of an entry is stored, not its title.
    [form selectTextAtIndex: 0];
    [(NSTextView *) [form currentEditor] insertText: @"typed" replacementRange: NSMakeRange(NSNotFound, 0)];
    [window makeFirstResponder: nil];
    holds("typed text", [[[form cellAtIndex: 0] stringValue] isEqual: @"typed"] && [[[form cellAtIndex: 0] title] isEqual: @"Zero"]);
}

static CGFloat leftOfField(NSForm *form, NSInteger index) {
    [form selectTextAtIndex: index];
    NSText *editor = [form currentEditor];
    if (editor == nil)
        return -1;
    NSView *view = [[editor superview] isKindOfClass: [NSClipView class]] ? [editor superview] : editor;
    CGFloat left = NSMinX([form convertRect: [view bounds] fromView: view]);
    [window makeFirstResponder: nil];
    return left;
}

static void testArchivedForm(void) {
    NSData *data = [[[NSData alloc] initWithBase64EncodedString: [NSString stringWithUTF8String: archivedForm] options: 0] autorelease];
    NSForm *form = [NSKeyedUnarchiver unarchiveObjectWithData: data];

    holds("decoded", [form isKindOfClass: [NSForm class]] && [form numberOfRows] == 2);
    if ([form numberOfRows] != 2)
        return;
    [[window contentView] addSubview: form];
    CGFloat left = leftOfField(form, 0);
    holds("archived width", left >= 69 && fabs(leftOfField(form, 1) - left) < 0.1);

    // Adding an entry lines up all of them.
    [form addEntry: @"An added entry, long"];
    CGFloat widest = round(widthOf(@"An added entry, long") + 4);
    for (NSInteger i = 0; i < 3; i++)
        expectField("archived and added entries", form, i, widest + 6, 197);
    [form removeFromSuperview];
}

// The entries need not be form cells.
static void testOtherCells(void) {
    NSForm *form = [[[NSForm alloc] initWithFrame: NSMakeRect(10, 10, 200, 100)] autorelease];

    [form setCellClass: [NSButtonCell class]];
    [form addEntry: @"x"];
    [form insertEntry: @"y" atIndex: 0];
    holds("button cells", [form numberOfRows] == 2 && [[(id) [form cellAtIndex: 0] title] isEqual: @"y"]);
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 500, 300) styleMask: NSTitledWindowMask
                                               backing: NSBackingStoreBuffered defer: NO];
        testCell();
        testForm();
        testArchivedForm();
        testOtherCells();
        printf("%s\n", failures ? "FAIL" : "PASS");
    }
    return failures != 0;
}
