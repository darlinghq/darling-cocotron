#pragma once
#import <CoreGraphics/CoreGraphics.h>

typedef const struct __CTRunDelegate *CTRunDelegateRef;
typedef void (*CTRunDelegateDeallocateCallback)(void *refCon);
typedef CGFloat (*CTRunDelegateMetricCallback)(void *refCon);
typedef struct {
	CFIndex version;
	CTRunDelegateDeallocateCallback dealloc;
	CTRunDelegateMetricCallback getAscent;
	CTRunDelegateMetricCallback getDescent;
	CTRunDelegateMetricCallback getWidth;
} CTRunDelegateCallbacks;

enum { kCTRunDelegateCurrentVersion = 1 };
