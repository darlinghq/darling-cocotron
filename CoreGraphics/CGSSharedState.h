// Copyright (C) 2026 Lubos Dolezel
// The state the processes of the container share through a mapped file: some 32-bit words, and from the second page on the
// list of their windows. Internal to CoreGraphics.
#if defined(__clang__) /* the ppc slice has the atomic operations from its compat header */
#include <stdatomic.h>
#endif
#include <stdint.h>
#include <CoreGraphics/CGSWindow.h>

// The words of the first page, or NULL when the file cannot be used.
__attribute__((visibility("hidden"))) atomic_uint *_CGSSharedState(void);
enum {
	kCGSSharedWindowIDWord,
	kCGSSharedCursorScaleWord,
	kCGSSharedUnsharedCountWord, // how often a window has stopped being shared; raised before the window's entry says so
	kCGSSharedSettledCountWord,  // the count for which all such windows were seen to be gone from the screen
	kCGSSharedListWasFullWord,   // not 0 once a window has found no entry in the list
};

// A window in the list, of the same layout in 32-bit and 64-bit processes. An entry belongs to the process that holds
// the write lock on the byte of the file at the entry's index, which it does from the entry's first use until the window
// is gone. The kernel drops the lock with the process, however that ends, and tells the others who holds it: an entry
// that nobody holds is free, whatever it says.
#define kCGSSharedWindowCount 1024
typedef struct {
	uint32_t sequence; // odd while the owner writes the entry
	uint32_t layout;   // one of the two below, as a process of the reader's byte order writes it
	CGSWindowListing listing;
	char ownerName[64], title[384]; // UTF-8, cut at a whole character
} CGSSharedWindow;
#define kCGSSharedWindowLayout 0x43475731u
#define kCGSSharedWindowSharingLayout 0x43475332u // of the listing, only `sharing` is set (see -shareSharingType:)

typedef struct {
	uint32_t windowIDs[kCGSSharedWindowCount]; // 0 for an entry that is not used
	CGSSharedWindow windows[kCGSSharedWindowCount];
} CGSSharedWindowList;
#define kCGSSharedWindowListOffset 4096

_Static_assert(sizeof(CGSWindowListing) == 56 && sizeof(CGSSharedWindow) == 512, "the layout is the same in every process");

// The list and the descriptor its locks are taken on, or NULL when the file cannot be used.
__attribute__((visibility("hidden"))) CGSSharedWindowList *_CGSSharedWindowList(int *outDescriptor);
