// Host test for CoreGraphics/X11.backend/X11Image.h: a 64-bit build destroys an XImage through the exported
// XDestroyImage, never through the pointer stored in the image. The test defines XDestroyImage itself, so it needs
// neither libX11 nor an X server. Use tests/x11-image-destroy.sh.
#include "../CoreGraphics/X11.backend/X11Image.h"
#include <stdio.h>

#ifndef __LP64__
#error "covers the 64-bit path only"
#endif

static int exportedCalls, pointerCalls;
static XImage *exportedImage, *pointerImage;

int (XDestroyImage)(XImage *image) {
    exportedCalls++;
    exportedImage = image;
    return 1;
}

static int storedDestroy(XImage *image) {
    pointerCalls++;
    pointerImage = image;
    return 1;
}

int main(void) {
    XImage image = {0};
    image.f.destroy_image = storedDestroy;
    X11DestroyImage(&image);

    int passed = exportedCalls == 1 && exportedImage == &image && pointerCalls == 0;
    printf("%s: exported calls %d, stored pointer calls %d\n", passed ? "PASS" : "FAIL", exportedCalls, pointerCalls);
    return !passed;
}
