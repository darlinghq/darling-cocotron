// CFLAGS: -framework CoreText -framework CoreFoundation -framework Foundation
// CTFontDescriptorMatchFontDescriptorsWithProgressHandler. Every expectation was observed through the public API on
// macOS 26.7.3, with descriptors of installed fonts and of names that no font has.
#import <CoreText/CoreText.h>
#import <Foundation/Foundation.h>
#include <pthread.h>
#include <stdio.h>
#include <unistd.h>

static int failures;

static void expect(BOOL condition, const char *what) {
    if (!condition) {
        printf("FAIL: %s\n", what);
        failures++;
    }
}

static NSMutableArray *states, *infos;
static BOOL otherThread, early;

static id named(CFStringRef attribute, NSString *value) {
    NSDictionary *attributes = [NSDictionary dictionaryWithObject: value forKey: (NSString *) attribute];
    return [(id) CTFontDescriptorCreateWithAttributes((CFDictionaryRef) attributes) autorelease];
}

static NSArray *matching(id descriptor) {
    return [(NSArray *) CTFontDescriptorCreateMatchingFontDescriptors((CTFontDescriptorRef) descriptor, NULL) autorelease];
}

static NSArray *names(NSArray *descriptors) {
    NSMutableArray *result = [NSMutableArray array];
    for (id descriptor in descriptors) {
        id name = [(id) CTFontDescriptorCopyAttribute((CTFontDescriptorRef) descriptor, kCTFontNameAttribute) autorelease];
        [result addObject: name != nil ? name : @""];
    }
    return result;
}

// Runs one call and records the handler's calls. The handler answers false to the state "refuse".
static BOOL run(NSArray *input, NSSet *mandatory, int refuse) {
    states = [NSMutableArray array];
    infos = [NSMutableArray array];
    otherThread = YES;
    NSMutableArray *seen = states, *got = infos;
    dispatch_semaphore_t returned = dispatch_semaphore_create(0), done = dispatch_semaphore_create(0);
    pthread_t caller = pthread_self();
    bool result = CTFontDescriptorMatchFontDescriptorsWithProgressHandler((CFArrayRef) input, (CFSetRef) mandatory,
            ^bool(CTFontDescriptorMatchingState state, CFDictionaryRef progress) {
        if ([seen count] == 0)
            early = dispatch_semaphore_wait(returned, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC)) != 0;
        otherThread &= !pthread_equal(pthread_self(), caller) && !pthread_main_np();
        [seen addObject: [NSNumber numberWithInt: state]];
        // a copy: macOS goes on changing the dictionary it passed
        [got addObject: [NSDictionary dictionaryWithDictionary: (NSDictionary *) progress]];
        if (state == kCTFontDescriptorMatchingDidFinish)
            dispatch_semaphore_signal(done);
        return (int) state != refuse;
    });
    dispatch_semaphore_signal(returned);
    if (result)
        expect(dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 20 * NSEC_PER_SEC)) == 0, "finished");
    // nothing follows DidFinish
    usleep(200000);
    return result;
}

static BOOL statesAre(const char *expected) {
    NSMutableString *text = [NSMutableString string];
    for (NSNumber *state in states)
        [text appendFormat: @"%d", [state intValue]];
    return strcmp([text UTF8String], expected) == 0;
}

static id value(NSUInteger call, CFStringRef key) {
    return call < [infos count] ? [[infos objectAtIndex: call] objectForKey: (NSString *) key] : nil;
}

static NSUInteger keys(NSUInteger call) {
    return call < [infos count] ? [[infos objectAtIndex: call] count] : NSNotFound;
}

static BOOL assetSizeIsZero(NSUInteger call) {
    id size = value(call, kCTFontDescriptorMatchingTotalAssetSize);
    return [size isKindOfClass: [NSNumber class]] && [size intValue] == 0;
}

int main(void) {
    @autoreleasepool {
        NSArray *installed = matching(named(kCTFontFamilyNameAttribute, @"Helvetica"));
        expect([installed count] > 0, "Helvetica has faces");
        if ([installed count] == 0)
            return 1;
        NSString *firstName = [names(installed) objectAtIndex: 0], *secondName = [names(installed) lastObject];
        id yes = named(kCTFontNameAttribute, firstName), second = named(kCTFontNameAttribute, secondName);
        id no = named(kCTFontNameAttribute, @"DarlingNoSuchFont-Qzx");
        id family = named(kCTFontFamilyNameAttribute, @"Helvetica");
        NSArray *both = [NSArray arrayWithObjects: yes, second, nil];

        expect(run(both, nil, -1), "two installed: returns true");
        expect(statesAre("0771"), "two installed: begin, two matches, finish");
        expect(!early, "the handler's first call does not hold up the return");
        expect(otherThread, "the handler runs on another thread");
        expect(keys(0) == 0, "begin says nothing");
        expect(value(1, kCTFontDescriptorMatchingSourceDescriptor) == yes &&
               value(2, kCTFontDescriptorMatchingSourceDescriptor) == second, "each match names its source descriptor");
        expect(keys(1) == 2 && [names(value(1, kCTFontDescriptorMatchingResult)) isEqualToArray: names(matching(yes))],
               "a match has the matching descriptors");
        expect(keys(3) == 1 && [names(value(3, kCTFontDescriptorMatchingResult))
                                       isEqualToArray: [names(matching(yes)) arrayByAddingObjectsFromArray: names(matching(second))]],
               "finish has all matches");

        expect(run([NSArray arrayWithObject: no], nil, -1), "no such font: returns true");
        expect(statesAre("01"), "no such font: begin and finish, no failure");
        expect(value(1, kCTFontDescriptorMatchingResult) != nil &&
               [value(1, kCTFontDescriptorMatchingResult) count] == 0, "no such font: an empty result");
        expect(assetSizeIsZero(1) && value(1, kCTFontDescriptorMatchingError) == nil,
               "no such font: asset size 0 and no error");

        run([NSArray arrayWithObjects: no, yes, nil], nil, -1);
        expect(statesAre("071"), "one of two: one match");
        expect(value(1, kCTFontDescriptorMatchingSourceDescriptor) == yes, "one of two: the source is the one that matched");
        expect(assetSizeIsZero(1) && assetSizeIsZero(2), "one of two: asset size 0 on the match and the finish");

        run([NSArray arrayWithObject: family], nil, -1);
        expect(statesAre("071") && [value(2, kCTFontDescriptorMatchingResult) count] == [installed count],
               "a family: one match with all its faces");

        run([NSArray arrayWithObjects: yes, yes, nil], nil, -1);
        expect(statesAre("0771") && [value(3, kCTFontDescriptorMatchingResult) count] == 2 * [matching(yes) count],
               "a descriptor given twice is matched twice");

        expect(run([NSArray array], nil, -1), "no descriptors: returns true");
        expect(statesAre("01") && keys(1) == 1 && [value(1, kCTFontDescriptorMatchingResult) count] == 0,
               "no descriptors: an empty result and no asset size");

        NSDictionary *unknown = [NSDictionary dictionaryWithObjectsAndKeys: firstName, (NSString *) kCTFontNameAttribute,
                @"DarlingNoSuchValue", @"DarlingNoSuchAttribute", nil];
        id extra = [(id) CTFontDescriptorCreateWithAttributes((CFDictionaryRef) unknown) autorelease];
        run([NSArray arrayWithObject: extra], nil, -1);
        expect(statesAre("071"), "an attribute no font has, not mandatory: a match");
        run([NSArray arrayWithObject: extra], [NSSet setWithObject: @"DarlingNoSuchAttribute"], -1);
        expect(statesAre("01") && [value(1, kCTFontDescriptorMatchingResult) count] == 0,
               "a mandatory attribute that no font has: no match");

        run(both, nil, kCTFontDescriptorMatchingDidBegin);
        expect(statesAre("01") && keys(1) == 0, "refused at begin: a finish that says nothing");
        run(both, nil, kCTFontDescriptorMatchingDidMatch);
        expect(statesAre("071") && [value(2, kCTFontDescriptorMatchingResult) count] == [matching(yes) count],
               "refused at a match: finish with the matches so far");
        run(both, nil, kCTFontDescriptorMatchingDidFinish);
        expect(statesAre("0771"), "refusing the finish changes nothing");

        expect(!run(nil, nil, -1) && [states count] == 0, "NULL descriptors: false and no call");
    }
    if (failures == 0)
        printf("PASS: CTFontDescriptorMatchFontDescriptorsWithProgressHandler\n");
    return failures != 0;
}
