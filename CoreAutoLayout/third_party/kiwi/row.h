/*-----------------------------------------------------------------------------
| Copyright (c) 2013-2026, Nucleic Development Team.
|
| Distributed under the terms of the Modified BSD License.
|
| The full license is in the file LICENSE, distributed with this software.
|----------------------------------------------------------------------------*/
#pragma once
#include <cstddef>
#include <utility>
#include <vector>
#include "symbol.h"
#include "util.h"

namespace kiwi
{

namespace impl
{

class Row
{

public:
    struct Cell
    {
        Symbol first;
        Symbol::Id columnIndex;
        double second;
    };
    using CellMap = std::vector<Cell>;

    Row() : Row(0.0) {}

    Row(double constant) : m_constant(constant) {}

    Row(const Row &other) {
        m_constant = other.m_constant;
        m_cells = other.m_cells;
    }

    Row(Row &&other) noexcept {
        m_constant = other.m_constant;
        m_cells = std::move(other.m_cells);
    }

    Row& operator=(const Row &other) {
        if (this != &other) {
            m_constant = other.m_constant;
            m_cells = other.m_cells;
        }
        return *this;
    }

    Row& operator=(Row &&other) noexcept {
        if (this != &other) {
            m_constant = other.m_constant;
            m_cells = std::move(other.m_cells);
        }
        return *this;
    }

    ~Row() = default;

    const CellMap &cells() const
    {
        return m_cells;
    }

    CellMap &cells()
    {
        return m_cells;
    }

    void setColumnIndex(Symbol::Id id, Symbol::Id index)
    {
        m_cells[lowerBoundIndex(id)].columnIndex = index;
    }

    double constant() const
    {
        return m_constant;
    }

    /* Add a constant value to the row constant.

	The new value of the constant is returned.

	*/
    double add(double value)
    {
        return m_constant += value;
    }

    /* Insert a symbol into the row with a given coefficient.

	If the symbol already exists in the row, the coefficient will be
	added to the existing coefficient. If the resulting coefficient
	is zero, the symbol will be removed from the row.

	*/
    void insert(const Symbol &symbol, double coefficient = 1.0)
    {
        std::size_t pos = lowerBoundIndex(symbol.id());
        if (pos < m_cells.size() && m_cells[pos].first.id() == symbol.id())
        {
            double next = m_cells[pos].second + coefficient;
            if (nearZero(next))
                m_cells.erase(posIter(pos));
            else
                m_cells[pos].second = next;
        }
        else if (!nearZero(coefficient))
        {
            m_cells.insert(posIter(pos), Cell{symbol, 0, coefficient});
        }
    }

    /* Insert a row into this row with a given coefficient.

	The constant and the cells of the other row will be multiplied by
	the coefficient and added to this row. Any cell with a resulting
	coefficient of zero will be removed from the row.

	*/
    void insert(const Row &other, double coefficient = 1.0)
    {
        if (this == &other)
        {
            Row copy(other);
            insert(copy, coefficient);
            return;
        }
        m_constant += other.m_constant * coefficient;

        addCells(other, coefficient, [](Symbol::Id) { return 0u; }, [](Symbol::Id, Symbol::Id) {});
    }

    /* Remove the given symbol from the row.

	*/
    void remove(const Symbol &symbol)
    {
        std::size_t pos = lowerBoundIndex(symbol.id());
        if (pos < m_cells.size() && m_cells[pos].first.id() == symbol.id())
            m_cells.erase(posIter(pos));
    }

    /* Reverse the sign of the constant and all cells in the row.

	*/
    void reverseSign()
    {
        m_constant = -m_constant;
        for (auto &cellPair : m_cells)
            cellPair.second = -cellPair.second;
    }

    /* Solve the row for the given symbol.

	This method assumes the row is of the form a * x + b * y + c = 0
	and (assuming solve for x) will modify the row to represent the
	right hand side of x = -b/a * y - c / a. The target symbol will
	be removed from the row, and the constant and other cells will
	be multiplied by the negative inverse of the target coefficient.

	The given symbol *must* exist in the row.

	*/
    void solveFor(const Symbol &symbol)
    {
        std::size_t pos = lowerBoundIndex(symbol.id());
        double coeff = -1.0 / m_cells[pos].second;
        m_cells.erase(posIter(pos));
        m_constant *= coeff;
        for (auto &cellPair : m_cells)
            cellPair.second *= coeff;
    }

    /* Solve the row for the given symbols.

	This method assumes the row is of the form x = b * y + c and will
	solve the row such that y = x / b - c / b. The rhs symbol will be
	removed from the row, the lhs added, and the result divided by the
	negative inverse of the rhs coefficient.

	The lhs symbol *must not* exist in the row, and the rhs symbol
	*must* exist in the row.

	*/
    void solveFor(const Symbol &lhs, const Symbol &rhs)
    {
        insert(lhs, -1.0);
        solveFor(rhs);
    }

    /* Get the coefficient for the given symbol.

	If the symbol does not exist in the row, zero will be returned.

	*/
    double coefficientFor(const Symbol &symbol) const
    {
        std::size_t pos = lowerBoundIndex(symbol.id());
        if (pos < m_cells.size() && m_cells[pos].first.id() == symbol.id())
            return m_cells[pos].second;
        return 0.0;
    }

    /* Substitute a symbol with the data from another row.

	Given a row of the form a * x + b and a substitution of the
	form x = 3 * y + c the row will be updated to reflect the
	expression 3 * a * y + a * c + b.

	If the symbol does not exist in the row, this is a no-op.

	*/
    void substitute(const Symbol &symbol, const Row &row)
    {
        substitute(symbol, row, [](Symbol::Id) { return 0u; }, [](Symbol::Id, Symbol::Id) {});
    }

    /* Substitute symbol and report column membership additions/removals for other symbols.
       The caller detaches symbol's own column list before invoking this method. */
    template <typename OnAdd, typename OnRemove>
    void substitute(const Symbol &symbol, const Row &row, OnAdd &&onAdd, OnRemove &&onRemove)
    {
        if (this == &row)
        {
            Row copy(row);
            substitute(symbol, copy, onAdd, onRemove);
            return;
        }
        std::size_t idx = lowerBoundIndex(symbol.id());
        if (idx >= m_cells.size() || m_cells[idx].first.id() != symbol.id())
            return;

        double coefficient = m_cells[idx].second;
        m_cells.erase(posIter(idx));
        m_constant += row.m_constant * coefficient;
        addCells(row, coefficient, onAdd, onRemove);
    }

    // Remap symbol IDs using an order-preserving lookup table.
    void remapSymbols(const std::vector<Symbol::Id> &idMap)
    {
        for (auto &cellPair : m_cells)
        {
            Symbol::Id oldSymId = cellPair.first.id();
            cellPair.first = Symbol(cellPair.first.type(), idMap[static_cast<std::size_t>(oldSymId)]);
        }
    }

private:
    template <typename OnAdd, typename OnRemove>
    void addCells(const Row &row, double coefficient, OnAdd onAdd, OnRemove onRemove)
    {
        std::size_t pos = 0;
        const bool dense = row.m_cells.size() >= m_cells.size() / 4;
        for (const auto &cellPair : row.m_cells)
        {
            // The input is sorted: never search the cells just visited again.
            Symbol::Id id = cellPair.first.id();
            if (dense)
            {
                while (pos < m_cells.size() && m_cells[pos].first.id() < id)
                    ++pos;
            }
            else
                pos = lowerBoundIndex(id, pos);

            double delta = cellPair.second * coefficient;
            if (pos < m_cells.size() && m_cells[pos].first.id() == id)
            {
                double next = m_cells[pos].second + delta;
                if (nearZero(next))
                {
                    onRemove(id, m_cells[pos].columnIndex);
                    m_cells.erase(posIter(pos));
                }
                else
                    m_cells[pos++].second = next;
            }
            else if (!nearZero(delta))
            {
                m_cells.insert(posIter(pos), Cell{cellPair.first, 0, delta});
                m_cells[pos].columnIndex = onAdd(id);
                ++pos;
            }
        }
    }

    CellMap::iterator posIter(std::size_t pos)
    {
        return m_cells.begin() + static_cast<CellMap::difference_type>(pos);
    }

    std::size_t lowerBoundIndex(Symbol::Id symId, std::size_t lo = 0) const
    {
        const auto *data = m_cells.data();
        std::size_t hi = m_cells.size();
        if (hi - lo <= 8)
        {
            while (lo < hi && data[lo].first.id() < symId)
                ++lo;
            return lo;
        }
        while (lo < hi)
        {
            std::size_t mid = lo + (hi - lo) / 2;
            if (data[mid].first.id() < symId)
                lo = mid + 1;
            else
                hi = mid;
        }
        return lo;
    }

    CellMap m_cells;
    double m_constant;
};

} // namespace impl

} // namespace kiwi
