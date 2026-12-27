#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#include <objc/runtime.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

// Form XObjects of a page that draw themselves, nest deeply, hold a surplus q or Q, or raise, drawn
// into a bitmap (ISO 32000-1 8.4.2, 8.10, 11.4.7). Exits non-zero on failure.

static int failures;
static unsigned char pixels[10 * 20 * 4];

static NSString *stream(NSString *entries, NSString *content) {
    return [NSString stringWithFormat:@"<< %@ /Length %lu >>\nstream\n%@\nendstream",
        entries, (unsigned long)[content length], content];
}

static NSString *form(NSString *entries, NSString *content) {
    return stream([@"/Type /XObject /Subtype /Form /BBox [0 0 20 10] " stringByAppendingString:entries], content);
}

// Resources that name objects: "/A 5 0 R /B 6 0 R".
static NSString *uses(NSString *names) {
    return [NSString stringWithFormat:@"/Resources << /XObject << %@ >> >>", names];
}

// One page of 20 by 10. Object 4 is its content, the extra ones are objects 5 and on.
static CGPDFDocumentRef openPDF(NSString *content, NSString *resources, NSArray *extra) {
    NSMutableArray *objects = [NSMutableArray arrayWithObjects:
        @"<< /Type /Catalog /Pages 2 0 R >>",
        @"<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
        [NSString stringWithFormat:
            @"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 20 10] /Contents 4 0 R /Resources << %@ >> >>", resources],
        stream(@"", content), nil];
    [objects addObjectsFromArray:extra];
    NSMutableString *file = [NSMutableString stringWithString:@"%PDF-1.5\n"];
    NSMutableString *table = [NSMutableString stringWithFormat:@"xref\n0 %lu\n0000000000 65535 f \n",
        (unsigned long)[objects count] + 1];
    for (NSUInteger i = 0; i < [objects count]; i++) {
        [table appendFormat:@"%010lu 00000 n \n", (unsigned long)[file length]];
        [file appendFormat:@"%lu 0 obj\n%@\nendobj\n", (unsigned long)i + 1, [objects objectAtIndex:i]];
    }
    NSUInteger xref = [file length];
    [file appendFormat:@"%@trailer\n<< /Size %lu /Root 1 0 R >>\nstartxref\n%lu\n%%%%EOF\n",
        table, (unsigned long)[objects count] + 1, (unsigned long)xref];
    NSData *data = [file dataUsingEncoding:NSASCIIStringEncoding];
    CGDataProviderRef provider = CGDataProviderCreateWithCFData((CFDataRef)data);
    CGPDFDocumentRef document = CGPDFDocumentCreateWithProvider(provider);
    CGDataProviderRelease(provider);
    return document;
}

static CGContextRef whiteContext(void) {
    memset(pixels, 0xFF, sizeof(pixels));
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(pixels, 20, 10, 8, 20 * 4, space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    return context;
}

// NO when drawing the page raised.
static BOOL drawPage(CGContextRef context, NSString *content, NSString *resources, NSArray *extra) {
    CGPDFDocumentRef document = openPDF(content, resources, extra);
    BOOL drawn = YES;
    @try {
        CGContextDrawPDFPage(context, CGPDFDocumentGetPage(document, 1));
    } @catch (NSException *exception) {
        drawn = NO;
    }
    CGPDFDocumentRelease(document);
    return drawn;
}

static void draw(int line, NSString *content, NSString *resources, NSArray *extra) {
    CGContextRef context = whiteContext();
    if (!drawPage(context, content, resources, extra)) {
        printf("FAIL line %d: raised\n", line);
        failures++;
    }
    CGContextRelease(context);
}
#define DRAW(content, resources, ...) draw(__LINE__, content, resources, [NSArray arrayWithObjects:__VA_ARGS__, nil])

// The pixel that has (x, y) of the page as its lower left corner.
static void expect(int line, int x, int y, const char *color) {
    const unsigned char *p = pixels + ((9 - y) * 20 + x) * 4;
    char got[7];
    snprintf(got, sizeof(got), "%02x%02x%02x", p[0], p[1], p[2]);
    if (strcmp(got, color) != 0) {
        printf("FAIL line %d: %s at %d %d, expected %s\n", line, got, x, y, color);
        failures++;
    }
}
#define AT(x, y, color) expect(__LINE__, x, y, color)

#define RED "ff0000"
#define GREEN "00ff00"
#define BLUE "0000ff"
#define BLACK "000000"
#define WHITE "ffffff"
#define SQUARE @"1 0 0 rg 0 0 2 2 re f"
// a neighbour, drawn after what is tested
#define NEIGHBOUR @" 0 0 1 rg 18 0 2 2 re f"

static void testCycles(void) {
    // the form draws itself further to the right
    DRAW(@"/Fm Do" NEIGHBOUR, @"/XObject << /Fm 5 0 R >>",
        form(uses(@"/Me 5 0 R"), SQUARE @" q 1 0 0 1 4 0 cm /Me Do Q"));
    AT(1, 1, RED);
    AT(5, 1, WHITE);
    AT(19, 1, BLUE);
    // two that draw each other
    DRAW(@"/A Do" NEIGHBOUR, @"/XObject << /A 5 0 R >>",
        form(uses(@"/B 6 0 R"), SQUARE @" q 1 0 0 1 4 0 cm /B Do Q"),
        form(uses(@"/A 5 0 R"), @"0 1 0 rg 0 0 2 2 re f q 1 0 0 1 4 0 cm /A Do Q"));
    AT(1, 1, RED);
    AT(5, 1, GREEN);
    AT(9, 1, WHITE);
    AT(19, 1, BLUE);
}

// count forms, objects 5 and on, each drawing the next one `times` times; the last one paints a square.
static NSMutableArray *chain(int count, int times) {
    NSMutableArray *forms = [NSMutableArray array];
    for (int i = 0; i < count - 1; i++)
        [forms addObject:form(uses([NSString stringWithFormat:@"/N %d 0 R", 6 + i]),
            times == 2 ? @"/N Do /N Do" : @"/N Do")];
    [forms addObject:form(@"", SQUARE)];
    return forms;
}

static void testDepth(void) {
    draw(__LINE__, @"/F Do" NEIGHBOUR, @"/XObject << /F 5 0 R >>", chain(32, 1));
    AT(1, 1, RED);
    AT(19, 1, BLUE);
    draw(__LINE__, @"/F Do" NEIGHBOUR, @"/XObject << /F 5 0 R >>", chain(33, 1));
    AT(1, 1, WHITE);
    AT(19, 1, BLUE);
    // 18 forms that draw the next one twice ask for 2^18 nested draws, more than the limit. Each draw costs an operator
    // table, a scanner and a saved graphics state, so the 100000 that are made take a few seconds (not measured).
    NSMutableArray *forms = chain(18, 2);
    // objects 23 and 24: a form, and the form that it draws
    [forms addObject:form(uses(@"/M 24 0 R"), @"/M Do")];
    [forms addObject:form(@"", SQUARE)];
    draw(__LINE__, @"/F Do q 1 0 0 1 4 0 cm /Leaf Do Q q 1 0 0 1 8 0 cm /G Do Q" NEIGHBOUR,
        @"/XObject << /F 5 0 R /Leaf 22 0 R /G 23 0 R >>", forms);
    AT(1, 1, RED);
    // what the page draws itself afterwards is not limited, what a form draws is
    AT(5, 1, RED);
    AT(9, 1, WHITE);
    AT(19, 1, BLUE);
}

// Comes after testDepth: the limit on nested forms is per drawing.
static void testRepeatedForms(void) {
    DRAW(@"/A Do /B Do", @"/XObject << /A 5 0 R /B 6 0 R >>",
        form(uses(@"/L 7 0 R"), @"/L Do q 1 0 0 1 4 0 cm /L Do Q"),
        form(uses(@"/L 7 0 R"), @"q 1 0 0 1 8 0 cm /L Do Q"),
        form(@"", SQUARE));
    AT(1, 1, RED);
    AT(5, 1, RED);
    AT(9, 1, RED);
}

static void testUnbalancedStates(void) {
    // a surplus Q in a form
    DRAW(@"q 2 0 0 2 0 0 cm 0 1 0 rg /Fm Do 6 0 2 2 re f Q", @"/XObject << /Fm 5 0 R >>",
        form(@"", @"Q " SQUARE));
    AT(1, 1, RED);
    AT(13, 3, GREEN);
    AT(7, 1, WHITE);
    // a q without its Q in a form
    DRAW(@"0 1 0 rg /Fm Do 6 0 2 2 re f", @"/XObject << /Fm 5 0 R >>",
        form(@"/Matrix [3 0 0 3 0 0]", @"q 1 0 0 rg"));
    AT(7, 1, GREEN);
    // a surplus Q in a soft mask group
    DRAW(@"/GS gs " SQUARE, @"/ExtGState << /GS << /SMask << /S /Alpha /G 5 0 R >> >> >>",
        form(@"/Group << /S /Transparency >>", @"Q Q 0 0 20 10 re f"));
    AT(1, 1, RED);

    // a surplus Q of the page does not reach the states of the caller
    CGContextRef context = whiteContext();
    CGContextSaveGState(context);
    CGContextTranslateCTM(context, 4, 0);
    CGContextSetRGBFillColor(context, 0, 1, 0, 1);
    drawPage(context, @"Q " SQUARE, @"", [NSArray array]);
    CGContextFillRect(context, CGRectMake(0, 4, 2, 2));
    AT(5, 5, GREEN);
    CGContextRestoreGState(context);
    CGContextRelease(context);
}

static void testSoftMaskRecursion(void) {
    // The group paints at half alpha, masked by itself. Drawn once its mask is one half; drawn again inside itself
    // each level halves it, and the four gs ask for 4^8 masks.
    DRAW(@"/GS gs " SQUARE, @"/ExtGState << /GS << /SMask << /S /Alpha /G 5 0 R >> >> >>",
        form(@"/Group << /S /Transparency >> "
             @"/Resources << /ExtGState << /GS << /ca 0.5 /SMask << /S /Alpha /G 5 0 R >> >> >> >>",
            @"/GS gs /GS gs /GS gs /GS gs 0 0 20 10 re f"));
    const unsigned char *p = pixels + (8 * 20 + 1) * 4;
    if (p[0] != 0xFF || p[1] < 0x70 || p[1] > 0x90) {
        printf("FAIL: self-masking group: %02x%02x%02x\n", p[0], p[1], p[2]);
        failures++;
    }
}

static void raiseForImage(id self, SEL _cmd, void *image, CGRect rect) {
    [NSException raise:NSGenericException format:@"image"];
}

#define IMAGE @"BI /W 1 /H 1 /CS /G /BPC 8 ID x\nEI"

// An image that cannot be drawn is made of the context's own method, for the time of one page. NO when it raised.
static BOOL drawRaising(CGContextRef context, NSString *content, NSString *resources, NSString *object) {
    Method method = class_getInstanceMethod(object_getClass((id)context), sel_registerName("drawImage:inRect:"));
    IMP original = method_setImplementation(method, (IMP)raiseForImage);
    BOOL drawn = drawPage(context, content, resources, [NSArray arrayWithObject:object]);
    method_setImplementation(method, original);
    return drawn;
}

// The form's layer is composited with the same method, so it raises a second time.
static void testRaisingForm(void) {
    CGContextRef context = whiteContext();
    CGContextTranslateCTM(context, 4, 0);
    CGContextClipToRect(context, CGRectMake(0, 0, 12, 10));
    CGContextSetRGBFillColor(context, 0, 0, 1, 1);
    CGAffineTransform ctm = CGContextGetCTM(context);
    CGRect clip = CGContextGetClipBoundingBox(context);
    BOOL drawn = drawRaising(context, @"/GS gs 1 0 0 rg /Fm Do",
        @"/ExtGState << /GS << /ca 0.5 >> >> /XObject << /Fm 5 0 R >>",
        form(@"/Matrix [0.25 0 0 0.25 0 0] /Group << /S /Transparency >>", @"q 2 0 0 2 0 0 cm " IMAGE));
    if (drawn || !CGAffineTransformEqualToTransform(CGContextGetCTM(context), ctm)
            || !CGRectEqualToRect(CGContextGetClipBoundingBox(context), clip)) {
        printf("FAIL: raising form: drawn %d, scale %g, clip width %g\n", drawn,
            (double)CGContextGetCTM(context).a, (double)CGContextGetClipBoundingBox(context).size.width);
        failures++;
    }
    CGContextFillRect(context, CGRectMake(-4, 0, 20, 2));
    // the caller's colour, not in the form's layer, inside the caller's clip only
    AT(5, 1, BLUE);
    AT(15, 1, BLUE);
    AT(3, 1, WHITE);
    AT(17, 1, WHITE);
    CGContextRelease(context);
}

// More raises inside a mask group than soft masks may nest.
static void testRaisingSoftMask(void) {
    CGContextRef context = whiteContext();
    for (int i = 0; i < 9; i++) {
        if (drawRaising(context, @"/GS gs", @"/ExtGState << /GS << /SMask << /S /Alpha /G 5 0 R >> >> >>",
                form(@"/Group << /S /Transparency >>", IMAGE))) {
            printf("FAIL: the mask group did not raise\n");
            failures++;
        }
    }
    CGContextRelease(context);
    // the mask lets the left half through
    DRAW(@"/GS gs 1 0 0 rg 0 0 20 10 re f", @"/ExtGState << /GS << /SMask << /S /Alpha /G 5 0 R >> >> >>",
        form(@"/Group << /S /Transparency >>", @"0 0 10 10 re f"));
    AT(1, 1, RED);
    AT(15, 1, WHITE);
}

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    setvbuf(stdout, NULL, _IONBF, 0);
    alarm(120);
    testCycles();
    testDepth();
    testRepeatedForms();
    testUnbalancedStates();
    testSoftMaskRecursion();
    testRaisingForm();
    testRaisingSoftMask();
    [pool drain];
    if (failures) {
        printf("FAIL: %d checks\n", failures);
        return 1;
    }
    puts("PDF form limits passed");
    return 0;
}
