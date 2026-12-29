# Reports why coverage is unavailable and exits non-zero.
function(add_coverage_stub REASON)
    add_custom_target(coverage
        COMMAND ${CMAKE_COMMAND} -E echo "${REASON}"
        COMMAND ${CMAKE_COMMAND} -E false
        VERBATIM)
endfunction()

# For the behaviour policy MIN_COVERAGE, records either SUMMARY, the file that the coverage
# of each file is written to, or PROBLEM, why it can't be measured, and how to turn it on.
# Only that of the top-level project counts.
function(_coverage_record KEY VALUE)
    if(NOT PROJECT_IS_TOP_LEVEL)
        return()
    endif()
    set_property(GLOBAL PROPERTY _COVERAGE_${KEY} "${VALUE}")
    if(ARGC GREATER 2)
        set_property(GLOBAL PROPERTY _COVERAGE_HOW "${ARGV2}")
    endif()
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
#
# The behaviour policy MIN_COVERAGE (see behaviour.cmake) has check-full build this target,
# after removing the counts of earlier runs.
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
        _coverage_record(PROBLEM "coverage is turned off"
            "configure with -DENABLE_COVERAGE=ON")
        add_coverage_stub("Coverage is disabled for '${CMAKE_BUILD_TYPE}' builds. Reconfigure with -DENABLE_COVERAGE=ON or use a build type listed in DEFAULT_ON_BUILD_TYPES.")
        return()
    endif()

    find_program(GCOVR_EXECUTABLE gcovr)
    if(NOT GCOVR_EXECUTABLE)
        message(WARNING "ENABLE_COVERAGE is ON but gcovr was not found; coverage is disabled")
        _coverage_record(PROBLEM "gcovr was not found" "install gcovr, and configure again")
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

    # The history and the behaviour policy MIN_COVERAGE read this.
    set(SUMMARY ${COVERAGE_DIR}/summary.json)
    _coverage_record(SUMMARY "${SUMMARY}")

    set(HISTORY_COMMAND)
    get_property(HAS_SUBSYSTEMS GLOBAL PROPERTY _ARCH_STARTED)
    if(HAS_SUBSYSTEMS)
        execute_process(COMMAND ${GCOVR_EXECUTABLE} --version OUTPUT_VARIABLE GCOVR_VERSION)
        string(REGEX MATCH "[0-9.]+" GCOVR_VERSION "${GCOVR_VERSION}")
        set(HISTORY_COMMAND COMMAND ${CMAKE_COMMAND}
            -DCHECK=coverage
            -DSETTINGS=${CMAKE_BINARY_DIR}/architecture/settings.cmake
            -DREPORT=${SUMMARY}
            -DTOOL=gcovr-${GCOVR_VERSION}
            -P ${CMAKE_CURRENT_FUNCTION_LIST_DIR}/architecture/architectureCheck.cmake)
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
                --json-summary ${SUMMARY}
                --print-summary
        ${HISTORY_COMMAND}
        WORKING_DIRECTORY ${PROJECT_BINARY_DIR}
        COMMENT "Generating coverage report"
        VERBATIM)
    # A target that no test links has to be built too, for its lines to count as not run.
    add_dependencies(coverage ${COV_TESTS} ${COV_TARGETS})
endfunction()
