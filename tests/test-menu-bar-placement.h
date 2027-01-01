/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// Where strips are used and the window system places no menu bar window, the strips are the only menu. The fixtures
// that depend on that ask here.
#import <Foundation/Foundation.h>
#include <dlfcn.h>

static BOOL TestPlacesNoMenuBar(void) {
    BOOL (*places)(void) = dlsym(RTLD_DEFAULT, "_CGSNativeConnectionPlacesMenuBar");
    return places != NULL && !places();
}
