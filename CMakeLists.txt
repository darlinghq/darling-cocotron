project(cocotron)

# Drawing, text, Auto Layout and view display all run on the CPU here, and
# unoptimized they are several times slower (especially C++ STL templates in
# the Kiwi constraint solver), so build them optimized when no build type is
# set or in Debug builds (keeping -ggdb and -fno-strict-aliasing for legacy
# C/ObjC type-punning). Explicit Release/RelWithDebInfo/MinSizeRel types keep
# their own flags.
add_compile_options("$<$<OR:$<CONFIG:>,$<CONFIG:Debug>>:-O2;-fno-strict-aliasing>")
set(_COCOTRON_OPT_FLAGS_APPLIED TRUE)

# The ppc slices of the frameworks below AppKit that declare their API in AppKit's headers (CoreAutoLayout,
# CollectionViewCore) read them from this copy (see darling_ppc_mirror()).
if (DARLING_PPC)
	darling_ppc_mirror(appkit_headers_ppc_mirror_target "${CMAKE_CURRENT_SOURCE_DIR}/AppKit/include"
		"${CMAKE_BINARY_DIR}/src/external/cocotron/ppc-mirror/appkit-include")
endif ()

add_subdirectory(CoreGraphics)
# Foundation re-exports CoreAutoLayout, so the top-level build adds it with Foundation (also without the GUI
# components); this covers builds that configure cocotron on its own.
if (NOT TARGET CoreAutoLayout)
	add_subdirectory(CoreAutoLayout)
endif ()
add_subdirectory(Onyx2D)
add_subdirectory(CollectionViewCore)
add_subdirectory(AppKit)
add_subdirectory(CoreText)
add_subdirectory(Cocoa)
add_subdirectory(CoreData)
add_subdirectory(QuartzCore)
