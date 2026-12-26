// CFLAGS: -framework CoreData
// SPDX-License-Identifier: MIT
//
// CoreData.framework re-exports /usr/lib/swift/libswiftCoreData.dylib, so a symbol of the Swift
// CoreData overlay resolves when looked up through the CoreData image, and loading CoreData
// loads the overlay image. Run in the x86_64 and arm64 guests alike.
#include <dlfcn.h>
#include <mach-o/dyld.h>
#include <mach-o/loader.h>
#include <stdio.h>
#include <string.h>

#ifdef __LP64__
/* Matches by file name: DYLD_LIBRARY_PATH can load the overlay from another directory than its install name. */
static int image_loaded(const char *suffix)
{
	size_t sl = strlen(suffix);
	for (uint32_t i = 0; i < _dyld_image_count(); i++) {
		const char *n = _dyld_get_image_name(i);
		size_t nl = n ? strlen(n) : 0;
		if (nl >= sl && strcmp(n + nl - sl, suffix) == 0) {
			printf("image: %s\n", n);
			return 1;
		}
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
	void *ct = dlopen("/System/Library/Frameworks/CoreData.framework/CoreData", RTLD_LAZY);
	if (!ct) {
		printf("FAIL: dlopen CoreData: %s\n", dlerror());
		return 1;
	}
	{
		Dl_info info;
		void *symbol = dlsym(ct, "NSStoreTypeKey");
		if (symbol && dladdr(symbol, &info) && info.dli_fname)
			printf("CoreData image: %s\n", info.dli_fname);
		else
			printf("CoreData image: unknown\n");
	}
#ifdef __LP64__
	/* The Swift overlays are built for 64-bit only; the 32-bit CoreData must merely keep loading. */
	if (!image_loaded("/libswiftCoreData.dylib")) {
		printf("FAIL: libswiftCoreData.dylib was not loaded with CoreData\n");
		failures++;
	}
	if (!image_reexports("/CoreData.framework/Versions/A/CoreData", "/usr/lib/swift/libswiftCoreData.dylib")) {
		printf("FAIL: CoreData has no LC_REEXPORT_DYLIB for the Swift overlay\n");
		failures++;
	}
	/* Swift entry points that applications bind to the CoreData image: the generic performAndWait and fetch, the
	 * async perform(schedule:_:) and a CocoaError.Code getter. */
	const char *syms[] = {
		"$sSo22NSManagedObjectContextC8CoreDataE14performAndWaityxxyKXEKlF",
		"$sSo22NSManagedObjectContextC8CoreDataE7perform8schedule_xAbCE17ScheduledTaskTypeO_xyKctYaKlF",
		"$sSo22NSManagedObjectContextC8CoreDataE5fetchySayxGSo14NSFetchRequestCyxGKSo0gH6ResultRzlF",
		"$s10Foundation10CocoaErrorV8CoreDataE18migrationCancelledAC4CodeVvgZ",
	};
	for (unsigned i = 0; i < sizeof syms / sizeof *syms; i++) {
		if (!dlsym(ct, syms[i])) {
			printf("FAIL: %s not found through CoreData: %s\n", syms[i], dlerror());
			failures++;
		}
	}
#endif
	if (failures == 0)
		printf("PASS: CoreData re-exports the Swift overlay\n");
	return failures != 0;
}
