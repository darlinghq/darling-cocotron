#import "DarlingLayoutEngine.h"
#import "DarlingLayoutItem.h"
#import <AppKit/NSLayoutConstraint.h>
#import "NSLayoutConstraintInternal.h"
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#include "third_party/kiwi/kiwi.h"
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
static LayoutView viewBeingPlaced;

static void advance(uint64_t *marker, uint64_t generation) {
    uint64_t seen = __atomic_load_n(marker, __ATOMIC_RELAXED);
    while (seen < generation &&
           !__atomic_compare_exchange_n(marker, &seen, generation, false, __ATOMIC_RELAXED, __ATOMIC_RELAXED))
        ;
}

void DarlingLayoutInputsChanged(void) {
    uint64_t generation = __atomic_add_fetch(&layoutGeneration, 1, __ATOMIC_RELAXED);
    advance(&structuralGeneration, generation);
    advance(&fitStructuralGeneration, generation);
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

struct Geometry {
    kiwi::Variable x, y, width, height;
    ViewReads reads;
    bool isGuide = false;
};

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

// Whether an optional constraint is met by the solver's current values.
bool satisfied(const kiwi::Constraint &constraint) {
    double residual = constraint.expression().value();
    return kiwi::impl::nearZero(residual) ||
        (constraint.op() == kiwi::OP_LE && residual < 0) ||
        (constraint.op() == kiwi::OP_GE && residual > 0);
}

// A constraint solver for one view's subtree that is kept from one pass to the next. Each pass
// derives all constraints from the views again and compares them with the ones the solver was
// made with.
//
// Optional constraints are met by priority: a lower priority never at the expense of a higher
// one, so each priority is solved after the one above it, with that one fixed at what it reached.
// The solver keeps those fixes, one set per priority. A pass whose required constraints and root
// size are those of the last rebuild keeps the priorities from the top down to the first one whose
// constraints changed, and solves only the ones below; a pass that changed none of them does not
// touch the solver. When the required constraints or the root size changed (a window being
// resized, a view added), the solver is made again, because every priority was solved on top of them.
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
        if ([constraints count] == 0) { pass.done = true; return; }
        solve();
        if (setFrames)
            applyResults();
        pass.done = true;
    }

    // The size the last layout solve gave the view. False if that solve did not size it.
    bool solvedSize(LayoutView view, NSSize *size) const {
        auto found = geometry.find(view);
        if (busy || !solved || found == geometry.end())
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
            if (onlyWithConstraints && [constraints count] == 0) { pass.done = true; return false; }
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
            Geometry &g = geometry.at(root);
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
        return intrinsicSizesKnown && !busy && unchangedSince(view, since);
    }

    enum Answer { Unseen, Same, Changed };
    // What the view's intrinsic size and the other things the last pass read from it are now, against what the pass
    // read. Unseen when the pass read no intrinsic size from it (the root of a pass, a view whose size nothing asks
    // for). Changed when it answers another thing, and also while a pass is running or when the last one did not run
    // to its end: nothing is known then.
    Answer answerOf(LayoutView view) {
        auto found = geometry.find(view);
        if (found == geometry.end())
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
    std::map<id, Geometry> geometry;
    // The optional constraints of one priority, and what the solver holds for them once they are solved:
    // satisfied ones as required constraints, unsatisfied ones as equalities at the residual they were left with.
    // The weight scales the constraint's error against the others of its priority (NSLayoutConstraint -_tierWeight).
    struct Soft { Key key; kiwi::Constraint constraint; double weight; };
    struct Tier { double priority; std::vector<Soft> items; std::vector<kiwi::Constraint> frozen; };
    // The solved priorities, highest first; the solver holds them on top of the last rebuild's required constraints.
    std::vector<Tier> tiers;
    bool solved = false;
    DarlingLayoutSolveCounts counts = {0, 0, 0, 0};
    // Whether the reads in the geometry are those of the last pass, which ran to its end.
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
    std::vector<LayoutView > traversal;
    std::vector<int> subtreeEnd;
    std::vector<LayoutGuide > guides;
    std::set<id> seen;
    NSMutableArray *constraints = nil;
    struct Item { Key key; kiwi::Constraint constraint; NSLayoutConstraint *source; };
    std::vector<Item> required;
    std::vector<kiwi::Constraint> rootSize;
    std::map<double, std::vector<Soft>, std::greater<double>> optional;
    id generatedOwner = nil;
    int generatedOrdinal = 0;
    NSSize target = NSZeroSize;
    double targetPriority = 0, verticalTargetPriority = 0;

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
            engine.intrinsicSizesKnown = done;
            if (!done)
                engine.reset();
            engine.end();
            engine.busy = false;
        }
    };

    bool hasWrappingViews() const {
        for (LayoutView view : traversal)
            if ([view respondsToSelector:@selector(_intrinsicContentSizeForLayoutWidth:)] && [view _wrapsAtLayoutWidth])
                return true;
        return false;
    }

    // Returns whether the solved widths wrap any view's text to another height than the pass used.
    bool wrapAtSolvedWidths() {
        bool changed = false;
        for (LayoutView view : traversal) {
            Geometry &g = geometry.at(view);
            if (!g.reads.intrinsic || ![view respondsToSelector:@selector(_intrinsicContentSizeForLayoutWidth:)])
                continue;
            double width = g.width.value(), natural = g.reads.intrinsicSize.width;
            NSEdgeInsets insets = g.reads.alignmentInsets;
            // The epsilon is the solver's rounding error; any less than the natural width may wrap. 0 is unwrapped.
            bool narrower = natural == noIntrinsicMetric || width - insets.left - insets.right < natural - 1e-6;
            CGFloat wrap = narrower ? width : 0;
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
        for (auto &entry : geometry) entry.second.reads = ViewReads();
        root = view;
        constraints = [[NSMutableArray alloc] init];
        collect(root);
    }

    void end() {
        // Items that left the subtree are dropped from geometry; solveIncrementalRequired resets the
        // solver once enough dead variables accumulate in kiwi's m_vars.
        for (auto entry = geometry.begin(); entry != geometry.end();) {
            if (seen.count(entry->first)) ++entry;
            else {
                if (solved) ++deadGeometryCount;
                entry = geometry.erase(entry);
            }
        }
        [constraints release];
        constraints = nil;
        root = nil;
        traversal.clear(); subtreeEnd.clear(); guides.clear(); seen.clear();
        required.clear(); rootSize.clear(); optional.clear();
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

    bool unchangedSince(LayoutView view, uint64_t since) {
        if ([view _intrinsicInvalidatedAt] > since) {
            auto found = geometry.find(view);
            if (found == geometry.end())
                return false;
            const ViewReads &read = found->second.reads;
            // A frame an application sets on a view the pass sized stays until a pass is made for another reason, as far as it
            // only moves an origin that no constraint mentions: nothing depends on that origin. A new size, or an origin the
            // constraints decide, is solved or laid out by the next pass (the view's own -layout and the placing of its subviews
            // follow its size, and in an unflipped superview the height also sets where its top edge is).
            // A view the solver sizes that the pass did not place (it ran without constraints) is laid out again.
            bool solverSized = mode == LayoutMode && ![view translatesAutoresizingMaskIntoConstraints] && geometry.count([view superview]);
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
        NSArray *children = [view subviews];
        for (NSUInteger i = 0; i < [children count]; i++)
            if (!unchangedSince([children objectAtIndex:i], since))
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

    void collectGuides(NSArray *viewGuides) {
        for (NSUInteger i = 0; i < [viewGuides count]; i++) {
            LayoutGuide guide = [viewGuides objectAtIndex:i];
            geometry[guide].isGuide = true;
            seen.insert(guide);
            guides.push_back(guide);
        }
    }

    // Whether a view inside another's subtree has a pass of its own for its contents.
    static bool isAlone(LayoutView view) {
        return [view respondsToSelector:@selector(_layoutIsAlone)] && [view _layoutIsAlone];
    }

    void collect(LayoutView view) {
        geometry[view].isGuide = false;
        seen.insert(view);
        size_t myIndex = traversal.size();
        traversal.push_back(view);
        subtreeEnd.push_back((int)myIndex + 1);
        if (view != root && isAlone(view))
            return; // only its frame counts here
        [constraints addObjectsFromArray:[view constraints]];
        [constraints addObjectsFromArray:[view _layoutEngineConstraints]];
        collectGuides([view layoutGuides]);
        collectGuides([view _layoutEngineGuides]);
        NSArray *children = [view subviews];
        for (NSUInteger i = 0; i < [children count]; i++) collect([children objectAtIndex:i]);
        subtreeEnd[myIndex] = (int)traversal.size();
    }

    // Maps a rectangle in the root's coordinates to the solver's.
    NSRect solverRect(NSRect rect) const {
        if (![root _layoutIsFlipped])
            rect.origin.y = NSMaxY([root bounds]) - NSMaxY(rect);
        return rect;
    }

    // The item an attribute of an item stands for in a constraint with another one.
    static id standIn(id item, NSInteger attr, id other) {
        if (![item respondsToSelector:@selector(_layoutItemForAttribute:inConstraintWithItem:)])
            return item;
        return [(LayoutView)item _layoutItemForAttribute:attr inConstraintWithItem:other];
    }

    // The edges and sizes layout constraints refer to are those of the view's
    // alignment rectangle: the frame less the alignment insets.
    kiwi::Expression attribute(id item, NSInteger attr) {
        auto found = geometry.find(item);
        if (found == geometry.end() || !seen.count(item))
            [NSException raise:NSInvalidArgumentException format:@"Layout item is outside the view tree: %@", item];
        Geometry &g = found->second;
        bool isGuide = g.isGuide;
        LayoutView view = isGuide ? (LayoutView)[(LayoutGuide)item owningView] : (LayoutView)item;
        if (attr == NSLayoutAttributeLeading || attr == NSLayoutAttributeTrailing) {
            bool rtl = [view _layoutIsRightToLeft];
            if (attr == NSLayoutAttributeLeading)
                attr = rtl ? NSLayoutAttributeRight : NSLayoutAttributeLeft;
            else
                attr = rtl ? NSLayoutAttributeLeft : NSLayoutAttributeRight;
        }
        if (attr >= DarlingLayoutAttributeLeftMargin && attr <= DarlingLayoutAttributeCenterYWithinMargins) {
            if (attr == DarlingLayoutAttributeLeadingMargin || attr == DarlingLayoutAttributeTrailingMargin)
                attr = ([view _layoutIsRightToLeft] == (attr == DarlingLayoutAttributeLeadingMargin))
                        ? DarlingLayoutAttributeRightMargin : DarlingLayoutAttributeLeftMargin;
            // A guide has no margins: its margin attributes are its edges.
            NSEdgeInsets margins = NSEdgeInsetsMake(0, 0, 0, 0);
            if (!isGuide && [view respondsToSelector:@selector(_layoutMargins)]) {
                margins = [view _layoutMargins];
                g.reads.margins = true;
                g.reads.layoutMargins = margins;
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
        NSEdgeInsets insets = isGuide ? NSEdgeInsetsMake(0, 0, 0, 0) : [view alignmentRectInsets];
        if (!isGuide) {
            g.reads.insets = true;
            g.reads.alignmentInsets = insets;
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
            g.reads.firstBaseline = true;
            g.reads.firstBaselineOffset = [view _layoutFirstBaselineOffsetFromTop];
            return above + g.reads.firstBaselineOffset;
        case NSLayoutAttributeLastBaseline:
            if (isGuide) break;
            g.reads.lastBaseline = true;
            g.reads.lastBaselineOffset = [view _layoutLastBaselineOffsetFromBottom];
            return below - g.reads.lastBaselineOffset;
        default:
            break;
        }
        [NSException raise:NSInvalidArgumentException format:@"Unsupported layout attribute: %ld", (long)attr];
        return kiwi::Expression();
    }

    // The distance between two anchors (-anchorWithOffsetToAnchor:).
    kiwi::Expression distance(NSLayoutAnchor *anchor) {
        NSLayoutAnchor *start = [anchor _distanceStart], *end = [anchor _distanceEnd];
        return attribute(standIn([end item], [end attribute], [start item]), [end attribute]) -
               attribute(standIn([start item], [start attribute], [end item]), [start attribute]);
    }

    // Records a constraint of the pass; an optional one has its priority as strength. `source`
    // is the constraint it stands for, nil for a generated one.
    void add(const kiwi::Constraint &constraint, NSLayoutConstraint *source = nil) {
        Key key = source ? Key{source, 0} : Key{generatedOwner, generatedOrdinal++};
        if (constraint.strength() == kiwi::strength::required) {
            required.push_back(Item{key, constraint, source});
        } else {
            optional[constraint.strength()].push_back(Soft{key, constraint, source ? [source _tierWeight] : 1.0});
        }
    }

    void intrinsic(LayoutView view, Geometry &g) {
        NSSize size = [view _intrinsicContentSizeForLayout];
        NSEdgeInsets insets = [view alignmentRectInsets];
        g.reads.intrinsic = true;
        g.reads.intrinsicSize = size;
        // What was read stays the frame's answer, which decides when to solve again; a fit solves with its own.
        if (mode == FitMode && !atFrameWidths && [view respondsToSelector:@selector(_intrinsicContentSizeForLayoutWidth:)]) {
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
        g.reads.insets = true;
        g.reads.alignmentInsets = insets;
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
            double hugging = [view _layoutHuggingPriorityForAxis:axis];
            double compression = [view _layoutCompressionPriorityForAxis:axis];
            add((dimensions[axis] <= values[axis]) | hugging);
            add((dimensions[axis] >= values[axis]) | compression);
        }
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

    void autoresizing(LayoutView view, Geometry &g) {
        LayoutView parent = (LayoutView)[view superview];
        Geometry &p = geometry.at(parent);
        NSRect frame = frameForLayout(view);
        NSRect bounds = [parent bounds];
        NSUInteger mask = [view autoresizingMask];
        double lowX = frame.origin.x - bounds.origin.x;
        autoresizingAxis(g.x - p.x, g.width, p.x + p.width - g.x - g.width, p.width,
                         lowX, frame.size.width, bounds.size.width - lowX - frame.size.width,
                         mask & FlexibleMinX, mask & FlexibleWidth, mask & FlexibleMaxX);
        double nearY = frame.origin.y - bounds.origin.y;
        double farY = bounds.size.height - nearY - frame.size.height;
        // The solver's y axis runs downwards: in an unflipped superview, minY is at the bottom
        // (p.y + p.height - g.y - g.height) and maxY is at the top (g.y - p.y).
        if ([parent _layoutIsFlipped])
            autoresizingAxis(g.y - p.y, g.height, p.y + p.height - g.y - g.height, p.height,
                             nearY, frame.size.height, farY,
                             mask & FlexibleMinY, mask & FlexibleHeight, mask & FlexibleMaxY);
        else
            autoresizingAxis(p.y + p.height - g.y - g.height, g.height, g.y - p.y, p.height,
                             nearY, frame.size.height, farY,
                             mask & FlexibleMinY, mask & FlexibleHeight, mask & FlexibleMaxY);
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
    bool isAutoresizingConstraint(const Key &key) const {
        // The owner of a generated key is a view or a guide; a constraint's key is the constraint.
        id owner = (id)key.owner;
        if (owner == root)
            return false;
        auto found = geometry.find(owner);
        return found != geometry.end() && seen.count(owner) && !found->second.isGuide &&
               [(LayoutView)owner translatesAutoresizingMaskIntoConstraints];
    }

    void keepUndeterminedOrigins() {
        std::map<id, int> itemIndex;
        std::map<kiwi::Variable, int> xVar, yVar;
        std::vector<int> ownerIdx;
        auto addItemIndex = [&](id item, int owner) {
            int idx = (int)itemIndex.size();
            itemIndex[item] = idx;
            ownerIdx.push_back(owner);
            const Geometry &g = geometry.at(item);
            xVar[g.x] = idx;
            yVar[g.y] = idx;
        };
        for (LayoutView view : traversal) addItemIndex(view, (int)itemIndex.size());
        for (LayoutGuide guide : guides) addItemIndex(guide, itemIndex.at([(LayoutGuide)guide owningView]));
        int rootIdx = itemIndex.at(root);
        int itemCount = (int)itemIndex.size();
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
        // Connected components on X/Y across all constraints (including autoresizing constraints, which
        // propagate anchoring through TAMIC=YES ancestors). A term sum != 0 pins the component absolutely
        // to the solver coordinate system, so we join it with rootIdx.
        auto connectAxes = [&](const kiwi::Constraint &constraint) {
            std::map<int, double> xCoeff, yCoeff;
            for (const kiwi::Term &term : constraint.expression().terms()) {
                auto xIt = xVar.find(term.variable());
                if (xIt != xVar.end()) xCoeff[xIt->second] += term.coefficient();
                auto yIt = yVar.find(term.variable());
                if (yIt != yVar.end()) yCoeff[yIt->second] += term.coefficient();
            }
            auto connectAxis = [&](std::vector<int> &uf, const std::map<int, double> &coeffs) {
                int first = -1;
                double sum = 0;
                for (const auto &entry : coeffs) {
                    if (std::fabs(entry.second) <= 1e-9) continue;
                    if (first < 0) first = entry.first;
                    else unite(uf, first, entry.first);
                    sum += entry.second;
                }
                if (first >= 0 && std::fabs(sum) > 1e-9)
                    unite(uf, first, rootIdx);
            };
            connectAxis(ufX, xCoeff);
            connectAxis(ufY, yCoeff);
        };
        for (const Item &item : required) connectAxes(item.constraint);
        for (const auto &tier : optional)
            for (const Soft &item : tier.second) connectAxes(item.constraint);

        // Only skip future re-layout on kept origin moves when every item in the component
        // belongs to the kept view's own subtree (a sibling/external view would otherwise be stranded).
        std::vector<int> minOwnerX(itemCount), maxOwnerX(itemCount);
        std::vector<int> minOwnerY(itemCount), maxOwnerY(itemCount);
        for (int i = 0; i < itemCount; ++i) {
            minOwnerX[i] = maxOwnerX[i] = ownerIdx[i];
            minOwnerY[i] = maxOwnerY[i] = ownerIdx[i];
        }
        for (int i = 0; i < itemCount; ++i) {
            int rx = findRoot(ufX, i), ry = findRoot(ufY, i);
            int o = ownerIdx[i];
            if (o < minOwnerX[rx]) minOwnerX[rx] = o;
            if (o > maxOwnerX[rx]) maxOwnerX[rx] = o;
            if (o < minOwnerY[ry]) minOwnerY[ry] = o;
            if (o > maxOwnerY[ry]) maxOwnerY[ry] = o;
        }

        std::vector<kiwi::Variable> mentioned;
        auto mention = [&](const Key &key, const kiwi::Constraint &constraint) {
            if (isAutoresizingConstraint(key)) return;
            for (const kiwi::Term &term : constraint.expression().terms())
                if (term.coefficient() != 0) mentioned.push_back(term.variable());
        };
        for (const Item &item : required) mention(item.key, item.constraint);
        for (const auto &tier : optional)
            for (const Soft &item : tier.second) mention(item.key, item.constraint);
        std::sort(mentioned.begin(), mentioned.end());
        auto mentions = [&](const kiwi::Variable &v) {
            auto range = std::equal_range(mentioned.begin(), mentioned.end(), v);
            return range.second - range.first;
        };
        // The constraints that decide the height of each view the solver sizes (see above), found by the coefficients on the
        // view's y and height variables of each constraint, and the view each item's variables are placed in.
        std::map<kiwi::Variable, std::pair<LayoutView , bool>> tracked;
        std::map<kiwi::Variable, LayoutView > placedIn;
        for (auto &entry : geometry) {
            // Items that left the subtree since the last pass are erased when this pass ends; they may be freed already.
            if (!seen.count(entry.first)) continue;
            id item = entry.first;
            bool isGuide = entry.second.isGuide;
            LayoutView view = isGuide ? (LayoutView)[(LayoutGuide)item owningView] : (LayoutView)item;
            Geometry &g = entry.second;
            LayoutView within = isGuide ? view : [view superview];
            placedIn[g.x] = within; placedIn[g.y] = within; placedIn[g.width] = within; placedIn[g.height] = within;
            if (!isGuide && view != root && ![view translatesAutoresizingMaskIntoConstraints]) {
                tracked[g.y] = {view, false};
                tracked[g.height] = {view, true};
            }
        }
        std::map<LayoutView , long> decidedHeight;
        auto consider = [&](const Key &key, const kiwi::Constraint &constraint) {
            // A subview's generated autoresizing constraints are local to the parent and never decide its height.
            if (isAutoresizingConstraint(key)) return;
            std::map<LayoutView , std::pair<double, double>> coefficients;
            std::set<LayoutView > hosts;
            for (const kiwi::Term &term : constraint.expression().terms()) {
                auto placed = placedIn.find(term.variable());
                if (placed != placedIn.end()) hosts.insert(placed->second);
                auto found = tracked.find(term.variable());
                if (found == tracked.end()) continue;
                double &c = found->second.second ? coefficients[found->second.first].second : coefficients[found->second.first].first;
                c += term.coefficient();
            }
            for (const auto &entry : coefficients) {
                LayoutView view = entry.first;
                double onY = std::fabs(entry.second.first), onHeight = std::fabs(entry.second.second);
                // A constraint between the view and one of its own subviews or layout guides names the view's edges in
                // the view's own space; any other names them in its superview's space. The edge that is not the origin
                // edge of that space (and the centre) is origin + height: the bottom edge in a flipped space, the top
                // edge in an unflipped one.
                bool flippedSpace = hosts.count(view) ? [view _layoutIsFlipped] : [(LayoutView)[view superview] _layoutIsFlipped];
                bool decides = flippedSpace ? onHeight > 1e-9 : std::fabs(onY - onHeight) > 1e-9;
                if (decides) decidedHeight[view]++;
            }
        };
        for (const Item &item : required) consider(item.key, item.constraint);
        for (const auto &tier : optional)
            for (const Soft &item : tier.second) consider(item.key, item.constraint);
        for (LayoutView view : traversal) {
            if (view == root || [view translatesAutoresizingMaskIntoConstraints]) continue;
            Geometry &g = geometry.at(view);
            int viewIdx = itemIndex.at(view);
            int compX = findRoot(ufX, viewIdx), compY = findRoot(ufY, viewIdx);
            bool keepX = compX != findRoot(ufX, rootIdx);
            bool keepY = compY != findRoot(ufY, rootIdx);
            bool selfContainedX = minOwnerX[compX] >= viewIdx && maxOwnerX[compX] < subtreeEnd[viewIdx];
            bool selfContainedY = minOwnerY[compY] >= viewIdx && maxOwnerY[compY] < subtreeEnd[viewIdx];
            // The floor of build() is the one mention of a size nothing else constrains.
            bool keepWidth = mentions(g.width) == 1;
            bool keepHeight = decidedHeight[view] == 1;
            if (!keepX && !keepY && !keepWidth && !keepHeight) continue;
            LayoutView parent = (LayoutView)[view superview];
            Geometry &p = geometry.at(parent);
            int parentIdx = itemIndex.at(parent);
            // The inverse of applyResults: the frame less the parent's bounds origin, which a clip view does not add.
            NSPoint offset = [parent _layoutIgnoresBoundsOrigin] ? NSZeroPoint : [parent bounds].origin;
            NSPoint origin = frameForLayout(view).origin;
            origin = NSMakePoint(origin.x - offset.x, origin.y - offset.y);
            generatedOwner = view;
            generatedOrdinal = 500;
            if (keepX) {
                add(g.x - p.x == origin.x);
                unite(ufX, viewIdx, parentIdx);
            }
            if (keepY) {
                if ([parent _layoutIsFlipped])
                    add(g.y - p.y == origin.y);
                else
                    add(p.y + p.height - g.y - g.height == origin.y);
                unite(ufY, viewIdx, parentIdx);
            }
            if (keepWidth)
                add(g.width == std::max<double>(0, frameForLayout(view).size.width));
            if (keepHeight)
                add(g.height == std::max<double>(0, frameForLayout(view).size.height));
            g.reads.keptX = keepX && selfContainedX; g.reads.keptY = keepY && selfContainedY;
        }
        generatedOwner = nil;
    }

    void build() {
        for (LayoutView view : traversal) {
            Geometry &g = geometry.at(view);
            generatedOwner = view;
            generatedOrdinal = 0;
            if (view == root) {
                if (mode == FitMode) {
                    add(g.x == 0.0); add(g.y == 0.0);
                    add(g.width >= 0.0); add(g.height >= 0.0);
                    intrinsic(view, g);
                } else {
                    NSRect bounds = [root bounds];
                    add(g.x == bounds.origin.x); add(g.y == ([root _layoutIsFlipped] ? bounds.origin.y : 0.0));
                    // The pass holds the root at its bounds unless the root has a required constraint on its own size
                    // (height == 15 on a view that lays itself out while its frame says another height): that
                    // one wins in the solve, so the subviews follow it, and the root's frame stays as it is.
                    // Evidence (tier 2): macOS 26.1 probe X2, no conflict logged, root frame 100x40 kept and a subview
                    // pinned to its four edges ends 100x15.
                    // Test: tests/appkit-layout-root-own-size-constraint.m
                    // Only an equality on the root's width or height, with no other item, decides the root's size; an
                    // inequality or an edge leaves the bounds pin required (macOS X2 measured equalities only).
                    bool widthYields = false, heightYields = false;
                    // no for...in: the ppc slice has no fast enumeration
                    for (NSUInteger index = 0; index < [constraints count]; index++) {
                        NSLayoutConstraint *own = [constraints objectAtIndex: index];
                        if (![own isActive] || [own priority] != NSLayoutPriorityRequired || [own relation] != NSLayoutRelationEqual ||
                            [own firstItem] != root || ([own secondItem] != nil && [own secondItem] != root))
                            continue;
                        if ([own firstAttribute] == NSLayoutAttributeWidth) widthYields = true;
                        if ([own firstAttribute] == NSLayoutAttributeHeight) heightYields = true;
                    }
                    rootSize.push_back((g.width == limited(bounds.size.width, DarlingLayoutConstantLimit)) | (widthYields ? kiwi::strength::strong : kiwi::strength::required));
                    rootSize.push_back((g.height == limited(bounds.size.height, DarlingLayoutConstantLimit)) | (heightYields ? kiwi::strength::strong : kiwi::strength::required));
                }
            } else if ([view translatesAutoresizingMaskIntoConstraints] && [view superview] &&
                       seen.count([view superview])) {
                autoresizing(view, g);
            } else if ([view translatesAutoresizingMaskIntoConstraints]) {
                NSRect frame = solverRect([view convertRect:[view bounds] toView:root]);
                add(g.x == frame.origin.x); add(g.y == frame.origin.y);
                add(g.width == frame.size.width); add(g.height == frame.size.height);
            } else {
                add(g.width >= 0.0); add(g.height >= 0.0);
                intrinsic(view, g);
            }
        }
        std::set<id> floorless;
        for (LayoutGuide guide : guides) {
            Geometry &g = geometry.at(guide);
            generatedOwner = guide;
            generatedOrdinal = 0;
            if (![guide respondsToSelector:@selector(_layoutHasSizeFloor)] || [(LayoutGuide)guide _layoutHasSizeFloor]) {
                add(g.width >= 0.0); add(g.height >= 0.0);
            } else
                floorless.insert(guide);
        }
        generatedOwner = nil;
        // Of conflicting required constraints the later one breaks, so the edges of a floorless guide go last, in the
        // order that keeps what macOS 26.7.3 keeps: bottom over top, left over right.
        if (!floorless.empty())
            for (NSLayoutAttribute edge : {NSLayoutAttributeBottom, NSLayoutAttributeLeft, NSLayoutAttributeTop, NSLayoutAttributeRight})
                for (NSUInteger i = 0, end = [constraints count]; i < end; i++) {
                    NSLayoutConstraint *constraint = [constraints objectAtIndex:i];
                    id first = [constraint firstItem], second = [constraint secondItem];
                    id guide = floorless.count(first) ? first : second, other = guide == first ? second : first;
                    if ([constraint firstAttribute] != edge || !floorless.count(guide) || other != [(LayoutGuide)guide owningView])
                        continue;
                    [constraints addObject:constraint];
                    [constraints removeObjectAtIndex:i--];
                    --end;
                }
        for (NSUInteger i = 0; i < [constraints count]; i++) {
            NSLayoutConstraint *constraint = [constraints objectAtIndex:i];
            if (![constraint isActive]) continue;
            double priority = [constraint priority];
            if (!std::isfinite(priority) || priority <= 0 || priority > NSLayoutPriorityRequired)
                [NSException raise:NSInvalidArgumentException format:@"Invalid layout priority: %@", constraint];
            double strength = priority == NSLayoutPriorityRequired ? kiwi::strength::required : priority;
            id first = [constraint _solverItem], second = [constraint secondItem];
            NSLayoutAnchor *firstDistance = [constraint _firstDistance], *secondDistance = [constraint _secondDistance];
            kiwi::Expression expression = firstDistance ? distance(firstDistance)
                                                        : attribute(standIn(first, [constraint _solverAttribute], second),
                                                                    [constraint _solverAttribute]);
            if (second)
                expression = expression - attribute(standIn(second, [constraint secondAttribute], first),
                                                    [constraint secondAttribute]) * [constraint multiplier];
            else if (secondDistance)
                expression = expression - distance(secondDistance) * [constraint multiplier];
            expression = expression - [constraint constant];
            switch ([constraint relation]) {
            case NSLayoutRelationEqual: add((expression == 0.0) | strength, constraint); break;
            case NSLayoutRelationLessThanOrEqual: add((expression <= 0.0) | strength, constraint); break;
            case NSLayoutRelationGreaterThanOrEqual: add((expression >= 0.0) | strength, constraint); break;
            default: [NSException raise:NSInvalidArgumentException format:@"Invalid constraint relation: %@", constraint];
            }
        }
        keepUndeterminedOrigins();
        if (mode == FitMode) {
            Geometry &g = geometry.at(root);
            generatedOwner = root;
            generatedOrdinal = 1000;
            add((g.width == (double)target.width) | targetPriority);
            add((g.height == (double)target.height) | verticalTargetPriority);
        }
    }

    void solve() {
        build();
        ++counts.passes;
        // Rounding errors add up in a solver that is changed in place. When that makes it fail, the pass is solved with a
        // new one: leaving the views at the frames of an earlier pass would last until something else changes.
        bool updated = false;
        if (solved && !DarlingLayoutUnlessException([&] { updated = updateInPlace(); }, nullptr))
            updated = false;
        if (!updated)
            solveFromScratch();
    }

    // Returns false when the solver is to be made again.
    bool updateInPlace() {
        if (sameRequired()) {
            solveChangedTiers();
            return true;
        }
        return broken.empty() && solveIncrementalRequired();
    }

    // Whether this pass's required constraints are those of the last full rebuild.
    bool sameRequired() const {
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
        size_t departed = geometry.size() > seen.size() ? geometry.size() - seen.size() : 0;
        size_t deadLimit = seen.size() / 4;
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
        std::vector<std::pair<LayoutView , NSRect>> frames;
        for (LayoutView view : traversal) {
            if (view == root || [view translatesAutoresizingMaskIntoConstraints]) continue;
            Geometry &g = geometry.at(view);
            LayoutView parent = (LayoutView)[view superview];
            Geometry &p = geometry.at(parent);
            NSRect relative = NSMakeRect(g.x.value() - p.x.value(), g.y.value() - p.y.value(),
                                         g.width.value(), g.height.value());
            if (![parent _layoutIsFlipped])
                relative.origin.y = p.height.value() - relative.origin.y - relative.size.height;
            // A clip view's bounds origin is its scroll position, which is no layout input: the view
            // it scrolls keeps its frame, or every layout pass would scroll the document back.
            // Test: tests/appkit-layout-clipview-document-keeps-frame.m
            if (![parent _layoutIgnoresBoundsOrigin]) {
                relative.origin.x += [parent bounds].origin.x;
                relative.origin.y += [parent bounds].origin.y;
            }
            frames.push_back(std::make_pair(view, relative));
        }
        NSMutableArray *keep = [NSMutableArray arrayWithCapacity:frames.size()];
        for (auto &entry : frames) [keep addObject:entry.first];
        for (auto &entry : frames) {
            // The frames set here are the result of this pass, not new input to the next one.
            LayoutView previous = viewBeingPlaced;
            viewBeingPlaced = entry.first;
            NSRect before = placedFrame(entry.first);
            @try {
                placeAt(entry.first, entry.second);
            } @finally {
                viewBeingPlaced = previous;
            }
            ViewReads &reads = geometry.at(entry.first).reads;
            reads.placed = true;
            reads.applied = placedFrame(entry.first);
            // QUIRK: the superview's -layout runs after a pass gave a view that translates no autoresizing mask a
            // new frame, also when nothing else marked the superview. Not documented. Evidence (tier 2): black-box
            // observation on macOS 26.1, P22 prints only frames: a document view with only minimum-size constraints
            // is at the host's size after every pass when the host's -layout sets it (idle, document-layout and
            // sibling-constraint passes included), and at the 200 x 200 minimum when nothing does. That the host's
            // -layout is what runs after each pass is inferred from those frames, not counted. The test passes on
            // macOS 26.7.3 and Mac OS X 10.14.4 (x86_64).
            // Test: tests/appkit-layout-superview-layout-after-solve.m
            if (!NSEqualRects(before, placedFrame(entry.first)))
                [(LayoutView)[entry.first superview] _solverMovedSubview];
        }
        for (LayoutGuide guide : guides) {
            LayoutView owner = (LayoutView)[guide owningView];
            if (owner == nil || !seen.count(owner)) continue;
            Geometry &g = geometry.at(guide), &p = geometry.at(owner);
            NSRect relative = NSMakeRect(g.x.value() - p.x.value(), g.y.value() - p.y.value(), g.width.value(), g.height.value());
            if (![owner _layoutIsFlipped])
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
