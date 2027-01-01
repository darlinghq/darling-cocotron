/*
 This file is part of Darling.

 Copyright (C) 2026 Lubos Dolezel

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

// The catch clauses for the exceptions of the constraint solver (kiwi), in C++ of their own: GCC's Objective-C++
// for the NeXT runtime's first ABI (the ppc slice) cannot catch C++ exceptions in a file that uses Objective-C
// exception syntax, as DarlingLayout.mm does.
#include <string>
#include <utility>

// Runs body(context). Returns false if it threw kiwi::UnsatisfiableConstraint; other exceptions pass on.
__attribute__((visibility("hidden"))) bool DarlingLayoutUnlessUnsatisfiable(void (*body)(void *), void *context);

// Runs body(context). Returns false if it threw a std::exception, whose description is put in *message.
__attribute__((visibility("hidden"))) bool DarlingLayoutUnlessException(void (*body)(void *), void *context,
                                                                       std::string *message);

template <typename Body> static inline void DarlingLayoutRunBody(void *context) {
    (*static_cast<Body *>(context))();
}

template <typename Body> static inline bool DarlingLayoutUnlessUnsatisfiable(Body &&body) {
    return DarlingLayoutUnlessUnsatisfiable(DarlingLayoutRunBody<typename std::remove_reference<Body>::type>, &body);
}

template <typename Body> static inline bool DarlingLayoutUnlessException(Body &&body, std::string *message) {
    return DarlingLayoutUnlessException(DarlingLayoutRunBody<typename std::remove_reference<Body>::type>, &body,
                                        message);
}
