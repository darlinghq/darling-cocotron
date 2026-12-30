#include <CoreFoundation/CoreFoundation.h>
#include <dlfcn.h>
#include <stdio.h>

int main(void)
{
	const char *path = "/System/Library/Frameworks/CoreText.framework/Versions/A/CoreText";
	void *h = dlopen(path, RTLD_NOW | RTLD_FIRST);
	if (!h) {
		fprintf(stderr, "FAIL: dlopen %s: %s\n", path, dlerror());
		return 1;
	}

	CFStringRef *sym = (CFStringRef *)dlsym(h, "kCTFrameIntegerLineMetricsAttributeName");
	if (!sym || !*sym) {
		fprintf(stderr, "FAIL: missing or NULL kCTFrameIntegerLineMetricsAttributeName\n");
		return 1;
	}
	if (CFGetTypeID(*sym) != CFStringGetTypeID() || CFStringGetLength(*sym) == 0) {
		fprintf(stderr, "FAIL: kCTFrameIntegerLineMetricsAttributeName is not a non-empty CFString\n");
		return 1;
	}

	printf("PASS: coretext-integer-line-metrics\n");
	return 0;
}
