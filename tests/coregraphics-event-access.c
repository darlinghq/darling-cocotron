// The event access functions: CGPreflight/CGRequest Post/Listen EventAccess.
//
// On macOS the answers depend on the permissions of the process, so there the test only checks
// that asking is repeatable and does not hang; it never calls the Request functions, which may
// show a dialog. In Darling posting is possible where the window system takes posted events (an X
// server with XTEST and libXtst, or a Wayland desktop with the RemoteDesktop portal), and there
// AXIsProcessTrusted() answers the same; listening is answered with yes, because a tap sees the input of the other
// Darling programs.
//
// Copyright (C) 2026 Lubos Dolezel
#include <ApplicationServices/ApplicationServices.h>
#include <stdio.h>
#include <unistd.h>

#ifdef DARLING
// Darling's HIServices headers do not declare it.
extern Boolean AXIsProcessTrusted(void);
extern Boolean AXIsProcessTrustedWithOptions(CFDictionaryRef options);
#endif

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

int main(void) {
    alarm(30);

    bool post = CGPreflightPostEventAccess();
    bool listen = CGPreflightListenEventAccess();
    for (int i = 0; i < 100; i++) {
        CHECK(CGPreflightPostEventAccess() == post);
        CHECK(CGPreflightListenEventAccess() == listen);
    }

#ifdef DARLING
    printf("post access: %d\n", post);
    CHECK(listen);
    CHECK(CGRequestListenEventAccess());
    CHECK(CGRequestPostEventAccess() == post);
    // Asking does not change anything.
    CHECK(CGPreflightPostEventAccess() == post);
    CHECK(CGPreflightListenEventAccess());
    // The accessibility right includes posting events, so the two agree.
    CHECK(AXIsProcessTrusted() == post);
    CHECK(AXIsProcessTrustedWithOptions(NULL) == post);
#endif

    printf(failures ? "FAILED\n" : "PASSED\n");
    return failures != 0;
}
