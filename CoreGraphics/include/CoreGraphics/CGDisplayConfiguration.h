#ifndef CGDISPLAYCONFIGURATION_H
#define CGDISPLAYCONFIGURATION_H

#import <CoreFoundation/CoreFoundation.h>
#import <CoreGraphics/CGDirectDisplay.h>
#import <CoreGraphics/CGDisplayFade.h>
#import <CoreGraphics/CGError.h>
#import <CoreGraphics/CGGeometry.h>

typedef CF_OPTIONS(uint32_t, CGDisplayChangeSummaryFlags) {
	kCGDisplayBeginConfigurationFlag  = (1 << 0),
	kCGDisplayMovedFlag               = (1 << 1),
	kCGDisplaySetMainFlag             = (1 << 2),
	kCGDisplaySetModeFlag             = (1 << 3),
	kCGDisplayAddFlag                 = (1 << 4),
	kCGDisplayRemoveFlag              = (1 << 5),
	kCGDisplayEnabledFlag             = (1 << 8),
	kCGDisplayDisabledFlag            = (1 << 9),
	kCGDisplayMirrorFlag              = (1 << 10),
	kCGDisplayUnMirrorFlag            = (1 << 11),
	kCGDisplayDesktopShapeChangedFlag = (1 << 12),
};

typedef void (*CGDisplayReconfigurationCallBack)(CGDirectDisplayID display, CGDisplayChangeSummaryFlags flags, void *userInfo);

typedef struct _CGDisplayConfigRef *CGDisplayConfigRef;

// The documentation gives no values; these are what macOS 26.7.3 (25G342) has:
// https://github.com/cristim/darling/actions/runs/51327658278
typedef CF_ENUM(uint32_t, CGConfigureOption) {
	kCGConfigureForAppOnly    = 0,
	kCGConfigureForSession    = 1,
	kCGConfigurePermanently   = 2,
};

CF_EXTERN_C_BEGIN

extern CGError CGBeginDisplayConfiguration(CGDisplayConfigRef *config);
extern CGError CGCompleteDisplayConfiguration(CGDisplayConfigRef config, CGConfigureOption option);
extern CGError CGCancelDisplayConfiguration(CGDisplayConfigRef config);
extern CGError CGConfigureDisplayWithDisplayMode(CGDisplayConfigRef config, CGDirectDisplayID display, CGDisplayModeRef mode, CFDictionaryRef options);
extern CGError CGConfigureDisplayOrigin(CGDisplayConfigRef config, CGDirectDisplayID display, int32_t x, int32_t y);
extern CGError CGConfigureDisplayMirrorOfDisplay(CGDisplayConfigRef config, CGDirectDisplayID display, CGDirectDisplayID master);
extern CGError CGConfigureDisplayFadeEffect(CGDisplayConfigRef config, CGDisplayFadeInterval fadeOutSeconds, CGDisplayFadeInterval fadeInSeconds, float fadeRed, float fadeGreen, float fadeBlue);

extern CGError CGDisplayRegisterReconfigurationCallback(CGDisplayReconfigurationCallBack callback, void *userInfo);
extern CGError CGDisplayRemoveReconfigurationCallback(CGDisplayReconfigurationCallBack callback, void *userInfo);
extern void CGRestorePermanentDisplayConfiguration(void);

CF_EXTERN_C_END

#endif /* CGDISPLAYCONFIGURATION_H */
