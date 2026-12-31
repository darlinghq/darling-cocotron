// Copyright (C) 2026 Lê Đình Quốc Hưng (@bobbyshop-vui)
//
// Compile test: a subclass of CALayer may declare an ivar named _margin, as WebKit's
// WebTextIndicatorLayer does. CALayer's own ivars must not take that name.
// Build with -fsyntax-only, or link and run: it exits 0.
#import <QuartzCore/QuartzCore.h>

@interface MarginLayer : CALayer {
    CGSize _margin;
}
@end
@implementation MarginLayer
@end

int main(void) {
    return 0;
}
