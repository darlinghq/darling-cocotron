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

static int callbacks;
static CGDisplayChangeSummaryFlags flagsSeen[2];

static void reconfigured(CGDirectDisplayID display, CGDisplayChangeSummaryFlags flags, void *context)
{
	if (callbacks < 2)
		flagsSeen[callbacks] = flags;
	callbacks++;
}

static CGDisplayConfigRef begin(void)
{
	CGDisplayConfigRef config = NULL;
	CGBeginDisplayConfiguration(&config);
	return config;
}

static void transactions(CGDirectDisplayID display, CGDirectDisplayID unknown)
{
	row("option values", kCGConfigureForAppOnly == 0 && kCGConfigureForSession == 1 && kCGConfigurePermanently == 2);
	row("begin without storage", CGBeginDisplayConfiguration(NULL) == kCGErrorIllegalArgument);
	CGDisplayConfigRef config = NULL, other = NULL;
	row("begin", CGBeginDisplayConfiguration(&config) == kCGErrorSuccess && config != NULL);
	row("two transactions", CGBeginDisplayConfiguration(&other) == kCGErrorSuccess && other != config);
	row("cancel", CGCancelDisplayConfiguration(config) == kCGErrorSuccess);
	row("cancel the other", CGCancelDisplayConfiguration(other) == kCGErrorSuccess);
	row("cancel twice", CGCancelDisplayConfiguration(config) == kCGErrorIllegalArgument);
	row("cancel NULL", CGCancelDisplayConfiguration(NULL) == kCGErrorIllegalArgument);
	row("complete NULL", CGCompleteDisplayConfiguration(NULL, kCGConfigureForAppOnly) == kCGErrorIllegalArgument);

	CGDisplayModeRef mode = CGDisplayCopyDisplayMode(display);
	row("mode on NULL", CGConfigureDisplayWithDisplayMode(NULL, display, mode, NULL) == kCGErrorIllegalArgument);
	row("origin on NULL", CGConfigureDisplayOrigin(NULL, display, 0, 0) == kCGErrorIllegalArgument);
	row("mirror on NULL", CGConfigureDisplayMirrorOfDisplay(NULL, display, kCGNullDirectDisplay) == kCGErrorIllegalArgument);
	row("fade on NULL", CGConfigureDisplayFadeEffect(NULL, 0.1f, 0.1f, 0, 0, 0) == kCGErrorIllegalArgument);

	config = begin();
	row("mode of an unknown display", CGConfigureDisplayWithDisplayMode(config, unknown, mode, NULL) == kCGErrorIllegalArgument);
	row("NULL mode", CGConfigureDisplayWithDisplayMode(config, display, NULL, NULL) == kCGErrorIllegalArgument);
	row("present origin", CGConfigureDisplayOrigin(config, display, 0, 0) == kCGErrorSuccess);
	row("origin of an unknown display", CGConfigureDisplayOrigin(config, unknown, 0, 0) == kCGErrorIllegalArgument);
	row("no mirroring", CGConfigureDisplayMirrorOfDisplay(config, display, kCGNullDirectDisplay) == kCGErrorSuccess);
	row("mirror itself", CGConfigureDisplayMirrorOfDisplay(config, display, display) == kCGErrorRangeCheck);
	row("mirror an unknown display", CGConfigureDisplayMirrorOfDisplay(config, display, unknown) == kCGErrorSuccess);
	row("an unknown display mirrors", CGConfigureDisplayMirrorOfDisplay(config, unknown, display) == kCGErrorIllegalArgument);
	row("fade", CGConfigureDisplayFadeEffect(config, 0.1f, 0.1f, 0, 0, 0) == kCGErrorSuccess);
	row("negative fade", CGConfigureDisplayFadeEffect(config, -1, 0.1f, 0, 0, 0) == kCGErrorSuccess);
	row("cancel with changes", CGCancelDisplayConfiguration(config) == kCGErrorSuccess);

	CGDisplayRegisterReconfigurationCallback(reconfigured, NULL);
	row("complete nothing", CGCompleteDisplayConfiguration(begin(), kCGConfigureForAppOnly) == kCGErrorSuccess);
	row("nothing is reported", callbacks == 0);
	row("complete with an unknown option", CGCompleteDisplayConfiguration(begin(), 7) == kCGErrorSuccess);

	// With a second display this would move one.
	uint32_t count = 0;
	CGGetOnlineDisplayList(0, NULL, &count);
	if (count == 1) {
		CGRect bounds = CGDisplayBounds(display);
		config = begin();
		row("another origin for the only display", CGConfigureDisplayOrigin(config, display, 100, 50) == kCGErrorSuccess);
		row("complete it", CGCompleteDisplayConfiguration(config, kCGConfigureForAppOnly) == kCGErrorSuccess);
		row("begin and end are reported", callbacks == 2 && flagsSeen[0] == kCGDisplayBeginConfigurationFlag && flagsSeen[1] == 0);
		row("the display stays", CGRectEqualToRect(bounds, CGDisplayBounds(display)));
		row("cancel after complete", CGCancelDisplayConfiguration(config) == kCGErrorIllegalArgument);
	}
	CGDisplayRemoveReconfigurationCallback(reconfigured, NULL);

	config = begin();
	row("the current mode", CGConfigureDisplayWithDisplayMode(config, display, mode, NULL) == kCGErrorSuccess);
	row("complete the current mode", CGCompleteDisplayConfiguration(config, kCGConfigureForAppOnly) == kCGErrorSuccess);
	CGDisplayModeRef after = CGDisplayCopyDisplayMode(display);
	row("the mode stays", mode && after && CGDisplayModeGetIODisplayModeID(mode) == CGDisplayModeGetIODisplayModeID(after));
	CGDisplayModeRelease(after);
	CGDisplayModeRelease(mode);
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
	transactions(display, unknown);
	printf("%d failures\n", failures);
	return failures != 0;
}
