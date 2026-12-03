#import <AppKit/NSPredicateEditor.h>
#import <Foundation/NSRaise.h>

@implementation NSPredicateEditor

- (void) dealloc {
    if (NS_EXTRA_ALLOCATED(NSPredicateEditor, self))
        [NS_EXTRA(NSPredicateEditor, self)->_rowTemplates release];
    NS_EXTRA_FREE(NSPredicateEditor, self);
    [super dealloc];
}

// The templates the editor shows its rows with. Kept only: there is no rule editor to build rows from them (GUESS, not confirmed on a Mac).
- (NSArray *) rowTemplates {
    return NS_EXTRA(NSPredicateEditor, self)->_rowTemplates;
}

- (void) setRowTemplates: (NSArray *) rowTemplates {
    rowTemplates = [rowTemplates copy];
    [NS_EXTRA(NSPredicateEditor, self)->_rowTemplates release];
    NS_EXTRA(NSPredicateEditor, self)->_rowTemplates = rowTemplates;
}


- (NSMethodSignature *)methodSignatureForSelector:(SEL)aSelector
{
    return [NSMethodSignature signatureWithObjCTypes: "v@:"];
}

- (void)forwardInvocation:(NSInvocation *)anInvocation
{
    NSLog(@"Stub called: %@ in %@", NSStringFromSelector([anInvocation selector]), [self class]);
}

- (instancetype) initWithCoder: (NSCoder *) coder {
    NSUnimplementedMethod();
    return self;
}

- (BOOL) _forceUseDelegate {
    NSUnimplementedMethod();
    return NO;
}

@end
