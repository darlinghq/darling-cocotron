#import <AppKit/NSApplication.h>
#import <AppKit/NSWindowScripting.h>

@implementation NSWindow (scripting)

- (BOOL) hasCloseBox {
    return ([self styleMask] & NSWindowStyleMaskClosable) != 0;
}

@end
