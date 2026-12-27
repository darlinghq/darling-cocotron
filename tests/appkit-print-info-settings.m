// Copyright (C) 2026 Lubos Dolezel
//
// -[NSPrintInfo printSettings] is a mutable dictionary of Core Printing settings that agrees with the attributes of
// the print info. Keys and values observed on macOS 26.7.3.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define EXPECT(cond) do { if (!(cond)) { printf("FAIL line %d\n", __LINE__); failures++; } } while (0)

int main(void)
{
    @autoreleasepool {
        NSPrintInfo *info = [[[NSPrintInfo alloc] initWithDictionary: [NSDictionary dictionary]] autorelease];
        NSMutableDictionary *settings = [info printSettings];

        EXPECT(settings == [info printSettings]);
        EXPECT([[settings objectForKey: @"com_apple_print_PrintSettings_PMCopies"] intValue] == 1);
        EXPECT([[settings objectForKey: @"com_apple_print_PrintSettings_PMCopyCollate"] intValue] == 1);
        EXPECT([[settings objectForKey: @"com_apple_print_PrintSettings_PMFirstPage"] intValue] == 1);
        EXPECT([[settings objectForKey: @"com_apple_print_PrintSettings_PMLastPage"] intValue] == 2147483647);
        EXPECT([[settings objectForKey: @"com_apple_print_PrintSettings_PMPageRange"] count] == 2);

        [settings setObject: @"x" forKey: @"my_key"];
        EXPECT([[[info printSettings] objectForKey: @"my_key"] isEqual: @"x"]);
        EXPECT([[info dictionary] objectForKey: @"my_key"] == nil);
        EXPECT([[settings allKeys] containsObject: @"my_key"]);

        NSPrintInfo *copy = [[info copy] autorelease];
        EXPECT([copy printSettings] != settings);
        EXPECT([[[copy printSettings] objectForKey: @"my_key"] isEqual: @"x"]);
        [[copy printSettings] setObject: @"y" forKey: @"my_key"];
        EXPECT([[settings objectForKey: @"my_key"] isEqual: @"x"]);

        [settings setObject: [NSNumber numberWithInt: 5] forKey: @"com_apple_print_PrintSettings_PMCopies"];
        UInt32 copies = 0;
        PMGetCopies([info PMPrintSettings], &copies);
        EXPECT(copies == 5);
        EXPECT([[[info dictionary] objectForKey: NSPrintCopies] intValue] == 5);

        PMSetCopies([info PMPrintSettings], 3, false);
        [info updateFromPMPrintSettings];
        EXPECT([[[info printSettings] objectForKey: @"com_apple_print_PrintSettings_PMCopies"] intValue] == 3);
    }
    printf(failures ? "FAILED\n" : "PASS\n");
    return failures != 0;
}
