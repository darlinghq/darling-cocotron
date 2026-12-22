// CGColorSpaceCreateCalibratedGray, CGColorSpaceCreateCalibratedRGB and CGColorSpaceCreateLab make the calibrated gray,
// calibrated RGB and Lab colour spaces (declared in CGColorSpace.h):
// https://developer.apple.com/documentation/coregraphics/1408954-cgcolorspacecreatecalibratedgray
// https://developer.apple.com/documentation/coregraphics/1408953-cgcolorspacecreatecalibratedrgb
// https://developer.apple.com/documentation/coregraphics/1408952-cgcolorspacecreatelab
// A calibrated gray space has the monochrome model and one component, a calibrated RGB space the RGB model and three, a
// Lab space the Lab model and three. Darling's choice, not documented: the parameters tell two spaces apart, spaces made
// from the same parameters are equal and spaces made from other ones are not. The private CGColorSpaceGetType answers
// 3, 4 and 5 for them.
#include <CoreGraphics/CoreGraphics.h>
#include <CoreGraphics/CoreGraphicsPrivate.h>
#include <stdint.h>
#include <stdio.h>

static int failures;
#define CHECK(cond, ...) do { if (!(cond)) { failures++; printf("FAIL line %d: ", __LINE__); printf(__VA_ARGS__); printf("\n"); } } while (0)

int main(void)
{
    const CGFloat white[3] = {0.95, 1.0, 1.09}, white2[3] = {0.96, 1.0, 0.82}, black[3] = {0, 0, 0};
    const CGFloat gamma[3] = {2.2, 2.2, 2.2}, gamma2[3] = {1.8, 2.2, 2.2};
    const CGFloat matrix[9] = {0.41, 0.21, 0.02, 0.36, 0.72, 0.12, 0.18, 0.07, 0.95};
    const CGFloat range[4] = {-100, 100, -100, 100}, range2[4] = {-128, 127, -128, 127};

    CGColorSpaceRef gray = CGColorSpaceCreateCalibratedGray(white, black, 2.2);
    CHECK(gray != NULL, "calibrated gray");
    if (gray != NULL) {
        CHECK(CGColorSpaceGetModel(gray) == kCGColorSpaceModelMonochrome, "gray model");
        CHECK(CGColorSpaceGetNumberOfComponents(gray) == 1, "gray components");
        CHECK(CGColorSpaceGetType(gray) == 3, "gray type %d", (int) CGColorSpaceGetType(gray));
        CHECK(CGColorSpaceGetName(gray) == NULL && CGColorSpaceCopyICCData(gray) == NULL, "no name and no profile");
        CGColorSpaceRef same = CGColorSpaceCreateCalibratedGray(white, black, 2.2);
        CGColorSpaceRef otherGamma = CGColorSpaceCreateCalibratedGray(white, black, 1.8);
        CGColorSpaceRef otherWhite = CGColorSpaceCreateCalibratedGray(white2, black, 2.2);
        CGColorSpaceRef device = CGColorSpaceCreateDeviceGray();
        CHECK(CGColorSpaceEqualToColorSpace(gray, same), "same parameters are equal");
        CHECK(!CGColorSpaceEqualToColorSpace(gray, otherGamma), "another gamma is not equal");
        CHECK(!CGColorSpaceEqualToColorSpace(gray, otherWhite), "another white point is not equal");
        CHECK(!CGColorSpaceEqualToColorSpace(gray, device), "not the device gray space");
        CGColorSpaceRelease(same);
        CGColorSpaceRelease(otherGamma);
        CGColorSpaceRelease(otherWhite);
        CGColorSpaceRelease(device);

        // A colour made in the space keeps its components and the space.
        const CGFloat components[2] = {0.5, 1};
        CGColorRef color = CGColorCreate(gray, components);
        CHECK(color != NULL && CGColorGetNumberOfComponents(color) == 2 && CGColorGetComponents(color)[0] == 0.5, "gray colour");
        if (color != NULL) {
            CHECK(CGColorSpaceEqualToColorSpace(CGColorGetColorSpace(color), gray), "colour keeps the space");
            CGColorRelease(color);
        }
        CGColorSpaceRelease(gray);
    }

    CGColorSpaceRef rgb = CGColorSpaceCreateCalibratedRGB(white, black, gamma, matrix);
    CHECK(rgb != NULL, "calibrated RGB");
    if (rgb != NULL) {
        CHECK(CGColorSpaceGetModel(rgb) == kCGColorSpaceModelRGB, "rgb model");
        CHECK(CGColorSpaceGetNumberOfComponents(rgb) == 3, "rgb components");
        CHECK(CGColorSpaceGetType(rgb) == 4, "rgb type %d", (int) CGColorSpaceGetType(rgb));
        CGColorSpaceRef same = CGColorSpaceCreateCalibratedRGB(white, black, gamma, matrix);
        CGColorSpaceRef otherGamma = CGColorSpaceCreateCalibratedRGB(white, black, gamma2, matrix);
        CGColorSpaceRef device = CGColorSpaceCreateDeviceRGB();
        CHECK(CGColorSpaceEqualToColorSpace(rgb, same), "same parameters are equal");
        CHECK(!CGColorSpaceEqualToColorSpace(rgb, otherGamma), "another gamma is not equal");
        CHECK(!CGColorSpaceEqualToColorSpace(rgb, device), "not the device RGB space");
        CGColorSpaceRelease(same);
        CGColorSpaceRelease(otherGamma);
        CGColorSpaceRelease(device);
        CGColorSpaceRelease(rgb);
    }

    // NULL gamma and matrix take the defaults of PDF (gamma 1, identity): the same space as the explicit parameters.
    const CGFloat one[3] = {1, 1, 1}, identity[9] = {1, 0, 0, 0, 1, 0, 0, 0, 1};
    CGColorSpaceRef explicitRGB = CGColorSpaceCreateCalibratedRGB(white, black, one, identity);
    CGColorSpaceRef defaultRGB = CGColorSpaceCreateCalibratedRGB(white, NULL, NULL, NULL);
    CHECK(explicitRGB != NULL && defaultRGB != NULL && CGColorSpaceEqualToColorSpace(explicitRGB, defaultRGB), "RGB defaults");
    if (explicitRGB != NULL)
        CGColorSpaceRelease(explicitRGB);
    if (defaultRGB != NULL)
        CGColorSpaceRelease(defaultRGB);

    CGColorSpaceRef lab = CGColorSpaceCreateLab(white, black, range);
    CHECK(lab != NULL, "Lab");
    if (lab != NULL) {
        CHECK(CGColorSpaceGetModel(lab) == kCGColorSpaceModelLab, "lab model");
        CHECK(CGColorSpaceGetNumberOfComponents(lab) == 3, "lab components");
        CHECK(CGColorSpaceGetType(lab) == 5, "lab type %d", (int) CGColorSpaceGetType(lab));
        CGColorSpaceRef same = CGColorSpaceCreateLab(white, black, range);
        CGColorSpaceRef otherRange = CGColorSpaceCreateLab(white, black, range2);
        CHECK(CGColorSpaceEqualToColorSpace(lab, same), "same parameters are equal");
        CHECK(!CGColorSpaceEqualToColorSpace(lab, otherRange), "another range is not equal");
        CGColorSpaceRelease(same);
        CGColorSpaceRelease(otherRange);
        CGColorSpaceRelease(lab);
    }
    CGColorSpaceRef defaultLab = CGColorSpaceCreateLab(white, NULL, NULL);
    CGColorSpaceRef explicitLab = CGColorSpaceCreateLab(white, black, range);
    CHECK(defaultLab != NULL && explicitLab != NULL && CGColorSpaceEqualToColorSpace(defaultLab, explicitLab), "Lab defaults");
    if (defaultLab != NULL)
        CGColorSpaceRelease(defaultLab);
    if (explicitLab != NULL)
        CGColorSpaceRelease(explicitLab);

    CHECK(CGColorSpaceCreateCalibratedGray(NULL, black, 2.2) == NULL, "gray without a white point");
    CHECK(CGColorSpaceCreateCalibratedRGB(NULL, black, gamma, matrix) == NULL, "rgb without a white point");
    CHECK(CGColorSpaceCreateLab(NULL, black, range) == NULL, "Lab without a white point");

    if (failures == 0)
        printf("PASS: calibrated gray, calibrated RGB and Lab colour spaces\n");
    return failures ? 1 : 0;
}
