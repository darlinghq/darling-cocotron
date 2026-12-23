#import "CGDisplayReconfiguration.h"
#include <pthread.h>
#include <stdint.h>
#include <stdlib.h>

// Callbacks are told about display changes this process makes through
// CoreGraphics (CGDisplaySwitchToMode and friends): once with
// kCGDisplayBeginConfigurationFlag before the change and once with the
// summary flags after it. Changes made by other processes are not reported.
typedef struct {
    CGDisplayReconfigurationCallBack callback;
    void *userInfo;
} ReconfigurationEntry;

static ReconfigurationEntry *gEntries;
static size_t gEntryCount;
static pthread_mutex_t gEntriesLock = PTHREAD_MUTEX_INITIALIZER;

CGError CGDisplayRegisterReconfigurationCallback(CGDisplayReconfigurationCallBack callback, void *userInfo) {
    if (callback == NULL)
        return kCGErrorIllegalArgument;
    pthread_mutex_lock(&gEntriesLock);
    ReconfigurationEntry *grown = realloc(gEntries, (gEntryCount + 1) * sizeof *gEntries);
    if (grown == NULL) {
        pthread_mutex_unlock(&gEntriesLock);
        return kCGErrorFailure;
    }
    gEntries = grown;
    gEntries[gEntryCount++] = (ReconfigurationEntry){callback, userInfo};
    pthread_mutex_unlock(&gEntriesLock);
    return kCGErrorSuccess;
}

CGError CGDisplayRemoveReconfigurationCallback(CGDisplayReconfigurationCallBack callback, void *userInfo) {
    CGError result = kCGErrorFailure;
    pthread_mutex_lock(&gEntriesLock);
    for (size_t i = 0; i < gEntryCount; i++) {
        if (gEntries[i].callback == callback && gEntries[i].userInfo == userInfo) {
            gEntries[i] = gEntries[--gEntryCount];
            result = kCGErrorSuccess;
            break;
        }
    }
    pthread_mutex_unlock(&gEntriesLock);
    return result;
}

void CGDisplayPostReconfiguration(CGDirectDisplayID display, CGDisplayChangeSummaryFlags flags) {
    // Callbacks may register or remove callbacks, so call a snapshot.
    pthread_mutex_lock(&gEntriesLock);
    size_t count = gEntryCount;
    ReconfigurationEntry *copy = count ? malloc(count * sizeof *copy) : NULL;
    if (copy)
        for (size_t i = 0; i < count; i++)
            copy[i] = gEntries[i];
    pthread_mutex_unlock(&gEntriesLock);
    if (copy == NULL)
        return;
    for (size_t i = 0; i < count; i++)
        copy[i].callback(display, flags, copy[i].userInfo);
    free(copy);
}

// The open transactions: the number that stands for one as its CGDisplayConfigRef, and its changes (see
// CGDisplayApplyConfiguration). Numbers are not used again, so a CGDisplayConfigRef that was completed or cancelled
// stays an illegal argument (observed on macOS 26.7.3 for a second cancel).
static NSMutableDictionary *gTransactions;
static uintptr_t gLastTransaction;
static pthread_mutex_t gTransactionsLock = PTHREAD_MUTEX_INITIALIZER;

static NSNumber *transactionKey(CGDisplayConfigRef config) {
    return [NSNumber numberWithUnsignedLong: (uintptr_t) config];
}

CGError CGBeginDisplayConfiguration(CGDisplayConfigRef *config) {
    if (config == NULL)
        return kCGErrorIllegalArgument;
    pthread_mutex_lock(&gTransactionsLock);
    if (gTransactions == nil)
        gTransactions = [[NSMutableDictionary alloc] init];
    *config = (CGDisplayConfigRef) ++gLastTransaction;
    [gTransactions setObject: [NSMutableDictionary dictionary] forKey: transactionKey(*config)];
    pthread_mutex_unlock(&gTransactionsLock);
    return kCGErrorSuccess;
}

// Records a change of a display, unless mode is nil. Fails when the transaction is not open.
static CGError addChange(CGDisplayConfigRef config, CGDirectDisplayID display, id mode) {
    pthread_mutex_lock(&gTransactionsLock);
    NSMutableDictionary *changes = [gTransactions objectForKey: transactionKey(config)];
    NSNumber *key = [NSNumber numberWithUnsignedInt: display];
    // NSNull stands for a change that needs nothing done, and does not replace a mode.
    if (mode != nil && (mode != [NSNull null] || [changes objectForKey: key] == nil))
        [changes setObject: mode forKey: key];
    CGError result = changes != nil ? kCGErrorSuccess : kCGErrorIllegalArgument;
    pthread_mutex_unlock(&gTransactionsLock);
    return result;
}

// Ends the transaction and returns its changes, retained; nil when it is not open.
static NSDictionary *takeTransaction(CGDisplayConfigRef config) {
    pthread_mutex_lock(&gTransactionsLock);
    NSDictionary *changes = [[gTransactions objectForKey: transactionKey(config)] retain];
    [gTransactions removeObjectForKey: transactionKey(config)];
    pthread_mutex_unlock(&gTransactionsLock);
    return changes;
}

static BOOL isOnline(CGDirectDisplayID display) {
    CGDirectDisplayID online[32];
    uint32_t count = 0;
    if (CGGetOnlineDisplayList(32, online, &count) != kCGErrorSuccess)
        return NO;
    for (uint32_t i = 0; i < count; i++) {
        if (online[i] == display)
            return YES;
    }
    return NO;
}

CGError CGConfigureDisplayWithDisplayMode(CGDisplayConfigRef config, CGDirectDisplayID display, CGDisplayModeRef mode, CFDictionaryRef options) {
    if (mode == NULL || !isOnline(display))
        return kCGErrorIllegalArgument;
    // GUESS: a mode the display does not list is refused here already.
    CFArrayRef modes = CGDisplayCopyAllDisplayModes(display, NULL);
    BOOL listed = NO;
    for (id candidate in (NSArray *) modes) {
        if (CGDisplayModeGetIODisplayModeID((CGDisplayModeRef) candidate) == CGDisplayModeGetIODisplayModeID(mode))
            listed = YES;
    }
    if (modes != NULL)
        CFRelease(modes);
    if (!listed) {
        CGDisplayModeRef current = CGDisplayCopyDisplayMode(display);
        if (current != NULL && CGDisplayModeGetIODisplayModeID(current) == CGDisplayModeGetIODisplayModeID(mode))
            listed = YES;
        if (current != NULL)
            CGDisplayModeRelease(current);
    }
    return listed ? addChange(config, display, (id) mode) : kCGErrorIllegalArgument;
}

// The window systems do not let a program move a display. The only display stays at (0, 0) wherever it is asked to
// go, as on macOS 26.7.3, where the request succeeds. With more displays only the present origin can be asked for.
// GUESS: that refusal; it was not observed, and macOS would move the display.
CGError CGConfigureDisplayOrigin(CGDisplayConfigRef config, CGDirectDisplayID display, int32_t x, int32_t y) {
    if (!isOnline(display))
        return kCGErrorIllegalArgument;
    uint32_t count = 0;
    CGGetOnlineDisplayList(0, NULL, &count);
    CGPoint origin = CGDisplayBounds(display).origin;
    // Whole points are compared: a fractional scale gives fractional bounds, which a program passes back truncated.
    if (count > 1 && ((int32_t) origin.x != x || (int32_t) origin.y != y))
        return kCGErrorNotImplemented;
    return addChange(config, display, [NSNull null]);
}

// No display can be made to mirror another here, and none does, so only requests for no mirroring succeed. As on macOS
// 26.7.3, a display cannot mirror itself, and a master that is no display is accepted.
CGError CGConfigureDisplayMirrorOfDisplay(CGDisplayConfigRef config, CGDirectDisplayID display, CGDirectDisplayID master) {
    if (!isOnline(display))
        return kCGErrorIllegalArgument;
    if (master == display)
        return kCGErrorRangeCheck;
    // GUESS: the error for another display as the master.
    if (isOnline(master))
        return kCGErrorNotImplemented;
    return addChange(config, display, nil);
}

// Nothing is faded (as by CGDisplayFade), so the settings are not kept. Negative times succeed on macOS 26.7.3.
CGError CGConfigureDisplayFadeEffect(CGDisplayConfigRef config, CGDisplayFadeInterval fadeOutSeconds, CGDisplayFadeInterval fadeInSeconds, float fadeRed, float fadeGreen, float fadeBlue) {
    return addChange(config, kCGNullDirectDisplay, nil);
}

// A mode configured for the program only is undone when the program ends; the others stay. There is no setting of the
// host to save one in, so kCGConfigurePermanently lasts for the session, which the documentation gives as what happens
// when a change cannot be made permanent. macOS 26.7.3 accepts any option; here an unknown one is for the program only.
CGError CGCompleteDisplayConfiguration(CGDisplayConfigRef config, CGConfigureOption option) {
    NSDictionary *changes = takeTransaction(config);
    if (changes == nil)
        return kCGErrorIllegalArgument;
    CGError result = CGDisplayApplyConfiguration(changes,
            option == kCGConfigureForSession || option == kCGConfigurePermanently);
    [changes release];
    return result;
}

CGError CGCancelDisplayConfiguration(CGDisplayConfigRef config) {
    NSDictionary *changes = takeTransaction(config);
    if (changes == nil)
        return kCGErrorIllegalArgument;
    [changes release];
    return kCGErrorSuccess;
}
