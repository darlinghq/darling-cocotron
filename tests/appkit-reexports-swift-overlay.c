/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * AppKit.framework re-exports /usr/lib/swift/libswiftAppKit.dylib, so a symbol of the Swift
 * AppKit overlay resolves when looked up through the AppKit image, and loading AppKit
 * loads the overlay image. Run in the x86_64 and arm64 guests alike.
 */
#include <dlfcn.h>
#include <mach-o/dyld.h>
#include <mach-o/loader.h>
#include <stdio.h>
#include <string.h>

#ifdef __LP64__
static int image_loaded(const char *suffix)
{
	size_t sl = strlen(suffix);
	for (uint32_t i = 0; i < _dyld_image_count(); i++) {
		const char *n = _dyld_get_image_name(i);
		size_t nl = n ? strlen(n) : 0;
		if (nl >= sl && strcmp(n + nl - sl, suffix) == 0)
			return 1;
	}
	return 0;
}

/* Whether the image whose path ends in image_suffix carries an LC_REEXPORT_DYLIB for the install name `reexported`.
 * dlsym through a handle can also see symbols of plain dependencies, so only the load command proves a re-export. */
static int image_reexports(const char *image_suffix, const char *reexported)
{
	size_t sl = strlen(image_suffix);
	for (uint32_t i = 0; i < _dyld_image_count(); i++) {
		const char *n = _dyld_get_image_name(i);
		size_t nl = n ? strlen(n) : 0;
		if (nl < sl || strcmp(n + nl - sl, image_suffix) != 0)
			continue;
		const struct mach_header_64 *mh = (const struct mach_header_64 *) _dyld_get_image_header(i);
		const struct load_command *lc = (const struct load_command *) (mh + 1);
		for (uint32_t c = 0; c < mh->ncmds; c++) {
			if (lc->cmd == LC_REEXPORT_DYLIB) {
				const struct dylib_command *dc = (const struct dylib_command *) lc;
				if (strcmp((const char *) dc + dc->dylib.name.offset, reexported) == 0)
					return 1;
			}
			lc = (const struct load_command *) ((const char *) lc + lc->cmdsize);
		}
	}
	return 0;
}
#endif

int main(void)
{
	int failures = 0;
	/* RTLD_FIRST limits dlsym to this image and what it re-exports, so a symbol found through it proves the re-export. */
	void *ak = dlopen("/System/Library/Frameworks/AppKit.framework/AppKit", RTLD_LAZY | RTLD_FIRST);
	if (!ak) {
		printf("FAIL: dlopen AppKit: %s\n", dlerror());
		return 1;
	}
#ifdef __LP64__
	/* The Swift overlays are built for 64-bit only; the 32-bit AppKit must merely keep loading. */
	if (!image_loaded("/usr/lib/swift/libswiftAppKit.dylib")) {
		printf("FAIL: libswiftAppKit.dylib was not loaded with AppKit\n");
		failures++;
	}
	if (!image_reexports("/AppKit.framework/Versions/C/AppKit", "/usr/lib/swift/libswiftAppKit.dylib")) {
		printf("FAIL: AppKit has no LC_REEXPORT_DYLIB for the Swift overlay\n");
		failures++;
	}
	/* NSApplicationMain(_:_:), an entry point of the Swift AppKit overlay that applications built with the macOS 15
	 * SDK bind to AppKit. */
	const char *sym = "$s6AppKit17NSApplicationMainys5Int32VAD_SpySpys4Int8VGSgGtF";
	if (!dlsym(ak, sym)) {
		printf("FAIL: %s not found through AppKit: %s\n", sym, dlerror());
		failures++;
	}
	/* The NSLayoutPriority conformance descriptor, which Xcode built with the macOS 14 SDK binds to AppKit.
	 * Through the RTLD_FIRST handle this dlsym fails without the LC_REEXPORT_DYLIB (a slot where the overlay is
	 * installed but AppKit does not re-export it). */
	const char *conf = "$sSo16NSLayoutPrioritya6AppKit01_cdD23NumericRawRepresentableACMc";
	if (!dlsym(ak, conf)) {
		printf("FAIL: %s not found through AppKit: %s\n", conf, dlerror());
		failures++;
	}
#endif
	if (failures == 0)
		printf("PASS: AppKit re-exports the Swift overlay\n");
	return failures != 0;
}
