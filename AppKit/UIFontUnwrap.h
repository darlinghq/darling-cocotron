#import <AppKit/NSFont.h>

// The NSFont of a font attribute value: a UIFont's wrapped font, any other value (nil too) as it is. For AppKit
// code that compares such values or hands them on as an NSFont; the attribute itself keeps what was stored.
__attribute__((visibility("hidden"))) NSFont *_Nullable _NSFontUnwrappingUIFont(id _Nullable value);
