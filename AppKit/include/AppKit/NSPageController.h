#import <Foundation/Foundation.h>
#import <AppKit/AppKitIvarLayout.h>
#import <AppKit/NSAnimation.h>
#import <AppKit/NSViewController.h>

NS_ASSUME_NONNULL_BEGIN

@class NSPageController;

typedef NSString *NSPageControllerObjectIdentifier;

typedef NS_ENUM(NSInteger, NSPageControllerTransitionStyle) {
    NSPageControllerTransitionStyleStackHistory,
    NSPageControllerTransitionStyleStackBook,
    NSPageControllerTransitionStyleHorizontalStrip,
};

@protocol NSPageControllerDelegate <NSObject>
@optional
- (NSPageControllerObjectIdentifier) pageController: (NSPageController *) pageController
                                identifierForObject: (id) object;
- (NSViewController *) pageController: (NSPageController *) pageController
          viewControllerForIdentifier: (NSPageControllerObjectIdentifier) identifier;
- (void) pageController: (NSPageController *) pageController
  prepareViewController: (NSViewController *) viewController
             withObject: (nullable id) object;
- (NSRect) pageController: (NSPageController *) pageController frameForObject: (nullable id) object;
- (void) pageController: (NSPageController *) pageController didTransitionToObject: (id) object;
- (void) pageControllerWillStartLiveTransition: (NSPageController *) pageController;
- (void) pageControllerDidEndLiveTransition: (NSPageController *) pageController;
@end

// Legacy ObjC ABI (i386): instance size must stay 0x78, Apple's. Add new state
// to the extra struct, never as an ivar.
@interface NSPageController : NSViewController <NSAnimatablePropertyContainer> {
    NS_LEGACY_IVAR_PAD(_NSPageControllerReserved, 64)
    NS_EXTRA_IVARS_BEGIN(NSPageController)
        id<NSPageControllerDelegate> _delegate; // weak
        NSArray *_arrangedObjects;
        NSDictionary *_animations;
        NSViewController *_selectedViewController;
        NSMutableDictionary *_viewControllersByIdentifier;
        NSInteger _selectedIndex;
        NSPageControllerTransitionStyle _transitionStyle;
        NSUInteger _animatorCalls; // in progress: these tell the delegate nothing
    NS_EXTRA_IVARS_END(NSPageController)
}

@property(nullable, weak) id<NSPageControllerDelegate> delegate;
@property(copy) NSArray *arrangedObjects;
@property(nullable, readonly, strong) NSViewController *selectedViewController;
@property NSInteger selectedIndex;
@property NSPageControllerTransitionStyle transitionStyle;

- (void) navigateForwardToObject: (id) object;
- (IBAction) navigateForward: (nullable id) sender;
- (IBAction) navigateBack: (nullable id) sender;
- (IBAction) takeSelectedIndexFrom: (nullable id) sender;
- (void) completeTransition;

@end

NS_ASSUME_NONNULL_END
