// Copyright (C) 2026 Lubos Dolezel
//
// The layout engine keeps what it built for views and constraints that told of no change. After each of thousands of random
// changes, the constraints it gives its solver are compared, in order and exactly, with those of an engine that reads
// everything, and the solution with the one that engine finds. Compiled for the host by coreautolayout-engine-host.sh, with the
// engine's source included for its lists. Arguments: how many runs, how many steps each, the first seed.
#include <map>
#include <set>
#include <string>
#include <vector>
#include <deque>
#include <algorithm>
#include <memory>
#include <sstream>
#include <unordered_map>
#include <iostream>
#include <functional>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <unistd.h>
#define private public
#include "DarlingLayout.mm"
#undef private
#include "views.h"

static uint64_t state;
static unsigned pick(unsigned n) {
    state ^= state << 13; state ^= state >> 7; state ^= state << 17;
    return (unsigned)((state >> 11) % n);
}
static double number(double low, double high) { return low + (high - low) * pick(1000) / 1000.0; }

// A constraint whose constant changes without a word.
@interface HConstraint : NSLayoutConstraint {
@public
    double own;
}
@end
@implementation HConstraint
- (CGFloat) constant { return own; }
@end

// Of the changes that are allowed to be silent, since the last pass.
static bool silent;
// Every optional constraint has a priority of its own, so that each has one best value.
static double nextPriority;
static float ownPriority() {
    nextPriority += 0.0625;
    if (nextPriority > 900) nextPriority = 100;
    return (float)nextPriority;
}

static void views(HView *v, std::vector<HView *> &list) {
    list.push_back(v);
    for (HView *each in v->subviews) views(each, list);
}
static std::vector<HView *> allViews(HView *root) { std::vector<HView *> list; views(root, list); return list; }

static id anyItem(const std::vector<HView *> &list) {
    HView *v = list[pick(list.size())];
    if (pick(5) == 0 && [v->guides count]) return [v->guides objectAtIndex: pick([v->guides count])];
    return v;
}

static HView *holder(id a, id b) {
    HView *x = [a isKindOfClass: [HGuide class]] ? ((HGuide *)a)->owner : a;
    HView *y = b == nil ? x : [b isKindOfClass: [HGuide class]] ? ((HGuide *)b)->owner : b;
    while (![y isWithin: x]) x = x->superview;
    return x;
}

static NSLayoutConstraint *relate(id a, int first, int relation, id b, int second, double multiplier, double constant, float priority) {
    Class cls = pick(25) == 0 ? [HConstraint class] : [NSLayoutConstraint class];
    NSLayoutConstraint *c = [cls constraintWithItem: a attribute: (NSLayoutAttribute)first relatedBy: (NSLayoutRelation)relation
                                             toItem: b attribute: (NSLayoutAttribute)second multiplier: multiplier constant: constant];
    if (cls == [HConstraint class]) ((HConstraint *)c)->own = constant;
    [c setPriority: priority];
    [holder(a, b) addConstraint: c];
    return c;
}

static NSLayoutConstraint *randomConstraint(const std::vector<HView *> &list) {
    static const int horizontal[] = {1, 2, 5, 6, 9, 13, 14, 17, 18, 19}, vertical[] = {3, 4, 10, 11, 12, 15, 16, 20};
    id a = anyItem(list), b = pick(5) == 0 ? nil : anyItem(list);
    int first, second = 0, relation = (int)pick(3) - 1;
    float priority = pick(6) == 0 ? NSLayoutPriorityRequired : ownPriority();
    bool sizes = b == nil || b == a || pick(3) == 0;
    if (b == a) b = nil;
    if (sizes) { first = 7 + pick(2); second = b ? 7 + pick(2) : 0; }
    else if (pick(2)) { first = horizontal[pick(10)]; second = horizontal[pick(10)]; }
    else { first = vertical[pick(8)]; second = vertical[pick(8)]; }
    // A guide has no baseline.
    if ([a isKindOfClass: [HGuide class]] && (first == 11 || first == 12)) first = 4;
    if ([b isKindOfClass: [HGuide class]] && (second == 11 || second == 12)) second = 3;
    if ([b isKindOfClass: [HScroll class]] || [a isKindOfClass: [HScroll class]]) {
        if (first == 11 || first == 12) first = 3;
        if (second == 11 || second == 12) second = 3;
    }
    return relate(a, first, relation, b, second, pick(6) == 0 ? 0.5 : 1, number(-40, 120), priority);
}

// Holds an item where it is, weakly, so that the layout is not ambiguous.
static void pin(id item, HView *within) {
    static const int attributes[] = {1, 3, 7, 8};
    for (int i = 0; i < 4; i++)
        relate(item, attributes[i], 0, i < 2 ? (id)within : nil, i < 2 ? attributes[i] : 0, 1, number(0, 90), ownPriority());
}

static bool determined; // whether every view is pinned

// Two flexible parts of an axis share it in proportion to their sizes, which has no bound when these add up to nearly nothing,
// and the solver no digits left for a solution to compare.
static NSUInteger anyMask(void) {
    static const NSUInteger one[] = {0, 1, 2, 4};
    return determined ? one[pick(4)] | one[pick(4)] << 3 : pick(64);
}

static HView *newView(void) {
    HView *v = [[[pick(8) == 0 ? [HScroll class] : [HView class] alloc] init] autorelease];
    v->flipped = pick(2);
    v->translates = pick(4) == 0;
    v->mask = anyMask();
    v->frame = NSMakeRect(number(0, 100), number(0, 100), number(1, 200), number(1, 100));
    if (pick(2)) v->intrinsic = NSMakeSize(number(0, 150), pick(5) ? number(0, 40) : -1);
    if (pick(6) == 0) { v->wraps = YES; v->intrinsic = NSMakeSize(number(20, 150), 12); }
    v->hugging[0] = ownPriority(); v->hugging[1] = ownPriority();
    v->compression[0] = ownPriority(); v->compression[1] = ownPriority();
    v->ignoresOrigin = pick(12) == 0;
    v->silentSize = pick(8) == 0;
    return v;
}

static HGuide *addGuide(HView *v, bool hidden) {
    HGuide *g = [[HGuide new] autorelease];
    g->owner = v;
    g->noFloor = pick(6) == 0;
    [hidden ? v->privateGuides : v->guides addObject: g];
    [v changed];
    return g;
}

static HView *addView(HView *to) {
    HView *v = newView();
    [to add: v at: pick([to->subviews count] + 1)];
    if ([v isKindOfClass: [HScroll class]]) {
        v->content = addGuide(v, true);
        if (determined) pin(v->content, nil);
    }
    if (determined && !v->translates) pin(v, to);
    return v;
}

static void removeAll(HView *v) {
    while ([v->constraints count]) [v removeConstraint: [v->constraints lastObject]];
}

static void pinAll(HView *root) {
    for (HView *v : allViews(root)) {
        if (v != root && !v->translates) pin(v, v->superview);
        for (HGuide *g in v->guides) pin(g, v);
        for (HGuide *g in v->privateGuides) pin(g, nil);
    }
}

static void change(HView *root) {
    std::vector<HView *> list = allViews(root);
    HView *v = list[pick(list.size())];
    std::vector<NSLayoutConstraint *> constraints;
    for (HView *each : list) for (NSLayoutConstraint *c in each->constraints) constraints.push_back([[c retain] autorelease]);
    NSLayoutConstraint *c = constraints.empty() ? nil : constraints[pick(constraints.size())];
    switch (pick(33)) {
    case 0: case 1: case 2: case 3: [c setConstant: number(-40, 150)]; break;
    case 4: if (!determined || [c priority] != NSLayoutPriorityRequired) [c setPriority: ownPriority()]; break;
    case 5: case 6: case 7:
        v->intrinsic = pick(6) ? NSMakeSize(number(0, 160), pick(4) ? number(0, 50) : -1) : NSMakeSize(-1, -1);
        if (v->wraps && v->intrinsic.width < 0) v->intrinsic = NSMakeSize(60, 12);
        if (v->silentSize) silent = true;
        else [v invalidate];
        break;
    case 8: [v invalidate]; break;                      // answers what it did
    case 9: v->insets = NSEdgeInsetsMake(pick(4), pick(4), pick(4), pick(4)); silent = true; break;
    case 10: v->margins = NSEdgeInsetsMake(pick(9), pick(9), pick(9), pick(9)); silent = true; break;
    case 11: v->first = pick(12); v->last = pick(9); silent = true; break;
    case 12: v->rtl = !v->rtl; [v changed]; break;
    case 13: v->flipped = !v->flipped; [v changed]; break;
    case 14: case 15: [v setFrame: NSMakeRect(number(0, 100), number(0, 100), number(1, 400), number(1, 300))]; break;
    case 16: v->boundsOrigin = NSMakePoint(pick(50), pick(50)); silent = true; break;
    case 17: v->mask = anyMask(); silent = true; break;
    case 18: if (v != root && !determined) { v->translates = !v->translates; [v changed]; } break;
    case 19: v->hugging[pick(2)] = ownPriority(); [v changed]; break;
    case 20: v->compression[pick(2)] = ownPriority(); [v changed]; break;
    case 21: if (list.size() < 40) addView(v); break;
    case 22: if (list.size() < 40) addView(addView(v)); break;
    case 23: if (v != root && list.size() > 6) [v leave]; break;
    case 24:                                            // moves with all that is in it
        if (v != root) {
            HView *to = list[pick(list.size())];
            if ([to isWithin: v]) break;
            [v retain];
            [v leave];
            if (pick(2) && c) [c setConstant: number(0, 9)];
            [to add: v at: pick([to->subviews count] + 1)];
            if (determined && !v->translates) pin(v, to);
            [v release];
        }
        break;
    case 25: if (constraints.size() < 220) randomConstraint(list); break;
    case 26: if (constraints.size() < 220) randomConstraint(list); break;
    case 27: if (c && (!determined || [c priority] == NSLayoutPriorityRequired)) [holder([c firstItem], [c secondItem]) removeConstraint: c]; break;
    case 28: {
        HGuide *g = addGuide(v, false);
        if (determined) pin(g, v);
        break;
    }
    case 29:
        if ([v->guides count]) {
            HGuide *g = [[[v->guides lastObject] retain] autorelease];
            for (HView *each : list) for (NSLayoutConstraint *x in [NSArray arrayWithArray: each->constraints])
                if ([x firstItem] == g || [x secondItem] == g) [each removeConstraint: x];
            [v->guides removeLastObject];
            [v changed];
        }
        break;
    case 30:                                            // held by the view, not listed
        if (v != root) {
            NSLayoutConstraint *hidden = [NSLayoutConstraint constraintWithItem: v attribute: NSLayoutAttributeWidth relatedBy: NSLayoutRelationGreaterThanOrEqual
                    toItem: nil attribute: NSLayoutAttributeNotAnAttribute multiplier: 1 constant: number(0, 90)];
            [hidden setPriority: ownPriority()];
            for (NSLayoutConstraint *old in v->privateConstraints) [old _detachFromOwner: v];
            [v->privateConstraints removeAllObjects];
            if (pick(3)) { [v->privateConstraints addObject: hidden]; [hidden _attachToOwner: v]; }
            [v changed];
        }
        break;
    case 31: if (v != root && !determined) { v->alone = !v->alone; [v changed]; } break;
    case 32: [c _setTierWeight: pick(2) ? 1 : 0.5]; break;
    }
    if (pick(3) == 0)
        for (NSLayoutConstraint *x : constraints)
            if ([x isKindOfClass: [HConstraint class]] && [x isActive]) { ((HConstraint *)x)->own = number(-20, 60); silent = true; }
}

typedef std::map<kiwi::Variable, std::pair<id, int>> Names;
static Names names(Engine &engine) {
    Names result;
    for (auto &each : engine.nodes) {
        Node &n = each.second;
        kiwi::Variable all[] = {n.x, n.y, n.width, n.height};
        for (int i = 0; i < 4; i++) result[all[i]] = std::make_pair(each.first, i);
    }
    return result;
}

static bool rounded; // the width at which text wraps in a fit comes from the solver, with its rounding errors

static std::string text(const kiwi::Constraint &c, const Names &known) {
    std::vector<std::string> terms;
    char line[200];
    for (const kiwi::Term &t : c.expression().terms()) {
        auto found = known.find(t.variable());
        snprintf(line, sizeof line, " %p.%d*%a", found == known.end() ? nil : found->second.first, found == known.end() ? -1 : found->second.second, t.coefficient());
        terms.push_back(line);
    }
    std::sort(terms.begin(), terms.end());
    std::string result;
    for (const std::string &t : terms) result += t;
    snprintf(line, sizeof line, rounded ? " + %.4f op %d @%a" : " + %a op %d @%a", c.expression().constant(), (int)c.op(), c.strength());
    return result + line;
}

static std::vector<std::string> lists(Engine &engine) {
    std::vector<std::string> result;
    Names known = names(engine);
    char line[100];
    for (const kiwi::Constraint &c : engine.rootSize) result.push_back("root" + text(c, known));
    for (const Engine::Item &item : engine.required) {
        snprintf(line, sizeof line, "%p/%d/%p", item.key.owner, item.key.ordinal, item.source);
        result.push_back(line + text(item.constraint, known));
    }
    for (auto &tier : engine.optional)
        for (const Engine::Soft &item : tier.second) {
            snprintf(line, sizeof line, "%p/%d x%g", item.key.owner, item.key.ordinal, item.weight);
            result.push_back(line + text(item.constraint, known));
        }
    return result;
}

static std::map<id, std::vector<double>> solution(Engine &engine) {
    std::map<id, std::vector<double>> result;
    for (std::vector<Node *> *all : {&engine.traversal, &engine.guides})
        for (Node *n : *all) result[n->item] = {n->x.value(), n->y.value(), n->width.value(), n->height.value()};
    return result;
}

static std::string reads(Engine &engine) {
    std::string result;
    char line[400];
    for (Node *n : engine.traversal) {
        const ViewReads &r = n->reads;
        snprintf(line, sizeof line, "%p %d%d%d%d%d %d%d", n->item, r.intrinsic, r.insets, r.margins, r.firstBaseline, r.lastBaseline, r.keptX, r.keptY);
        result += line;
        if (r.intrinsic) {
            snprintf(line, sizeof line, " %g %g %g %g %g %g", r.intrinsicSize.width, r.intrinsicSize.height, r.hugging[0], r.hugging[1],
                     r.compression[0], r.compression[1]);
            result += line;
        }
        if (r.insets) { snprintf(line, sizeof line, " i%g %g %g %g", r.alignmentInsets.top, r.alignmentInsets.left, r.alignmentInsets.bottom, r.alignmentInsets.right); result += line; }
        if (r.margins) { snprintf(line, sizeof line, " m%g %g %g %g", r.layoutMargins.top, r.layoutMargins.left, r.layoutMargins.bottom, r.layoutMargins.right); result += line; }
        if (r.firstBaseline) { snprintf(line, sizeof line, " f%g", r.firstBaselineOffset); result += line; }
        if (r.lastBaseline) { snprintf(line, sizeof line, " l%g", r.lastBaselineOffset); result += line; }
        result += "\n";
    }
    return result;
}

// Whether the last solve of two fits wrapped text at the same widths. The two dimensions of the target have one priority, so
// where a constraint relates them the fit has more than one best size, and another one can wrap text differently.
static bool wrapsAlike(Engine &a, Engine &b) {
    for (auto &each : a.wrapWidths)
        if (std::fabs(each.second - b.wrapWidths[each.first]) > 1e-4) return false;
    return a.wrapWidths.size() == b.wrapWidths.size();
}

static int failures;
static uint64_t steps, skipped, solved, failed;

static void fail(const char *what, uint64_t seed, int step) {
    printf("FAIL %s (seed %llu, step %d)\n", what, (unsigned long long)seed, step);
    fflush(stdout);
    if (++failures > 10) _exit(1);
}

static void compareLists(const std::vector<std::string> &a, const std::vector<std::string> &b, const char *what, uint64_t seed, int step) {
    if (a != b) {
        fail(what, seed, step);
        for (size_t i = 0; i < std::max(a.size(), b.size()); i++)
            if (i >= a.size() || i >= b.size() || a[i] != b[i]) {
                printf("  %zu of %zu, %zu\n  kept:  %s\n  fresh: %s\n", i, a.size(), b.size(), i < a.size() ? a[i].c_str() : "-", i < b.size() ? b[i].c_str() : "-");
                break;
            }
    }
}

// Runs a pass of an engine that knows nothing, without setting a frame. False if it raises.
static bool readEverything(Engine &fresh, HView *root) {
    @try {
        return DarlingLayoutUnlessException([&] { fresh.layout((LayoutView)root, false); }, nullptr);
    } @catch (NSException *exception) {
    }
    return false;
}

static void layout(HView *root) {
    @try {
        DarlingLayoutSubtree(root);
    } @catch (NSException *exception) {
    }
}

static void run(uint64_t seed, int count) {
    NSAutoreleasePool *outer = [NSAutoreleasePool new];
    state = seed * 0x9e3779b97f4a7c15ull + 1;
    nextPriority = 100;
    determined = seed % 3 != 0;
    HView *root = newView();
    root->translates = YES;
    root->frame = NSMakeRect(0, 0, 500, 400);
    if (determined) root->ignoresOrigin = NO;
    for (int i = 0; i < 12; i++) { std::vector<HView *> list = allViews(root); addView(list[pick(list.size())]); }
    HView *elsewhere = [[HView new] autorelease];
    std::vector<std::string> after;
    bool hadLists = false, pinAgain = false;
    for (int step = 0; step < count; step++) {
        NSAutoreleasePool *pool = [NSAutoreleasePool new];
        silent = false;
        int changes = pick(10) == 0 ? pick(12) : pick(2) + (pick(8) != 0);
        for (int i = 0; i < changes; i++) change(root);
        if (pinAgain) pinAll(root);
        pinAgain = false;
        if (pick(150) == 0) {
            for (HView *v : allViews(root)) removeAll(v);
            pinAgain = determined;
        }
        // One that names a view that is not there makes the pass raise.
        NSLayoutConstraint *bad = nil;
        if (pick(60) == 0) {
            bad = [NSLayoutConstraint constraintWithItem: root attribute: NSLayoutAttributeWidth relatedBy: NSLayoutRelationEqual
                                                  toItem: elsewhere attribute: NSLayoutAttributeWidth multiplier: 1 constant: 0];
            [root addConstraint: bad];
        }
        if (pick(20) == 0) { hadLists = false; std::vector<HView *> list = allViews(root); layout(list[pick(list.size())]); }

        ++steps;
        if (!silent && !DarlingLayoutPassNeeded(root, DarlingLayoutKindLayout)) {
            ++skipped;
            Engine now(Engine::LayoutMode);
            if (hadLists && readEverything(now, root)) compareLists(after, lists(now), "a pass was not needed, but it has other constraints", seed, step);
        }

        Engine fresh(Engine::LayoutMode);
        bool ran = readEverything(fresh, root);
        std::string freshReads = reads(fresh);
        layout(root);
        Engine *kept = layoutEngines((LayoutView)root, true)->layout;
        if (ran != kept->trusted) fail(ran ? "raised" : "did not raise", seed, step);
        if (!ran) ++failed;
        if (ran && kept->listed.empty() != fresh.listed.empty()) fail("constraints listed", seed, step);
        if (ran && kept->listed.size()) {
            compareLists(lists(*kept), lists(fresh), "constraints of the layout", seed, step);
            if (reads(*kept) != freshReads) fail("what was read", seed, step);
            if (determined && !pinAgain) {
                std::map<id, std::vector<double>> a = solution(*kept), b = solution(fresh);
                ++solved;
                for (auto &each : b)
                    for (int i = 0; i < 4; i++)
                        if (std::fabs(a[each.first][i] - each.second[i]) > 1e-3) {
                            fail("solution", seed, step);
                            printf("  %p.%d kept %g fresh %g\n", each.first, i, a[each.first][i], each.second[i]);
                            goto next;
                        }
            next:;
            }
        }
        if (ran && pick(3) == 0) {
            Engine freshFit(Engine::FitMode);
            NSSize size = NSMakeSize(pick(600), pick(600)), a = size, b = NSZeroSize;
            a = DarlingLayoutPreferredSize(root, size);
            Engine *keptFit = layoutEngines((LayoutView)root, true)->fit;
            if (freshFit.fit((LayoutView)root, size, NSLayoutPriorityWindowSizeStayPut, true, &b) && wrapsAlike(*keptFit, freshFit)) {
                rounded = true;
                compareLists(lists(*keptFit), lists(freshFit), "constraints of the fit", seed, step);
                rounded = false;
                if (determined && !pinAgain && (std::fabs(a.width - b.width) > 1e-3 || std::fabs(a.height - b.height) > 1e-3))
                    { fail("fit", seed, step); printf("  kept %g x %g, fresh %g x %g\n", a.width, a.height, b.width, b.height); }
            }
        }
        if (bad) [root removeConstraint: bad];
        else if (!ran)                                      // a constraint names something in a view that is laid out alone
            for (HView *v : allViews(root)) if (v->alone) { v->alone = NO; [v changed]; }
        // What a pass would be given if nothing changes, for the next step.
        Engine again(Engine::LayoutMode);
        hadLists = ran && bad == nil && readEverything(again, root) && again.listed.size();
        if (hadLists) after = lists(again);
        DarlingLayoutSetLastGeneration(root, DarlingLayoutKindLayout, ran ? DarlingLayoutGeneration() : 0);
        [pool release];
    }
    [outer release];
}

int main(int argc, char **argv) {
    int runs = argc > 1 ? atoi(argv[1]) : 40, count = argc > 2 ? atoi(argv[2]) : 150, first = argc > 3 ? atoi(argv[3]) : 1;
    freopen("/dev/null", "w", stderr); // the conflicts the engine logs
    for (int i = 0; i < runs; i++) run(first + i, count);
    printf("%llu steps, %llu passes not needed, %llu solutions compared, %llu passes raised\n", (unsigned long long)steps,
           (unsigned long long)skipped, (unsigned long long)solved, (unsigned long long)failed);
    if (!failures) printf("PASS\n");
    return failures != 0;
}
