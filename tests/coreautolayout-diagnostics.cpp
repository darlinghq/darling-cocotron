/*
 This file is part of Darling.

 Copyright (C) 2027 Lubos Dolezel

 Darling is free software: you can redistribute it and/or modify
 it under the terms of the GNU General Public License as published by
 the Free Software Foundation, either version 3 of the License, or
 (at your option) any later version.

 Darling is distributed in the hope that it will be useful,
 but WITHOUT ANY WARRANTY; without even the implied warranty of
 MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 GNU General Public License for more details.

 You should have received a copy of the GNU General Public License
 along with Darling.  If not, see <http://www.gnu.org/licenses/>.
*/

// Host test of the solver side of hasAmbiguousLayout, constraintsAffectingLayout and exerciseAmbiguityInLayout.
// clang++ -std=c++14 -g -fsanitize=address,undefined tests/coreautolayout-diagnostics.cpp \
//     CoreAutoLayout/DarlingLayoutCatch.cpp -o diagnostics && ./diagnostics

#include "../CoreAutoLayout/DarlingLayoutDiagnostics.h"
#include "../CoreAutoLayout/DarlingLayoutCatch.h"

#include <array>
#include <cassert>
#include <iostream>
#include <random>
#include <string>

using namespace kiwi;
using namespace DarlingLayoutDiagnostics;

static void frames() {
    Solver solver;
    Variable x, y, width, height;
    solver.addConstraint(y == 20.0);
    solver.addConstraint(height == 30.0);
    solver.addConstraint(width >= 0.0);
    assert(moveAlongFace(solver, {Expression(Term(x))}));
    solver.addConstraint(x == 10.0);
    assert(moveAlongFace(solver, {Expression(Term(width))}));
    solver.addConstraint(width == 15.0);
    assert(!moveAlongFace(solver, {Expression(Term(x)), Expression(Term(y)), Expression(Term(width)), Expression(Term(height))}));
    assert(!DarlingLayoutUnlessUnsatisfiable([&] { solver.addConstraint(width == 42.0); }));
    assert(!moveAlongFace(solver, {Expression(Term(x)), Expression(Term(y)), Expression(Term(width)), Expression(Term(height))}));
    assert(width.value() == 0.0);
    assert(solver.valueFor(width) == 15.0);
}

static void priorities() {
    Variable width;
    Solver tied;
    preserveOptimum(tied, {{width == 10.0, 1.0}, {width == 20.0, 1.0}});
    assert(moveAlongFace(tied, {Expression(Term(width))}));
    preserveOptimum(tied, {{width == 15.0, 1.0}});
    assert(!moveAlongFace(tied, {Expression(Term(width))}));
    assert(tied.valueFor(width) == 15.0);

    Solver exercise;
    preserveOptimum(exercise, {{width == 10.0, 1.0}, {width == 20.0, 1.0}});
    std::vector<double> displayed = {exercise.valueFor(width)};
    assert(moveAlongFace(exercise, {Expression(Term(width))}, &displayed));
    double alternate = exercise.valueFor(width);
    assert(alternate != displayed.front() && alternate >= 10.0 && alternate <= 20.0);

    Solver intrinsic;
    preserveOptimum(intrinsic, {{width >= 40.0, 1.0}});
    preserveOptimum(intrinsic, {{width <= 40.0, 1.0}});
    assert(!moveAlongFace(intrinsic, {Expression(Term(width))}));
    assert(intrinsic.valueFor(width) == 40.0);

    Solver capped;
    capped.addConstraint(width <= 20.0);
    preserveOptimum(capped, {{width >= 40.0, 1.0}});
    preserveOptimum(capped, {{width == 10.0, 1.0}});
    assert(!moveAlongFace(capped, {Expression(Term(width))}));
    assert(capped.valueFor(width) == 20.0);

    Solver inequalities;
    inequalities.addConstraint(width >= 0.0);
    inequalities.addConstraint(width <= 0.0);
    assert(!moveAlongFace(inequalities, {Expression(Term(width))}));
}

static void guides() {
    Solver solver;
    Variable rootLeft, rootWidth, containerLeft, containerWidth, guideLeft, guideWidth, childLeft;
    solver.addConstraint(rootLeft == 0.0);
    solver.addConstraint(rootWidth == 100.0);
    solver.addConstraint(containerLeft - rootLeft == 10.0);
    solver.addConstraint(rootLeft + rootWidth - containerLeft - containerWidth == 10.0);
    solver.addConstraint(guideLeft - containerLeft == 8.0);
    solver.addConstraint(guideWidth >= 0.0);
    solver.addConstraint(childLeft == guideLeft + guideWidth);
    assert(!moveAlongFace(solver, {Expression(Term(containerWidth)), guideLeft - containerLeft}));
    assert(moveAlongFace(solver, {Expression(Term(guideWidth))}));
    solver.addConstraint(guideWidth == containerWidth - 16.0);
    assert(!moveAlongFace(solver, {childLeft - containerLeft, Expression(Term(guideWidth))}));
    assert(solver.valueFor(guideWidth) == 64.0);
}

static std::vector<std::string> sourcesOf(const std::vector<std::pair<Constraint, const char *>> &given, const Expression &coordinate) {
    Solver solver;
    std::map<double, std::vector<Preference>, std::greater<double>> priorities;
    std::vector<Source> sources;
    for (const auto &each : given) {
        if (each.first.strength() < strength::required)
            priorities[each.first.strength()].push_back({each.first, 1.0});
        else if (!DarlingLayoutUnlessUnsatisfiable([&] { solver.addConstraint(each.first); }))
            continue;
        sources.push_back({each.first, each.second});
    }
    for (const auto &each : priorities)
        preserveOptimum(solver, each.second);
    std::vector<std::string> names;
    for (const void *name : determiningSources(solver, sources, {coordinate}))
        names.push_back((const char *)name);
    return names;
}

static void affecting() {
    using Names = std::vector<std::string>;
    Variable left, width, otherLeft, otherWidth;
    // Only the priority that decides, and the unmet one is not in the list.
    assert((sourcesOf({{(width == 100.0) | 500.0, "low"}, {width == 50.0, "high"}}, Expression(Term(width))) == Names{"high"}));
    // One of two that say the same, and no inequality that is met by an equation anyway.
    assert((sourcesOf({{width == 50.0, "a"}, {width == 50.0, "b"}, {width <= 50.0, "limit"}}, Expression(Term(width))) == Names{"a"}));
    assert((sourcesOf({{width <= 50.0, "limit"}, {(width == 50.0) | 400.0, "a"}}, Expression(Term(width))) == Names{"a"}));
    // A limit that stops a wish decides; a loose one does not.
    assert((sourcesOf({{width <= 50.0, "limit"}, {width <= 80.0, "loose"}, {(width == 60.0) | 400.0, "wish"}},
                      Expression(Term(width))) == Names{"limit"}));
    // A chain: the neighbour's constraints count, what hangs off the view does not.
    std::vector<std::pair<Constraint, const char *>> chain = {
        {left == 10.0, "left"}, {width == 20.0, "width"}, {otherLeft == left + width + 5.0, "gap"}, {otherWidth == width, "equal"}};
    assert((sourcesOf(chain, Expression(Term(left))) == Names{"left"}));
    assert((sourcesOf(chain, Expression(Term(otherLeft))) == Names{"left", "width", "gap"}));
    assert((sourcesOf(chain, Expression(Term(otherWidth))) == Names{"width", "equal"}));
}

using Row = std::array<int, 4>;
using Matrix = std::vector<Row>;

// Exhaust all square minors, using a permutation expansion of the determinant.
// The largest nonzero minor is the rank, with exact integer arithmetic here.
static int rank(const Matrix &matrix) {
    for (int n = std::min(matrix.size(), size_t(4)); n > 0; --n) {
        for (unsigned rows = 1; rows < (1u << matrix.size()); ++rows) {
            if (__builtin_popcount(rows) != n)
                continue;
            const Row *minor[4];
            for (size_t r = 0, pos = 0; r < matrix.size(); ++r)
                if (rows & (1u << r))
                    minor[pos++] = &matrix[r];
            for (unsigned cols = 1; cols < 16; ++cols) {
                if (__builtin_popcount(cols) != n)
                    continue;
                unsigned order[4];
                for (unsigned c = 0, pos = 0; c < 4; ++c)
                    if (cols & (1u << c))
                        order[pos++] = c;
                int det = 0;
                do {
                    int term = 1;
                    for (int i = 0; i < n; ++i) {
                        term *= (*minor[i])[order[i]];
                        for (int j = 0; j < i; ++j)
                            if (order[j] > order[i])
                                term = -term;
                    }
                    det += term;
                } while (std::next_permutation(order, order + n));
                if (det != 0)
                    return n;
            }
        }
    }
    return 0;
}

static void randomEqualities() {
    std::mt19937 random(1729);
    std::uniform_int_distribution<int> count(0, 6), coefficient(-3, 3);
    for (int trial = 0; trial < 1000; ++trial) {
        Solver solver;
        Matrix matrix;
        std::array<Variable, 4> variables;
        for (int remaining = count(random); remaining > 0; --remaining) {
            Row row;
            std::vector<Term> terms;
            double constant = 0;
            for (size_t i = 0; i < row.size(); ++i) {
                row[i] = coefficient(random);
                terms.emplace_back(variables[i], row[i]);
                constant += row[i] * (double)(i + 1);
            }
            matrix.push_back(row);
            solver.addConstraint(Expression(std::move(terms)) == constant);
        }
        int originalRank = rank(matrix);
        for (size_t i = 0; i < variables.size(); ++i) {
            Row unit = {};
            unit[i] = 1;
            matrix.push_back(unit);
            assert(moveAlongFace(solver, {Expression(Term(variables[i]))}) == (rank(matrix) > originalRank));
            matrix.pop_back();
        }
    }
}

int main() {
    frames();
    priorities();
    guides();
    affecting();
    randomEqualities();
    std::cout << "CoreAutoLayout diagnostics passed, including 1,000 rank comparisons.\n";
}
