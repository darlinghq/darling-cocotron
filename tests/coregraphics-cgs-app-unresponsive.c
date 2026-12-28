// CFLAGS: -framework CoreGraphics
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>

#define EXPECT(cond, msg) do { if (!(cond)) { printf("FAIL: %s\n", msg); return 1; } } while (0)

typedef struct { uint32_t high, low; } Process; // ProcessSerialNumber

extern int CGSMainConnectionID(void);
extern bool CGSEventIsAppUnresponsive(int connection, const Process *process);

// Also passes on macOS 26.
int main(void) {
    const Process none = {0, 0}, current = {0, 2}, unknown = {0, 0x7ffffff0};
    int connection = CGSMainConnectionID();
    EXPECT(!CGSEventIsAppUnresponsive(connection, &current), "the calling process");
    EXPECT(!CGSEventIsAppUnresponsive(connection, &none), "no process");
    EXPECT(!CGSEventIsAppUnresponsive(connection, &unknown), "an unknown process");
    printf("PASS: CGSEventIsAppUnresponsive\n");
    return 0;
}
