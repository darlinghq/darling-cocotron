#import <AppKit/NSApplication.h>
#import <Foundation/NSObject.h>

@protocol NSUserInterfaceItemSearching <NSObject>

#if __BLOCKS__
- (void) searchForItemsWithSearchString: (NSString *) searchString
                           resultLimit: (NSInteger) resultLimit
                    matchedItemHandler: (void (^)(NSArray *items)) handleMatchedItems;
#endif
- (NSArray<NSString *> *) localizedTitlesForItem: (id) item;
- (void) performActionForItem: (id) item;

@end

@interface NSApplication (NSUserInterfaceItemSearching)
- (BOOL) searchString: (NSString *) searchString
    inUserInterfaceItemString: (NSString *) itemString
                  searchRange: (NSRange) searchRange
                   foundRange: (nullable NSRange *) foundRange;
- (void) registerUserInterfaceItemSearchHandler: (id<NSUserInterfaceItemSearching>) handler;
- (void) unregisterUserInterfaceItemSearchHandler: (id<NSUserInterfaceItemSearching>) handler;
@end
