#import "DarlingLayout.h"
#import <AppKit/NSClipView.h>
#import <AppKit/NSLayoutConstraint.h>
#import <AppKit/NSLayoutGuide.h>
#import <AppKit/NSWindow.h>
#import "NSViewLayoutInternal.h"
#import <Foundation/NSException.h>
#import <objc/runtime.h>
#include "third_party/kiwi/kiwi.h"
#include "DarlingLayoutCatch.h"
#include <map>
#include <set>
#include <vector>
#include <cmath>
#include <algorithm>

// Layout guides take part as rectangles without a view. The solved frame
// is set on the guide, measured from its owning view's own origin.
@interface NSLayoutGuide (DarlingLayout)
- (void) setFrame: (NSRect) frame;
@end

static uint64_t layoutGeneration = 1;
// The generation of the latest change that was not only an invalidated intrinsic size: a pass that began
// before it has to be made again.
static uint64_t structuralGeneration = 1;
// The same for the window fits, of the changes that are in every window's view tree (DarlingLayoutInputsChanged). The
// changes in one window are kept with its content view (windowFitStructural). A change of the frame of a view the
// solver sizes is in neither.
static uint64_t fitStructuralGeneration = 1;
static NSView *viewBeingPlaced;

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
    uint64_t generation = __atomic_add_fetch(&layoutGeneration, 1, __ATOMIC_RELAXED);
    advance(&structuralGeneration, generation);
    return generation;
}

uint64_t DarlingLayoutIntrinsicSizeInvalidated(void) {
    return __atomic_add_fetch(&layoutGeneration, 1, __ATOMIC_RELAXED);
}

uint64_t DarlingLayoutGeneration(void) {
    return __atomic_load_n(&layoutGeneration, __ATOMIC_RELAXED);
}

BOOL DarlingLayoutIsPlacing(NSView *view) {
    return viewBeingPlaced != nil && view != nil && (view == viewBeingPlaced || [view isDescendantOf:viewBeingPlaced]);
}

namespace {
// What a pass read from a view besides its frame and constraints, each only if the pass used it. A view whose
// intrinsic size was invalidated has the solver give the same result when it still answers the same.
struct ViewReads {
    bool intrinsic = false, insets = false, firstBaseline = false, lastBaseline = false;
    NSSize intrinsicSize = NSZeroSize;
    NSEdgeInsets alignmentInsets = NSEdgeInsetsMake(0, 0, 0, 0);
    CGFloat firstBaselineOffset = 0, lastBaselineOffset = 0;
    // The hugging and compression resistance priorities, by orientation, that came with the intrinsic size.
    NSLayoutPriority hugging[2] = {0, 0}, compression[2] = {0, 0};
};

struct Geometry {
    kiwi::Variable x, y, width, height;
    ViewReads reads;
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
    void layout(NSView *view) {
        Pass pass(*this, view);
        if ([constraints count] == 0) { pass.done = true; return; }
        solve();
        applyResults();
        pass.done = true;
    }

    // The root's size when it is pulled towards target at the given priority instead of being
    // held at its bounds. No view is changed. Returns false when the subtree has no constraints
    // and onlyWithConstraints is set.
    bool fit(NSView *view, NSSize target, double priority, bool onlyWithConstraints, NSSize *result) {
        Pass pass(*this, view);
        if (onlyWithConstraints && [constraints count] == 0) { pass.done = true; return false; }
        this->target = target;
        targetPriority = priority;
        solve();
        Geometry &g = geometry.at(root);
        *result = NSMakeSize(g.width.value(), g.height.value());
        pass.done = true;
        return true;
    }

    const DarlingLayoutSolveCounts &solveCounts() const { return counts; }

    // -fittingSize runs on the same engine as the window fit, without recording the generation it read at.
    void forgetReads() { intrinsicSizesKnown = false; }

    // Whether the views of the subtree whose intrinsic size was invalidated after generation `since` still answer
    // what the last pass read from them (a view that pass read nothing from is no input of it).
    bool intrinsicSizesUnchanged(NSView *view, uint64_t since) {
        return intrinsicSizesKnown && !busy && unchangedSince(view, since);
    }

    enum Answer { Unseen, Same, Changed };
    // What the view's intrinsic size and the other things the last pass read from it are now, against what the pass
    // read. Unseen when the pass read no intrinsic size from it (the root of a pass, a view whose size nothing asks
    // for). Changed when it answers another thing, and also while a pass is running or when the last one did not run
    // to its end: nothing is known then.
    Answer answerOf(NSView *view) {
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
    kiwi::Solver solver;
    // The views and layout guides of the subtree, each a rectangle in the solver's coordinates.
    std::map<id, Geometry> geometry;
    // The optional constraints of one priority, and what the solver holds for them once they are solved:
    // satisfied ones as required constraints, unsatisfied ones as equalities at the residual they were left with.
    struct Soft { Key key; kiwi::Constraint constraint; };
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

    // Per pass.
    NSView *root = nil;
    std::vector<NSView *> traversal;
    std::vector<NSLayoutGuide *> guides;
    std::set<id> seen;
    NSMutableArray *constraints = nil;
    struct Item { Key key; kiwi::Constraint constraint; NSLayoutConstraint *source; };
    std::vector<Item> required;
    std::vector<kiwi::Constraint> rootSize;
    std::map<double, std::vector<Soft>, std::greater<double>> optional;
    id generatedOwner = nil;
    int generatedOrdinal = 0;
    NSSize target = NSZeroSize;
    double targetPriority = 0;

    // Sets up and tears down one pass. A pass that ends with an exception leaves the solver in an
    // unknown state, so it is made again from scratch the next time.
    struct Pass {
        Engine &engine;
        bool done = false;
        Pass(Engine &engine, NSView *view) : engine(engine) {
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

    void begin(NSView *view) {
        intrinsicSizesKnown = false;
        for (auto &entry : geometry) entry.second.reads = ViewReads();
        root = view;
        constraints = [[NSMutableArray alloc] init];
        collect(root);
    }

    void end() {
        // Items that left the subtree take nothing in the solver any more: the constraints that mention
        // them were derived from the subtree, so the next pass rebuilds the solver.
        for (auto entry = geometry.begin(); entry != geometry.end();) {
            if (seen.count(entry->first)) ++entry;
            else entry = geometry.erase(entry);
        }
        [constraints release];
        constraints = nil;
        root = nil;
        traversal.clear(); guides.clear(); seen.clear();
        required.clear(); rootSize.clear(); optional.clear();
    }

    // Whether the view still answers what the last pass read from it (nothing, if the pass did not use it).
    static bool readsUnchanged(NSView *view, const ViewReads &read) {
        if (read.intrinsic) {
            NSSize now = [view _intrinsicContentSizeForLayout];
            if (now.width != read.intrinsicSize.width || now.height != read.intrinsicSize.height)
                return false;
            // A button's default hugging priority follows its bezel and image, which are invalidated, not set.
            for (int axis = 0; axis < 2; ++axis)
                if ([view contentHuggingPriorityForOrientation:(NSLayoutConstraintOrientation)axis] != read.hugging[axis] ||
                    [view contentCompressionResistancePriorityForOrientation:(NSLayoutConstraintOrientation)axis] !=
                            read.compression[axis])
                    return false;
        }
        if (read.insets) {
            NSEdgeInsets now = [view alignmentRectInsets];
            if (now.top != read.alignmentInsets.top || now.left != read.alignmentInsets.left ||
                now.bottom != read.alignmentInsets.bottom || now.right != read.alignmentInsets.right)
                return false;
        }
        if (read.firstBaseline && [view firstBaselineOffsetFromTop] != read.firstBaselineOffset)
            return false;
        if (read.lastBaseline && [view lastBaselineOffsetFromBottom] != read.lastBaselineOffset)
            return false;
        return true;
    }

    bool unchangedSince(NSView *view, uint64_t since) {
        if ([view _intrinsicInvalidatedAt] > since) {
            auto found = geometry.find(view);
            if (found == geometry.end() || !readsUnchanged(view, found->second.reads))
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
        solved = false;
    }

    void collect(NSView *view) {
        geometry.emplace(view, Geometry());
        seen.insert(view);
        traversal.push_back(view);
        [constraints addObjectsFromArray:[view constraints]];
        NSArray *viewGuides = [view layoutGuides];
        for (NSUInteger i = 0; i < [viewGuides count]; i++) {
            NSLayoutGuide *guide = [viewGuides objectAtIndex:i];
            geometry.emplace(guide, Geometry());
            seen.insert(guide);
            guides.push_back(guide);
        }
        NSArray *children = [view subviews];
        for (NSUInteger i = 0; i < [children count]; i++) collect([children objectAtIndex:i]);
    }

    // Maps a rectangle in the root's coordinates to the solver's.
    NSRect solverRect(NSRect rect) const {
        if (![root isFlipped])
            rect.origin.y = NSMaxY([root bounds]) - NSMaxY(rect);
        return rect;
    }

    // The edges and sizes layout constraints refer to are those of the view's
    // alignment rectangle: the frame less the alignment insets.
    kiwi::Expression attribute(id item, NSInteger attr) {
        auto found = geometry.find(item);
        if (found == geometry.end() || !seen.count(item))
            [NSException raise:NSInvalidArgumentException format:@"Layout item is outside the view tree: %@", item];
        Geometry &g = found->second;
        bool isGuide = [item isKindOfClass:[NSLayoutGuide class]];
        NSView *view = isGuide ? [(NSLayoutGuide *)item owningView] : (NSView *)item;
        if (attr == NSLayoutAttributeLeading || attr == NSLayoutAttributeTrailing) {
            bool rtl = [view userInterfaceLayoutDirection] == NSUserInterfaceLayoutDirectionRightToLeft;
            if (attr == NSLayoutAttributeLeading)
                attr = rtl ? NSLayoutAttributeRight : NSLayoutAttributeLeft;
            else
                attr = rtl ? NSLayoutAttributeLeft : NSLayoutAttributeRight;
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
            g.reads.firstBaselineOffset = [view firstBaselineOffsetFromTop];
            return above + g.reads.firstBaselineOffset;
        case NSLayoutAttributeLastBaseline:
            if (isGuide) break;
            g.reads.lastBaseline = true;
            g.reads.lastBaselineOffset = [view lastBaselineOffsetFromBottom];
            return below - g.reads.lastBaselineOffset;
        default:
            break;
        }
        [NSException raise:NSInvalidArgumentException format:@"Unsupported layout attribute: %ld", (long)attr];
        return kiwi::Expression();
    }

    // Records a constraint of the pass; an optional one has its priority as strength. `source`
    // is the constraint it stands for, nil for a generated one.
    void add(const kiwi::Constraint &constraint, NSLayoutConstraint *source = nil) {
        Key key = source ? Key{source, 0} : Key{generatedOwner, generatedOrdinal++};
        if (constraint.strength() == kiwi::strength::required) {
            required.push_back(Item{key, constraint, source});
        } else {
            optional[constraint.strength()].push_back(Soft{key, constraint});
        }
    }

    void intrinsic(NSView *view, Geometry &g) {
        NSSize size = [view _intrinsicContentSizeForLayout];
        NSEdgeInsets insets = [view alignmentRectInsets];
        g.reads.intrinsic = true;
        g.reads.intrinsicSize = size;
        for (int axis = 0; axis < 2; ++axis) {
            g.reads.hugging[axis] = [view contentHuggingPriorityForOrientation:(NSLayoutConstraintOrientation)axis];
            g.reads.compression[axis] = [view contentCompressionResistancePriorityForOrientation:(NSLayoutConstraintOrientation)axis];
        }
        g.reads.insets = true;
        g.reads.alignmentInsets = insets;
        // The intrinsic size is that of the alignment rectangle.
        kiwi::Expression dimensions[] = {g.width - (insets.left + insets.right),
                                         g.height - (insets.top + insets.bottom)};
        double values[] = {size.width, size.height};
        for (int axis = 0; axis < 2; ++axis) {
            if (values[axis] == NSViewNoIntrinsicMetric) continue;
            if (!std::isfinite(values[axis]) || values[axis] < 0)
                [NSException raise:NSInvalidArgumentException format:@"Invalid intrinsic size for %@", view];
            double hugging = [view contentHuggingPriorityForOrientation:(NSLayoutConstraintOrientation)axis];
            double compression = [view contentCompressionResistancePriorityForOrientation:(NSLayoutConstraintOrientation)axis];
            add((dimensions[axis] <= values[axis]) | hugging);
            add((dimensions[axis] >= values[axis]) | compression);
        }
    }

    // One axis of a view whose autoresizing mask is translated into constraints. The low margin,
    // the size and the high margin of the view's frame in its superview are each either fixed or
    // flexible; flexible ones share the superview's remaining extent in proportion to their size
    // when the layout started, as the autoresizing mask documentation describes.
    void autoresizingAxis(kiwi::Variable &position, kiwi::Variable &extent, kiwi::Variable &parentPosition,
                          kiwi::Variable &parentExtent, double low, double size, double high,
                          bool lowFlexible, bool sizeFlexible, bool highFlexible) {
        kiwi::Expression comps[3] = {position - parentPosition, kiwi::Expression(extent),
                                     parentPosition + parentExtent - position - extent};
        double original[3] = {low, size, high};
        bool flexible[3] = {lowFlexible, sizeFlexible, highFlexible};
        if (!lowFlexible && !sizeFlexible && !highFlexible) {
            // Nothing flexible: the view keeps its distance from the low edge and its size.
            add(comps[0] == low);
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

    void autoresizing(NSView *view, Geometry &g) {
        NSView *parent = [view superview];
        Geometry &p = geometry.at(parent);
        NSRect frame = [view frame];
        NSRect bounds = [parent bounds];
        NSUInteger mask = [view autoresizingMask];
        double lowX = frame.origin.x - bounds.origin.x;
        autoresizingAxis(g.x, g.width, p.x, p.width, lowX, frame.size.width, bounds.size.width - lowX - frame.size.width,
                         mask & NSViewMinXMargin, mask & NSViewWidthSizable, mask & NSViewMaxXMargin);
        double nearY = frame.origin.y - bounds.origin.y;
        double farY = bounds.size.height - nearY - frame.size.height;
        // The solver's y axis runs downwards; an unflipped superview sees its margins swapped.
        if ([parent isFlipped])
            autoresizingAxis(g.y, g.height, p.y, p.height, nearY, frame.size.height, farY,
                             mask & NSViewMinYMargin, mask & NSViewHeightSizable, mask & NSViewMaxYMargin);
        else
            autoresizingAxis(g.y, g.height, p.y, p.height, farY, frame.size.height, nearY,
                             mask & NSViewMaxYMargin, mask & NSViewHeightSizable, mask & NSViewMinYMargin);
    }

    // The Auto Layout documentation says an ambiguous layout has several valid solutions and the system picks one.
    // A variable no constraint mentions is never solved, so its view landed at the root's origin on that axis
    // (0 in the root's coordinates). That axis keeps the view's
    // position in its superview, which is what macOS 26.7.3 and 10.14.4 give (black-box observation with the test
    // below, tier 2). Scope: only an axis no constraint
    // mentions; one that is mentioned but undetermined (a container pinned only to its own subviews) is not kept.
    // Test: tests/appkit-layout-underconstrained-origin.m
    void keepUndeterminedOrigins() {
        std::vector<kiwi::Variable> mentioned;
        auto mention = [&](const kiwi::Constraint &constraint) {
            for (const kiwi::Term &term : constraint.expression().terms())
                if (term.coefficient() != 0) mentioned.push_back(term.variable());
        };
        for (const Item &item : required) mention(item.constraint);
        for (const auto &tier : optional)
            for (const Soft &item : tier.second) mention(item.constraint);
        std::sort(mentioned.begin(), mentioned.end());
        auto isMentioned = [&](const kiwi::Variable &v) { return std::binary_search(mentioned.begin(), mentioned.end(), v); };
        for (NSView *view : traversal) {
            if (view == root || [view translatesAutoresizingMaskIntoConstraints]) continue;
            Geometry &g = geometry.at(view);
            bool keepX = !isMentioned(g.x), keepY = !isMentioned(g.y);
            if (!keepX && !keepY) continue;
            NSView *parent = [view superview];
            Geometry &p = geometry.at(parent);
            // The inverse of applyResults: the frame less the parent's bounds origin, which a clip view does not add.
            NSPoint offset = [parent isKindOfClass:[NSClipView class]] ? NSZeroPoint : [parent bounds].origin;
            NSPoint origin = NSMakePoint([view frame].origin.x - offset.x, [view frame].origin.y - offset.y);
            generatedOwner = view;
            generatedOrdinal = 500;
            if (keepX)
                add(g.x - p.x == origin.x);
            if (keepY) {
                if ([parent isFlipped])
                    add(g.y - p.y == origin.y);
                else
                    add(p.y + p.height - g.y - g.height == origin.y);
            }
        }
        generatedOwner = nil;
    }

    void build() {
        for (NSView *view : traversal) {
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
                    add(g.x == bounds.origin.x); add(g.y == ([root isFlipped] ? bounds.origin.y : 0.0));
                    rootSize.push_back(g.width == bounds.size.width);
                    rootSize.push_back(g.height == bounds.size.height);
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
        for (NSLayoutGuide *guide : guides) {
            Geometry &g = geometry.at(guide);
            generatedOwner = guide;
            generatedOrdinal = 0;
            add(g.width >= 0.0); add(g.height >= 0.0);
        }
        generatedOwner = nil;
        for (NSUInteger i = 0; i < [constraints count]; i++) {
            NSLayoutConstraint *constraint = [constraints objectAtIndex:i];
            if (![constraint isActive]) continue;
            double priority = [constraint priority];
            if (!std::isfinite(priority) || priority <= 0 || priority > NSLayoutPriorityRequired)
                [NSException raise:NSInvalidArgumentException format:@"Invalid layout priority: %@", constraint];
            double strength = priority == NSLayoutPriorityRequired ? kiwi::strength::required : priority;
            kiwi::Expression expression = attribute([constraint firstItem], [constraint firstAttribute]);
            if ([constraint secondItem])
                expression = expression - attribute([constraint secondItem], [constraint secondAttribute]) * [constraint multiplier];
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
            add((g.height == (double)target.height) | targetPriority);
        }
    }

    void solve() {
        build();
        ++counts.passes;
        if (solved && sameRequired())
            solveChangedTiers();
        else
            solveFromScratch();
    }

    // Whether this pass's required constraints are those of the last full rebuild.
    bool sameRequired() const {
        if (required.size() != scratchRequired.size()) return false;
        if (mode == LayoutMode && !NSEqualSizes([root bounds].size, scratchRootSize)) return false;
        for (const Item &item : required) {
            auto found = scratchRequired.find(item.key);
            if (found == scratchRequired.end() || !sameConstraint(found->second, item.constraint)) return false;
        }
        return true;
    }

    static bool sameTier(const Tier &tier, const std::pair<const double, std::vector<Soft>> &now) {
        if (tier.priority != now.first || tier.items.size() != now.second.size()) return false;
        for (size_t i = 0; i < tier.items.size(); ++i)
            if (tier.items[i].key < now.second[i].key || now.second[i].key < tier.items[i].key ||
                !sameConstraint(tier.items[i].constraint, now.second[i].constraint))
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
    void solveFromScratch() {
        reset();
        ++counts.rebuilds;
        std::map<Key, kiwi::Constraint> previouslyBroken;
        previouslyBroken.swap(broken);
        scratchRequired.clear();
        scratchRootSize = [root bounds].size;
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
        solvePriorities(optional.begin());
        solved = true;
    }

    // Solves the optional constraints from the given priority down. Each priority is solved with
    // the higher ones fixed at what they reached: satisfied ones become required, and unsatisfied
    // ones keep the residual they were left with. Those fixes stay in the solver with their tier.
    void solvePriorities(std::map<double, std::vector<Soft>, std::greater<double>>::const_iterator from) {
        for (; from != optional.end(); ++from) {
            ++counts.tierSolves;
            tiers.push_back(Tier{from->first, from->second, {}});
            Tier &tier = tiers.back();
            std::vector<kiwi::Constraint> soft;
            soft.reserve(tier.items.size());
            for (const Soft &item : tier.items) {
                soft.push_back(item.constraint | 1.0);
                solver.addConstraint(soft.back());
            }
            solver.updateVariables();
            for (const Soft &item : tier.items) {
                if (satisfied(item.constraint))
                    tier.frozen.push_back(item.constraint | kiwi::strength::required);
                else
                    tier.frozen.push_back(item.constraint.expression() == item.constraint.expression().value());
            }
            for (const auto &constraint : soft) solver.removeConstraint(constraint);
            for (const auto &constraint : tier.frozen) solver.addConstraint(constraint);
        }
        solver.updateVariables();
    }

    void applyResults() {
        // Convert every result before changing any ancestor frame.
        std::vector<std::pair<NSView *, NSRect>> frames;
        for (NSView *view : traversal) {
            if (view == root || [view translatesAutoresizingMaskIntoConstraints]) continue;
            Geometry &g = geometry.at(view);
            NSView *parent = [view superview];
            Geometry &p = geometry.at(parent);
            NSRect relative = NSMakeRect(g.x.value() - p.x.value(), g.y.value() - p.y.value(),
                                         g.width.value(), g.height.value());
            if (![parent isFlipped])
                relative.origin.y = p.height.value() - relative.origin.y - relative.size.height;
            // A clip view's bounds origin is its scroll position, which is no layout input: the view
            // it scrolls keeps its frame, or every layout pass would scroll the document back.
            // Test: tests/appkit-layout-clipview-document-keeps-frame.m
            if (![parent isKindOfClass:[NSClipView class]]) {
                relative.origin.x += [parent bounds].origin.x;
                relative.origin.y += [parent bounds].origin.y;
            }
            frames.push_back(std::make_pair(view, relative));
        }
        NSMutableArray *keep = [NSMutableArray arrayWithCapacity:frames.size()];
        for (auto &entry : frames) [keep addObject:entry.first];
        for (auto &entry : frames) {
            // The frames set here are the result of this pass, not new input to the next one.
            NSView *previous = viewBeingPlaced;
            viewBeingPlaced = entry.first;
            NSRect before = [entry.first frame];
            @try {
                [entry.first setFrame:entry.second];
            } @finally {
                viewBeingPlaced = previous;
            }
            // QUIRK: the superview's -layout runs after a pass gave a view that translates no autoresizing mask a
            // new frame, also when nothing else marked the superview. Not documented. Evidence (tier 2): black-box
            // observation on macOS 26.1, P22 prints only frames: a document view with only minimum-size constraints
            // is at the host's size after every pass when the host's -layout sets it (idle, document-layout and
            // sibling-constraint passes included), and at the 200 x 200 minimum when nothing does. That the host's
            // -layout is what runs after each pass is inferred from those frames, not counted. The test passes on
            // macOS 26.7.3 and Mac OS X 10.14.4 (x86_64).
            // Test: tests/appkit-layout-superview-layout-after-solve.m
            if (!NSEqualRects(before, [entry.first frame]))
                [[entry.first superview] _solverMovedSubview];
        }
        for (NSLayoutGuide *guide : guides) {
            NSView *owner = [guide owningView];
            if (owner == nil || !seen.count(owner)) continue;
            Geometry &g = geometry.at(guide), &p = geometry.at(owner);
            NSRect relative = NSMakeRect(g.x.value() - p.x.value(), g.y.value() - p.y.value(), g.width.value(), g.height.value());
            if (![owner isFlipped])
                relative.origin.y = p.height.value() - relative.origin.y - relative.size.height;
            [guide setFrame:relative];
        }
    }
};
}

@interface _NSViewLayoutEngines : NSObject {
@public
    Engine *layout;
    Engine *fit;
    uint64_t generations[2];
    // The generation of the latest change in this content view's window that the window fit reads.
    uint64_t windowFitStructural;
}
@end

@implementation _NSViewLayoutEngines
- (void) dealloc {
    delete layout;
    delete fit;
    [super dealloc];
}
@end

static char layoutEnginesKey;

static _NSViewLayoutEngines *layoutEngines(NSView *view, bool create) {
    _NSViewLayoutEngines *engines = objc_getAssociatedObject(view, &layoutEnginesKey);
    if (engines == nil && create) {
        engines = [[_NSViewLayoutEngines alloc] init];
        objc_setAssociatedObject(view, &layoutEnginesKey, engines, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [engines release];
    }
    return engines;
}

// The view's engine of the given kind, or a temporary one (deleted by the caller) when the
// persistent one is in the middle of a pass further up the stack.
static Engine *engineFor(NSView *view, Engine::Mode mode, bool *temporary) {
    _NSViewLayoutEngines *engines = layoutEngines(view, true);
    Engine *&engine = mode == Engine::LayoutMode ? engines->layout : engines->fit;
    if (engine == nullptr)
        engine = new Engine(mode);
    *temporary = engine->busy;
    return engine->busy ? new Engine(mode) : engine;
}

void DarlingLayoutInputsChangedInWindow(NSWindow *window) {
    uint64_t generation = __atomic_add_fetch(&layoutGeneration, 1, __ATOMIC_RELAXED);
    advance(&structuralGeneration, generation);
    // A view in no window is in no window's fit. A window whose content view has no engines has not been fitted yet.
    _NSViewLayoutEngines *engines = window ? layoutEngines([window contentView], false) : nil;
    if (engines != nil)
        advance(&engines->windowFitStructural, generation);
}

uint64_t DarlingLayoutLastGeneration(NSView *root, DarlingLayoutKind kind) {
    _NSViewLayoutEngines *engines = layoutEngines(root, false);
    return engines ? engines->generations[kind] : 0;
}

void DarlingLayoutSetLastGeneration(NSView *root, DarlingLayoutKind kind, uint64_t generation) {
    layoutEngines(root, true)->generations[kind] = generation;
}

DarlingLayoutSolveCounts DarlingLayoutSolveStatistics(NSView *root, DarlingLayoutKind kind) {
    _NSViewLayoutEngines *engines = layoutEngines(root, false);
    Engine *engine = engines ? (kind == DarlingLayoutKindLayout ? engines->layout : engines->fit) : nullptr;
    DarlingLayoutSolveCounts none = {0, 0, 0, 0};
    return engine ? engine->solveCounts() : none;
}

BOOL DarlingLayoutPassNeeded(NSView *root, DarlingLayoutKind kind) {
    uint64_t current = DarlingLayoutGeneration();
    _NSViewLayoutEngines *engines = layoutEngines(root, false);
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

BOOL DarlingLayoutViewAnswersAsRead(NSView *view, NSView *root) {
    _NSViewLayoutEngines *engines = layoutEngines(root, false);
    return engines != nil && engines->layout != nullptr && engines->layout->answerOf(view) == Engine::Same;
}

NSSize DarlingLayoutFittingSize(NSView *root) {
    bool temporary;
    Engine *engine = engineFor(root, Engine::FitMode, &temporary);
    NSSize result = NSZeroSize;
    std::string message;
    if (!DarlingLayoutUnlessException([&] {
            engine->fit(root, NSZeroSize, NSLayoutPriorityFittingSizeCompression, false, &result);
        }, &message)) {
        NSLog(@"Unable to simultaneously satisfy constraints: %s", message.c_str());
        result = NSZeroSize;
    }
    if (temporary) delete engine;
    else engine->forgetReads();
    return result;
}

void DarlingLayoutSubtree(NSView *root) {
    bool temporary;
    Engine *engine = engineFor(root, Engine::LayoutMode, &temporary);
    std::string message;
    if (!DarlingLayoutUnlessException([&] { engine->layout(root); }, &message))
        NSLog(@"Unable to simultaneously satisfy constraints: %s", message.c_str());
    if (temporary) delete engine;
}

NSSize DarlingLayoutPreferredSize(NSView *root, NSSize currentSize) {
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
