// Darling only: an NSWindow, or a subclass of one, can be sent the private
// -_encodeObjectIntoRestorableState:forKey:, with nil arguments too, and the
// window is not changed by it.
#import <AppKit/AppKit.h>
#include <stdio.h>

@interface NSWindow (Private)
- (void) _encodeObjectIntoRestorableState: (id) object forKey: (NSString *) key;
@end

@interface TestWindow : NSWindow
@end
@implementation TestWindow
@end

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSRect frame = NSMakeRect(100, 100, 300, 200);
        TestWindow *window = [[TestWindow alloc] initWithContentRect: frame
                                                           styleMask: NSTitledWindowMask
                                                             backing: NSBackingStoreBuffered
                                                               defer: YES];
        NSRect before = [window frame];
        [window _encodeObjectIntoRestorableState: @"value" forKey: @"key"];
        [window _encodeObjectIntoRestorableState: nil forKey: @"key"];
        [window _encodeObjectIntoRestorableState: @"value" forKey: nil];
        BOOL passed = NSEqualRects([window frame], before);
        [window release];
        printf("%s\n", passed ? "PASS" : "FAIL");
        return passed ? 0 : 1;
    }
}
