# Reports why coverage is unavailable and exits non-zero.
function(add_coverage_stub REASON)
    add_custom_target(coverage
        COMMAND ${CMAKE_COMMAND} -E echo "${REASON}"
        COMMAND ${CMAKE_COMMAND} -E false
        VERBATIM)
endfunction()

# add_coverage_target(TESTS <exes...> TARGETS <targets...> SOURCE_DIRS <dirs...>
#                     [OUTPUT_DIR <dir>] [DEFAULT_ON_BUILD_TYPES <types...>])
#   TESTS                  test executables, run (in order) to produce coverage data
#   TARGETS                targets to instrument (libraries, executables, tests)
#   SOURCE_DIRS            project-relative directories to include in the report
#   OUTPUT_DIR             where to write the report (default: <binary>/Testing/coverage)
#   DEFAULT_ON_BUILD_TYPES build types for which ENABLE_COVERAGE defaults to ON
#
# Always defines a `coverage` target. It produces a gcovr report into
# OUTPUT_DIR when instrumentation is enabled, and otherwise reports why
# not and exits non-zero.
#
# In a project with subsystems, it also adds the totals to the metrics history
# (see architecture.cmake), if the files on disk are those of the last commit.
function(add_coverage_target)
    cmake_parse_arguments(COV "" "OUTPUT_DIR" "TESTS;TARGETS;SOURCE_DIRS;DEFAULT_ON_BUILD_TYPES" ${ARGN})
    if(NOT COV_OUTPUT_DIR)
        set(COV_OUTPUT_DIR ${PROJECT_BINARY_DIR}/Testing/coverage)
    endif()

    list(FIND COV_DEFAULT_ON_BUILD_TYPES "${CMAKE_BUILD_TYPE}" DEFAULT_ON_INDEX)
    if(DEFAULT_ON_INDEX EQUAL -1)
        set(COVERAGE_DEFAULT OFF)
    else()
        set(COVERAGE_DEFAULT ON)
    endif()
    option(ENABLE_COVERAGE "Instrument targets for gcov coverage reporting" ${COVERAGE_DEFAULT})

    if(NOT ENABLE_COVERAGE)
        add_coverage_stub("Coverage is disabled for '${CMAKE_BUILD_TYPE}' builds. Reconfigure with -DENABLE_COVERAGE=ON or use a build type listed in DEFAULT_ON_BUILD_TYPES.")
        return()
    endif()

    find_program(GCOVR_EXECUTABLE gcovr)
    if(NOT GCOVR_EXECUTABLE)
        message(WARNING "ENABLE_COVERAGE is ON but gcovr was not found; coverage is disabled")
        add_coverage_stub("gcovr was not found. Install it (e.g. 'pacman -S gcovr' or 'pip install gcovr') and reconfigure.")
        return()
    endif()

    set(GCOVR_TOOL_ARGS)
    if(CMAKE_CXX_COMPILER_ID STREQUAL "Clang")
        set(GCOVR_TOOL_ARGS --gcov-executable "llvm-cov gcov")
    endif()

    foreach(COVERED_TARGET ${COV_TARGETS})
        target_compile_options(${COVERED_TARGET} PRIVATE --coverage)
        target_link_options(${COVERED_TARGET} PRIVATE --coverage)
    endforeach()

    set(COVERAGE_DIR ${COV_OUTPUT_DIR})
    set(GCOVR_FILTERS)
    foreach(SOURCE_DIR ${COV_SOURCE_DIRS})
        list(APPEND GCOVR_FILTERS --filter ${PROJECT_SOURCE_DIR}/${SOURCE_DIR}/)
    endforeach()

    set(RUN_TESTS_COMMANDS)
    foreach(TEST_EXE ${COV_TESTS})
        list(APPEND RUN_TESTS_COMMANDS COMMAND "$<TARGET_FILE:${TEST_EXE}>")
    endforeach()

    set(HISTORY_ARGS)
    set(HISTORY_COMMAND)
    get_property(HAS_SUBSYSTEMS GLOBAL PROPERTY _ARCH_STARTED)
    if(HAS_SUBSYSTEMS)
        execute_process(COMMAND ${GCOVR_EXECUTABLE} --version OUTPUT_VARIABLE GCOVR_VERSION)
        string(REGEX MATCH "[0-9.]+" GCOVR_VERSION "${GCOVR_VERSION}")
        set(HISTORY_ARGS --json-summary ${COVERAGE_DIR}/summary.json)
        set(HISTORY_COMMAND COMMAND ${CMAKE_COMMAND}
            -DCHECK=coverage
            -DSETTINGS=${CMAKE_BINARY_DIR}/architecture/settings.cmake
            -DREPORT=${COVERAGE_DIR}/summary.json
            -DTOOL=gcovr-${GCOVR_VERSION}
            -P ${CMAKE_CURRENT_FUNCTION_LIST_DIR}/architectureCheck.cmake)
    endif()

    add_custom_target(coverage
        COMMAND ${CMAKE_COMMAND} -E make_directory ${COVERAGE_DIR}
        ${RUN_TESTS_COMMANDS}
        COMMAND ${GCOVR_EXECUTABLE}
                --root ${PROJECT_SOURCE_DIR}
                --object-directory ${PROJECT_BINARY_DIR}
                ${GCOVR_FILTERS}
                ${GCOVR_TOOL_ARGS}
                # A templated function instantiated into more than one test
                # binary can make gcov report a negative hit count when
                # merging their .gcda files -- a known gcov bug
                # (https://gcc.gnu.org/bugzilla/show_bug.cgi?id=68080), not
                # a real coverage problem, so it's downgraded to a warning
                # rather than failing the report.
                --gcov-ignore-parse-errors negative_hits.warn
                --html-details ${COVERAGE_DIR}/index.html
                ${HISTORY_ARGS}
                --print-summary
        ${HISTORY_COMMAND}
        WORKING_DIRECTORY ${PROJECT_BINARY_DIR}
        COMMENT "Generating coverage report"
        VERBATIM)
    add_dependencies(coverage ${COV_TESTS})
endfunction()
