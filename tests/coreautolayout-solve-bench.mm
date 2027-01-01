// Copyright (C) 2026 Lubos Dolezel
//
// Host benchmark. See coreautolayout-solve-bench for usage.
#include "DarlingLayout.mm"
#include "views.h"
#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <time.h>
#ifdef __GLIBC__
#if __GLIBC_PREREQ(2, 33)
#include <malloc.h>
#define HAS_MALLINFO2
#endif
#endif

using Clock = std::chrono::steady_clock;

static double cpuMilliseconds() {
    timespec t;
    clock_gettime(CLOCK_THREAD_CPUTIME_ID, &t);
    return t.tv_sec * 1000.0 + t.tv_nsec / 1000000.0;
}

struct Window {
    HView *root = [HView new];
    std::vector<HView *> labels;
    std::vector<NSLayoutConstraint *> gaps, widths;

    explicit Window(int size) {
        root->flipped = root->translates = YES;
        root->frame = NSMakeRect(0, 0, 1300, 800);
        for (int i = 0; i < size - 1; ++i) addLabel(i, size - 1);
    }

    ~Window() { [root release]; }

    NSLayoutConstraint *link(HView *a, NSLayoutAttribute first, NSLayoutRelation relation,
                             HView *b, NSLayoutAttribute second, double constant, float priority) {
        NSLayoutConstraint *c = [NSLayoutConstraint constraintWithItem: a attribute: first relatedBy: relation
            toItem: b attribute: second multiplier: 1 constant: constant];
        [c setPriority: priority];
        [root addConstraint: c];
        return c;
    }

    HView *label(int i) {
        HView *v = [[HView new] autorelease];
        v->flipped = YES;
        v->frame = NSMakeRect(0, i / 12 * 20, 32, 14);
        v->intrinsic = NSMakeSize(25 + i % 23, 12 + i % 4);
        [root add: v at: [root->subviews count]];
        return v;
    }

    void addLabel(int i, int total) {
        HView *v = label(i);
        bool head = i % 12 == 0;
        gaps.push_back(link(v, NSLayoutAttributeLeft, NSLayoutRelationEqual, head ? root : labels.back(),
                            head ? NSLayoutAttributeLeft : NSLayoutAttributeRight, 4, 1000));
        labels.push_back(v);
        if (i % 3 == 0)
            widths.push_back(link(v, NSLayoutAttributeWidth, NSLayoutRelationGreaterThanOrEqual, nil,
                                  NSLayoutAttributeNotAnAttribute, 30, 600));
        if (i % 12 == 11 || i + 1 == total)
            link(v, NSLayoutAttributeRight, NSLayoutRelationLessThanOrEqual, root, NSLayoutAttributeRight, -8, 1000);
        else if (i % 4 == 1 && i != 1)
            link(v, NSLayoutAttributeTop, NSLayoutRelationEqual, head ? root : labels[i - i % 12],
                 NSLayoutAttributeTop, 0, 1000);
    }

    std::vector<HView *> extra(int offset) {
        std::vector<HView *> result;
        for (int i = 0; i < 100; ++i) {
            HView *v = label(i + offset);
            link(v, NSLayoutAttributeLeft, NSLayoutRelationEqual, i % 10 == 0 ? root : result.back(),
                 i % 10 == 0 ? NSLayoutAttributeLeft : NSLayoutAttributeRight, 4, 1000);
            result.push_back(v);
        }
        return result;
    }
};

static void pass(Engine &engine, HView *root, bool fit, bool windowSize) {
    if (fit) {
        NSSize size;
        engine.fit((LayoutView)root, windowSize ? root->frame.size : NSZeroSize,
                   windowSize ? NSLayoutPriorityWindowSizeStayPut : NSLayoutPriorityFittingSizeCompression, false, &size);
    } else {
        engine.layout((LayoutView)root);
    }
}

static size_t liveBytes() {
#ifdef HAS_MALLINFO2
    const auto stats = mallinfo2();
    return stats.uordblks + stats.hblkhd;
#else
    return 0;
#endif
}

static void report(int size, unsigned long constraints, const char *mode, const char *change,
                   std::vector<double> &times, std::vector<double> &cpuTimes, double bytes, bool raw) {
    size_t samples = times.size();
    if (raw)
        for (size_t i = 0; i < samples; ++i)
            printf("sample %s %.6f %.6f\n", change, times[i], cpuTimes[i]);
    std::sort(times.begin(), times.end());
    std::sort(cpuTimes.begin(), cpuTimes.end());
    printf("%d %lu %s %s %zu median=%.4f ms p90=%.4f ms cpu-median=%.4f ms cpu-p90=%.4f ms engine=%.1f B/view\n",
           size, constraints, mode, change, samples, times[(samples - 1) / 2], times[(9 * samples - 1) / 10],
           cpuTimes[(samples - 1) / 2], cpuTimes[(9 * samples - 1) / 10], bytes);
}

int main(int argc, char **argv) {
    const char *cases[] = {"required", "optional", "intrinsic", "resize", "first", "add", "remove", "churn"};
    if (argc != 5 && argc != 6) {
        fprintf(stderr, "usage: %s views layout|fit|window required|optional|intrinsic|resize|first|add|remove|churn samples [offset]\n", argv[0]);
        return 2;
    }
    int size = atoi(argv[1]), samples = atoi(argv[4]), offset = argc == 6 ? atoi(argv[5]) : 0;
    bool windowSize = strcmp(argv[2], "window") == 0;
    bool fit = windowSize || strcmp(argv[2], "fit") == 0;
    int which = std::find_if(cases, cases + 8, [&](const char *name) { return strcmp(name, argv[3]) == 0; }) - cases;
    if (size < 12 || samples < 1 || offset < 0 || which == 8 || (!fit && strcmp(argv[2], "layout") != 0)) return 2;
    NSAutoreleasePool *outer = [NSAutoreleasePool new];
    NSAutoreleasePool *setup = [NSAutoreleasePool new];
    Window window(size);
    unsigned long constraints = [window.root->constraints count];
    [setup release];

    std::vector<double> times, cpuTimes, removalTimes, removalCPU;
    times.reserve(samples);
    cpuTimes.reserve(samples);
    size_t before = liveBytes();
    std::unique_ptr<Engine> engine(new Engine(fit ? Engine::FitMode : Engine::LayoutMode));
    setup = [NSAutoreleasePool new];
    pass(*engine, window.root, fit, windowSize);
    [setup release];
    size_t after = liveBytes();
    for (int sample = 0; sample < samples; ++sample) {
        int i = sample + offset;
        NSAutoreleasePool *pool = [NSAutoreleasePool new];
        HView *view = window.labels[(size_t)i * 101 % window.labels.size()];
        std::vector<HView *> extra;
        if (which == 0) {
            NSLayoutConstraint *c = window.gaps[(size_t)i * 101 % window.gaps.size()];
            [c setConstant: [c constant] == 4 ? 5 : 4];
        } else if (which == 1) {
            NSLayoutConstraint *c = window.widths[(size_t)i * 101 % window.widths.size()];
            [c setConstant: [c constant] == 30 ? 31 : 30];
        } else if (which == 2) {
            view->intrinsic.width += 1;
            [view invalidate];
        } else if (which == 3) {
            NSRect frame = window.root->frame;
            frame.size.width += i % 2 ? -1 : 1;
            [window.root setFrame: frame];
        } else if (which == 4) {
            NSLayoutConstraint *c = window.gaps[(size_t)i * 101 % window.gaps.size()];
            [c setConstant: [c constant] == 4 ? 5 : 4];
            if (!fit)
                for (size_t j = 0; j < window.labels.size(); ++j)
                    window.labels[j]->frame = NSMakeRect(0, j / 12 * 20, 32, 14);
            engine.reset(new Engine(fit ? Engine::FitMode : Engine::LayoutMode));
        } else if (which == 5 || which == 7) {
            extra = window.extra(i);
        } else if (which == 6) {
            extra = window.extra(i);
            pass(*engine, window.root, fit, windowSize);
            for (HView *v : extra) [v leave];
        }

        double cpuStart = cpuMilliseconds();
        auto start = Clock::now();
        pass(*engine, window.root, fit, windowSize);
        auto end = Clock::now();
        cpuTimes.push_back(cpuMilliseconds() - cpuStart);
        times.push_back(std::chrono::duration<double, std::milli>(end - start).count());
        if (which == 5 || which == 7) {
            for (HView *v : extra) [v leave];
            cpuStart = cpuMilliseconds();
            start = Clock::now();
            pass(*engine, window.root, fit, windowSize);
            end = Clock::now();
            if (which == 7) {
                removalCPU.push_back(cpuMilliseconds() - cpuStart);
                removalTimes.push_back(std::chrono::duration<double, std::milli>(end - start).count());
            }
        }
        [pool release];
    }

    double bytes = after > before ? (double)(after - before) / size : 0;
    report(size, constraints, argv[2], which == 7 ? "add" : argv[3], times, cpuTimes, bytes, argc == 6);
    if (which == 7)
        report(size, constraints, argv[2], "remove", removalTimes, removalCPU, bytes, argc == 6);
    [outer release];
}
