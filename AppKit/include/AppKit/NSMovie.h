#import <Foundation/Foundation.h>
#import <AppKit/AppKitIvarLayout.h>

@class QTMovie;

@interface NSMovie : NSObject {
    NS_LEGACY_IVAR_PAD(_NSMovieReserved, 20)
}

- (nullable instancetype) initWithMovie: (void *) movie;
- (nullable instancetype) initWithCoder: (NSCoder *) coder;
- (nullable QTMovie *) QTMovie;
+ (NSArray *) movieUnfilteredPasteboardTypes;

@end