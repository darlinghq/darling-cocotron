// Copyright (C) 2026 Lubos Dolezel
//
// A layer's IOSurface is redrawn by Metal and handed to the layer again: the next render shows
// the new pixels. A program that draws into a pool of surfaces does this without locking them,
// for example when two frames are made between two renders and the second reuses the surface
// that is on screen. Exit 0: correct, or no Metal device (prints SKIP).
#define GL_GLEXT_PROTOTYPES 1
#define GL_SILENCE_DEPRECATION 1
#import <Foundation/Foundation.h>
#import <IOSurface/IOSurface.h>
#import <Metal/Metal.h>
#import <OpenGL/OpenGL.h>
#import <OpenGL/gl.h>
#import <OpenGL/glext.h>
#import <QuartzCore/QuartzCore.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

#define SIZE 64

@interface NSObject (QuartzCoreTextureName)
- (void) _setTextureId: (NSNumber *) value;
@end

static int failures;
#define CHECK(cond, what) do { if (!(cond)) { printf("FAIL: %s\n", what); failures++; } } while (0)

static void draw(id<MTLCommandQueue> queue, id<MTLTexture> texture, double r, double g, double b)
{
	MTLRenderPassDescriptor *pass = [MTLRenderPassDescriptor renderPassDescriptor];
	pass.colorAttachments[0].texture = texture;
	pass.colorAttachments[0].loadAction = MTLLoadActionClear;
	pass.colorAttachments[0].storeAction = MTLStoreActionStore;
	pass.colorAttachments[0].clearColor = MTLClearColorMake(r, g, b, 1);
	id<MTLCommandBuffer> commands = [queue commandBuffer];
	[[commands renderCommandEncoderWithDescriptor: pass] endEncoding];
	[commands commit];
	[commands waitUntilCompleted];
}

static BOOL shows(CARenderer *renderer, int r, int g, int b)
{
	[CATransaction flush];
	glClear(GL_COLOR_BUFFER_BIT);
	[renderer beginFrameAtTime: CACurrentMediaTime() timeStamp: NULL];
	[renderer addUpdateRect: renderer.bounds];
	[renderer render];
	[renderer endFrame];
	glFinish();
	uint8_t got[4] = {0};
	glReadPixels(SIZE / 2, SIZE / 2, 1, 1, GL_RGBA, GL_UNSIGNED_BYTE, got);
	printf("pixel %u %u %u\n", got[0], got[1], got[2]);
	return abs(got[0] - r) <= 4 && abs(got[1] - g) <= 4 && abs(got[2] - b) <= 4;
}

int main(void)
{
	@autoreleasepool {
		id<MTLDevice> device = MTLCreateSystemDefaultDevice();
		if (device == nil) {
			puts("SKIP: no Metal device");
			return 0;
		}
		id<MTLCommandQueue> queue = [device newCommandQueue];
		CGLPixelFormatAttribute attributes[] = { kCGLPFAAccelerated, 0 };
		CGLPixelFormatObj format = NULL;
		GLint count = 0;
		CGLContextObj context = NULL;
		CGLChoosePixelFormat(attributes, &format, &count);
		if (format == NULL || CGLCreateContext(format, NULL, &context) != kCGLNoError) {
			puts("FAIL: no OpenGL context");
			return 2;
		}
		CGLSetCurrentContext(context);
		// The renderer draws into an offscreen framebuffer of the context.
		GLuint target = 0, framebuffer = 0;
		glGenTextures(1, &target);
		glBindTexture(GL_TEXTURE_2D, target);
		glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, SIZE, SIZE, 0, GL_RGBA, GL_UNSIGNED_BYTE, NULL);
		glGenFramebuffersEXT(1, &framebuffer);
		glBindFramebufferEXT(GL_FRAMEBUFFER_EXT, framebuffer);
		glFramebufferTexture2DEXT(GL_FRAMEBUFFER_EXT, GL_COLOR_ATTACHMENT0_EXT, GL_TEXTURE_2D, target, 0);
		glViewport(0, 0, SIZE, SIZE);
		glMatrixMode(GL_PROJECTION);
		glLoadIdentity();
		glOrtho(0, SIZE, 0, SIZE, -1, 1);
		glMatrixMode(GL_MODELVIEW);
		glLoadIdentity();
		glPixelStorei(GL_PACK_ALIGNMENT, 1);

		MTLTextureDescriptor *descriptor = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat: MTLPixelFormatBGRA8Unorm
			width: SIZE height: SIZE mipmapped: NO];
		descriptor.usage = MTLTextureUsageRenderTarget | MTLTextureUsageShaderRead;
		NSDictionary *properties = @{
			(id) kIOSurfaceWidth: @SIZE,
			(id) kIOSurfaceHeight: @SIZE,
			(id) kIOSurfaceBytesPerElement: @4,
			(id) kIOSurfacePixelFormat: @((uint32_t) 'BGRA'),
		};
		IOSurfaceRef surfaces[2];
		id<MTLTexture> textures[2];
		for (int i = 0; i < 2; i++) {
			surfaces[i] = IOSurfaceCreate((CFDictionaryRef) properties);
			textures[i] = [device newTextureWithDescriptor: descriptor iosurface: surfaces[i] plane: 0];
			if (textures[i] == nil) {
				puts("FAIL: no texture for the surface");
				return 1;
			}
		}

		CALayer *layer = [CALayer layer];
		// A layer in a window keeps its texture between renders. A CARenderer of its own makes
		// a new one each time unless the layer is given a texture name (QuartzCore's own method;
		// without it, as on macOS, there is nothing to set up).
		if ([layer respondsToSelector: @selector(_setTextureId:)]) {
			GLuint name = 0;
			glGenTextures(1, &name);
			[layer performSelector: @selector(_setTextureId:) withObject: [NSNumber numberWithUnsignedInt: name]];
		}
		layer.anchorPoint = CGPointZero;
		layer.position = CGPointZero;
		layer.bounds = CGRectMake(0, 0, SIZE, SIZE);
		CARenderer *renderer = [CARenderer rendererWithCGLContext: context options: nil];
		renderer.bounds = CGRectMake(0, 0, SIZE, SIZE);
		renderer.layer = layer;

		draw(queue, textures[0], 1, 0, 0);
		layer.contents = (id) surfaces[0];
		CHECK(shows(renderer, 255, 0, 0), "the layer shows the first surface");

		// Another surface and then the first one again, before the next render.
		draw(queue, textures[1], 0, 1, 0);
		draw(queue, textures[0], 0, 0, 1);
		layer.contents = (id) surfaces[1];
		layer.contents = (id) surfaces[0];
		CHECK(shows(renderer, 0, 0, 255), "a surface redrawn and shown again shows the new pixels");

		layer.contents = nil;
		CGLSetCurrentContext(NULL);
		for (int i = 0; i < 2; i++)
			CFRelease(surfaces[i]);
	}
	if (failures == 0)
		puts("PASS: a redrawn surface shows its new pixels");
	return failures ? 1 : 0;
}
