// CFLAGS: -framework AppKit
// Copyright (C) 2027 Lubos Dolezel
//
// The NSRuleEditorPredicatePartKey constants are exported by AppKit and their values are their own names
// (read from the constants on macOS 26.7.3). They are looked up at run time, so that an AppKit without them
// is a FAIL and not a load error.
// Usage: appkit-rule-editor-predicate-part-keys (no arguments). Prints PASS or FAIL lines, then ALL PASSED or FAILED n.
#import <AppKit/AppKit.h>
#include <dlfcn.h>
#include <stdio.h>

int main(void) {
    static const char *const names[] = {"LeftExpression", "RightExpression", "ComparisonModifier", "Options",
                                        "OperatorType", "CustomSelector", "CompoundType"};
    int failures = 0;
    @autoreleasepool {
        for (unsigned i = 0; i < sizeof(names) / sizeof(names[0]); i++) {
            NSString *name = [NSString stringWithFormat:@"NSRuleEditorPredicate%s", names[i]];
            NSString *const *value = (NSString *const *) dlsym(RTLD_DEFAULT, [name UTF8String]);
            int ok = value != NULL && [*value isEqualToString:name];
            printf("%s %s\n", ok ? "PASS" : "FAIL", [name UTF8String]);
            if (!ok)
                failures++;
        }
    }
    printf(failures ? "FAILED %d\n" : "ALL PASSED\n", failures);
    return failures ? 1 : 0;
}
