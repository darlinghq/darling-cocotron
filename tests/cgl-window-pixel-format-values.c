// CFLAGS: -framework OpenGL
/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * The color and alpha sizes a CGL pixel format reports.
 *
 * On macOS a window, off-screen or pixel buffer pixel format reports a color size of 32 and an alpha
 * size of 8, whatever sizes were asked for (observed on macOS 10.14.4 and 26.7.3 through the public
 * API): an empty attribute list, a color size of 16, 24 or 32 (24 and 32 for an off-screen format)
 * and an alpha size of 0 or 8 give the same result, and the depth, stencil and double buffering
 * attributes keep what was asked for. A floating point color format is not covered here. Needs no
 * display. Prints PASS/FAIL lines.
 */
#include <OpenGL/OpenGL.h>
#include <stdio.h>

static int failures;

static void expectEqual(const char *what, long got, long expected)
{
	int ok = got == expected;
	printf("%s %s: %ld (expected %ld)\n", ok ? "PASS" : "FAIL", what, got, expected);
	if (!ok)
		failures++;
}

static void expectSizes(const char *name, const CGLPixelFormatAttribute *attributes, GLint depth, GLint stencil, GLint doubleBuffered)
{
	CGLPixelFormatObj format = NULL;
	GLint screens = 0;
	char label[128];
	CGLError error = CGLChoosePixelFormat(attributes, &format, &screens);
	if (error != kCGLNoError || format == NULL) {
		printf("FAIL %s: no pixel format (error %d)\n", name, error);
		failures++;
		return;
	}
	GLint color = -1, alpha = -1, depthSize = -1, stencilSize = -1, buffered = -1;
	CGLDescribePixelFormat(format, 0, kCGLPFAColorSize, &color);
	CGLDescribePixelFormat(format, 0, kCGLPFAAlphaSize, &alpha);
	CGLDescribePixelFormat(format, 0, kCGLPFADepthSize, &depthSize);
	CGLDescribePixelFormat(format, 0, kCGLPFAStencilSize, &stencilSize);
	CGLDescribePixelFormat(format, 0, kCGLPFADoubleBuffer, &buffered);
	snprintf(label, sizeof label, "%s color size", name);
	expectEqual(label, color, 32);
	snprintf(label, sizeof label, "%s alpha size", name);
	expectEqual(label, alpha, 8);
	snprintf(label, sizeof label, "%s depth size", name);
	expectEqual(label, depthSize, depth);
	snprintf(label, sizeof label, "%s stencil size", name);
	expectEqual(label, stencilSize, stencil);
	snprintf(label, sizeof label, "%s double buffering", name);
	expectEqual(label, buffered, doubleBuffered);
	CGLReleasePixelFormat(format);
}

int main(void)
{
	const CGLPixelFormatAttribute empty[] = {0};
	const CGLPixelFormatAttribute color16[] = {kCGLPFAColorSize, 16, 0};
	const CGLPixelFormatAttribute color24[] = {kCGLPFAColorSize, 24, 0};
	const CGLPixelFormatAttribute color32[] = {kCGLPFAColorSize, 32, 0};
	const CGLPixelFormatAttribute noAlpha[] = {kCGLPFAColorSize, 24, kCGLPFAAlphaSize, 0, 0};
	const CGLPixelFormatAttribute alpha8[] = {kCGLPFAAlphaSize, 8, 0};
	const CGLPixelFormatAttribute doubleDepth[] = {kCGLPFADoubleBuffer, kCGLPFAColorSize, 24, kCGLPFAAlphaSize, 8, 0};
	const CGLPixelFormatAttribute offscreen24[] = {kCGLPFAOffScreen, kCGLPFAColorSize, 24, 0};
	const CGLPixelFormatAttribute offscreen32[] = {kCGLPFAOffScreen, kCGLPFAColorSize, 32, kCGLPFAAlphaSize, 8, 0};
	const CGLPixelFormatAttribute pbuffer[] = {kCGLPFAPBuffer, 0};

	expectSizes("empty list", empty, 0, 0, 0);
	expectSizes("color size 16", color16, 0, 0, 0);
	expectSizes("color size 24", color24, 0, 0, 0);
	expectSizes("color size 32", color32, 0, 0, 0);
	expectSizes("color size 24, alpha size 0", noAlpha, 0, 0, 0);
	expectSizes("alpha size 8", alpha8, 0, 0, 0);
	expectSizes("double buffered", doubleDepth, 0, 0, 1);
	expectSizes("off-screen color size 24", offscreen24, 0, 0, 0);
	expectSizes("off-screen color size 32 alpha 8", offscreen32, 0, 0, 0);
	expectSizes("pixel buffer", pbuffer, 0, 0, 0);

	// an attribute that was not asked for is still 0
	CGLPixelFormatObj format = NULL;
	GLint screens = 0;
	GLint accumulation = -1;
	if (CGLChoosePixelFormat(empty, &format, &screens) == kCGLNoError && format != NULL) {
		CGLDescribePixelFormat(format, 0, kCGLPFAAccumSize, &accumulation);
		expectEqual("empty list accumulation size", accumulation, 0);
		expectEqual("empty list virtual screens", screens, 1);
		CGLReleasePixelFormat(format);
	}
	printf("%s\n", failures ? "FAIL" : "PASS");
	return failures ? 1 : 0;
}
