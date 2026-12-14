/* Copyright (c) 2006-2007 Christopher J. W. Lloyd

Permission is hereby granted, free of charge, to any person obtaining a copy of
this software and associated documentation files (the "Software"), to deal in
the Software without restriction, including without limitation the rights to
use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of
the Software, and to permit persons to whom the Software is furnished to do so,
subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS
FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR
COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER
IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN
CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE. */

#import <AppKit/NSText.h>
#import <AppKit/AppKitIvarLayout.h>

@class NSTextBlock, NSTextList, NSTextTab;

NS_ASSUME_NONNULL_BEGIN

#if !__NSPARAGRAPH_STYLE_SHARED_SECTION__
#define __NSPARAGRAPH_STYLE_SHARED_SECTION__ 1

typedef NS_ENUM(NSUInteger, NSLineBreakMode) {
    NSLineBreakByWordWrapping = 0,
    NSLineBreakByCharWrapping,
    NSLineBreakByClipping,
    NSLineBreakByTruncatingHead,
    NSLineBreakByTruncatingTail,
    NSLineBreakByTruncatingMiddle
};

typedef NS_OPTIONS(NSUInteger, NSLineBreakStrategy) {
    NSLineBreakStrategyNone = 0,
    NSLineBreakStrategyPushOut = 1 << 0,
    NSLineBreakStrategyHangulWordPriority = 1 << 1,
    NSLineBreakStrategyStandard = 0xFFFF
};

#endif // !__NSPARAGRAPH_STYLE_SHARED_SECTION__

// The primary interfaces match Apple's declarations member for member: Clang
// rejects a class that two modules define differently.
// i386's fragile runtime needs these in the @interface; elsewhere the
// implementation declares them, keeping the interface identical to Apple's.
// Tells the implementation (UIFoundation) that the instance variables are in
// the extra-state structure, to be reached with NS_EXTRA.
#define _NS_HAS_EXTRA_IVARS_NSParagraphStyle 1

#define _NSPARAGRAPHSTYLE_IVARS \
    NS_LEGACY_IVAR_PAD(_NSParagraphStyleReserved, 40) \
    NS_EXTRA_IVARS_BEGIN(NSParagraphStyle) \
    NSWritingDirection _writingDirection; \
    CGFloat _paragraphSpacing; \
    CGFloat _paragraphSpacingBefore; \
    NSArray *_textBlocks; \
    NSArray *_textLists; \
    NSInteger _headerLevel; \
    CGFloat _firstLineHeadIndent; \
    CGFloat _headIndent; \
    CGFloat _tailIndent; \
    NSTextAlignment _alignment; \
    NSLineBreakMode _lineBreakMode; \
    CGFloat _minimumLineHeight; \
    CGFloat _maximumLineHeight; \
    CGFloat _lineHeightMultiple; \
    CGFloat _lineSpacing; \
    CGFloat _defaultTabInterval; \
    NSMutableArray *_tabStops; \
    float _hyphenationFactor; \
    float _tighteningFactorForTruncation; \
    NSInteger _horizontalAlignment; \
    BOOL _usesDefaultHyphenation; \
    BOOL _allowsDefaultTighteningForTruncation; \
    NSLineBreakStrategy _lineBreakStrategy; \
    NSInteger _compositionLanguage; \
    BOOL _fullyJustified; \
    NSLineBreakMode _secondaryLineBreakMode; \
    BOOL _spansAllLines; \
    NS_EXTRA_IVARS_END(NSParagraphStyle)

@interface NSParagraphStyle : NSObject <NSCopying, NSMutableCopying, NSSecureCoding>
#if !__OBJC2__
{
    _NSPARAGRAPHSTYLE_IVARS
}
#endif

@property (class, readonly, copy, NS_NONATOMIC_IOSONLY) NSParagraphStyle *defaultParagraphStyle;

+ (NSWritingDirection)defaultWritingDirectionForLanguage:(nullable NSString *)languageName;

@property (readonly, NS_NONATOMIC_IOSONLY) CGFloat lineSpacing;
@property (readonly, NS_NONATOMIC_IOSONLY) CGFloat paragraphSpacing;

@property (readonly, NS_NONATOMIC_IOSONLY) CGFloat headIndent;
@property (readonly, NS_NONATOMIC_IOSONLY) CGFloat tailIndent;
@property (readonly, NS_NONATOMIC_IOSONLY) CGFloat firstLineHeadIndent;

@property (readonly, NS_NONATOMIC_IOSONLY) CGFloat minimumLineHeight;
@property (readonly, NS_NONATOMIC_IOSONLY) CGFloat maximumLineHeight;

@property (readonly, NS_NONATOMIC_IOSONLY) NSLineBreakMode lineBreakMode;

@property (readonly, NS_NONATOMIC_IOSONLY) NSWritingDirection baseWritingDirection;

@property (readonly, NS_NONATOMIC_IOSONLY) CGFloat lineHeightMultiple;
@property (readonly, NS_NONATOMIC_IOSONLY) CGFloat paragraphSpacingBefore;

@property (readonly, NS_NONATOMIC_IOSONLY) float hyphenationFactor;

@property (readonly, NS_NONATOMIC_IOSONLY) BOOL usesDefaultHyphenation;

@property (readonly,copy, NS_NONATOMIC_IOSONLY) NSArray<NSTextTab *> *tabStops;
@property (readonly, NS_NONATOMIC_IOSONLY) CGFloat defaultTabInterval;

@property (readonly, copy, NS_NONATOMIC_IOSONLY) NSArray<NSTextList *> *textLists;

@property (readonly, NS_NONATOMIC_IOSONLY) BOOL allowsDefaultTighteningForTruncation;

@property (readonly, NS_NONATOMIC_IOSONLY) NSLineBreakStrategy lineBreakStrategy;

// Private, stored only (nothing here typesets with them). macOS 26.7.3 (probe, tier 2) names the getter -isFullyJustified and
// the three others as declared here; the types match. Types are inference: an integer composition language, two
// BOOLs and a line break mode, going by the names. Defaults 0, NO, NSLineBreakByWordWrapping's value 0, NO.
@property (readonly, NS_NONATOMIC_IOSONLY) NSInteger compositionLanguage;
@property (readonly, NS_NONATOMIC_IOSONLY, getter=isFullyJustified) BOOL fullyJustified;
@property (readonly, NS_NONATOMIC_IOSONLY) NSLineBreakMode secondaryLineBreakMode;
@property (readonly, NS_NONATOMIC_IOSONLY) BOOL spansAllLines;

@end

@interface NSParagraphStyle (NSParagraphStyleAppKit)
@property (readonly, NS_NONATOMIC_IOSONLY) NSTextAlignment alignment;
@property (readonly, copy, NS_NONATOMIC_IOSONLY) NSArray<__kindof NSTextBlock *> *textBlocks;
@property (readonly) float tighteningFactorForTruncation;
@property (readonly) NSInteger headerLevel;
// Undocumented (TextEdit on macOS 26 sets 0); stored, not used for layout.
@property (readonly) NSInteger horizontalAlignment;
@end

NS_ASSUME_NONNULL_END

#import <AppKit/NSMutableParagraphStyle.h>
