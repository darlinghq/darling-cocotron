/*
 This file is part of Darling.

 Copyright (C) 2026 Darling Developers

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

#import <AppKit/AppKitExport.h>
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef NSString *NSStoryboardSegueIdentifier NS_SWIFT_BRIDGED_TYPEDEF;

API_AVAILABLE(macos(10.10))
// The instance layout (five pointers after isa) is the one macOS has, since segue subclasses compiled for the legacy
// 32-bit runtime fix their own instance variables behind it.
@interface NSStoryboardSegue : NSObject {
#if __BLOCKS__
    void (^_performHandler)(void);
#else
    id _performHandler;
#endif /* __BLOCKS__ */
    NSStoryboardSegueIdentifier _identifier;
    id _sourceController;
    id _destinationController;
#if __BLOCKS__
    void (^_prepareHandler)(void); // unused: reserves the macOS layout
#else
    id _prepareHandler;
#endif /* __BLOCKS__ */
}

#if __BLOCKS__
+ (instancetype) segueWithIdentifier: (NSStoryboardSegueIdentifier) identifier
                              source: (id) sourceController
                         destination: (id) destinationController
                      performHandler: (void (^)(void)) performHandler;
#endif /* __BLOCKS__ */

- (instancetype) initWithIdentifier: (NSStoryboardSegueIdentifier) identifier
                             source: (id) sourceController
                        destination: (id) destinationController NS_DESIGNATED_INITIALIZER;

@property(nullable, readonly, copy) NSStoryboardSegueIdentifier identifier;
@property(readonly, strong) id sourceController;
@property(readonly, strong) id destinationController;

- (void) perform;

@end

@protocol NSSeguePerforming <NSObject>

@optional

- (void) prepareForSegue: (NSStoryboardSegue *) segue
                  sender: (nullable id) sender NS_SWIFT_UI_ACTOR API_AVAILABLE(macos(10.10));
- (void) performSegueWithIdentifier: (NSStoryboardSegueIdentifier) identifier
                             sender: (nullable id) sender NS_SWIFT_UI_ACTOR API_AVAILABLE(macos(10.10));
- (BOOL) shouldPerformSegueWithIdentifier: (NSStoryboardSegueIdentifier) identifier
                                   sender: (nullable id) sender NS_SWIFT_UI_ACTOR API_AVAILABLE(macos(10.10));

@end

NS_ASSUME_NONNULL_END
