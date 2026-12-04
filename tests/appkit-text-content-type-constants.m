#import <AppKit/AppKit.h>
#include <stdio.h>

// NSTextContentTypeUsername / NSTextContentTypePassword (macOS 11) and NSContentArrayForMultipleSelectionBinding are
// exported NSStrings distinct from their siblings. QUIRK (black-box observation on macOS 26.7.3 and 10.14.4): the values are the
// "username" and "password" strings and the naming of the other binding names.
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

int main(void) {
    int failures = 0;
    @autoreleasepool {
        NSString *all[] = { NSTextContentTypeUsername, NSTextContentTypePassword, NSContentArrayBinding, NSContentArrayForMultipleSelectionBinding };
        for (size_t i = 0; i < 4; i++) {
            CHECK([all[i] isKindOfClass:[NSString class]] && [all[i] length] > 0);
            for (size_t j = i + 1; j < 4; j++) CHECK(![all[i] isEqualToString:all[j]]);
        }
        CHECK([NSTextContentTypeUsername isEqualToString:@"username"] && [NSTextContentTypePassword isEqualToString:@"password"]);
        CHECK([NSContentArrayForMultipleSelectionBinding isEqualToString:@"contentArrayForMultipleSelection"]);
        NSTextContentType type = NSTextContentTypeUsername;   // the typed-string alias is usable
        CHECK(type == NSTextContentTypeUsername);
    }
    if (failures == 0) printf("PASS: text content type constants\n");
    return failures ? 1 : 0;
}
