/*-----------------------------------------------------------------------------
| Copyright (c) 2013-2026, Nucleic Development Team.
|
| Distributed under the terms of the Modified BSD License.
|
| The full license is in the file LICENSE, distributed with this software.
|----------------------------------------------------------------------------*/
#pragma once
#include <algorithm>
#include <cmath>
#include <cstddef>
#include <cstdint>
#include <limits>
#include <memory>
#include <unordered_map>
#include <vector>
#include "constraint.h"
#include "errors.h"
#include "expression.h"
#include "maptype.h"
#include "row.h"
#include "symbol.h"
#include "term.h"
#include "util.h"
#include "variable.h"


namespace kiwi
{

namespace impl
{

class SolverImpl
{
	friend class DebugHelper;

	struct Tag
	{
		Symbol marker;
		Symbol other;
	};

	struct EditInfo
	{
		Tag tag;
		Constraint constraint;
		double constant;
	};

	using VarMap = MapType<Variable, Symbol>;

	using CnMap = std::unordered_map<Constraint, Tag, Constraint::Hash>;

	using EditMap = MapType<Variable, EditInfo>;

	struct DualOptimizeGuard
	{
		DualOptimizeGuard( SolverImpl& impl ) : m_impl( impl ) {}
		~DualOptimizeGuard() { m_impl.dualOptimize(); }
		SolverImpl& m_impl;
	};

public:

	SolverImpl() : m_objective( new Row() ), m_rowCount( 0 ), m_id_tick( 1 ) {}

	SolverImpl( const SolverImpl& ) = delete;

	SolverImpl( SolverImpl&& ) = delete;

	~SolverImpl() { clearRows(); }

	/* Add a constraint to the solver.

	Throws
	------
	DuplicateConstraint
		The given constraint has already been added to the solver.

	UnsatisfiableConstraint
		The given constraint is required and cannot be satisfied.

	*/
	void addConstraint( const Constraint& constraint )
	{
		if( m_cns.find( constraint ) != m_cns.end() )
			throw DuplicateConstraint( constraint );

		// Creating a row causes symbols to be reserved for the variables
		// in the constraint. If this method exits with an exception,
		// then its possible those variables will linger in the var map.
		// Since its likely that those variables will be used in other
		// constraints and since exceptional conditions are uncommon,
		// i'm not too worried about aggressive cleanup of the var map.
		Tag tag;
		std::unique_ptr<Row> rowptr( createRow( constraint, tag ) );
		Symbol subject( chooseSubject( *rowptr, tag ) );

		// If chooseSubject could not find a valid entering symbol, one
		// last option is available if the entire row is composed of
		// dummy variables. If the constant of the row is zero, then
		// this represents redundant constraints and the new dummy
		// marker can enter the basis. If the constant is non-zero,
		// then it represents an unsatisfiable constraint.
		if( subject.type() == Symbol::Invalid && allDummies( *rowptr ) )
		{
			if( !nearZero( rowptr->constant() ) )
				throw UnsatisfiableConstraint( constraint );
			else
				subject = tag.marker;
		}

		// If an entering symbol still isn't found, then the row must
		// be added using an artificial variable. If that fails, then
		// the row represents an unsatisfiable constraint.
		if( subject.type() == Symbol::Invalid )
		{
			if( !addWithArtificialVariable( *rowptr ) )
			{
				// The artificial phase pivoted away from the optimum, and the solver stays in use.
				optimize( *m_objective );
				throw UnsatisfiableConstraint( constraint );
			}
		}
		else
		{
			rowptr->solveFor( subject );
			substitute( subject, *rowptr );
			insertRow( subject, rowptr.release() );
		}

		m_cns.emplace( constraint, tag );

		// Optimizing after each constraint is added performs less
		// aggregate work due to a smaller average system size. It
		// also ensures the solver remains in a consistent state.
		optimize( *m_objective );
	}

	/* Remove a constraint from the solver.

	Throws
	------
	UnknownConstraint
		The given constraint has not been added to the solver.

	*/
	void removeConstraint( const Constraint& constraint )
	{
		auto cn_it = m_cns.find( constraint );
		if( cn_it == m_cns.end() )
			throw UnknownConstraint( constraint );

		Tag tag( cn_it->second );
		m_cns.erase( cn_it );

		// Remove the error effects from the objective function
		// *before* pivoting, or substitutions into the objective
		// will lead to incorrect solver results.
		removeConstraintEffects( constraint, tag );

		// If the marker is basic, simply drop the row. Otherwise,
		// pivot the marker into the basis and then drop the row.
		if( findRow( tag.marker ) != nullptr )
		{
			std::unique_ptr<Row> rowptr( takeRow( tag.marker ) );
		}
		else
		{
			Symbol leaving( getMarkerLeavingRow( tag.marker ) );
			if( leaving.type() == Symbol::Invalid )
				throw InternalSolverError( "failed to find leaving row" );
			std::unique_ptr<Row> rowptr( takeRow( leaving ) );
			rowptr->solveFor( leaving, tag.marker );
			substitute( tag.marker, *rowptr );
		}

		// Optimizing after each constraint is removed ensures that the
		// solver remains consistent. It makes the solver api easier to
		// use at a small tradeoff for speed.
		optimize( *m_objective );
		maybeCompactSymbolIds();
	}

	/* Test whether a constraint has been added to the solver.

	*/
	bool hasConstraint( const Constraint& constraint ) const
	{
		return m_cns.find( constraint ) != m_cns.end();
	}

	// Each pair is a required constraint and its replacement with a new
	// constant. The markers give the translation of the current basis.
	template <typename Check>
	bool tryEditConstants( const std::vector<std::pair<Constraint, Constraint>>& edits, Check check )
	{
		std::vector<double> changes( m_rowById.size() );
		double objectiveChange = 0.0;
		// Inexact or large changes can use the normal pivot path.
		auto smallInteger = []( double x ) { return std::abs( x ) <= 1048576 && std::trunc( x ) == x; };
		for( const auto& edit : edits )
		{
			auto found = m_cns.find( edit.first );
			if( found == m_cns.end() || hasConstraint( edit.second ) ||
				edit.first.strength() != strength::required || edit.second.strength() != strength::required ||
				edit.first.op() != edit.second.op() )
				return false;
			Symbol marker = found->second.marker;
			double delta = edit.second.expression().constant() - edit.first.expression().constant();
			if( !smallInteger( delta ) )
				return false;
			if( edit.first.op() == OP_GE )
				delta = -delta;
			std::size_t index = static_cast<std::size_t>( marker.id() );
			if( findRow( marker ) )
				changes[index] -= delta;
			else if( index < m_cols.size() )
				for( Symbol::Id id : m_cols[index] )
				{
					double change = m_rowById[id]->coefficientFor( marker ) * delta;
					if( !smallInteger( change ) )
						return false;
					changes[id] += change;
				}
			objectiveChange += m_objective->coefficientFor( marker ) * delta;
		}

		for( std::size_t i = 0; i < changes.size(); ++i )
		{
			if( changes[i] == 0.0 )
				continue;
			double before = m_rowById[i]->constant();
			double after = before + changes[i];
			if( !smallInteger( before ) || !smallInteger( after ) ||
				( m_rowTypeById[i] != Symbol::External && ( before < 0.0 || after < 0.0 ) ) ||
				( m_rowTypeById[i] == Symbol::Dummy && ( before != 0.0 || after != 0.0 ) ) )
				return false;
		}

		std::vector<std::pair<Variable, double>> shifts;
		for( const auto& entry : m_vars )
		{
			std::size_t i = static_cast<std::size_t>( entry.second.id() );
			if( i < changes.size() && changes[i] != 0.0 )
				shifts.emplace_back( entry.first, changes[i] );
		}
		if( !check( shifts ) )
			return false;

		for( const auto& edit : edits )
		{
			Tag tag = m_cns.find( edit.first )->second;
			m_cns.emplace( edit.second, tag );
			m_cns.erase( edit.first );
		}
		for( std::size_t i = 0; i < changes.size(); ++i )
			if( changes[i] != 0.0 )
				m_rowById[i]->add( changes[i] );
		m_objective->add( objectiveChange );
		updateVariables();
		return true;
	}

	/* Add an edit variable to the solver.

	This method should be called before the `suggestValue` method is
	used to supply a suggested value for the given edit variable.

	Throws
	------
	DuplicateEditVariable
		The given edit variable has already been added to the solver.

	BadRequiredStrength
		The given strength is >= required.

	*/
	void addEditVariable( const Variable& variable, double strength )
	{
		if( m_edits.find( variable ) != m_edits.end() )
			throw DuplicateEditVariable( variable );
		strength = strength::clip( strength );
		if( strength == strength::required )
			throw BadRequiredStrength();
		Constraint cn( Expression( variable ), OP_EQ, strength );
		addConstraint( cn );
		EditInfo info;
		info.tag = m_cns[ cn ];
		info.constraint = cn;
		info.constant = 0.0;
		m_edits[ variable ] = info;
	}

	/* Remove an edit variable from the solver.

	Throws
	------
	UnknownEditVariable
		The given edit variable has not been added to the solver.

	*/
	void removeEditVariable( const Variable& variable )
	{
		auto it = m_edits.find( variable );
		if( it == m_edits.end() )
			throw UnknownEditVariable( variable );
		removeConstraint( it->second.constraint );
		m_edits.erase( it );
	}

	/* Test whether an edit variable has been added to the solver.

	*/
	bool hasEditVariable( const Variable& variable ) const
	{
		return m_edits.find( variable ) != m_edits.end();
	}

	/* Suggest a value for the given edit variable.

	This method should be used after an edit variable as been added to
	the solver in order to suggest the value for that variable.

	Throws
	------
	UnknownEditVariable
		The given edit variable has not been added to the solver.

	*/
	void suggestValue( const Variable& variable, double value )
	{
		auto it = m_edits.find( variable );
		if( it == m_edits.end() )
			throw UnknownEditVariable( variable );

		DualOptimizeGuard guard( *this );
		EditInfo& info = it->second;
		double delta = value - info.constant;
		info.constant = value;

		// Check first if the positive error variable is basic.
		Row* row = findRow( info.tag.marker );
		if( row != nullptr )
		{
			if( row->add( -delta ) < 0.0 )
				m_infeasible_rows.push_back( info.tag.marker );
			return;
		}

		// Check next if the negative error variable is basic.
		row = findRow( info.tag.other );
		if( row != nullptr )
		{
			if( row->add( delta ) < 0.0 )
				m_infeasible_rows.push_back( info.tag.other );
			return;
		}

		// Otherwise update each row where the error variable appears.
		std::size_t markerId = static_cast<std::size_t>( info.tag.marker.id() );
		if( markerId < m_cols.size() )
		{
			std::size_t infeasBase = m_infeasible_rows.size();
			for( Symbol::Id rowId : m_cols[ markerId ] )
			{
				std::size_t rowIdx = static_cast<std::size_t>( rowId );
				Row* r = m_rowById[ rowIdx ];
				double coeff = r->coefficientFor( info.tag.marker );
				if( coeff != 0.0 &&
					r->add( delta * coeff ) < 0.0 &&
					m_rowTypeById[ rowIdx ] != Symbol::External )
					m_infeasible_rows.push_back( Symbol( static_cast<Symbol::Type>( m_rowTypeById[ rowIdx ] ), rowId ) );
			}
			if( m_infeasible_rows.size() - infeasBase > 1 )
				std::sort( m_infeasible_rows.begin() + static_cast<std::ptrdiff_t>( infeasBase ), m_infeasible_rows.end() );
		}
	}

	// Read the tableau without publishing any values in the shared Variables.
	double valueFor( const Variable& variable ) const
	{
		auto found = m_vars.find( variable );
		if( found == m_vars.end() )
			return 0.0;
		const Row* row = findRow( found->second );
		return row ? row->constant() : 0.0;
	}

	/* Update the values of the external solver variables.

	*/
	void updateVariables()
	{
		for (auto &varPair : m_vars)
		{
			Variable& var = varPair.first;
			Row* row = findRow( varPair.second );
			if( row == nullptr )
				var.setValue( 0.0 );
			else
				var.setValue( row->constant() );
		}
	}

	/* Reset the solver to the empty starting condition.

	This method resets the internal solver state to the empty starting
	condition, as if no constraints or edit variables have been added.
	This can be faster than deleting the solver and creating a new one
	when the entire system must change, since it can avoid unecessary
	heap (de)allocations.

	*/
	void reset()
	{
		clearRows();
		m_cns.clear();
		m_vars.clear();
		m_edits.clear();
		m_infeasible_rows.clear();
		m_objective.reset( new Row() );
		m_artificial.reset();
		m_id_tick = 1;
	}

	SolverImpl& operator=( const SolverImpl& ) = delete;

	SolverImpl& operator=( SolverImpl&& ) = delete;

private:

	void clearRows()
	{
		for( Row* row : m_rowById )
			delete row;
		m_rowById.clear();
		m_rowTypeById.clear();
		m_cols.clear();
		m_rowCount = 0;
	}

	Row* findRow( const Symbol& sym ) const
	{
		std::size_t symIdx = static_cast<std::size_t>( sym.id() );
		return symIdx < m_rowById.size() ? m_rowById[ symIdx ] : nullptr;
	}

	Symbol::Id colAdd( Symbol::Id colId, Symbol::Id rowId )
	{
		std::size_t colIdx = static_cast<std::size_t>( colId );
		if( colIdx >= m_cols.size() )
			m_cols.resize( colIdx + 1 );
		m_cols[ colIdx ].push_back( rowId );
		return static_cast<Symbol::Id>( m_cols[ colIdx ].size() - 1 );
	}

	void colRemove( Symbol::Id colId, Symbol::Id index )
	{
		auto& col = m_cols[ static_cast<std::size_t>( colId ) ];
		Symbol::Id last = col.back();
		col.pop_back();
		// Keep the column's swap removal order for pivot ties.
		if( index < col.size() )
		{
			col[ index ] = last;
			m_rowById[ static_cast<std::size_t>( last ) ]->setColumnIndex( colId, index );
		}
	}

	void insertRow( const Symbol& sym, Row* row )
	{
		Symbol::Id symId = sym.id();
		std::size_t rowIdx = static_cast<std::size_t>( symId );
		if( rowIdx >= m_rowById.size() )
		{
			m_rowById.resize( rowIdx + 1, nullptr );
			m_rowTypeById.resize( rowIdx + 1, static_cast<uint8_t>( Symbol::Invalid ) );
		}
		m_rowById[ rowIdx ] = row;
		m_rowTypeById[ rowIdx ] = static_cast<uint8_t>( sym.type() );
		++m_rowCount;
		for( auto& cell : row->cells() )
			cell.columnIndex = colAdd( cell.first.id(), symId );
	}

	Row* takeRow( const Symbol& sym )
	{
		Symbol::Id symId = sym.id();
		std::size_t rowIdx = static_cast<std::size_t>( symId );
		Row* row = m_rowById[ rowIdx ];
		m_rowById[ rowIdx ] = nullptr;
		m_rowTypeById[ rowIdx ] = static_cast<uint8_t>( Symbol::Invalid );
		--m_rowCount;
		for( const auto& cell : row->cells() )
			colRemove( cell.first.id(), cell.columnIndex );
		return row;
	}

	void maybeCompactSymbolIds()
	{
		if( !m_infeasible_rows.empty() || m_artificial.get() != nullptr )
			return;
		std::size_t activeEstimate = m_vars.size() + m_rowCount;
		if( m_id_tick > static_cast<Symbol::Id>( activeEstimate * 4 + 1024 ) )
			compactSymbolIds();
	}

	void compactSymbolIds()
	{
		std::vector<Symbol::Id> idMap( static_cast<std::size_t>( m_id_tick ), 0 );
		auto mark = [&]( const Symbol& sym ) {
			if( sym.type() != Symbol::Invalid )
			{
				std::size_t idx = static_cast<std::size_t>( sym.id() );
				if( idx < idMap.size() )
					idMap[ idx ] = 1;
			}
		};
		for( const auto& vp : m_vars )
			mark( vp.second );
		for( const auto& cp : m_cns )
		{
			mark( cp.second.marker );
			mark( cp.second.other );
		}
		for( const auto& ep : m_edits )
		{
			mark( ep.second.tag.marker );
			mark( ep.second.tag.other );
		}
		for( std::size_t rowIdx = 0; rowIdx < m_rowById.size(); ++rowIdx )
		{
			if( m_rowById[ rowIdx ] != nullptr )
			{
				idMap[ rowIdx ] = 1;
				for( const auto& cell : m_rowById[ rowIdx ]->cells() )
					mark( cell.first );
			}
		}
		for( const auto& cell : m_objective->cells() )
			mark( cell.first );
		for( const Symbol& sym : m_infeasible_rows )
			mark( sym );

		Symbol::Id nextId = 1;
		for( std::size_t oldIdx = 1; oldIdx < idMap.size(); ++oldIdx )
		{
			if( idMap[ oldIdx ] != 0 )
				idMap[ oldIdx ] = nextId++;
		}

		auto remap = [&]( Symbol& sym ) {
			if( sym.type() != Symbol::Invalid )
				sym = Symbol( sym.type(), idMap[ static_cast<std::size_t>( sym.id() ) ] );
		};
		for( auto& vp : m_vars )
			remap( vp.second );
		for( auto& cp : m_cns )
		{
			remap( cp.second.marker );
			remap( cp.second.other );
		}
		for( auto& ep : m_edits )
		{
			remap( ep.second.tag.marker );
			remap( ep.second.tag.other );
		}
		m_objective->remapSymbols( idMap );
		for( Symbol& sym : m_infeasible_rows )
			remap( sym );

		std::vector<Row*> newRowById( static_cast<std::size_t>( nextId ), nullptr );
		std::vector<uint8_t> newRowTypeById( static_cast<std::size_t>( nextId ), static_cast<uint8_t>( Symbol::Invalid ) );
		std::vector<std::vector<Symbol::Id>> newCols( static_cast<std::size_t>( nextId ) );
		for( std::size_t oldIdx = 0; oldIdx < m_rowById.size(); ++oldIdx )
		{
			Row* row = m_rowById[ oldIdx ];
			if( row == nullptr )
				continue;
			row->remapSymbols( idMap );
			Symbol::Id newRowId = idMap[ oldIdx ];
			std::size_t newRowIdx = static_cast<std::size_t>( newRowId );
			newRowById[ newRowIdx ] = row;
			newRowTypeById[ newRowIdx ] = m_rowTypeById[ oldIdx ];
			for( auto& cell : row->cells() )
			{
				auto& col = newCols[ static_cast<std::size_t>( cell.first.id() ) ];
				cell.columnIndex = static_cast<Symbol::Id>( col.size() );
				col.push_back( newRowId );
			}
		}
		m_rowById.swap( newRowById );
		m_rowTypeById.swap( newRowTypeById );
		m_cols.swap( newCols );
		m_id_tick = nextId;
	}

	/* Get the symbol for the given variable.

	If a symbol does not exist for the variable, one will be created.

	*/
	Symbol getVarSymbol( const Variable& variable )
	{
		auto it = m_vars.find( variable );
		if( it != m_vars.end() )
			return it->second;
		Symbol symbol( nextSymbol( Symbol::External ) );
		m_vars[ variable ] = symbol;
		return symbol;
	}

	/* Create a new Row object for the given constraint.

	The terms in the constraint will be converted to cells in the row.
	Any term in the constraint with a coefficient of zero is ignored.
	This method uses the `getVarSymbol` method to get the symbol for
	the variables added to the row. If the symbol for a given cell
	variable is basic, the cell variable will be substituted with the
	basic row.

	The necessary slack and error variables will be added to the row.
	If the constant for the row is negative, the sign for the row
	will be inverted so the constant becomes positive.

	The tag will be updated with the marker and error symbols to use
	for tracking the movement of the constraint in the tableau.

	*/
	std::unique_ptr<Row> createRow( const Constraint& constraint, Tag& tag )
	{
		const Expression& expr( constraint.expression() );
		std::unique_ptr<Row> row( new Row( expr.constant() ) );

		// Substitute the current basic variables into the row.
		for (const auto &term : expr.terms())
		{
			if( !nearZero( term.coefficient() ) )
			{
				Symbol symbol( getVarSymbol( term.variable() ) );
				Row* basic = findRow( symbol );
				if( basic != nullptr )
					row->insert( *basic, term.coefficient() );
				else
					row->insert( symbol, term.coefficient() );
			}
		}

		// Add the necessary slack, error, and dummy variables.
		switch( constraint.op() )
		{
			case OP_LE:
			case OP_GE:
			{
				double coeff = constraint.op() == OP_LE ? 1.0 : -1.0;
				Symbol slack( nextSymbol( Symbol::Slack ) );
				tag.marker = slack;
				row->insert( slack, coeff );
				if( constraint.strength() < strength::required )
				{
					Symbol error( nextSymbol( Symbol::Error ) );
					tag.other = error;
					row->insert( error, -coeff );
					m_objective->insert( error, constraint.strength() );
				}
				break;
			}
			case OP_EQ:
			{
				if( constraint.strength() < strength::required )
				{
					Symbol errplus( nextSymbol( Symbol::Error ) );
					Symbol errminus( nextSymbol( Symbol::Error ) );
					tag.marker = errplus;
					tag.other = errminus;
					row->insert( errplus, -1.0 ); // v = eplus - eminus
					row->insert( errminus, 1.0 ); // v - eplus + eminus = 0
					m_objective->insert( errplus, constraint.strength() );
					m_objective->insert( errminus, constraint.strength() );
				}
				else
				{
					Symbol dummy( nextSymbol( Symbol::Dummy ) );
					tag.marker = dummy;
					row->insert( dummy );
				}
				break;
			}
		}

		// Ensure the row as a positive constant.
		if( row->constant() < 0.0 )
			row->reverseSign();

		return row;
	}

	/* Choose the subject for solving for the row.

	This method will choose the best subject for using as the solve
	target for the row. An invalid symbol will be returned if there
	is no valid target.

	The symbols are chosen according to the following precedence:

	1) The first symbol representing an external variable.
	2) A negative slack or error tag variable.

	If a subject cannot be found, an invalid symbol will be returned.

	*/
	Symbol chooseSubject( const Row& row, const Tag& tag ) const
	{
		for (const auto &cellPair : row.cells())
		{
			if( cellPair.first.type() == Symbol::External )
				return cellPair.first;
		}
		if( tag.marker.type() == Symbol::Slack || tag.marker.type() == Symbol::Error )
		{
			if( row.coefficientFor( tag.marker ) < 0.0 )
				return tag.marker;
		}
		if( tag.other.type() == Symbol::Slack || tag.other.type() == Symbol::Error )
		{
			if( row.coefficientFor( tag.other ) < 0.0 )
				return tag.other;
		}
		return Symbol();
	}

 	/* Add the row to the tableau using an artificial variable.

	This will return false if the constraint cannot be satisfied.

 	*/
 	bool addWithArtificialVariable( const Row& row )
 	{
		// Create and add the artificial variable to the tableau
		Symbol art( nextSymbol( Symbol::Slack ) );
		insertRow( art, new Row( row ) );
		m_artificial.reset( new Row( row ) );

		// Optimize the artificial objective. This is successful
		// only if the artificial objective is optimized to zero.
		optimize( *m_artificial );
		bool success = nearZero( m_artificial->constant() );
		m_artificial.reset();

		// If the artificial variable is not basic, pivot the row so that
		// it becomes basic. If the row is constant, exit early.
		if( findRow( art ) != nullptr )
		{
			std::unique_ptr<Row> rowptr( takeRow( art ) );
			// Dropping the row on failure removes the rejected constraint; pivoting it back would go on enforcing it.
			if( !success || rowptr->cells().empty() )
				return success;
			Symbol entering( anyPivotableSymbol( *rowptr ) );
			if( entering.type() == Symbol::Invalid )
				return false;  // unsatisfiable (will this ever happen?)
			rowptr->solveFor( art, entering );
			substitute( entering, *rowptr );
			insertRow( entering, rowptr.release() );
		}

		// Remove the artificial variable from the tableau.
		std::size_t artIdx = static_cast<std::size_t>( art.id() );
		if( artIdx < m_cols.size() && !m_cols[ artIdx ].empty() )
		{
			std::vector<Symbol::Id> affected;
			affected.swap( m_cols[ artIdx ] );
			for( Symbol::Id rowId : affected )
				m_rowById[ static_cast<std::size_t>( rowId ) ]->remove( art );
		}

		m_objective->remove( art );
		return success;
 	}

	/* Substitute the parametric symbol with the given row.

	This method will substitute all instances of the parametric symbol
	in the tableau and the objective function with the given row.

	*/
	void substitute( const Symbol& symbol, const Row& row )
	{
		std::size_t symIdx = static_cast<std::size_t>( symbol.id() );
		if( symIdx < m_cols.size() && !m_cols[ symIdx ].empty() )
		{
			std::vector<Symbol::Id> affected;
			affected.swap( m_cols[ symIdx ] );
			std::size_t infeasBase = m_infeasible_rows.size();
			for( Symbol::Id rowId : affected )
			{
				std::size_t rowIdx = static_cast<std::size_t>( rowId );
				Row* target = m_rowById[ rowIdx ];
				target->substitute(
					symbol, row,
					[this, rowId]( Symbol::Id colId ) { return colAdd( colId, rowId ); },
					[this]( Symbol::Id colId, Symbol::Id index ) { colRemove( colId, index ); } );
				if( m_rowTypeById[ rowIdx ] != Symbol::External &&
					target->constant() < 0.0 )
					m_infeasible_rows.push_back( Symbol( static_cast<Symbol::Type>( m_rowTypeById[ rowIdx ] ), rowId ) );
			}
			if( m_infeasible_rows.size() - infeasBase > 1 )
				std::sort( m_infeasible_rows.begin() + static_cast<std::ptrdiff_t>( infeasBase ), m_infeasible_rows.end() );
			// A later pivot can put this symbol back in the same column.
			affected.clear();
			affected.swap( m_cols[ symIdx ] );
		}
		m_objective->substitute( symbol, row );
		if( m_artificial.get() )
			m_artificial->substitute( symbol, row );
	}

	/* Optimize the system for the given objective function.

	This method performs iterations of Phase 2 of the simplex method
	until the objective function reaches a minimum.

	Throws
	------
	InternalSolverError
		The value of the objective function is unbounded.

	*/
	void optimize( const Row& objective )
	{
		while( true )
		{
			Symbol entering( getEnteringSymbol( objective ) );
			if( entering.type() == Symbol::Invalid )
				return;
			Symbol leaving( getLeavingRow( entering ) );
			if( leaving.type() == Symbol::Invalid )
				throw InternalSolverError( "The objective is unbounded." );
			// pivot the entering symbol into the basis
			Row* row = takeRow( leaving );
			row->solveFor( leaving, entering );
			substitute( entering, *row );
			insertRow( entering, row );
		}
	}

	/* Optimize the system using the dual of the simplex method.

	The current state of the system should be such that the objective
	function is optimal, but not feasible. This method will perform
	an iteration of the dual simplex method to make the solution both
	optimal and feasible.

	Throws
	------
	InternalSolverError
		The system cannot be dual optimized.

	*/
	void dualOptimize()
	{
		while( !m_infeasible_rows.empty() )
		{

			Symbol leaving( m_infeasible_rows.back() );
			m_infeasible_rows.pop_back();
			Row* basic = findRow( leaving );
			if( basic != nullptr && !nearZero( basic->constant() ) &&
				basic->constant() < 0.0 )
			{
				Symbol entering( getDualEnteringSymbol( *basic ) );
				if( entering.type() == Symbol::Invalid )
					throw InternalSolverError( "Dual optimize failed." );
				// pivot the entering symbol into the basis
				Row* row = takeRow( leaving );
				row->solveFor( leaving, entering );
				substitute( entering, *row );
				insertRow( entering, row );
			}
		}
	}

	/* Compute the entering variable for a pivot operation.

	This method will return first symbol in the objective function which
	is non-dummy and has a coefficient less than zero. If no symbol meets
	the criteria, it means the objective function is at a minimum, and an
	invalid symbol is returned.

	*/
	Symbol getEnteringSymbol( const Row& objective ) const
	{
		for (const auto &cellPair : objective.cells())
		{
			if( cellPair.first.type() != Symbol::Dummy && cellPair.second < 0.0 )
				return cellPair.first;
		}
		return Symbol();
	}

	/* Compute the entering symbol for the dual optimize operation.

	This method will return the symbol in the row which has a positive
	coefficient and yields the minimum ratio for its respective symbol
	in the objective function. The provided row *must* be infeasible.
	If no symbol is found which meats the criteria, an invalid symbol
	is returned.

	*/
	Symbol getDualEnteringSymbol( const Row& row ) const
	{
		Symbol entering;
		double ratio = std::numeric_limits<double>::max();
		for (const auto &cellPair : row.cells())
		{
			if( cellPair.second > 0.0 && cellPair.first.type() != Symbol::Dummy )
			{
				double coeff = m_objective->coefficientFor( cellPair.first );
				double r = coeff / cellPair.second;
				if( r < ratio )
				{
					ratio = r;
					entering = cellPair.first;
				}
			}
		}
		return entering;
	}

	/* Get the first Slack or Error symbol in the row.

	If no such symbol is present, and Invalid symbol will be returned.

	*/
	Symbol anyPivotableSymbol( const Row& row ) const
	{
		for (const auto &cellPair : row.cells())
		{
			const Symbol& sym( cellPair.first );
			if( sym.type() == Symbol::Slack || sym.type() == Symbol::Error )
				return sym;
		}
		return Symbol();
	}

	/* Compute the symbol of the row which holds the exit symbol for a pivot.

	Returns an Invalid symbol if no appropriate exit symbol is found, indicating
	that the objective function is unbounded.

	*/
	Symbol getLeavingRow( const Symbol& entering ) const
	{
		double ratio = std::numeric_limits<double>::max();
		Symbol found;
		std::size_t enterIdx = static_cast<std::size_t>( entering.id() );
		if( enterIdx >= m_cols.size() )
			return found;
		for( Symbol::Id rowId : m_cols[ enterIdx ] )
		{
			std::size_t rowIdx = static_cast<std::size_t>( rowId );
			if( m_rowTypeById[ rowIdx ] != Symbol::External )
			{
				Row* row = m_rowById[ rowIdx ];
				double temp = row->coefficientFor( entering );
				if( temp < 0.0 )
				{
					double temp_ratio = -row->constant() / temp;
					if( temp_ratio < ratio || ( found.type() != Symbol::Invalid && temp_ratio == ratio && rowId < found.id() ) )
					{
						ratio = temp_ratio;
						found = Symbol( static_cast<Symbol::Type>( m_rowTypeById[ rowIdx ] ), rowId );
					}
				}
			}
		}
		return found;
	}

	/* Compute the leaving row symbol for a marker variable.

	1) The row of a redundant equality's dummy, which is zero.

	2) The row with a restricted basic variable and a negative coefficient
	   for the marker with the smallest ratio of -constant / coefficient.

	3) The row with a restricted basic variable and the smallest ratio
	   of constant / coefficient.

	4) The last unrestricted row which contains the marker.

	Returns an Invalid symbol if the marker does not exist in any row.

	*/
	Symbol getMarkerLeavingRow( const Symbol& marker ) const
	{
		const double dmax = std::numeric_limits<double>::max();
		double r1 = dmax;
		double r2 = dmax;
		Symbol first;
		Symbol second;
		Symbol third;
		std::size_t markerIdx = static_cast<std::size_t>( marker.id() );
		if( markerIdx >= m_cols.size() )
			return third;
		for( Symbol::Id rowId : m_cols[ markerIdx ] )
		{
			std::size_t rowIdx = static_cast<std::size_t>( rowId );
			Row* row = m_rowById[ rowIdx ];
			double c = row->coefficientFor( marker );
			if( c == 0.0 )
				continue;
			Symbol::Type rtype = static_cast<Symbol::Type>( m_rowTypeById[ rowIdx ] );
			// A redundant equality's row is zero and must leave first, or another pivot makes its dummy nonzero.
			if( rtype == Symbol::Dummy )
				return Symbol( rtype, rowId );
			if( rtype == Symbol::External )
			{
				if( third.type() == Symbol::Invalid || rowId > third.id() )
					third = Symbol( rtype, rowId );
			}
			else if( c < 0.0 )
			{
				double r = -row->constant() / c;
				if( r < r1 || ( first.type() != Symbol::Invalid && r == r1 && rowId < first.id() ) )
				{
					r1 = r;
					first = Symbol( rtype, rowId );
				}
			}
			else
			{
				double r = row->constant() / c;
				if( r < r2 || ( second.type() != Symbol::Invalid && r == r2 && rowId < second.id() ) )
				{
					r2 = r;
					second = Symbol( rtype, rowId );
				}
			}
		}
		if( first.type() != Symbol::Invalid )
			return first;
		if( second.type() != Symbol::Invalid )
			return second;
		return third;
	}

	/* Remove the effects of a constraint on the objective function.

	*/
	void removeConstraintEffects( const Constraint& cn, const Tag& tag )
	{
		if( tag.marker.type() == Symbol::Error )
			removeMarkerEffects( tag.marker, cn.strength() );
		if( tag.other.type() == Symbol::Error )
			removeMarkerEffects( tag.other, cn.strength() );
	}

	/* Remove the effects of an error marker on the objective function.

	*/
	void removeMarkerEffects( const Symbol& marker, double strength )
	{
		Row* row = findRow( marker );
		if( row != nullptr )
			m_objective->insert( *row, -strength );
		else
			m_objective->insert( marker, -strength );
	}

	/* Test whether a row is composed of all dummy variables.

	*/
	bool allDummies( const Row& row ) const
	{
		for (const auto &rowPair : row.cells())
		{
			if( rowPair.first.type() != Symbol::Dummy )
				return false;
		}
		return true;
	}

	Symbol nextSymbol( Symbol::Type type )
	{
		if( m_id_tick > Symbol::maxId() )
			throw InternalSolverError( "Too many symbols." );
		return Symbol( type, m_id_tick++ );
	}

	CnMap m_cns;
	std::vector<Row*> m_rowById;
	std::vector<uint8_t> m_rowTypeById;
	std::vector<std::vector<Symbol::Id>> m_cols;
	VarMap m_vars;
	EditMap m_edits;
	std::vector<Symbol> m_infeasible_rows;
	std::unique_ptr<Row> m_objective;
	std::unique_ptr<Row> m_artificial;
	std::size_t m_rowCount;
	Symbol::Id m_id_tick;
};

} // namespace impl

} // namespace kiwi
