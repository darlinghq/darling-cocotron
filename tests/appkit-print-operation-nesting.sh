#!/usr/bin/env bash
# The current operation across runs of NSPrintOperation, nested ones included. +currentOperation,
# +setCurrentOperation:, -cleanUpOperation and -runOperation are cut out of NSPrintOperation.m and compiled on the
# host as C: messages become calls, @try/@finally becomes setjmp, and the job itself is played by the test.
# Usage: tests/appkit-print-operation-nesting.sh [NSPrintOperation.m]
set -euo pipefail
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT
source=${1:-$root/AppKit/NSPrintOperation.m}

for method in '+ (NSPrintOperation *) currentOperation' '+ (void) setCurrentOperation:' \
    '- (void) cleanUpOperation' '- (BOOL) runOperation'; do
    awk -v m="$method" 'index($0, m) == 1 { on = 1; found = 1 } on { print } on && /^}/ { on = 0 }
        END { exit !found }' "$source" || { echo "FAIL: no $method in $source" >&2; exit 1; }
done | sed -E \
    -e 's/^\+ \(NSPrintOperation \*\) currentOperation \{/static Op *currentOperation(void) {/' \
    -e 's/^\+ \(void\) setCurrentOperation: \(NSPrintOperation \*\) operation \{/static void setCurrentOperation(Op *operation) {/' \
    -e 's/^- \(void\) cleanUpOperation \{/static void cleanUpOperation(Op *self) {/' \
    -e 's/^- \(BOOL\) runOperation \{/static BOOL runOperation(Op *self) {/' \
    -e 's/\[\[\[NSThread currentThread\] threadDictionary\] objectForKey: NSPrintOperationCurrentKey\]/current/' \
    -e '/NSMutableDictionary \*dictionary =/d' \
    -e 's/\[dictionary setObject: operation forKey: NSPrintOperationCurrentKey\]/store(operation)/' \
    -e 's/\[dictionary removeObjectForKey: NSPrintOperationCurrentKey\]/store(nil)/' \
    -e 's/\[NSPrintOperation currentOperation\]/currentOperation()/g' \
    -e 's/\[NSPrintOperation setCurrentOperation: ([A-Za-z]+)\]/setCurrentOperation(\1)/g' \
    -e 's/\[NSView _viewBeingPrinted\]/viewBeingPrinted/g' \
    -e 's/\[NSView _setViewBeingPrinted: ([A-Za-z]+)\]/viewBeingPrinted = \1/g' \
    -e 's/\[self cleanUpOperation\]/cleanUpOperation(self)/g' \
    -e 's/\[self _performOperation\]/performOperation(self)/g' \
    -e 's/\[([A-Za-z]+) (retain|release)\]/\2(\1)/g' \
    -e 's/NS_EXTRA\(NSPrintOperation, ([A-Za-z]+)\)/(\1)/g' \
    -e 's/NSPrintOperation \*/Op */g' \
    -e 's/NSView \*/View */g' |
    awk '/@try \{$/ { indent = $0; sub(/@try.*/, "", indent); print indent "TRY {"; next }
         /\} @finally \{$/ { print indent "} FINALLY {"; inside = 1; next }
         inside && $0 == indent "}" { print indent "} END_TRY"; inside = 0; next }
         { print }' >"$temp/methods.inc"

cat >"$temp/probe.c" <<'PROBE'
#include <setjmp.h>
#include <stdio.h>
#include <stdlib.h>

typedef int BOOL;
#define YES 1
#define NO 0
#define nil NULL
typedef struct { long location, length; } NSRange;
#define NSMakeRange(location, length) ((NSRange){location, length})
typedef struct { int number; } View;

typedef struct Op {
    BOOL _running;
    NSRange _pageRange;
    int references, runs;
    View view;
    BOOL (*job)(struct Op *);
} Op;

static jmp_buf *handler;
static void raise_(void) {
    if (handler == NULL)
        abort();
    longjmp(*handler, 1);
}
#define TRY { jmp_buf frame, *outer_ = handler; handler = &frame; int raised = setjmp(frame); if (!raised)
#define FINALLY handler = outer_;
#define END_TRY if (raised) raise_(); }

static Op *current;
static View *viewBeingPrinted;
static Op *retain(Op *op) { if (op != nil) op->references++; return op; }
static void release(Op *op) { if (op != nil) op->references--; }
static void store(Op *op) { retain(op); release(current); current = op; }

static BOOL performOperation(Op *self);
#include "methods.inc"

// what -_performOperation does that matters here: the view is the printed one from -beginDocument to
// -endDocument, also when the job raises
static BOOL performOperation(Op *self) {
    BOOL result = NO;
    self->runs++;
    viewBeingPrinted = &self->view;
    TRY {
        result = self->job(self);
    } FINALLY {
        viewBeingPrinted = nil;
    } END_TRY
    return result;
}

static int checks, failures;
#define CHECK(x) do { checks++; if (!(x)) { failures++; printf("FAIL: line %d: %s\n", __LINE__, #x); } } while (0)

static BOOL isCurrent(Op *op) { return current == op && viewBeingPrinted == &op->view; }
static BOOL prints(Op *self) { CHECK(isCurrent(self)); return YES; }
static BOOL cancels(Op *self) { CHECK(isCurrent(self)); return NO; }
static BOOL raises(Op *self) { (void) self; raise_(); return NO; }

// 1 when the run raised
static int runRaises(Op *op) {
    jmp_buf frame, *outer = handler;
    handler = &frame;
    int raised = setjmp(frame);
    if (!raised)
        runOperation(op);
    handler = outer;
    return raised;
}

static Op inner, middle;
static BOOL nests(Op *self) {
    inner = (Op){.references = 1, .job = prints};
    CHECK(runOperation(&inner));
    CHECK(isCurrent(self));
    inner.job = cancels;
    CHECK(!runOperation(&inner));
    CHECK(isCurrent(self));
    inner.job = raises;
    CHECK(runRaises(&inner));
    CHECK(isCurrent(self));
    CHECK(inner.references == 1 && !inner._running);
    return YES;
}
static BOOL nestsTwice(Op *self) {
    middle = (Op){.references = 1, .job = nests};
    CHECK(runOperation(&middle));
    CHECK(isCurrent(self));
    CHECK(middle.references == 1);
    return YES;
}
static BOOL runsItself(Op *self) {
    self->_pageRange = NSMakeRange(7, 7);
    if (self->runs == 1) {
        CHECK(!runOperation(self));
        CHECK(self->runs == 1 && self->_pageRange.location == 7);
        CHECK(isCurrent(self));
    }
    return YES;
}

static void idle(const Op *op) {
    CHECK(current == nil && viewBeingPrinted == nil);
    CHECK(op->references == 1 && !op->_running);
}

int main(void) {
    Op op = {.references = 1, .job = prints};
    CHECK(runOperation(&op));
    idle(&op);
    op.job = cancels;
    CHECK(!runOperation(&op));
    idle(&op);
    op.job = raises;
    CHECK(runRaises(&op));
    idle(&op);
    op.job = nests;
    CHECK(runOperation(&op));
    idle(&op);
    op.job = nestsTwice;
    CHECK(runOperation(&op));
    idle(&op);

    // set as current by the application, so not running: no run puts it back
    op.job = prints;
    setCurrentOperation(&op);
    CHECK(runOperation(&op));
    idle(&op);
    Op stale = {.references = 1};
    setCurrentOperation(&stale);
    CHECK(runOperation(&op));
    idle(&op);
    CHECK(stale.references == 1);

    op.job = runsItself;
    op.runs = 0;
    CHECK(runOperation(&op));
    CHECK(op.runs == 1);
    idle(&op);

    if (checks != 54) {
        printf("FAIL appkit-print-operation-nesting: %d checks ran, 54 expected\n", checks);
        return 1;
    }
    printf("%s appkit-print-operation-nesting\n", failures ? "FAIL" : "PASS");
    return failures != 0;
}
PROBE
${CC:-cc} -g -Wall -Wno-unused-function -I"$temp" "$temp/probe.c" -o "$temp/probe"
"$temp/probe"
