#import <AppKit/NSMovie.h>

@implementation NSMovie

+ (NSArray *) movieUnfilteredPasteboardTypes {
    return [[[NSArray alloc] init] autorelease];
}

// The movie framework needed to open or decode an NSMovie is unavailable.
- (instancetype) initWithMovie: (void *) movie {
    [self release];
    return nil;
}

- (instancetype) initWithCoder: (NSCoder *) coder {
    [self release];
    return nil;
}

- (QTMovie *) QTMovie {
    return nil;
}

@end