// Copyright (C) 2026 Lubos Dolezel
//
// Private NSImage selectors, seen missing as runtime exceptions in Darling (Terminal, Dictionary).
#import <AppKit/NSImage.h>

@interface NSImage (DarlingPrivate)
#ifdef __BLOCKS__
+ (instancetype) imageWithSize: (NSSize) size drawHandler: (BOOL (^)(NSRect destinationRect)) handler;
#endif /* __BLOCKS__ */
- (NSImage *) _imageWithConfiguration: (id) configuration;
@end
