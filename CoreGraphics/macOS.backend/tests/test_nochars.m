/*
 Copyright (C) 2026 Darling Developers

 Licensed under the MIT license, the same as the rest of this project.
*/

// A keyboard event can be made to have no characters (_CGEventKeyboardSetNoCharacters), which the public
// CGEventKeyboardSetUnicodeString() with a length of 0 cannot say: it gives the characters of the key code back. This
// compiles the real _CGEventGetKeyCharacters and _CGEventKeyboardSetNoCharacters of CGEvent.m (nochars.inc) and
// -setUnicodeString:length: of CGEventObjC.m (setstr.inc), cut out by run.sh, against a stand-in CGEvent class.

#import <Foundation/Foundation.h>
#include <stdint.h>
#include <string.h>

typedef uint16_t UniChar;
typedef unsigned long UniCharCount;
typedef uint16_t CGKeyCode;
typedef uint64_t CGEventFlags;
typedef struct __CGEvent *CGEventRef;
enum { kCGKeyboardEventKeycode = 9 };
enum { kCGKeyCharactersWithModifiers, kCGKeyCharactersIgnoringModifiers };

@interface CGEvent : NSObject {
@public
    int64_t _fields[256];
    CGEventFlags _flags;
    UniChar *_unicodeString;
    uint16_t _unicodeLength;
    BOOL _unicodeDerived;
}
- (void)setUnicodeString:(const UniChar *)string length:(UniCharCount)stringLength;
@end

// What the key code gives: one character, whatever the flags.
static size_t _CGKeyCharacters(CGKeyCode key, CGEventFlags flags, int kind, UniChar *out, size_t max) {
    out[0] = 'k';
    return 1;
}

@implementation CGEvent
#include "setstr.inc"
@end

#include "nochars.inc"

static int bad;
static void check(const char *name, int ok) {
    printf("%s %s\n", ok ? "ok  " : "FAIL", name);
    bad |= !ok;
}

// What CGEventCreateKeyboardEvent does: the string derived from the key code.
static CGEvent *derived(void) {
    CGEvent *e = [CGEvent new];
    UniChar k = 'k';
    [e setUnicodeString:&k length:1];
    e->_unicodeDerived = YES;
    return e;
}

int main(void) {
    UniChar out[8];
    CGEvent *e = derived();
    check("a derived event gives the characters of its key code",
          _CGEventGetKeyCharacters((CGEventRef)e, false, out, 8) == 1 && out[0] == 'k');
    [e setUnicodeString:NULL length:0]; // the public call with a length of 0: the key code's characters come back
    check("the public set with length 0 derives again", _CGEventGetKeyCharacters((CGEventRef)e, false, out, 8) == 1);

    e = derived();
    _CGEventKeyboardSetNoCharacters((CGEventRef)e);
    check("no characters: with modifiers", _CGEventGetKeyCharacters((CGEventRef)e, false, out, 8) == 0);
    check("no characters: ignoring modifiers", _CGEventGetKeyCharacters((CGEventRef)e, true, out, 8) == 0);
    check("no characters: the string is empty and is no set string", e->_unicodeLength == 0 && e->_unicodeDerived);

    // A string set afterwards is a string again.
    UniChar a = 'a';
    [e setUnicodeString:&a length:1];
    check("a string set afterwards counts", _CGEventGetKeyCharacters((CGEventRef)e, false, out, 8) == 1 && out[0] == 'a');

    // A copy (CGEventObjC.m -copy and the mach message of CGEventPort.m) keeps setUnicodeString and the derived flag as
    // they are: the state is a flag with no string.
    e = derived();
    _CGEventKeyboardSetNoCharacters((CGEventRef)e);
    CGEvent *c = [CGEvent new];
    [c setUnicodeString:e->_unicodeString length:e->_unicodeLength];
    c->_unicodeDerived = e->_unicodeDerived;
    check("a copy made as -copy does has none", _CGEventGetKeyCharacters((CGEventRef)c, false, out, 8) == 0);
    _CGEventKeyboardSetNoCharacters(NULL);
    return bad;
}
