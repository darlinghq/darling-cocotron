// CFLAGS: -framework Foundation -framework CoreData
// SPDX-License-Identifier: MIT
//
// The result type a persistent history fetch and delete request start with. Prints PASS when everything holds; the exit code is the
// number of failed checks.

#import <Foundation/Foundation.h>
#import <CoreData/CoreData.h>
#include <stdio.h>

static int failures;
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL line %d: %s\n", __LINE__, #__VA_ARGS__); failures++; } } while (0)

int main(void) {
    @autoreleasepool {
        NSPersistentHistoryChangeRequest *fetch = [NSPersistentHistoryChangeRequest fetchHistoryAfterDate: [NSDate date]];
        NSPersistentHistoryChangeRequest *delete = [NSPersistentHistoryChangeRequest deleteHistoryBeforeDate: [NSDate date]];
        CHECK([fetch resultType] == NSPersistentHistoryResultTypeTransactionsAndChanges);
        CHECK([delete resultType] == NSPersistentHistoryResultTypeStatusOnly);
    }
    if (failures == 0) puts("PASS");
    return failures;
}
