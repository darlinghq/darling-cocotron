// Copyright (C) 2026 Lubos Dolezel
#import <AppKit/NSTextView.h>

@class NSAttributedString;

// The text a text view draws in place of its text while it has none. A text field gives its
// placeholder to the field editor while it is being edited, so that an empty field shows the
// placeholder whether or not it is being edited. nil (the default) draws nothing.
@interface NSTextView (NSTextViewPlaceholder)
- (NSAttributedString *) _placeholderForEmptyText;
- (void) _setPlaceholderForEmptyText: (NSAttributedString *) placeholder;
@end
