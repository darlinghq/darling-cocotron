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

// TextKit 2 text selection (macOS 12).

#import <AppKit/AppKitExport.h>
#import <AppKit/NSTextRange.h>
#import <CoreGraphics/CGGeometry.h>
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, NSTextSelectionGranularity) {
    NSTextSelectionGranularityCharacter,
    NSTextSelectionGranularityWord,
    NSTextSelectionGranularityParagraph,
    NSTextSelectionGranularityLine,
    NSTextSelectionGranularitySentence,
};

typedef NS_ENUM(NSInteger, NSTextSelectionAffinity) {
    NSTextSelectionAffinityUpstream = 0,
    NSTextSelectionAffinityDownstream = 1,
};

@interface NSTextSelection : NSObject <NSSecureCoding> {
    NSArray<NSTextRange *> *_textRanges;
    NSTextSelectionAffinity _affinity;
    NSTextSelectionGranularity _granularity;
    BOOL _transient;
    CGFloat _anchorPositionOffset;
    BOOL _logical;
    id<NSTextLocation> _secondarySelectionLocation;
    NSDictionary<NSAttributedStringKey, id> *_typingAttributes;
}

- (instancetype) initWithRanges: (NSArray<NSTextRange *> *) textRanges
                       affinity: (NSTextSelectionAffinity) affinity
                    granularity: (NSTextSelectionGranularity) granularity NS_DESIGNATED_INITIALIZER;
- (nullable instancetype) initWithCoder: (NSCoder *) coder NS_DESIGNATED_INITIALIZER;

- (instancetype) initWithRange: (NSTextRange *) range
                      affinity: (NSTextSelectionAffinity) affinity
                   granularity: (NSTextSelectionGranularity) granularity;

- (instancetype) initWithLocation: (id<NSTextLocation>) location
                         affinity: (NSTextSelectionAffinity) affinity;

+ (instancetype) new NS_UNAVAILABLE;
- (instancetype) init NS_UNAVAILABLE;

@property(copy, readonly) NSArray<NSTextRange *> *textRanges;
@property(readonly) NSTextSelectionGranularity granularity;
@property(readonly) NSTextSelectionAffinity affinity;
@property(readonly, getter = isTransient) BOOL transient;

@property CGFloat anchorPositionOffset;
@property(getter = isLogical) BOOL logical;
@property(retain, nullable) id<NSTextLocation> secondarySelectionLocation;
@property(copy) NSDictionary<NSAttributedStringKey, id> *typingAttributes;

- (NSTextSelection *) textSelectionWithTextRanges: (NSArray<NSTextRange *> *) textRanges;

@end

NS_ASSUME_NONNULL_END
