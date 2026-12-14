// Copyright (C) 2026 Lubos Dolezel
//
// https://developer.apple.com/documentation/appkit/nssharingcollaborationmoderestriction
// The restriction is an immutable value: disabledMode plus optional alert strings and URL set by
// the four initializers, copyable and secure-coding round-trippable. Built without ARC.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int g_failures;
#define CHECK(cond) do { \
        if (!(cond)) { printf("FAIL %d: %s\n", __LINE__, #cond); g_failures++; } \
    } while (0)

int main(void) {
    @autoreleasepool {
        Class cls = NSClassFromString(@"NSSharingCollaborationModeRestriction");
        CHECK(cls != Nil);
        if (cls == Nil) { printf("FAIL\n"); return 1; }
        CHECK(NSSharingCollaborationModeSendCopy == 0 && NSSharingCollaborationModeCollaborate == 1);
        CHECK([cls supportsSecureCoding]);

        NSSharingCollaborationModeRestriction *bare = [[[cls alloc] initWithDisabledMode: NSSharingCollaborationModeCollaborate] autorelease];
        CHECK([bare disabledMode] == NSSharingCollaborationModeCollaborate);
        CHECK([bare alertTitle] == nil && [bare alertMessage] == nil);
        // test_quirk_dismiss_title_default (macOS 26.7.3): only the title-and-message initializer defaults the dismiss title
        CHECK([bare alertDismissButtonTitle] == nil);
        NSSharingCollaborationModeRestriction *titled =
            [[[cls alloc] initWithDisabledMode: NSSharingCollaborationModeSendCopy alertTitle: @"T" alertMessage: @"M"] autorelease];
        CHECK([[titled alertDismissButtonTitle] isEqualToString: @"OK"]);
        NSSharingCollaborationModeRestriction *four =
            [[[cls alloc] initWithDisabledMode: NSSharingCollaborationModeSendCopy alertTitle: @"T" alertMessage: @"M"
                       alertDismissButtonTitle: (NSString *) nil] autorelease];
        CHECK([four alertDismissButtonTitle] == nil);
        CHECK([bare alertRecoverySuggestionButtonTitle] == nil && [bare alertRecoverySuggestionButtonLaunchURL] == nil);

        NSMutableString *title = [NSMutableString stringWithString: @"Title"];
        NSURL *url = [NSURL URLWithString: @"https://example.com/help"];
        NSSharingCollaborationModeRestriction *full =
            [[[cls alloc] initWithDisabledMode: NSSharingCollaborationModeSendCopy alertTitle: title alertMessage: @"Msg"
                       alertDismissButtonTitle: @"OK" alertRecoverySuggestionButtonTitle: @"Help"
                       alertRecoverySuggestionButtonLaunchURL: url] autorelease];
        [title appendString: @"!"];
        CHECK([full disabledMode] == NSSharingCollaborationModeSendCopy);
        CHECK([[full alertTitle] isEqualToString: @"Title"]);
        CHECK([[full alertMessage] isEqualToString: @"Msg"]);
        CHECK([[full alertDismissButtonTitle] isEqualToString: @"OK"]);
        CHECK([[full alertRecoverySuggestionButtonTitle] isEqualToString: @"Help"]);
        CHECK([[full alertRecoverySuggestionButtonLaunchURL] isEqual: url]);

        NSSharingCollaborationModeRestriction *three =
            [[[cls alloc] initWithDisabledMode: NSSharingCollaborationModeSendCopy alertTitle: @"T" alertMessage: @"M"
                       alertDismissButtonTitle: @"D"] autorelease];
        CHECK([[three alertDismissButtonTitle] isEqualToString: @"D"] && [three alertRecoverySuggestionButtonTitle] == nil);

        NSSharingCollaborationModeRestriction *copy = [[full copy] autorelease];
        CHECK([[copy alertTitle] isEqualToString: @"Title"] && [copy disabledMode] == [full disabledMode]);

        NSData *data = [NSKeyedArchiver archivedDataWithRootObject: full requiringSecureCoding: YES error: NULL];
        CHECK(data != nil);
        NSSharingCollaborationModeRestriction *decoded =
            [NSKeyedUnarchiver unarchivedObjectOfClass: cls fromData: data error: NULL];
        CHECK(decoded != nil);
        CHECK([decoded disabledMode] == NSSharingCollaborationModeSendCopy);
        CHECK([[decoded alertMessage] isEqualToString: @"Msg"]);
        CHECK([[decoded alertRecoverySuggestionButtonLaunchURL] isEqual: url]);

        NSKeyedArchiver *bad = [[[NSKeyedArchiver alloc] initRequiringSecureCoding: YES] autorelease];
        [bad encodeInteger: 7 forKey: @"disabledMode"];
        [bad finishEncoding];
        NSKeyedUnarchiver *badIn = [[[NSKeyedUnarchiver alloc] initForReadingFromData: [bad encodedData] error: NULL] autorelease];
        [badIn setDecodingFailurePolicy: NSDecodingFailurePolicySetErrorAndReturn];
        id badObj = [[[cls alloc] initWithCoder: badIn] autorelease];
        CHECK(badObj == nil && [badIn error] != nil);

        // -init is allowed on macOS 26.7.3: mode 0, every string nil
        NSSharingCollaborationModeRestriction *plain = [[[cls alloc] init] autorelease];
        CHECK(plain != nil && [plain disabledMode] == NSSharingCollaborationModeSendCopy && [plain alertTitle] == nil &&
              [plain alertMessage] == nil && [plain alertDismissButtonTitle] == nil);
    }
    printf(g_failures ? "FAIL\n" : "PASS\n");
    return g_failures ? 1 : 0;
}
