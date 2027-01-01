// CFLAGS: -framework CoreGraphics
#include <dlfcn.h>
#include <fcntl.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

// Stubs for private functions whose arguments and results no permitted source documents. Both can be called in
// both orders and twice, each logs one line, and neither writes through what a caller might pass.
typedef intptr_t (*Token)(intptr_t *, intptr_t *);

static int count(const char *text, const char *part) {
    int found = 0;
    for (const char *at = text; (at = strstr(at, part)) != NULL; at += strlen(part)) found++;
    return found;
}

// A call that ends the program is a failure with a line, not only an exit status.
static void aborted(int number) {
    (void) number;
    static const char message[] = "FAIL: a call aborted\n";
    write(STDOUT_FILENO, message, sizeof message - 1);
    _exit(1);
}

int main(void) {
    signal(SIGABRT, aborted);
    Token disable = (Token) dlsym(RTLD_DEFAULT, "CGSDisableUpdateToken");
    Token reenable = (Token) dlsym(RTLD_DEFAULT, "CGSReenableUpdateToken");
    if (disable == NULL || reenable == NULL) { printf("FAIL: not exported\n"); return 1; }
    int fds[2], saved = dup(STDERR_FILENO);
    if (saved < 0 || pipe(fds) != 0 || dup2(fds[1], STDERR_FILENO) < 0 || fcntl(fds[0], F_SETFL, O_NONBLOCK) != 0) {
        printf("FAIL: pipe\n");
        return 1;
    }
    intptr_t first = 41, second = 42;
    intptr_t results = reenable(&first, &second);
    results |= disable(&first, &second);
    results |= reenable(&first, &second);
    results |= disable(&first, &second);
    results |= disable(&first, &second);
    results |= reenable(&first, &second);
    char log[1024] = {0};
    ssize_t got = read(fds[0], log, sizeof log - 1);
    dup2(saved, STDERR_FILENO);
    int failures = 0;
    if (results != 0) { printf("FAIL: a result is not 0\n"); failures++; }
    if (first != 41 || second != 42) { printf("FAIL: an argument was written through\n"); failures++; }
    if (got <= 0 || count(log, "CGSDisableUpdateToken") != 1 || count(log, "CGSReenableUpdateToken") != 1 || count(log, "\n") != 2) {
        printf("FAIL: not one log line each\n");
        failures++;
    }
    if (failures == 0) printf("PASS: the CGS update token stubs\n");
    return failures ? 1 : 0;
}
