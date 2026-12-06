// CGImageCreateWithImageInRect(NULL, rect) returns NULL (CoreGraphics creation functions answer NULL for
// invalid input; the function used to read the width of a NULL image and crash).
#include <CoreGraphics/CoreGraphics.h>
#include <stdio.h>

int main(void) {
    CGImageRef crop = CGImageCreateWithImageInRect(NULL, CGRectMake(0, 0, 10, 10));
    if (crop != NULL) {
        fprintf(stderr, "FAIL: a crop of a NULL image is not NULL\n");
        CGImageRelease(crop);
        return 1;
    }
    puts("PASS");
    return 0;
}
