// Copyright (C) 2027 Lubos Dolezel
//
// The key-value pairs of a dictionary controller edit the dictionary they came from. Observed on macOS 10.14.4 and 26.7.3.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %d: %s\n", __LINE__, #__VA_ARGS__); failures++; } } while (0)

static void expectString(int line, NSString *got, NSString *want) {
    if (![got isEqual: want]) {
        printf("FAIL %d:\n  got  %s\n  want %s\n", line, [got UTF8String], [want UTF8String]);
        failures++;
    }
}
#define EXPECT(got, want) expectString(__LINE__, got, want)
#define EXPECT_EXCEPTION(wanted, ...) do { \
        NSString *raised = nil; \
        @try { __VA_ARGS__; } @catch (NSException *e) { raised = [e name]; } \
        expectString(__LINE__, raised, wanted); \
    } while (0)

// key/localized key=value, an asterisk for an included key
static NSString *describe(NSDictionaryController *controller) {
    NSMutableArray *parts = [NSMutableArray array];
    for (NSDictionaryControllerKeyValuePair *pair in [controller arrangedObjects])
        [parts addObject: [NSString stringWithFormat: @"%@/%@=%@%@", [pair key], [pair localizedKey], [pair value],
                                                      [pair isExplicitlyIncluded] ? @"*" : @""]];
    return [parts componentsJoinedByString: @" "];
}

static NSString *describeDictionary(NSDictionary *dictionary) {
    NSMutableArray *parts = [NSMutableArray array];
    for (NSString *key in [[dictionary allKeys] sortedArrayUsingSelector: @selector(compare:)])
        [parts addObject: [NSString stringWithFormat: @"%@=%@", key, [dictionary objectForKey: key]]];
    return [parts componentsJoinedByString: @" "];
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    [NSApplication sharedApplication];
    NSDictionaryController *controller = [[NSDictionaryController alloc] init];
    EXPECT([controller initialKey], @"key");
    EXPECT([controller initialValue], @"value");
    NSMutableDictionary *values = [NSMutableDictionary dictionaryWithObjectsAndKeys: [NSNumber numberWithInt: 1], @"b",
                                      [NSNumber numberWithInt: 2], @"a", [NSNumber numberWithInt: 3], @"z", nil];
    NSMutableDictionary *holder = [NSMutableDictionary dictionaryWithObject: values forKey: @"values"];
    [controller bind: @"contentDictionary" toObject: holder withKeyPath: @"values" options: nil];
    EXPECT(describe(controller), @"a/a=2 b/b=1 z/z=3");
    [controller setLocalizedKeyDictionary: [NSDictionary dictionaryWithObjectsAndKeys: @"Aa", @"a", @"Neu", @"new", nil]];
    [controller setIncludedKeys: [NSArray arrayWithObjects: @"a", @"inc", nil]];
    EXPECT(describe(controller), @"a/Aa=2* b/b=1 inc/inc=(null)* z/z=3");
    EXPECT(describeDictionary([holder objectForKey: @"values"]), @"a=2 b=1 z=3");
    [controller setExcludedKeys: [NSArray arrayWithObject: @"z"]];
    EXPECT(describe(controller), @"a/Aa=2* b/b=1 inc/inc=(null)*");

    NSDictionaryControllerKeyValuePair *pair = [[controller arrangedObjects] objectAtIndex: 1];
    [pair setKey: @"bb"];
    EXPECT(describe(controller), @"a/Aa=2* bb/bb=1 inc/inc=(null)*");
    EXPECT(describeDictionary([holder objectForKey: @"values"]), @"a=2 bb=1 z=3");
    // a key that is taken becomes the initial key
    [pair setKey: @"a"];
    EXPECT(describe(controller), @"a/Aa=2* key/key=1 inc/inc=(null)*");
    [pair setKey: nil];
    EXPECT(describe(controller), @"a/Aa=2* key/key=1 inc/inc=(null)*");
    // a localized name stands for its key
    [pair setLocalizedKey: @"Aa"];
    EXPECT(describe(controller), @"a/Aa=2* key/key=1 inc/inc=(null)*");
    [pair setLocalizedKey: @"Neu"];
    EXPECT(describe(controller), @"a/Aa=2* new/Neu=1 inc/inc=(null)*");
    [pair setValue: [NSNumber numberWithInt: 77]];
    EXPECT(describeDictionary([holder objectForKey: @"values"]), @"a=2 new=77 z=3");

    NSDictionaryControllerKeyValuePair *added = [[controller newObject] autorelease];
    CHECK([added key] == nil && [added value] == nil);
    [controller addObject: added];
    EXPECT(describeDictionary([holder objectForKey: @"values"]), @"a=2 key=value new=77 z=3");
    [controller addObject: [[controller newObject] autorelease]];
    EXPECT(describeDictionary([holder objectForKey: @"values"]), @"a=2 key=value key1=value new=77 z=3");
    [holder setObject: [NSMutableDictionary dictionaryWithObject: [NSNumber numberWithInt: 1] forKey: @"k"] forKey: @"values"];
    EXPECT(describe(controller), @"a/Aa=(null)* inc/inc=(null)* k/k=1");
    [controller unbind: @"contentDictionary"];
    [controller release];
    [pool drain];
    if (failures == 0)
        printf("OK\n");
    return failures != 0;
}
