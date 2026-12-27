// CFLAGS: -framework ApplicationServices
// Copyright (C) 2026 Darling contributors
//
// Darling only: an event posted with CGEventPostToPid goes to the process with that ID or nowhere. The port that a process
// takes posted events from can outlive it, when it has given the receive right to another process. The poster must not
// send there any more once the process has ended, because the ID can belong to a new process then.
// The test starts itself a second time. That process registers a port under the private name CoreGraphics uses
// (CGEventPort.m), gives the receive right to the test, and ends.
// Prints PASS or FAIL lines, then ALL PASSED or FAILED n. Needs no window system.
#include <ApplicationServices/ApplicationServices.h>
#include <bootstrap_priv.h>
#include <mach/mach.h>
#include <servers/bootstrap.h>
#include <signal.h>
#include <spawn.h>
#include <stdio.h>
#include <string.h>
#include <sys/wait.h>
#include <unistd.h>

#define SERVICE "org.darlinghq.CoreGraphics.events"

extern char **environ;

typedef struct {
    mach_msg_header_t header;
    mach_msg_body_t body;
    mach_msg_port_descriptor_t port;
} RightMessage;

static int failures;

static void expect(bool ok, const char *what) {
    printf("%s %s\n", ok ? "PASS" : "FAIL", what);
    failures += !ok;
}

static mach_port_t makePort(void) {
    mach_port_t port = MACH_PORT_NULL;
    mach_port_allocate(mach_task_self(), MACH_PORT_RIGHT_RECEIVE, &port);
    mach_port_insert_right(mach_task_self(), port, port, MACH_MSG_TYPE_MAKE_SEND);
    return port;
}

// Registers for posted events in every context CoreGraphics may look in, and gives the receive right away
static int receiver(const char *name) {
    mach_port_t port = makePort(), test = MACH_PORT_NULL, user = MACH_PORT_NULL;
    bootstrap_register2(bootstrap_port, SERVICE, port, BOOTSTRAP_PER_PID_SERVICE);
    if (bootstrap_look_up_per_user(bootstrap_port, NULL, 0, &user) == KERN_SUCCESS)
        bootstrap_register2(user, SERVICE, port, BOOTSTRAP_PER_PID_SERVICE);
    bootstrap_look_up(bootstrap_port, (char *) name, &test);

    RightMessage message = {
        .header = {.msgh_bits = MACH_MSGH_BITS_COMPLEX | MACH_MSGH_BITS(MACH_MSG_TYPE_COPY_SEND, 0),
                   .msgh_size = sizeof(message),
                   .msgh_remote_port = test},
        .body = {.msgh_descriptor_count = 1},
        .port = {.name = port, .disposition = MACH_MSG_TYPE_MOVE_RECEIVE, .type = MACH_MSG_PORT_DESCRIPTOR},
    };
    mach_msg(&message.header, MACH_SEND_MSG, sizeof(message), 0, MACH_PORT_NULL, 0, MACH_PORT_NULL);
    alarm(30);
    pause();
    return 0;
}

static bool arrives(pid_t pid, mach_port_t port) {
    static union {
        mach_msg_header_t header;
        char bytes[65536];
    } message;
    CGEventRef event = CGEventCreateKeyboardEvent(NULL, 0, true);
    CGEventPostToPid(pid, event);
    CFRelease(event);
    return mach_msg(&message.header, MACH_RCV_MSG | MACH_RCV_TIMEOUT, 0, sizeof(message), port, 500, MACH_PORT_NULL) == KERN_SUCCESS;
}

int main(int argc, char *argv[]) {
    if (argc > 1)
        return receiver(argv[1]);

    setvbuf(stdout, NULL, _IOLBF, 0);
    alarm(60);
    char name[64];
    snprintf(name, sizeof(name), "org.darlinghq.test.ended-process.%d", getpid());
    mach_port_t port = makePort();
    bootstrap_register(bootstrap_port, name, port);

    pid_t pid = 0;
    char *arguments[] = {argv[0], name, NULL};
    if (posix_spawn(&pid, argv[0], NULL, NULL, arguments, environ) != 0)
        return 2;
    struct {
        RightMessage message;
        mach_msg_trailer_t trailer;
    } reply = {0};
    if (mach_msg(&reply.message.header, MACH_RCV_MSG | MACH_RCV_TIMEOUT, 0, sizeof(reply), port, 10000, MACH_PORT_NULL) != KERN_SUCCESS) {
        printf("FAIL the receiver did not start\nFAILED 1\n");
        kill(pid, SIGKILL);
        return 1;
    }
    mach_port_t events = reply.message.port.name;

    expect(arrives(pid, events), "an event for the running process arrives at its port");
    expect(arrives(pid, events), "so does a second one");
    kill(pid, SIGKILL);
    siginfo_t info;
    waitid(P_PID, pid, &info, WEXITED | WNOWAIT);
    // Other processes are told of the end a moment later (about 0.1 ms). The ID is not used again before waitpid().
    usleep(100000);
    expect(!arrives(pid, events), "an event for a process that has ended, but was not waited for, goes nowhere");
    waitpid(pid, NULL, 0);
    expect(!arrives(pid, events), "an event for a process that is gone goes nowhere");

    if (failures)
        printf("FAILED %d\n", failures);
    else
        printf("ALL PASSED\n");
    return failures != 0;
}
