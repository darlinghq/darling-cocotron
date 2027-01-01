#import <AppKit/AppKit.h>
#import <objc/message.h>
#include <stdio.h>

#define EXPECT(cond, msg) do { if (!(cond)) { printf("FAIL: %s\n", msg); return 1; } } while (0)

@interface TestWorkspaceObserver : NSObject
@end

@implementation TestWorkspaceObserver
- (void) observeValueForKeyPath: (NSString *) keyPath
                       ofObject: (id) object
                         change: (NSDictionary *) change
                        context: (void *) context {
}
@end

// SwiftUI queries -isAccessibilityFullKeyboardAccessEnabled (not in the public NSWorkspace documentation)
// on the shared workspace, including through a KVO-swizzled subclass, and aborts on an unrecognized selector.
// Darling reports NO like isVoiceOverEnabled and isSwitchControlEnabled.
int main(void) {
    @autoreleasepool {
        NSWorkspace *workspace = [NSWorkspace sharedWorkspace];
        SEL selector = NSSelectorFromString(@"isAccessibilityFullKeyboardAccessEnabled");

        EXPECT([workspace respondsToSelector: selector],
               "shared workspace responds to isAccessibilityFullKeyboardAccessEnabled");

        BOOL directValue = YES;
        @try {
            directValue = ((BOOL (*)(id, SEL)) objc_msgSend)(workspace, selector);
        } @catch (NSException *exception) {
            printf("FAIL: direct call raised %s\n", [[exception reason] UTF8String]);
            return 1;
        }
        EXPECT(!directValue, "full keyboard access is not enabled");

        id kvcValue = nil;
        @try {
            kvcValue = [workspace valueForKey: @"accessibilityFullKeyboardAccessEnabled"];
        } @catch (NSException *exception) {
            printf("FAIL: valueForKey raised %s\n", [[exception reason] UTF8String]);
            return 1;
        }
        EXPECT([kvcValue isEqual: @NO], "accessibilityFullKeyboardAccessEnabled reads as NO through KVC");

        TestWorkspaceObserver *observer = [[TestWorkspaceObserver alloc] init];
        BOOL kvoResponds = NO;
        BOOL kvoValue = YES;
        @try {
            [workspace addObserver: observer
                        forKeyPath: @"accessibilityFullKeyboardAccessEnabled"
                           options: 0
                           context: NULL];
            kvoResponds = [workspace respondsToSelector: selector];
            if (kvoResponds)
                kvoValue = ((BOOL (*)(id, SEL)) objc_msgSend)(workspace, selector);
        } @catch (NSException *exception) {
            printf("FAIL: KVO call raised %s\n", [[exception reason] UTF8String]);
            @try {
                [workspace removeObserver: observer forKeyPath: @"accessibilityFullKeyboardAccessEnabled"];
            } @catch (NSException *ignored) {
            }
            [observer release];
            return 1;
        }
        [workspace removeObserver: observer forKeyPath: @"accessibilityFullKeyboardAccessEnabled"];
        [observer release];

        EXPECT(kvoResponds, "KVO-observed workspace responds to isAccessibilityFullKeyboardAccessEnabled");
        EXPECT(!kvoValue, "KVO-observed workspace returns NO for isAccessibilityFullKeyboardAccessEnabled");
        EXPECT([workspace isVoiceOverEnabled] == NO, "VoiceOver is unchanged");
        EXPECT([workspace isSwitchControlEnabled] == NO, "Switch Control is unchanged");

        printf("PASS: workspace full keyboard access\n");
        return 0;
    }
}
