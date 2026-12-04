// Verifies NSMenuItem keyed archiving/unarchiving preserves representedObject
// (NSRepObject) and disabled state (NSIsDisabled).
// Built without ARC: clang -framework AppKit appkit-menuitem-keyed-coding.m
#import <AppKit/AppKit.h>
#include <stdio.h>

static int g_failures;
#define EXPECT(cond) do { \
        if (!(cond)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #cond); g_failures++; } \
    } while (0)

int main(void) {
    @autoreleasepool {
        NSMenuItem *item = [[[NSMenuItem alloc] initWithTitle:@"Filter" action:NULL keyEquivalent:@""] autorelease];
        [item setRepresentedObject:@"payload-token"];
        [item setEnabled:NO];

        NSData *archive = [NSKeyedArchiver archivedDataWithRootObject:item];
        EXPECT(archive != nil);
        NSMenuItem *decoded = [NSKeyedUnarchiver unarchiveObjectWithData:archive];
        EXPECT(decoded != nil);
        EXPECT([[decoded title] isEqualToString:@"Filter"]);
        EXPECT([[decoded representedObject] isEqual:@"payload-token"]);
        EXPECT([decoded isEnabled] == NO);

        NSMenuItem *enabledItem = [[[NSMenuItem alloc] initWithTitle:@"Active" action:NULL keyEquivalent:@""] autorelease];
        NSData *archive2 = [NSKeyedArchiver archivedDataWithRootObject:enabledItem];
        NSMenuItem *decoded2 = [NSKeyedUnarchiver unarchiveObjectWithData:archive2];
        EXPECT([decoded2 isEnabled] == YES);
        EXPECT([decoded2 representedObject] == nil);
    }
    if (g_failures) {
        fprintf(stderr, "FAIL: %d failure(s)\n", g_failures);
        return 1;
    }
    printf("PASS\n");
    return 0;
}
