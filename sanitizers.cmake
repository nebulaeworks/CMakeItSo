# add_sanitized_build_type(
#     [NAME <build-type-name>]
#     [SANITIZERS <names...>]
#     [OPTIMIZATION <level>]
#     [RECOVER]
# )
#   NAME         the build type's name (default: Sanitized)
#   SANITIZERS   the -fsanitize= names to combine, e.g. address, undefined,
#                thread, memory, leak (default: address;undefined -- not
#                every combination is linkable together, e.g. thread and
#                address)
#   OPTIMIZATION the -O level: some optimization keeps it fast enough to
#                run routinely, but too much can inline away the stack
#                frames a sanitizer needs to report accurately (default: 1)
#   RECOVER      keep UBSan's default of printing a violation and
#                continuing, instead of aborting on the first one. Only
#                affects UBSan; ASan and TSan always abort. Omit this
#                unless something downstream of the first violation also
#                needs to be observed.
#
# Defines a build type that is otherwise like Debug (debug info, light
# optimization) but instrumented with the given sanitizers, as a global
# CMAKE_{C,CXX}_FLAGS_<NAME>/CMAKE_*_LINKER_FLAGS_<NAME> so every target --
# including fetched dependencies -- is built and linked the same way.
# Kept separate from Debug, rather than always-on in it, because the
# runtime and build-time cost (2-3x or more, depending on SANITIZERS)
# isn't something every Debug build or test run should pay. Opt in with
# -DCMAKE_BUILD_TYPE=<NAME>. Call after project(), so that the compiler is
# known.
function(add_sanitized_build_type)
    cmake_parse_arguments(SANITIZE "RECOVER" "NAME;OPTIMIZATION" "SANITIZERS" ${ARGN})

    if(NOT SANITIZE_NAME)
        set(SANITIZE_NAME Sanitized)
    endif()
    if(NOT SANITIZE_SANITIZERS)
        set(SANITIZE_SANITIZERS address undefined)
    endif()
    if(NOT DEFINED SANITIZE_OPTIMIZATION)
        set(SANITIZE_OPTIMIZATION 1)
    endif()
    list(JOIN SANITIZE_SANITIZERS "," SANITIZE_JOINED)

    set(SANITIZE_COMPILE_FLAGS
        "-g -O${SANITIZE_OPTIMIZATION} -fno-omit-frame-pointer -fsanitize=${SANITIZE_JOINED}")
    if(NOT SANITIZE_RECOVER)
        string(APPEND SANITIZE_COMPILE_FLAGS " -fno-sanitize-recover=all")
    endif()

    string(TOUPPER "${SANITIZE_NAME}" SANITIZE_NAME_UPPER)

    # project() and enable_language() may already have cached these as empty
    # strings, which a plain set(... CACHE) would leave in place. Write an
    # entry only if it is empty or still holds what was last written here, so
    # changed arguments take effect and user-supplied flags still win.
    foreach(_SANITIZE_KIND C CXX EXE_LINKER SHARED_LINKER MODULE_LINKER)
        set(_SANITIZE_VAR CMAKE_${_SANITIZE_KIND}_FLAGS_${SANITIZE_NAME_UPPER})
        if(_SANITIZE_KIND MATCHES "LINKER")
            set(_SANITIZE_VALUE "-fsanitize=${SANITIZE_JOINED}")
        else()
            set(_SANITIZE_VALUE "${SANITIZE_COMPILE_FLAGS}")
            # GCC's instrumentation triggers false -Wmaybe-uninitialized
            # positives (seen in the C++ standard library), which would break
            # -Werror builds.
            if(CMAKE_${_SANITIZE_KIND}_COMPILER_ID STREQUAL "GNU")
                string(APPEND _SANITIZE_VALUE " -Wno-maybe-uninitialized")
            endif()
        endif()
        if("${${_SANITIZE_VAR}}" STREQUAL ""
           OR "${${_SANITIZE_VAR}}" STREQUAL "${_SANITIZE_LAST_${_SANITIZE_VAR}}")
            set(${_SANITIZE_VAR} "${_SANITIZE_VALUE}" CACHE STRING
                "${_SANITIZE_KIND} flags used during ${SANITIZE_NAME} builds" FORCE)
            set(_SANITIZE_LAST_${_SANITIZE_VAR} "${_SANITIZE_VALUE}" CACHE INTERNAL "")
        endif()
        mark_as_advanced(${_SANITIZE_VAR})
    endforeach()

    get_property(_SANITIZE_IS_MULTI_CONFIG GLOBAL PROPERTY GENERATOR_IS_MULTI_CONFIG)
    if(_SANITIZE_IS_MULTI_CONFIG)
        if(NOT "${SANITIZE_NAME}" IN_LIST CMAKE_CONFIGURATION_TYPES)
            set(CMAKE_CONFIGURATION_TYPES "${CMAKE_CONFIGURATION_TYPES};${SANITIZE_NAME}"
                CACHE STRING "" FORCE)
        endif()
    else()
        get_property(_SANITIZE_BUILD_TYPES CACHE CMAKE_BUILD_TYPE PROPERTY STRINGS)
        if(NOT _SANITIZE_BUILD_TYPES)
            set(_SANITIZE_BUILD_TYPES Debug Release RelWithDebInfo MinSizeRel)
        endif()
        if(NOT "${SANITIZE_NAME}" IN_LIST _SANITIZE_BUILD_TYPES)
            list(APPEND _SANITIZE_BUILD_TYPES "${SANITIZE_NAME}")
        endif()
        set_property(CACHE CMAKE_BUILD_TYPE PROPERTY STRINGS "${_SANITIZE_BUILD_TYPES}")
    endif()
endfunction()
