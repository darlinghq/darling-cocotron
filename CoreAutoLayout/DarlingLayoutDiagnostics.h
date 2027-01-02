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

#pragma once

#include "third_party/kiwi/kiwi.h"
#include <algorithm>
#include <cmath>
#include <map>
#include <vector>

namespace DarlingLayoutDiagnostics {

inline double value(const kiwi::Solver &solver, const kiwi::Expression &expression) {
    double result = expression.constant();
    for (const kiwi::Term &term : expression.terms())
        result += term.coefficient() * solver.valueFor(term.variable());
    return result;
}

struct Preference {
    kiwi::Constraint constraint;
    double weight;
};

// Keep the whole optimum of a priority. Freezing individual residuals would
// select one point on that face and hide ambiguity from the query.
inline void preserveOptimum(kiwi::Solver &solver, const std::vector<Preference> &preferences) {
    std::vector<kiwi::Term> terms;
    for (const Preference &item : preferences) {
        if (item.weight <= 0)
            continue;
        kiwi::Variable error;
        const auto &expression = item.constraint.expression();
        if (item.constraint.op() != kiwi::OP_GE)
            solver.addConstraint(error >= expression);
        if (item.constraint.op() != kiwi::OP_LE)
            solver.addConstraint(error >= -expression);
        if (item.constraint.op() != kiwi::OP_EQ)
            solver.addConstraint(error >= 0.0);
        terms.emplace_back(error, item.weight);
    }
    if (terms.empty())
        return;
    kiwi::Expression cost(std::move(terms));
    const auto objective = (cost == 0.0) | 1.0;
    solver.addConstraint(objective);
    solver.addConstraint(cost == value(solver, cost));
    solver.removeConstraint(objective);
}

// Try each direction on the optimum face. The temporary objective lets the
// simplex pivot past zero-length steps at a degenerate vertex. Bounded and
// unbounded faces both work because the target is just one point away.
inline bool moveAlongFace(kiwi::Solver &solver, const std::vector<kiwi::Expression> &coordinates,
                          const std::vector<double> *displayed = nullptr) {
    for (size_t i = 0; i < coordinates.size(); ++i) {
        const auto &coordinate = coordinates[i];
        double start = value(solver, coordinate);
        for (double step : {1.0, -1.0}) {
            const auto target = (coordinate == start + step) | 1.0;
            solver.addConstraint(target);
            double reached = value(solver, coordinate);
            if (!kiwi::impl::nearZero(reached - start)) {
                if (displayed != nullptr) {
                    if (kiwi::impl::nearZero(reached - (*displayed)[i]))
                        reached = start;
                    solver.addConstraint(coordinate == reached);
                }
                solver.removeConstraint(target);
                return true;
            }
            solver.removeConstraint(target);
        }
    }
    return false;
}

// A constraint of the layout and the object the caller knows it by, or null for one that an item stands for by itself.
struct Source {
    kiwi::Constraint constraint;
    const void *object;
};

// The constraints that fix the coordinates at the solution: those a linear combination of which gives a coordinate.
// Of several that say the same, only the first counts, in the order of priority with equations ahead of inequalities.
// A constraint that is not met with equality fixes nothing. Returned in the order of priority.
inline std::vector<const void *> determiningSources(const kiwi::Solver &solver, const std::vector<Source> &sources,
                                                    const std::vector<kiwi::Expression> &coordinates) {
    using Terms = std::map<kiwi::Variable, double>;
    using Mix = std::map<size_t, double>;
    struct Row { kiwi::Variable pivot; Terms terms; Mix mix; };
    const double tiny = 1e-9;
    std::vector<size_t> order;
    for (size_t i = 0; i < sources.size(); ++i)
        if (std::fabs(value(solver, sources[i].constraint.expression())) < 1e-6)
            order.push_back(i);
    std::stable_sort(order.begin(), order.end(), [&](size_t a, size_t b) {
        const kiwi::Constraint &one = sources[a].constraint, &other = sources[b].constraint;
        bool equation = one.op() == kiwi::OP_EQ, otherEquation = other.op() == kiwi::OP_EQ;
        return equation != otherEquation ? equation : one.strength() > other.strength();
    });

    std::vector<Row> rows;
    std::map<kiwi::Variable, size_t> rowOfPivot;
    auto subtract = [&](auto &from, const auto &what, double factor) {
        for (const auto &each : what) {
            double &entry = from[each.first];
            entry -= each.second * factor;
            if (std::fabs(entry) < tiny)
                from.erase(each.first);
        }
    };
    // Eliminates the pivots of the rows so far. No row holds the pivot of an older one, so going from the oldest to the
    // newest brings none back.
    auto reduce = [&](Terms &terms, Mix &mix) {
        for (;;) {
            size_t oldest = rows.size();
            for (const auto &term : terms) {
                auto found = rowOfPivot.find(term.first);
                if (found != rowOfPivot.end())
                    oldest = std::min(oldest, found->second);
            }
            if (oldest == rows.size())
                return;
            const Row &row = rows[oldest];
            double factor = terms.at(row.pivot) / row.terms.at(row.pivot);
            subtract(mix, row.mix, factor);
            subtract(terms, row.terms, factor);
            terms.erase(row.pivot);
        }
    };
    auto termsOf = [](const kiwi::Expression &expression) {
        Terms all, terms;
        for (const kiwi::Term &term : expression.terms())
            all[term.variable()] += term.coefficient();
        for (const auto &term : all)
            if (!kiwi::impl::nearZero(term.second))
                terms.insert(term);
        return terms;
    };
    for (size_t i : order) {
        Terms terms = termsOf(sources[i].constraint.expression());
        Mix mix = {{i, 1.0}};
        reduce(terms, mix);
        if (terms.empty())
            continue;
        auto largest = std::max_element(terms.begin(), terms.end(), [](const auto &a, const auto &b) {
            return std::fabs(a.second) < std::fabs(b.second);
        });
        rowOfPivot[largest->first] = rows.size();
        rows.push_back(Row{largest->first, terms, mix});
    }

    std::vector<bool> used(sources.size(), false);
    for (const kiwi::Expression &coordinate : coordinates) {
        Terms terms = termsOf(coordinate);
        Mix mix;
        reduce(terms, mix);
        for (const auto &each : mix)
            used[each.first] = true;
    }
    std::vector<size_t> found;
    for (size_t i = 0; i < sources.size(); ++i)
        if (used[i] && sources[i].object)
            found.push_back(i);
    std::stable_sort(found.begin(), found.end(), [&](size_t a, size_t b) {
        return sources[a].constraint.strength() > sources[b].constraint.strength();
    });
    std::vector<const void *> result;
    for (size_t i : found)
        result.push_back(sources[i].object);
    return result;
}

}
