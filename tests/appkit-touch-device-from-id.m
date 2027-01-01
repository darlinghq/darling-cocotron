// CFLAGS: -framework AppKit
// Xcode asks NSTouchDevice for the device of an ID when its Run button is pressed. No touch has a device object here.
//   clang -framework AppKit appkit-touch-device-from-id.m -o t && ./t
#import <AppKit/AppKit.h>
#include <stdio.h>

@interface NSObject (TouchDevice)
+ (id)touchDeviceFromDeviceID:(NSInteger)deviceID;
@end

int main(void)
{
    @autoreleasepool
    {
        Class class = NSClassFromString(@"NSTouchDevice");
        BOOL ok = [class respondsToSelector:@selector(touchDeviceFromDeviceID:)] && [class touchDeviceFromDeviceID:1] == nil;
        printf("%s\n", ok ? "PASS" : "FAIL");
        return !ok;
    }
}
