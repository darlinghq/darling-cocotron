/*
 This file is part of Darling.

 Copyright (C) 2026 Darling contributors
*/

// Where a frame that was drawn is not transparent and so takes the mouse (see CoreGraphics/CGSDrawnMask.h), read back without
// waiting for the GPU: the GPU reduces the alpha of the back buffer to one byte for each square of pixels and copies these
// into a buffer, which is read once it is done. All functions but -Pending need the context to be current.

#import <OpenGL/gl.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

struct CALayerDrawnMask {
    int width, height, cell; // of the frame that the mask is of, in pixels, and the side of a square
    void *fence;             // a GLsync, set while a mask is on its way
    bool unavailable;        // the GL cannot do it
    int programCell, textureWidth, textureHeight;
    GLuint program, copy, reduced, framebuffer, buffer;
};

// Asks for the mask of what the back buffer holds; cell is the side of a square in pixels. Returns false when the GL
// cannot do it. There must be none on its way.
bool CALayerDrawnMaskStart(struct CALayerDrawnMask **mask, int width, int height, int cell);
static inline bool CALayerDrawnMaskPending(const struct CALayerDrawnMask *mask) {
    return mask != NULL && mask->fence != NULL;
}
bool CALayerDrawnMaskReady(struct CALayerDrawnMask *mask);
// Waits for the one that is on its way, for at most a second.
void CALayerDrawnMaskWait(struct CALayerDrawnMask *mask);
// The bytes, the top row first, until -Unmap, which has to follow. NULL when they were lost.
const uint8_t *CALayerDrawnMaskMap(struct CALayerDrawnMask *mask);
void CALayerDrawnMaskUnmap(struct CALayerDrawnMask *mask);
