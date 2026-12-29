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

// The window list the processes of a container share (see CGSSharedState.h), for a window system that shows a client only
// its own windows. Each process says what it knows of its own windows. On Wayland that is less than macOS knows: a client
// is not told where the compositor put a toplevel, nor how windows of different clients are stacked. A window's position is
// the one its process asked for, and the order is the one a process knows of its own windows; between processes there is none.
//
// Any process can write to the file, so a reader copies an entry once, takes nothing from it that it has not checked, and
// asks the kernel, not the entry, which process it belongs to.
#include <fcntl.h>
#include <math.h>
#include <pthread.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#import <CoreGraphics/CGDirectDisplay.h>
#import <CoreGraphics/CGSConnection.h>
#import <CoreGraphics/CGSWindow.h>
#import <CoreGraphics/CGWindow.h>
#import <Foundation/NSArray.h>
#import <Foundation/NSDictionary.h>
#import <Foundation/NSProcessInfo.h>
#import <Foundation/NSString.h>
#import <Foundation/NSValue.h>
#import "CGSSharedState.h"

// The entries this process holds. A process can always lock what it has locked itself, so it has to know them.
static pthread_mutex_t g_heldLock = PTHREAD_MUTEX_INITIALIZER;
static bool g_held[kCGSSharedWindowCount];
static int g_next; // where the search for a free one starts

static struct flock entryLock(int index, short type)
{
	struct flock lock = {.l_start = index, .l_len = 1, .l_type = type, .l_whence = SEEK_SET};
	return lock;
}

// Copies a string into a field with its terminator, cut before a character that does not fit.
static void copyText(char* field, size_t size, NSString* string)
{
	NSUInteger used = 0;

	[string getBytes: field maxLength: size - 1 usedLength: &used encoding: NSUTF8StringEncoding options: 0
		range: NSMakeRange(0, [string length]) remainingRange: NULL];
	field[used] = '\0';
}

static NSString* newText(const char* field, size_t size)
{
	return [[NSString alloc] initWithBytes: field length: strnlen(field, size) encoding: NSUTF8StringEncoding];
}

// Takes an entry for a window: one that is free, or else one whose process ended. -1 when there is none.
static int takeEntry(CGSWindowID windowID)
{
	static CGSSharedWindow fresh; // what every entry of this process starts as
	int descriptor, taken = -1;
	CGSSharedWindowList* list = _CGSSharedWindowList(&descriptor);
	if (list == NULL)
		return -1;

	pthread_mutex_lock(&g_heldLock);
	if (fresh.layout == 0)
	{
		copyText(fresh.ownerName, sizeof(fresh.ownerName), [[NSProcessInfo processInfo] processName]);
		fresh.listing.sharing = kCGWindowSharingReadOnly;
		fresh.layout = kCGSSharedWindowLayout;
	}
	for (int i = 0; i < 2 * kCGSSharedWindowCount && taken < 0; i++)
	{
		int index = (g_next + i) % kCGSSharedWindowCount;
		if (g_held[index] || (i < kCGSSharedWindowCount && list->windowIDs[index] != 0))
			continue;
		struct flock lock = entryLock(index, F_WRLCK);
		if (fcntl(descriptor, F_SETLK, &lock) != 0)
			continue;
		__atomic_store_n(&list->windowIDs[index], 0, __ATOMIC_RELAXED);
		__atomic_thread_fence(__ATOMIC_RELEASE);
		list->windows[index] = fresh;
		__atomic_store_n(&list->windowIDs[index], windowID, __ATOMIC_RELEASE);
		g_held[index] = true;
		g_next = index + 1;
		taken = index;
	}
	pthread_mutex_unlock(&g_heldLock);
	if (taken < 0)
		atomic_store(_CGSSharedState() + kCGSSharedListWasFullWord, 1);
	return taken;
}

static void beginWriting(CGSSharedWindow* entry)
{
	__atomic_store_n(&entry->sequence, entry->sequence | 1, __ATOMIC_RELAXED);
	__atomic_thread_fence(__ATOMIC_RELEASE);
}

static void endWriting(CGSSharedWindow* entry)
{
	__atomic_store_n(&entry->sequence, (entry->sequence | 1) + 1, __ATOMIC_RELEASE);
}

// A consistent copy. An owner that is stopped while it writes, or a damaged entry, does not hold up the reader: after a
// few tries it takes what is there, whose parts may then be of two states of the window, and says NO.
static bool readEntry(const CGSSharedWindow* entry, CGSSharedWindow* copy)
{
	for (int i = 0; i < 8; i++)
	{
		uint32_t sequence = __atomic_load_n(&entry->sequence, __ATOMIC_ACQUIRE);
		memcpy(copy, entry, sizeof(*copy));
		__atomic_thread_fence(__ATOMIC_ACQUIRE);
		if (!(sequence & 1) && __atomic_load_n(&entry->sequence, __ATOMIC_RELAXED) == sequence)
			return true;
	}
	return false;
}

static bool isUsable(const CGSSharedWindow* entry)
{
	const CGSWindowListing* listing = &entry->listing;
	const double limit = 1e9; // the size in bytes of a window has to fit a long long

	return entry->layout == kCGSSharedWindowLayout && fabs(listing->x) <= limit && fabs(listing->y) <= limit &&
		listing->width >= 0 && listing->width <= limit && listing->height >= 0 && listing->height <= limit &&
		listing->alpha >= 0 && listing->alpha <= 1 && listing->sharing <= kCGWindowSharingReadWrite;
}

@implementation CGSWindow (SharedList)

-(CGSSharedWindow*) _sharedWindow
{
	int descriptor;

	if (_sharedEntry == 0)
	{
		int index = takeEntry(_windowId);
		_sharedEntry = index < 0 ? -1 : index + 1;
	}
	return _sharedEntry > 0 ? &_CGSSharedWindowList(&descriptor)->windows[_sharedEntry - 1] : NULL;
}

// Before the entry says that the window is not shared (any more)
static void countUnshared(const CGSSharedWindow* entry, uint8_t sharing)
{
	if (sharing == kCGWindowSharingNone && entry->listing.sharing != kCGWindowSharingNone)
		atomic_fetch_add(_CGSSharedState() + kCGSSharedUnsharedCountWord, 1);
}

-(void) shareListing:(const CGSWindowListing*) listing
{
	CGSSharedWindow* entry = [self _sharedWindow];
	if (entry == NULL)
		return;
	countUnshared(entry, listing->sharing);
	beginWriting(entry);
	entry->listing = *listing;
	endWriting(entry);
}

-(void) shareSharingType:(CGWindowSharingType) type
{
	CGSSharedWindow* entry = [self _sharedWindow];
	if (entry == NULL)
		return;
	countUnshared(entry, type);
	beginWriting(entry);
	entry->layout = kCGSSharedWindowSharingLayout;
	entry->listing.sharing = type;
	endWriting(entry);
}

-(void) shareTitle:(NSString*) title
{
	CGSSharedWindow* entry = [self _sharedWindow];
	if (entry == NULL)
		return;
	char text[sizeof(entry->title)];
	copyText(text, sizeof(text), title);
	beginWriting(entry);
	strlcpy(entry->title, text, sizeof(entry->title));
	endWriting(entry);
}

-(void) withdrawListing
{
	int index = _sharedEntry - 1, descriptor;

	_sharedEntry = -1;
	if (index < 0)
		return;
	CGSSharedWindowList* list = _CGSSharedWindowList(&descriptor);
	pthread_mutex_lock(&g_heldLock);
	__atomic_store_n(&list->windowIDs[index], 0, __ATOMIC_RELEASE);
	memset(&list->windows[index], 0, sizeof(list->windows[index]));
	struct flock lock = entryLock(index, F_UNLCK);
	fcntl(descriptor, F_SETLK, &lock);
	g_held[index] = false;
	pthread_mutex_unlock(&g_heldLock);
}

@end

typedef struct {
	pid_t pid;
	CGSWindowID windowID;
	CGSSharedWindow entry;
} ForeignWindow;

static int compareForeignWindows(const void* a, const void* b)
{
	const ForeignWindow *one = a, *other = b;

	if (one->pid != other->pid)
		return one->pid < other->pid ? -1 : 1;
	if (one->entry.listing.place != other->entry.listing.place)
		return one->entry.listing.place > other->entry.listing.place ? -1 : 1;
	return one->windowID > other->windowID ? -1 : one->windowID < other->windowID;
}

@implementation CGSConnection (SharedList)

-(NSDictionary*) descriptionOfWindow:(CGSWindowID)windowID listing:(const CGSWindowListing*)listing title:(NSString*)title
	owner:(pid_t)pid name:(NSString*)ownerName
{
	CGRect bounds = CGRectMake(listing->x, listing->y, listing->width, listing->height);
	if (listing->yUp)
		bounds.origin.y = CGDisplayBounds(CGMainDisplayID()).size.height - CGRectGetMaxY(bounds);

	NSMutableDictionary* description = [NSMutableDictionary dictionary];
	[description setObject: [NSNumber numberWithUnsignedInt: windowID] forKey: (NSString*) kCGWindowNumber];
	[description setObject: [NSNumber numberWithInt: pid] forKey: (NSString*) kCGWindowOwnerPID];
	if (ownerName != nil)
		[description setObject: ownerName forKey: (NSString*) kCGWindowOwnerName];
	[description setObject: [NSNumber numberWithInt: listing->level] forKey: (NSString*) kCGWindowLayer];
	[description setObject: [NSNumber numberWithDouble: listing->alpha] forKey: (NSString*) kCGWindowAlpha];
	[description setObject: [NSNumber numberWithBool: listing->onScreen != 0] forKey: (NSString*) kCGWindowIsOnscreen];
	[description setObject: [NSNumber numberWithInt: kCGBackingStoreBuffered] forKey: (NSString*) kCGWindowStoreType];
	[description setObject: [NSNumber numberWithInt: listing->sharing] forKey: (NSString*) kCGWindowSharingState];
	[description setObject: [NSNumber numberWithLongLong: (long long) bounds.size.width * bounds.size.height * 4]
		forKey: (NSString*) kCGWindowMemoryUsage];
	CFDictionaryRef boundsDictionary = CGRectCreateDictionaryRepresentation(bounds);
	if (boundsDictionary != NULL)
	{
		[description setObject: (NSDictionary*) boundsDictionary forKey: (NSString*) kCGWindowBounds];
		CFRelease(boundsDictionary);
	}
	if (title != nil)
		[description setObject: title forKey: (NSString*) kCGWindowName];
	return description;
}

-(void) addSharedWindowDescriptionsTo:(NSMutableArray<NSDictionary*>*)descriptions
{
	int descriptor;
	CGSSharedWindowList* list = _CGSSharedWindowList(&descriptor);
	ForeignWindow* found = NULL;
	size_t count = 0, capacity = 0;

	for (int i = 0; list != NULL && i < kCGSSharedWindowCount; i++)
	{
		CGSWindowID windowID = __atomic_load_n(&list->windowIDs[i], __ATOMIC_ACQUIRE);
		// The windows of this process are not wanted; reading an old value here only asks the kernel, who does not report them.
		if (windowID == 0 || windowID > INT32_MAX || g_held[i])
			continue;
		// The kernel tells who holds the entry.
		struct flock lock = entryLock(i, F_WRLCK);
		if (fcntl(descriptor, F_GETLK, &lock) != 0 || lock.l_type == F_UNLCK || lock.l_pid <= 0)
			continue;
		if (count == capacity)
		{
			ForeignWindow* larger = realloc(found, (capacity += 32) * sizeof(*found));
			if (larger == NULL)
				break;
			found = larger;
		}
		ForeignWindow* window = &found[count];
		window->pid = lock.l_pid;
		window->windowID = windowID;
		readEntry(&list->windows[i], &window->entry);
		// The window may have gone meanwhile, and the entry may be another one's.
		if (__atomic_load_n(&list->windowIDs[i], __ATOMIC_ACQUIRE) == windowID && isUsable(&window->entry))
			count++;
	}
	if (count > 0)
		qsort(found, count, sizeof(*found), compareForeignWindows);

	// macOS 10.15 and later give the titles and the sharing state of other processes' windows only to applications that may
	// record the screen. Darling keeps no such permission, so every process gets them, also where it cannot capture.
	for (size_t i = 0; i < count; i++)
	{
		CGSSharedWindow* entry = &found[i].entry;
		NSString* title = entry->title[0] != '\0' ? newText(entry->title, sizeof(entry->title)) : nil;
		NSString* name = newText(entry->ownerName, sizeof(entry->ownerName));
		[descriptions addObject: [self descriptionOfWindow: found[i].windowID listing: &entry->listing title: title
			owner: found[i].pid name: name]];
		[name release];
		[title release];
	}
	free(found);
}

-(BOOL) allListedWindowsAreShared
{
	int descriptor;
	CGSSharedWindowList* list = _CGSSharedWindowList(&descriptor);
	// A window that found no place in the list can be one that is not shared.
	if (list == NULL || atomic_load(_CGSSharedState() + kCGSSharedListWasFullWord) != 0)
		return NO;
	for (int i = 0; i < kCGSSharedWindowCount; i++)
	{
		CGSWindowID windowID = __atomic_load_n(&list->windowIDs[i], __ATOMIC_ACQUIRE);
		CGSSharedWindow entry;
		if (windowID == 0)
			continue;
		if (readEntry(&list->windows[i], &entry) && (isUsable(&entry) || entry.layout == kCGSSharedWindowSharingLayout) &&
			(entry.listing.sharing == kCGWindowSharingReadOnly || entry.listing.sharing == kCGWindowSharingReadWrite))
			continue;
		// Nobody's window, when its process has ended.
		struct flock lock = entryLock(i, F_WRLCK);
		if (g_held[i] || fcntl(descriptor, F_GETLK, &lock) != 0 || lock.l_type != F_UNLCK)
			return NO;
	}
	return YES;
}

@end
