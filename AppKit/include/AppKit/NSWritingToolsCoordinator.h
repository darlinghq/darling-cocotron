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

#import <AppKit/NSTextView.h>
#import <AppKit/NSWritingToolsCoordinatorContext.h>

NS_ASSUME_NONNULL_BEGIN

@class NSBezierPath, NSTextPreview, NSView, NSWritingToolsCoordinator, NSWritingToolsCoordinatorAnimationParameters;

// Only the types: Apple's pages name the constants but give no values.
typedef NSInteger NSWritingToolsCoordinatorContextScope API_AVAILABLE(macos(15.2));
typedef NSInteger NSWritingToolsCoordinatorState API_AVAILABLE(macos(15.2));
typedef NSInteger NSWritingToolsCoordinatorTextAnimation API_AVAILABLE(macos(15.2));
typedef NSInteger NSWritingToolsCoordinatorTextReplacementReason API_AVAILABLE(macos(15.2));
typedef NSInteger NSWritingToolsCoordinatorTextUpdateReason API_AVAILABLE(macos(15.2));
typedef NSUInteger NSWritingToolsResultOptions API_AVAILABLE(macos(15.0));

// Never called: there are no Writing Tools.
API_AVAILABLE(macos(15.2))
@protocol NSWritingToolsCoordinatorDelegate <NSObject>
#if __BLOCKS__
- (void) writingToolsCoordinator: (NSWritingToolsCoordinator *) writingToolsCoordinator
        requestsContextsForScope: (NSWritingToolsCoordinatorContextScope) scope
                      completion: (void (^)(NSArray<NSWritingToolsCoordinatorContext *> *)) completion;
- (void) writingToolsCoordinator: (NSWritingToolsCoordinator *) writingToolsCoordinator
                    replaceRange: (NSRange) range
                       inContext: (NSWritingToolsCoordinatorContext *) context
                    proposedText: (NSAttributedString *) replacementText
                          reason: (NSWritingToolsCoordinatorTextReplacementReason) reason
             animationParameters: (nullable NSWritingToolsCoordinatorAnimationParameters *) animationParameters
                      completion: (void (^)(NSAttributedString *_Nullable attributedString)) completion;
- (void) writingToolsCoordinator: (NSWritingToolsCoordinator *) writingToolsCoordinator
                    selectRanges: (NSArray<NSValue *> *) ranges
                       inContext: (NSWritingToolsCoordinatorContext *) context
                      completion: (void (^)(void)) completion;
- (void) writingToolsCoordinator: (NSWritingToolsCoordinator *) writingToolsCoordinator
    requestsPreviewForTextAnimation: (NSWritingToolsCoordinatorTextAnimation) textAnimation
                         ofRange: (NSRange) range
                       inContext: (NSWritingToolsCoordinatorContext *) context
                      completion: (void (^)(NSArray<NSTextPreview *> *_Nullable textPreviews)) completion;
- (void) writingToolsCoordinator: (NSWritingToolsCoordinator *) writingToolsCoordinator
          requestsPreviewForRect: (NSRect) rect
                       inContext: (NSWritingToolsCoordinatorContext *) context
                      completion: (void (^)(NSTextPreview *_Nullable textPreview)) completion;
- (void) writingToolsCoordinator: (NSWritingToolsCoordinator *) writingToolsCoordinator
         prepareForTextAnimation: (NSWritingToolsCoordinatorTextAnimation) textAnimation
                        forRange: (NSRange) range
                       inContext: (NSWritingToolsCoordinatorContext *) context
                      completion: (void (^)(void)) completion;
- (void) writingToolsCoordinator: (NSWritingToolsCoordinator *) writingToolsCoordinator
             finishTextAnimation: (NSWritingToolsCoordinatorTextAnimation) textAnimation
                        forRange: (NSRange) range
                       inContext: (NSWritingToolsCoordinatorContext *) context
                      completion: (void (^)(void)) completion;
- (void) writingToolsCoordinator: (NSWritingToolsCoordinator *) writingToolsCoordinator
    requestsBoundingBezierPathsForRange: (NSRange) range
                       inContext: (NSWritingToolsCoordinatorContext *) context
                      completion: (void (^)(NSArray<NSBezierPath *> *bezierPaths)) completion;
- (void) writingToolsCoordinator: (NSWritingToolsCoordinator *) writingToolsCoordinator
    requestsUnderlinePathsForRange: (NSRange) range
                       inContext: (NSWritingToolsCoordinatorContext *) context
                      completion: (void (^)(NSArray<NSBezierPath *> *bezierPaths)) completion;
#endif

@optional
#if __BLOCKS__
- (void) writingToolsCoordinator: (NSWritingToolsCoordinator *) writingToolsCoordinator
               willChangeToState: (NSWritingToolsCoordinatorState) newState
                      completion: (void (^)(void)) completion;
- (void) writingToolsCoordinator: (NSWritingToolsCoordinator *) writingToolsCoordinator
    requestsSingleContainerSubrangesOfRange: (NSRange) range
                       inContext: (NSWritingToolsCoordinatorContext *) context
                      completion: (void (^)(NSArray<NSValue *> *)) completion;
- (void) writingToolsCoordinator: (NSWritingToolsCoordinator *) writingToolsCoordinator
    requestsDecorationContainerViewForRange: (NSRange) range
                       inContext: (NSWritingToolsCoordinatorContext *) context
                      completion: (void (^)(NSView *)) completion;
#endif

@end

API_AVAILABLE(macos(15.2))
@interface NSWritingToolsCoordinator : NSObject {
    id<NSWritingToolsCoordinatorDelegate> _delegate; // weak
    NSView *_view;                                   // weak
    NSView *_effectContainerView;                    // weak
    NSView *_decorationContainerView;                // weak
    NSWritingToolsBehavior _preferredBehavior;
    NSWritingToolsResultOptions _preferredResultOptions;
    BOOL _includesTextListMarkers;
}

@property(class, readonly) BOOL isWritingToolsAvailable;

- (instancetype) initWithDelegate: (nullable id<NSWritingToolsCoordinatorDelegate>) delegate;

@property(weak, readonly, nullable) id<NSWritingToolsCoordinatorDelegate> delegate;
// Set by -[NSView setWritingToolsCoordinator:].
@property(weak, readonly, nullable) NSView *view;
@property(weak, nullable) NSView *effectContainerView;
@property(weak, nullable) NSView *decorationContainerView;
@property NSWritingToolsBehavior preferredBehavior;
@property(readonly) NSWritingToolsBehavior behavior;
@property(readonly) NSWritingToolsCoordinatorState state;
@property NSWritingToolsResultOptions preferredResultOptions;
@property(readonly) NSWritingToolsResultOptions resultOptions;
@property BOOL includesTextListMarkers API_AVAILABLE(macos(26.0));

- (void) stopWritingTools;
- (void) updateRange: (NSRange) range
                    withText: (NSAttributedString *) replacementText
                      reason: (NSWritingToolsCoordinatorTextUpdateReason) reason
    forContextWithIdentifier: (NSUUID *) contextID;
- (void) updateForReflowedTextInContextWithIdentifier: (NSUUID *) contextID;

@end

API_AVAILABLE(macos(15.2))
@interface NSWritingToolsCoordinatorAnimationParameters : NSObject {
    NS_LEGACY_IVAR_PAD(_NSWritingToolsCoordinatorAnimationParametersReserved, 4)
    NS_EXTRA_IVARS_BEGIN(NSWritingToolsCoordinatorAnimationParameters)
#if __BLOCKS__
        id _progressHandler;
        id _completionHandler;
#endif
        BOOL _unused;
    NS_EXTRA_IVARS_END(NSWritingToolsCoordinatorAnimationParameters)
}

@property(readonly) CGFloat duration;
@property(readonly) CGFloat delay;
#if __BLOCKS__
@property(nullable, copy) void (^progressHandler)(float progress);
@property(nullable, copy) void (^completionHandler)(void);
#endif
@end

NS_ASSUME_NONNULL_END
