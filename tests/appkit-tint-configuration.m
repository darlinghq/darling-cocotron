#import <AppKit/AppKit.h>
#include <stdio.h>

// NSTintConfiguration (macOS 11): the two shared configurations, the preferred and fixed color constructors and
// the properties the header documents. The default configuration's equivalent color is the Accent Color, the
// monochrome one's is nil. QUIRK: no user Accent Color in Darling, so preferred answers its base color like fixed.
// Decoding rejects an unknown kind and a colored kind without a color; a nil color raises.
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

@interface FakeTint : NSObject <NSSecureCoding> {
    NSInteger _kind;
    NSColor *_color;
}
@property NSInteger kind;
@property(strong) NSColor *color;
@end
@implementation FakeTint
@synthesize kind = _kind, color = _color;
+ (BOOL)supportsSecureCoding { return YES; }
- (BOOL)supportsSecureCoding { return YES; }
- (instancetype)initWithCoder:(NSCoder *)c { return nil; }
- (void)encodeWithCoder:(NSCoder *)c {
    [c encodeInteger:self.kind forKey:@"NSKind"];
    if (self.color) [c encodeObject:self.color forKey:@"NSBaseColor"];
}
@end

static NSTintConfiguration *decodeFake(NSInteger kind, NSColor *color, NSError **error) {
    FakeTint *fake = [[FakeTint alloc] init];
    fake.kind = kind;
    fake.color = color;
    NSKeyedArchiver *archiver = [[NSKeyedArchiver alloc] initRequiringSecureCoding:YES];
    [archiver setClassName:@"NSTintConfiguration" forClass:[FakeTint class]];
    [archiver encodeObject:fake forKey:NSKeyedArchiveRootObjectKey];
    [archiver finishEncoding];
    return [NSKeyedUnarchiver unarchivedObjectOfClass:[NSTintConfiguration class] fromData:archiver.encodedData error:error];
}

int main(void) {
    int failures = 0;
    @autoreleasepool {
        NSTintConfiguration *standard = NSTintConfiguration.defaultTintConfiguration;
        NSTintConfiguration *mono = NSTintConfiguration.monochromeTintConfiguration;
        CHECK(standard != nil && mono != nil && standard != mono);
        CHECK(standard == NSTintConfiguration.defaultTintConfiguration && mono == NSTintConfiguration.monochromeTintConfiguration);
        CHECK(standard.baseTintColor == nil && mono.baseTintColor == nil);
        CHECK([standard.equivalentContentTintColor isEqual:[NSColor controlAccentColor]] && mono.equivalentContentTintColor == nil);
        CHECK(standard.adaptsToUserAccentColor && !mono.adaptsToUserAccentColor);

        NSColor *orange = [NSColor colorWithSRGBRed:1 green:0.5 blue:0 alpha:1];
        NSTintConfiguration *preferred = [NSTintConfiguration tintConfigurationWithPreferredColor:orange];
        NSTintConfiguration *fixed = [NSTintConfiguration tintConfigurationWithFixedColor:orange];
        CHECK([preferred.baseTintColor isEqual:orange] && [fixed.baseTintColor isEqual:orange]);
        CHECK([preferred.equivalentContentTintColor isEqual:orange] && [fixed.equivalentContentTintColor isEqual:orange]);
        CHECK(preferred.adaptsToUserAccentColor && !fixed.adaptsToUserAccentColor);
        CHECK(![preferred isEqual:fixed] && [fixed isEqual:[NSTintConfiguration tintConfigurationWithFixedColor:orange]]);
        CHECK([fixed copy] == fixed);
        CHECK([NSTintConfiguration supportsSecureCoding]);

        NSData *data = [NSKeyedArchiver archivedDataWithRootObject:fixed requiringSecureCoding:YES error:NULL];
        NSTintConfiguration *decoded = [NSKeyedUnarchiver unarchivedObjectOfClass:[NSTintConfiguration class] fromData:data error:NULL];
        CHECK(decoded != nil && [decoded isEqual:fixed] && !decoded.adaptsToUserAccentColor);
        data = [NSKeyedArchiver archivedDataWithRootObject:mono requiringSecureCoding:YES error:NULL];
        decoded = [NSKeyedUnarchiver unarchivedObjectOfClass:[NSTintConfiguration class] fromData:data error:NULL];
        CHECK(decoded != nil && decoded.baseTintColor == nil && !decoded.adaptsToUserAccentColor);

        NSError *error = nil;
        CHECK(decodeFake(7, nil, &error) == nil && error != nil);
        error = nil;
        CHECK(decodeFake(2, nil, &error) == nil && error != nil);
        error = nil;
        CHECK(decodeFake(3, nil, &error) == nil && error != nil);
        CHECK(decodeFake(0, nil, NULL) == standard && decodeFake(1, nil, NULL) == mono);
        CHECK([decodeFake(2, orange, NULL) isEqual:preferred]);

        BOOL raised = NO, raisedFixed = NO;
        @try { [NSTintConfiguration tintConfigurationWithPreferredColor:nil]; }
        @catch (NSException *e) { raised = [e.name isEqual:NSInternalInconsistencyException]; }
        @try { [NSTintConfiguration tintConfigurationWithFixedColor:nil]; }
        @catch (NSException *e) { raisedFixed = [e.name isEqual:NSInternalInconsistencyException]; }
        CHECK(raised && raisedFixed);
    }
    if (failures == 0) printf("PASS: NSTintConfiguration\n");
    return failures ? 1 : 0;
}
