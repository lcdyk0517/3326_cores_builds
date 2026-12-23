# Imported SDK SDL2 target without installation-machine absolute paths.
set(SDL2_INCLUDE_DIRS "$ENV{SDKTARGETSYSROOT}/usr/include/SDL2")
set(SDL2_LIBRARIES "$ENV{SDKTARGETSYSROOT}/usr/lib/$ENV{SDK_MULTIARCH}/libSDL2-2.0.so.0")
if(NOT EXISTS "${SDL2_INCLUDE_DIRS}/SDL.h" OR NOT EXISTS "${SDL2_LIBRARIES}")
    set(SDL2_FOUND FALSE)
    set(SDL2_NOT_FOUND_MESSAGE "SDL2 headers or target library missing from active SDK")
    return()
endif()
set(SDL2_FOUND TRUE)
if(NOT TARGET SDL2::SDL2)
    add_library(SDL2::SDL2 SHARED IMPORTED)
    set_target_properties(SDL2::SDL2 PROPERTIES
        IMPORTED_LOCATION "${SDL2_LIBRARIES}"
        INTERFACE_INCLUDE_DIRECTORIES "${SDL2_INCLUDE_DIRS}")
endif()

include("${CMAKE_CURRENT_LIST_DIR}/SDL2ConfigVersion.cmake")
set(SDL2_VERSION "${PACKAGE_VERSION}")
