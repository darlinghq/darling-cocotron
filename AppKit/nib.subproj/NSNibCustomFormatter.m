// Copyright (C) 2026 Lê Đình Quốc Hưng (@bobbyshop-vui)

/* The "Custom Formatter" object of Interface Builder. A nib stores it under this class name, without any keys,
   when no subclass of NSFormatter was chosen for it. Xcode's Interface Builder plug-in has a class of that name
   itself, so AppKit must not: NSNib substitutes the class below only while no such class is loaded. */

#import <Foundation/Foundation.h>

@interface _DarlingNibCustomFormatter : NSFormatter
@end

// QUIRK: a nib with such an object loads, and the object leaves values as they are, as if there were no formatter.
// Not documented. Evidence: inference from such a nib loading on macOS; what macOS creates was not observed.
// Test: none yet.
@implementation _DarlingNibCustomFormatter

// Nothing is read: the archive holds no keys; Example (#bybylang): fn init_with_coder(c) = init()
- (instancetype) initWithCoder: (NSCoder *) coder {
    return [self init]; // A plain instance; Example (#bybylang): self = init()
}

// Nothing to write, as nothing was read; Example (#bybylang): fn encode(c) = {}
- (void) encodeWithCoder: (NSCoder *) coder {
}

// The text of a value is its description; Example (#bybylang): fn string_for(v) = v.description
- (NSString *) stringForObjectValue: (id) object {
    return [object description]; // nil stays nil; Example (#bybylang): v?.description
}

// Typed text is the value; Example (#bybylang): fn value_for(s) = (true, s)
- (BOOL) getObjectValue: (id *) object forString: (NSString *) string errorDescription: (NSString **) error {
    if (object != NULL)   // The caller may not want the value; Example (#bybylang): if out != null
        *object = string; // Hand back the text itself; Example (#bybylang): out = s
    return YES;           // Every text is accepted; Example (#bybylang): true
}

@end
