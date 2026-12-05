#import "NSLayoutEngine.h"
#import <AppKit/NSCell.h>
#import <AppKit/NSControl.h>
#import <AppKit/NSLayoutConstraint.h>
#import <AppKit/NSLayoutGuide.h>
#import <Foundation/NSLayoutConstraint.h>
#import <math.h>
#import <stdlib.h>
#import <string.h>

// The layout engine: an incremental simplex in the manner of Cassowary (Badros
// and Borning), in which every constraint may be broken at the price of its
// priority. Each view is described by its distance from the left and the top
// of its superview and by its size.

@interface NSView (NSLayoutEngine)
- (NSLayoutPriority) contentHuggingPriorityForOrientation:
        (NSLayoutConstraintOrientation) orientation;
- (NSLayoutPriority) contentCompressionResistancePriorityForOrientation:
        (NSLayoutConstraintOrientation) orientation;
@end

#pragma mark Solver

enum { SymbolVariable, SymbolSlack, SymbolError };

typedef struct {
    double constant;
    double *cells; // by symbol
} Row;

typedef struct {
    int capacity, count; // symbols
    char *kinds;
    Row **rows; // by the symbol that is basic in it
    int *basics; // the symbols that have a row
    int basicCount;
    Row objective;
} Solver;

typedef struct {
    int variable;
    double coefficient;
} Term;

#define MAX_TERMS 96

typedef struct {
    double constant;
    int count;
    Term terms[MAX_TERMS];
} Expression;

static BOOL nearZero(double value) {
    return fabs(value) < 1e-8;
}

static void addTerm(Expression *e, int variable, double coefficient) {
    for (int i = 0; i < e->count; i++)
        if (e->terms[i].variable == variable) {
            e->terms[i].coefficient += coefficient;
            return;
        }
    if (e->count < MAX_TERMS) {
        e->terms[e->count].variable = variable;
        e->terms[e->count++].coefficient = coefficient;
    }
}

static void addExpression(Expression *e, const Expression *other,
                          double factor)
{
    e->constant += other->constant * factor;
    for (int i = 0; i < other->count; i++)
        addTerm(e, other->terms[i].variable,
                other->terms[i].coefficient * factor);
}

static void solverInit(Solver *solver, int variables, int constraints) {
    memset(solver, 0, sizeof(*solver));
    solver->capacity = variables + 2 * constraints + 1;
    solver->kinds = calloc(solver->capacity, 1);
    solver->rows = calloc(solver->capacity, sizeof(Row *));
    solver->basics = calloc(constraints + 1, sizeof(int));
    solver->objective.cells = calloc(solver->capacity, sizeof(double));
    solver->count = variables;
}

static void rowFree(Row *row) {
    free(row->cells);
    free(row);
}

static void solverFree(Solver *solver) {
    for (int i = 0; i < solver->basicCount; i++)
        rowFree(solver->rows[solver->basics[i]]);
    free(solver->kinds);
    free(solver->rows);
    free(solver->basics);
    free(solver->objective.cells);
}

static int newSymbol(Solver *solver, char kind) {
    solver->kinds[solver->count] = kind;
    return solver->count++;
}

static void rowAdd(Solver *solver, Row *row, const Row *other, double factor) {
    row->constant += other->constant * factor;
    for (int i = 0; i < solver->count; i++)
        if (other->cells[i] != 0) {
            row->cells[i] += other->cells[i] * factor;
            if (nearZero(row->cells[i]))
                row->cells[i] = 0;
        }
}

// Makes the symbol the subject of a row that reads 0 = row.
static void rowSolveFor(Solver *solver, Row *row, int symbol) {
    double factor = -1.0 / row->cells[symbol];

    row->cells[symbol] = 0;
    row->constant *= factor;
    for (int i = 0; i < solver->count; i++)
        row->cells[i] *= factor;
}

static void substitute(Solver *solver, int symbol, const Row *with) {
    for (int i = 0; i < solver->basicCount; i++) {
        Row *row = solver->rows[solver->basics[i]];
        double coefficient = row->cells[symbol];
        if (coefficient != 0) {
            row->cells[symbol] = 0;
            rowAdd(solver, row, with, coefficient);
        }
    }
    double coefficient = solver->objective.cells[symbol];
    if (coefficient != 0) {
        solver->objective.cells[symbol] = 0;
        rowAdd(solver, &solver->objective, with, coefficient);
    }
}

static void setBasic(Solver *solver, int symbol, Row *row) {
    solver->rows[symbol] = row;
    solver->basics[solver->basicCount++] = symbol;
}

static void optimize(Solver *solver) {
    for (int iteration = 0; iteration < 2000; iteration++) {
        int entering = -1, leavingIndex = -1;
        double ratio = INFINITY;

        for (int i = 0; i < solver->count && entering < 0; i++)
            if (solver->objective.cells[i] < -1e-6)
                entering = i;
        if (entering < 0)
            return;
        for (int i = 0; i < solver->basicCount; i++) {
            int symbol = solver->basics[i];
            if (solver->kinds[symbol] == SymbolVariable)
                continue;
            double coefficient = solver->rows[symbol]->cells[entering];
            if (coefficient >= -1e-9)
                continue;
            double r = -solver->rows[symbol]->constant / coefficient;
            if (r < ratio - 1e-12 ||
                (r < ratio + 1e-12 && leavingIndex >= 0 &&
                 symbol < solver->basics[leavingIndex])) {
                ratio = r;
                leavingIndex = i;
            }
        }
        if (leavingIndex < 0)
            return;

        int leaving = solver->basics[leavingIndex];
        Row *row = solver->rows[leaving];
        solver->rows[leaving] = NULL;
        solver->basics[leavingIndex] = solver->basics[--solver->basicCount];
        row->cells[leaving] = -1;
        rowSolveFor(solver, row, entering);
        substitute(solver, entering, row);
        setBasic(solver, entering, row);
    }
}

// expression (relation) 0
static void addConstraint(Solver *solver, const Expression *e,
                          NSLayoutRelation relation, double weight)
{
    Row *row = calloc(1, sizeof(Row));
    int marker, other, subject = -1;

    row->cells = calloc(solver->capacity, sizeof(double));
    row->constant = e->constant;
    for (int i = 0; i < e->count; i++) {
        Term term = e->terms[i];
        if (nearZero(term.coefficient))
            continue;
        if (solver->rows[term.variable] != NULL)
            rowAdd(solver, row, solver->rows[term.variable], term.coefficient);
        else
            row->cells[term.variable] += term.coefficient;
    }
    if (relation == NSLayoutRelationEqual) {
        marker = newSymbol(solver, SymbolError);
        other = newSymbol(solver, SymbolError);
        row->cells[marker] = -1;
        row->cells[other] = 1;
        solver->objective.cells[marker] += weight;
        solver->objective.cells[other] += weight;
    } else {
        double sign = relation == NSLayoutRelationLessThanOrEqual ? 1 : -1;
        marker = newSymbol(solver, SymbolSlack);
        other = newSymbol(solver, SymbolError);
        row->cells[marker] = sign;
        row->cells[other] = -sign;
        solver->objective.cells[other] += weight;
    }
    if (row->constant < 0) {
        row->constant = -row->constant;
        for (int i = 0; i < solver->count; i++)
            row->cells[i] = -row->cells[i];
    }

    for (int i = 0; i < solver->count && subject < 0; i++)
        if (solver->kinds[i] == SymbolVariable && !nearZero(row->cells[i]))
            subject = i;
    if (subject < 0)
        subject = row->cells[marker] < 0 ? marker : other;
    rowSolveFor(solver, row, subject);
    substitute(solver, subject, row);
    setBasic(solver, subject, row);
    optimize(solver);
}

static double valueOf(Solver *solver, int variable) {
    return solver->rows[variable] != NULL ? solver->rows[variable]->constant
                                          : 0;
}

#pragma mark Views

enum { AttributePlace, AttributeSize, AttributeCount };

typedef struct {
    id item; // a view or a layout guide
    int component; // union-find parent, then the component's number
    int firstVariable;
    // By axis (horizontal, vertical), as they are before solving. The variables
    // are what is added to these, so what no constraint decides stays.
    double place[2], size[2];
} Item;

typedef struct {
    Item *items;
    int count;
    CFMutableDictionaryRef indexes; // item -> index + 1
    NSMutableArray *constraints;
    BOOL vertical; // the axis being solved: the two are independent
} Problem;

static NSView *containerOf(id item) {
    if ([item isKindOfClass: [NSView class]])
        return [(NSView *) item superview];
    return [item owningView];
}

static double weightOfPriority(double priority) {
    if (priority >= 1000)
        return 1e10;
    return pow(10, MAX(priority, 1) / 125);
}

static int indexOfItem(Problem *problem, id item) {
    return (int) (intptr_t) CFDictionaryGetValue(problem->indexes, item) - 1;
}

static void addItem(Problem *problem, id item) {
    problem->items = realloc(problem->items,
                             (problem->count + 1) * sizeof(Item));
    problem->items[problem->count].item = item;
    problem->items[problem->count].component = problem->count;

    NSView *container = containerOf(item);
    NSRect frame = [(NSView *) item frame];
    Item *added = &problem->items[problem->count];
    added->place[0] = frame.origin.x;
    added->place[1] = container == nil || [container isFlipped]
            ? frame.origin.y
            : [container frame].size.height - NSMaxY(frame);
    added->size[0] = frame.size.width;
    added->size[1] = frame.size.height;
    problem->count++;
    CFDictionarySetValue(problem->indexes, item,
                         (const void *) (intptr_t) problem->count);
}

// Superviews before their subviews.
static void collect(Problem *problem, NSView *view, BOOL root) {
    if (!root && ![view translatesAutoresizingMaskIntoConstraints])
        addItem(problem, view);
    for (id guide in [view layoutGuides])
        addItem(problem, guide);
    NSArray *constraints = [view constraints];
    if ([constraints count] > 0)
        [problem->constraints addObjectsFromArray: constraints];
    for (NSView *subview in [view subviews])
        collect(problem, subview, NO);
}

static int findComponent(Problem *problem, int index) {
    while (problem->items[index].component != index)
        index = problem->items[index].component;
    return index;
}

// The solved items that the place of an item depends on: itself and those
// around it.
static void join(Problem *problem, id first, id second) {
    int component = -1;
    id items[2] = {first, second};

    for (int i = 0; i < 2; i++)
        for (id item = items[i]; item != nil; item = containerOf(item)) {
            int index = indexOfItem(problem, item);
            if (index < 0)
                continue;
            index = findComponent(problem, index);
            if (component < 0)
                component = index;
            else
                problem->items[index].component = component;
            component = findComponent(problem, component);
        }
}

static void addSize(Problem *problem, id item, BOOL vertical, double factor,
                    Expression *e)
{
    int index = indexOfItem(problem, item);

    if (index >= 0) {
        e->constant += problem->items[index].size[vertical] * factor;
        if (vertical == problem->vertical)
            addTerm(e, problem->items[index].firstVariable + AttributeSize,
                    factor);
    } else {
        NSSize size = [(NSView *) item frame].size;
        e->constant += (vertical ? size.height : size.width) * factor;
    }
}

// The distance of an item's left or top edge from that of the root.
static void addEdge(Problem *problem, id item, NSView *root, BOOL vertical,
                    double factor, Expression *e)
{
    while (item != nil && item != root) {
        NSView *container = containerOf(item);
        int index = indexOfItem(problem, item);

        if (index >= 0) {
            e->constant += problem->items[index].place[vertical] * factor;
            if (vertical == problem->vertical)
                addTerm(e, problem->items[index].firstVariable + AttributePlace,
                        factor);
        } else {
            NSRect frame = [(NSView *) item frame];
            if (!vertical)
                e->constant += frame.origin.x * factor;
            else if (container == nil || [container isFlipped])
                e->constant += frame.origin.y * factor;
            else
                e->constant += ([container frame].size.height -
                                NSMaxY(frame)) *
                               factor;
        }
        item = container;
    }
}

static BOOL addAttribute(Problem *problem, id item, NSLayoutAttribute attribute,
                         NSView *root, double factor, Expression *e)
{
    BOOL isView = [item isKindOfClass: [NSView class]];

    if (item == nil || attribute == NSLayoutAttributeNotAnAttribute)
        return YES;
    if (isView && item != root && ![item isDescendantOf: root])
        return NO;
    switch (attribute) {
    case NSLayoutAttributeLeft:
    case NSLayoutAttributeLeading:
        addEdge(problem, item, root, NO, factor, e);
        break;
    case NSLayoutAttributeRight:
    case NSLayoutAttributeTrailing:
        addEdge(problem, item, root, NO, factor, e);
        addSize(problem, item, NO, factor, e);
        break;
    case NSLayoutAttributeCenterX:
        addEdge(problem, item, root, NO, factor, e);
        addSize(problem, item, NO, factor / 2, e);
        break;
    case NSLayoutAttributeTop:
        addEdge(problem, item, root, YES, factor, e);
        break;
    case NSLayoutAttributeFirstBaseline:
        addEdge(problem, item, root, YES, factor, e);
        if (isView)
            e->constant += [item firstBaselineOffsetFromTop] * factor;
        break;
    case NSLayoutAttributeBottom:
        addEdge(problem, item, root, YES, factor, e);
        addSize(problem, item, YES, factor, e);
        break;
    case NSLayoutAttributeLastBaseline:
        addEdge(problem, item, root, YES, factor, e);
        addSize(problem, item, YES, factor, e);
        if (isView)
            e->constant -= [item lastBaselineOffsetFromBottom] * factor;
        break;
    case NSLayoutAttributeCenterY:
        addEdge(problem, item, root, YES, factor, e);
        addSize(problem, item, YES, factor / 2, e);
        break;
    case NSLayoutAttributeWidth:
        addSize(problem, item, NO, factor, e);
        break;
    case NSLayoutAttributeHeight:
        addSize(problem, item, YES, factor, e);
        break;
    default:
        return NO;
    }
    return YES;
}

static NSSize intrinsicSize(NSView *view) {
    NSSize size = [view intrinsicContentSize];

    if (size.width < 0 && size.height < 0 &&
        [view isKindOfClass: [NSControl class]] &&
        ![view isKindOfClass: NSClassFromString(@"NSTableView")]) {
        NSCell *cell = [(NSControl *) view cell];
        if (cell != nil) {
            size = [cell cellSize];
            // An editable field may have any width.
            if ([cell isEditable])
                size.width = -1;
            if (!(size.width < 10000))
                size.width = -1;
            if (!(size.height < 10000))
                size.height = -1;
        }
    }
    return size;
}

static void addIntrinsicSize(Solver *solver, Item *item, BOOL vertical,
                             double length)
{
    NSView *view = item->item;
    NSLayoutConstraintOrientation orientation =
            vertical ? NSLayoutConstraintOrientationVertical
                     : NSLayoutConstraintOrientationHorizontal;
    double hugging = [view contentHuggingPriorityForOrientation: orientation];
    double resistance =
            [view contentCompressionResistancePriorityForOrientation:
                            orientation];
    Expression e = {item->size[vertical] - length, 0};

    if (!(length >= 0))
        return;
    addTerm(&e, item->firstVariable + AttributeSize, 1);
    addConstraint(solver, &e, NSLayoutRelationLessThanOrEqual,
                  weightOfPriority(hugging > 0 ? hugging : 250));
    addConstraint(solver, &e, NSLayoutRelationGreaterThanOrEqual,
                  weightOfPriority(resistance > 0 ? resistance : 750));
}

static BOOL isVertical(NSLayoutAttribute attribute) {
    switch (attribute) {
    case NSLayoutAttributeTop:
    case NSLayoutAttributeBottom:
    case NSLayoutAttributeCenterY:
    case NSLayoutAttributeHeight:
    case NSLayoutAttributeFirstBaseline:
    case NSLayoutAttributeLastBaseline:
        return YES;
    default:
        return NO;
    }
}

// Solves the axis that the problem is set to. A constraint between a width and a
// height decides the height.
static void solveComponent(Problem *problem, int component, NSView *root,
                           NSArray *constraints)
{
    Solver solver;
    int variables = 0, vertical = problem->vertical ? 1 : 0;

    for (int i = 0; i < problem->count; i++)
        if (problem->items[i].component == component) {
            problem->items[i].firstVariable = variables;
            variables += AttributeCount;
        }
    solverInit(&solver, variables,
               (int) [constraints count] + 3 * variables / 2 + 1);

    for (int i = 0; i < problem->count; i++) {
        Item *item = &problem->items[i];
        if (item->component != component)
            continue;
        Expression e = {item->size[vertical], 0};
        addTerm(&e, item->firstVariable + AttributeSize, 1);
        addConstraint(&solver, &e, NSLayoutRelationGreaterThanOrEqual,
                      weightOfPriority(1000));
        if ([item->item isKindOfClass: [NSView class]]) {
            NSSize size = intrinsicSize(item->item);
            addIntrinsicSize(&solver, item, vertical,
                             vertical ? size.height : size.width);
        }
    }

    for (NSLayoutConstraint *constraint in constraints) {
        if ((isVertical([constraint firstAttribute]) ||
             isVertical([constraint secondAttribute])) != problem->vertical)
            continue;
        Expression e = {-[constraint constant], 0};
        if (!addAttribute(problem, [constraint firstItem],
                          [constraint firstAttribute], root, 1, &e) ||
            !addAttribute(problem, [constraint secondItem],
                          [constraint secondAttribute], root,
                          -[constraint multiplier], &e))
            continue;
        if (e.count == 0 || !isfinite(e.constant))
            continue;
        addConstraint(&solver, &e, [constraint relation],
                      weightOfPriority([constraint priority]));
    }

    double *solved = calloc(variables, sizeof(double));
    for (int i = 0; i < variables; i++)
        solved[i] = valueOf(&solver, i);
    for (int i = 0; i < problem->count; i++) {
        Item *item = &problem->items[i];
        if (item->component != component)
            continue;
        item->place[vertical] += solved[item->firstVariable + AttributePlace];
        item->size[vertical] += solved[item->firstVariable + AttributeSize];
    }
    free(solved);
    solverFree(&solver);
}

@interface NSLayoutGuide (NSLayoutEngine)
- (void) _setFrame: (NSRect) frame;
@end

// Edges go on whole points; places are from the top of the container.
static BOOL applyFrame(id item, NSRect frame) {
    NSView *container = containerOf(item);
    CGFloat x = round(frame.origin.x), top = round(frame.origin.y);
    CGFloat right = round(NSMaxX(frame)), bottom = round(NSMaxY(frame));
    NSRect result = NSMakeRect(x, top, MAX(right - x, 0), MAX(bottom - top, 0));

    if (container != nil && ![container isFlipped])
        result.origin.y = [container frame].size.height - bottom;
    if (!isfinite(result.origin.x) || !isfinite(result.origin.y) ||
        !isfinite(result.size.width) || !isfinite(result.size.height) ||
        NSEqualRects([(NSView *) item frame], result))
        return NO;
    if ([item isKindOfClass: [NSView class]])
        [(NSView *) item setFrame: result];
    else
        [item _setFrame: result];
    return YES;
}

BOOL NSLayoutEngineLayOutSubtree(NSView *root) {
    Problem problem = {NULL, 0, NULL, nil, NO};
    BOOL changed = NO;

    problem.indexes = CFDictionaryCreateMutable(NULL, 0, NULL, NULL);
    problem.constraints = [NSMutableArray array];
    collect(&problem, root, YES);

    if (problem.count > 0 && [problem.constraints count] > 0) {
        BOOL *solved = calloc(problem.count, sizeof(BOOL));
        NSMutableArray **lists = calloc(problem.count, sizeof(id));

        for (int i = 0; i < problem.count; i++)
            join(&problem, problem.items[i].item, nil);
        for (NSLayoutConstraint *constraint in problem.constraints)
            join(&problem, [constraint firstItem], [constraint secondItem]);
        int *components = malloc(problem.count * sizeof(int));
        for (int i = 0; i < problem.count; i++)
            components[i] = findComponent(&problem, i);
        for (int i = 0; i < problem.count; i++)
            problem.items[i].component = components[i];
        free(components);

        for (NSLayoutConstraint *constraint in problem.constraints) {
            id ends[2] = {[constraint firstItem], [constraint secondItem]};
            int component = -1;
            for (int i = 0; i < 2 && component < 0; i++)
                for (id item = ends[i]; item != nil && component < 0;
                     item = containerOf(item)) {
                    int index = indexOfItem(&problem, item);
                    if (index >= 0)
                        component = problem.items[index].component;
                }
            if (component < 0)
                continue;
            if (lists[component] == nil)
                lists[component] = [NSMutableArray array];
            [lists[component] addObject: constraint];
        }
        // Views without any constraint stay where they are.
        for (int i = 0; i < problem.count; i++)
            if (lists[i] != nil) {
                problem.vertical = NO;
                solveComponent(&problem, i, root, lists[i]);
                problem.vertical = YES;
                solveComponent(&problem, i, root, lists[i]);
                for (int j = 0; j < problem.count; j++)
                    if (problem.items[j].component == i)
                        solved[j] = YES;
            }
        for (int i = 0; i < problem.count; i++)
            if (solved[i] &&
                applyFrame(problem.items[i].item,
                           NSMakeRect(problem.items[i].place[0],
                                      problem.items[i].place[1],
                                      problem.items[i].size[0],
                                      problem.items[i].size[1])))
                changed = YES;
        free(solved);
        free(lists);
    }
    free(problem.items);
    CFRelease(problem.indexes);
    return changed;
}
