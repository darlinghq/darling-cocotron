// Copyright (C) 2026 Lubos Dolezel
//
// A table column bound to arrangedObjects.<key> of an array controller observes each arranged object, and takes the
// observers off the objects it added them to when the content changes. A content change must not make Foundation
// report an observer that was never registered (no such report exists on macOS), and every object of the
// content is observed afterwards, until the column is unbound.
// Build: clang -fno-objc-arc -framework AppKit appkit-column-binding-observers.m
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <fcntl.h>
#include <unistd.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

@interface Item : NSObject {
    NSString *_name;
}
@property (copy) NSString *name;
@end

@implementation Item
@synthesize name = _name;
@end

static int reloads;

@interface CountingTable : NSTableView
@end

@implementation CountingTable
- (void) reloadData {
    reloads++;
    [super reloadData];
}
@end
int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        char path[] = "/tmp/column-binding-observers.XXXXXX";
        int fd = mkstemp(path);
        fflush(stderr);
        int saved = dup(2);
        dup2(fd, 2);

        NSArrayController *ac = [[NSArrayController alloc] init];
        [ac setObjectClass: [Item class]];
        NSTableView *table = [[CountingTable alloc] initWithFrame: NSMakeRect(0, 0, 200, 200)];
        NSTableColumn *col = [[NSTableColumn alloc] initWithIdentifier: @"Name"];
        [table addTableColumn: col];
        [col bind: @"value" toObject: ac withKeyPath: @"arrangedObjects.name" options: nil];

        NSMutableArray *items = [NSMutableArray array];
        for (int i = 0; i < 5; i++) {
            Item *it = [[[Item alloc] init] autorelease];
            [it setName: [NSString stringWithFormat: @"n%d", i]];
            [items addObject: it];
            [ac addObject: it];
        }
        // let any change processing run
        [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.2]];

        fflush(stderr);
        dup2(saved, 2);
        close(saved);
        NSData *log = [NSData dataWithContentsOfFile: [NSString stringWithUTF8String: path]];
        NSString *text = [[[NSString alloc] initWithData: log encoding: NSUTF8StringEncoding] autorelease];
        unlink(path);
        close(fd);

        CHECK([text rangeOfString: @"Cannot remove an observer"].location == NSNotFound);
        CHECK([[ac arrangedObjects] count] == 5);
        // every object of the content is still observed: a change of its key reloads the table
        for (Item *it in items) {
            int before = reloads;
            [it setName: [[it name] stringByAppendingString: @"x"]];
            CHECK(reloads > before);
        }

        [col unbind: @"value"];
        for (Item *it in items) {
            int before = reloads;
            [it setName: @"y"];
            CHECK(reloads == before);
        }
        [table release];
        [col release];
        [ac release];
    }
    puts(failures ? "FAIL" : "PASS");
    return failures != 0;
}
