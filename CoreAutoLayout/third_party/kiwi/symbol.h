/*-----------------------------------------------------------------------------
| Copyright (c) 2013-2026, Nucleic Development Team.
|
| Distributed under the terms of the Modified BSD License.
|
| The full license is in the file LICENSE, distributed with this software.
|----------------------------------------------------------------------------*/
#pragma once
#include <cstdint>


namespace kiwi
{

namespace impl
{

class Symbol
{

public:

	using Id = std::uint32_t;

	static constexpr Id maxId() { return UINT32_MAX >> 3; }

	enum Type
	{
		Invalid,
		External,
		Slack,
		Error,
		Dummy
	};

	Symbol() : m_bits( 0 ) {}

	Symbol( Type type, Id id ) : m_bits( (id << 3) | type ) {}

	~Symbol() = default;

	Id id() const
	{
		return m_bits >> 3;
	}

	Type type() const
	{
		return static_cast<Type>( m_bits & 7 );
	}

private:

	Id m_bits;

	friend bool operator<( const Symbol& lhs, const Symbol& rhs )
	{
		return lhs.id() < rhs.id();
	}

	friend bool operator==( const Symbol& lhs, const Symbol& rhs )
	{
		return lhs.id() == rhs.id();
	}

};

} // namespace impl

} // namespace kiwi
