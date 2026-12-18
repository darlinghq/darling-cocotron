// Contract: O2Surface / CGBitmapContext backing buffers allocated with bytes == NULL
// are zero-initialized across sizes below, at, and above the 64 KiB demand-zero mmap
// threshold, page-fault lazily for sparse draws, support blended draws across resizes,
// snapshot creation, release callbacks, caller-owned buffers, and return physical pages
// via munmap on release.
#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <Onyx2D/O2Context_builtin.h>
#import <Onyx2D/O2Surface.h>
#import <dlfcn.h>
#import <mach/mach.h>
#import <stdint.h>
#import <stdio.h>
#import <stdlib.h>
#import <string.h>
#import <time.h>

static int g_failures = 0;

static void expect(int cond, const char *msg) {
    if (!cond) {
        fprintf(stderr, "FAIL: %s\n", msg);
        g_failures++;
    }
}

static long resident_bytes(void) {
    struct task_basic_info info;
    mach_msg_type_number_t n = TASK_BASIC_INFO_COUNT;
    if (task_info(mach_task_self(), TASK_BASIC_INFO, (task_info_t) &info, &n) != KERN_SUCCESS)
        return -1;
    return (long) info.resident_size;
}

static double now_ms(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return ts.tv_sec * 1000.0 + ts.tv_nsec / 1e6;
}

static void test_zero_init_sizes(CGColorSpaceRef space) {
    struct {
        size_t w;
        size_t h;
        size_t bpr;
        const char *label;
    } cases[] = {
        { 16, 16, 0, "16x16 (1 KiB, below threshold)" },
        { 64, 64, 0, "64x64 (16 KiB, below threshold)" },
        { 128, 128, 0, "128x128 (64 KiB, at threshold)" },
        { 300, 200, 1280, "300x200 bpr=1280 (256 KiB, above threshold)" },
        { 257, 257, 0, "257x257 (264196 B, non-page-multiple mmap)" },
        { 1440, 900, 0, "1440x900 (5.18 MiB, large window)" },
    };

    for (size_t i = 0; i < sizeof(cases) / sizeof(cases[0]); i++) {
        CGContextRef ctx = CGBitmapContextCreate(NULL, cases[i].w, cases[i].h, 8, cases[i].bpr, space, kCGImageAlphaPremultipliedLast);
        expect(ctx != NULL, cases[i].label);
        if (!ctx)
            continue;

        const uint8_t *bytes = (const uint8_t *) CGBitmapContextGetData(ctx);
        size_t rowBytes = CGBitmapContextGetBytesPerRow(ctx);
        expect(bytes != NULL, "pixel buffer non-NULL");
        expect(rowBytes >= cases[i].w * 4, "bytesPerRow >= width*4");

        size_t nonzero = 0;
        for (size_t y = 0; y < cases[i].h; y++) {
            const uint8_t *row = bytes + y * rowBytes;
            for (size_t x = 0; x < rowBytes; x++) {
                if (row[x] != 0)
                    nonzero++;
            }
        }
        if (nonzero != 0) {
            fprintf(stderr, "FAIL: %s had %zu non-zero bytes initially\n",
                    cases[i].label, nonzero);
            g_failures++;
        }
        CGContextRelease(ctx);
    }
}

static void test_sparse_draw_and_snapshot(CGColorSpaceRef space) {
    size_t w = 257;
    size_t h = 257;
    CGContextRef ctx = CGBitmapContextCreate(NULL, w, h, 8, 0, space, kCGImageAlphaPremultipliedLast);
    expect(ctx != NULL, "sparse draw context created");
    if (!ctx)
        return;

    CGContextSetRGBFillColor(ctx, 1.0, 0.0, 0.0, 1.0);
    CGContextFillRect(ctx, CGRectMake(20, 30, 40, 20));

    const uint8_t *data = (const uint8_t *) CGBitmapContextGetData(ctx);
    size_t bpr = CGBitmapContextGetBytesPerRow(ctx);

    // Quartz origin is bottom-left; bitmap row y=0 is top (user y=h-1).
    size_t topY = h - 30 - 20;
    size_t insideIdx = (topY + 10) * bpr + 40 * 4;
    expect(data[insideIdx + 0] == 255 && data[insideIdx + 1] == 0 && data[insideIdx + 2] == 0 && data[insideIdx + 3] == 255, "drawn pixel matches red RGBA");

    size_t paintedPixels = 0;
    for (size_t y = 0; y < h; y++) {
        for (size_t x = 0; x < w; x++) {
            const uint8_t *p = data + y * bpr + x * 4;
            if (p[0] || p[1] || p[2] || p[3])
                paintedPixels++;
        }
    }
    expect(paintedPixels == 40 * 20, "only drawn rectangle pixels are non-zero");

    CGImageRef snap = CGBitmapContextCreateImage(ctx);
    expect(snap != NULL, "CGBitmapContextCreateImage succeeded");

    // Mutate context after snapshot to ensure snapshot copied pixels.
    CGContextSetRGBFillColor(ctx, 0.0, 1.0, 0.0, 1.0);
    CGContextFillRect(ctx, CGRectMake(0, 0, w, h));

    if (snap) {
        CFDataRef copied = CGDataProviderCopyData(CGImageGetDataProvider(snap));
        expect(copied != NULL, "CGDataProviderCopyData returned snapshot data");
        if (copied) {
            const uint8_t *snapBytes = CFDataGetBytePtr(copied);
            expect(CFDataGetLength(copied) == (CFIndex) (bpr * h), "snapshot byte length matches");
            expect(snapBytes[0] == 0 && snapBytes[1] == 0 && snapBytes[2] == 0 && snapBytes[3] == 0, "snapshot corner remained transparent despite context overwrite");
            expect(snapBytes[insideIdx + 0] == 255 && snapBytes[insideIdx + 1] == 0, "snapshot interior remained red despite context overwrite");
            CFRelease(copied);
        }
        CGImageRelease(snap);
    }

    CGContextRelease(ctx);
}

struct ReleaseProbeState {
    int count;
    void *lastData;
    uint8_t firstByte;
    uint8_t midByte;
};

static void probe_release_callback(void *info, void *data) {
    struct ReleaseProbeState *st = (struct ReleaseProbeState *) info;
    st->count++;
    st->lastData = data;
    if (data != NULL) {
        const uint8_t *bytes = (const uint8_t *) data;
        st->firstByte = bytes[0];
        st->midByte = bytes[128 * 256 * 4 + 128 * 4];
    }
}

static void test_caller_owned_zero_dim_and_release_cb(CGColorSpaceRef space) {
    size_t bytesLen = 1440 * 100 * 4;
    uint8_t *callerBuf = (uint8_t *) calloc(1, bytesLen);
    expect(callerBuf != NULL, "caller buffer allocated");
    if (callerBuf) {
        callerBuf[0] = 0x5A;
        callerBuf[bytesLen - 1] = 0xA5;
        CGContextRef ctx = CGBitmapContextCreate(callerBuf, 1440, 100, 8, 1440 * 4, space, kCGImageAlphaPremultipliedLast);
        expect(ctx != NULL, "caller-owned context created");
        if (ctx) {
            expect(CGBitmapContextGetData(ctx) == callerBuf, "caller-owned pixel pointer preserved");
            CGContextRelease(ctx);
        }
        expect(callerBuf[0] == 0x5A && callerBuf[bytesLen - 1] == 0xA5, "caller buffer still accessible and uncorrupted after release");
        free(callerBuf);
    }

    struct ReleaseProbeState st = { 0, NULL, 0, 0 };
    CGContextRef ownedWithCb = CGBitmapContextCreateWithData(NULL, 256, 256, 8, 0, space, kCGImageAlphaPremultipliedLast, probe_release_callback, &st);
    expect(ownedWithCb != NULL, "CGBitmapContextCreateWithData(NULL, >=64KiB) created");
    if (ownedWithCb) {
        uint8_t *px = (uint8_t *) CGBitmapContextGetData(ownedWithCb);
        expect(px != NULL, "owned callback context pixel buffer non-NULL");
        if (px)
            px[128 * 256 * 4 + 128 * 4] = 0x5C;
        CGContextRelease(ownedWithCb);
        expect(st.count == 1 && st.lastData == px, "releaseCallback called once with owned mmap pointer before munmap");
        expect(st.firstByte == 0 && st.midByte == 0x5C, "owned mmap pixels still readable inside releaseCallback");
    }

    CGContextRef zeroW = CGBitmapContextCreate(NULL, 0, 10, 8, 0, space, kCGImageAlphaPremultipliedLast);
    if (zeroW)
        CGContextRelease(zeroW);
    CGContextRef zeroH = CGBitmapContextCreate(NULL, 10, 0, 8, 0, space, kCGImageAlphaPremultipliedLast);
    if (zeroH)
        CGContextRelease(zeroH);
    expect(1, "zero-dimension contexts did not crash");
}

static void test_surface_resize_and_blended_draw(CGColorSpaceRef space) {
    CGContextRef ctx = CGBitmapContextCreate(NULL, 256, 256, 8, 0, space, kCGImageAlphaPremultipliedLast);
    expect(ctx != NULL, "256x256 context for resize+blend created");
    if (!ctx)
        return;

    O2Context_builtin *builtinCtx = (O2Context_builtin *) ctx;
    O2Surface *surface = [builtinCtx surface];
    expect(surface != nil, "builtin context has surface");

    // Trigger blended draw + directBytes caching on the surface (both via
    // semi-transparent blend and via O2ContextDrawImage into another context).
    CGContextSetRGBFillColor(ctx, 1.0, 0.0, 0.0, 0.5);
    CGContextFillRect(ctx, CGRectMake(16, 16, 64, 64));

    CGContextRef probeDst = CGBitmapContextCreate(
            NULL, 64, 64, 8, 0, space, kCGImageAlphaPremultipliedLast);
    expect(probeDst != NULL, "probeDst context created");
    if (probeDst) {
        CGContextDrawImage(probeDst, CGRectMake(0, 0, 64, 64), (CGImageRef) surface);
        CGContextRelease(probeDst);
    }

    const void *origPtr = [surface directBytes];
    expect(origPtr == O2SurfaceGetPixelBytes(surface),
          "directBytes cached original mmap pointer before resize");

    // Resize 256x256 (256 KiB mmap) -> 512x512 (1 MiB mmap); must invalidate _directBytes
    // before munmapping origPtr and draw/blend safely afterwards without UAF/SIGSEGV.
    [builtinCtx setWidth: 512 height: 512 reallocateOnlyIfRequired: YES];
    uint8_t *p512 = (uint8_t *) O2SurfaceGetPixelBytes(surface);
    expect(p512 != NULL && p512 != origPtr && O2SurfaceGetWidth(surface) == 512 && O2SurfaceGetHeight(surface) == 512 && O2SurfaceGetBytesPerRow(surface) == 512 * 4, "512x512 resize replaced mmap buffer and updated dimensions");
    expect([surface directBytes] == p512 && [surface directData] != nil && [[surface directData] length] == 512 * 512 * 4, "O2Image directBytes/directData invalidated and refreshed after mmap resize");

    CGContextSetRGBFillColor(ctx, 0.0, 1.0, 0.0, 0.5);
    CGContextFillEllipseInRect(ctx, CGRectMake(100, 100, 120, 120));
    CGContextDrawImage(ctx, CGRectMake(256, 256, 64, 64), (CGImageRef) surface);

    size_t midIdx = (512 - 160) * O2SurfaceGetBytesPerRow(surface) + 160 * 4;
    expect(p512[midIdx + 1] > 0 && p512[midIdx + 3] > 0,
          "blended draw onto resized mmap surface succeeded cleanly");

    // Large mmap (512x512) -> Smaller mmap (256x256) with roir=NO reallocates down
    [builtinCtx setWidth: 256 height: 256 reallocateOnlyIfRequired: NO];
    uint8_t *p256 = (uint8_t *) O2SurfaceGetPixelBytes(surface);
    expect(p256 != NULL && p256 != p512 && O2SurfaceGetWidth(surface) == 256 && O2SurfaceGetHeight(surface) == 256 && O2SurfaceGetBytesPerRow(surface) == 256 * 4 && [surface directBytes] == p256, "roir=NO mmap shrink reallocated and refreshed directBytes");
    expect(p256[0] == 0 && p256[256 * 256 * 4 - 1] == 0, "shrunk 256x256 mmap buffer is freshly zeroed");

    // Large (256x256) -> Small (64x64) with roir=YES keeps buffer pointer & sets dims
    [builtinCtx setWidth: 64 height: 64 reallocateOnlyIfRequired: YES];
    expect(O2SurfaceGetPixelBytes(surface) == p256 && O2SurfaceGetWidth(surface) == 64 && O2SurfaceGetHeight(surface) == 64 && O2SurfaceGetBytesPerRow(surface) == 64 * 4, "roir=YES shrinks dimensions without reallocating");

    // Large -> Below threshold (32x32) with roir=NO moves to NSMutableData
    [builtinCtx setWidth: 32 height: 32 reallocateOnlyIfRequired: NO];
    uint8_t *p32 = (uint8_t *) O2SurfaceGetPixelBytes(surface);
    expect(p32 != NULL && p32 != p256 && O2SurfaceGetWidth(surface) == 32 && O2SurfaceGetHeight(surface) == 32 && O2SurfaceGetBytesPerRow(surface) == 32 * 4 && [surface directBytes] == p32, "roir=NO resized back below threshold and refreshed directBytes");
    if (p32) {
        size_t nonz = 0;
        for (size_t i = 0; i < 32 * 32 * 4; i++) {
            if (p32[i] != 0)
                nonz++;
        }
        expect(nonz == 0, "shrunk 32x32 buffer is freshly zeroed");
    }

    // Small (32x32) -> Large (256x256) transitions back from NSMutableData to mmap
    [builtinCtx setWidth: 256 height: 256 reallocateOnlyIfRequired: YES];
    uint8_t *pUp = (uint8_t *) O2SurfaceGetPixelBytes(surface);
    expect(pUp != NULL && pUp != p32 && [surface directBytes] == pUp,
          "grow below-threshold -> mmap refreshed pixelBytes and directBytes");

    CGContextRelease(ctx);
}

static void test_simultaneous_demand_zero_rss(CGColorSpaceRef space) {
    // 32 simultaneously live 1024x1024 O2Surface instances (4 MiB each = 128 MiB
    // virtual, inside libmalloc's medium magazine). Eager calloc/memset faults
    // all ~128 MiB into RSS; demand-zero mmap with one byte touched faults < 16 MiB.
    enum { Count = 32 };
    O2Surface *live[Count];
    for (int i = 0; i < Count; i++)
        live[i] = nil;

    long before = resident_bytes();
    expect(before >= 0, "task_info resident_size succeeded before simultaneous test");

    int created = 0;
    for (int i = 0; i < Count; i++) {
        live[i] = [[O2Surface alloc] initWithBytes: NULL width: 1024 height: 1024 bitsPerComponent: 8 bytesPerRow: 0 colorSpace: (O2ColorSpaceRef) space bitmapInfo: kO2ImageAlphaPremultipliedLast];
        expect(live[i] != nil, "simultaneous 1024x1024 O2Surface created");
        if (!live[i])
            break;
        created++;
        uint8_t *px = (uint8_t *) O2SurfaceGetPixelBytes(live[i]);
        if (px)
            px[0] = 0xAA;
    }

    long whileLive = resident_bytes();
    expect(whileLive >= 0, "task_info resident_size succeeded while 32 surfaces live");
    double live_delta_mb = (before >= 0 && whileLive >= 0)
            ? (whileLive - before) / 1048576.0
            : 1e9;
    printf("Live RSS delta (%d x 1024x1024 O2Surface = %d MiB virtual): %.2f MB\n",
           created, created * 4, live_delta_mb);
    expect(live_delta_mb < 16.0,
           "demand-zero paging keeps live RSS < 16 MB for 128 MiB virtual surfaces");

    for (int i = 0; i < Count; i++) {
        if (live[i])
            [live[i] release];
    }
}

static void test_rss_and_benchmark(CGColorSpaceRef space) {
    const int rss_rounds = 200;
    long mid_rss = -1;
    double sparse_t0 = now_ms();
    for (int i = 0; i < rss_rounds; i++) {
        CGContextRef ctx = CGBitmapContextCreate(NULL, 1440, 900, 8, 0, space, kCGImageAlphaPremultipliedLast);
        if (!ctx) {
            fprintf(stderr, "FAIL: 1440x900 context creation failed\n");
            g_failures++;
            break;
        }
        CGContextSetRGBFillColor(ctx, 0.25, 0.5, 0.75, 1.0);
        CGContextFillRect(ctx, CGRectMake(20, 20, 24, 24));
        CGContextRelease(ctx);
        if (i == rss_rounds / 2)
            mid_rss = resident_bytes();
    }
    double sparse_ms = now_ms() - sparse_t0;
    long end_rss = resident_bytes();
    expect(mid_rss >= 0 && end_rss >= 0, "task_info resident_size valid in RSS loop");
    double growth_mb = (mid_rss >= 0 && end_rss >= 0)
            ? (end_rss - mid_rss) / 1048576.0
            : 1e9;
    printf("RSS growth (200x 1440x900 sparse): %.2f MB\n", growth_mb);
    expect(growth_mb < 24.0, "RSS growth < 24 MB for 200 sparse 1440x900 surfaces");

    // Pure CGBitmapContext create+release microbenchmark (200x 1440x900 = 5.18 MiB each)
    double alloc_t0 = now_ms();
    for (int i = 0; i < 200; i++) {
        CGContextRef ctx = CGBitmapContextCreate(NULL, 1440, 900, 8, 0, space, kCGImageAlphaPremultipliedLast);
        if (!ctx) {
            fprintf(stderr, "FAIL: alloc benchmark context creation failed\n");
            g_failures++;
            break;
        }
        CGContextRelease(ctx);
    }
    double alloc_ms = now_ms() - alloc_t0;

    // Pure O2Surface create+release microbenchmark (200x 1440x900 = 5.18 MiB each)
    double surf_t0 = now_ms();
    for (int i = 0; i < 200; i++) {
        O2Surface *s = [[O2Surface alloc] initWithBytes: NULL width: 1440 height: 900 bitsPerComponent: 8 bytesPerRow: 0 colorSpace: (O2ColorSpaceRef) space bitmapInfo: kO2ImageAlphaPremultipliedLast];
        if (!s) {
            fprintf(stderr, "FAIL: O2Surface alloc benchmark failed\n");
            g_failures++;
            break;
        }
        [s release];
    }
    double surf_ms = now_ms() - surf_t0;
    printf("BENCH 200x1440x900_sparse_ms=%.2f 200x1440x900_alloc_release_ms=%.2f 200x1440x900_surface_only_ms=%.2f\n",
           sparse_ms, alloc_ms, surf_ms);
}

int main(void) {
    @autoreleasepool {
        Dl_info info;
        if (dladdr((const void *) O2SurfaceGetPixelBytes, &info) && info.dli_fname)
            printf("LOADED Onyx2D=%s\n", info.dli_fname);
        else
            printf("LOADED Onyx2D=<unknown>\n");

        CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
        expect(space != NULL, "DeviceRGB color space created");
        if (space) {
            test_zero_init_sizes(space);
            test_sparse_draw_and_snapshot(space);
            test_caller_owned_zero_dim_and_release_cb(space);
            test_surface_resize_and_blended_draw(space);
            test_simultaneous_demand_zero_rss(space);
            test_rss_and_benchmark(space);
            CGColorSpaceRelease(space);
        }
        printf(g_failures ? "FAIL (%d)\n" : "PASS\n", g_failures);
        return g_failures != 0;
    }
}
