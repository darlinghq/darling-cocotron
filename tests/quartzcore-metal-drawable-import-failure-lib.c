/*
 * Copyright (C) 2027 Lubos Dolezel
 *
 * Makes every glImportMemoryFdEXT of the program that links this library fail, for
 * quartzcore-metal-drawable-import-failure.m: EXT_external_objects_fd takes GL_HANDLE_TYPE_OPAQUE_FD_EXT only, and any
 * other handle type raises GL_INVALID_ENUM and imports nothing.
 */
#define GL_GLEXT_PROTOTYPES 1
#include <OpenGL/gl.h>
#include <OpenGL/glext.h>

static int failures;

int forcedImportFailures(void) {
	return __atomic_load_n(&failures, __ATOMIC_SEQ_CST);
}

static void refusedImport(GLuint memory, GLuint64 size, GLenum handleType, GLint fd) {
	(void) handleType;
	__atomic_add_fetch(&failures, 1, __ATOMIC_SEQ_CST);
	// GL_HANDLE_TYPE_OPAQUE_WIN32_EXT, of EXT_external_objects_win32
	glImportMemoryFdEXT(memory, size, 0x9587, fd);
}

__attribute__((used)) static struct {
	const void *replacement;
	const void *replacee;
} interpose __attribute__((section("__DATA,__interpose"))) = { (const void *) &refusedImport, (const void *) &glImportMemoryFdEXT };
