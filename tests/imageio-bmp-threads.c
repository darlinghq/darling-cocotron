// BMP files read by several threads at the same time: each thread has its own size and color.
// cc -o t imageio-bmp-threads.c -framework ImageIO -framework CoreGraphics -framework CoreFoundation
#include <CoreGraphics/CoreGraphics.h>
#include <ImageIO/ImageIO.h>
#include <pthread.h>
#include <stdio.h>
#include <string.h>

enum { kThreads = 4, kRounds = 400 };

static int put(unsigned char *file, int at, unsigned value, int bytes) {
    for (; bytes > 0; bytes--, value >>= 8)
        file[at++] = value & 0xff;
    return at;
}

static void *readMany(void *argument) {
    int number = (int) (long) argument, size = 16 + 8 * number, color = 50 * number + 40;
    static unsigned char files[kThreads][54 + 40 * 40 * 3];
    unsigned char *file = files[number];
    long wrong = 0;
    int length = put(file, 0, 'B' | 'M' << 8, 2);
    length = put(file, length + 8, 54, 4);
    length = put(file, length, 40, 4);
    length = put(file, length, size, 4);
    length = put(file, length, size, 4);
    length = put(file, length, 1, 2);
    put(file, length, 24, 2);
    memset(file + 54, color, size * size * 3);

    for (int round = 0; round < kRounds; round++) {
        unsigned char pixels[40 * 40 * 4] = {0};
        CFDataRef data = CFDataCreate(NULL, file, 54 + size * size * 3);
        CGImageSourceRef source = CGImageSourceCreateWithData(data, NULL);
        CGImageRef image = source ? CGImageSourceCreateImageAtIndex(source, 0, NULL) : NULL;
        int ok = image && CGImageGetWidth(image) == size && CGImageGetHeight(image) == size;
        if (ok) {
            CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
            CGContextRef context = CGBitmapContextCreate(pixels, size, size, 8, size * 4, space, kCGImageAlphaPremultipliedLast);
            CGContextDrawImage(context, CGRectMake(0, 0, size, size), image);
            for (int i = 0; i < size * size * 4; i++)
                ok &= pixels[i] == (i % 4 == 3 ? 255 : color);
            CGContextRelease(context);
            CGColorSpaceRelease(space);
        }
        wrong += !ok;
        if (image)
            CGImageRelease(image);
        if (source)
            CFRelease(source);
        CFRelease(data);
    }
    return (void *) wrong;
}

int main(void) {
    pthread_t threads[kThreads];
    long wrong = 0;
    for (long i = 0; i < kThreads; i++)
        pthread_create(&threads[i], NULL, readMany, (void *) i);
    for (int i = 0; i < kThreads; i++) {
        void *result;
        pthread_join(threads[i], &result);
        wrong += (long) result;
    }
    if (wrong)
        printf("FAIL: %ld of %d pictures are wrong\n", wrong, kThreads * kRounds);
    else
        puts("PASS: BMP threads");
    return wrong != 0;
}
