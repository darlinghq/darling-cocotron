/*
 * This file is part of Darling.
 *
 * Copyright (C) 2026 Darling Developers
 *
 * Darling is free software: you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation, either version 3 of the License, or
 * (at your option) any later version.
 *
 * Darling is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with Darling.  If not, see <http://www.gnu.org/licenses/>.
 */

#import <AppKit/AppKit.h>
#include <stdio.h>

@interface TestCodingLocation : NSObject <NSTextLocation, NSSecureCoding> {
    NSInteger _offset;
}
@property NSInteger offset;
+ (instancetype) at: (NSInteger) offset;
@end

@implementation TestCodingLocation
@synthesize offset = _offset;

+ (BOOL) supportsSecureCoding {
    return YES;
}

+ (instancetype) at: (NSInteger) offset {
    TestCodingLocation *loc = [[[self alloc] init] autorelease];
    loc->_offset = offset;
    return loc;
}

- (instancetype) initWithCoder: (NSCoder *) coder {
    self = [super init];
    if (self != nil)
        _offset = [coder decodeIntegerForKey: @"offset"];
    return self;
}

- (void) encodeWithCoder: (NSCoder *) coder {
    [coder encodeInteger: _offset forKey: @"offset"];
}

- (NSComparisonResult) compare: (id<NSTextLocation>) other {
    NSInteger otherOffset = ((TestCodingLocation *) other).offset;
    return _offset < otherOffset ? NSOrderedAscending : _offset > otherOffset ? NSOrderedDescending : NSOrderedSame;
}

- (BOOL) isEqual: (id) other {
    return [other isKindOfClass: [TestCodingLocation class]] &&
           ((TestCodingLocation *) other)->_offset == _offset;
}

- (NSUInteger) hash {
    return (NSUInteger) _offset;
}
@end

@interface MalformedArchiveSelection : NSObject <NSSecureCoding> {
    id _rangesValue;
    id _secondaryLocation;
    id _typingAttributes;
}
+ (NSData *) archiveWithRanges: (id) ranges
             secondaryLocation: (id) secLoc
              typingAttributes: (id) attrs;
@end

@implementation MalformedArchiveSelection

+ (BOOL) supportsSecureCoding {
    return YES;
}

+ (NSData *) archiveWithRanges: (id) ranges
             secondaryLocation: (id) secLoc
              typingAttributes: (id) attrs
{
    MalformedArchiveSelection *obj = [[[self alloc] init] autorelease];
    obj->_rangesValue = [ranges retain];
    obj->_secondaryLocation = [secLoc retain];
    obj->_typingAttributes = [attrs retain];
    NSKeyedArchiver *archiver = [[[NSKeyedArchiver alloc] initRequiringSecureCoding: YES] autorelease];
    [archiver setClassName: @"NSTextSelection" forClass: self];
    [archiver encodeObject: obj forKey: NSKeyedArchiveRootObjectKey];
    [archiver finishEncoding];
    return [archiver encodedData];
}

- (void) dealloc {
    [_rangesValue release];
    [_secondaryLocation release];
    [_typingAttributes release];
    [super dealloc];
}

- (instancetype) initWithCoder: (NSCoder *) coder {
    [self release];
    return nil;
}

- (void) encodeWithCoder: (NSCoder *) coder {
    if (_rangesValue != nil)
        [coder encodeObject: _rangesValue forKey: @"NSTextRanges"];
    if (_secondaryLocation != nil)
        [coder encodeObject: _secondaryLocation forKey: @"NSSecondarySelectionLocation"];
    if (_typingAttributes != nil)
        [coder encodeObject: _typingAttributes forKey: @"NSTypingAttributes"];
}
@end

static int failures;

static void expect(BOOL ok, const char *what) {
    if (!ok) {
        fprintf(stderr, "FAIL: %s\n", what);
        failures++;
    }
}

static NSTextRange *makeRange(NSInteger from, NSInteger to) {
    return [[[NSTextRange alloc] initWithLocation: [TestCodingLocation at: from]
                                      endLocation: [TestCodingLocation at: to]] autorelease];
}

int main(void) {
    @autoreleasepool {
        expect(NSTextSelectionAffinityUpstream == 0, "upstream affinity enum value");
        expect(NSTextSelectionAffinityDownstream == 1, "downstream affinity enum value");
        expect(NSTextSelectionGranularityCharacter == 0, "character granularity enum value");
        expect(NSTextSelectionGranularityWord == 1, "word granularity enum value");
        expect(NSTextSelectionGranularityParagraph == 2, "paragraph granularity enum value");
        expect(NSTextSelectionGranularityLine == 3, "line granularity enum value");
        expect(NSTextSelectionGranularitySentence == 4, "sentence granularity enum value");

        expect([NSTextSelection supportsSecureCoding], "supportsSecureCoding is YES");
        expect([NSTextSelection conformsToProtocol: @protocol(NSSecureCoding)], "conforms to NSSecureCoding");

        // -init and +new are only unavailable at compile time: both work and give an empty selection
        NSTextSelection *plainInit = [[[NSTextSelection alloc] performSelector: @selector(init)] autorelease];
        expect(plainInit != nil && [[plainInit textRanges] count] == 0, "-init gives an empty selection");
        expect([plainInit affinity] == NSTextSelectionAffinityUpstream, "-init affinity is upstream");
        expect([plainInit granularity] == NSTextSelectionGranularityCharacter, "-init granularity is character");
        id plainNew = [NSTextSelection performSelector: @selector(new)];
        expect(plainNew != nil && [[plainNew textRanges] count] == 0, "+new gives an empty selection");
        [plainNew release];

        // Nil / empty edge cases
        NSTextSelection *emptySel = [[[NSTextSelection alloc] initWithRanges: (id) nil
                                                                    affinity: NSTextSelectionAffinityDownstream
                                                                 granularity: NSTextSelectionGranularityCharacter] autorelease];
        expect(emptySel != nil && [[emptySel textRanges] count] == 0, "nil textRanges yields empty array");

        // A nil range or location gives an empty selection (macOS raises there; not pinned further)
        NSTextSelection *nilRangeSel = [[[NSTextSelection alloc] initWithRange: (id) nil
                                                                       affinity: NSTextSelectionAffinityDownstream
                                                                    granularity: NSTextSelectionGranularityWord] autorelease];
        expect(nilRangeSel != nil && [[nilRangeSel textRanges] count] == 0, "nil range yields empty array");

        NSTextSelection *nilLocSel = [[[NSTextSelection alloc] initWithLocation: (id) nil
                                                                       affinity: NSTextSelectionAffinityUpstream] autorelease];
        expect(nilLocSel != nil && [[nilLocSel textRanges] count] == 0, "nil location yields empty array");

        // initWithLocation:affinity: defaults
        TestCodingLocation *loc5 = [TestCodingLocation at: 5];
        NSTextSelection *selLoc = [[[NSTextSelection alloc] initWithLocation: loc5
                                                                    affinity: NSTextSelectionAffinityUpstream] autorelease];
        expect(selLoc != nil, "initWithLocation returns instance");
        expect([[selLoc textRanges] count] == 1, "initWithLocation creates one range");
        NSTextRange *selLocRange = [[selLoc textRanges] objectAtIndex: 0];
        expect([selLocRange isEmpty], "initWithLocation range is empty");
        expect([[selLocRange location] compare: loc5] == NSOrderedSame, "initWithLocation preserves location");
        expect([selLoc affinity] == NSTextSelectionAffinityUpstream, "initWithLocation preserves affinity");
        expect([selLoc granularity] == NSTextSelectionGranularityCharacter, "initWithLocation defaults granularity to character");
        expect(![selLoc isTransient], "isTransient defaults to NO");
        expect([selLoc anchorPositionOffset] == 0.0, "anchorPositionOffset defaults to 0.0");
        expect(![selLoc isLogical], "isLogical defaults to NO");
        expect([selLoc secondarySelectionLocation] == nil, "secondarySelectionLocation defaults to nil");
        expect([selLoc typingAttributes] != nil && [[selLoc typingAttributes] count] == 0,
               "typingAttributes defaults to empty dictionary");

        // initWithRange:affinity:granularity:
        NSTextRange *r1 = makeRange(2, 6);
        NSTextSelection *selRange = [[[NSTextSelection alloc] initWithRange: r1
                                                                   affinity: NSTextSelectionAffinityDownstream
                                                                granularity: NSTextSelectionGranularityWord] autorelease];
        expect([[selRange textRanges] count] == 1 && [[[selRange textRanges] objectAtIndex: 0] isEqualToTextRange: r1],
               "initWithRange preserves range");
        expect([selRange granularity] == NSTextSelectionGranularityWord, "initWithRange preserves granularity");
        expect([selRange affinity] == NSTextSelectionAffinityDownstream, "initWithRange preserves affinity");

        // initWithRanges:affinity:granularity: normalization (reorder + merge overlapping/adjacent/duplicate empty)
        NSArray *messy = [NSArray arrayWithObjects:
            makeRange(12, 15),
            makeRange(2, 5),
            makeRange(5, 8),
            makeRange(4, 9),
            makeRange(20, 20),
            nil];
        NSTextSelection *normalized = [[[NSTextSelection alloc] initWithRanges: messy
                                                                      affinity: NSTextSelectionAffinityDownstream
                                                                   granularity: NSTextSelectionGranularityLine] autorelease];
        expect([[normalized textRanges] count] == 3, "normalized ranges count is 3");
        // ranges that only touch stay separate
        NSTextSelection *touching = [[[NSTextSelection alloc] initWithRanges: [NSArray arrayWithObjects: makeRange(3, 5), makeRange(1, 3), nil]
                                                                    affinity: NSTextSelectionAffinityDownstream
                                                                 granularity: NSTextSelectionGranularityCharacter] autorelease];
        expect([[touching textRanges] count] == 2 && [[[touching textRanges] objectAtIndex: 0] isEqualToTextRange: makeRange(1, 3)],
               "touching ranges are sorted but not merged");
        expect([[[normalized textRanges] objectAtIndex: 0] isEqualToTextRange: makeRange(2, 9)], "merged 2..9");
        expect([[[normalized textRanges] objectAtIndex: 1] isEqualToTextRange: makeRange(12, 15)], "kept disjoint 12..15");
        expect([[[normalized textRanges] objectAtIndex: 2] isEqualToTextRange: makeRange(20, 20)], "kept empty 20..20");

        // Properties & secondarySelectionLocation side effect + MRR getter retention
        normalized.anchorPositionOffset = 37.5;
        expect(normalized.anchorPositionOffset == 37.5, "anchorPositionOffset round-trips");

        TestCodingLocation *secLoc = [[TestCodingLocation alloc] init];
        secLoc.offset = 14;
        normalized.secondarySelectionLocation = secLoc;
        [secLoc release];

        id<NSTextLocation> retainedSecLoc = [normalized secondarySelectionLocation];
        normalized.secondarySelectionLocation = nil;
        expect([retainedSecLoc compare: [TestCodingLocation at: 14]] == NSOrderedSame,
               "secondarySelectionLocation getter retains/autoreleases across mutation");
        expect(![normalized isLogical], "clearing secondarySelectionLocation leaves logical=NO");

        secLoc = [TestCodingLocation at: 14];
        normalized.secondarySelectionLocation = secLoc;
        expect([normalized.secondarySelectionLocation isEqual: secLoc], "secondarySelectionLocation stored");
        expect(![normalized isLogical], "setting non-nil secondarySelectionLocation sets logical=NO");

        normalized.logical = YES;
        expect([normalized isLogical], "logical can be explicitly set back to YES");

        // typingAttributes copy + MRR getter retention + nil reset
        NSMutableDictionary *attrs = [NSMutableDictionary dictionaryWithObjectsAndKeys:
            @"note", @"NSCustomKey",
            [NSColor redColor], NSForegroundColorAttributeName,
            [NSParagraphStyle defaultParagraphStyle], NSParagraphStyleAttributeName,
            nil];
        normalized.typingAttributes = attrs;
        [attrs setObject: @"mutated" forKey: @"NSCustomKey"];
        NSDictionary *retainedAttrs = [normalized typingAttributes];
        normalized.typingAttributes = (id) nil;
        expect([[retainedAttrs objectForKey: @"NSCustomKey"] isEqual: @"note"],
               "typingAttributes getter retains/autoreleases across reset");
        expect([normalized typingAttributes] != nil && [[normalized typingAttributes] count] == 0,
               "setting nil typingAttributes resets to empty dictionary");
        normalized.typingAttributes = retainedAttrs;

        // textSelectionWithTextRanges: replaces ranges and keeps all other attributes
        NSArray *newRanges = [NSArray arrayWithObjects: makeRange(30, 35), makeRange(1, 3), nil];
        NSTextSelection *derived = [normalized textSelectionWithTextRanges: newRanges];
        expect(derived != nil && derived != normalized, "textSelectionWithTextRanges returns new instance");
        expect([[derived textRanges] count] == 2, "derived selection has 2 normalized ranges");
        expect([[[derived textRanges] objectAtIndex: 0] isEqualToTextRange: makeRange(1, 3)], "derived first range is 1..3");
        expect([[[derived textRanges] objectAtIndex: 1] isEqualToTextRange: makeRange(30, 35)], "derived second range is 30..35");
        expect(derived.affinity == normalized.affinity, "derived keeps affinity");
        expect(derived.granularity == normalized.granularity, "derived keeps granularity");
        expect(derived.isTransient == normalized.isTransient, "derived keeps transient");
        expect(derived.anchorPositionOffset == 37.5, "derived keeps anchorPositionOffset");
        expect(derived.isLogical == YES, "derived keeps logical");
        expect([derived.secondarySelectionLocation isEqual: secLoc], "derived keeps secondarySelectionLocation");
        expect([[[derived typingAttributes] objectForKey: @"NSCustomKey"] isEqual: @"note"], "derived keeps typingAttributes");
        expect([[[derived typingAttributes] objectForKey: NSForegroundColorAttributeName] isEqual: [NSColor redColor]],
               "derived keeps NSColor typing attribute");

        // NSSecureCoding round-trip. NSTextRange does not adopt NSCoding, so only a selection without ranges can be
        // archived (a selection with ranges fails in the coder, as on macOS; checked below).
        NSTextSelection *rangeless = [derived textSelectionWithTextRanges: [NSArray array]];
        NSError *err = nil;
        NSData *archived = [NSKeyedArchiver archivedDataWithRootObject: rangeless
                                                 requiringSecureCoding: YES
                                                                 error: &err];
        expect(archived != nil && err == nil, "archived NSTextSelection with secure coding");

        NSSet *allowed = [NSSet setWithObjects: [NSTextSelection class], [TestCodingLocation class], nil];
        NSTextSelection *unarchived = [NSKeyedUnarchiver unarchivedObjectOfClasses: allowed
                                                                          fromData: archived
                                                                             error: &err];
        expect(unarchived != nil && err == nil, "unarchived NSTextSelection with secure coding");
        expect([[unarchived textRanges] count] == 0, "unarchived textRanges is empty");
        expect(unarchived.affinity == derived.affinity, "unarchived keeps affinity");
        expect(unarchived.granularity == derived.granularity, "unarchived keeps granularity");
        expect(unarchived.isTransient == derived.isTransient, "unarchived keeps transient");
        expect(unarchived.anchorPositionOffset == 37.5, "unarchived keeps anchorPositionOffset");
        expect(unarchived.isLogical == YES, "unarchived keeps logical=YES even with secondarySelectionLocation");
        expect([unarchived.secondarySelectionLocation isEqual: secLoc], "unarchived keeps secondarySelectionLocation");
        expect([[[unarchived typingAttributes] objectForKey: @"NSCustomKey"] isEqual: @"note"], "unarchived keeps typingAttributes");
        expect([[unarchived typingAttributes] objectForKey: NSForegroundColorAttributeName] != nil,
               "unarchived keeps NSColor in typingAttributes");
        expect([[unarchived typingAttributes] objectForKey: NSParagraphStyleAttributeName] != nil,
               "unarchived keeps NSParagraphStyle in typingAttributes");

        // NSSecureCoding negative tests: disallowed location class & malformed payloads
        NSError *rejectErr = nil;
        NSTextSelection *disallowed = [NSKeyedUnarchiver unarchivedObjectOfClass: [NSTextSelection class]
                                                                        fromData: archived
                                                                           error: &rejectErr];
        expect(disallowed == nil, "secure coding rejects unlisted TestCodingLocation class");

        NSData *badSecLocData = [MalformedArchiveSelection archiveWithRanges: [NSArray array]
                                                          secondaryLocation: @"evil"
                                                           typingAttributes: nil];
        expect([NSKeyedUnarchiver unarchivedObjectOfClass: [NSTextSelection class]
                                                 fromData: badSecLocData
                                                    error: &rejectErr] == nil,
               "rejects NSString masquerading as NSSecondarySelectionLocation");

        NSData *badRangeData = [MalformedArchiveSelection archiveWithRanges:
                                [NSArray arrayWithObject: [NSArray arrayWithObjects: @"a", @"b", nil]]
                                                         secondaryLocation: nil
                                                          typingAttributes: nil];
        expect([NSKeyedUnarchiver unarchivedObjectOfClass: [NSTextSelection class]
                                                 fromData: badRangeData
                                                    error: &rejectErr] == nil,
               "rejects NSString pair inside NSTextRanges");

        NSData *badAttrsData = [MalformedArchiveSelection archiveWithRanges: [NSArray array]
                                                         secondaryLocation: nil
                                                          typingAttributes: [NSArray arrayWithObject: @"not-a-dict"]];
        expect([NSKeyedUnarchiver unarchivedObjectOfClass: [NSTextSelection class]
                                                 fromData: badAttrsData
                                                    error: &rejectErr] == nil,
               "rejects non-NSDictionary NSTypingAttributes");

        // Ranges cannot be archived (NSTextRange does not adopt NSCoding): the archiver reports an error
        NSTextContentStorage *content = [[[NSTextContentStorage alloc] init] autorelease];
        [content setAttributedString: [[[NSAttributedString alloc] initWithString: @"hello"] autorelease]];
        NSTextSelection *withRanges = [[[NSTextSelection alloc] initWithRange: [content documentRange]
                                                                     affinity: NSTextSelectionAffinityDownstream
                                                                  granularity: NSTextSelectionGranularityWord] autorelease];
        NSError *rangesErr = nil;
        NSData *rangesData = nil;
        BOOL rangesThrew = NO;
        @try {
            rangesData = [NSKeyedArchiver archivedDataWithRootObject: withRanges
                                               requiringSecureCoding: YES
                                                               error: &rangesErr];
        } @catch (NSException *ex) {
            rangesThrew = YES;
        }
        expect(!rangesThrew && rangesData == nil && rangesErr != nil,
               "archiving a selection with ranges reports an error");
    }

    if (failures > 0)
        return 1;
    puts("PASS: NSTextSelection");
    return 0;
}
