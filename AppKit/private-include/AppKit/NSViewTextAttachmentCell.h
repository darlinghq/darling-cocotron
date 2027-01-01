/* Copyright (C) 2026 Lubos Dolezel */
#import <AppKit/NSTextAttachmentCell.h>

// A private cell class that Xcode imports. On macOS 26.1 it is an NSTextAttachmentCell (probe X83b); the selectors
// Xcode calls on it are not known, so it only has what NSTextAttachmentCell has.
@interface NSViewTextAttachmentCell : NSTextAttachmentCell
@end
