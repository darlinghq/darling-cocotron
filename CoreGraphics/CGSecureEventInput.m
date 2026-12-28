/*
 This file is part of Darling.

 Copyright (C) 2026 Darling contributors

 Darling is free software: you can redistribute it and/or modify
 it under the terms of the GNU General Public License as published by
 the Free Software Foundation, either version 3 of the License, or
 (at your option) any later version.

 Darling is distributed in the hope that it will be useful,
 but WITHOUT ANY WARRANTY; without even the implied warranty of
 MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 GNU General Public License for more details.

 You should have received a copy of the GNU General Public License
 along with Darling.  If not, see <http://www.gnu.org/licenses/>.
*/

// Secure event input: while it is on, the keys typed go to the process with the keyboard focus only. It is on while any
// process has turned it on (EnableSecureEventInput() of Carbon, a secure text field of AppKit) and has not turned it off.
//
// There is no window server that keeps the count of all processes. A process that turns it on holds a read lock on a file
// of this framework, and the others ask the kernel whether anybody does. No other process can take the lock away, and it
// ends with the process, so secure input that a process leaves on ends with it.
//
// The byte that is locked is the user's: the real user ID, because the keyboard is that of the user who started a setuid
// program. Users do not see each other's.
//
// The lock is one of fcntl(2): a process loses it when it closes any descriptor of the file, so nothing else may open it.

#include <CoreGraphics/CoreGraphicsPrivate.h>
#include <fcntl.h>
#include <pthread.h>
#include <sys/stat.h>
#include <unistd.h>

#define kLockFile "/System/Library/Frameworks/CoreGraphics.framework/Versions/A/Resources/SecureEventInput.lock"

// What this process has turned on: the calls that wait for their counterpart, and the text field.
static pthread_mutex_t g_lock = PTHREAD_MUTEX_INITIALIZER;
static unsigned g_calls;
static bool g_field;

// F_SETLK or F_GETLK for the user's byte. False when that is not possible. Called with g_lock held.
static bool fileLock(int command, short type, struct flock* lock)
{
	static int file = -1;
	static struct stat opened;
	struct stat now;

	// A program can have closed all its descriptors, and the number can be that of another file since
	if (file < 0 || fstat(file, &now) != 0 || now.st_ino != opened.st_ino || now.st_dev != opened.st_dev)
	{
		file = open(kLockFile, O_RDONLY | O_CLOEXEC);
		if (file < 0 || fstat(file, &opened) != 0)
			return false;
	}
	*lock = (struct flock) { .l_type = type, .l_whence = SEEK_SET, .l_start = getuid(), .l_len = 1 };
	return fcntl(file, command, lock) == 0;
}

// Counted even if the file cannot be locked: it holds for the keys of this process then.
static CGError setOwn(unsigned calls, bool field)
{
	const bool wasOn = g_calls > 0 || g_field, on = calls > 0 || field;
	struct flock lock;

	g_calls = calls;
	g_field = field;
	if (on)
		return fileLock(F_SETLK, F_RDLCK, &lock) ? kCGErrorSuccess : kCGErrorCannotComplete;
	if (wasOn)
		fileLock(F_SETLK, F_UNLCK, &lock);
	return kCGErrorSuccess;
}

CGError _CGSEnableSecureEventInput(void)
{
	pthread_mutex_lock(&g_lock);
	CGError err = setOwn(g_calls + 1, g_field);
	pthread_mutex_unlock(&g_lock);
	return err;
}

CGError _CGSDisableSecureEventInput(void)
{
	pthread_mutex_lock(&g_lock);
	CGError err = setOwn(g_calls > 0 ? g_calls - 1 : 0, g_field);
	pthread_mutex_unlock(&g_lock);
	return err;
}

void _CGSSetSecureTextFieldFocused(bool focused)
{
	pthread_mutex_lock(&g_lock);
	setOwn(g_calls, focused);
	pthread_mutex_unlock(&g_lock);
}

bool _CGSIsSecureEventInputEnabled(void)
{
	struct flock lock;

	pthread_mutex_lock(&g_lock);
	// The kernel does not report the process's own lock
	bool on = g_calls > 0 || g_field || !fileLock(F_GETLK, F_WRLCK, &lock) || lock.l_type != F_UNLCK;
	pthread_mutex_unlock(&g_lock);
	return on;
}
