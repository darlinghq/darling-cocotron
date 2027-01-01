// CFLAGS: -DDARLING=1 -fobjc-arc -framework AppKit
// NSImage as an object that NSItemProvider reads and writes.
//
// Documented: https://developer.apple.com/documentation/foundation/nsitemproviderreading and
// https://developer.apple.com/documentation/foundation/nsitemproviderwriting
// The readable types and the error for unreadable data are black-box observations on macOS 26.7.3.
//
// On macOS, build without -DDARLING=1.
#import <AppKit/AppKit.h>

static int failures;
#define CHECK(c) do { if (!(c)) { failures++; printf("FAIL line %d: %s\n", __LINE__, #c); } } while (0)

static void await(void (^start)(void (^done)(void)))
{
    dispatch_semaphore_t finished = dispatch_semaphore_create(0);
    start(^{ dispatch_semaphore_signal(finished); });
    CHECK(dispatch_semaphore_wait(finished, dispatch_time(DISPATCH_TIME_NOW, 10 * NSEC_PER_SEC)) == 0);
}

static NSItemProvider *provider(NSString *type, NSData *data)
{
    NSItemProvider *provider = [NSItemProvider new];
    [provider registerDataRepresentationForTypeIdentifier:type visibility:NSItemProviderRepresentationVisibilityAll
                                              loadHandler:^NSProgress *(void (^done)(NSData *, NSError *)) {
                                                  done(data, nil);
                                                  return nil;
                                              }];
    return provider;
}

static NSImage *load(NSItemProvider *provider, NSInteger *code)
{
    __block NSImage *image = nil;
    await(^(void (^done)(void)) {
        [provider loadObjectOfClass:NSImage.class completionHandler:^(id object, NSError *error) {
            image = object;
            *code = error.code;
            done();
        }];
    });
    return image;
}

static NSBitmapImageRep *bitmap(NSInteger width, NSInteger height)
{
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:width pixelsHigh:height bitsPerSample:8
        samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
    memset(rep.bitmapData, 0xFF, rep.bytesPerRow * height);
    return rep;
}

static NSData *loadData(NSItemProvider *provider, NSString *type)
{
    __block NSData *data = nil;
    await(^(void (^done)(void)) {
        [provider loadDataRepresentationForTypeIdentifier:type completionHandler:^(NSData *loaded, NSError *error) {
            data = loaded;
            done();
        }];
    });
    return data;
}

int main(void)
{
    @autoreleasepool {
        NSBitmapImageRep *rep = bitmap(4, 3);
        NSDictionary *samples = @{@"public.png": [rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}],
                                  @"public.jpeg": [rep representationUsingType:NSBitmapImageFileTypeJPEG properties:@{}],
                                  @"public.tiff": rep.TIFFRepresentation};
        CHECK([NSImage conformsToProtocol:@protocol(NSItemProviderReading)] && [NSImage conformsToProtocol:@protocol(NSItemProviderWriting)]);
        NSArray *readable = NSImage.readableTypeIdentifiersForItemProvider;
        NSMutableSet *bitmapTypes = [NSMutableSet setWithArray:NSImage.imageTypes];
        [bitmapTypes minusSet:[NSSet setWithObjects:@"com.adobe.pdf", @"public.svg-image", nil]];
        CHECK([[NSSet setWithArray:readable] isEqual:bitmapTypes]);
        CHECK([[readable subarrayWithRange:NSMakeRange(0, 3)] isEqual:(@[@"public.jpeg", @"public.png", @"com.compuserve.gif"])]);
        CHECK(![NSImage.readableTypeIdentifiersForItemProvider containsObject:@"public.image"]);
        NSInteger code = 0;
        for (NSString *type in samples) {
            NSItemProvider *good = provider(type, samples[type]);
            CHECK([good canLoadObjectOfClass:NSImage.class]);
            NSImage *image = load(good, &code);
            CHECK(image.representations.count == 1 && NSEqualSizes(image.size, NSMakeSize(4, 3)));
            CHECK(load(provider(type, [@"text" dataUsingEncoding:NSUTF8StringEncoding]), &code) == nil && code == NSItemProviderUnavailableCoercionError);
        }
        CHECK(![provider(@"public.image", rep.TIFFRepresentation) canLoadObjectOfClass:NSImage.class]);

        NSImage *image = [[NSImage alloc] initWithSize:NSMakeSize(4, 3)];
        [image addRepresentation:rep];
        NSItemProvider *written = [[NSItemProvider alloc] initWithObject:image];
        for (NSString *type in samples) {
            CHECK([written.registeredTypeIdentifiers containsObject:type]);
            CHECK(NSEqualSizes([[NSImage alloc] initWithData:loadData(written, type)].size, NSMakeSize(4, 3)));
        }
        CHECK(NSEqualSizes(load(written, &code).size, NSMakeSize(4, 3)));

        // The order of the class decides. In Darling this needs darling-foundation #549; before it, the order of the
        // registrations decided.
        NSItemProvider *two = provider(@"public.tiff", bitmap(8, 6).TIFFRepresentation);
        [two registerDataRepresentationForTypeIdentifier:@"public.png" visibility:NSItemProviderRepresentationVisibilityAll
                                             loadHandler:^NSProgress *(void (^done)(NSData *, NSError *)) {
                                                 done(samples[@"public.png"], nil);
                                                 return nil;
                                             }];
        CHECK(NSEqualSizes(load(two, &code).size, NSMakeSize(4, 3)));

#ifdef DARLING
        // This implementation writes each type in its own format, from the bitmap with the most pixels.
        const unsigned char start[][2] = {{0x89, 'P'}, {0xFF, 0xD8}};
        NSBitmapImageRep *large = bitmap(8, 6);
        large.size = rep.size;
        memset(large.bitmapData, 0x80, 4); // half transparent
        [image addRepresentation:large];
        for (int i = 0; i < 2; i++) {
            NSData *data = loadData(written, i ? @"public.jpeg" : @"public.png");
            CHECK(data.length > 2 && memcmp(data.bytes, start[i], 2) == 0 && [(NSImageRep *)[NSBitmapImageRep imageRepWithData:data] pixelsWide] == 8);
        }
        for (NSString *type in @[@"public.png", @"public.tiff"]) {
            CGFloat least = 1;
            for (NSBitmapImageRep *page in [NSBitmapImageRep imageRepsWithData:loadData(written, type)])
                least = MIN(least, [page colorAtX:0 y:0].alphaComponent);
            CHECK(least > 0.4 && least < 0.6);
        }
        __block NSError *reported = nil;
        [image loadDataWithTypeIdentifier:@"com.compuserve.gif" forItemProviderCompletionHandler:^(NSData *data, NSError *e) { reported = data ? nil : e; }];
        CHECK(reported.code == NSItemProviderItemUnavailableError);
#endif
    }
    printf("%s\n", failures ? "FAIL" : "PASS");
    return failures != 0;
}
