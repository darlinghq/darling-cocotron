#import <AppKit/AppKitExport.h>
#import <Foundation/NSObject.h>
#import <AppKit/AppKitIvarLayout.h>

@class NSArray, NSMutableArray, NSMutableDictionary, NSViewController, NSPrintInfo, NSWindow;
@class NSView, NSViewController;

typedef NS_OPTIONS(NSInteger, NSPrintPanelOptions) {

    NSPrintPanelShowsCopies = 1 << 0,
    NSPrintPanelShowsPageRange = 1 << 1,
    NSPrintPanelShowsPaperSize = 1 << 2,
    NSPrintPanelShowsOrientation = 1 << 3,
    NSPrintPanelShowsScaling = 1 << 4,
    NSPrintPanelShowsPrintSelection = 1 << 5,
    NSPrintPanelShowsPageSetupAccessory = 1 << 8,
    NSPrintPanelShowsPreview = 1 << 17
};

typedef NS_ENUM(NSInteger, NSPrintPanelResult) {
    NSPrintPanelResultCancelled = 0,
    NSPrintPanelResultPrinted,
};

typedef NSString *NSPrintPanelJobStyleHint NS_TYPED_ENUM;

APPKIT_EXPORT NSPrintPanelJobStyleHint const NSPrintPhotoJobStyleHint;
APPKIT_EXPORT NSPrintPanelJobStyleHint const NSPrintAllPresetsJobStyleHint;
APPKIT_EXPORT NSPrintPanelJobStyleHint const NSPrintNoPresetsJobStyleHint;

@interface NSPrintPanel : NSObject {
    NSMutableDictionary *_attributes;
    NSInteger _options;
    NSMutableArray *_accessoryControllers;
    NS_LEGACY_IVAR_PAD(_NSPrintPanelReserved, 232)
}

+ (NSPrintPanel *) printPanel;

- (void) setOptions: (NSPrintPanelOptions) options;
- (NSPrintPanelOptions) options;

- (int) runModal;
- (int) runModalWithPrintInfo: (NSPrintInfo *) printInfo;
- (void) beginSheetWithPrintInfo: (NSPrintInfo *) printInfo
                  modalForWindow: (NSWindow *) docWindow
                        delegate: (id) delegate
                  didEndSelector: (SEL) didEndSelector
                     contextInfo: (void *) contextInfo;

- (void) updateFromPrintInfo;
- (void) finalWritePrintInfo;

// Stored only: the print panel doesn't show accessory views.
- (NSArray *) accessoryControllers;
- (void) addAccessoryController: (NSViewController *) controller;
- (void) removeAccessoryController: (NSViewController *) controller;

@property(nullable, retain) NSView *accessoryView;
@property(readonly, retain) NSPrintInfo *printInfo;
#if __BLOCKS__
- (void) beginSheetUsingPrintInfo: (NSPrintInfo *) printInfo onWindow: (NSWindow *) parentWindow
              completionHandler: (nullable void (^)(NSInteger result)) completionHandler API_AVAILABLE(macos(10.9));
#endif

@property(null_resettable, copy) NSString *defaultButtonTitle;
@property(nullable, copy) NSString *helpAnchor;
@property(nullable, copy) NSPrintPanelJobStyleHint jobStyleHint;
@end

@protocol NSPrintPanelAccessorizing <NSObject>
@required
- (NSArray<NSDictionary<NSString *, NSString *> *> *) localizedSummaryItems;
@optional
- (NSSet<NSString *> *) keyPathsForValuesAffectingPreview;
@end

APPKIT_EXPORT NSString *const NSPrintPanelAccessorySummaryItemNameKey;
APPKIT_EXPORT NSString *const NSPrintPanelAccessorySummaryItemDescriptionKey;
