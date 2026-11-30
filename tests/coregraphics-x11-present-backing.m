/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// -[CGSWindow presentBackingBytes:...] on the X11 backend, without AppKit: a toplevel window shows a backing whose
// rows are padded (bytesPerRow larger than width * 4), and it shows the pixels where they are. The top half of the
// backing is red, the bottom half blue and the padding of every row green, so a window that reads the rows with a
// wrong stride or height shows green or the wrong colours. Xlib's XCreateImage() and XPutImage() take more than
// eight arguments; a backing presented with garbage in the last of them used to crash the process.
// The X side is checked by coregraphics-x11-present-backing.sh, which reads the window's pixels: the program prints
// WINDOW <id> and READY after it presented, and waits for the file go in the directory it is given.
// Usage: coregraphics-x11-present-backing <directory>
// Build: clang -framework Foundation -framework CoreGraphics coregraphics-x11-present-backing.m (no ARC)
#import <Foundation/Foundation.h>
#include <CoreGraphics/CoreGraphics.h>
#include <dlfcn.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

typedef struct {
    CGRect frame;
    bool unmanaged;
    bool translucent;
} ToplevelAttributes;

@protocol ToplevelWindow
- (CGError) orderWindow: (int) place relativeTo: (id) other;
- (void *) nativeWindow;
- (BOOL) presentBackingBytes: (const void *) bytes
                       width: (size_t) width
                      height: (size_t) height
                 bytesPerRow: (size_t) rowBytes
                      damage: (CGRect) damage
                      opaque: (BOOL) opaque
                       owner: (id) owner;
@end

enum { Width = 64, Height = 48, Pad = 8 };

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc != 2)
            return 2;
        id<ToplevelWindow> (*newToplevel)(const ToplevelAttributes *) = dlsym(RTLD_DEFAULT, "_CGSNewToplevelWindow");
        if (!newToplevel) {
            printf("FAIL: the toplevel window functions are missing\n");
            return 1;
        }
        ToplevelAttributes attributes = {CGRectMake(100, 100, Width, Height), true, false};
        id<ToplevelWindow> window = newToplevel(&attributes);
        if (window == nil) {
            printf("SKIP: this window system makes no toplevel windows\n");
            return 0;
        }
        [window orderWindow: 1 relativeTo: nil];
        usleep(500000);

        size_t rowBytes = (Width + Pad) * 4;
        NSMutableData *backing = [NSMutableData dataWithLength: rowBytes * Height];
        uint32_t *pixels = [backing mutableBytes];
        for (int y = 0; y < Height; y++)
            for (int x = 0; x < Width + Pad; x++)
                pixels[y * (Width + Pad) + x] = x >= Width ? 0x0000ff00 : (y < Height / 2 ? 0x00ff0000 : 0x000000ff);
        BOOL shown = [window presentBackingBytes: [backing bytes]
                                           width: Width
                                          height: Height
                                     bytesPerRow: rowBytes
                                          damage: CGRectMake(0, 0, Width, Height)
                                          opaque: YES
                                           owner: backing];
        printf("%s: the backing is presented\n", shown ? "PASS" : "FAIL");
        printf("WINDOW %lu\n", (unsigned long) [window nativeWindow]);
        printf("READY\n");
        fflush(stdout);
        char path[1024];
        snprintf(path, sizeof(path), "%s/go", argv[1]);
        for (int i = 0; i < 1200 && access(path, F_OK) != 0; i++)
            usleep(100000);
        return shown ? 0 : 1;
    }
}
