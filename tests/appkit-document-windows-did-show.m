// Darling only: an NSDocument, or a subclass of one, can be sent the private
// -_windowsDidShow without window controllers, and -showWindows does not send it.
#import <AppKit/AppKit.h>
#include <stdio.h>

@interface NSDocument (Private)
- (void) _windowsDidShow;
@end

static int notices;

@interface TestDocument : NSDocument
@end

@implementation TestDocument
- (void) _windowsDidShow {
    notices++;
    [super _windowsDidShow];
}
@end

int main(void) {
    @autoreleasepool {
        TestDocument *document = [[TestDocument alloc] init];
        [document showWindows];
        BOOL quiet = notices == 0;
        [document _windowsDidShow];
        [document makeWindowControllers];
        [document showWindows];
        [document _windowsDidShow];
        BOOL passed = quiet && notices == 2 && [[document windowControllers] count] == 0;
        [document release];
        printf("%s\n", passed ? "PASS" : "FAIL");
        return passed ? 0 : 1;
    }
}
