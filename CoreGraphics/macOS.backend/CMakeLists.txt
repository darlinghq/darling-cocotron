# CoreGraphics macOS backend: windows on a macOS host through libdarlinghost, which is loaded
# with dlopen() when the backend is selected. Building needs only darlinghost.h. On Linux the
# backend is skipped when the header is not in the tree; on a macOS host the header is always
# there, so its absence is an error. The plain C files (geometry, event decoding, present
# planning, stacking order, the host calls) are tested as host programs in tests/.

set(DARLINGHOST_INCLUDE_DIR "${CMAKE_SOURCE_DIR}/src/desktop-integration/darlinghost/include")

if (EXISTS "${DARLINGHOST_INCLUDE_DIR}/darlinghost.h")
	add_backend(macOS
		SOURCES
			CGSConnectionMacOS.m
			CGSWindowMacOS.m
			CGSSurfaceMacOS.m
			CGSMacOSEvent.c
			CGSMacOSGeom.c
			CGSMacOSHost.c
			CGSMacOSOrder.c
			CGSMacOSPresent.c
		INFO_PLIST
			Info.plist
		DEPENDENCIES
			objc
			system
			CoreFoundation
			Foundation
			CoreGraphics
	)
	target_include_directories(macOS_cgbackend PRIVATE
		${CMAKE_CURRENT_SOURCE_DIR}
		${DARLINGHOST_INCLUDE_DIR}
	)
elseif (CMAKE_HOST_SYSTEM_NAME STREQUAL "Darwin")
	message(FATAL_ERROR "CoreGraphics: the macOS backend needs ${DARLINGHOST_INCLUDE_DIR}/darlinghost.h")
else ()
	message(STATUS "CoreGraphics: not building the macOS backend (needs darlinghost.h)")
endif ()
