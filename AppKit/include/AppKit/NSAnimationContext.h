/* Copyright (c) 2007 Christopher J. W. Lloyd

 Permission is hereby granted, free of charge, to any person obtaining a copy of
 this software and associated documentation files (the "Software"), to deal in
 the Software without restriction, including without limitation the rights to
 use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies
 of the Software, and to permit persons to whom the Software is furnished to do
 so, subject to the following conditions:

 The above copyright notice and this permission notice shall be included in all
 copies or substantial portions of the Software.

 THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
 IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
 FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
 AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
 LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
 OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
 SOFTWARE. */
#import <Foundation/NSDate.h>
#import <AppKit/AppKitIvarLayout.h>
#import <Foundation/NSObject.h>

@class CAMediaTimingFunction;

// Animations aren't run: changes made in a group take effect immediately.
@interface NSAnimationContext : NSObject <NSCopying> {
    NSTimeInterval _duration;
    NS_LEGACY_IVAR_PAD(_NSAnimationContextReserved, 16)
    NS_EXTRA_IVARS_BEGIN(NSAnimationContext)
#if __BLOCKS__
        void (^_completionHandler)(void);
#else
        id _completionHandler;
#endif /* __BLOCKS__ */
        BOOL _allowsImplicitAnimation;
        CAMediaTimingFunction *_timingFunction;
    NS_EXTRA_IVARS_END(NSAnimationContext)
}

// The declarations are nonnull unless marked, as in the macOS header: Swift sees NSAnimationContext, not
// NSAnimationContext!, for the context a group's block gets and for -currentContext.
NS_ASSUME_NONNULL_BEGIN

#if __BLOCKS__
+ (void) runAnimationGroup: (void (NS_NOESCAPE ^)(NSAnimationContext *context)) changes
         completionHandler: (nullable void (^)(void)) completionHandler;
#endif /* __BLOCKS__ */

#if __BLOCKS__
+ (void) runAnimationGroup: (void (NS_NOESCAPE ^)(NSAnimationContext *context)) changes;
#endif /* __BLOCKS__ */

// Nested groups: -endGrouping runs the completion handler of the group it closes.
+ (void) beginGrouping;
+ (void) endGrouping;

@property (class, readonly, strong, nonnull) NSAnimationContext *currentContext NS_SWIFT_NAME(current);

- (void) setDuration: (NSTimeInterval) duration;
- (NSTimeInterval) duration;

// Called once the group's changes are over; a group applies its changes at once, so that is when it ends.
#if __BLOCKS__
@property(copy, nullable) void (^completionHandler)(void);
#endif /* __BLOCKS__ */
@property BOOL allowsImplicitAnimation;
@property(retain, nullable) CAMediaTimingFunction *timingFunction;

NS_ASSUME_NONNULL_END

@end
