#ifndef X11_IMAGE_H
#define X11_IMAGE_H

#include <X11/Xlib.h>
#include <X11/Xutil.h>

#ifdef __LP64__
extern int (XDestroyImage)(XImage *image);
#endif

/* The XDestroyImage() macro calls a pointer that the host's Xlib stored: host code, to an emulated 64-bit program.
 * 32-bit needs the macro: its bridge converts that pointer, and refuses the function, which Xutil.h hides. */
static inline void X11DestroyImage(XImage *image) {
#ifdef __LP64__
    (XDestroyImage)(image);
#else
    XDestroyImage(image);
#endif
}

#endif
