#import <Foundation/Foundation.h>
#include <dlfcn.h>
#include <stdio.h>

int main(void)
{
	@autoreleasepool {
		const char *path = "/System/Library/Frameworks/QuartzCore.framework/Versions/A/QuartzCore";
		void *h = dlopen(path, RTLD_NOW | RTLD_FIRST);
		if (!h) {
			fprintf(stderr, "FAIL: dlopen %s: %s\n", path, dlerror());
			return 1;
		}

		int failures = 0;
#ifdef __OBJC2__
		if (!dlsym(h, "OBJC_CLASS_$_CARemoteExternalEffect")) {
			fprintf(stderr, "FAIL: missing OBJC_CLASS_$_CARemoteExternalEffect\n");
			failures++;
		}
#endif
		Class cls = NSClassFromString(@"CARemoteExternalEffect");
		if (![NSStringFromClass([cls superclass]) isEqualToString:@"CARemoteEffect"] ||
			[[cls superclass] superclass] != [NSObject class]) {
			fprintf(stderr, "FAIL: CARemoteExternalEffect is not a CARemoteEffect\n");
			failures++;
		}
		if (!cls || ![cls isSubclassOfClass:[NSObject class]]) {
			fprintf(stderr, "FAIL: NSClassFromString(CARemoteExternalEffect) invalid\n");
			failures++;
		} else {
			id obj = [[cls alloc] init];
			if (!obj) {
				fprintf(stderr, "FAIL: [[CARemoteExternalEffect alloc] init] returned nil\n");
				failures++;
			}
			[obj release];
		}

		if (failures != 0)
			return 1;
		printf("PASS: quartzcore-remote-external-effect\n");
		return 0;
	}
}
