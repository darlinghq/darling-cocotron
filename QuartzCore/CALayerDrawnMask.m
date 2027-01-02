/*
 This file is part of Darling.

 Copyright (C) 2026 Darling contributors
*/

#define GL_GLEXT_PROTOTYPES 1
#import "CALayerDrawnMask.h"
#import <CoreGraphics/CGSDrawnMask.h>
#import <OpenGL/glext.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>

#ifdef __ppc__ // the OpenGL of this slice is that of Mac OS X 10.5 and has no glFenceSync: its layers count as a whole
bool CALayerDrawnMaskStart(struct CALayerDrawnMask **where, int width, int height, int cell) {
    return false;
}

void CALayerDrawnMaskWait(struct CALayerDrawnMask *mask) {
}

bool CALayerDrawnMaskReady(struct CALayerDrawnMask *mask) {
    return true;
}

const uint8_t *CALayerDrawnMaskMap(struct CALayerDrawnMask *mask) {
    return NULL;
}

void CALayerDrawnMaskUnmap(struct CALayerDrawnMask *mask) {
}
#else
static GLuint newProgram(int cell) {
    static const char vertexShader[] = "#version 120\n"
                                       "void main() { gl_Position = vec4(gl_Vertex.xy, 0.0, 1.0); }\n";
    char fragmentShader[768];
    // The first row of the result is the top one of the frame, which is the last one of the GL.
    snprintf(fragmentShader, sizeof(fragmentShader),
             "#version 120\n"
             "uniform sampler2D frame;\n"
             "uniform vec2 size;\n"
             "void main() {\n"
             "    vec2 corner = floor(gl_FragCoord.xy) * %d.0 + 0.5;\n"
             "    float alpha = 0.0;\n"
             "    for (int y = 0; y < %d; y++)\n"
             "        for (int x = 0; x < %d; x++) {\n"
             "            vec2 at = corner + vec2(float(x), float(y));\n"
             "            alpha = max(alpha, texture2D(frame, vec2(at.x, size.y - at.y) / size).a);\n"
             "        }\n"
             "    gl_FragColor = vec4(alpha * 255.0 < %d.0 - 0.5 ? 0.0 : 1.0);\n"
             "}\n",
             cell, cell, cell, kCGSDrawnAlphaByte);
    const char *sources[] = {vertexShader, fragmentShader};
    const GLenum types[] = {GL_VERTEX_SHADER, GL_FRAGMENT_SHADER};
    GLuint program = glCreateProgram();
    for (int i = 0; i < 2; i++) {
        GLuint shader = glCreateShader(types[i]);
        glShaderSource(shader, 1, &sources[i], NULL);
        glCompileShader(shader);
        glAttachShader(program, shader);
        glDeleteShader(shader);
    }
    glLinkProgram(program);
    GLint linked = 0;
    glGetProgramiv(program, GL_LINK_STATUS, &linked);
    if (!linked) {
        glDeleteProgram(program);
        return 0;
    }
    return program;
}

static void makeTexture(GLuint *texture, GLenum internalFormat, GLenum format, int width, int height) {
    if (*texture == 0)
        glGenTextures(1, texture);
    glBindTexture(GL_TEXTURE_2D, *texture);
    glTexImage2D(GL_TEXTURE_2D, 0, internalFormat, width, height, 0, format, GL_UNSIGNED_BYTE, NULL);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_NEAREST);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
}

bool CALayerDrawnMaskStart(struct CALayerDrawnMask **where, int width, int height, int cell) {
    if (*where == NULL)
        *where = calloc(1, sizeof(**where));
    struct CALayerDrawnMask *mask = *where;
    if (mask->unavailable)
        return false;

    const int cellsWide = (width + cell - 1) / cell, cellsHigh = (height + cell - 1) / cell;
    if (mask->programCell != cell) {
        if (mask->program != 0)
            glDeleteProgram(mask->program);
        mask->program = newProgram(cell);
        mask->programCell = cell;
        mask->textureWidth = 0;
    }
    mask->unavailable = mask->program == 0;
    if (mask->unavailable)
        return false;

    GLint program, readFramebuffer, drawFramebuffer, texture, unit, packBuffer, arrayBuffer;
    glGetIntegerv(GL_CURRENT_PROGRAM, &program);
    glGetIntegerv(GL_READ_FRAMEBUFFER_BINDING, &readFramebuffer);
    glGetIntegerv(GL_DRAW_FRAMEBUFFER_BINDING, &drawFramebuffer);
    glGetIntegerv(GL_PIXEL_PACK_BUFFER_BINDING, &packBuffer);
    glGetIntegerv(GL_ARRAY_BUFFER_BINDING, &arrayBuffer);
    glGetIntegerv(GL_ACTIVE_TEXTURE, &unit);
    glPushAttrib(GL_ENABLE_BIT | GL_VIEWPORT_BIT | GL_COLOR_BUFFER_BIT);
    glPushClientAttrib(GL_CLIENT_ALL_ATTRIB_BITS);
    glActiveTexture(GL_TEXTURE0);
    glGetIntegerv(GL_TEXTURE_BINDING_2D, &texture);

    if (mask->textureWidth != width || mask->textureHeight != height) {
        makeTexture(&mask->copy, GL_RGBA8, GL_RGBA, width, height);
        makeTexture(&mask->reduced, GL_R8, GL_RED, cellsWide, cellsHigh);
        if (mask->framebuffer == 0) {
            glGenFramebuffers(1, &mask->framebuffer);
            glGenBuffers(1, &mask->buffer);
        }
        glBindBuffer(GL_PIXEL_PACK_BUFFER, mask->buffer);
        glBufferData(GL_PIXEL_PACK_BUFFER, cellsWide * cellsHigh, NULL, GL_STREAM_READ);
        mask->textureWidth = width;
        mask->textureHeight = height;
    }
    glBindTexture(GL_TEXTURE_2D, mask->copy);
    glCopyTexSubImage2D(GL_TEXTURE_2D, 0, 0, 0, 0, 0, width, height);
    glBindFramebuffer(GL_FRAMEBUFFER, mask->framebuffer);
    glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, mask->reduced, 0);
    mask->unavailable = glCheckFramebufferStatus(GL_FRAMEBUFFER) != GL_FRAMEBUFFER_COMPLETE;
    if (!mask->unavailable) {
        static const GLfloat corners[] = {-1, -1, 1, -1, -1, 1, 1, 1};
        glDisable(GL_BLEND);
        glDisable(GL_DEPTH_TEST);
        glDisable(GL_STENCIL_TEST);
        glDisable(GL_SCISSOR_TEST);
        glDisable(GL_CULL_FACE);
        glDisable(GL_ALPHA_TEST);
        glColorMask(GL_TRUE, GL_TRUE, GL_TRUE, GL_TRUE);
        glViewport(0, 0, cellsWide, cellsHigh);
        glUseProgram(mask->program);
        glUniform1i(glGetUniformLocation(mask->program, "frame"), 0);
        glUniform2f(glGetUniformLocation(mask->program, "size"), width, height);
        glBindBuffer(GL_ARRAY_BUFFER, 0);
        glDisableClientState(GL_COLOR_ARRAY);
        glDisableClientState(GL_TEXTURE_COORD_ARRAY);
        glDisableClientState(GL_NORMAL_ARRAY);
        glEnableClientState(GL_VERTEX_ARRAY);
        glVertexPointer(2, GL_FLOAT, 0, corners);
        glDrawArrays(GL_TRIANGLE_STRIP, 0, 4);
        glPixelStorei(GL_PACK_ALIGNMENT, 1);
        glPixelStorei(GL_PACK_ROW_LENGTH, 0);
        glPixelStorei(GL_PACK_SKIP_ROWS, 0);
        glPixelStorei(GL_PACK_SKIP_PIXELS, 0);
        glBindBuffer(GL_PIXEL_PACK_BUFFER, mask->buffer);
        glReadPixels(0, 0, cellsWide, cellsHigh, GL_RED, GL_UNSIGNED_BYTE, NULL);
        mask->fence = glFenceSync(GL_SYNC_GPU_COMMANDS_COMPLETE, 0);
        mask->unavailable = mask->fence == NULL;
        mask->width = width;
        mask->height = height;
        mask->cell = cell;
    }

    glBindTexture(GL_TEXTURE_2D, texture);
    glActiveTexture(unit);
    glPopClientAttrib();
    glPopAttrib();
    glBindBuffer(GL_ARRAY_BUFFER, arrayBuffer);
    glBindBuffer(GL_PIXEL_PACK_BUFFER, packBuffer);
    glBindFramebuffer(GL_READ_FRAMEBUFFER, readFramebuffer);
    glBindFramebuffer(GL_DRAW_FRAMEBUFFER, drawFramebuffer);
    glUseProgram(program);
    return !mask->unavailable;
}

bool CALayerDrawnMaskReady(struct CALayerDrawnMask *mask) {
    return glClientWaitSync(mask->fence, 0, 0) != GL_TIMEOUT_EXPIRED;
}

void CALayerDrawnMaskWait(struct CALayerDrawnMask *mask) {
    glClientWaitSync(mask->fence, GL_SYNC_FLUSH_COMMANDS_BIT, 1000000000);
}

const uint8_t *CALayerDrawnMaskMap(struct CALayerDrawnMask *mask) {
    glDeleteSync(mask->fence);
    mask->fence = NULL;
    glBindBuffer(GL_PIXEL_PACK_BUFFER, mask->buffer);
    return glMapBuffer(GL_PIXEL_PACK_BUFFER, GL_READ_ONLY);
}

void CALayerDrawnMaskUnmap(struct CALayerDrawnMask *mask) {
    glUnmapBuffer(GL_PIXEL_PACK_BUFFER);
    glBindBuffer(GL_PIXEL_PACK_BUFFER, 0);
}
#endif /* __ppc__ */
