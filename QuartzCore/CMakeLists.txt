project(QuartzCore)

include(darling_framework)

remove_sdk_framework(QuartzCore)

set(CMAKE_C_FLAGS "${CMAKE_C_FLAGS} \
	-include math.h \
	-include stdlib.h \
	-include CoreFoundation/CoreFoundation.h \
	-include Foundation/Foundation.h \
	-Wno-nonportable-include-path \
	-Wno-deprecated-objc-isa-usage \
	-mmacosx-version-min=10.10"
)

include_directories(
	${CMAKE_SOURCE_DIR}/src/external/icu/icuSources/i18n
	${CMAKE_SOURCE_DIR}/src/external/icu/icuSources/common

	${CMAKE_CURRENT_SOURCE_DIR}
)

set(QuartzCore_sources
	CAAnimationGroup.m
	CAAnimation.m
	CADisplay.m
	CADisplayMode.m
	CADisplayLink.m
	CADynamicProperties.m
	CAPackage.m
	CAPathSegments.m
	CAState.m
	CAStateController.m
	CAWindowServer.m
	CABase.m
	CABasicAnimation.m
	CAKeyframeAnimation.m
	CAContext.m
	CAEDRMetadata.m
	CAEmitterCell.m
	CAEmitterLayer.m
	CAFrameRateRange.m
	CALayerContext.m
	CALayerDrawnMask.m
	CALayerPlane.m
	CAKeyedCoding.m
	CALayer.m
	CALayerRender.m
	CALayerHost.m
	CARemoteLayer.m
	CATextLayer.m
	CAMediaTimingFunction.m
	CAPropertyAnimation.m
	CARenderer.m
	CARetire.m
	CATransactionGroup.m
	CATransaction.m
	CATransform3D.m
	CATransition.m
	CAValueFunction.m
	CAWindowOpenGLContext.m

	# CoreImage is reexported
	#CIAffineTransform.m
	#CIBloom.m
	#CIBoxBlur.m
	#CIColor.m
	#CIContext.m
	#CIFilter.m
	#CIImage.m
	#CILinearGradient.m
	#CIVector.m

	CABackdropLayer.m
	CAConstraintLayoutManager.m
	CAFilter.m
	CAPrivateNames.m
	CAPrivateFailLoud.m
	CAGradientLayer.m
	CAShapeLayer.m
	CATiledLayer.m
	CAMediaTiming.m
	CAReplicatorLayer.m
	CAScrollLayer.m
	CAOpenGLLayer.m
	CAPresentationModifier.m
	CAMetalLayer.mm
	CAMetalPresentationScheduler.cpp
	CAEAGLLayer.m
	CAMetalDrawable.mm
	CAMetalDisplayLink.mm
	CAMetalZeroCopy.mm
	CAMetalZeroCopyEGL.mm
	CAMetalZeroCopySelfTest.mm
	CASpringAnimation.m
	CATransformLayer.m
	CAChameleonLayer.m
)

#set_source_files_properties(${QuartzCore_sources} LANGUAGE C)

set(DYLIB_COMPAT_VERSION "1.2.0")
set(DYLIB_CURRENT_VERSION "1.11.0")

set(FRAMEWORK_VERSION "A")

generate_sdk_framework(QuartzCore
    VERSION ${FRAMEWORK_VERSION}
    HEADER "include/QuartzCore"
)

if (BUILD_METAL)
	set(QUARTZCORE_LINK_INDIUM_PRIVATE indium_private indium_kit_private)
else()
	set(QUARTZCORE_LINK_INDIUM_PRIVATE "")
endif()

add_framework(QuartzCore
	FAT
	CURRENT_VERSION
	SOURCES
		${QuartzCore_sources}
	VERSION ${FRAMEWORK_VERSION}
	DEPENDENCIES
		objc
		system
		CoreFoundation
		Foundation
		Onyx2D
		OpenGL
		CoreGraphics
		IOSurface
		CoreText
		ImageIO
		Metal_private
		${QUARTZCORE_LINK_INDIUM_PRIVATE}
		cxx
	LINK_FLAGS
	" -Wl,-reexport_library,${CMAKE_BINARY_DIR}/src/frameworks/CoreImage/CoreImage \
	-Wl,-reexport_library,${CMAKE_BINARY_DIR}/src/frameworks/CoreVideo/CoreVideo \
	-Wl,-reexport_library,${CMAKE_BINARY_DIR}/src/external/objc4/runtime/libobjc.A.dylib "
)

set_target_properties(QuartzCore
	PROPERTIES
		CXX_STANDARD 17
		CXX_EXTENSIONS ON
		CXX_STANDARD_REQUIRED ON
)

add_dependencies(QuartzCore CoreImage CoreVideo IOSurface)

target_include_directories(QuartzCore PUBLIC
	include
)

target_include_directories(QuartzCore PRIVATE
	private-include
)

# The ppc slice (opt-in, see cmake/darling_ppc.cmake). Core Animation was public API from Mac OS X 10.5. The ppc slice
# has no Metal and no OpenGL ES layers (no PPC Mac had them), and no IOSurface (Mac OS X 10.6), so layer contents are
# images and remote contexts are not available; the API that takes a Block is left out.
if (DARLING_PPC)
	set(qc_ppc_mirror "${CMAKE_CURRENT_BINARY_DIR}/ppc-mirror/quartzcore")
	set(cf_ppc_mirror_dir "${CMAKE_BINARY_DIR}/src/external/corefoundation/ppc-mirror")
	set(fnd_ppc_mirror "${CMAKE_BINARY_DIR}/src/external/foundation/ppc-mirror/foundation")
	set(o2_ppc_mirror "${CMAKE_BINARY_DIR}/src/external/cocotron/Onyx2D/ppc-mirror/onyx2d")
	set(cg_ppc_mirror "${CMAKE_BINARY_DIR}/src/external/cocotron/CoreGraphics/ppc-mirror/coregraphics")
	set(ct_ppc_mirror "${CMAKE_BINARY_DIR}/src/external/cocotron/CoreText/ppc-mirror/coretext")
	set(quartzcore_ppc_sources "")
	# CARemoteLayer.m (CARemoteLayerServer and CARemoteLayerClient, Mac OS X 10.7) needs remote contexts, which the ppc
	# slice lacks (see CAContext.m), and blocks
	foreach (source IN LISTS QuartzCore_sources)
		if (source MATCHES "\\.mm$" OR source STREQUAL "CAEAGLLayer.m" OR source STREQUAL "CARemoteLayer.m" OR source STREQUAL "CAMetalPresentationScheduler.cpp")
			continue ()
		endif ()
		list(APPEND quartzcore_ppc_sources "${qc_ppc_mirror}/${source}")
	endforeach ()
	darling_ppc_mirror(quartzcore_ppc_mirror_target "${CMAKE_CURRENT_SOURCE_DIR}" "${qc_ppc_mirror}"
		BYPRODUCTS ${quartzcore_ppc_sources})
	darling_ppc_library(QuartzCore
		SOURCES ${quartzcore_ppc_sources}
		COMPILE_DEPENDS "${qc_ppc_mirror}.stamp" "${cf_ppc_mirror_dir}/corefoundation.stamp" "${fnd_ppc_mirror}.stamp"
			"${o2_ppc_mirror}.stamp" "${cg_ppc_mirror}.stamp" "${ct_ppc_mirror}.stamp"
		DEFINITIONS -DDEPLOYMENT_TARGET_MACOSX=1 -D__CONSTANT_CFSTRINGS__=1 -D__CONSTANT_STRINGS__=1
			-DOBJC_OLD_DISPATCH_PROTOTYPES=1
		INCLUDE_DIRECTORIES
			"${qc_ppc_mirror}" "${qc_ppc_mirror}/include" "${qc_ppc_mirror}/private-include"
			"${ct_ppc_mirror}/include" "${cg_ppc_mirror}/include" "${o2_ppc_mirror}/include"
			"${cf_ppc_mirror_dir}/corefoundation" "${cf_ppc_mirror_dir}/corefoundation/include"
			"${fnd_ppc_mirror}/include" "${fnd_ppc_mirror}/include/Foundation"
		COMPILE_OPTIONS
			-x objective-c -fnext-runtime -fobjc-exceptions -fconstant-cfstrings
			-include math.h -include stdlib.h -include CoreFoundation/CoreFoundation.h -include Foundation/Foundation.h
		OUTPUT_NAME QuartzCore
		INSTALL_NAME /System/Library/Frameworks/QuartzCore.framework/Versions/A/QuartzCore
		COMPATIBILITY_VERSION ${DYLIB_COMPAT_VERSION}
		CURRENT_VERSION ${DYLIB_CURRENT_VERSION}
		LIBRARIES system CoreFoundation objc Foundation Onyx2D OpenGL CoreGraphics CoreText ImageIO
		REEXPORT CoreImage
		STATIC_LIBGCC)
	add_dependencies(QuartzCore_ppc quartzcore_ppc_mirror_target coretext_ppc_mirror_target
		coregraphics_ppc_mirror_target onyx2d_ppc_mirror_target cf_ppc_mirror foundation_ppc_mirror_target)
	darling_ppc_merge(QuartzCore QuartzCore)
endif ()
