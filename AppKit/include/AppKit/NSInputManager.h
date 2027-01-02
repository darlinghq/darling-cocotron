#import <Foundation/NSObject.h>
#import <Foundation/NSRange.h>
#import <AppKit/AppKitIvarLayout.h>

@class NSEvent, NSImage, NSString;

@interface NSInputManager : NSObject {
    NS_LEGACY_IVAR_PAD(_NSInputManagerReserved, 60)
}

+ (NSInputManager *) currentInputManager;
+ (void) cycleToNextInputLanguage: (nullable id) sender;
+ (void) cycleToNextInputServerInLanguage: (nullable id) sender;
- (nullable instancetype) initWithName: (NSString *) name host: (nullable NSString *) host;
- (nullable NSImage *) image;
- (nullable NSString *) language;
- (nullable NSString *) localizedInputManagerName;
- (nullable id) server;
- (BOOL) wantsToDelayTextChangeNotifications;
- (BOOL) wantsToInterpretAllKeystrokes;
- (void) markedTextAbandoned: (id) client;
- (void) markedTextSelectionChanged: (NSRange) newSelection client: (id) client;
- (BOOL) wantsToHandleMouseEvents;
- (BOOL) handleMouseEvent: (NSEvent *) event;

@end
