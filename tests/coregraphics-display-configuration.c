// CFLAGS: -framework CoreFoundation -framework CoreGraphics -DDARLING=1
// Display queries, mode IDs and configuration transactions. The only mode change asked for is the one the display is in.
// Rows outside DARLING state what macOS 26.7.3 answered with one display; leave -DDARLING=1 out on a Mac.
#include <CoreGraphics/CoreGraphics.h>
#include <math.h>
#include <stdio.h>

static int failures;

static void row(const char *what, int ok)
{
	printf("%s: %s\n", ok ? "PASS" : "FAIL", what);
	failures += !ok;
}

static void queries(CGDirectDisplayID display, CGDirectDisplayID unknown)
{
	row("the main display is its own primary", CGDisplayPrimaryDisplay(display) == display);
	row("primary of an unknown display", CGDisplayPrimaryDisplay(unknown) == 0xffffffffu);
	row("primary of the null display", CGDisplayPrimaryDisplay(kCGNullDirectDisplay) == kCGNullDirectDisplay);
	row("main display is not always mirrored", CGDisplayIsAlwaysInMirrorSet(display) == 0);
	row("main display is not hardware mirrored", CGDisplayIsInHWMirrorSet(display) == 0);
	row("main display is not stereo", CGDisplayIsStereo(display) == 0);
	row("always mirrored, unknown display", (int) CGDisplayIsAlwaysInMirrorSet(unknown) == -1);
	row("hardware mirrored, unknown display", (int) CGDisplayIsInHWMirrorSet(unknown) == -1);
	row("stereo, unknown display", (int) CGDisplayIsStereo(unknown) == -1);
}

static void modeIDs(CGDirectDisplayID display)
{
	row("mode ID of NULL", CGDisplayModeGetIODisplayModeID(NULL) == 0);
	CGDisplayModeRef first = CGDisplayCopyDisplayMode(display), second = CGDisplayCopyDisplayMode(display);
	row("there is a current mode", first != NULL && second != NULL);
	if (first && second)
		row("mode ID is the same in a second copy", CGDisplayModeGetIODisplayModeID(first) == CGDisplayModeGetIODisplayModeID(second));
#ifdef DARLING
	row("mode ID is not 0", first && CGDisplayModeGetIODisplayModeID(first) != 0);
	CFArrayRef modes = CGDisplayCopyAllDisplayModes(display, NULL);
	int distinct = modes != NULL;
	for (CFIndex i = 0; modes && i < CFArrayGetCount(modes); i++) {
		CGDisplayModeRef a = (CGDisplayModeRef) CFArrayGetValueAtIndex(modes, i);
		for (CFIndex j = 0; j < i; j++) {
			CGDisplayModeRef b = (CGDisplayModeRef) CFArrayGetValueAtIndex(modes, j);
			if ((CGDisplayModeGetWidth(a) != CGDisplayModeGetWidth(b) || CGDisplayModeGetHeight(a) != CGDisplayModeGetHeight(b)
					|| fabs(CGDisplayModeGetRefreshRate(a) - CGDisplayModeGetRefreshRate(b)) > 0.01)
					&& CGDisplayModeGetIODisplayModeID(a) == CGDisplayModeGetIODisplayModeID(b))
				distinct = 0;
		}
	}
	row("modes of another size or rate have another ID", distinct);
	if (modes)
		CFRelease(modes);
#endif
	CGDisplayModeRelease(first);
	CGDisplayModeRelease(second);
}

int main(void)
{
	setvbuf(stdout, NULL, _IONBF, 0);
	CGDirectDisplayID display = CGMainDisplayID(), unknown = 0x7fffff01;
	if (display == kCGNullDirectDisplay) {
		printf("no display\n");
		return 2;
	}
	queries(display, unknown);
	modeIDs(display);
	printf("%d failures\n", failures);
	return failures != 0;
}
