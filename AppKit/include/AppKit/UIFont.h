#import <AppKit/AppKitExport.h>
#import <AppKit/NSFont.h>
#import <AppKit/NSFontDescriptor.h>
#import <CoreGraphics/CGBase.h>
#import <Foundation/NSObject.h>

NS_ASSUME_NONNULL_BEGIN

// The UIKit font classes that AppKit exports for UIKit-for-Mac clients. UIFont wraps an NSFont and answers from
// the same font set and metrics: the methods below are its own and every other message (the NSFont API that
// AppKit text code sends to an NSFontAttributeName value) is forwarded to the wrapped font. It is deliberately
// not an NSFont subclass: NSFont is moving out of AppKit. UIFontDescriptor is an NSFontDescriptor.

typedef uint32_t UIFontDescriptorSymbolicTraits;
enum {
    UIFontDescriptorTraitItalic = 1u << 0,
    UIFontDescriptorTraitBold = 1u << 1,
    UIFontDescriptorTraitExpanded = 1u << 5,
    UIFontDescriptorTraitCondensed = 1u << 6,
    UIFontDescriptorTraitMonoSpace = 1u << 10,
    UIFontDescriptorTraitVertical = 1u << 11,
    UIFontDescriptorTraitUIOptimized = 1u << 12,
    UIFontDescriptorTraitTightLeading = 1u << 15,
    UIFontDescriptorTraitLooseLeading = 1u << 16,
};

@class UIFontDescriptor;

typedef NSString *UIFontTextStyle NS_TYPED_EXTENSIBLE_ENUM NS_SWIFT_NAME(UIFont.TextStyle);
APPKIT_EXPORT UIFontTextStyle const UIFontTextStyleLargeTitle;
APPKIT_EXPORT UIFontTextStyle const UIFontTextStyleTitle1;
APPKIT_EXPORT UIFontTextStyle const UIFontTextStyleTitle2;
APPKIT_EXPORT UIFontTextStyle const UIFontTextStyleTitle3;
APPKIT_EXPORT UIFontTextStyle const UIFontTextStyleHeadline;
APPKIT_EXPORT UIFontTextStyle const UIFontTextStyleSubheadline;
APPKIT_EXPORT UIFontTextStyle const UIFontTextStyleBody;
APPKIT_EXPORT UIFontTextStyle const UIFontTextStyleCallout;
APPKIT_EXPORT UIFontTextStyle const UIFontTextStyleFootnote;
APPKIT_EXPORT UIFontTextStyle const UIFontTextStyleCaption1;
APPKIT_EXPORT UIFontTextStyle const UIFontTextStyleCaption2;

@interface UIFontDescriptor : NSFontDescriptor

@property(readonly, nullable) NSString *postscriptName;
+ (UIFontDescriptor *)preferredFontDescriptorWithTextStyle:(UIFontTextStyle)style;

@end

typedef CGFloat UIFontWeight NS_TYPED_EXTENSIBLE_ENUM NS_SWIFT_NAME(UIFont.Weight);
APPKIT_EXPORT const UIFontWeight UIFontWeightUltraLight;
APPKIT_EXPORT const UIFontWeight UIFontWeightThin;
APPKIT_EXPORT const UIFontWeight UIFontWeightLight;
APPKIT_EXPORT const UIFontWeight UIFontWeightRegular;
APPKIT_EXPORT const UIFontWeight UIFontWeightMedium;
APPKIT_EXPORT const UIFontWeight UIFontWeightSemibold;
APPKIT_EXPORT const UIFontWeight UIFontWeightBold;
APPKIT_EXPORT const UIFontWeight UIFontWeightHeavy;
APPKIT_EXPORT const UIFontWeight UIFontWeightBlack;

@interface UIFont : NSObject <NSCopying, NSSecureCoding> {
    NSFont *_font;
}

+ (nullable UIFont *) fontWithName: (NSString *) fontName size: (CGFloat) fontSize;
+ (UIFont *) fontWithDescriptor: (NSFontDescriptor *) descriptor size: (CGFloat) pointSize;
+ (UIFont *) systemFontOfSize: (CGFloat) fontSize;
+ (UIFont *) systemFontOfSize: (CGFloat) fontSize weight: (UIFontWeight) weight;
+ (UIFont *) boldSystemFontOfSize: (CGFloat) fontSize;
+ (UIFont *) italicSystemFontOfSize: (CGFloat) fontSize;
+ (UIFont *) monospacedSystemFontOfSize: (CGFloat) fontSize weight: (UIFontWeight) weight;
+ (UIFont *) monospacedDigitSystemFontOfSize: (CGFloat) fontSize weight: (UIFontWeight) weight;
+ (NSArray<NSString *> *) familyNames;
+ (NSArray<NSString *> *) fontNamesForFamilyName: (NSString *) familyName;

@property(readonly) NSString *familyName;
@property(readonly) NSString *fontName;
@property(readonly) CGFloat pointSize;
@property(readonly) CGFloat ascender;
@property(readonly) CGFloat descender;
@property(readonly) CGFloat capHeight;
@property(readonly) CGFloat xHeight;
@property(readonly) CGFloat leading;
@property(readonly) CGFloat lineHeight;

+ (UIFont *) preferredFontForTextStyle: (UIFontTextStyle) style;
- (UIFont *) fontWithSize: (CGFloat) fontSize;
@property(readonly) UIFontDescriptor *fontDescriptor;

// The NSFont this one wraps: AppKit text layout needs a real NSFont (a CTFontRef).
- (NSFont *) _wrappedFont;

@end

NS_ASSUME_NONNULL_END
