#!/usr/bin/env bash
# The AppKit readers that compare a font attribute value or hand it on as an NSFont, with a UIFont (which wraps an
# NSFont without subclassing it) as the value. -[NSTextView updateFontPanel], -[NSTextView changeFont:],
# -[NSFontManager setSelectedAttributes:isMultiple:] and the UIFont unwrap are cut out of the sources and compiled
# on the host with mock classes. Needs clang and the GCC Objective-C runtime (libobjc).
# Usage: tests/appkit-uifont-attribute-readers.sh [NSTextView.m [NSFontManager.m [UIFont.m]]]
set -euo pipefail
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT
text_view=${1:-$root/AppKit/NSTextView.subproj/NSTextView.m}
font_manager=${2:-$root/AppKit/NSFontManager.m}
ui_font=${3:-$root/AppKit/UIFont.m}

cut_out() {
    awk -v m="$2" 'index($0, m) == 1 { on = 1; found = 1 } on { print } on && /^}/ { on = 0 }
        END { exit !found }' "$1" || { echo "BUILD FAILED: no $2 in $1" >&2; exit 2; }
}
cut_out "$text_view" '- (void) updateFontPanel {' >"$temp/text-view.inc"
cut_out "$text_view" '- (void) changeFont: sender {' >>"$temp/text-view.inc"
cut_out "$font_manager" '- (void) setSelectedAttributes: (NSDictionary *) attributes isMultiple: (BOOL) flag {' \
    >"$temp/font-manager.inc"
cut_out "$ui_font" '- (NSFont *) _wrappedFont {' >"$temp/ui-font.inc"
# absent before the unwrap existed: the readers then do not call it
awk '/^NSFont \*_NSFontUnwrappingUIFont\(/ { on = 1 } on { print } on && /^}/ { exit }' "$ui_font" >"$temp/unwrap.inc"

cat >"$temp/probe.m" <<'PROBE'
#include <limits.h>
#include <stdarg.h>
#include <stdio.h>

typedef signed char BOOL;
#define YES ((BOOL) 1)
#define NO ((BOOL) 0)
#define nil ((id) 0)
typedef unsigned long NSUInteger;
#define NSNotFound ((NSUInteger) LONG_MAX)
typedef struct { NSUInteger location, length; } NSRange;
static NSRange NSMakeRange(NSUInteger location, NSUInteger length) { NSRange r = {location, length}; return r; }
static NSUInteger NSMaxRange(NSRange r) { return r.location + r.length; }
typedef struct { unsigned long state; id *itemsPtr; unsigned long *mutationsPtr; unsigned long extra[5]; }
        NSFastEnumerationState;
extern id class_createInstance(Class cls, size_t extraBytes);
extern Class class_getSuperclass(Class cls);
static id NSFontAttributeName;

@interface NSObject { @public Class isa; }
+ (id) alloc;
+ (Class) class;
- (BOOL) isKindOfClass: (Class) cls;
- (BOOL) isEqual: (id) other;
- (id) autorelease;
@end
@implementation NSObject
+ (id) alloc { return class_createInstance(self, 0); }
+ (Class) class { return self; }
- (BOOL) isKindOfClass: (Class) cls {
    for (Class c = isa; c; c = class_getSuperclass(c))
        if (c == cls)
            return YES;
    return NO;
}
- (BOOL) isEqual: (id) other { return other == self; }
- (id) autorelease { return self; }
@end

@interface NSFont : NSObject
+ (NSFont *) userFontOfSize: (double) size;
@end
static NSFont *userFont;
@implementation NSFont
+ (NSFont *) userFontOfSize: (double) size { return userFont; }
@end

@interface UIFont : NSObject {
@public
    NSFont *_font;
}
- (NSFont *) _wrappedFont;
@end
@implementation UIFont
#include "ui-font.inc"
- (BOOL) isEqual: (id) other { return [other isKindOfClass: [UIFont class]] && ((UIFont *) other)->_font == _font; }
@end
#include "unwrap.inc"

@interface NSDictionary : NSObject {
@public
    id font;
}
- (id) objectForKey: (id) key;
- (id) mutableCopy;
@end
@interface NSMutableDictionary : NSDictionary
+ (id) dictionary;
- (void) setObject: (id) object forKey: (id) key;
@end
@implementation NSDictionary
- (id) objectForKey: (id) key { return key == NSFontAttributeName ? font : nil; }
- (id) mutableCopy {
    NSMutableDictionary *copy = [NSMutableDictionary alloc];
    copy->font = font;
    return copy;
}
@end
@implementation NSMutableDictionary
+ (id) dictionary { return [self alloc]; }
- (void) setObject: (id) object forKey: (id) key { font = object; }
@end

@interface NSValue : NSObject {
    NSRange range;
}
+ (id) valueWithRange: (NSRange) value;
- (NSRange) rangeValue;
@end
@implementation NSValue
+ (id) valueWithRange: (NSRange) value {
    NSValue *result = [self alloc];
    result->range = value;
    return result;
}
- (NSRange) rangeValue { return range; }
@end

@interface NSArray : NSObject {
@public
    id items[8];
    NSUInteger used;
    unsigned long mutations;
}
+ (id) arrayWithObjects: (id) first, ...;
- (NSUInteger) count;
- (id) objectAtIndex: (NSUInteger) index;
- (NSUInteger) countByEnumeratingWithState: (NSFastEnumerationState *) state objects: (id *) buffer count: (NSUInteger) length;
@end
@interface NSMutableArray : NSArray
+ (id) array;
- (void) addObject: (id) object;
@end
@implementation NSArray
+ (id) arrayWithObjects: (id) first, ... {
    NSArray *result = [self alloc];
    va_list arguments;
    va_start(arguments, first);
    for (id object = first; object; object = va_arg(arguments, id))
        result->items[result->used++] = object;
    va_end(arguments);
    return result;
}
- (NSUInteger) count { return used; }
- (id) objectAtIndex: (NSUInteger) index { return items[index]; }
- (NSUInteger) countByEnumeratingWithState: (NSFastEnumerationState *) state objects: (id *) buffer count: (NSUInteger) length {
    if (state->state)
        return 0;
    state->state = 1;
    state->itemsPtr = items;
    state->mutationsPtr = &mutations;
    return used;
}
@end
@implementation NSMutableArray
+ (id) array { return [self alloc]; }
- (void) addObject: (id) object { items[used++] = object; }
@end

// two runs of three characters each
@interface NSTextStorage : NSObject {
@public
    id font[2];
}
- (id) attribute: (id) name atIndex: (NSUInteger) index longestEffectiveRange: (NSRange *) range inRange: (NSRange) limit;
- (void) addAttribute: (id) name value: (id) value range: (NSRange) range;
- (void) beginEditing;
- (void) endEditing;
@end
@implementation NSTextStorage
- (id) attribute: (id) name atIndex: (NSUInteger) index longestEffectiveRange: (NSRange *) range inRange: (NSRange) limit {
    *range = NSMakeRange(index / 3 * 3, 3);
    return font[index / 3];
}
- (void) addAttribute: (id) name value: (id) value range: (NSRange) range { font[range.location / 3] = value; }
- (void) beginEditing {}
- (void) endEditing {}
@end

@interface NSFontManager : NSObject {
@public
    NSFont *selected, *panel;
    BOOL multiple;
}
+ (NSFontManager *) sharedFontManager;
- (void) setSelectedFont: (NSFont *) font isMultiple: (BOOL) flag;
- (void) setSelectedAttributes: (NSDictionary *) attributes isMultiple: (BOOL) flag;
- (NSFont *) convertFont: (NSFont *) font;
@end
static NSFontManager *manager;
@implementation NSFontManager
+ (NSFontManager *) sharedFontManager { return manager; }
- (void) setSelectedFont: (NSFont *) font isMultiple: (BOOL) flag {
    selected = font;
    multiple = flag;
}
// as the font panel does: its selected font, or the given one when nothing is picked
- (NSFont *) convertFont: (NSFont *) font { return panel ? panel : font; }
#include "font-manager.inc"
@end

struct Extra {
    NSMutableDictionary *_typingAttributes;
    NSTextStorage *_textStorage;
    id _font;
};
#define NS_EXTRA(class, object) (&(object)->extra)

@interface NSTextView : NSObject {
@public
    struct Extra extra;
    NSRange selection;
    BOOL plain;
    int undos, fontSets;
}
- (BOOL) usesFontPanel;
- (NSRange) selectedRange;
- (NSRange) rangeForUserCharacterAttributeChange;
- (BOOL) isRichText;
- (NSFont *) font;
- (void) setFont: (NSFont *) font;
- (BOOL) _commandShouldChangeTextInRange: (NSRange) range replacementString: (id) string;
- (void) didChangeText;
- (void) _registerAttributesUndoForRange: (NSRange) range;
- (NSDictionary *) typingAttributes;
- (void) setTypingAttributes: (NSDictionary *) attributes;
- (void) updateFontPanel;
- (void) changeFont: sender;
@end
@implementation NSTextView
- (BOOL) usesFontPanel { return YES; }
- (NSRange) selectedRange { return selection; }
- (NSRange) rangeForUserCharacterAttributeChange { return selection; }
- (BOOL) isRichText { return !plain; }
- (NSFont *) font { return extra._font; }
- (void) setFont: (NSFont *) font {
    extra._font = font;
    fontSets++;
}
- (BOOL) _commandShouldChangeTextInRange: (NSRange) range replacementString: (id) string { return YES; }
- (void) didChangeText {}
- (void) _registerAttributesUndoForRange: (NSRange) range { undos++; }
- (NSDictionary *) typingAttributes { return extra._typingAttributes; }
- (void) setTypingAttributes: (NSDictionary *) attributes { extra._typingAttributes = (NSMutableDictionary *) attributes; }
#include "text-view.inc"
@end

static int checks, failures;
#define CHECK(x) do { checks++; if (!(x)) { failures++; printf("FAIL: line %d: %s\n", __LINE__, #x); } } while (0)

static NSFont *regular, *bold;
static id ui;
static NSTextView *view;

static void reset(id first, id second, id viewFont, id typing, NSUInteger selected) {
    view = [NSTextView alloc];
    view->extra._textStorage = [NSTextStorage alloc];
    view->extra._textStorage->font[0] = first;
    view->extra._textStorage->font[1] = second;
    view->extra._font = viewFont;
    view->extra._typingAttributes = [NSMutableDictionary dictionary];
    view->extra._typingAttributes->font = typing;
    view->selection = NSMakeRange(0, selected);
    manager->selected = nil;
    manager->multiple = NO;
    manager->panel = nil;
}

int main(void) {
    NSFontAttributeName = [NSObject alloc];
    userFont = [NSFont alloc];
    regular = [NSFont alloc];
    bold = [NSFont alloc];
    UIFont *wrapper = [UIFont alloc];
    wrapper->_font = regular;
    ui = wrapper;
    manager = [NSFontManager alloc];

    // the font panel is told the NSFont, and a UIFont is not a second font next to it
    reset(nil, nil, nil, ui, 0);
    [view updateFontPanel];
    CHECK(manager->selected == regular);
    CHECK([view->extra._typingAttributes objectForKey: NSFontAttributeName] == ui);
    reset(ui, regular, nil, nil, 6);
    [view updateFontPanel];
    CHECK(manager->selected == regular && !manager->multiple);
    reset(regular, ui, nil, nil, 6);
    [view updateFontPanel];
    CHECK(manager->selected == regular && !manager->multiple);
    reset(nil, regular, ui, nil, 6);
    [view updateFontPanel];
    CHECK(manager->selected == regular && !manager->multiple);
    reset(ui, bold, nil, nil, 6);
    [view updateFontPanel];
    CHECK(manager->selected == regular && manager->multiple);

    // a conversion to the same font keeps the stored UIFont and records nothing
    reset(ui, bold, nil, ui, 6);
    manager->panel = regular;
    [view changeFont: manager];
    CHECK(view->extra._textStorage->font[0] == ui);
    CHECK(view->extra._textStorage->font[1] == regular);
    CHECK([view->extra._typingAttributes objectForKey: NSFontAttributeName] == ui);
    reset(ui, ui, nil, regular, 6);
    manager->panel = regular;
    [view changeFont: manager];
    CHECK(view->undos == 0 && view->extra._textStorage->font[0] == ui);
    reset(nil, nil, ui, regular, 6);
    manager->panel = regular;
    [view changeFont: manager];
    CHECK(view->undos == 0 && view->extra._textStorage->font[0] == nil);
    reset(nil, nil, ui, ui, 0);
    manager->panel = regular;
    [view changeFont: manager];
    CHECK([view->extra._typingAttributes objectForKey: NSFontAttributeName] == ui);
    reset(nil, nil, ui, nil, 6);
    view->plain = YES;
    manager->panel = regular;
    [view changeFont: manager];
    CHECK(view->fontSets == 0 && view->extra._font == ui);

    // a real change still applies
    reset(ui, ui, nil, ui, 6);
    manager->panel = bold;
    [view changeFont: manager];
    CHECK(view->undos == 1 && view->extra._textStorage->font[0] == bold && view->extra._textStorage->font[1] == bold);
    CHECK([view->extra._typingAttributes objectForKey: NSFontAttributeName] == bold);

    // the selected font of the font manager is an NSFont
    NSMutableDictionary *attributes = [NSMutableDictionary dictionary];
    attributes->font = ui;
    manager->selected = nil;
    [manager setSelectedAttributes: attributes isMultiple: NO];
    CHECK(manager->selected == regular);
    CHECK(attributes->font == ui);
    attributes->font = nil;
    manager->selected = bold;
    [manager setSelectedAttributes: attributes isMultiple: NO];
    CHECK(manager->selected == bold);

    if (checks != 18) {
        printf("FAIL: %d checks ran, 18 expected\n", checks);
        return 1;
    }
    printf("%s appkit-uifont-attribute-readers\n", failures ? "FAIL:" : "PASS");
    return failures != 0;
}
PROBE
clang -g -fobjc-runtime=gcc -Wno-objc-root-class -I"$temp" "$temp/probe.m" -lobjc -o "$temp/probe" ||
    { echo "BUILD FAILED" >&2; exit 2; }
"$temp/probe"
