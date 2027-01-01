/*
This file is part of Darling.

Copyright (C) 2026 Lubos Dolezel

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

#import <CoreGraphics/CGSSelection.h>
#import <CoreGraphics/CoreGraphicsPrivate.h>
#import <CoreGraphics/CGSConnection.h>
#import <CoreGraphics/CGSServerSPI.h>
#import <CoreGraphics/DarlingFileURIList.h>
#import <CoreFoundation/CFPasteboard_Private.h>
#import <Foundation/Foundation.h>
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <pthread.h>
#include <signal.h>
#include <sys/file.h>
#include <sys/stat.h>
#include <unistd.h>

const NSUInteger CGSSelectionTransferLimit = 16 * 1024 * 1024;
static const NSTimeInterval CGSSelectionWriteTimeout = 5;

// The UTI spellings of the types the window systems have their own names for.
static NSString *const kTypeString = @"public.utf8-plain-text";
static NSString *const kTypeLegacyText = @"com.apple.traditional-mac-plain-text";
static NSString *const kTypeHTML = @"public.html";
static NSString *const kTypePNG = @"public.png";
static NSString *const kTypeTIFF = @"public.tiff";
static NSString *const kTypeRTF = @"public.rtf";
// The AppKit type of a list of file names (a property list), which has no counterpart in the window systems.
static NSString *const kTypeFilenames = @"NSFilenamesPboardType";
// Older spellings of the image types that are not aliases of the UTI types in AppKit's table.
static NSString *const kLegacyTypeTIFF = @"NeXT TIFF v4.0 pasteboard type";
static NSString *const kLegacyTypePNG = @"NSPNGPPboardType";

NSString *const CGSHostClipboardOriginType = @"com.apple.darling.pasteboard-origin";

#pragma mark - Type names

NSString *_CGSSelectionMimeTypeForType(NSString *type) {
    if ([type isEqual: kTypeHTML])
        return @"text/html";
    if ([type isEqual: kTypePNG])
        return @"image/png";
    if ([type isEqual: kTypeTIFF])
        return @"image/tiff";
    if ([type isEqual: kTypeRTF])
        return @"text/rtf";
    return nil;
}

NSArray<NSString *> *_CGSSelectionTargetsForType(NSString *type) {
    if ([type isEqual: kTypeString])
        return [NSArray arrayWithObjects: @"UTF8_STRING", @"STRING", @"TEXT", @"text/plain", @"text/plain;charset=utf-8", nil];
    NSString *mime = _CGSSelectionMimeTypeForType(type);
    if (mime != nil)
        return [NSArray arrayWithObjects: mime, type, nil];
    return [NSArray arrayWithObjects: type, nil];
}

NSString *_CGSSelectionTypeForTarget(NSString *target) {
    if ([target isEqual: @"STRING"] || [target isEqual: @"TEXT"] || [target isEqual: @"text/plain"] ||
        [target isEqual: @"text/plain;charset=utf-8"] || [target isEqual: @"UTF8_STRING"])
        return kTypeString;
    for (NSString *type in [NSArray arrayWithObjects: kTypeHTML, kTypePNG, kTypeTIFF, kTypeRTF, nil]) {
        if ([target isEqual: _CGSSelectionMimeTypeForType(type)])
            return type;
    }
    return target;
}

NSArray<NSString *> *_CGSSelectionMimeTypesForType(NSString *type) {
    if ([type isEqual: kTypeFilenames])
        return [NSArray arrayWithObjects: @"text/uri-list", nil];
    if ([type isEqual: kTypeString])
        return [NSArray arrayWithObjects: @"text/plain;charset=utf-8", @"text/plain", @"UTF8_STRING", nil];
    if ([type isEqual: kTypeHTML])
        return [NSArray arrayWithObjects: @"text/html", nil];
    if ([type isEqual: kTypeRTF])
        return [NSArray arrayWithObjects: @"text/rtf", nil];
    if ([type isEqual: kTypePNG] || [type isEqual: kLegacyTypePNG])
        return [NSArray arrayWithObjects: @"image/png", nil];
    if ([type isEqual: kTypeTIFF] || [type isEqual: kLegacyTypeTIFF])
        return [NSArray arrayWithObjects: @"image/tiff", nil];
    return [NSArray arrayWithObjects: type, nil];
}

static NSString *typeForMime(NSString *mime) {
    if ([mime isEqual: @"text/plain;charset=utf-8"] || [mime isEqual: @"text/plain"] || [mime isEqual: @"UTF8_STRING"])
        return kTypeString;
    if ([mime isEqual: @"text/html"])
        return kTypeHTML;
    if ([mime isEqual: @"text/rtf"])
        return kTypeRTF;
    if ([mime isEqual: @"image/png"])
        return kTypePNG;
    if ([mime isEqual: @"image/tiff"])
        return kTypeTIFF;
    return mime;
}

NSArray<NSString *> *_CGSSelectionTypesForMime(NSString *mime) {
    // The native bytes stay available alongside the converted Cocoa representation.
    if ([mime isEqual: @"text/uri-list"])
        return [NSArray arrayWithObjects: mime, kTypeFilenames, nil];
    return [NSArray arrayWithObjects: typeForMime(mime), nil];
}

NSData *_CGSSelectionEncodeData(NSData *data, NSString *type) {
    if (data == nil || [data length] > CGSSelectionTransferLimit)
        return nil;
    if (![type isEqual: kTypeFilenames])
        return data;
    id files = [NSPropertyListSerialization propertyListFromData: data
                                                mutabilityOption: NSPropertyListImmutable
                                                          format: NULL
                                                errorDescription: NULL];
    return DarlingURIListFromFilenames(files);
}

NSData *_CGSSelectionDecodeData(NSData *data, NSString *type, NSString *mime) {
    if (data == nil || [data length] > CGSSelectionTransferLimit)
        return nil;
    if (![type isEqual: kTypeFilenames] || ![mime isEqual: @"text/uri-list"])
        return data;
    NSArray *files = DarlingFilenamesFromURIList(data);
    if (files == nil)
        return nil;
    NSData *plist = [NSPropertyListSerialization dataFromPropertyList: files
                                                               format: NSPropertyListXMLFormat_v1_0
                                                     errorDescription: NULL];
    return [plist length] <= CGSSelectionTransferLimit ? plist : nil;
}

#pragma mark - Sending data to a descriptor

// A dedicated, bounded writer keeps a slow reader off the calling thread. SIGPIPE is blocked only on this
// short-lived thread, never process-wide.
@interface CGSSelectionWriter : NSObject {
    NSData *_data;
    int _fd;
}
- (id) initWithData: (NSData *) data descriptor: (int) fd;
- (void) writeData: (id) unused;
@end

@implementation CGSSelectionWriter
- (id) initWithData: (NSData *) data descriptor: (int) fd {
    if ((self = [super init])) {
        _data = [data copy];
        _fd = fd;
    }
    return self;
}

- (void) dealloc {
    if (_fd >= 0)
        close(_fd);
    [_data release];
    [super dealloc];
}

- (void) writeAll {
    sigset_t signals;
    sigemptyset(&signals);
    sigaddset(&signals, SIGPIPE);
    if (pthread_sigmask(SIG_BLOCK, &signals, NULL) != 0)
        return;
    int flags = fcntl(_fd, F_GETFL);
    if (flags < 0 || fcntl(_fd, F_SETFL, flags | O_NONBLOCK) < 0)
        return;
    NSUInteger offset = 0;
    NSTimeInterval deadline = [NSDate timeIntervalSinceReferenceDate] + CGSSelectionWriteTimeout;
    while (offset < [_data length] && [NSDate timeIntervalSinceReferenceDate] < deadline) {
        ssize_t count = write(_fd, (const char *) [_data bytes] + offset, [_data length] - offset);
        if (count > 0) {
            offset += count;
            continue;
        }
        if (count < 0 && errno == EINTR)
            continue;
        if (count < 0 && (errno == EAGAIN || errno == EWOULDBLOCK)) {
            struct pollfd ready = {.fd = _fd, .events = POLLOUT};
            poll(&ready, 1, 20);
            continue;
        }
        break;
    }
    close(_fd);
    _fd = -1;
}

- (void) writeData: (id) unused {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [self writeAll];
    [pool drain];
}
@end

void _CGSSelectionSendData(NSData *data, int fd) {
    if (data == nil) {
        close(fd);
        return;
    }
    CGSSelectionWriter *writer = [[[CGSSelectionWriter alloc] initWithData: data descriptor: fd] autorelease];
    [NSThread detachNewThreadSelector: @selector(writeData:) toTarget: writer withObject: nil];
}

#pragma mark - Endpoints of the connection

// The connection creates its endpoints; a backend that has none leaves the base class' answer.
@interface CGSConnection (CGSSelectionEndpoints)
- (id) newSelectionEndpointNamed: (NSString *) name;
@end

id<CGSSelectionEndpoint> _CGSNativeConnectionNewSelection(NSString *name) {
    CGSConnectionID connId = CGSMainConnectionID();
    CGSConnection *connection = connId != 0 ? _CGSConnectionForID(connId) : nil;
    if (![connection respondsToSelector: @selector(newSelectionEndpointNamed:)])
        return nil;
    return [connection newSelectionEndpointNamed: name];
}

#pragma mark - The host clipboard and the general pasteboard

// A stored Unicode representation takes precedence over the legacy flavor.
static Boolean needsLegacyString(CFArrayRef types) {
    CFRange range = CFRangeMake(0, CFArrayGetCount(types));

    return CFArrayContainsValue(types, range, CFSTR("com.apple.traditional-mac-plain-text")) &&
        !CFArrayContainsValue(types, range, CFSTR("public.utf8-plain-text")) &&
        !CFArrayContainsValue(types, range, CFSTR("NSStringPboardType")) &&
        !CFArrayContainsValue(types, range, CFSTR("public.utf16-plain-text")) &&
        !CFArrayContainsValue(types, range, CFSTR("public.utf16-external-plain-text"));
}

static CFDataRef copyLegacyStringForHost(CFDataRef bytes, CFStringEncoding encoding) {
    if (CFDataGetLength(bytes) > CGSSelectionTransferLimit)
        return NULL;
    CFStringRef decoded = CFStringCreateWithBytes(NULL, CFDataGetBytePtr(bytes), CFDataGetLength(bytes), encoding, false);
    if (!decoded)
        return NULL;
    CFMutableStringRef text = CFStringCreateMutableCopy(NULL, 0, decoded);
    CFRelease(decoded);
    if (!text)
        return NULL;
    CFStringFindAndReplace(text, CFSTR("\r\n"), CFSTR("\n"), CFRangeMake(0, CFStringGetLength(text)), 0);
    CFStringFindAndReplace(text, CFSTR("\r"), CFSTR("\n"), CFRangeMake(0, CFStringGetLength(text)), 0);
    CFDataRef data = CFStringCreateExternalRepresentation(NULL, text, kCFStringEncodingUTF8, 0);
    CFRelease(text);
    if (data && CFDataGetLength(data) > CGSSelectionTransferLimit) {
        CFRelease(data);
        return NULL;
    }
    return data;
}

// Offers the general pasteboard of CoreFoundation to the host and imports what the host copies. The general
// pasteboard lives in CoreFoundation's pasteboard (shared by every process of the user): the bridge is told
// when it changed and exports it; a change of the host's selection is imported into it, text at once and the
// other types when they are read.
@interface CGSHostClipboardBridge : NSObject <CGSSelectionSource> {
    id<CGSSelectionEndpoint> _clipboard;
    CFPasteboardRef _general;
    BOOL _exportPending;
    BOOL _offersLegacyString;
}
- (id) initWithClipboard: (id<CGSSelectionEndpoint>) clipboard;
- (void) scheduleExport;
- (void) export;
- (void) hostClipboardChanged;
- (void) importFlavors: (NSDictionary *) flavors;
- (void) fetchHostData: (NSMutableArray *) request;
@end

static CGSHostClipboardBridge *hostBridge;

// Every process that watches the host's clipboard sees the same change of it, but it may change the general
// pasteboard only once. A file that the processes of a user take turns at records who imported last: that
// process imports again, the others leave its import alone while it runs and the pasteboard holds it.
// The processes are of any architecture: the record has the same layout in all of them, and is little endian.
typedef struct {
    int32_t pid;
    int32_t unused;
    int64_t changeCount;
    uint64_t digest;
} CGSHostImportRecord;

_Static_assert(sizeof(CGSHostImportRecord) == 24, "the layout is the same in every process");

// Between the byte order of the process and that of the file, in either direction.
static CGSHostImportRecord swapImportRecord(CGSHostImportRecord record) {
    record.pid = (int32_t) CFSwapInt32HostToLittle((uint32_t) record.pid);
    record.changeCount = (int64_t) CFSwapInt64HostToLittle((uint64_t) record.changeCount);
    record.digest = CFSwapInt64HostToLittle(record.digest);
    return record;
}

static uint64_t hashBytes(uint64_t hash, const void *bytes, size_t length) {
    for (size_t i = 0; i < length; i++)
        hash = (hash ^ ((const uint8_t *) bytes)[i]) * 0x100000001b3ULL;
    return hash;
}

// What an import puts on the pasteboard: the types, and the data that is taken at once.
static uint64_t importDigest(NSDictionary *flavors) {
    uint64_t hash = 0xcbf29ce484222325ULL;
    for (NSString *type in [[flavors allKeys] sortedArrayUsingSelector: @selector(compare:)]) {
        const char *name = [type UTF8String];
        hash = hashBytes(hash, name, strlen(name) + 1);
        id data = [flavors objectForKey: type];
        if ([data isKindOfClass: [NSData class]]) {
            uint64_t length = CFSwapInt64HostToLittle([data length]);
            hash = hashBytes(hashBytes(hash, &length, sizeof length), [data bytes], [data length]);
        }
    }
    return hash;
}

// The locked record file, or -1 if it cannot be had within a second: the import is then not held back.
static int openImportRecord(void) {
    char path[64];
    snprintf(path, sizeof path, "/tmp/com.apple.darling.pasteboard-import.%u", (unsigned) getuid());
    int fd = open(path, O_RDWR | O_CREAT | O_NOFOLLOW | O_CLOEXEC, 0600);
    struct stat info;
    if (fd >= 0 && fstat(fd, &info) == 0 && info.st_uid == getuid()) {
        for (int attempt = 0; attempt < 1000; attempt++) {
            if (flock(fd, LOCK_EX | LOCK_NB) == 0)
                return fd;
            usleep(1000);
        }
    }
    if (fd >= 0)
        close(fd);
    return -1;
}

// The general pasteboard changed (here or in another process): publish it to the host.
static void bridgeBoardChanged(CFStringRef name, CFPasteboardRef pasteboard, void *info) {
    // Drags go through the window system's own drag protocol, not through a selection.
    if (!CFEqual(name, kCFPasteboardGeneral))
        return;
    [(CGSHostClipboardBridge *) info scheduleExport];
}

// A flavor of a host selection imported without its data: fetched now.
static CFDataRef bridgeCopyData(CFStringRef name, CFIndex itemIndex, CFStringRef flavor, void *info) {
    if (itemIndex != 0)
        return NULL;
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    CGSHostClipboardBridge *bridge = (CGSHostClipboardBridge *) info;
    NSMutableArray *request = [NSMutableArray arrayWithObject: (NSString *) flavor];
    if ([NSThread isMainThread])
        [bridge fetchHostData: request];
    else
        [bridge performSelectorOnMainThread: @selector(fetchHostData:) withObject: request waitUntilDone: YES
                                      modes: [NSArray arrayWithObject: NSRunLoopCommonModes]];
    CFDataRef data = [request count] > 1 ? (CFDataRef) [[request lastObject] retain] : NULL;
    [pool drain];
    return data;
}

@implementation CGSHostClipboardBridge

- (id) initWithClipboard: (id<CGSSelectionEndpoint>) clipboard {
    if ((self = [super init])) {
        _clipboard = [clipboard retain];
        CFPasteboardHostBridgeCallbacks callbacks = {0, bridgeBoardChanged, bridgeCopyData, self};
        if (!CFPasteboardRegisterHostBridge(&callbacks)) {
            [self release];
            return nil;
        }
        // The bridge only hears about boards it created after registering. Having the general
        // pasteboard from the start means a change made by any process is seen even if this one never
        // uses NSPasteboard.
        _general = CFPasteboardCreate(NULL, kCFPasteboardGeneral);

        [_clipboard setSource: self];
        [_clipboard setHostChangeTarget: self action: @selector(hostClipboardChanged)];
    }
    return self;
}

- (void) dealloc {
    if (_general != NULL)
        CFRelease(_general);
    [_clipboard release];
    [super dealloc];
}

- (void) fetchHostData: (NSMutableArray *) request {
    NSData *data = [_clipboard remoteDataForType: [request objectAtIndex: 0]];
    if (data != nil)
        [request addObject: data];
}

- (void) exportPending {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    @synchronized(self) {
        _exportPending = NO;
    }
    [self export];
    [pool drain];
}

- (void) scheduleExport {
    @synchronized(self) {
        if (_exportPending)
            return;
        _exportPending = YES;
    }
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    [self performSelectorOnMainThread: @selector(exportPending) withObject: nil waitUntilDone: NO
                                modes: [NSArray arrayWithObject: NSRunLoopCommonModes]];
    [pool drain];
}

// Offers the general pasteboard to the host: its types are declared and the data is fetched from
// CoreFoundation when a host program asks for it.
- (void) export {
    if (_general == NULL)
        return;
    CFIndex count = 0;
    CFPasteboardItemID item;
    CFArrayRef flavors = NULL;
    _offersLegacyString = NO;
    if (CFPasteboardGetItemCount(_general, &count) != kCFPasteboardSuccess || count < 1 ||
        CFPasteboardGetItemAtIndex(_general, 0, &item) != kCFPasteboardSuccess ||
        CFPasteboardCopyFlavorsForItem(_general, item, &flavors) != kCFPasteboardSuccess) {
        // Nothing to offer (a cleared pasteboard): stop offering what was offered before.
        if (count < 1 && [_clipboard ownsSelection]) {
            [_clipboard acquire];
            [_clipboard setLocalTypes: [NSArray array]];
            [_clipboard bumpChangeCount];
        }
        return;
    }
    NSMutableArray *types = [NSMutableArray array];
    for (NSString *flavor in (NSArray *) flavors) {
        if (![types containsObject: flavor])
            [types addObject: flavor];
    }
    _offersLegacyString = needsLegacyString(flavors);
    CFRelease(flavors);
    if (_offersLegacyString)
        [types addObject: kTypeString];
    [types removeObject: CGSHostClipboardOriginType];
    [types addObject: CGSHostClipboardOriginType];
    [_clipboard acquire];
    [_clipboard setLocalTypes: types];
    [_clipboard bumpChangeCount];
}

// The host clipboard has another owner: the general pasteboard becomes its contents.
- (void) hostClipboardChanged {
    if ([_clipboard ownsSelection])
        return;
    // A change of the pasteboard that is waiting to be exported is newer than the host selection that is
    // noticed now (the process copied before the host's first selection was looked at): it is not replaced.
    @synchronized(self) {
        if (_exportPending)
            return;
    }
    NSArray *types = [_clipboard remoteTypes];
    // A selection that another Darling process published is the general pasteboard already.
    if ([types count] == 0 || [types containsObject: CGSHostClipboardOriginType])
        return;

    NSMutableDictionary *flavors = [NSMutableDictionary dictionary];
    for (NSString *type in types) {
        // Text is taken at once, so that it outlives the program that copied it; everything else when it is read.
        NSData *data = [type isEqual: kTypeString] ? [_clipboard remoteDataForType: type] : nil;
        [flavors setObject: data != nil ? (id) data : (id) [NSNull null] forKey: type];
    }
    [self importFlavors: flavors];
}

- (void) importFlavors: (NSDictionary *) flavors {
    CGSHostImportRecord last, next = {.pid = getpid(), .digest = importDigest(flavors)};
    int fd = openImportRecord();
    BOOL recorded = fd >= 0 && pread(fd, &last, sizeof last, 0) == sizeof last;
    if (recorded)
        last = swapImportRecord(last);
    BOOL imported = recorded && _general != NULL &&
        last.pid != next.pid && last.digest == next.digest && kill(last.pid, 0) == 0 &&
        last.changeCount == CFPasteboardGetChangeCount(_general);
    if (!imported) {
        next.changeCount = CFPasteboardHostBridgeReplaceContents(kCFPasteboardGeneral,
                                                                 (CFArrayRef) [NSArray arrayWithObject: flavors]);
        // A record that is not written whole is not believed: the next process imports as well.
        if (fd >= 0 && next.changeCount != 0) {
            CGSHostImportRecord stored = swapImportRecord(next);
            pwrite(fd, &stored, sizeof stored, 0);
        }
    }
    if (fd >= 0)
        close(fd);
}

#pragma mark CGSSelectionSource

- (BOOL) selectionTypeIsDeferred: (NSString *) type {
    return [type isEqual: kTypeLegacyText] || (_offersLegacyString && [type isEqual: kTypeString]);
}

// A host program asks for a type that was offered.
- (NSData *) selectionDataForType: (NSString *) type {
    if ([type isEqual: CGSHostClipboardOriginType])
        return [NSData data];
    CFIndex count = 0;
    CFPasteboardItemID item;
    if (_general == NULL || CFPasteboardGetItemCount(_general, &count) != kCFPasteboardSuccess || count < 1 ||
        CFPasteboardGetItemAtIndex(_general, 0, &item) != kCFPasteboardSuccess)
        return nil;

    CFDataRef data = NULL;
    CFPasteboardStatus status = DarlingPasteboardCopyData(_general, item, (CFStringRef) type, &data);
    if (status == kCFPasteboardSuccess)
        return [(NSData *) data autorelease];
    if (status != kCFPasteboardBadFlavor || ![type isEqual: kTypeString])
        return nil;

    CFArrayRef flavors = NULL;
    if (CFPasteboardCopyFlavorsForItem(_general, item, &flavors) != kCFPasteboardSuccess)
        return nil;
    Boolean legacy = needsLegacyString(flavors);
    CFRelease(flavors);
    if (!legacy || DarlingPasteboardCopyData(_general, item, (CFStringRef) kTypeLegacyText, &data) != kCFPasteboardSuccess || data == NULL)
        return nil;

    CFStringEncoding encoding = CFStringGetMostCompatibleMacStringEncoding(CFStringGetSystemEncoding());
    if (!CFStringIsEncodingAvailable(encoding))
        encoding = kCFStringEncodingMacRoman;
    CFDataRef utf8 = copyLegacyStringForHost(data, encoding);
    CFRelease(data);
    return [(NSData *) utf8 autorelease];
}

- (void) selectionLost {
}

@end

void _CGSHostClipboardStart(id<CGSSelectionEndpoint> clipboard) {
    @synchronized([CGSHostClipboardBridge class]) {
        if (hostBridge == nil)
            hostBridge = [[CGSHostClipboardBridge alloc] initWithClipboard: clipboard];
    }
}
