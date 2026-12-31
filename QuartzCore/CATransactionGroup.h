#import <Foundation/NSObject.h>

@class NSMutableDictionary;

@interface CATransactionGroup : NSObject {
    NSMutableDictionary *_values;
    // Created by CATransaction itself rather than by +begin; committed from
    // the run loop.
    BOOL _implicit;
    // An implicit group whose commit was asked for (by the run loop or by
    // +flush) while explicit transactions were still nested in it.
    BOOL _commitWhenUnnested;
    BOOL _inheritsCompletionBlock;
}

- initImplicit: (BOOL) implicit;
// For a transaction begun inside `outer` (nil for none): it starts with the
// values of that one. Changes to them end with it.
- initInside: (CATransactionGroup *) outer;

- (BOOL) isImplicit;
- (BOOL) commitWhenUnnested;
- (void) setCommitWhenUnnested: (BOOL) value;

- valueForKey: (NSString *) key;
- (void) setValue: value forKey: (NSString *) key;
// The completion block that was set in this transaction itself. An inherited
// one belongs to the outer transaction, which runs it.
- ownCompletionBlock;

@end
