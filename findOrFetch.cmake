include(FetchContent)

option(CMAKEITSO_USE_CONAN "Try conan before find_package()/FetchContent" ON)

# _find_or_fetch_try_conan(<Name>
#     GIT_TAG <tag>
#     RESULT <var>
#     [CONAN_NAME <name>]
#     [FIND_PACKAGE_VERSION <v>]
# )
#
# Installs <conan name>/<version> with conan and find_package()s it from the
# generated CMakeDeps files. The conan name defaults to the lowercased
# <Name>; the version is <tag> without its leading "v". Sets <var> to TRUE on
# success, along with <Name>_FOUND and CMAKE_MODULE_PATH (which conan extends
# so that modules such as Catch can be include()d), and otherwise to FALSE.
# Never raises an error.
#
# Skipped when CMAKEITSO_USE_CONAN is off, conan isn't on PATH, the generator
# is multi-config, CMAKE_BUILD_TYPE is empty (the generated files would stop
# the configure) or <tag> doesn't look like a version. Never builds from
# source: a missing prebuilt binary is just a failure.
function(_find_or_fetch_try_conan NAME)
    cmake_parse_arguments(ARGS "" "GIT_TAG;CONAN_NAME;FIND_PACKAGE_VERSION;RESULT" "" ${ARGN})
    set(${ARGS_RESULT} FALSE PARENT_SCOPE)

    # A <Name>_DIR cached by an earlier conan run would otherwise win over
    # whatever this configure decides, including not using conan at all.
    string(FIND "${${NAME}_DIR}" "${CMAKE_BINARY_DIR}/_conan/" _POSITION)
    if(_POSITION EQUAL 0)
        unset(${NAME}_DIR CACHE)
    endif()

    get_property(_MULTI_CONFIG GLOBAL PROPERTY GENERATOR_IS_MULTI_CONFIG)
    if(NOT CMAKEITSO_USE_CONAN OR _MULTI_CONFIG OR "${CMAKE_BUILD_TYPE}" STREQUAL "")
        return()
    endif()
    if(NOT "${ARGS_GIT_TAG}" MATCHES "^v?([0-9]+(\\.[0-9]+)+)$")
        return()
    endif()
    set(_VERSION "${CMAKE_MATCH_1}")

    find_program(CMAKEITSO_CONAN_EXECUTABLE conan)
    if(NOT CMAKEITSO_CONAN_EXECUTABLE)
        return()
    endif()

    if(ARGS_CONAN_NAME)
        set(_CONAN_NAME "${ARGS_CONAN_NAME}")
    else()
        string(TOLOWER "${NAME}" _CONAN_NAME)
    endif()
    set(_REFERENCE "${_CONAN_NAME}/${_VERSION}")
    set(_OUTPUT_DIR "${CMAKE_BINARY_DIR}/_conan/${_CONAN_NAME}")

    set(_SETTINGS -s "build_type=${CMAKE_BUILD_TYPE}")
    foreach(_LANGUAGE CXX C)
        set(_ID "${CMAKE_${_LANGUAGE}_COMPILER_ID}")
        string(REGEX MATCH "^[0-9]+" _MAJOR "${CMAKE_${_LANGUAGE}_COMPILER_VERSION}")
        if(_ID STREQUAL "GNU")
            set(_COMPILER gcc)
        elseif(_ID STREQUAL "Clang")
            set(_COMPILER clang)
        elseif(_ID STREQUAL "AppleClang")
            set(_COMPILER apple-clang)
        elseif(_ID STREQUAL "MSVC")
            # conan numbers msvc by toolset: 19.38 is "193".
            set(_COMPILER msvc)
            string(REGEX REPLACE "^([0-9]+)\\.([0-9]).*" "\\1\\2" _MAJOR
                "${CMAKE_${_LANGUAGE}_COMPILER_VERSION}")
        else()
            continue()
        endif()
        list(APPEND _SETTINGS -s "compiler=${_COMPILER}" -s "compiler.version=${_MAJOR}")
        break()
    endforeach()

    execute_process(
        COMMAND "${CMAKEITSO_CONAN_EXECUTABLE}" install "--requires=${_REFERENCE}"
            -g CMakeDeps "--output-folder=${_OUTPUT_DIR}" ${_SETTINGS}
        RESULT_VARIABLE _EXIT_CODE
        OUTPUT_QUIET
        ERROR_QUIET
    )
    if(NOT _EXIT_CODE STREQUAL "0")
        message(STATUS "${NAME}: conan could not provide ${_REFERENCE}")
        return()
    endif()

    # CMAKE_PREFIX_PATH is for the package's own dependencies; PATHS and
    # NO_DEFAULT_PATH make sure the package itself is conan's.
    list(PREPEND CMAKE_PREFIX_PATH "${_OUTPUT_DIR}")
    unset(${NAME}_DIR CACHE)
    find_package(${NAME} ${ARGS_FIND_PACKAGE_VERSION} CONFIG QUIET
        PATHS "${_OUTPUT_DIR}" NO_DEFAULT_PATH)
    if(NOT ${NAME}_FOUND)
        unset(${NAME}_DIR CACHE)
        message(STATUS "${NAME}: ${_REFERENCE} installed by conan but not found")
        return()
    endif()

    message(STATUS "${NAME}: Provided by conan (${_REFERENCE})")
    set(${NAME}_FOUND TRUE PARENT_SCOPE)
    set(CMAKE_MODULE_PATH "${CMAKE_MODULE_PATH}" PARENT_SCOPE)
    set(${ARGS_RESULT} TRUE PARENT_SCOPE)
endfunction()

# _fetch_dependency_impl(<Name>
#     GIT_REPOSITORY <url>
#     GIT_TAG <tag>
#     [PRE_FETCH_OPTIONS <NAME=VALUE...>]
#     [EXTRA_DECLARE_ARGS <args...>]
# )
#
# Shared by find_or_fetch() and fetchDependency(): applies PRE_FETCH_OPTIONS,
# then FetchContent_Declare()/FetchContent_MakeAvailable(). EXTRA_DECLARE_ARGS
# is appended to the Declare() call verbatim -- find_or_fetch() uses it to
# pass FIND_PACKAGE_ARGS so a system package appearing later still wins;
# fetchDependency() leaves it empty, since it never wants that fallback.
#
# A macro, not a function: FetchContent_MakeAvailable()'s output variables
# (<name>_SOURCE_DIR etc.) must land directly in the calling function's own
# scope, not get trapped one level deeper, so each caller's existing
# PARENT_SCOPE re-export (the single hop up to *its* caller) is enough.
macro(_fetch_dependency_impl NAME)
    cmake_parse_arguments(_FDI "" "GIT_REPOSITORY;GIT_TAG" "PRE_FETCH_OPTIONS;EXTRA_DECLARE_ARGS" ${ARGN})

    foreach(_FDI_OPTION ${_FDI_PRE_FETCH_OPTIONS})
        string(REPLACE "=" ";" _FDI_OPTION_PARTS "${_FDI_OPTION}")
        list(GET _FDI_OPTION_PARTS 0 _FDI_OPTION_NAME)
        list(GET _FDI_OPTION_PARTS 1 _FDI_OPTION_VALUE)
        set(${_FDI_OPTION_NAME} ${_FDI_OPTION_VALUE} CACHE STRING "" FORCE)
    endforeach()
    unset(_FDI_OPTION_PARTS)
    unset(_FDI_OPTION_NAME)
    unset(_FDI_OPTION_VALUE)

    set(CMAKE_EXPORT_NO_PACKAGE_REGISTRY ON)
    message(STATUS "Fetching ${NAME}")
    FetchContent_Declare(
        ${NAME}
        GIT_REPOSITORY ${_FDI_GIT_REPOSITORY}
        GIT_TAG ${_FDI_GIT_TAG}
        DOWNLOAD_EXTRACT_TIMESTAMP true
        ${_FDI_EXTRA_DECLARE_ARGS}
    )
    FetchContent_MakeAvailable(${NAME})
endmacro()

# find_or_fetch(<Name>
#     GIT_REPOSITORY <url>
#     GIT_TAG <tag>
#     [FIND_PACKAGE_VERSION <v>]
#     [FIND_PACKAGE_NAMES <names...>]
#     [FOUND_VAR <var>]
#     [RESULT <var>]
#     [PRE_FETCH_OPTIONS <NAME=VALUE...>]
#     [CONAN_NAME <name>]
# )
#
# If conan can provide <conan name>/<version from GIT_TAG>, that is used (see
# _find_or_fetch_try_conan() for when it is tried; -DCMAKEITSO_USE_CONAN=OFF
# turns it off; it is not tried for a <Name> this build has already
# fetched). CONAN_NAME overrides the conan name, which defaults to the
# lowercased <Name>. Otherwise, or if conan fails:
#
# find_package(<Name> [<FIND_PACKAGE_VERSION>] QUIET) first; if that
# doesn't find it, FetchContent_Declare() + FetchContent_MakeAvailable()
# with FIND_PACKAGE_ARGS, so a system package that appears later (e.g. one
# installed between configure runs) still wins over the fetched copy.
#
# Use this when a system install is an acceptable, preferred substitute for
# a fetched one. When it isn't -- you need build repeatability (always this
# exact pinned version, never whatever's on the build machine) or reliable
# control over how it's built (e.g. forcing a static-only build, which a
# found system package could otherwise silently not honor) -- use
# fetchDependency() instead.
#
# FOUND_VAR names the variable find_package() sets on success, since
# packages aren't consistent about casing (Catch2_FOUND vs GTEST_FOUND).
# Defaults to <Name>_FOUND. FIND_PACKAGE_NAMES defaults to <Name>; set it
# when the package's find_package() name differs from <Name>.
#
# RESULT, if given, is set to CONAN, FOUND or FETCHED, for callers that need to
# do something only on one path (e.g. relocating a fetched dependency's
# own build outputs, which shouldn't happen to a system-found one).
#
# PRE_FETCH_OPTIONS sets each NAME=VALUE as a forced cache entry before
# fetching, only when actually fetching (never against a found system
# package) -- for the common case of a fetched project gating its own
# tests/docs/examples behind option()s that must be set before its
# CMakeLists.txt runs. Values are cached as STRING; CMake's if() treats
# ON/OFF/TRUE/FALSE the same regardless of a cache entry's declared type,
# so this works for boolean options too. They cannot be applied to a conan
# binary, just as they aren't to a system package.
function(find_or_fetch NAME)
    cmake_parse_arguments(ARGS "" "GIT_REPOSITORY;GIT_TAG;FIND_PACKAGE_VERSION;FOUND_VAR;RESULT;CONAN_NAME" "FIND_PACKAGE_NAMES;PRE_FETCH_OPTIONS" ${ARGN})

    if(NOT ARGS_FIND_PACKAGE_NAMES)
        set(ARGS_FIND_PACKAGE_NAMES ${NAME})
    endif()
    if(NOT ARGS_FOUND_VAR)
        set(ARGS_FOUND_VAR ${NAME}_FOUND)
    endif()

    set(_FIND_OR_FETCH_CONAN_ARGS)
    if(ARGS_CONAN_NAME)
        list(APPEND _FIND_OR_FETCH_CONAN_ARGS CONAN_NAME ${ARGS_CONAN_NAME})
    endif()
    if(ARGS_FIND_PACKAGE_VERSION)
        list(APPEND _FIND_OR_FETCH_CONAN_ARGS FIND_PACKAGE_VERSION ${ARGS_FIND_PACKAGE_VERSION})
    endif()
    # Once something in this build has fetched <Name>, find_package() is
    # redirected to that copy, so conan has nothing to add.
    FetchContent_GetProperties(${NAME} POPULATED _FIND_OR_FETCH_POPULATED)
    set(_FIND_OR_FETCH_FROM_CONAN FALSE)
    if(NOT _FIND_OR_FETCH_POPULATED)
        _find_or_fetch_try_conan(${NAME}
            GIT_TAG ${ARGS_GIT_TAG}
            RESULT _FIND_OR_FETCH_FROM_CONAN
            ${_FIND_OR_FETCH_CONAN_ARGS}
        )
    endif()

    if(_FIND_OR_FETCH_FROM_CONAN)
        set(${ARGS_FOUND_VAR} TRUE)
        set(_FIND_OR_FETCH_RESULT CONAN)
        # For include()ing the package's modules, e.g. Catch.
        set(CMAKE_MODULE_PATH "${CMAKE_MODULE_PATH}" PARENT_SCOPE)
    else()
        # Deliberately excludes CMake's user/system package registries
        # (~/.cmake/packages and the system equivalent). A fetched dependency
        # that calls export(PACKAGE ...) in its own CMakeLists.txt (RapidJSON
        # does) registers its *build tree* there -- so a later, unrelated
        # configure (even of a different project) can "find" a stale pointer
        # into a previous fetch's build directory instead of either a real
        # system install or a clean new fetch. CMAKE_EXPORT_NO_PACKAGE_REGISTRY
        # inside _fetch_dependency_impl stops that from happening for whatever
        # this call fetches.
        find_package(${NAME} ${ARGS_FIND_PACKAGE_VERSION} QUIET
            NO_CMAKE_PACKAGE_REGISTRY NO_CMAKE_SYSTEM_PACKAGE_REGISTRY)
        if(${ARGS_FOUND_VAR})
            message(STATUS "${NAME}: Available")
            set(_FIND_OR_FETCH_RESULT FOUND)
        else()
            _fetch_dependency_impl(${NAME}
                GIT_REPOSITORY ${ARGS_GIT_REPOSITORY}
                GIT_TAG ${ARGS_GIT_TAG}
                PRE_FETCH_OPTIONS ${ARGS_PRE_FETCH_OPTIONS}
                EXTRA_DECLARE_ARGS
                    FIND_PACKAGE_ARGS ${ARGS_FIND_PACKAGE_VERSION} NAMES ${ARGS_FIND_PACKAGE_NAMES}
                        NO_CMAKE_PACKAGE_REGISTRY NO_CMAKE_SYSTEM_PACKAGE_REGISTRY
            )
            set(_FIND_OR_FETCH_RESULT FETCHED)
        endif()
    endif()

    # find_package()/FetchContent_MakeAvailable() set these as plain
    # variables in whatever scope they're called from. Since that's this
    # function's own scope, not the caller's, they're re-exported here
    # explicitly -- otherwise a caller needing e.g. <name>_SOURCE_DIR (as
    # findCatch2.cmake does, to locate Catch2's extras/ directory) would
    # always find it undefined.
    if(ARGS_FOUND_VAR)
        set(${ARGS_FOUND_VAR} ${${ARGS_FOUND_VAR}} PARENT_SCOPE)
    endif()
    string(TOLOWER ${NAME} _FIND_OR_FETCH_NAME_LOWER)
    foreach(_FIND_OR_FETCH_SUFFIX SOURCE_DIR BINARY_DIR POPULATED)
        set(_FIND_OR_FETCH_VAR ${_FIND_OR_FETCH_NAME_LOWER}_${_FIND_OR_FETCH_SUFFIX})
        if(DEFINED ${_FIND_OR_FETCH_VAR})
            set(${_FIND_OR_FETCH_VAR} ${${_FIND_OR_FETCH_VAR}} PARENT_SCOPE)
        endif()
    endforeach()

    if(ARGS_RESULT)
        set(${ARGS_RESULT} ${_FIND_OR_FETCH_RESULT} PARENT_SCOPE)
    endif()
endfunction()

# fetchDependency(<Name>
#     GIT_REPOSITORY <url>
#     GIT_TAG <tag>
#     [PRE_FETCH_OPTIONS <NAME=VALUE...>]
# )
#
# Always fetches the pinned GIT_TAG -- no find_package() fallback, so no
# system install can be silently substituted. Use this instead of
# find_or_fetch() when you need build repeatability (always this exact
# version, regardless of what's installed on the build machine) or
# reliable control over how the dependency is built (e.g. forcing a
# static-only build via PRE_FETCH_OPTIONS; a found system package could
# otherwise have been built with different settings and bypass that
# entirely).
function(fetchDependency NAME)
    cmake_parse_arguments(ARGS "" "GIT_REPOSITORY;GIT_TAG" "PRE_FETCH_OPTIONS" ${ARGN})

    _fetch_dependency_impl(${NAME}
        GIT_REPOSITORY ${ARGS_GIT_REPOSITORY}
        GIT_TAG ${ARGS_GIT_TAG}
        PRE_FETCH_OPTIONS ${ARGS_PRE_FETCH_OPTIONS}
    )

    string(TOLOWER ${NAME} _FETCH_DEPENDENCY_NAME_LOWER)
    foreach(_FETCH_DEPENDENCY_SUFFIX SOURCE_DIR BINARY_DIR POPULATED)
        set(_FETCH_DEPENDENCY_VAR ${_FETCH_DEPENDENCY_NAME_LOWER}_${_FETCH_DEPENDENCY_SUFFIX})
        if(DEFINED ${_FETCH_DEPENDENCY_VAR})
            set(${_FETCH_DEPENDENCY_VAR} ${${_FETCH_DEPENDENCY_VAR}} PARENT_SCOPE)
        endif()
    endforeach()
endfunction()
