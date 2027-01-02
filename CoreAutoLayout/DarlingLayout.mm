#import "DarlingLayoutEngine.h"
#import "DarlingLayoutItem.h"
#import <AppKit/NSLayoutConstraint.h>
#import "NSLayoutConstraintInternal.h"
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#include "third_party/kiwi/kiwi.h"
#include "DarlingLayoutDiagnostics.h"
#include "DarlingLayoutCatch.h"
#include <map>
#include <set>
#include <vector>
#include <cmath>
#include <algorithm>

// The view and layout guide classes are those of AppKit and UIKitCore; the engine reaches
// them through the selectors of DarlingLayoutItem.h only.
typedef id<DarlingLayoutView> LayoutView;
typedef id<DarlingLayoutGuideItem> LayoutGuide;

// The autoresizing bits are those of NSAutoresizingMaskOptions and UIViewAutoresizing alike.
enum {
    FlexibleMinX = 1, FlexibleWidth = 2, FlexibleMaxX = 4,
    FlexibleMinY = 8, FlexibleHeight = 16, FlexibleMaxY = 32,
};
// NSViewNoIntrinsicMetric and UIViewNoIntrinsicMetric.
static const double noIntrinsicMetric = -1;

static uint64_t layoutGeneration = 1;
// The generation of the latest change that was not only an invalidated intrinsic size: a pass that began
// before it has to be made again.
static uint64_t structuralGeneration = 1;
// The same for the window fits, of the changes that are in every window's view tree (DarlingLayoutInputsChanged). The
// changes in one window are kept with its content view (windowFitStructural). A change of the frame of a view the
// solver sizes is in neither.
static uint64_t fitStructuralGeneration = 1;
// Counts the changes of what an engine keeps of the views it read (DarlingLayoutNextStamp). It is no generation: it tells a
// pass what to read again, not whether one is needed.
static uint64_t lastStamp = 1;
// The stamp of the latest change that names no view: every view is read again after it.
static uint64_t everythingStamp = 1;
static LayoutView viewBeingPlaced;

static void advance(uint64_t *marker, uint64_t generation) {
    uint64_t seen = __atomic_load_n(marker, __ATOMIC_RELAXED);
    while (seen < generation &&
           !__atomic_compare_exchange_n(marker, &seen, generation, false, __ATOMIC_RELAXED, __ATOMIC_RELAXED))
        ;
}

uint64_t DarlingLayoutNextStamp(void) {
    return __atomic_add_fetch(&lastStamp, 1, __ATOMIC_RELAXED);
}

void DarlingLayoutViewInputsChanged(void) {
    uint64_t generation = __atomic_add_fetch(&layoutGeneration, 1, __ATOMIC_RELAXED);
    advance(&structuralGeneration, generation);
    advance(&fitStructuralGeneration, generation);
}

void DarlingLayoutInputsChanged(void) {
    advance(&everythingStamp, DarlingLayoutNextStamp());
    DarlingLayoutViewInputsChanged();
}

uint64_t DarlingLayoutFrameChanged(void) {
    return __atomic_add_fetch(&layoutGeneration, 1, __ATOMIC_RELAXED);
}

uint64_t DarlingLayoutIntrinsicSizeInvalidated(void) {
    return __atomic_add_fetch(&layoutGeneration, 1, __ATOMIC_RELAXED);
}

uint64_t DarlingLayoutGeneration(void) {
    return __atomic_load_n(&layoutGeneration, __ATOMIC_RELAXED);
}

BOOL DarlingLayoutIsPlacing(id item) {
    LayoutView view = (LayoutView)item;
    return viewBeingPlaced != nil && view != nil && (view == viewBeingPlaced || [view _layoutIsDescendantOf:viewBeingPlaced]);
}

namespace {
// What a pass read from a view besides its frame and constraints, each only if the pass used it. A view whose
// intrinsic size was invalidated has the solver give the same result when it still answers the same.
bool sameInsets(const NSEdgeInsets &a, const NSEdgeInsets &b) {
    return a.top == b.top && a.left == b.left && a.bottom == b.bottom && a.right == b.right;
}

struct ViewReads {
    bool intrinsic = false, insets = false, margins = false, firstBaseline = false, lastBaseline = false;
    NSEdgeInsets layoutMargins = NSEdgeInsetsMake(0, 0, 0, 0);
    NSSize intrinsicSize = NSZeroSize;
    NSEdgeInsets alignmentInsets = NSEdgeInsetsMake(0, 0, 0, 0);
    CGFloat firstBaselineOffset = 0, lastBaselineOffset = 0;
    // The hugging and compression resistance priorities, by orientation, that came with the intrinsic size.
    NSLayoutPriority hugging[2] = {0, 0}, compression[2] = {0, 0};
    // The frame the layout pass left a view it sizes, and whether its origin was not solved but kept from the frame the view
    // had (no constraint mentions it): a later move of a kept origin is no input of the next pass.
    bool placed = false;
    NSRect applied = NSZeroRect;
    bool keptX = false, keptY = false;
};

NSRect placedFrame(LayoutView view) {
    return [view respondsToSelector:@selector(_layoutPlacedFrame)] ? [view _layoutPlacedFrame] : [view frame];
}

void placeAt(LayoutView view, NSRect frame) {
    if ([view respondsToSelector:@selector(_layoutPlaceAt:)])
        [view _layoutPlaceAt:frame];
    else
        [view setFrame:frame];
}

// QUIRK: a frame enters the layout with each of its numbers no further from zero than this; the view keeps the frame it was
// given. Larger ones, such as a width of FLT_MAX for text on one line, would leave the solver no digits for the other views.
// Not documented. Evidence: black-box observation on macOS 26.7.3 (tier 2). Test: tests/appkit-layout-huge-sizes.m
const double frameLimit = 2777777;

double limited(double value, double limit) {
    return std::min(std::max(value, -limit), limit);
}

NSRect frameForLayout(LayoutView view) {
    NSRect frame = placedFrame(view);
    return NSMakeRect(limited(frame.origin.x, frameLimit), limited(frame.origin.y, frameLimit),
                      limited(frame.size.width, frameLimit), limited(frame.size.height, frameLimit));
}

// Identifies a constraint from one pass to the next: the NSLayoutConstraint it stands
// for, or the item a generated constraint (frame, autoresizing, size floor) belongs to and its
// place among that item's generated constraints.
struct Key {
    void *owner;
    int ordinal;
    bool operator<(const Key &other) const {
        return owner != other.owner ? owner < other.owner : ordinal < other.ordinal;
    }
};

// kiwi reduces expressions to one term per variable, ordered by variable, so equal constraints
// have equal term lists.
bool sameConstraint(const kiwi::Constraint &a, const kiwi::Constraint &b) {
    if (a == b) // one object
        return true;
    if (a.op() != b.op() || a.strength() != b.strength())
        return false;
    const kiwi::Expression &first = a.expression(), &second = b.expression();
    if (first.constant() != second.constant() || first.terms().size() != second.terms().size())
        return false;
    for (size_t i = 0; i < first.terms().size(); ++i) {
        const kiwi::Term &one = first.terms()[i], &other = second.terms()[i];
        if (!one.variable().equals(other.variable()) || one.coefficient() != other.coefficient())
            return false;
    }
    return true;
}

// Whether two constraints have the same variables with the same coefficients, whatever their constants.
bool sameTerms(const kiwi::Constraint &a, const kiwi::Constraint &b) {
    const std::vector<kiwi::Term> &first = a.expression().terms(), &second = b.expression().terms();
    if (a == b)
        return true;
    if (first.size() != second.size())
        return false;
    for (size_t i = 0; i < first.size(); ++i)
        if (!first[i].variable().equals(second[i].variable()) || first[i].coefficient() != second[i].coefficient())
            return false;
    return true;
}

// Whether an optional constraint is met by the solver's current values.
bool satisfied(const kiwi::Constraint &constraint) {
    double residual = constraint.expression().value();
    return kiwi::impl::nearZero(residual) ||
        (constraint.op() == kiwi::OP_LE && residual < 0) ||
        (constraint.op() == kiwi::OP_GE && residual > 0);
}

// What the attributes of an item are made from besides its variables.
enum { ReadsInsets = 1, ReadsMargins = 2, ReadsFirstBaseline = 4, ReadsLastBaseline = 8 };

// A constraint an item stands for by itself (its frame, autoresizing mask, size floor or intrinsic size).
struct Generated { int ordinal; kiwi::Constraint constraint; };

// The most numbers that decide the generated constraints of an item.
enum { GeneratedInputs = 12, KeptInputs = 4 };

// A view or layout guide of the subtree: a rectangle in the solver's coordinates, and what the engine read from the item.
// It is kept from one pass to the next.
struct Node {
    kiwi::Variable x, y, width, height;
    id item = nil;
    bool isGuide = false;
    ViewReads reads;
    // The node of the superview, or of the view that owns the guide.
    Node *parent = nullptr;
    // The latest walk through the subtree that met the item. One that the last walk did not meet has left the subtree.
    uint64_t walk = 0;
    // The latest pass in which something its attributes are made from was another than before.
    uint64_t changed = 0;
    // The attribute inputs that are what the item answers now (Reads...).
    unsigned current = 0;

    // Read when the view tells of a change (DarlingLayoutItem.h).
    bool translates = false, flipped = false, rightToLeft = false, alone = false, ignoresOrigin = false, hasFloor = true;
    // Whether the intrinsic size is to be read, and the size the view had when it was read last.
    bool intrinsicStale = true;
    NSSize sizeWhenRead = NSZeroSize;
    // What its class answers to.
    bool hasMargins = false, hasStandIns = false, hasWidthSize = false, asksSize = false;
    std::vector<id> children;
    std::vector<LayoutGuide > guides;
    std::vector<NSLayoutConstraint *> constraints;

    // The constraints made for the item, and what they were made from.
    int kind = 0;
    double inputs[GeneratedInputs];
    std::vector<Generated> generated;

    // Which origins and sizes that nothing decides are kept (keepUndetermined), and the constraints for that.
    bool keepX = false, keepY = false, keepWidth = false, keepHeight = false, selfContainedX = false, selfContainedY = false;
    double keptInputs[KeptInputs];
    std::vector<Generated> kept;
};

// One end of a constraint: an attribute of an item.
struct Side {
    Node *node;
    unsigned reads;     // what the node was asked for it (Reads...)
};

// A layout constraint in the solver's terms.
struct Built {
    NSLayoutConstraint *source;
    uint64_t revision;
    uint64_t pass;      // in which it was made
    bool active;
    // Whether something it is made from may change without a word.
    bool askedEachPass;
    // An equality at the required priority about nothing but the root's own width or height.
    bool sizesRootWidth, sizesRootHeight;
    // The direction of the view that holds the constraint, which its leading and trailing were resolved with.
    bool rightToLeft;
    int sideCount;
    Side sides[4];
    double weight;
    kiwi::Constraint constraint;
};

// A constraint solver for one view's subtree that is kept from one pass to the next, with the constraints it was given.
//
// A pass reads again only what may have changed, and gives the solver the constraints it would get if everything were read:
//  - a view that tells of a change (DarlingLayoutItem.h) has its lists, its flags and its intrinsic size read; the subtree is
//    walked only when a view in it did;
//  - an NSLayoutConstraint is made again when its revision is another one, or something its two ends are made from;
//  - what a view may change without telling is asked by each pass and compared: the frame and mask of a view that translates
//    its autoresizing mask, the bounds around it, the frame of a view that nothing places, alignment insets, the margins and
//    baselines that constraints use, and the size of text that wraps.
// A constraint that comes out the same stays the same object, so that comparing it costs nothing. When none changed the
// solver isn't touched. Test: tests/coreautolayout-engine-host.sh
//
// Optional constraints are met by priority: a lower priority never at the expense of a higher
// one, so each priority is solved after the one above it, with that one fixed at what it reached.
// The solver keeps those fixes, one set per priority. A pass whose required constraints and root
// size are those of the last rebuild keeps the priorities from the top down to the first one whose
// constraints changed, and solves only the ones below; a pass that changed none of them does not
// touch the solver. A constant edit can keep the solved tiers if their residuals can be
// preserved by translating the solution. Other required changes solve all tiers again.
//
// Where a priority has no unique optimum (an ambiguous layout, or constraints of one priority that
// contradict each other), the kept fixes can pick another result than a rebuild would, at that
// priority and so at the ones below it, so such a layout may depend on the order of the changes that
// led to it. Where every priority has a unique optimum the result is the same as a rebuild's.
//
// The vertical axis runs downwards from the root's top edge whatever the root's flippedness,
// so that a change of the root's height leaves the constraints of its subtree as they are.
class Engine {
public:
    enum Mode { LayoutMode, FitMode };

    explicit Engine(Mode mode) : mode(mode) {}

    bool busy = false;

    // Solves with the root held at its bounds and sets the frames of the views laid out with
    // constraints, and of layout guides.
    // Without setFrames the result is only there to be asked for with solvedSize.
    void layout(LayoutView view, bool setFrames = true) {
        Pass pass(*this, view);
        if (listed.empty()) { pass.done = true; return; }
        solve();
        if (setFrames)
            applyResults();
        pass.done = true;
    }

    static std::vector<kiwi::Expression> placementCoordinates(const Node &node) {
        const Node *parent = node.parent;
        kiwi::Expression x{kiwi::Term(node.x)}, y{kiwi::Term(node.y)};
        if (parent) {
            x = node.x - parent->x;
            y = parent->flipped ? node.y - parent->y : parent->y + parent->height - node.y - node.height;
        }
        return {x, kiwi::Term(node.width), y, kiwi::Term(node.height)};
    }

    static std::vector<double> displayedCoordinates(const Node &node) {
        NSRect frame = placedFrame((LayoutView)node.item);
        const Node &parent = *node.parent;
        NSPoint offset = parent.ignoresOrigin ? NSZeroPoint : [(LayoutView)parent.item bounds].origin;
        return {frame.origin.x - offset.x, frame.size.width, frame.origin.y - offset.y, frame.size.height};
    }

    bool diagnose(LayoutView view, id item, NSLayoutAnchor *anchor, NSInteger axis,
                  NSMutableArray *affecting, bool exercise) {
        using namespace DarlingLayoutDiagnostics;
        Pass pass(*this, view);
        if (listed.empty())
            return false;
        auto found = nodes.find(item);
        if (found == nodes.end())
            return false;
        Node &node = found->second;
        std::vector<kiwi::Expression> coordinates;
        if (anchor) {
            Built query = {};
            // An anchor alone names no holder. What places the item is held by the view it is in, whose direction
            // then says which edges are leading and trailing.
            bool rtl = node.parent ? node.parent->rightToLeft : node.rightToLeft;
            if ([anchor _distanceStart]) {
                if (!nodes.count([[anchor _distanceStart] item]) || !nodes.count([[anchor _distanceEnd] item]))
                    return false;
                coordinates.push_back(distance(anchor, rtl, query));
            } else {
                if ([anchor attribute] == NSLayoutAttributeNotAnAttribute)
                    return false;
                coordinates.push_back(attribute(item, [anchor attribute], rtl, query));
            }
        } else {
            coordinates = placementCoordinates(node);
            if (axis == 0)
                coordinates.resize(2);
            else if (axis == 1)
                coordinates.erase(coordinates.begin(), coordinates.begin() + 2);
        }

        // Build a fresh model, removing the frame stays that only choose a
        // result for an otherwise undetermined origin or size.
        generate();
        buildConstraints();
        sizeRoot();
        std::vector<Source> sources;
        std::map<double, std::vector<Preference>, std::greater<double>> priorities;
        auto collect = [&](const kiwi::Constraint &constraint, NSLayoutConstraint *object, double weight) {
            if (constraint.strength() < kiwi::strength::required)
                priorities[constraint.strength()].push_back(Preference{constraint, weight});
            else if (!DarlingLayoutUnlessUnsatisfiable([&] { solver.addConstraint(constraint); }))
                return;
            if (affecting)
                sources.push_back(Source{constraint, object});
        };
        for (const auto &constraint : rootSize)
            collect(constraint, nil, 1.0);
        for (const auto *items : {&traversal, &guides})
            for (const Node *each : *items)
                for (const Generated &one : each->generated)
                    collect(one.constraint, nil, 1.0);
        for (const Built &each : built)
            if (each.active)
                collect(each.constraint, each.source, each.weight);
        for (const auto &priority : priorities)
            preserveOptimum(solver, priority.second);

        if (affecting) {
            for (const void *constraint : determiningSources(solver, sources, coordinates))
                [affecting addObject:(id)constraint];
            return false;
        }

        if (!exercise)
            return moveAlongFace(solver, coordinates);
        if (node.parent == nullptr)
            return false;
        const auto displayed = displayedCoordinates(node);
        if (!moveAlongFace(solver, coordinates, &displayed))
            return false;
        // Keep the rest of the hierarchy near its existing frames, on the
        // same optimum face and with the chosen coordinate fixed.
        for (const Node *each : traversal) {
            if (each->parent == nullptr || each->translates)
                continue;
            const auto expressions = placementCoordinates(*each);
            const auto frames = displayedCoordinates(*each);
            for (size_t i = 0; i < expressions.size(); ++i)
                solver.addConstraint((expressions[i] == frames[i]) | 1.0);
        }
        solver.updateVariables();
        applyResults();
        return true;
    }

    // The size the last layout solve gave the view. False if that solve did not size it.
    bool solvedSize(LayoutView view, NSSize *size) const {
        auto found = nodes.find(view);
        if (busy || !solved || found == nodes.end())
            return false;
        *size = NSMakeSize(found->second.width.value(), found->second.height.value());
        return true;
    }

    // The root's size when it is pulled towards target at the given priority instead of being
    // held at its bounds. No view is changed. Returns false when the subtree has no constraints
    // and onlyWithConstraints is set. A frame's width may be from an arrangement of an older text, so text wraps
    // at widths solved here: those of this target or, with wrapAtRootSize, of the root kept near its own size.
    // With wrapAtFrameWidths it wraps at the frames' widths, as the layout pass does.
    bool fit(LayoutView view, NSSize target, double priority, bool onlyWithConstraints, NSSize *result,
             double verticalPriority = 0, bool wrapAtRootSize = false, bool wrapAtFrameWidths = false) {
        atFrameWidths = wrapAtFrameWidths;
        wrapWidths.clear();
        NSSize own = [view bounds].size;
        bool atRootSize = wrapAtRootSize && own.width > 0, settled = atFrameWidths;
        // Unwrapped first, then again while the widths change what is wrapped, at most as often as layout passes.
        for (int solves = 1;; ++solves) {
            Pass pass(*this, view);
            if (onlyWithConstraints && listed.empty()) { pass.done = true; return false; }
            atRootSize = atRootSize && hasWrappingViews();
            this->target = atRootSize ? own : target;
            targetPriority = atRootSize ? (double)NSLayoutPriorityWindowSizeStayPut : priority;
            verticalTargetPriority = atRootSize || verticalPriority <= 0 ? targetPriority : verticalPriority;
            solve();
            pass.done = true;
            if (!settled && wrapAtSolvedWidths() && solves < 10)
                continue;
            if (atRootSize) {
                atRootSize = false;
                settled = true;
                continue;
            }
            Node &g = *traversal.front();
            *result = NSMakeSize(g.width.value(), g.height.value());
            return true;
        }
    }

    const DarlingLayoutSolveCounts &solveCounts() const { return counts; }

    // -fittingSize runs on the same engine as the window fit, without recording the generation it read at.
    void forgetReads() { intrinsicSizesKnown = false; }

    // Whether the views of the subtree whose intrinsic size was invalidated after generation `since` still answer
    // what the last pass read from them (a view that pass read nothing from is no input of it).
    bool intrinsicSizesUnchanged(LayoutView view, uint64_t since) {
        return intrinsicSizesKnown && !busy && unchangedSince(view, view, since);
    }

    enum Answer { Unseen, Same, Changed };
    // What the view's intrinsic size and the other things the last pass read from it are now, against what the pass
    // read. Unseen when the pass read no intrinsic size from it (the root of a pass, a view whose size nothing asks
    // for). Changed when it answers another thing, and also while a pass is running or when the last one did not run
    // to its end: nothing is known then.
    Answer answerOf(LayoutView view) {
        auto found = nodes.find(view);
        if (found == nodes.end())
            return Unseen;
        if (!intrinsicSizesKnown || busy)
            return Changed;
        if (!found->second.reads.intrinsic)
            return Unseen;
        return readsUnchanged(view, found->second.reads) ? Same : Changed;
    }

private:
    Mode mode;
    // The widths a fit wraps text at, for the views it solved narrower than their text.
    std::map<id, CGFloat> wrapWidths;
    bool atFrameWidths = false;
    kiwi::Solver solver;
    // The views and layout guides of the subtree, each a rectangle in the solver's coordinates.
    std::map<id, Node> nodes;
    // The optional constraints of one priority, and what the solver holds for them once they are solved:
    // satisfied ones as required constraints, unsatisfied ones as equalities at the residual they were left with.
    // The weight scales the constraint's error against the others of its priority (NSLayoutConstraint -_tierWeight).
    struct Soft { Key key; kiwi::Constraint constraint; double weight; };
    struct Tier { double priority; std::vector<Soft> items; std::vector<kiwi::Constraint> frozen; };
    // The solved priorities, highest first, on top of the current required constraints.
    std::vector<Tier> tiers;
    bool solved = false;
    DarlingLayoutSolveCounts counts = {0, 0, 0, 0};
    // Whether the reads in the nodes are those of the last pass, which ran to its end.
    bool intrinsicSizesKnown = false;
    // The required constraints the last full rebuild had to break, and all the required constraints
    // it was given. While a pass is given the same ones the broken ones stay out of the solver and
    // the solver is kept, as a required constraint that conflicts is broken once, not again each
    // time the layout runs.
    std::map<Key, kiwi::Constraint> broken, scratchRequired;
    NSSize scratchRootSize = NSZeroSize; // the root's size then: a constraint that conflicted with it may not now
    std::vector<kiwi::Constraint> scratchRootSizeConstraints;
    // kiwi::Solver::removeConstraint retains removed variables in m_vars until solver.reset().
    size_t deadGeometryCount = 0;

    // Per pass.
    LayoutView root = nil;
    // What the pass uses. Application code that it calls may remove some of it.
    NSArray *held = nil;
    NSSize target = NSZeroSize;
    double targetPriority = 0, verticalTargetPriority = 0;
    int generatedOrdinal = 0;
    std::vector<Generated> fresh;
    bool walked = false;
    // What was found since the solver was last brought up to date: that a constraint was made, added or removed, that this was a
    // required one, and that one has other variables or coefficients than before, or the subtree another shape.
    bool listsStale = false, requiredStale = false, shapeStale = false;

    // Kept from the last pass, unless that one did not run to its end.
    bool trusted = false;
    // The stamp when the last pass began to read, and the numbers of that pass and of the last walk.
    uint64_t readStamp = 0, passNumber = 0, walkNumber = 0;
    // The views in the order of the walk, where the subtree of each ends in it, and the guides.
    std::vector<Node *> traversal, guides;
    std::vector<int> subtreeEnd;
    // The views that translate their mask, and those that keep an origin or size.
    std::vector<Node *> translating, keeping;
    std::vector<NSLayoutConstraint *> listed;
    // The view holding each constraint (-constraints or -_layoutEngineConstraints): its direction resolves the
    // constraint's leading and trailing (X67 x67-out:29).
    std::map<id, Node *> holder;
    std::vector<Built> built;
    // The constraints of the solver, in order.
    struct Item { Key key; kiwi::Constraint constraint; NSLayoutConstraint *source; };
    std::vector<Item> required;
    std::vector<kiwi::Constraint> rootSize;
    double rootSizeInputs[4];
    std::map<double, std::vector<Soft>, std::greater<double>> optional;
    kiwi::Constraint fitTarget[2];

    // Sets up and tears down one pass. A pass that ends with an exception leaves the solver in an
    // unknown state, so it is made again from scratch the next time.
    struct Pass {
        Engine &engine;
        bool done = false;
        Pass(Engine &engine, LayoutView view) : engine(engine) {
            engine.busy = true;
            engine.begin(view);
        }
        ~Pass() {
            engine.intrinsicSizesKnown = engine.trusted = done;
            if (!done)
                engine.reset();
            engine.end();
            engine.busy = false;
        }
    };

    bool hasWrappingViews() const {
        for (Node *node : traversal)
            if (node->hasWidthSize && [(LayoutView)node->item _wrapsAtLayoutWidth])
                return true;
        return false;
    }

    // Returns whether the solved widths wrap any view's text to another height than the pass used.
    bool wrapAtSolvedWidths() {
        bool changed = false;
        for (Node *node : traversal) {
            Node &g = *node;
            LayoutView view = (LayoutView)g.item;
            if (!g.reads.intrinsic || !g.hasWidthSize)
                continue;
            double width = g.width.value(), natural = g.reads.intrinsicSize.width;
            NSEdgeInsets insets = g.reads.alignmentInsets;
            // The epsilon is the solver's rounding error; any less than the natural width may wrap. 0 is unwrapped.
            bool narrower = natural == noIntrinsicMetric || width - insets.left - insets.right < natural - 1e-6;
            // A width solved to 0 stands for unwrapped too, and can come out as 1e-13: text does not wrap at that.
            CGFloat wrap = narrower && width > 1e-6 ? width : 0;
            CGFloat &used = wrapWidths[view];
            if (wrap != used && [view _intrinsicContentSizeForLayoutWidth:wrap].height !=
                                        [view _intrinsicContentSizeForLayoutWidth:used].height)
                changed = true;
            used = wrap;
        }
        return changed;
    }

    void begin(LayoutView view) {
        intrinsicSizesKnown = false;
        root = view;
        ++passNumber;
        // Changes that are made while the pass reads are for the next one.
        uint64_t stamp = __atomic_load_n(&lastStamp, __ATOMIC_RELAXED);
        bool everything = !trusted || __atomic_load_n(&everythingStamp, __ATOMIC_RELAXED) > readStamp;
        walked = everything || [view _layoutSubtreeChangedAt] > readStamp;
        if (!trusted)
            listsStale = requiredStale = shapeStale = true;
        if (walked)
            walk(everything);
        readStamp = stamp;
        for (Node *node : traversal) {
            node->reads.placed = false;
            node->current = 0;
        }
        hold();
    }

    void hold() {
        std::vector<id> objects(listed.begin(), listed.end());
        objects.reserve(listed.size() + traversal.size() + guides.size());
        for (Node *node : traversal) objects.push_back(node->item);
        for (Node *node : guides) objects.push_back(node->item);
        held = [[NSArray alloc] initWithObjects:objects.data() count:objects.size()];
    }

    void end() {
        // Items that left the subtree are dropped; solveIncrementalRequired resets the solver once enough dead variables
        // accumulate in kiwi's m_vars.
        for (auto entry = nodes.begin(); walked && entry != nodes.end();) {
            if (entry->second.walk == walkNumber) ++entry;
            else {
                if (solved) ++deadGeometryCount;
                entry = nodes.erase(entry);
            }
        }
        if (!trusted) {
            built.clear();
            keeping.clear();
        }
        [held release];
        held = nil;
        root = nil;
    }

    // Whether the view still answers what the last pass read from it (nothing, if the pass did not use it).
    static bool readsUnchanged(LayoutView view, const ViewReads &read) {
        if (read.intrinsic) {
            NSSize now = [view _intrinsicContentSizeForLayout];
            if (now.width != read.intrinsicSize.width || now.height != read.intrinsicSize.height)
                return false;
            // A button's default hugging priority follows its bezel and image, which are invalidated, not set.
            for (int axis = 0; axis < 2; ++axis)
                if ([view _layoutHuggingPriorityForAxis:axis] != read.hugging[axis] ||
                    [view _layoutCompressionPriorityForAxis:axis] !=
                            read.compression[axis])
                    return false;
        }
        if (read.insets) {
            NSEdgeInsets now = [view alignmentRectInsets];
            if (now.top != read.alignmentInsets.top || now.left != read.alignmentInsets.left ||
                now.bottom != read.alignmentInsets.bottom || now.right != read.alignmentInsets.right)
                return false;
        }
        if (read.margins) {
            NSEdgeInsets now = [view _layoutMargins];
            if (now.top != read.layoutMargins.top || now.left != read.layoutMargins.left ||
                now.bottom != read.layoutMargins.bottom || now.right != read.layoutMargins.right)
                return false;
        }
        if (read.firstBaseline && [view _layoutFirstBaselineOffsetFromTop] != read.firstBaselineOffset)
            return false;
        if (read.lastBaseline && [view _layoutLastBaselineOffsetFromBottom] != read.lastBaselineOffset)
            return false;
        return true;
    }

    bool unchangedSince(LayoutView view, LayoutView top, uint64_t since) {
        // Nothing in there told of a change after the last pass read it.
        if ([view _layoutSubtreeChangedAt] <= readStamp)
            return true;
        auto found = nodes.find(view);
        if ([view _intrinsicInvalidatedAt] > since) {
            if (found == nodes.end())
                return false;
            const ViewReads &read = found->second.reads;
            // A frame an application sets on a view the pass sized stays until a pass is made for another reason, as far as it
            // only moves an origin that no constraint mentions: nothing depends on that origin. A new size, or an origin the
            // constraints decide, is solved or laid out by the next pass (the view's own -layout and the placing of its subviews
            // follow its size, and in an unflipped superview the height also sets where its top edge is).
            // A view the solver sizes that the pass did not place (it ran without constraints) is laid out again.
            bool solverSized = mode == LayoutMode && ![view translatesAutoresizingMaskIntoConstraints] && nodes.count([view superview]);
            if (solverSized && !read.placed)
                return false;
            if (solverSized) {
                NSRect now = placedFrame(view);
                if ((!read.keptX && now.origin.x != read.applied.origin.x) || (!read.keptY && now.origin.y != read.applied.origin.y) ||
                    now.size.width != read.applied.size.width || now.size.height != read.applied.size.height)
                    return false;
            }
            if (!readsUnchanged(view, read))
                return false;
        }
        if (view != top && found != nodes.end() && found->second.alone)
            return true; // only its frame counts here
        NSArray *children = [view subviews];
        for (NSUInteger i = 0; i < [children count]; i++)
            if (!unchangedSince([children objectAtIndex:i], top, since))
                return false;
        return true;
    }

    void reset() {
        solver.reset();
        tiers.clear();
        scratchRequired.clear();
        scratchRootSizeConstraints.clear();
        deadGeometryCount = 0;
        solved = false;
    }

    // Whether a view inside another's subtree has a pass of its own for its contents.
    static bool isAlone(LayoutView view) {
        return [view respondsToSelector:@selector(_layoutIsAlone)] && [view _layoutIsAlone];
    }

    template <typename Item> static void append(std::vector<Item> &list, NSArray *items) {
        size_t old = list.size(), count = [items count];
        list.resize(old + count);
        if (count > 0)
            [items getObjects:(id *)&list[old] range:NSMakeRange(0, count)];
    }

    // Reads what a view tells the changes of.
    void readView(Node &node) {
        LayoutView view = (LayoutView)node.item;
        bool translates = [view translatesAutoresizingMaskIntoConstraints], flipped = [view _layoutIsFlipped];
        bool rightToLeft = [view _layoutIsRightToLeft], alone = view != root && isAlone(view);
        if (translates != node.translates || flipped != node.flipped || alone != node.alone)
            shapeStale = true;
        if (rightToLeft != node.rightToLeft)
            node.changed = passNumber;
        node.translates = translates;
        node.flipped = flipped;
        node.rightToLeft = rightToLeft;
        node.alone = alone;
        node.ignoresOrigin = [view _layoutIgnoresBoundsOrigin];
        node.hasMargins = [view respondsToSelector:@selector(_layoutMargins)];
        node.hasStandIns = [view respondsToSelector:@selector(_layoutItemForAttribute:inConstraintWithItem:)];
        node.hasWidthSize = [view respondsToSelector:@selector(_intrinsicContentSizeForLayoutWidth:)];
        node.asksSize = [view respondsToSelector:@selector(_layoutSizeChangesSilently)] && [view _layoutSizeChangesSilently];
        node.intrinsicStale = true;
        node.children.clear(); node.guides.clear(); node.constraints.clear();
        if (alone)
            return; // only its frame counts here
        append(node.constraints, [view constraints]);
        append(node.constraints, [view _layoutEngineConstraints]);
        append(node.guides, [view layoutGuides]);
        append(node.guides, [view _layoutEngineGuides]);
        append(node.children, [view subviews]);
    }

    // The node of an item that the walk meets below another one.
    Node &meet(id item, bool isGuide, Node *parent, bool *isNew) {
        Node &node = nodes[item];
        *isNew = node.item == nil || node.isGuide != isGuide;
        if (*isNew || node.parent != parent)
            shapeStale = true;
        node.item = item;
        node.isGuide = isGuide;
        node.parent = parent;
        node.walk = walkNumber;
        return node;
    }

    void walkView(LayoutView view, Node *parent, bool everything) {
        bool isNew;
        Node &node = meet(view, false, parent, &isNew);
        bool readNow = everything || isNew || [view _layoutChangedAt] > readStamp;
        if (readNow)
            readView(node);
        size_t myIndex = traversal.size();
        traversal.push_back(&node);
        subtreeEnd.push_back((int)myIndex + 1);
        listed.insert(listed.end(), node.constraints.begin(), node.constraints.end());
        for (NSLayoutConstraint *constraint : node.constraints) holder[constraint] = &node;
        for (LayoutGuide guide : node.guides) {
            Node &guideNode = meet(guide, true, &node, &isNew);
            guides.push_back(&guideNode);
            if (guideNode.rightToLeft != node.rightToLeft) {
                guideNode.rightToLeft = node.rightToLeft;
                guideNode.changed = passNumber;
            }
            if (readNow || isNew)
                guideNode.hasFloor = ![guide respondsToSelector:@selector(_layoutHasSizeFloor)] || [guide _layoutHasSizeFloor];
        }
        // Not by iterator: nothing here changes the list, but it is the view's.
        for (size_t i = 0; i < node.children.size(); ++i)
            walkView((LayoutView)node.children[i], &node, everything);
        subtreeEnd[myIndex] = (int)traversal.size();
    }

    // Goes through the subtree, reading the views that told of a change.
    void walk(bool everything) {
        ++walkNumber;
        std::vector<Node *> oldTraversal, oldGuides;
        std::vector<int> oldEnd;
        std::vector<NSLayoutConstraint *> oldListed;
        oldTraversal.swap(traversal); oldGuides.swap(guides); oldEnd.swap(subtreeEnd); oldListed.swap(listed);
        traversal.reserve(oldTraversal.size()); listed.reserve(oldListed.size());
        holder.clear();
        walkView(root, nullptr, everything);
        orderFloorless();
        if (traversal != oldTraversal || guides != oldGuides || subtreeEnd != oldEnd)
            shapeStale = listsStale = requiredStale = true;
        if (listed != oldListed)
            matchBuilt();
        translating.clear();
        for (Node *node : traversal)
            if (node->translates && node->item != root) translating.push_back(node);
        // The others are found again when the subtree has another shape, but not by a pass that has nothing to solve.
        size_t kept = 0;
        for (Node *node : keeping)
            if (node->walk == walkNumber) keeping[kept++] = node;
        keeping.resize(kept);
    }

    // Of conflicting required constraints the later one breaks, so the edges of a floorless guide go last, in the
    // order that keeps what macOS 26.7.3 keeps: bottom over top, left over right.
    void orderFloorless() {
        std::set<id> floorless;
        for (Node *guide : guides)
            if (!guide->hasFloor) floorless.insert(guide->item);
        if (floorless.empty())
            return;
        for (NSLayoutAttribute edge : {NSLayoutAttributeBottom, NSLayoutAttributeLeft, NSLayoutAttributeTop, NSLayoutAttributeRight}) {
            std::vector<NSLayoutConstraint *> others, edges;
            for (NSLayoutConstraint *constraint : listed) {
                id first = [constraint firstItem], second = [constraint secondItem];
                id guide = floorless.count(first) ? first : second, other = guide == first ? second : first;
                bool isEdge = [constraint firstAttribute] == edge && floorless.count(guide) &&
                              other == [(LayoutGuide)guide owningView];
                (isEdge ? edges : others).push_back(constraint);
            }
            listed.swap(others);
            listed.insert(listed.end(), edges.begin(), edges.end());
        }
    }

    // Brings what was built for the constraints of the last pass into the order of the ones listed now.
    void matchBuilt() {
        listsStale = requiredStale = shapeStale = true;
        std::vector<std::pair<NSLayoutConstraint *, size_t>> places;
        places.reserve(built.size());
        for (size_t i = 0; i < built.size(); ++i) places.push_back(std::make_pair(built[i].source, i));
        std::sort(places.begin(), places.end());
        std::vector<Built> next(listed.size());
        for (size_t i = 0; i < listed.size(); ++i) {
            auto found = std::lower_bound(places.begin(), places.end(), std::make_pair(listed[i], (size_t)0));
            if (found != places.end() && found->first == listed[i])
                next[i] = built[found->second];
        }
        built.swap(next);
    }

    // The item an attribute of an item stands for in a constraint with another one.
    static id standIn(id item, NSInteger attr, id other, Built &made) {
        if (![item respondsToSelector:@selector(_layoutItemForAttribute:inConstraintWithItem:)])
            return item;
        // Another item may stand for it the next time, without a word.
        made.askedEachPass = true;
        return [(LayoutView)item _layoutItemForAttribute:attr inConstraintWithItem:other];
    }

    // Has the node hold what the item answers now for the given inputs of its attributes.
    void ask(Node &node, unsigned reads) {
        LayoutView view = (LayoutView)node.item;
        ViewReads &known = node.reads;
        unsigned missing = reads & ~node.current;
        if (missing & ReadsInsets) {
            NSEdgeInsets now = [view alignmentRectInsets];
            if (!sameInsets(now, known.alignmentInsets)) node.changed = passNumber;
            known.alignmentInsets = now;
        }
        if (missing & ReadsMargins) {
            NSEdgeInsets now = [view _layoutMargins];
            if (!sameInsets(now, known.layoutMargins)) node.changed = passNumber;
            known.layoutMargins = now;
        }
        if (missing & ReadsFirstBaseline) {
            CGFloat now = [view _layoutFirstBaselineOffsetFromTop];
            if (now != known.firstBaselineOffset) node.changed = passNumber;
            known.firstBaselineOffset = now;
        }
        if (missing & ReadsLastBaseline) {
            CGFloat now = [view _layoutLastBaselineOffsetFromBottom];
            if (now != known.lastBaselineOffset) node.changed = passNumber;
            known.lastBaselineOffset = now;
        }
        node.current |= reads;
    }

    // The edges and sizes layout constraints refer to are those of the view's
    // alignment rectangle: the frame less the alignment insets. Leading and trailing are the right and
    // left edges when `rtl`.
    kiwi::Expression attribute(id item, NSInteger attr, bool rtl, Built &made) {
        auto found = nodes.find(item);
        if (found == nodes.end() || found->second.walk != walkNumber)
            [NSException raise:NSInvalidArgumentException format:@"Layout item is outside the view tree: %@", item];
        Node &g = found->second;
        bool isGuide = g.isGuide;
        Side &side = made.sides[made.sideCount++];
        side.node = &g;
        side.reads = 0;
        if (attr == NSLayoutAttributeLeading || attr == NSLayoutAttributeTrailing)
            attr = (attr == NSLayoutAttributeLeading) == rtl ? NSLayoutAttributeRight : NSLayoutAttributeLeft;
        if (attr >= DarlingLayoutAttributeLeftMargin && attr <= DarlingLayoutAttributeCenterYWithinMargins) {
            if (attr == DarlingLayoutAttributeLeadingMargin || attr == DarlingLayoutAttributeTrailingMargin)
                attr = (g.rightToLeft == (attr == DarlingLayoutAttributeLeadingMargin))
                        ? DarlingLayoutAttributeRightMargin : DarlingLayoutAttributeLeftMargin;
            // A guide has no margins: its margin attributes are its edges.
            NSEdgeInsets margins = NSEdgeInsetsMake(0, 0, 0, 0);
            if (!isGuide && g.hasMargins) {
                side.reads = ReadsMargins;
                ask(g, side.reads);
                margins = g.reads.layoutMargins;
            }
            switch (attr) {
            case DarlingLayoutAttributeLeftMargin: return g.x + margins.left;
            case DarlingLayoutAttributeRightMargin: return g.x + g.width - margins.right;
            case DarlingLayoutAttributeTopMargin: return g.y + margins.top;
            case DarlingLayoutAttributeBottomMargin: return g.y + g.height - margins.bottom;
            case DarlingLayoutAttributeCenterXWithinMargins: return g.x + (g.width + margins.left - margins.right) * 0.5;
            default: return g.y + (g.height + margins.top - margins.bottom) * 0.5;
            }
        }
        NSEdgeInsets insets = NSEdgeInsetsMake(0, 0, 0, 0);
        if (!isGuide) {
            side.reads = ReadsInsets | (attr == NSLayoutAttributeFirstBaseline ? ReadsFirstBaseline : 0) |
                         (attr == NSLayoutAttributeLastBaseline ? ReadsLastBaseline : 0);
            ask(g, side.reads);
            insets = g.reads.alignmentInsets;
        }
        // Insets name the visual sides; y runs downwards in the solver.
        kiwi::Expression left = g.x + insets.left;
        kiwi::Expression right = g.x + g.width - insets.right;
        kiwi::Expression above = g.y + insets.top;
        kiwi::Expression below = g.y + g.height - insets.bottom;
        switch (attr) {
        case NSLayoutAttributeLeft: return left;
        case NSLayoutAttributeRight: return right;
        case NSLayoutAttributeTop: return above;
        case NSLayoutAttributeBottom: return below;
        case NSLayoutAttributeWidth: return g.width - (insets.left + insets.right);
        case NSLayoutAttributeHeight: return g.height - (insets.top + insets.bottom);
        case NSLayoutAttributeCenterX: return (left + right) * 0.5;
        case NSLayoutAttributeCenterY: return (above + below) * 0.5;
        case NSLayoutAttributeFirstBaseline:
            if (isGuide) break;
            return above + g.reads.firstBaselineOffset;
        case NSLayoutAttributeLastBaseline:
            if (isGuide) break;
            return below - g.reads.lastBaselineOffset;
        default:
            break;
        }
        [NSException raise:NSInvalidArgumentException format:@"Unsupported layout attribute: %ld", (long)attr];
        return kiwi::Expression();
    }

    static bool isLeadingOrTrailing(NSInteger attr) {
        return attr == NSLayoutAttributeLeading || attr == NSLayoutAttributeTrailing;
    }

    // The distance between two anchors (-anchorWithOffsetToAnchor:). Both ends follow the holder's direction; right to
    // left, a distance with a leading or trailing end (either one) is measured leftwards. Not measured on macOS.
    kiwi::Expression distance(NSLayoutAnchor *anchor, bool rtl, Built &made) {
        NSLayoutAnchor *start = [anchor _distanceStart], *end = [anchor _distanceEnd];
        kiwi::Expression to = attribute(standIn([end item], [end attribute], [start item], made), [end attribute], rtl, made);
        kiwi::Expression length = to - attribute(standIn([start item], [start attribute], [end item], made), [start attribute], rtl, made);
        if (rtl && (isLeadingOrTrailing([start attribute]) || isLeadingOrTrailing([end attribute])))
            return -length;
        return length;
    }

    // Makes a constraint for the item whose constraints are being generated; an optional one has its priority as strength.
    void add(const kiwi::Constraint &constraint) {
        fresh.push_back(Generated{generatedOrdinal++, constraint});
    }

    void startGenerating(int firstOrdinal) {
        fresh.clear();
        generatedOrdinal = firstOrdinal;
    }

    // Notes that a constraint is given up for another one; either may be none.
    void noteReplaced(const kiwi::Constraint *old, const kiwi::Constraint *now) {
        listsStale = true;
        if ((old && old->strength() == kiwi::strength::required) || (now && now->strength() == kiwi::strength::required))
            requiredStale = true;
        if (!old || !now || !sameTerms(*old, *now))
            shapeStale = true;
    }

    // Has an item's list hold the constraints just made; those that came out the same stay the same objects.
    void adopt(std::vector<Generated> &list) {
        for (size_t i = 0; i < std::max(list.size(), fresh.size()); ++i) {
            const kiwi::Constraint *old = i < list.size() ? &list[i].constraint : nullptr;
            const kiwi::Constraint *now = i < fresh.size() ? &fresh[i].constraint : nullptr;
            if (old && now && list[i].ordinal == fresh[i].ordinal && sameConstraint(*old, *now))
                fresh[i].constraint = *old;
            else
                noteReplaced(old, now);
        }
        list.assign(fresh.begin(), fresh.end());
    }

    enum { PinnedRoot = 1, FitRoot, Translated, Sized, SizedGuide, FloorlessGuide };

    // Whether the generated constraints of the item are to be made again; they are made from the given numbers alone.
    static bool isStale(Node &node, int kind, const double *inputs, size_t count) {
        if (node.kind == kind && std::equal(inputs, inputs + count, node.inputs))
            return false;
        node.kind = kind;
        std::copy(inputs, inputs + count, node.inputs);
        return true;
    }

    // Whether the intrinsic size of the view may be another one than the pass before read. That it answers by its size is
    // allowed for: a pass sets the frame of a view without telling of a change.
    bool sizeIsStale(Node &g) {
        if (g.intrinsicStale || g.hasWidthSize || g.asksSize || !NSEqualSizes(placedFrame((LayoutView)g.item).size, g.sizeWhenRead))
            return true;
        ask(g, ReadsInsets);
        return g.changed == passNumber;
    }

    // Reads the view's intrinsic size, and makes the constraints for a view of that size, or a root that takes it.
    void intrinsic(Node &g, int kind) {
        LayoutView view = (LayoutView)g.item;
        NSSize size = [view _intrinsicContentSizeForLayout];
        ask(g, ReadsInsets);
        NSEdgeInsets insets = g.reads.alignmentInsets;
        g.intrinsicStale = false;
        g.sizeWhenRead = placedFrame(view).size;
        g.reads.intrinsic = g.reads.insets = true;
        g.reads.intrinsicSize = size;
        // What was read stays the frame's answer, which decides when to solve again; a fit solves with its own.
        if (mode == FitMode && !atFrameWidths && g.hasWidthSize) {
            auto found = wrapWidths.find(view);
            CGFloat wrap = found == wrapWidths.end() ? 0 : found->second;
            // A frame that holds the natural width answered the unwrapped size already.
            if (wrap > 0 || size.width == noIntrinsicMetric ||
                    placedFrame(view).size.width - insets.left - insets.right < size.width)
                size = [view _intrinsicContentSizeForLayoutWidth:wrap];
        }
        for (int axis = 0; axis < 2; ++axis) {
            g.reads.hugging[axis] = [view _layoutHuggingPriorityForAxis:axis];
            g.reads.compression[axis] = [view _layoutCompressionPriorityForAxis:axis];
        }
        const double inputs[] = {size.width, size.height, insets.left, insets.right, insets.top, insets.bottom,
                                 g.reads.hugging[0], g.reads.hugging[1], g.reads.compression[0], g.reads.compression[1]};
        if (!isStale(g, kind, inputs, sizeof(inputs) / sizeof(*inputs)))
            return;
        startGenerating(0);
        if (kind == FitRoot) { add(g.x == 0.0); add(g.y == 0.0); }
        add(g.width >= 0.0); add(g.height >= 0.0);
        // The intrinsic size is that of the alignment rectangle.
        kiwi::Expression dimensions[] = {g.width - (insets.left + insets.right),
                                         g.height - (insets.top + insets.bottom)};
        double values[] = {size.width, size.height};
        for (int axis = 0; axis < 2; ++axis) {
            // QUIRK: an intrinsic size counts up to 25000000, also an infinite one: a view that takes all the room it gets
            // answers CGFLOAT_MAX, and that would leave the solver no digits for the other views. NaN counts as no intrinsic
            // size, a negative one as 0. Not documented. Evidence: black-box observation on macOS 26.7.3 (tier 2).
            // Test: tests/appkit-layout-huge-intrinsic-size.m
            if (values[axis] == noIntrinsicMetric || std::isnan(values[axis])) continue;
            values[axis] = std::min(std::max(values[axis], 0.0), 25000000.0);
            add((dimensions[axis] <= values[axis]) | (double)g.reads.hugging[axis]);
            add((dimensions[axis] >= values[axis]) | (double)g.reads.compression[axis]);
        }
        adopt(g.generated);
    }

    // One axis of a view whose autoresizing mask is translated into constraints. The min-edge
    // margin, the size and the max-edge margin in the superview's coordinate system are each
    // either fixed or flexible; flexible ones share the superview's remaining extent in proportion
    // to their size when the layout started, as the autoresizing mask documentation describes.
    // With nothing flexible (NSViewNotSizable), keep the min-edge margin (frame origin) and size
    // in the superview's own coordinate direction rather than anchoring the max-edge margin.
    void autoresizingAxis(const kiwi::Expression &minMargin, kiwi::Variable &extent,
                          const kiwi::Expression &maxMargin, kiwi::Variable &parentExtent,
                          double minVal, double size, double maxVal,
                          bool minFlexible, bool sizeFlexible, bool maxFlexible) {
        kiwi::Expression comps[3] = {minMargin, kiwi::Expression(extent), maxMargin};
        double original[3] = {minVal, size, maxVal};
        bool flexible[3] = {minFlexible, sizeFlexible, maxFlexible};
        if (!minFlexible && !sizeFlexible && !maxFlexible) {
            add(comps[0] == minVal);
            add(comps[1] == size);
            return;
        }
        kiwi::Expression fixedSum;
        double total = 0;
        int flexibleCount = 0;
        for (int i = 0; i < 3; ++i) {
            if (flexible[i]) { total += original[i]; ++flexibleCount; }
            else { add(comps[i] == original[i]); fixedSum = fixedSum + comps[i]; }
        }
        kiwi::Expression remaining = parentExtent - fixedSum;
        for (int i = 0; i < 3; ++i) {
            if (!flexible[i]) continue;
            double share = total > 0 ? original[i] / total : 1.0 / flexibleCount;
            add(comps[i] == remaining * share);
        }
    }

    void autoresizing(Node &g) {
        LayoutView view = (LayoutView)g.item;
        Node &p = *g.parent;
        NSRect frame = frameForLayout(view);
        NSRect bounds = [(LayoutView)p.item bounds];
        NSUInteger mask = [view autoresizingMask];
        // The views next to it that constraints place are at the same place wherever the superview is scrolled to
        // (applyResults). Test: tests/appkit-layout-scrolled-siblings.m
        if (p.ignoresOrigin) bounds.origin = NSZeroPoint;
        double lowX = frame.origin.x - bounds.origin.x;
        double nearY = frame.origin.y - bounds.origin.y;
        const double inputs[] = {lowX, frame.size.width, bounds.size.width, nearY, frame.size.height, bounds.size.height,
                                 (double)mask, (double)p.flipped};
        if (!isStale(g, Translated, inputs, sizeof(inputs) / sizeof(*inputs)))
            return;
        startGenerating(0);
        autoresizingAxis(g.x - p.x, g.width, p.x + p.width - g.x - g.width, p.width,
                         lowX, frame.size.width, bounds.size.width - lowX - frame.size.width,
                         mask & FlexibleMinX, mask & FlexibleWidth, mask & FlexibleMaxX);
        double farY = bounds.size.height - nearY - frame.size.height;
        // The solver's y axis runs downwards: in an unflipped superview, minY is at the bottom
        // (p.y + p.height - g.y - g.height) and maxY is at the top (g.y - p.y).
        if (p.flipped)
            autoresizingAxis(g.y - p.y, g.height, p.y + p.height - g.y - g.height, p.height,
                             nearY, frame.size.height, farY,
                             mask & FlexibleMinY, mask & FlexibleHeight, mask & FlexibleMaxY);
        else
            autoresizingAxis(p.y + p.height - g.y - g.height, g.height, g.y - p.y, p.height,
                             nearY, frame.size.height, farY,
                             mask & FlexibleMinY, mask & FlexibleHeight, mask & FlexibleMaxY);
        adopt(g.generated);
    }

    // The Auto Layout documentation says an ambiguous layout has several valid solutions and the system picks one.
    // A view whose position on an axis is not anchored to the layout root keeps the view's
    // position in its superview, which is what macOS 26.7.3 and 10.14.4 give (black-box observation with the tests
    // below, tier 2). Scope: any connected component of constraints on X or Y that reaches neither a root-anchored
    // view nor a non-translation-invariant constraint keeps the earliest view in traversal order's origin in its superview
    // (including a container constrained only relative to its own subviews or layout guides).
    // A width or height that no constraint decides (nothing but the view's own floor >= 0 decides it, see below for the
    // height) is kept the same way, at the size of the view's frame: no other view's result depends on it, and without it
    // the pass answers 0 for a size an application gave such a view from its own layout code.
    // Which height a constraint decides depends on the direction of the space the constraint lives in: the frame origin is
    // the edge a view's minY names, the BOTTOM edge in an unflipped space and the TOP edge in a flipped one, and an edge
    // that is not the origin edge (and the centre) is origin + height, so such a constraint decides the height too. A
    // constraint between the view and one of its own subviews or layout guides lives in the view's own space; any other
    // in the superview's. A height that only the origin edge, or nothing, mentions is kept; any other is solved, and with
    // nothing else deciding it ends at 0. The solver's y axis runs downwards, so in an unflipped space a constraint decides
    // the height when its coefficient on the height differs from the one on y (the bottom edge is y + height, the top edge
    // is y, the centre y + height / 2), and in a flipped one when it has a coefficient on the height. The autoresizing
    // constraints of a subview that translates its mask decide the height only through the height variable.
    // Evidence, macOS 26.1, tier 2. Probe P30 (xcode-mac-requests item 20, ui-dev/runs/p30-undetermined-size/p30-out.txt;
    // plain unflipped superviews, initial frame (30,20,200,100)):
    //   - nothing mentions the view (structure=none, lines 1-19): the whole frame is kept, also one the application sets
    //     once (mode=1, line 10: (40,25,300,150)) or from -viewWillDraw (mode=2, line 15), through idle cycles and a grow;
    //   - leading + top only (structure=pos mode=0, line 21): doc=(30,1104,200,0): width kept, height 0, y = 1124-20-0;
    //     with an application frame (mode=1, lines 28-29): set (40,25,300,150), then idle (30,1104,300,0), so origin
    //     and height are solved again and the width the application gave stays (mode=2, line 34: (30,1104,300,0));
    //     a subview with an intrinsic size 120 x 40 does not size it (structure=child, line 40: doc=(30,1104,200,0));
    //   - a width a constraint states wins over the application's (structure=width, line 67: 250, height 0); a width
    //     that only a sibling's constraint mentions goes to 0 (structure=sibling, line 78), as here (mentioned twice);
    //   - the counters settle: hostLayouts and docDraws stay flat over idle1/idle2 in every case.
    // Probe P30b (item 25, ui-dev/runs/p30b-flipped-position/p30b-out.txt), leading + one vertical constraint, the app sets
    // (40,25,300,150) after "shown", the width stays what the application gave in every row:
    //   - unflipped: top: height 0, y 1104 (lines 2, 4); bottom: the height is KEPT, y 20 (lines 8, 10: (30,20,300,150));
    //     centerY: height 0, y 562 (lines 14, 16); no vertical constraint: y and height kept (line 22: (30,25,300,150));
    //   - flipped: top: height KEPT, y 20 (lines 26, 28); bottom: height 0, y 1104 (lines 32, 34); centerY: height 0,
    //     y 562 (lines 38, 40); no vertical constraint: kept (line 46).
    //   - 20 display cycles with a -viewWillDraw that sets the same frame each time make no further Host layout pass
    //     (structure=none, lines 62-64: hostLayouts 3, 3, 3).
    // Probe of this change, macOS 26.7.3 (x86_64), tier 2: view and box flipped or not, one subview constrained to the view's
    // top, bottom, centre or (its top to the view's bottom) edge, or translating its mask: in a flipped box the height is
    // kept exactly when the subview's constraint names the edge that is not the origin edge of the VIEW's own space (an
    // unflipped view: bottom = bottom and top = bottom keep it, top = top and the centre decide it; a flipped view: the
    // reverse), and a subview that translates its mask never decides it; in an unflipped box the view's own top pin
    // decides it whatever the subview does (tests/appkit-layout-underconstrained-subview-edge.m).
    // Constraints of every priority count the same; no probe used a priority below required.
    // Not what macOS does, on purpose: macOS lays the superview out again after an application moves only the origin of a
    // view no constraint places (P30b "B", lines 50-53: hostLayouts 2, 3, 4, 5 for three origin moves); this engine does
    // not call for a pass then (see DarlingLayoutPassNeeded), because an application that moves such a view at every
    // display cycle kept the main thread busy. It does call for one after a size change (line 54: 6).
    // Test: tests/appkit-layout-underconstrained-origin.m, tests/appkit-layout-underconstrained-size.m,
    // tests/appkit-layout-underconstrained-subview-edge.m
    void findUndetermined() {
        // The views first, in the order of the walk, then the guides.
        int viewCount = (int)traversal.size(), itemCount = viewCount + (int)guides.size(), rootIdx = 0;
        enum Axis { X, Y, Width, Height };
        struct Place { kiwi::Variable variable; int item; Axis axis; };
        std::vector<Place> places;
        // The view whose space an item is placed in: the superview, or a guide's view. -1 for the root.
        std::vector<int> within(itemCount, -1);
        std::map<Node *, int> indexes;
        places.reserve(4 * itemCount);
        for (int i = 0; i < itemCount; ++i) {
            Node &node = i < viewCount ? *traversal[i] : *guides[i - viewCount];
            if (i < viewCount) indexes[&node] = i;
            if (i > 0) within[i] = indexes.at(node.parent);
            places.push_back(Place{node.x, i, X}); places.push_back(Place{node.y, i, Y});
            places.push_back(Place{node.width, i, Width}); places.push_back(Place{node.height, i, Height});
        }
        struct Before {
            bool operator()(const Place &a, const Place &b) const { return a.variable < b.variable; }
            bool operator()(const Place &a, const kiwi::Variable &b) const { return a.variable < b; }
        };
        std::sort(places.begin(), places.end(), Before());

        std::vector<int> ufX(itemCount), ufY(itemCount);
        for (int i = 0; i < itemCount; ++i) {
            ufX[i] = i;
            ufY[i] = i;
        }
        auto findRoot = [](std::vector<int> &uf, int idx) {
            while (uf[idx] != idx) {
                uf[idx] = uf[uf[idx]];
                idx = uf[idx];
            }
            return idx;
        };
        auto unite = [&](std::vector<int> &uf, int a, int b) {
            int ra = findRoot(uf, a), rb = findRoot(uf, b);
            if (ra != rb) uf[ra] = rb;
        };
        // How many constraints mention the width of a view, and how many decide its height (see above).
        std::vector<int> widthMentions(itemCount, 0), decidedHeight(itemCount, 0);
        struct OnItem { int item; double on[4]; };
        std::vector<OnItem> items; // of one constraint
        // Finds the connected components on X and Y across all constraints. Those of an autoresizing mask count there, as they
        // carry anchoring through ancestors that translate theirs, and for nothing else: they are local to the parent and
        // never decide its height. A term sum != 0 pins the component absolutely to the solver coordinate system, so it is
        // joined with rootIdx.
        auto consider = [&](const kiwi::Constraint &constraint, bool autoresizing) {
            items.clear();
            for (const kiwi::Term &term : constraint.expression().terms()) {
                auto place = std::lower_bound(places.begin(), places.end(), term.variable(), Before());
                if (place == places.end() || !place->variable.equals(term.variable()))
                    continue;
                if (place->axis == Width && !autoresizing && term.coefficient() != 0)
                    ++widthMentions[place->item];
                size_t i = 0;
                while (i < items.size() && items[i].item != place->item) ++i;
                if (i == items.size())
                    items.push_back(OnItem{place->item, {0, 0, 0, 0}});
                items[i].on[place->axis] += term.coefficient();
            }
            for (int axis = X; axis <= Y; ++axis) {
                std::vector<int> &uf = axis == X ? ufX : ufY;
                int first = -1;
                double sum = 0;
                for (const OnItem &each : items) {
                    if (std::fabs(each.on[axis]) <= 1e-9) continue;
                    if (first < 0) first = each.item;
                    else unite(uf, first, each.item);
                    sum += each.on[axis];
                }
                if (first >= 0 && std::fabs(sum) > 1e-9)
                    unite(uf, first, rootIdx);
            }
            if (autoresizing)
                return;
            for (const OnItem &each : items) {
                int view = each.item;
                if (view == rootIdx || view >= viewCount || traversal[view]->translates)
                    continue;
                // A constraint between the view and one of its own subviews or layout guides names the view's edges in
                // the view's own space; any other names them in its superview's space. The edge that is not the origin
                // edge of that space (and the centre) is origin + height: the bottom edge in a flipped space, the top
                // edge in an unflipped one.
                bool ownSpace = false;
                for (const OnItem &other : items)
                    if (within[other.item] == view) ownSpace = true;
                bool flippedSpace = traversal[ownSpace ? view : within[view]]->flipped;
                double onY = std::fabs(each.on[Y]), onHeight = std::fabs(each.on[Height]);
                if (flippedSpace ? onHeight > 1e-9 : std::fabs(onY - onHeight) > 1e-9)
                    ++decidedHeight[view];
            }
        };
        for (Node *node : traversal)
            for (const Generated &each : node->generated) consider(each.constraint, node->translates && node->item != root);
        for (Node *node : guides)
            for (const Generated &each : node->generated) consider(each.constraint, false);
        for (const Built &each : built)
            if (each.active) consider(each.constraint, false);

        // Only skip future re-layout on kept origin moves when every item in the component
        // belongs to the kept view's own subtree (a sibling/external view would otherwise be stranded).
        std::vector<int> minOwnerX(itemCount, itemCount), maxOwnerX(itemCount, -1);
        std::vector<int> minOwnerY(itemCount, itemCount), maxOwnerY(itemCount, -1);
        for (int i = 0; i < itemCount; ++i) {
            int rx = findRoot(ufX, i), ry = findRoot(ufY, i), o = i < viewCount ? i : within[i];
            minOwnerX[rx] = std::min(minOwnerX[rx], o); maxOwnerX[rx] = std::max(maxOwnerX[rx], o);
            minOwnerY[ry] = std::min(minOwnerY[ry], o); maxOwnerY[ry] = std::max(maxOwnerY[ry], o);
        }
        keeping.clear();
        for (int i = 0; i < viewCount; ++i) {
            Node &g = *traversal[i];
            g.keepX = g.keepY = g.keepWidth = g.keepHeight = g.selfContainedX = g.selfContainedY = false;
            if (i == rootIdx || g.translates) continue;
            int compX = findRoot(ufX, i), compY = findRoot(ufY, i);
            g.keepX = compX != findRoot(ufX, rootIdx);
            g.keepY = compY != findRoot(ufY, rootIdx);
            g.selfContainedX = minOwnerX[compX] >= i && maxOwnerX[compX] < subtreeEnd[i];
            g.selfContainedY = minOwnerY[compY] >= i && maxOwnerY[compY] < subtreeEnd[i];
            // The floor of a sized view is the one mention of a size nothing else constrains.
            g.keepWidth = widthMentions[i] == 1;
            g.keepHeight = decidedHeight[i] == 1;
            if (g.keepX) unite(ufX, i, within[i]);
            if (g.keepY) unite(ufY, i, within[i]);
            if (g.keepX || g.keepY || g.keepWidth || g.keepHeight)
                keeping.push_back(&g);
        }
    }

    void keepUndetermined() {
        if (shapeStale) {
            findUndetermined();
            fresh.clear();
            for (Node *node : traversal) {
                node->reads.keptX = node->reads.keptY = false;
                if (!(node->keepX || node->keepY || node->keepWidth || node->keepHeight) && !node->kept.empty())
                    adopt(node->kept);
            }
        }
        for (Node *node : keeping) {
            Node &g = *node, &p = *g.parent;
            // The inverse of applyResults: the frame less the parent's bounds origin, which a clip view does not add.
            NSPoint offset = p.ignoresOrigin ? NSZeroPoint : [(LayoutView)p.item bounds].origin;
            NSRect frame = frameForLayout((LayoutView)g.item);
            const double inputs[KeptInputs] = {frame.origin.x - offset.x, frame.origin.y - offset.y, frame.size.width, frame.size.height};
            g.reads.keptX = g.keepX && g.selfContainedX; g.reads.keptY = g.keepY && g.selfContainedY;
            if (!shapeStale && std::equal(inputs, inputs + KeptInputs, g.keptInputs))
                continue;
            std::copy(inputs, inputs + KeptInputs, g.keptInputs);
            startGenerating(500);
            if (g.keepX)
                add(g.x - p.x == inputs[0]);
            if (g.keepY) {
                if (p.flipped)
                    add(g.y - p.y == inputs[1]);
                else
                    add(p.y + p.height - g.y - g.height == inputs[1]);
            }
            if (g.keepWidth)
                add(g.width == std::max(0.0, inputs[2]));
            if (g.keepHeight)
                add(g.height == std::max(0.0, inputs[3]));
            adopt(g.kept);
        }
    }

    // The constraints of a view's or guide's own, all made from what the item answers now.
    void generate() {
        Node &top = *traversal.front();
        if (mode == FitMode) {
            if (sizeIsStale(top))
                intrinsic(top, FitRoot);
        } else {
            NSRect bounds = [root bounds];
            const double inputs[] = {bounds.origin.x, top.flipped ? bounds.origin.y : 0.0};
            if (isStale(top, PinnedRoot, inputs, 2)) {
                startGenerating(0);
                add(top.x == inputs[0]); add(top.y == inputs[1]);
                adopt(top.generated);
            }
        }
        for (Node *node : translating) {
            node->reads.intrinsic = false;
            autoresizing(*node);
        }
        for (Node *node : traversal)
            if (node != &top && !node->translates && sizeIsStale(*node))
                intrinsic(*node, Sized);
        for (Node *node : guides) {
            if (!isStale(*node, node->hasFloor ? SizedGuide : FloorlessGuide, nullptr, 0))
                continue;
            startGenerating(0);
            if (node->hasFloor) { add(node->width >= 0.0); add(node->height >= 0.0); }
            adopt(node->generated);
        }
    }

    Built make(NSLayoutConstraint *constraint, uint64_t revision) {
        Built made = Built();
        made.source = constraint;
        made.revision = revision;
        made.pass = passNumber;
        made.rightToLeft = holder.at(constraint)->rightToLeft;
        // A subclass may answer another thing each time.
        made.askedEachPass = object_getClass(constraint) != [NSLayoutConstraint class];
        made.weight = [constraint _tierWeight];
        made.active = [constraint isActive];
        if (!made.active)
            return made;
        double priority = [constraint priority];
        if (!std::isfinite(priority) || priority <= 0 || priority > NSLayoutPriorityRequired)
            [NSException raise:NSInvalidArgumentException format:@"Invalid layout priority: %@", constraint];
        double strength = priority == NSLayoutPriorityRequired ? kiwi::strength::required : priority;
        // The holding view's direction resolves both sides, so a right-to-left grid view mirrors its left-to-right
        // content (X67 item 4) while its superview's constraints on it stay left to right (x67-out:29).
        bool rtl = made.rightToLeft;
        id first = [constraint _solverItem], second = [constraint secondItem];
        NSLayoutAttribute solverAttribute = [constraint _solverAttribute];
        NSLayoutAnchor *firstDistance = [constraint _firstDistance], *secondDistance = [constraint _secondDistance];
        kiwi::Expression expression = firstDistance ? distance(firstDistance, rtl, made)
                                                    : attribute(standIn(first, solverAttribute, second, made),
                                                                solverAttribute, rtl, made);
        if (second)
            expression = expression - attribute(standIn(second, [constraint secondAttribute], first, made),
                                                [constraint secondAttribute], rtl, made) * [constraint multiplier];
        else if (secondDistance)
            expression = expression - distance(secondDistance, rtl, made) * [constraint multiplier];
        // Right to left, leading and trailing are measured leftwards: leading == other.trailing + 5 is 5 to its left,
        // and trailing >= other.trailing is at or left of it.
        if (rtl && isLeadingOrTrailing(solverAttribute))
            expression = -expression;
        expression = expression - [constraint constant];
        switch ([constraint relation]) {
        case NSLayoutRelationEqual: made.constraint = (expression == 0.0) | strength; break;
        case NSLayoutRelationLessThanOrEqual: made.constraint = (expression <= 0.0) | strength; break;
        case NSLayoutRelationGreaterThanOrEqual: made.constraint = (expression >= 0.0) | strength; break;
        default: [NSException raise:NSInvalidArgumentException format:@"Invalid constraint relation: %@", constraint];
        }
        if (mode == LayoutMode && [constraint firstItem] == root && priority == NSLayoutPriorityRequired &&
            [constraint relation] == NSLayoutRelationEqual && (second == nil || second == root)) {
            made.sizesRootWidth = [constraint firstAttribute] == NSLayoutAttributeWidth;
            made.sizesRootHeight = [constraint firstAttribute] == NSLayoutAttributeHeight;
        }
        return made;
    }

    // Whether what the constraint was made from is what its items answer now.
    bool isCurrent(const Built &each) {
        for (int i = 0; i < each.sideCount; ++i) {
            Node &node = *each.sides[i].node;
            if (node.walk != walkNumber)
                return false; // it left the subtree: making the constraint says so
            ask(node, each.sides[i].reads);
            if (node.changed > each.pass)
                return false;
        }
        return true;
    }

    void buildConstraints() {
        bool remade = walked;
        built.resize(listed.size());
        for (size_t i = 0; i < listed.size(); ++i) {
            Built &old = built[i];
            uint64_t revision = [listed[i] _layoutRevision];
            if (old.source == listed[i] && old.revision == revision && !old.askedEachPass &&
                old.rightToLeft == holder.at(listed[i])->rightToLeft && isCurrent(old))
                continue;
            Built made = make(listed[i], revision);
            bool wasThere = old.source == listed[i] && old.active;
            if (wasThere && made.active && old.weight == made.weight && sameConstraint(old.constraint, made.constraint))
                made.constraint = old.constraint;
            else if (wasThere || made.active)
                noteReplaced(wasThere ? &old.constraint : nullptr, made.active ? &made.constraint : nullptr);
            old = made;
            remade = true;
        }
        if (!remade)
            return;
        // What the constraints read from the views, for the passes to come.
        for (Node *node : traversal) {
            node->reads.insets = node->reads.intrinsic;
            node->reads.margins = node->reads.firstBaseline = node->reads.lastBaseline = false;
        }
        for (const Built &each : built)
            for (int i = 0; i < each.sideCount; ++i) {
                ViewReads &reads = each.sides[i].node->reads;
                unsigned used = each.sides[i].reads;
                reads.insets |= (used & ReadsInsets) != 0;
                reads.margins |= (used & ReadsMargins) != 0;
                reads.firstBaseline |= (used & ReadsFirstBaseline) != 0;
                reads.lastBaseline |= (used & ReadsLastBaseline) != 0;
            }
    }

    // The pass holds the root at its bounds unless the root has a required constraint on its own size
    // (height == 15 on a view that lays itself out while its frame says another height): that
    // one wins in the solve, so the subviews follow it, and the root's frame stays as it is.
    // Evidence (tier 2): macOS 26.1 probe X2, no conflict logged, root frame 100x40 kept and a subview
    // pinned to its four edges ends 100x15.
    // Test: tests/appkit-layout-root-own-size-constraint.m
    // Only an equality on the root's width or height, with no other item, decides the root's size; an
    // inequality or an edge leaves the bounds pin required (macOS X2 measured equalities only).
    void sizeRoot() {
        Node &g = *traversal.front();
        bool widthYields = false, heightYields = false;
        for (const Built &each : built) {
            widthYields |= each.sizesRootWidth;
            heightYields |= each.sizesRootHeight;
        }
        NSSize size = [root bounds].size;
        const double inputs[] = {size.width, size.height, (double)widthYields, (double)heightYields};
        if (rootSize.size() == 2 && std::equal(inputs, inputs + 4, rootSizeInputs))
            return;
        std::copy(inputs, inputs + 4, rootSizeInputs);
        listsStale = requiredStale = true;
        rootSize.clear();
        rootSize.push_back((g.width == limited(size.width, DarlingLayoutConstantLimit)) | (widthYields ? kiwi::strength::strong : kiwi::strength::required));
        rootSize.push_back((g.height == limited(size.height, DarlingLayoutConstantLimit)) | (heightYields ? kiwi::strength::strong : kiwi::strength::required));
    }

    void aimFit() {
        Node &g = *traversal.front();
        kiwi::Constraint now[] = {(g.width == (double)target.width) | targetPriority,
                                  (g.height == (double)target.height) | verticalTargetPriority};
        for (int axis = 0; axis < 2; ++axis)
            if (!fitTarget[axis] || !sameConstraint(fitTarget[axis], now[axis])) {
                fitTarget[axis] = now[axis];
                listsStale = true;
            }
    }

    // Records a constraint of the pass. `source` is the constraint it stands for, nil for a generated one.
    void enlist(const Key &key, const kiwi::Constraint &constraint, NSLayoutConstraint *source, double weight) {
        if (constraint.strength() == kiwi::strength::required)
            required.push_back(Item{key, constraint, source});
        else
            optional[constraint.strength()].push_back(Soft{key, constraint, weight});
    }

    void enlist(const Node &node, const std::vector<Generated> &list) {
        for (const Generated &each : list) enlist(Key{node.item, each.ordinal}, each.constraint, nil, 1.0);
    }

    // Brings the lists of the pass's constraints up to date.
    void build() {
        generate();
        buildConstraints();
        if (mode == LayoutMode)
            sizeRoot();
        keepUndetermined();
        if (mode == FitMode)
            aimFit();
        if (!listsStale)
            return;
        required.clear();
        optional.clear();
        for (Node *node : traversal) enlist(*node, node->generated);
        for (Node *node : guides) enlist(*node, node->generated);
        for (const Built &each : built)
            if (each.active) enlist(Key{each.source, 0}, each.constraint, each.source, each.weight);
        for (Node *node : keeping) enlist(*node, node->kept);
        if (mode == FitMode)
            for (int axis = 0; axis < 2; ++axis) enlist(Key{root, 1000 + axis}, fitTarget[axis], nil, 1.0);
    }

    void solve() {
        build();
        ++counts.passes;
        if (solved && !listsStale) {
            ++counts.unchanged;
            return;
        }
        // Rounding errors add up in a solver that is changed in place. When that makes it fail, the pass is solved with a
        // new one: leaving the views at the frames of an earlier pass would last until something else changes.
        bool updated = false;
        if (solved && !DarlingLayoutUnlessException([&] { updated = updateInPlace(); }, nullptr))
            updated = false;
        if (!updated)
            solveFromScratch();
        listsStale = requiredStale = shapeStale = false;
    }

    // Returns false when the solver is to be made again.
    bool updateInPlace() {
        if (sameRequired()) {
            solveChangedTiers();
            return true;
        }
        return broken.empty() && solveIncrementalRequired();
    }

    // Whether this pass's required constraints are those the solver holds.
    bool sameRequired() const {
        if (!requiredStale) return true;
        if (required.size() != scratchRequired.size()) return false;
        if (mode == LayoutMode && !NSEqualSizes([root bounds].size, scratchRootSize)) return false;
        if (rootSize.size() != scratchRootSizeConstraints.size()) return false;
        for (size_t i = 0; i < rootSize.size(); ++i)
            if (!sameConstraint(rootSize[i], scratchRootSizeConstraints[i])) return false;
        for (const Item &item : required) {
            auto found = scratchRequired.find(item.key);
            if (found == scratchRequired.end() || !sameConstraint(found->second, item.constraint)) return false;
        }
        return true;
    }

    // Updates the solver in place when fewer than half of the required constraints (or root size) changed.
    bool solveIncrementalRequired() {
        if (scratchRequired.empty()) return false;
        size_t present = traversal.size() + guides.size();
        size_t departed = nodes.size() > present ? nodes.size() - present : 0;
        size_t deadLimit = present / 4;
        if (deadLimit < 8) deadLimit = 8;
        if (deadGeometryCount + departed >= deadLimit)
            return false;
        std::map<Key, const Item *> nextReq;
        for (const Item &item : required) {
            if (!nextReq.emplace(item.key, &item).second)
                return false;
        }
        std::vector<std::map<Key, kiwi::Constraint>::iterator> toRemove;
        for (auto it = scratchRequired.begin(); it != scratchRequired.end(); ++it) {
            auto next = nextReq.find(it->first);
            if (next == nextReq.end() || !sameConstraint(it->second, next->second->constraint))
                toRemove.push_back(it);
        }
        std::vector<const Item *> toAdd;
        size_t addedOnly = 0;
        for (const Item &item : required) {
            auto old = scratchRequired.find(item.key);
            if (old == scratchRequired.end()) {
                toAdd.push_back(&item);
                ++addedOnly;
            } else if (!sameConstraint(old->second, item.constraint)) {
                toAdd.push_back(&item);
            }
        }
        bool rootSizeChanged = rootSize.size() != scratchRootSizeConstraints.size();
        if (!rootSizeChanged) {
            for (size_t i = 0; i < rootSize.size(); ++i) {
                if (!sameConstraint(rootSize[i], scratchRootSizeConstraints[i])) {
                    rootSizeChanged = true;
                    break;
                }
            }
        }
        size_t changed = toRemove.size() + addedOnly;
        if (changed >= (scratchRequired.size() + 1) / 2)
            return false;

        if (!shapeStale) {
            if (rootSizeChanged && !changed && rootSize.size() == 2 &&
                rootSize.size() == scratchRootSizeConstraints.size()) {
                for (size_t i = 0; i < rootSize.size(); ++i)
                    if (!sameConstraint(rootSize[i], scratchRootSizeConstraints[i])) {
                        size_t other = 1 - i;
                        if (sameConstraint(rootSize[other], scratchRootSizeConstraints[other]) &&
                            editConstants(&scratchRootSizeConstraints[i], &rootSize[i])) {
                            scratchRootSizeConstraints[i] = rootSize[i];
                            scratchRootSize = [root bounds].size;
                            counts.tierSolves += tiers.size();
                            return true;
                        }
                        break;
                    }
            } else if (!rootSizeChanged && toRemove.size() == 1 && toAdd.size() == 1 && !addedOnly &&
                       editConstants(&toRemove.front()->second, &toAdd.front()->constraint)) {
                toRemove.front()->second = toAdd.front()->constraint;
                scratchRootSize = [root bounds].size;
                counts.tierSolves += tiers.size();
                return true;
            }
        }

        solved = false;
        for (size_t i = tiers.size(); i-- > 0;)
            for (const auto &constraint : tiers[i].frozen) solver.removeConstraint(constraint);
        tiers.clear();

        for (auto it : toRemove) {
            solver.removeConstraint(it->second);
            scratchRequired.erase(it);
        }
        if (rootSizeChanged) {
            for (const kiwi::Constraint &constraint : scratchRootSizeConstraints)
                solver.removeConstraint(constraint);
            scratchRootSizeConstraints.clear();
            for (const kiwi::Constraint &constraint : rootSize) {
                if (!DarlingLayoutUnlessUnsatisfiable([&] { solver.addConstraint(constraint); }))
                    return false;
                scratchRootSizeConstraints.push_back(constraint);
            }
        }
        for (const Item *item : toAdd) {
            if (!DarlingLayoutUnlessUnsatisfiable([&] { solver.addConstraint(item->constraint); }))
                return false;
            scratchRequired.emplace(item->key, item->constraint);
        }
        scratchRootSize = [root bounds].size;
        solvePriorities(optional.begin());
        solved = true;
        return true;
    }

    static bool sameTier(const Tier &tier, const std::pair<const double, std::vector<Soft>> &now) {
        if (tier.priority != now.first || tier.items.size() != now.second.size()) return false;
        for (size_t i = 0; i < tier.items.size(); ++i)
            if (tier.items[i].key < now.second[i].key || now.second[i].key < tier.items[i].key ||
                tier.items[i].weight != now.second[i].weight || !sameConstraint(tier.items[i].constraint, now.second[i].constraint))
                return false;
        return true;
    }

    // A translation can move inequalities that have slack on both sides. A better
    // point in the new region would improve the objective on a short segment inside
    // the old region, where those inequalities had neither a bound nor a penalty.
    bool editConstants(const kiwi::Constraint *old = nullptr, const kiwi::Constraint *next = nullptr) {
        if (!broken.empty() || optional.size() != tiers.size() || (old && (old->op() != next->op() ||
            old->strength() != kiwi::strength::required || next->strength() != kiwi::strength::required ||
            !sameTerms(*old, *next))))
            return false;

        std::vector<std::pair<kiwi::Constraint, kiwi::Constraint>> edits;
        if (old) edits.emplace_back(*old, *next);
        struct Pending { Soft *previous; const Soft *next; kiwi::Constraint *frozen; };
        Pending pending[2];
        size_t count = 0, i = 0;
        for (const auto &tier : optional) {
            Tier &previous = tiers[i++];
            if (previous.frozen.size() != previous.items.size() ||
                previous.priority != tier.first || previous.items.size() != tier.second.size())
                return false;
            for (size_t j = 0; j < previous.items.size(); ++j) {
                Soft &before = previous.items[j];
                const Soft &after = tier.second[j];
                if (before.key < after.key || after.key < before.key || before.weight != after.weight)
                    return false;
                if (sameConstraint(before.constraint, after.constraint)) continue;
                kiwi::Constraint &frozen = previous.frozen[j];
                if (old || count == 2 || before.constraint.op() != after.constraint.op() ||
                    !sameTerms(before.constraint, after.constraint) || frozen.op() != before.constraint.op() ||
                    frozen.expression().constant() != before.constraint.expression().constant())
                    return false;
                // The old tier froze this input as written, so it can move with its residual.
                pending[count++] = Pending{&before, &after, &frozen};
                edits.emplace_back(frozen, after.constraint | kiwi::strength::required);
            }
        }
        if (edits.empty()) return false;
        if (!solver.tryEditConstants(edits, [&](const auto &shifts) {
            auto preserves = [&](const kiwi::Constraint &constraint, double delta) {
                double shift = delta;
                bool moved = delta != 0.0;
                double before = constraint.expression().constant(), after = before + delta;
                for (const auto &term : constraint.expression().terms()) {
                    auto found = std::lower_bound(shifts.begin(), shifts.end(), term.variable(),
                        [](const auto &entry, const kiwi::Variable &variable) { return entry.first < variable; });
                    double value = term.variable().value(), translated = value;
                    if (found != shifts.end() && found->first.equals(term.variable())) {
                        double coefficient = term.coefficient();
                        if (coefficient != 0.0 && coefficient != 1.0 && coefficient != -1.0)
                            return false;
                        moved = true;
                        shift += coefficient * found->second;
                        translated += found->second;
                    }
                    before += term.coefficient() * value;
                    after += term.coefficient() * translated;
                }
                if (!moved) return true;
                if (!std::isfinite(before) || !std::isfinite(after)) return false;
                if (shift == 0.0) return before == after;
                if (constraint.op() == kiwi::OP_EQ) return false;
                if (constraint.op() == kiwi::OP_LE) {
                    before = -before;
                    after = -after;
                }
                return before > 1e-6 && after > 1e-6;
            };
            auto requiredPreserved = [&](const kiwi::Constraint &constraint) {
                if (next && constraint == *next)
                    return preserves(*old, next->expression().constant() - old->expression().constant());
                return preserves(constraint, 0.0);
            };
            for (const auto &constraint : rootSize)
                if (!requiredPreserved(constraint)) return false;
            for (const Item &item : required)
                if (!requiredPreserved(item.constraint)) return false;
            for (size_t i = 0; i < tiers.size(); ++i)
                for (const Soft &item : tiers[i].items) {
                    double change = 0.0;
                    for (size_t j = 0; j < count; ++j)
                        if (pending[j].previous == &item)
                            change = pending[j].next->constraint.expression().constant() -
                                     item.constraint.expression().constant();
                    if (!preserves(item.constraint, change)) return false;
                }
            return true;
        })) return false;

        for (size_t j = 0; j < count; ++j) {
            *pending[j].previous = *pending[j].next;
            *pending[j].frozen = edits[j].second;
        }
        return true;
    }

    // The required constraints are those the solver was made with: keeps the priorities above the
    // first one that changed, and solves that one and the ones below it again.
    void solveChangedTiers() {
        auto next = optional.begin();
        size_t keep = 0;
        while (keep < tiers.size() && next != optional.end() && sameTier(tiers[keep], *next)) {
            ++keep;
            ++next;
        }
        if (keep == tiers.size() && next == optional.end()) {
            ++counts.unchanged;
            return;
        }
        if (!shapeStale && editConstants()) {
            counts.tierSolves += tiers.size() - keep;
            return;
        }
        for (size_t i = tiers.size(); i-- > keep;)
            for (const auto &constraint : tiers[i].frozen) solver.removeConstraint(constraint);
        tiers.resize(keep);
        solvePriorities(next);
    }

    // Adds every constraint to an empty solver in order. A required constraint that conflicts
    // with the ones added before it is broken: the layout goes on without it and the conflict is
    // logged, rather than the whole layout being abandoned.
    //
    // When rounding errors make the solver fail at a priority, the pass keeps what the ones above it give.
    void solveFromScratch() {
        std::map<Key, kiwi::Constraint> previouslyBroken;
        previouslyBroken.swap(broken);
        addAllRequired(previouslyBroken);
        std::string message;
        if (!DarlingLayoutUnlessException([&] { solvePriorities(optional.begin()); }, &message)) {
            auto end = optional.find(tiers.back().priority);
            NSLog(@"Unable to simultaneously satisfy the constraints of priority %g and below: %s", end->first, message.c_str());
            previouslyBroken.swap(broken);
            broken.clear();
            addAllRequired(previouslyBroken);
            solvePriorities(optional.begin(), end);
        }
        solved = true;
    }

    void addAllRequired(const std::map<Key, kiwi::Constraint> &previouslyBroken) {
        reset();
        ++counts.rebuilds;
        scratchRequired.clear();
        scratchRootSize = [root bounds].size;
        scratchRootSizeConstraints = rootSize;
        for (const Item &item : required) scratchRequired.emplace(item.key, item.constraint);
        auto addRequired = [&](const kiwi::Constraint &constraint, const Item *item) {
            if (!DarlingLayoutUnlessUnsatisfiable([&] { solver.addConstraint(constraint); })) {
                // The root's size is added first, to an empty solver: only a constraint of the item can conflict.
                broken.emplace(item->key, constraint);
                auto known = previouslyBroken.find(item->key);
                if (known != previouslyBroken.end() && sameConstraint(known->second, constraint)) return;
                NSLog(@"Unable to simultaneously satisfy constraints. Will attempt to recover by breaking constraint %@",
                      item->source ? [item->source description] : @"(a view frame)");
            }
        };
        for (const kiwi::Constraint &constraint : rootSize)
            solver.addConstraint(constraint);
        for (const Item &item : required)
            addRequired(item.constraint, &item);
    }

    // Solves the optional constraints from the given priority down. Each priority is solved with
    // the higher ones fixed at what they reached: satisfied ones become required, and unsatisfied
    // ones keep the residual they were left with. Those fixes stay in the solver with their tier.
    using Priority = std::map<double, std::vector<Soft>, std::greater<double>>::const_iterator;
    void solvePriorities(Priority from) { solvePriorities(from, optional.end()); }

    void solvePriorities(Priority from, Priority end) {
        for (; from != end; ++from) {
            ++counts.tierSolves;
            tiers.push_back(Tier{from->first, from->second, {}});
            Tier &tier = tiers.back();
            std::vector<kiwi::Constraint> soft;
            soft.reserve(tier.items.size());
            for (const Soft &item : tier.items) {
                soft.push_back(item.constraint | item.weight);
                solver.addConstraint(soft.back());
            }
            solver.updateVariables();
            std::vector<kiwi::Constraint> reached;
            reached.reserve(tier.items.size());
            for (const Soft &item : tier.items) {
                if (satisfied(item.constraint))
                    reached.push_back(item.constraint | kiwi::strength::required);
                else
                    reached.push_back(item.constraint.expression() == item.constraint.expression().value());
            }
            for (const auto &constraint : soft) solver.removeConstraint(constraint);
            // All of them hold at the solution just found. One that the solver still rejects contradicts the others by a
            // rounding error, and those already fix what it would.
            for (const auto &constraint : reached)
                if (DarlingLayoutUnlessUnsatisfiable([&] { solver.addConstraint(constraint); }))
                    tier.frozen.push_back(constraint);
        }
        solver.updateVariables();
    }

    void applyResults() {
        // Convert every result before changing any ancestor frame.
        struct Placement { Node *node; NSRect frame; };
        std::vector<Placement> frames;
        const Node *boundsOf = nullptr;
        NSPoint offset = NSZeroPoint;
        for (Node *node : traversal) {
            Node &g = *node;
            if (g.item == root || g.translates) continue;
            Node &p = *g.parent;
            NSRect relative = NSMakeRect(g.x.value() - p.x.value(), g.y.value() - p.y.value(),
                                         g.width.value(), g.height.value());
            if (!p.flipped)
                relative.origin.y = p.height.value() - relative.origin.y - relative.size.height;
            // A clip view's bounds origin is its scroll position, which is no layout input: the view
            // it scrolls keeps its frame, or every layout pass would scroll the document back.
            // Test: tests/appkit-layout-clipview-document-keeps-frame.m
            if (boundsOf != &p) {
                boundsOf = &p;
                offset = p.ignoresOrigin ? NSZeroPoint : [(LayoutView)p.item bounds].origin;
            }
            relative.origin.x += offset.x;
            relative.origin.y += offset.y;
            frames.push_back(Placement{node, relative});
        }
        for (const Placement &entry : frames) {
            LayoutView view = (LayoutView)entry.node->item;
            // The frames set here are the result of this pass, not new input to the next one.
            LayoutView previous = viewBeingPlaced;
            viewBeingPlaced = view;
            NSRect before = placedFrame(view);
            @try {
                placeAt(view, entry.frame);
            } @finally {
                viewBeingPlaced = previous;
            }
            ViewReads &reads = entry.node->reads;
            reads.placed = true;
            reads.applied = placedFrame(view);
            // QUIRK: the superview's -layout runs after a pass gave a view that translates no autoresizing mask a
            // new frame, also when nothing else marked the superview. Not documented. Evidence (tier 2): black-box
            // observation on macOS 26.1, P22 prints only frames: a document view with only minimum-size constraints
            // is at the host's size after every pass when the host's -layout sets it (idle, document-layout and
            // sibling-constraint passes included), and at the 200 x 200 minimum when nothing does. That the host's
            // -layout is what runs after each pass is inferred from those frames, not counted. The test passes on
            // macOS 26.7.3 and Mac OS X 10.14.4 (x86_64).
            // Test: tests/appkit-layout-superview-layout-after-solve.m
            if (!NSEqualRects(before, reads.applied))
                [(LayoutView)[view superview] _solverMovedSubview];
        }
        for (Node *node : guides) {
            LayoutGuide guide = (LayoutGuide)node->item;
            Node &g = *node, &p = *g.parent;
            if ([guide owningView] != p.item) continue;
            NSRect relative = NSMakeRect(g.x.value() - p.x.value(), g.y.value() - p.y.value(), g.width.value(), g.height.value());
            if (!p.flipped)
                relative.origin.y = p.height.value() - relative.origin.y - relative.size.height;
            [guide _layoutSetFrame:relative];
        }
    }
};
}

@interface _DarlingLayoutEngines : NSObject {
@public
    Engine *layout;
    Engine *fit;
    uint64_t generations[2];
    // The generation of the latest change in this content view's window that the window fit reads.
    uint64_t windowFitStructural;
}
@end

@implementation _DarlingLayoutEngines
- (void) dealloc {
    delete layout;
    delete fit;
    [super dealloc];
}
@end

static char layoutEnginesKey;

static _DarlingLayoutEngines *layoutEngines(LayoutView view, bool create) {
    _DarlingLayoutEngines *engines = objc_getAssociatedObject(view, &layoutEnginesKey);
    if (engines == nil && create) {
        engines = [[_DarlingLayoutEngines alloc] init];
        objc_setAssociatedObject(view, &layoutEnginesKey, engines, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [engines release];
    }
    return engines;
}

// The view's engine of the given kind, or a temporary one (deleted by the caller) when the
// persistent one is in the middle of a pass further up the stack.
static Engine *engineFor(LayoutView view, Engine::Mode mode, bool *temporary) {
    _DarlingLayoutEngines *engines = layoutEngines(view, true);
    Engine *&engine = mode == Engine::LayoutMode ? engines->layout : engines->fit;
    if (engine == nullptr)
        engine = new Engine(mode);
    *temporary = engine->busy;
    return engine->busy ? new Engine(mode) : engine;
}

// A separately laid-out container owns its descendants' solve, while its own
// frame is solved by the view tree above it.
static LayoutView diagnosticRoot(id item) {
    BOOL guide = [item respondsToSelector:@selector(owningView)];
    LayoutView view = guide ? [(LayoutGuide)item owningView] : (LayoutView)item;
    if (![view respondsToSelector:@selector(window)] || ![view window])
        return nil;
    LayoutView root = view;
    for (LayoutView next = guide ? view : [view superview]; next && [next window] == [view window];
            next = [next superview]) {
        root = next;
        if ([root respondsToSelector:@selector(_layoutIsAlone)] && [root _layoutIsAlone])
            break;
    }
    return root;
}

static BOOL diagnose(id item, NSLayoutAnchor *anchor, NSInteger axis, NSMutableArray *affecting, bool exercise) {
    LayoutView root = diagnosticRoot(item);
    if (!root)
        return NO;
    Engine snapshot(Engine::LayoutMode);
    bool result = false;
    DarlingLayoutUnlessException([&] {
        result = snapshot.diagnose(root, item, anchor, axis, affecting, exercise);
    }, nullptr);
    return result;
}

BOOL DarlingLayoutHasAmbiguity(id item, NSLayoutAnchor *anchor) {
    return diagnose(item, anchor, -1, nil, false);
}

void DarlingLayoutExerciseAmbiguity(id view) {
    diagnose(view, nil, -1, nil, true);
}

NSArray *DarlingLayoutAffectingConstraints(id item, NSLayoutAnchor *anchor, NSInteger axis) {
    NSMutableArray *result = [NSMutableArray array];
    diagnose(item, anchor, axis, result, false);
    return [NSArray arrayWithArray:result];
}

void DarlingLayoutInputsChangedInTree(id contentView) {
    uint64_t generation = __atomic_add_fetch(&layoutGeneration, 1, __ATOMIC_RELAXED);
    advance(&structuralGeneration, generation);
    // A view in no window is in no window's fit. A window whose content view has no engines has not been fitted yet.
    _DarlingLayoutEngines *engines = contentView ? layoutEngines(contentView, false) : nil;
    if (engines != nil)
        advance(&engines->windowFitStructural, generation);
}

uint64_t DarlingLayoutLastGeneration(id root, DarlingLayoutKind kind) {
    _DarlingLayoutEngines *engines = layoutEngines(root, false);
    return engines ? engines->generations[kind] : 0;
}

void DarlingLayoutSetLastGeneration(id root, DarlingLayoutKind kind, uint64_t generation) {
    layoutEngines(root, true)->generations[kind] = generation;
}

DarlingLayoutSolveCounts DarlingLayoutSolveStatistics(id root, DarlingLayoutKind kind) {
    _DarlingLayoutEngines *engines = layoutEngines(root, false);
    Engine *engine = engines ? (kind == DarlingLayoutKindLayout ? engines->layout : engines->fit) : nullptr;
    DarlingLayoutSolveCounts none = {0, 0, 0, 0};
    return engine ? engine->solveCounts() : none;
}

BOOL DarlingLayoutPassNeeded(id root, DarlingLayoutKind kind) {
    uint64_t current = DarlingLayoutGeneration();
    _DarlingLayoutEngines *engines = layoutEngines(root, false);
    uint64_t last = engines ? engines->generations[kind] : 0;
    if (last == current)
        return NO;
    Engine *engine = engines ? (kind == DarlingLayoutKindLayout ? engines->layout : engines->fit) : nullptr;
    uint64_t structural = __atomic_load_n(kind == DarlingLayoutKindLayout ? &structuralGeneration : &fitStructuralGeneration,
                                          __ATOMIC_RELAXED);
    if (kind == DarlingLayoutKindWindowFit && engines != nil)
        structural = std::max(structural, __atomic_load_n(&engines->windowFitStructural, __ATOMIC_RELAXED));
    if (engine == nullptr || structural > last ||
        !engine->intrinsicSizesUnchanged(root, last))
        return YES;
    engines->generations[kind] = current;
    return NO;
}

BOOL DarlingLayoutSizesUnchanged(id root, uint64_t since) {
    _DarlingLayoutEngines *engines = layoutEngines(root, false);
    return engines != nil && engines->layout != nullptr && engines->layout->intrinsicSizesUnchanged(root, since);
}

BOOL DarlingLayoutViewAnswersAsRead(id view, id root) {
    _DarlingLayoutEngines *engines = layoutEngines(root, false);
    return engines != nil && engines->layout != nullptr && engines->layout->answerOf(view) == Engine::Same;
}

NSSize DarlingLayoutFittingSize(id root) {
    bool temporary;
    Engine *engine = engineFor(root, Engine::FitMode, &temporary);
    NSSize result = NSZeroSize;
    std::string message;
    // Without a window there is no size to settle widths at: macOS 26.7.3 wraps at the width the last layout gave.
    LayoutView view = (LayoutView)root;
    bool inWindow = [view respondsToSelector:@selector(window)] && [view window] != nil;
    if (!DarlingLayoutUnlessException([&] {
            engine->fit(root, NSZeroSize, NSLayoutPriorityFittingSizeCompression, false, &result, 0, inWindow, !inWindow);
        }, &message)) {
        NSLog(@"Unable to simultaneously satisfy constraints: %s", message.c_str());
        result = NSZeroSize;
    }
    if (temporary) delete engine;
    else engine->forgetReads();
    return result;
}

NSSize DarlingLayoutSizeFitting(id root, NSSize target, float horizontalPriority, float verticalPriority) {
    bool temporary;
    Engine *engine = engineFor(root, Engine::FitMode, &temporary);
    NSSize result = NSZeroSize;
    std::string message;
    // A priority of required or more would make a conflict with the content unsolvable.
    double horizontal = std::max(1.0, std::min(999.0, (double)horizontalPriority));
    double vertical = std::max(1.0, std::min(999.0, (double)verticalPriority));
    if (!DarlingLayoutUnlessException([&] {
            engine->fit(root, target, horizontal, false, &result, vertical);
        }, &message)) {
        NSLog(@"Unable to simultaneously satisfy constraints: %s", message.c_str());
        result = NSZeroSize;
    }
    if (temporary) delete engine;
    else engine->forgetReads();
    return result;
}

NSSize DarlingLayoutMaxFittingSize(id root) {
    bool temporary;
    Engine *engine = engineFor(root, Engine::FitMode, &temporary);
    NSSize result = NSZeroSize;
    std::string message;
    if (!DarlingLayoutUnlessException([&] {
            engine->fit(root, NSMakeSize(10000.0, 10000.0), NSLayoutPriorityFittingSizeCompression, false, &result);
        }, &message)) {
        NSLog(@"Unable to simultaneously satisfy constraints: %s", message.c_str());
        result = NSZeroSize;
    }
    if (temporary) delete engine;
    else engine->forgetReads();
    return result;
}

static void layoutSubtree(id root, bool setFrames) {
    bool temporary;
    Engine *engine = engineFor(root, Engine::LayoutMode, &temporary);
    std::string message;
    if (!DarlingLayoutUnlessException([&] { engine->layout(root, setFrames); }, &message))
        NSLog(@"Unable to simultaneously satisfy constraints: %s", message.c_str());
    if (temporary) delete engine;
}

void DarlingLayoutSubtree(id root) {
    layoutSubtree(root, true);
}

void DarlingLayoutSolveSubtree(id root) {
    layoutSubtree(root, false);
}

BOOL DarlingLayoutSolvedSize(id view, id root, NSSize *size) {
    _DarlingLayoutEngines *engines = layoutEngines(root, false);
    return engines != nil && engines->layout != nullptr && engines->layout->solvedSize(view, size);
}

NSSize DarlingLayoutPreferredSize(id root, NSSize currentSize) {
    bool temporary;
    Engine *engine = engineFor(root, Engine::FitMode, &temporary);
    NSSize result = currentSize;
    // The layout pass that follows reports the unsatisfiable constraints.
    if (!DarlingLayoutUnlessException([&] {
            if (!engine->fit(root, currentSize, NSLayoutPriorityWindowSizeStayPut, true, &result))
                result = currentSize;
        }, nullptr))
        result = currentSize;
    if (temporary) delete engine;
    return result;
}
