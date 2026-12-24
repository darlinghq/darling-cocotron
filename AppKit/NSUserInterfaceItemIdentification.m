#import <AppKit/NSUserInterfaceItemIdentification.h>

@interface NSObject (NSUserInterfaceItemIdentificationAccessors)
- (NSUserInterfaceItemIdentifier) identifier;
- (void) setIdentifier: (NSUserInterfaceItemIdentifier) identifier;
@end

@implementation NSObject (NSUserInterfaceItemIdentification)

- (NSUserInterfaceItemIdentifier) userInterfaceItemIdentifier {
    if ([self respondsToSelector: @selector(identifier)]) {
        return [self identifier];
    }
    return nil;
}

- (void) setUserInterfaceItemIdentifier: (NSUserInterfaceItemIdentifier) userInterfaceItemIdentifier {
    if ([self respondsToSelector: @selector(setIdentifier:)]) {
        [self setIdentifier: userInterfaceItemIdentifier];
    }
}

@end
