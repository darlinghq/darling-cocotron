// Copyright (C) 2026 Lubos Dolezel
//
// -[NSTextInputContext allowedInputSourceLocales] (WKWebView sets it when its window becomes key):
// nil at first, copied as the header declares, one setting per context. As observed on macOS 26.7.3,
// a text view hands the locales it is given to its input context, and locales set on the context do
// not change the view's.

#import <Cocoa/Cocoa.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

@interface Client : NSView <NSTextInputClient>
@end

@implementation Client
- (void)insertText:(id)string replacementRange:(NSRange)range {}
- (void)doCommandBySelector:(SEL)selector {}
- (void)setMarkedText:(id)string selectedRange:(NSRange)selected replacementRange:(NSRange)replacement {}
- (void)unmarkText {}
- (NSRange)selectedRange { return NSMakeRange(0, 0); }
- (NSRange)markedRange { return NSMakeRange(NSNotFound, 0); }
- (BOOL)hasMarkedText { return NO; }
- (NSAttributedString *)attributedSubstringForProposedRange:(NSRange)range actualRange:(NSRangePointer)actual { return nil; }
- (NSArray *)validAttributesForMarkedText { return @[]; }
- (NSRect)firstRectForCharacterRange:(NSRange)range actualRange:(NSRangePointer)actual { return NSZeroRect; }
- (NSUInteger)characterIndexForPoint:(NSPoint)point { return 0; }
@end

int main(void)
{
	@autoreleasepool {
		[NSApplication sharedApplication];
		NSTextInputContext *context = [[NSTextInputContext alloc] initWithClient:[[Client alloc] initWithFrame:NSZeroRect]];
		NSTextInputContext *other = [[NSTextInputContext alloc] initWithClient:[[Client alloc] initWithFrame:NSZeroRect]];

		CHECK(context.allowedInputSourceLocales == nil);

		NSMutableArray *locales = [NSMutableArray arrayWithObject:@"fr"];
		context.allowedInputSourceLocales = locales;
		[locales addObject:@"de"];
		// The header declares the property as copy; macOS 26.7.3 hands back the array it was given.
		CHECK([context.allowedInputSourceLocales isEqual:@[@"fr"]] || context.allowedInputSourceLocales == locales);
		CHECK(other.allowedInputSourceLocales == nil);

		CHECK([NSAllRomanInputSourcesLocaleIdentifier isEqualToString:@"NSAllRomanInputSourcesLocaleIdentifier"]);
		context.allowedInputSourceLocales = @[NSAllRomanInputSourcesLocaleIdentifier];
		CHECK([context.allowedInputSourceLocales isEqual:@[NSAllRomanInputSourcesLocaleIdentifier]]);
		context.allowedInputSourceLocales = @[];
		CHECK(context.allowedInputSourceLocales != nil && context.allowedInputSourceLocales.count == 0);
		context.allowedInputSourceLocales = nil;
		CHECK(context.allowedInputSourceLocales == nil);

		NSTextView *view = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 10, 10)];
		view.allowedInputSourceLocales = @[@"ja"];
		CHECK([view.inputContext.allowedInputSourceLocales isEqual:@[@"ja"]]);
		view.inputContext.allowedInputSourceLocales = @[@"ko"];
		CHECK([view.inputContext.allowedInputSourceLocales isEqual:@[@"ko"]]);
		CHECK([view.allowedInputSourceLocales isEqual:@[@"ja"]]);
		view.allowedInputSourceLocales = nil;
		CHECK(view.inputContext.allowedInputSourceLocales == nil);
	}
	printf("%s\n", failures ? "FAILED" : "ALL PASSED");
	return failures != 0;
}
