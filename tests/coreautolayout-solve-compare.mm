// Copyright (C) 2026 Lubos Dolezel
//
// Compare incremental and fresh engines under changes to a tree of stacks. The same program can
// record and check numeric results across builds. Usage is printed when no arguments are given.
// Build with coreautolayout-engine-host/build.sh TREE PROGRAM OUTPUT -O1 -g
// -fsanitize=address,undefined -fno-sanitize-recover=undefined.
#include <sstream>
#define private public
#include "DarlingLayout.mm"
#undef private
#include "views.h"
#include <cstdio>
#include <cstdlib>
#include <cstring>
#ifdef __GLIBC__
#if __GLIBC_PREREQ(2, 33)
#include <malloc.h>
#define HAS_MALLINFO2
#endif
#endif

class Random {
public:
    explicit Random(uint64_t seed) : state(seed * 0x9e3779b97f4a7c15ull + 1) {}
    unsigned operator()(unsigned n) {
        state ^= state << 13;
        state ^= state >> 7;
        state ^= state << 17;
        return (state >> 11) % n;
    }
private:
    uint64_t state;
};

@interface CompareView : HView {
@public
    BOOL hidden;
}
@end
@implementation CompareView
- (BOOL)isHidden { return hidden; }
@end

struct Stack {
    HView *box;
    HGuide *guide;
    std::vector<CompareView *> labels;
    std::vector<NSLayoutConstraint *> gaps, widths, pulls;
    NSLayoutConstraint *height, *alternative;
};

class Tree {
public:
    HView *root = [HView new];
    std::vector<Stack> stacks;

    explicit Tree(int count) {
        root->translates = root->flipped = YES;
        root->frame = NSMakeRect(0, 0, 500, 300);
        for (int i = 0; i < count; ++i) add(3);
        HView *box = stacks.front().box;
        link(root, root, NSLayoutAttributeWidth, NSLayoutRelationGreaterThanOrEqual,
             box, NSLayoutAttributeRight, 1, 4, 1000);
        link(root, root, NSLayoutAttributeHeight, NSLayoutRelationGreaterThanOrEqual,
             box, NSLayoutAttributeBottom, 1, 5, 1000);
        link(root, root, NSLayoutAttributeWidth, NSLayoutRelationLessThanOrEqual,
             box, NSLayoutAttributeHeight, 1, 900, 1000);
        link(root, root, NSLayoutAttributeHeight, NSLayoutRelationLessThanOrEqual,
             box, NSLayoutAttributeBottom, 1, 500, 1000);
    }
    ~Tree() { [root release]; }

    void add(int count) {
        Stack s{};
        s.box = [[HView new] autorelease];
        s.box->flipped = YES;
        [root add: s.box at: [root->subviews count]];
        link(root, s.box, NSLayoutAttributeLeft, NSLayoutRelationEqual, nil, NSLayoutAttributeNotAnAttribute, 1, 10, 1000);
        link(root, s.box, NSLayoutAttributeTop, NSLayoutRelationEqual, nil, NSLayoutAttributeNotAnAttribute, 1, 10, 1000);
        link(root, s.box, NSLayoutAttributeWidth, NSLayoutRelationEqual, nil, NSLayoutAttributeNotAnAttribute, 1, 96, 1000);
        s.height = link(root, s.box, NSLayoutAttributeHeight, NSLayoutRelationEqual, nil, NSLayoutAttributeNotAnAttribute, 1, 24, 1000);
        // Keep the conflict below the equality in the required insertion order.
        s.alternative = link(root, s.box, NSLayoutAttributeHeight, NSLayoutRelationGreaterThanOrEqual,
                             nil, NSLayoutAttributeNotAnAttribute, 1, 8, 999);

        s.guide = [[HGuide new] autorelease];
        s.guide->owner = s.box;
        [s.box->guides addObject: s.guide];
        [s.box changed];
        link(s.box, s.guide, NSLayoutAttributeLeft, NSLayoutRelationEqual, s.box, NSLayoutAttributeLeft, 1, 0, 1000);
        link(s.box, s.guide, NSLayoutAttributeTop, NSLayoutRelationEqual, s.box, NSLayoutAttributeTop, 1, 0, 1000);
        link(s.box, s.guide, NSLayoutAttributeWidth, NSLayoutRelationEqual, s.box, NSLayoutAttributeWidth, 1, 0, 1000);
        link(s.box, s.guide, NSLayoutAttributeHeight, NSLayoutRelationEqual, s.box, NSLayoutAttributeHeight, 1, 0, 1000);

        for (int i = 0; i < count; ++i) {
            CompareView *v = [[CompareView new] autorelease];
            v->flipped = YES;
            v->frame = NSMakeRect(0, 0, 16, 20);
            [s.box add: v at: [s.box->subviews count]];
            s.gaps.push_back(link(s.box, v, NSLayoutAttributeLeft, NSLayoutRelationEqual,
                i ? (id)s.labels.back() : s.guide, i ? NSLayoutAttributeRight : NSLayoutAttributeLeft, 1, 3, 1000));
            link(s.box, v, NSLayoutAttributeTop, NSLayoutRelationEqual, s.guide, NSLayoutAttributeTop, 1, 1, 1000);
            link(s.box, v, NSLayoutAttributeHeight, NSLayoutRelationEqual, s.guide, NSLayoutAttributeHeight, 0.5, 0, 1000);
            if (i % 3 == 0)
                s.widths.push_back(link(s.box, v, NSLayoutAttributeWidth, NSLayoutRelationEqual,
                                        v, NSLayoutAttributeHeight, 1.25, 4, 1000));
            else if (i % 3 == 1)
                s.widths.push_back(link(s.box, v, NSLayoutAttributeWidth, NSLayoutRelationEqual,
                                        s.labels.back(), NSLayoutAttributeWidth, 1, 0, 1000));
            else
                s.widths.push_back(link(s.box, v, NSLayoutAttributeWidth, NSLayoutRelationEqual,
                                        nil, NSLayoutAttributeNotAnAttribute, 1, 20, 600));
            s.pulls.push_back(i % 3 == 2 ? link(v, v, NSLayoutAttributeWidth, NSLayoutRelationEqual, nil,
                NSLayoutAttributeNotAnAttribute, 1, 24, 500) : nil);
            if (i % 3 == 2) v->intrinsic = NSMakeSize(-1, 14);
            s.labels.push_back(v);
        }
        stacks.push_back(std::move(s));
    }

    bool unique() const {
        for (const Stack &s : stacks)
            for (size_t i = 2; i < s.labels.size(); i += 3)
                if ([s.pulls[i] isActive] && [s.pulls[i] priority] == [s.widths[i] priority] &&
                    [s.pulls[i] _tierWeight] == [s.widths[i] _tierWeight] &&
                    [s.pulls[i] constant] != [s.widths[i] constant]) return false;
        return true;
    }

    void change(Random &random, int limit, bool endurance, int step) {
        Stack &s = stacks[random(stacks.size())];
        if (!endurance && step % 5 == 0) {
            [s.pulls[2] setPriority: 1 + step / 5 % 1000];
            return;
        }
        unsigned i = random(s.labels.size());
        CompareView *v = s.labels[i];
        switch (endurance ? random(2) : random(11)) {
        case 0: {
            double next = 1 + random(8) * 0.25;
            if (endurance && next == [s.gaps[i] constant]) next += 0.25;
            [s.gaps[i] setConstant: next];
            break;
        }
        case 1: {
            double next = 20 + random(40) * 0.5;
            if (endurance && next == [s.height constant]) next += 0.5;
            [s.height setConstant: next];
            break;
        }
        case 2:
            [s.widths[i] setConstant: i % 3 == 1 ? random(4) : 14 + random(22)];
            break;
        case 3:
            if (s.pulls[i]) [s.pulls[i] setPriority: random(3) ? 1 + random(1000) : 600];
            break;
        case 4:
            if (s.pulls[i]) [s.pulls[i] _setTierWeight: (1 + random(4)) * 0.5];
            break;
        case 5:
            if (s.pulls[i]) {
                // Inactive constraints need an owner outside the view's active list.
                [s.pulls[i] _detachFromOwner: v];
                if (random(2)) [s.pulls[i] _attachToOwner: v];
                [v changed];
            }
            break;
        case 6:
            v->hidden = !v->hidden;
            // A stack changes its spacing when an arranged view is hidden.
            [s.gaps[i] setConstant: v->hidden ? 0 : 3];
            [v changed];
            break;
        case 7:
            if (i % 3 == 2) {
                v->intrinsic.height = 9 + random(14);
                [v invalidate];
            }
            break;
        case 8: {
            NSRect frame = root->frame;
            frame.size.width = 300 + random(500);
            [root setFrame: frame];
            break;
        }
        case 9:
            if (stacks.size() == (size_t)limit && stacks.size() > 1) {
                [stacks.back().box leave];
                stacks.pop_back();
            } else if (stacks.size() < (size_t)limit) {
                add(3);
            }
            break;
        case 10:
            [s.alternative setConstant: random(2) ? 8 : 54];
            [s.alternative setPriority: random(3) ? 999 : 1000];
            break;
        }
    }

private:
    static NSLayoutConstraint *link(HView *holder, id a, NSLayoutAttribute first, NSLayoutRelation relation,
                                    id b, NSLayoutAttribute second, double multiplier, double c, float priority) {
        NSLayoutConstraint *constraint = [NSLayoutConstraint constraintWithItem: a attribute: first relatedBy: relation
            toItem: b attribute: second multiplier: multiplier constant: c];
        [constraint setPriority: priority];
        [holder addConstraint: constraint];
        return constraint;
    }
};

static void appendRect(std::vector<double> &values, NSRect r) {
    values.insert(values.end(), {r.origin.x, r.origin.y, r.size.width, r.size.height});
}

static std::vector<double> layout(Engine &engine, const Tree &tree) {
    engine.layout((LayoutView)tree.root);
    std::vector<double> values;
    for (const Stack &s : tree.stacks) {
        appendRect(values, s.box->frame);
        appendRect(values, s.guide->frame);
        for (HView *v : s.labels) appendRect(values, v->frame);
        // Record which constraint of this stack broke, without its address.
        values.push_back(engine.broken.count(Key{s.alternative, 0}));
    }
    return values;
}

static std::vector<double> fit(Engine &engine, const Tree &tree, int kind) {
    NSSize size;
    const NSSize targets[] = {NSZeroSize, NSMakeSize(10000, 10000), tree.root->frame.size};
    engine.fit((LayoutView)tree.root, targets[kind], kind == 2 ? NSLayoutPriorityWindowSizeStayPut
                                                              : NSLayoutPriorityFittingSizeCompression, false, &size);
    std::vector<double> values{size.width, size.height};
    for (const Stack &s : tree.stacks) {
        for (id item : { (id)s.box, (id)s.guide }) {
            const Node &n = engine.nodes.at(item);
            values.insert(values.end(), {n.x.value(), n.y.value(), n.width.value(), n.height.value()});
        }
        for (HView *v : s.labels) {
            const Node &n = engine.nodes.at(v);
            values.insert(values.end(), {n.x.value(), n.y.value(), n.width.value(), n.height.value()});
        }
        values.push_back(engine.broken.count(Key{s.alternative, 0}));
    }
    return values;
}

static bool compare(const std::vector<double> &a, const std::vector<double> &b, int step, const char *what) {
    if (a.size() != b.size()) return false;
    for (size_t i = 0; i < a.size(); ++i)
        if (!std::isfinite(a[i]) || !std::isfinite(b[i]) || std::fabs(a[i] - b[i]) > 1e-6) {
            printf("FAIL step %d %s value %zu %.17g != %.17g\n", step, what, i, a[i], b[i]);
            return false;
        }
    return true;
}

static bool trace(FILE *file, bool write, const std::vector<double> &values, int step) {
    if (!file) return true;
    if (write) return fwrite(values.data(), sizeof(double), values.size(), file) == values.size();
    std::vector<double> expected(values.size());
    return fread(expected.data(), sizeof(double), expected.size(), file) == expected.size() &&
           compare(values, expected, step, "reference");
}

static size_t liveBytes() {
#ifdef HAS_MALLINFO2
    const auto stats = mallinfo2();
    return stats.uordblks + stats.hblkhd;
#else
    return 0;
#endif
}

template <typename Vector>
static size_t vectorBytes(const Vector &vector) {
    return vector.capacity() * sizeof(typename Vector::value_type);
}

static size_t tableauBytes(const Engine &engine) {
    const auto &solver = engine.solver.m_impl;
    size_t bytes = vectorBytes(solver.m_cols) + vectorBytes(solver.m_rowById) +
                   vectorBytes(solver.m_rowTypeById) + vectorBytes(solver.m_infeasible_rows);
    for (const auto &column : solver.m_cols) bytes += vectorBytes(column);
    for (const auto *row : solver.m_rowById)
        if (row) bytes += sizeof(*row) + vectorBytes(row->cells());
    return bytes;
}

int main(int argc, char **argv) {
    if (argc != 5 && argc != 7) {
        printf("usage: %s steps seed max-stacks random|endurance [write|read trace]\n", argv[0]);
        return 2;
    }
    int steps = atoi(argv[1]), limit = atoi(argv[3]);
    unsigned long long seed = strtoull(argv[2], nullptr, 10);
    bool endurance = strcmp(argv[4], "endurance") == 0;
    bool write = argc == 7 && strcmp(argv[5], "write") == 0;
    if (steps < 1 || limit < 1 || limit > 74 || (!endurance && strcmp(argv[4], "random") != 0) ||
        (argc == 7 && !write && strcmp(argv[5], "read") != 0)) return 2;
    FILE *file = argc == 7 ? fopen(argv[6], write ? "wb" : "rb") : nullptr;
    if (argc == 7 && !file) { perror(argv[6]); return 2; }
    Random random(seed);
    NSAutoreleasePool *outer = [NSAutoreleasePool new];
    NSAutoreleasePool *setup = [NSAutoreleasePool new];
    Tree tree(limit >= 20 ? limit : std::max(1, limit - 1));
    [setup release];
    Engine kept(Engine::LayoutMode), keptFit(Engine::FitMode);
    int unique = 0, largest = 0;
    size_t before = 0, after = 0, tableauPeak = 0, processPeak = 0;
    for (int step = 0; step < steps; ++step) {
        NSAutoreleasePool *pool = [NSAutoreleasePool new];
        tree.change(random, limit, endurance, step);
        bool determined = tree.unique();
        unique += determined;
        largest = std::max(largest, 1 + 4 * (int)tree.stacks.size());

        if (!endurance && step % 2 == 0) {
            int kind = step / 2 % 3;
            Engine fresh(Engine::FitMode);
            auto actual = fit(keptFit, tree, kind);
            auto expected = fit(fresh, tree, kind);
            if ((determined && !compare(actual, expected, step, "incremental fit")) ||
                !trace(file, write, expected, step)) return 1;
        }
        {
            Engine fresh(Engine::LayoutMode);
            auto actual = layout(kept, tree);
            auto expected = layout(fresh, tree);
            if ((determined && !compare(actual, expected, step, "incremental layout")) ||
                !trace(file, write, expected, step)) return 1;
        }
        [pool release];
        if (endurance) {
            tableauPeak = std::max(tableauPeak, tableauBytes(kept));
            if ((step + 1) % 100 == 0) processPeak = std::max(processPeak, liveBytes());
            if (step == 999) before = liveBytes();
            if ((step + 1) % 5000 == 0) {
                printf("%d changes, last 5000 peak tableau bytes %zu, sampled live bytes %zu\n",
                       step + 1, tableauPeak, processPeak);
                tableauPeak = processPeak = 0;
            }
        }
    }
    if (endurance) after = liveBytes();
    if (file) {
        bool extra = !write && fgetc(file) != EOF;
        if (fclose(file) != 0 || extra) return 1;
    }
    [outer release];
    printf("PASS %d steps, %d unique, %d ambiguous, max %d views, seed %llu",
           steps, unique, steps - unique, largest, seed);
    if (endurance) printf(", live bytes after warmup %zu, final %zu", before, after);
    printf("\n");
}
