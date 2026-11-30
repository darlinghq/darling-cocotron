// Copyright (C) 2026 Lubos Dolezel
//
// Decoding an NSMenuItem does not message -initWithTitle:action:keyEquivalent:. A subclass that
// defines other initialisers does not have that one (a Swift subclass that only inherits
// init(coder:) does not, and a call to it there is a fatal error: "Use of unimplemented
// initializer 'init(title:action:keyEquivalent:)'"), and a nib or archive that holds such a
// subclass is decoded through -initWithCoder: alone. This is not a macOS observation: it is the
// usual rule that -initWithCoder: does not message another designated initialiser.
// What is checked: a subclass whose -initWithTitle:action:keyEquivalent: records a call is
// decoded without a call, from an archive of the subclass itself and from one in the keys a nib
// writes for a menu item (the class name of the archive is mapped to the subclass, as a nib's
// custom class is). Both decoded items keep their title, action, key equivalent, modifier mask and
// tag, and have the state images a new item has; the nib's item also keeps its state, indentation
// and hidden flag (-encodeWithCoder: does not write those). The call is recorded when the item
// is made directly, so the recording is known to work.
// Prints PASS, or FAIL lines on stderr and exit status 1.
// Build: clang -framework AppKit appkit-menu-item-decode-no-designated-init.m (no ARC)
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
static int designatedCalls;

#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

@interface RecordingMenuItem : NSMenuItem
@end

@implementation RecordingMenuItem
- (instancetype) initWithTitle: (NSString *) title action: (SEL) action keyEquivalent: (NSString *) keyEquivalent {
    designatedCalls++;
    return [super initWithTitle: title action: action keyEquivalent: keyEquivalent];
}
@end

// Encodes what a nib writes for a menu item. Decoded as RecordingMenuItem.
@interface NibMenuItem : NSObject <NSCoding>
@end

@implementation NibMenuItem
- (void) encodeWithCoder: (NSCoder *) coder {
    [coder encodeObject: @"Open" forKey: @"NSTitle"];
    [coder encodeObject: @"o" forKey: @"NSKeyEquiv"];
    [coder encodeInt: NSAlternateKeyMask forKey: @"NSKeyEquivModMask"];
    [coder encodeObject: @"openThing:" forKey: @"NSAction"];
    [coder encodeInt: 7 forKey: @"NSTag"];
    [coder encodeInt: 2 forKey: @"NSIndent"];
    [coder encodeInt: NSOnState forKey: @"NSState"];
    [coder encodeBool: YES forKey: @"NSIsHidden"];
}
- (id) initWithCoder: (NSCoder *) coder {
    return [super init];
}
@end

static id decode(NSData *data, NSString *archivedName, Class decodeAs) {
    NSKeyedUnarchiver *unarchiver = [[NSKeyedUnarchiver alloc] initForReadingWithData: data];
    if (archivedName != nil)
        [unarchiver setClass: decodeAs forClassName: archivedName];
    id object = [[unarchiver decodeObjectForKey: @"root"] retain];
    [unarchiver finishDecoding];
    [unarchiver release];
    return [object autorelease];
}

static NSData *encode(id object, NSString *encodedAs, Class encodeClass) {
    NSMutableData *data = [NSMutableData data];
    NSKeyedArchiver *archiver = [[NSKeyedArchiver alloc] initForWritingWithMutableData: data];
    if (encodedAs != nil)
        [archiver setClassName: encodedAs forClass: encodeClass];
    [archiver encodeObject: object forKey: @"root"];
    [archiver finishEncoding];
    [archiver release];
    return data;
}

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    [NSApplication sharedApplication];

    RecordingMenuItem *made = [[[RecordingMenuItem alloc] initWithTitle: @"Made" action: @selector(performClose:)
                                                          keyEquivalent: @"w"] autorelease];
    CHECK(designatedCalls == 1);
    CHECK([[made title] isEqualToString: @"Made"]);

    // An archive of the subclass itself.
    [made setTag: 42];
    [made setKeyEquivalentModifierMask: NSShiftKeyMask];
    designatedCalls = 0;
    RecordingMenuItem *copy = decode(encode(made, nil, nil), nil, nil);
    CHECK([copy isKindOfClass: [RecordingMenuItem class]]);
    CHECK(designatedCalls == 0);
    CHECK([[copy title] isEqualToString: @"Made"]);
    CHECK([copy action] == @selector(performClose:));
    CHECK([[copy keyEquivalent] isEqualToString: @"w"]);
    CHECK([copy keyEquivalentModifierMask] == NSShiftKeyMask);
    CHECK([copy tag] == 42);
    CHECK([copy isEnabled]);
    CHECK([copy onStateImage] != nil && [copy mixedStateImage] != nil);

    // The keys of a nib.
    designatedCalls = 0;
    NibMenuItem *nib = [[[NibMenuItem alloc] init] autorelease];
    RecordingMenuItem *item = decode(encode(nib, @"NSMenuItem", [NibMenuItem class]), @"NSMenuItem", [RecordingMenuItem class]);
    CHECK([item isKindOfClass: [RecordingMenuItem class]]);
    CHECK(designatedCalls == 0);
    CHECK([[item title] isEqualToString: @"Open"]);
    CHECK([item action] == @selector(openThing:));
    CHECK([[item keyEquivalent] isEqualToString: @"o"]);
    CHECK([item keyEquivalentModifierMask] == NSAlternateKeyMask);
    CHECK([item tag] == 7);
    CHECK([item indentationLevel] == 2);
    CHECK([item state] == NSOnState);
    CHECK([item isHidden]);
    CHECK([item isEnabled]);
    CHECK([item onStateImage] != nil && [item mixedStateImage] != nil);

    if (failures == 0)
        printf("PASS appkit-menu-item-decode-no-designated-init\n");
    [pool release];
    return failures != 0;
}
