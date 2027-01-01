// The presentation state of a process, as plain C for the C sources of the frameworks above CoreGraphics
#ifndef CGSPRESENTATION_H_
#define CGSPRESENTATION_H_

#include <stdbool.h>

#ifdef __cplusplus
extern "C" {
#endif

// The presentation options of this process, with the values of AppKit's NSApplicationPresentationOptions: the one
// state behind the calls of AppKit and of HIToolbox that hide or show the menu bar and the Dock. A change wakes the
// main run loop.
unsigned long _CGSPresentationOptions(void);
void _CGSSetPresentationOptions(unsigned long options);
// Whether this process shows no menu bar, along the screen's edge or inside a window: its presentation options hide
// or auto-hide it, or it captured a display, which then belongs to what it draws there.
bool _CGSMenuBarHidden(void);

#ifdef __cplusplus
}
#endif

#endif
