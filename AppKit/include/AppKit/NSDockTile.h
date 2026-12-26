#import <Foundation/NSGeometry.h>
#import <Foundation/NSObject.h>
#import <AppKit/AppKitIvarLayout.h>

@class NSView;

@interface NSDockTile : NSObject {
    id _owner;
    NSSize _size;
    NSString *_badgeLabel;
    NSView *_contentView;
    BOOL _showsApplicationBadge;
    NS_LEGACY_IVAR_PAD(_NSDockTileReserved, 32)
}

@property (readonly) NSSize size;
- owner;

@property (copy) NSString *badgeLabel;
@property (retain) NSView *contentView;
@property BOOL showsApplicationBadge;


- (void) display;

@end

@protocol NSDockTilePlugIn <NSObject>

@end
