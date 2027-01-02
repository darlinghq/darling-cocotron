/* Copyright (c) 2006-2007 Christopher J. W. Lloyd

Permission is hereby granted, free of charge, to any person obtaining a copy of
this software and associated documentation files (the "Software"), to deal in
the Software without restriction, including without limitation the rights to
use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of
the Software, and to permit persons to whom the Software is furnished to do so,
subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS
FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR
COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER
IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN
CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE. */

#import <AppKit/NSAttributedString.h>
#import <AppKit/NSCell.h>
#import <AppKit/NSColor.h>
#import <AppKit/NSHelpManager.h>
#import <AppKit/NSPanel.h>
#import <AppKit/NSScreen.h>
#import <AppKit/NSTextField.h>
#import <AppKit/NSWorkspace.h>
#import <Foundation/NSArray.h>
#import <Foundation/NSBundle.h>
#import <Foundation/NSData.h>
#import <Foundation/NSDictionary.h>
#import <Foundation/NSFileManager.h>
#import <Foundation/NSMapTable.h>
#import <Foundation/NSNotification.h>
#import <Foundation/NSPathUtilities.h>
#import <Foundation/NSSet.h>
#import <Foundation/NSString.h>
#import <Foundation/NSURL.h>

// Values observed on macOS 26.1 (probe P14): each notification name string equals the symbol name.
NSString *const NSContextHelpModeDidActivateNotification =
        @"NSContextHelpModeDidActivateNotification";
NSString *const NSContextHelpModeDidDeactivateNotification =
        @"NSContextHelpModeDidDeactivateNotification";

// GUESS: no public source gives this constant's value; the name is the usual convention.
NSString *const NSHelpManagerSystemBook = @"NSHelpManagerSystemBook";

static const NSUInteger kHelpMaxHTMLFiles = 256;
static const unsigned long long kHelpMaxHTMLFileBytes = 2 * 1024 * 1024;

static BOOL _isContextHelpModeActive = NO;
static NSMutableDictionary *_registeredBooks = nil;
static NSString *_mainBundleDefaultBook = nil;
static BOOL _mainBundleRegistered = NO;
static NSPanel *_contextHelpPanel = nil;
static NSTextField *_contextHelpField = nil;

static NSArray *stringListFromInfoValue(id value) {
    if ([value isKindOfClass: [NSString class]])
        return [NSArray arrayWithObject: value];
    if ([value isKindOfClass: [NSArray class]])
        return value;
    return nil;
}

static BOOL isPathContainedInDir(NSString *path, NSString *dir) {
    if ([path length] == 0 || [dir length] == 0)
        return NO;
    NSString *canonPath = [[path stringByResolvingSymlinksInPath] stringByStandardizingPath];
    NSString *canonDir = [[dir stringByResolvingSymlinksInPath] stringByStandardizingPath];
    if ([canonPath isEqualToString: canonDir])
        return YES;
    NSString *prefix = [canonDir hasSuffix: @"/"] ? canonDir
                                                   : [canonDir stringByAppendingString: @"/"];
    return [canonPath hasPrefix: prefix];
}

static BOOL isRegularFileAtPath(NSFileManager *fm, NSString *path) {
    NSDictionary *attrs = [fm attributesOfItemAtPath: path error: NULL];
    return attrs != nil && [[attrs fileType] isEqualToString: NSFileTypeRegular];
}

static BOOL isHTMLFilename(NSString *name) {
    NSString *ext = [[name pathExtension] lowercaseString];
    return [ext isEqualToString: @"html"] || [ext isEqualToString: @"htm"] ||
           [ext isEqualToString: @"xhtml"];
}

static NSArray *collectHTMLFiles(NSString *rootDir) {
    NSMutableArray *result = [NSMutableArray array];
    NSFileManager *fm = [NSFileManager defaultManager];
    NSDirectoryEnumerator *en = [fm enumeratorAtPath: rootDir];
    NSString *rel = nil;

    while ((rel = [en nextObject]) != nil) {
        if ([result count] >= kHelpMaxHTMLFiles)
            break;
        if (!isHTMLFilename(rel))
            continue;
        NSString *full = [rootDir stringByAppendingPathComponent: rel];
        NSDictionary *attrs = [fm attributesOfItemAtPath: full error: NULL];
        if (attrs != nil &&
            [[attrs fileType] isEqualToString: NSFileTypeRegular] &&
            [attrs fileSize] <= kHelpMaxHTMLFileBytes) {
            [result addObject: full];
        }
    }
    [result sortUsingSelector: @selector(compare:)];
    return result;
}

static NSString *resolveHelpBookContentDir(NSString *folder) {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSBundle *helpBundle = [NSBundle bundleWithPath: folder];
    NSString *resources = [helpBundle resourcePath];
    BOOL isDir = NO;

    if (resources != nil && [fm fileExistsAtPath: resources isDirectory: &isDir] && isDir) {
        NSArray *preferred = [helpBundle preferredLocalizations];
        for (NSString *loc in preferred) {
            NSString *lproj = [resources stringByAppendingPathComponent:
                                                 [loc stringByAppendingPathExtension: @"lproj"]];
            BOOL lprojDir = NO;
            if ([fm fileExistsAtPath: lproj isDirectory: &lprojDir] && lprojDir &&
                [collectHTMLFiles(lproj) count] > 0) {
                return lproj;
            }
        }
        return resources;
    }
    return folder;
}

static NSString *readHTMLFile(NSString *path) {
    NSError *err = nil;
    NSString *text = [NSString stringWithContentsOfFile: path
                                               encoding: NSUTF8StringEncoding
                                                  error: &err];
    if (text == nil) {
        text = [NSString stringWithContentsOfFile: path
                                         encoding: NSISOLatin1StringEncoding
                                            error: NULL];
    }
    return text;
}

static BOOL isHTMLWhitespace(unichar c) {
    return c == ' ' || c == '\t' || c == '\r' || c == '\n';
}

static BOOL matchesASCIIAttrName(NSString *html, NSUInteger endIdx, const char *attr, NSUInteger attrLen) {
    if (endIdx < attrLen)
        return NO;
    NSUInteger startIdx = endIdx - attrLen;
    if (startIdx == 0 || !isHTMLWhitespace([html characterAtIndex: startIdx - 1]))
        return NO;
    NSUInteger i;
    for (i = 0; i < attrLen; i++) {
        unichar ch = [html characterAtIndex: startIdx + i];
        if (ch >= 'A' && ch <= 'Z')
            ch = (unichar) (ch + ('a' - 'A'));
        if (ch != (unichar) attr[i])
            return NO;
    }
    return YES;
}

static BOOL htmlContainsAnchor(NSString *html, NSString *anchor) {
    NSUInteger htmlLen = [html length];
    NSUInteger anchorLen = [anchor length];
    if (htmlLen == 0 || anchorLen == 0)
        return NO;

    NSUInteger searchPos = 0;
    while (searchPos + anchorLen < htmlLen) {
        NSRange found = [html rangeOfString: anchor
                                    options: 0
                                      range: NSMakeRange(searchPos, htmlLen - searchPos)];
        if (found.location == NSNotFound)
            break;
        searchPos = NSMaxRange(found);

        if (found.location == 0 || NSMaxRange(found) >= htmlLen)
            continue;
        unichar openQ = [html characterAtIndex: found.location - 1];
        unichar closeQ = [html characterAtIndex: NSMaxRange(found)];
        if ((openQ != '"' && openQ != '\'') || closeQ != openQ)
            continue;

        NSUInteger pos = found.location - 1;
        while (pos > 0 && isHTMLWhitespace([html characterAtIndex: pos - 1]))
            pos--;
        if (pos == 0 || [html characterAtIndex: pos - 1] != '=')
            continue;
        pos--;
        while (pos > 0 && isHTMLWhitespace([html characterAtIndex: pos - 1]))
            pos--;

        if (matchesASCIIAttrName(html, pos, "name", 4) ||
            matchesASCIIAttrName(html, pos, "id", 2)) {
            return YES;
        }
    }
    return NO;
}

static NSString *resolveBookEntryPage(NSDictionary *book) {
    NSString *folder = [book objectForKey: @"folder"];
    if (folder == nil)
        return nil;

    NSFileManager *fm = [NSFileManager defaultManager];
    NSBundle *helpBundle = [NSBundle bundleWithPath: folder];
    NSString *contentDir = resolveHelpBookContentDir(folder);
    NSDictionary *info = [helpBundle infoDictionary];

    NSMutableArray *candidates = [NSMutableArray array];
    id tocObj = [info objectForKey: @"CFBundleHelpTOCFile"];
    if ([tocObj isKindOfClass: [NSString class]] && [(NSString *) tocObj length] > 0)
        [candidates addObject: tocObj];
    id accessObj = [info objectForKey: @"HPDBookAccessPath"];
    if ([accessObj isKindOfClass: [NSString class]] && [(NSString *) accessObj length] > 0)
        [candidates addObject: accessObj];
    [candidates addObject: @"index.html"];
    [candidates addObject: @"index.htm"];

    for (NSString *name in candidates) {
        if (helpBundle != nil) {
            NSString *p = [helpBundle pathForResource: name ofType: nil];
            if (p != nil && isPathContainedInDir(p, folder) && isRegularFileAtPath(fm, p))
                return p;
        }
        NSString *p = [contentDir stringByAppendingPathComponent: name];
        if (isPathContainedInDir(p, folder) && isRegularFileAtPath(fm, p))
            return p;
        p = [folder stringByAppendingPathComponent: name];
        if (isPathContainedInDir(p, folder) && isRegularFileAtPath(fm, p))
            return p;
    }

    NSArray *htmlFiles = collectHTMLFiles(contentDir);
    if ([htmlFiles count] > 0)
        return [htmlFiles objectAtIndex: 0];
    return nil;
}

static NSString *percentEncodeFragment(NSString *fragment) {
    NSData *utf8 = [fragment dataUsingEncoding: NSUTF8StringEncoding];
    if (utf8 == nil)
        return nil;
    const unsigned char *bytes = (const unsigned char *) [utf8 bytes];
    NSUInteger len = [utf8 length];
    NSMutableString *out = [NSMutableString stringWithCapacity: len];
    NSUInteger i;
    for (i = 0; i < len; i++) {
        unsigned char c = bytes[i];
        if ((c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') ||
            (c >= '0' && c <= '9') || c == '-' || c == '.' || c == '_' || c == '~') {
            [out appendFormat: @"%c", c];
        } else {
            [out appendFormat: @"%%%02X", (unsigned int) c];
        }
    }
    return out;
}

static NSURL *fileURLWithAnchor(NSString *path, NSString *anchor) {
    NSURL *base = [NSURL fileURLWithPath: path];
    if (base == nil || [anchor length] == 0)
        return base;

    NSString *encoded = percentEncodeFragment(anchor);
    if (encoded == nil)
        return base;

    NSURL *withFrag = [NSURL URLWithString:
            [NSString stringWithFormat: @"%@#%@", [base absoluteString], encoded]];
    return withFrag != nil ? withFrag : base;
}

@implementation NSHelpManager

+ (NSHelpManager *) sharedHelpManager {
    static NSHelpManager *shared = nil;

    @synchronized(self) {
        if (shared == nil)
            shared = [[NSHelpManager alloc] init];
    }

    return shared;
}

+ (BOOL) isContextHelpModeActive {
    return _isContextHelpModeActive;
}

+ (void) setContextHelpModeActive: (BOOL) flag {
    BOOL normalized = flag ? YES : NO;
    if (_isContextHelpModeActive == normalized)
        return;

    _isContextHelpModeActive = normalized;
    if (!normalized && _contextHelpPanel != nil)
        [_contextHelpPanel orderOut: nil];

    NSString *note = normalized ? NSContextHelpModeDidActivateNotification
                                : NSContextHelpModeDidDeactivateNotification;
    [[NSNotificationCenter defaultCenter] postNotificationName: note
                                                        object: [self sharedHelpManager]];
}

- init {
    self = [super init];
    if (self != nil) {
        _objectToText = NSCreateMapTable(NSNonOwnedPointerMapKeyCallBacks,
                                         NSObjectMapValueCallBacks, 0);
    }
    return self;
}

- (void) dealloc {
    if (_objectToText != NULL)
        NSFreeMapTable(_objectToText);
    [super dealloc];
}

- (BOOL) registerBooksInBundle: (NSBundle *) bundle {
    if (bundle == nil)
        return NO;

    NSDictionary *info = [bundle infoDictionary];
    NSArray *folders = stringListFromInfoValue([info objectForKey: @"CFBundleHelpBookFolder"]);
    NSArray *names = stringListFromInfoValue([info objectForKey: @"CFBundleHelpBookName"]);
    if ([folders count] == 0)
        return NO;

    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *bundlePath = [bundle bundlePath];
    NSString *resPath = [bundle resourcePath];
    BOOL registeredAny = NO;

    @synchronized([NSHelpManager class]) {
        if (_registeredBooks == nil)
            _registeredBooks = [[NSMutableDictionary alloc] init];

        NSUInteger i;
        for (i = 0; i < [folders count]; i++) {
            id folderObj = [folders objectAtIndex: i];
            if (![folderObj isKindOfClass: [NSString class]] || [(NSString *) folderObj length] == 0)
                continue;
            NSString *folderName = (NSString *) folderObj;

            NSString *resolved = [bundle pathForResource: folderName ofType: nil];
            if (resolved == nil && resPath != nil)
                resolved = [resPath stringByAppendingPathComponent: folderName];

            BOOL isDir = NO;
            if (resolved == nil ||
                !isPathContainedInDir(resolved, bundlePath) ||
                ![fm fileExistsAtPath: resolved isDirectory: &isDir] || !isDir) {
                continue;
            }

            NSBundle *helpBundle = [NSBundle bundleWithPath: resolved];
            NSDictionary *helpInfo = [helpBundle infoDictionary];

            NSString *bookName = nil;
            if (i < [names count] && [[names objectAtIndex: i] isKindOfClass: [NSString class]])
                bookName = [names objectAtIndex: i];
            if ([bookName length] == 0) {
                id bid = [helpInfo objectForKey: @"CFBundleIdentifier"];
                if ([bid isKindOfClass: [NSString class]])
                    bookName = bid;
            }
            if ([bookName length] == 0) {
                id title = [helpInfo objectForKey: @"HPDBookTitle"];
                if ([title isKindOfClass: [NSString class]])
                    bookName = title;
            }
            if ([bookName length] == 0)
                bookName = folderName;

            NSDictionary *entry = [NSDictionary dictionaryWithObjectsAndKeys:
                    resolved, @"folder",
                    bookName, @"name",
                    nil];
            [_registeredBooks setObject: entry forKey: bookName];

            id helpId = [helpInfo objectForKey: @"CFBundleIdentifier"];
            if ([helpId isKindOfClass: [NSString class]] && [(NSString *) helpId length] > 0)
                [_registeredBooks setObject: entry forKey: helpId];
            id helpTitle = [helpInfo objectForKey: @"HPDBookTitle"];
            if ([helpTitle isKindOfClass: [NSString class]] && [(NSString *) helpTitle length] > 0)
                [_registeredBooks setObject: entry forKey: helpTitle];

            if (bundle == [NSBundle mainBundle] && _mainBundleDefaultBook == nil) {
                _mainBundleDefaultBook = [bookName copy];
            }
            registeredAny = YES;
        }

        if (bundle == [NSBundle mainBundle])
            _mainBundleRegistered = YES;
    }

    return registeredAny;
}

- (NSArray *) _booksForName: (NSString *) bookName {
    NSMutableArray *result = [NSMutableArray array];
    @synchronized([NSHelpManager class]) {
        if (!_mainBundleRegistered) {
            _mainBundleRegistered = YES;
            [self registerBooksInBundle: [NSBundle mainBundle]];
        }
        if ([bookName length] > 0) {
            NSDictionary *book = [_registeredBooks objectForKey: bookName];
            if (book != nil)
                [result addObject: book];
            return result;
        }

        NSMutableSet *seenFolders = [NSMutableSet set];
        if (_mainBundleDefaultBook != nil) {
            NSDictionary *defBook = [_registeredBooks objectForKey: _mainBundleDefaultBook];
            if (defBook != nil) {
                [result addObject: defBook];
                [seenFolders addObject: [defBook objectForKey: @"folder"]];
            }
        }
        NSArray *keys = [[_registeredBooks allKeys] sortedArrayUsingSelector: @selector(compare:)];
        for (NSString *k in keys) {
            NSDictionary *book = [_registeredBooks objectForKey: k];
            NSString *folder = [book objectForKey: @"folder"];
            if (folder != nil && ![seenFolders containsObject: folder]) {
                [seenFolders addObject: folder];
                [result addObject: book];
            }
        }
    }
    return result;
}

- (NSAttributedString *) contextHelpForObject: object {
    if (object == nil)
        return nil;
    @synchronized(self) {
        NSAttributedString *val = (NSAttributedString *) NSMapGet(_objectToText, object);
        return [[val retain] autorelease];
    }
}

- (void) setContextHelp: (NSAttributedString *) text forObject: object {
    if (object == nil)
        return;
    @synchronized(self) {
        if (text == nil) {
            NSMapRemove(_objectToText, object);
            return;
        }
        NSAttributedString *copied = [[text copy] autorelease];
        NSMapInsert(_objectToText, object, copied);
    }
}

- (void) removeContextHelpForObject: object {
    if (object == nil)
        return;
    @synchronized(self) {
        NSMapRemove(_objectToText, object);
    }
}

- (BOOL) showContextHelpForObject: object locationHint: (NSPoint) hintPoint {
    NSAttributedString *helpText = [self contextHelpForObject: object];
    if (helpText == nil || [helpText length] == 0) {
        if (_contextHelpPanel != nil)
            [_contextHelpPanel orderOut: nil];
        return NO;
    }

    if (_contextHelpPanel == nil) {
        _contextHelpPanel = [[NSPanel alloc]
                initWithContentRect: NSMakeRect(0, 0, 200, 40)
                          styleMask: NSWindowStyleMaskBorderless
                            backing: NSBackingStoreBuffered
                              defer: YES];
        [_contextHelpPanel setLevel: NSFloatingWindowLevel];
        [_contextHelpPanel setHidesOnDeactivate: YES];
        [_contextHelpPanel setReleasedWhenClosed: NO];
        [_contextHelpPanel setBackgroundColor:
                [NSColor colorWithCalibratedRed: 1.0 green: 0.99 blue: 0.82 alpha: 1.0]];

        _contextHelpField = [[NSTextField alloc]
                initWithFrame: NSMakeRect(6, 4, 188, 32)];
        [_contextHelpField setEditable: NO];
        [_contextHelpField setSelectable: NO];
        [_contextHelpField setBordered: NO];
        [_contextHelpField setDrawsBackground: NO];
        [[_contextHelpField cell] setWraps: YES];
        [[_contextHelpPanel contentView] addSubview: _contextHelpField];
    }

    [_contextHelpField setAttributedStringValue: helpText];
    NSSize fitSize = [[_contextHelpField cell] cellSizeForBounds: NSMakeRect(0, 0, 320.0, 240.0)];
    if (fitSize.width > 320.0)
        fitSize.width = 320.0;
    if (fitSize.width < 40.0)
        fitSize.width = 40.0;
    if (fitSize.height < 18.0)
        fitSize.height = 18.0;

    NSRect fieldFrame = NSMakeRect(6.0, 4.0, fitSize.width, fitSize.height);
    [_contextHelpField setFrame: fieldFrame];

    CGFloat panelW = fieldFrame.size.width + 12.0;
    CGFloat panelH = fieldFrame.size.height + 8.0;
    NSRect panelFrame = NSMakeRect(hintPoint.x, hintPoint.y, panelW, panelH);

    NSScreen *screen = [NSScreen mainScreen];
    if (screen != nil) {
        NSRect vis = [screen visibleFrame];
        if (NSMaxX(panelFrame) > NSMaxX(vis))
            panelFrame.origin.x = NSMaxX(vis) - panelW;
        if (panelFrame.origin.x < vis.origin.x)
            panelFrame.origin.x = vis.origin.x;
        if (NSMaxY(panelFrame) > NSMaxY(vis))
            panelFrame.origin.y = NSMaxY(vis) - panelH;
        if (panelFrame.origin.y < vis.origin.y)
            panelFrame.origin.y = vis.origin.y;
    }

    [_contextHelpPanel setFrame: panelFrame display: YES];
    [_contextHelpPanel orderFront: nil];
    return YES;
}

- (BOOL) _openHelpAnchor: (NSString *) anchor inBook: (NSString *) bookName {
    NSArray *books = [self _booksForName: bookName];
    if ([books count] == 0)
        return NO;

    NSURL *targetURL = nil;

    if ([anchor length] > 0) {
        for (NSDictionary *book in books) {
            NSString *contentDir = resolveHelpBookContentDir([book objectForKey: @"folder"]);
            NSArray *htmlFiles = collectHTMLFiles(contentDir);
            for (NSString *path in htmlFiles) {
                if (htmlContainsAnchor(readHTMLFile(path), anchor)) {
                    targetURL = fileURLWithAnchor(path, anchor);
                    break;
                }
            }
            if (targetURL != nil)
                break;
        }
    }

    if (targetURL == nil) {
        for (NSDictionary *book in books) {
            NSString *entryPage = resolveBookEntryPage(book);
            if (entryPage != nil) {
                targetURL = [NSURL fileURLWithPath: entryPage];
                break;
            }
        }
    }

    if (targetURL == nil)
        return NO;

    return [[NSWorkspace sharedWorkspace] openURL: targetURL];
}

- (void) findString: (NSString *) string inBook: (NSString *) bookName {
    NSArray *books = [self _booksForName: bookName];
    if ([books count] == 0)
        return;

    if ([string length] > 0) {
        for (NSDictionary *book in books) {
            NSString *contentDir = resolveHelpBookContentDir([book objectForKey: @"folder"]);
            NSArray *htmlFiles = collectHTMLFiles(contentDir);
            for (NSString *path in htmlFiles) {
                NSString *html = readHTMLFile(path);
                if (html != nil &&
                    [html rangeOfString: string options: NSCaseInsensitiveSearch].location != NSNotFound) {
                    [[NSWorkspace sharedWorkspace] openURL: [NSURL fileURLWithPath: path]];
                    return;
                }
            }
        }
    }

    [self _openHelpAnchor: nil inBook: bookName];
}

- (void) openHelpAnchor: (NSString *) anchor inBook: (NSString *) bookName {
    [self _openHelpAnchor: anchor inBook: bookName];
}

@end

@implementation NSBundle (NSBundleHelpExtension)

- (NSAttributedString *) contextHelpForKey: (NSString *) key {
    if ([key length] == 0)
        return nil;

    NSString *plistPath = [self pathForResource: @"ContextHelp" ofType: @"plist"];
    if (plistPath == nil)
        return nil;

    NSDictionary *dict = [NSDictionary dictionaryWithContentsOfFile: plistPath];
    id value = [dict objectForKey: key];
    if ([value isKindOfClass: [NSData class]]) {
        return [[[NSAttributedString alloc] initWithRTF: value
                                     documentAttributes: NULL] autorelease];
    }
    if ([value isKindOfClass: [NSString class]]) {
        return [[[NSAttributedString alloc] initWithString: value] autorelease];
    }
    return nil;
}

@end
