// CFLAGS: -framework Foundation -framework AppKit
//
// Copyright (C) 2026 Darling developers
//
// AppKit full screen, workspace, pasteboard and sharing service names.
// Values are what a public-API program printed for each constant on macOS 26.7.3.
// Each constant is declared here, so the program links only if the symbol is exported.
// Prints OK, or one line per failure with a non-zero exit status.

#import <Foundation/Foundation.h>
#include <stdio.h>

extern NSString *const NSFullScreenModeSetting;
extern NSString *const NSFullScreenModeWindowLevel;
extern NSString *const NSWorkspaceWillLaunchApplicationNotification;
extern NSString *const NSSoundPboardType;
extern NSString *const NSSharingServiceNamePostImageOnFlickr;
extern NSString *const NSSharingServiceNamePostVideoOnTudou;
extern NSString *const NSSharingServiceNamePostVideoOnVimeo;
extern NSString *const NSSharingServiceNamePostVideoOnYouku;
extern NSString *const NSSharingServiceNameUseAsDesktopPicture;
extern NSString *const NSSharingServiceNameUseAsFacebookProfileImage;
extern NSString *const NSSharingServiceNameUseAsLinkedInProfileImage;
extern NSString *const NSSharingServiceNameUseAsTwitterProfileImage;

int main(void)
{
	int failures = 0;
	setvbuf(stdout, NULL, _IONBF, 0);

	@autoreleasepool {
		const struct { const char *name; NSString *value; NSString *expected; } rows[] = {
			{ "NSFullScreenModeSetting", NSFullScreenModeSetting, @"NSFullScreenModeSetting" },
			{ "NSFullScreenModeWindowLevel", NSFullScreenModeWindowLevel, @"NSFullScreenModeWindowLevel" },
			{ "NSWorkspaceWillLaunchApplicationNotification", NSWorkspaceWillLaunchApplicationNotification, @"NSWorkspaceWillLaunchApplicationNotification" },
			{ "NSSoundPboardType", NSSoundPboardType, @"NSSoundPboardType" },
			{ "NSSharingServiceNamePostImageOnFlickr", NSSharingServiceNamePostImageOnFlickr, @"com.apple.share.Video.upload-image-Flickr" },
			{ "NSSharingServiceNamePostVideoOnTudou", NSSharingServiceNamePostVideoOnTudou, @"com.apple.share.Video.upload-Tudou" },
			{ "NSSharingServiceNamePostVideoOnVimeo", NSSharingServiceNamePostVideoOnVimeo, @"com.apple.share.Video.upload-Vimeo" },
			{ "NSSharingServiceNamePostVideoOnYouku", NSSharingServiceNamePostVideoOnYouku, @"com.apple.share.Video.upload-Youku" },
			{ "NSSharingServiceNameUseAsDesktopPicture", NSSharingServiceNameUseAsDesktopPicture, @"com.apple.share.System.set-desktop-image" },
			{ "NSSharingServiceNameUseAsFacebookProfileImage", NSSharingServiceNameUseAsFacebookProfileImage, @"com.apple.share.Facebook.set-profile-image" },
			{ "NSSharingServiceNameUseAsLinkedInProfileImage", NSSharingServiceNameUseAsLinkedInProfileImage, @"com.apple.share.LinkedIn.set-profile-image" },
			{ "NSSharingServiceNameUseAsTwitterProfileImage", NSSharingServiceNameUseAsTwitterProfileImage, @"com.apple.share.Twitter.set-profile-image" },
		};
		for (size_t i = 0; i < sizeof rows / sizeof rows[0]; i++) {
			if (![rows[i].value isEqualToString: rows[i].expected]) {
				printf("FAIL: %s is %s\n", rows[i].name, [rows[i].value UTF8String]);
				failures++;
			}
		}
	}

	if (!failures)
		printf("OK\n");
	return failures != 0;
}
