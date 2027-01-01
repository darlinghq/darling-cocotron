#import <AppKit/AppKitExport.h>
#import <Foundation/Foundation.h>

@class NSView;

// Stand-ins for private AppKit functions that SwiftUI calls at launch. Values are marked
// "observed" (black-box probe on macOS 26.1) or GUESS where each is defined.
APPKIT_EXPORT NSInteger NSColorGetUserAccentColor(void);
APPKIT_EXPORT NSInteger NSViewGetEffectiveVibrantBlendingStyle(NSView *view);
APPKIT_EXPORT id _NSUpdateCycleRegisterIdleObserver(id observer);
