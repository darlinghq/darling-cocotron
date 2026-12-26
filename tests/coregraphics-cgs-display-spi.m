// CFLAGS: -framework Foundation -framework CoreGraphics -framework CoreFoundation
#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <CoreGraphics/CGSConnection.h>
#import <CoreGraphics/CGSDisplaySPI.h>
#import <CoreGraphics/CGSScreen.h>
#import <CoreGraphics/CGSServerSPI.h>
#import <CoreGraphics/CoreGraphicsPrivate.h>
#import <objc/runtime.h>
#include <signal.h>
#include <stdio.h>
#include <string.h>
#include <sys/resource.h>
#include <sys/wait.h>
#include <unistd.h>

#define EXPECT(cond, msg) do { if (!(cond)) { printf("FAIL: %s\n", msg); return 1; } } while (0)

// CGSMainDisplayID and CGSGetOnlineDisplayList are the window-server spellings of CGMainDisplayID and
// CGGetOnlineDisplayList (prototypes from WebKit's CoreGraphicsSPI.h and CGSInternal's CGSDisplays.h): they
// answer exactly what the public functions answer. A headless guest has the single display 1, which a constant
// would also return, so the test gives the process's window system connection two screens (ids 7 and 9).
// Needs a display server: without one there is no connection, and the test exits 77 (skipped).
static NSArray *mockScreens;
// -[CGSConnection createScreens] returns a retained array.
static id mockCreateScreens(id self, SEL _cmd) { return [mockScreens copy]; }

static CGSScreen *mockScreen(CGDirectDisplayID displayID) {
    CGSScreen *screen = [[[NSClassFromString(@"CGSScreen") alloc] init] autorelease];
    [screen setDisplayID: displayID];
    [screen setBounds: CGRectMake(displayID * 100, 0, 800, 600)];
    [screen setBackingScale: 1];
    return screen;
}

static int queryAborts(CGDirectDisplayID display, int query) {
    fflush(stdout);
    pid_t child = fork();
    if (child == 0) {
        freopen("/dev/null", "w", stderr);
        setrlimit(RLIMIT_CORE, &(struct rlimit){ 0, 0 });
        CGSDisplayStatusQuery(display, (CGSDisplayQuery) query);
        _exit(0);
    }
    int status = 0;
    if (child < 0 || waitpid(child, &status, 0) != child) return 0;
    return WIFSIGNALED(status) && WTERMSIG(status) == SIGABRT;
}

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    CGSConnectionID cid = CGSMainConnectionID();
    CGSConnection *connection = cid != 0 ? _CGSConnectionForID(cid) : nil;
    if (connection == nil) {
        printf("SKIP: needs a display server\n");
        return 77;
    }
    EXPECT(CGSMainDisplayID() == CGMainDisplayID(), "the main display ids agree without a display model");

    mockScreens = [[NSArray alloc] initWithObjects: mockScreen(7), mockScreen(9), nil];
    EXPECT([mockScreens count] == 2, "two screens were made");
    class_replaceMethod(object_getClass(connection), @selector(createScreens), (IMP) mockCreateScreens, "@@:");

    EXPECT(CGMainDisplayID() == 7, "the public function reads the display model");
    EXPECT(CGSMainDisplayID() == 7, "the CGS main display is the model's main display");

    CGDirectDisplayID expected[8], got[8];
    uint32_t expectedCount = 99, gotCount = 77;
    memset(expected, 0, sizeof expected);
    memset(got, 0, sizeof got);
    EXPECT(CGGetOnlineDisplayList(8, expected, &expectedCount) == kCGErrorSuccess, "the public list succeeds");
    EXPECT(expectedCount == 2 && expected[0] == 7 && expected[1] == 9, "the public list is the model's");
    EXPECT(CGSGetOnlineDisplayList(8, got, &gotCount) == kCGErrorSuccess, "the CGS list succeeds");
    EXPECT(gotCount == 2, "the CGS count is the model's");
    EXPECT(memcmp(got, expected, sizeof got) == 0, "the CGS ids are the public ids");

    CGDirectDisplayID one[1] = { 0 };
    uint32_t oneCount = 0;
    EXPECT(CGSGetOnlineDisplayList(1, one, &oneCount) == kCGErrorSuccess && oneCount == 1 && one[0] == 7, "a short buffer takes the first display and counts it");

    // CGSDisplayStatusQuery answers in its result: 0 on these unmirrored displays, -1 for no display.
    const CGDirectDisplayID known[] = { 7, 9, 0 };
    for (int i = 0; i < 3; i++) {
        EXPECT(CGSDisplayStatusQuery(known[i], (CGSDisplayQuery) 7) == 0, "query 7 of a display");
        EXPECT(CGSDisplayStatusQuery(known[i], CGSDisplayQueryMirrorStatus) == 0, "the mirror status of an unmirrored display");
    }
    EXPECT((int) CGSDisplayStatusQuery(0x7ffffff0, (CGSDisplayQuery) 7) == -1, "query 7 of an unknown display");
    EXPECT((int) CGSDisplayStatusQuery(0x7ffffff0, CGSDisplayQueryMirrorStatus) == -1, "the mirror status of an unknown display");
    EXPECT(queryAborts(7, 0), "query 0 aborts");
    EXPECT(queryAborts(7, 8), "query 8 aborts");

    mockScreens = [[NSArray alloc] init];
    EXPECT((int) CGSDisplayStatusQuery(0, (CGSDisplayQuery) 7) == -1, "query 7 without any display");
    [pool drain];
    printf("PASS: CGS display SPI\n");
    return 0;
}
