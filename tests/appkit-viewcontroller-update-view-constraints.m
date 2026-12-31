/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// -[NSViewController updateViewConstraints] (macOS 10.10) exists, so that a subclass can call super from its override
// and so that a caller can send it to any view controller. GoPro Player's export options view sends it to the
// settings view controller it embeds while its nib is being decoded; the missing method raised there, the nib decoder
// swallowed the exception and the view never loaded.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expect(BOOL condition, const char *what) {
    if (!condition) {
        fprintf(stderr, "FAIL: %s\n", what);
        failures++;
    }
}

@interface ConstraintsController : NSViewController
{
	int _updates;
}
@property int updates;
@end
@implementation ConstraintsController
@synthesize updates = _updates;
- (void) updateViewConstraints {
    self.updates++;
    [super updateViewConstraints];
}
@end

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];

        NSViewController *plain = [[NSViewController alloc] init];
        BOOL raised = NO;
        @try {
            [plain updateViewConstraints];
        } @catch (NSException *exception) {
            fprintf(stderr, "raised %s: %s\n", [[exception name] UTF8String], [[exception reason] UTF8String]);
            raised = YES;
        }
        expect(!raised, "a plain view controller accepts updateViewConstraints");
        [plain release];

        ConstraintsController *subclass = [[ConstraintsController alloc] init];
        raised = NO;
        @try {
            [subclass updateViewConstraints];
        } @catch (NSException *exception) {
            raised = YES;
        }
        expect(!raised, "an override that calls super does not raise");
        expect(subclass.updates == 1, "the override ran once");
        [subclass release];
    }
    printf("view controller updateViewConstraints: %s\n", failures ? "FAIL" : "PASS");
    return failures ? 1 : 0;
}
