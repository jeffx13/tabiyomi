cmake_minimum_required(VERSION 3.10)
project(runner LANGUAGES CXX)

set(BINARY_NAME "tabiyomi")
set(APPLICATION_ID "app.tabiyomi")

cmake_policy(SET CMP0063 NEW)

set(CMAKE_INSTALL_RPATH "$ORIGIN/lib")

if(FLUTTER_TARGET_PLATFORM_SYSROOT)
  set(CMAKE_SYSROOT ${FLUTTER_TARGET_PLATFORM_SYSROOT})
  set(CMAKE_FIND_ROOT_PATH ${CMAKE_SYSROOT})
  set(CMAKE_FIND_ROOT_PATH_MODE_PROGRAM NEVER)
  set(CMAKE_FIND_ROOT_PATH_MODE_PACKAGE ONLY)
  set(CMAKE_FIND_ROOT_PATH_MODE_LIBRARY ONLY)
  set(CMAKE_FIND_ROOT_PATH_MODE_INCLUDE ONLY)
endif()

if(NOT CMAKE_BUILD_TYPE AND NOT CMAKE_CONFIGURATION_TYPES)
  set(CMAKE_BUILD_TYPE "Debug" CACHE
    STRING "Flutter build mode" FORCE)
  set_property(CACHE CMAKE_BUILD_TYPE PROPERTY STRINGS
    "Debug" "Profile" "Release")
endif()

function(APPLY_STANDARD_SETTINGS TARGET)
  target_compile_features(${TARGET} PUBLIC cxx_std_14)
  target_compile_options(${TARGET} PRIVATE -Wall -Werror)
  target_compile_options(${TARGET} PRIVATE "$<$<NOT:$<CONFIG:Debug>>:-O3>")
  target_compile_definitions(${TARGET} PRIVATE "$<$<NOT:$<CONFIG:Debug>>:NDEBUG>")
endfunction()

set(FLUTTER_MANAGED_DIR "${CMAKE_CURRENT_SOURCE_DIR}/flutter")
add_subdirectory(${FLUTTER_MANAGED_DIR})

find_package(PkgConfig REQUIRED)
pkg_check_modules(GTK REQUIRED IMPORTED_TARGET gtk+-3.0)

find_package(JPEG)
find_package(PNG)
pkg_check_modules(AVIF IMPORTED_TARGET libavif)
pkg_check_modules(WEBP IMPORTED_TARGET libwebp)

add_definitions(-DAPPLICATION_ID="${APPLICATION_ID}")

add_executable(${BINARY_NAME}
  "main.cc"
  "my_application.cc"
  "${FLUTTER_MANAGED_DIR}/generated_plugin_registrant.cc"
)

apply_standard_settings(${BINARY_NAME})

target_link_libraries(${BINARY_NAME} PRIVATE flutter)
target_link_libraries(${BINARY_NAME} PRIVATE PkgConfig::GTK)

add_dependencies(${BINARY_NAME} flutter_assemble)

set_target_properties(${BINARY_NAME}
  PROPERTIES
  RUNTIME_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}/intermediates_do_not_run"
)


include(flutter/generated_plugins.cmake)


set(BUILD_BUNDLE_DIR "${PROJECT_BINARY_DIR}/bundle")
if(CMAKE_INSTALL_PREFIX_INITIALIZED_TO_DEFAULT)
  set(CMAKE_INSTALL_PREFIX "${BUILD_BUNDLE_DIR}" CACHE PATH "..." FORCE)
endif()

install(CODE "
  file(REMOVE_RECURSE \"${BUILD_BUNDLE_DIR}/\")
  " COMPONENT Runtime)

set(INSTALL_BUNDLE_DATA_DIR "${CMAKE_INSTALL_PREFIX}/data")
set(INSTALL_BUNDLE_LIB_DIR "${CMAKE_INSTALL_PREFIX}/lib")

install(TARGETS ${BINARY_NAME} RUNTIME DESTINATION "${CMAKE_INSTALL_PREFIX}"
  COMPONENT Runtime)

install(FILES "${FLUTTER_ICU_DATA_FILE}" DESTINATION "${INSTALL_BUNDLE_DATA_DIR}"
  COMPONENT Runtime)

install(FILES "${FLUTTER_LIBRARY}" DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
  COMPONENT Runtime)

install(FILES "${CMAKE_CURRENT_SOURCE_DIR}/bundle/lib/libmtorrentserver.so" DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
  COMPONENT Runtime)

add_library(subsampling_scale_image_view SHARED
  "${CMAKE_CURRENT_SOURCE_DIR}/../lib/ffi/image_decoder.cpp"
)
apply_standard_settings(subsampling_scale_image_view)
target_include_directories(subsampling_scale_image_view PRIVATE "${CMAKE_CURRENT_SOURCE_DIR}/../lib/ffi")

target_link_libraries(subsampling_scale_image_view PRIVATE ${CMAKE_DL_LIBS})

if(JPEG_FOUND)
  target_include_directories(subsampling_scale_image_view PRIVATE ${JPEG_INCLUDE_DIRS})
  target_compile_definitions(subsampling_scale_image_view PRIVATE HAVE_LIBJPEG)
  message(STATUS "libjpeg headers found: JPEG dynamic decoding enabled for Linux")
else()
  message(WARNING "libjpeg headers not found. Install libjpeg-dev (Ubuntu) or libjpeg-turbo-devel (Fedora).")
endif()

if(PNG_FOUND)
  target_include_directories(subsampling_scale_image_view PRIVATE ${PNG_INCLUDE_DIRS})
  target_compile_definitions(subsampling_scale_image_view PRIVATE HAVE_LIBPNG)
  message(STATUS "libpng headers found: PNG dynamic decoding enabled for Linux")
else()
  message(WARNING "libpng headers not found. Install libpng-dev (Ubuntu) or libpng-devel (Fedora).")
endif()

if(AVIF_FOUND)
  target_include_directories(subsampling_scale_image_view PRIVATE ${AVIF_INCLUDE_DIRS})
  target_compile_definitions(subsampling_scale_image_view PRIVATE HAVE_LIBAVIF)
  message(STATUS "libavif headers found: AVIF dynamic decoding enabled for Linux")
else()
  message(WARNING "libavif headers not found. Install libavif-dev (Ubuntu) or libavif-devel (Fedora).")
endif()

if(WEBP_FOUND)
  target_include_directories(subsampling_scale_image_view PRIVATE ${WEBP_INCLUDE_DIRS})
  target_compile_definitions(subsampling_scale_image_view PRIVATE HAVE_LIBWEBP)
  message(STATUS "libwebp headers found: WebP decoding enabled for Linux")
else()
  message(WARNING "libwebp headers not found. Install libwebp-dev (Ubuntu) or libwebp-devel (Fedora).")
endif()

install(TARGETS subsampling_scale_image_view
  LIBRARY DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
  COMPONENT Runtime)

foreach(bundled_library ${PLUGIN_BUNDLED_LIBRARIES})
  install(FILES "${bundled_library}"
    DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
    COMPONENT Runtime)
endforeach(bundled_library)

# hook/build.dart's decoder has no image libs, keep the one built above
set(NATIVE_ASSETS_DIR "${PROJECT_BUILD_DIR}native_assets/linux/")
install(DIRECTORY "${NATIVE_ASSETS_DIR}"
   DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
   COMPONENT Runtime
   PATTERN "libsubsampling_scale_image_view.so" EXCLUDE)

set(FLUTTER_ASSET_DIR_NAME "flutter_assets")
install(CODE "
  file(REMOVE_RECURSE \"${INSTALL_BUNDLE_DATA_DIR}/${FLUTTER_ASSET_DIR_NAME}\")
  " COMPONENT Runtime)
install(DIRECTORY "${PROJECT_BUILD_DIR}/${FLUTTER_ASSET_DIR_NAME}"
  DESTINATION "${INSTALL_BUNDLE_DATA_DIR}" COMPONENT Runtime)

if(NOT CMAKE_BUILD_TYPE MATCHES "Debug")
  install(FILES "${AOT_LIBRARY}" DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
    COMPONENT Runtime)
endif()
