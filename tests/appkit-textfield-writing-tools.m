#import <AppKit/AppKit.h>
#include <stdio.h>

// NSTextField allowsWritingTools (default YES) and allowsWritingToolsAffordance (default NO) read back what was set.
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

int main(void) {
    int failures = 0;
    @autoreleasepool {
        NSTextField *field = [[[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, 80, 20)] autorelease];
        CHECK(field.allowsWritingTools && !field.allowsWritingToolsAffordance);
        field.allowsWritingTools = NO;
        field.allowsWritingToolsAffordance = YES;
        CHECK(!field.allowsWritingTools && field.allowsWritingToolsAffordance);
        field.allowsWritingTools = YES;
        field.allowsWritingToolsAffordance = NO;
        CHECK(field.allowsWritingTools && !field.allowsWritingToolsAffordance);
        NSTextField *label = [NSTextField labelWithString:@"x"];
        CHECK(label.allowsWritingTools && !label.allowsWritingToolsAffordance);
    }
    if (failures == 0) printf("PASS: NSTextField writing tools\n");
    return failures ? 1 : 0;
}
