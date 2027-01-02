include(styleEnforce)

set(_ANALYSIS_RUNNER "${CMAKE_CURRENT_LIST_DIR}/staticAnalysis/staticAnalysisRun.cmake")
set(_ANALYSIS_LOOP_FINDER "${CMAKE_CURRENT_LIST_DIR}/common/fileLoops.cmake")

# Defines the targets so that they report REASON and exit non-zero.
function(_add_static_analysis_stubs REASON)
    foreach(TARGET check-quick check-full metrics)
        add_custom_target(${TARGET}
            COMMAND ${CMAKE_COMMAND} -E echo "${REASON}"
            COMMAND ${CMAKE_COMMAND} -E false
            VERBATIM)
    endforeach()
    # For add_git_hooks().
    set_property(GLOBAL PROPERTY STATIC_ANALYSIS_UNAVAILABLE "${REASON}")
endfunction()

# Writes TEXT to a file for a check to depend on, if there are behaviour policies, or
# have been, and puts its name in OUT_VAR, or else nothing. The file only changes if TEXT
# does, so that a change of the policies runs the check again only if it affects it,
# also with Makefiles.
function(_add_policy_dependency OUT_VAR HAS_POLICIES NAME TEXT)
    set(FILE "${PROJECT_BINARY_DIR}/static-analysis/behaviour/${NAME}.txt")
    set(${OUT_VAR} "" PARENT_SCOPE)
    if(HAS_POLICIES OR EXISTS "${FILE}")
        file(CONFIGURE OUTPUT "${FILE}" CONTENT "@TEXT@\n" @ONLY)
        set(${OUT_VAR} "${FILE}" PARENT_SCOPE)
    endif()
endfunction()

# Adds a check of one source file and appends its result file to OUT_VAR.
# Checks marked COMPILED run again when any header the source includes
# changes, and the others only when the source itself does. ARGS go to the runner,
# and the check also runs again when a file in DEPENDS changes.
function(_add_file_check OUT_VAR CHECK TOOL SOURCE)
    cmake_parse_arguments(FILE "COMPILED" "CONFIG" "ARGS;DEPENDS" ${ARGN})
    file(RELATIVE_PATH REL_SOURCE "${PROJECT_SOURCE_DIR}" "${SOURCE}")
    set(RESULT "${PROJECT_BINARY_DIR}/static-analysis/${CHECK}/${REL_SOURCE}.txt")

    set(DEPENDENCIES "${SOURCE}" "${_ANALYSIS_RUNNER}" ${FILE_CONFIG} ${FILE_DEPENDS})
    set(DEPFILE_ARGS)
    if(FILE_COMPILED)
        list(APPEND DEPENDENCIES "${PROJECT_BINARY_DIR}/compile_commands.json")
        set(DEPFILE_ARGS DEPFILE "${RESULT}.d")
    endif()

    add_custom_command(OUTPUT "${RESULT}"
        COMMAND ${CMAKE_COMMAND}
                -DCHECK=${CHECK}
                -DTOOL=${TOOL}
                -DSOURCE=${SOURCE}
                -DRESULT=${RESULT}
                -DCONFIG=${FILE_CONFIG}
                -DBUILD_DIR=${PROJECT_BINARY_DIR}
                ${FILE_ARGS}
                -P ${_ANALYSIS_RUNNER}
        DEPENDS ${DEPENDENCIES}
        ${DEPFILE_ARGS}
        COMMENT "Checking ${REL_SOURCE} (${CHECK})"
        VERBATIM)
    set(${OUT_VAR} ${${OUT_VAR}} "${RESULT}" PARENT_SCOPE)
endfunction()

# add_static_analysis(
#     SOURCE_DIRS <dirs...>
#     [FULL_SOURCE_DIRS <dirs...>]
#     [FLAWFINDER_DIRS <dirs...>]
#     [CONFIG_DIR <dir>]
#     [SANITIZED_ARGS <args...>]
# )
#   SOURCE_DIRS       project-relative directories that both targets check
#   FULL_SOURCE_DIRS  directories that only check-full analyses, such as tests
#                     (check-quick still checks their formatting)
#   FLAWFINDER_DIRS   directories to check with Flawfinder. It matches names
#                     rather than analysing code, so it suits C that handles
#                     untrusted data better than C++
#   CONFIG_DIR        where the tools' settings are (default: conf)
#   SANITIZED_ARGS    extra arguments for configuring the sanitized build,
#                     e.g. -DCMAKE_CXX_COMPILER=clang++
#
# Defines two targets, which list every finding and exit non-zero if there are
# any, and one that only prints:
#
#   check-quick  for use between edits: formatting, the compiler's warnings
#                for C (with -fanalyzer if it is GCC), clang-tidy without the
#                Clang static analyzer, Cppcheck, Flawfinder, and source files
#                that depend on each other in a loop. With behaviour policies,
#                it also compiles C++ (but not that of FULL_SOURCE_DIRS), has the
#                compiler look for what they ask for, whatever flags the project
#                has, and their steps say what waits for check-full
#   check-full   the same with the Clang static analyzer added, on
#                FULL_SOURCE_DIRS as well, then a sanitized build and its tests
#   metrics      the most complex and longest functions, those with the most
#                parameters, and which source files use which
#
# Both checks end with the highest of each metric. To limit them, turn on
# clang-tidy's readability-function-cognitive-complexity and
# readability-function-size. The limits don't apply to FULL_SOURCE_DIRS, as a
# test is often one long scenario.
#
# With architecture policies (see architecture.cmake), declared before
# add_static_analysis(), neither check looks for loops or shows the highest of
# the metrics. The policies limit the functions themselves, so it is better to
# leave those limits out of clang-tidy's file, and NO_FILE_LOOPS finds the loops.
# The metrics target works as before.
#
# Which files use which comes from the symbols in C, and from the #include
# lines in C++, where a source and the header of the same name count as one
# file. Files belong together if their paths only differ after /src/ or
# /include/.
#
# The check script next to this file runs either check and prints only what
# needs attention: `cmake/check quick`, if this directory is <project>/cmake.
#
# Warnings about code outside the project or in the build directory, such as
# dependencies' headers, are counted but not shown, unless they mention the
# project's code. <build>/static-analysis/<quick|full>-report.txt lists them.
#
# Each file's findings are kept, so only files affected by an edit are checked
# again. Generators that build one file at a time, such as Unix Makefiles,
# need `cmake --build <dir> --parallel` to run the checks side by side.
#
# With behaviour policies (see behaviour.cmake and docs/behaviour.md), the policies choose
# the checks of clang-tidy, GCC's analyzer, Cppcheck and Flawfinder, and clang-tidy's file
# only gives them their options. A warning of a check that is off is left out, and
# check-quick also leaves out one that waits for the push. A tool that has nothing
# else to say isn't run by check-quick. A warning of the compiler at FAIL also stops the
# build of the sources in SOURCE_DIRS and FULL_SOURCE_DIRS. The sanitized build has no
# behaviour policies.
#
# With them, check-full also runs what the tests need before it lists the findings, so
# that what they show is among them: the sanitized build and its tests if SANITIZED_TESTS
# asks for them, and the coverage target if MIN_COVERAGE does. A sanitized build that
# fails still stops check-full, after the findings.
#
# Exceptions go in CONFIG_DIR rather than in comments in the code. Both files
# are optional:
#
#   clang-tidy    clang-tidy's settings, as in a .clang-tidy file. Reconfigure
#                 after adding it
#   reviewed.txt  findings that have been looked at and are wrong or harmless,
#                 from any of the tools, one on each line:
#
#       # Why this one is safe.
#       <path> | <check> | <the line of code>
#
#     The check is the name in brackets at the end of the finding. A path may
#     end in *, and the code may be just *. Without either, an entry covers one
#     line, so the same code elsewhere in the file needs an entry of its own.
#     Editing the line of code brings the finding back, and check-full reports
#     entries that match nothing. A tool that fails and code that doesn't
#     compile can't be excused.
#
#   behaviour_accepted.txt
#                 with behaviour policies, this is read in place of reviewed.txt,
#                 which may then have no entries. A finding at WARN prints the line
#                 that accepts it, which needs a reason in place of the <...>:
#
#       <rule> | <path> | <reason> | <the line of code>
#
#     The rule is the name in brackets at the end of the finding, or that of its
#     check if only one has found it. The reason can't contain |. The rest is as
#     in reviewed.txt. A finding at FAIL can't be accepted.
#
#   style_accepted.txt
#                 with style policies (see style.cmake), the accepted style findings,
#                 as in behaviour_accepted.txt. Where they give FORMAT a level, only
#                 this file accepts a formatting finding.
#
# Call it after the targets are defined and add_sanitized_build_type() has
# been called. It needs CMAKE_EXPORT_COMPILE_COMMANDS to be ON.
function(add_static_analysis)
    cmake_parse_arguments(ANALYSIS "" "CONFIG_DIR"
        "SOURCE_DIRS;FULL_SOURCE_DIRS;FLAWFINDER_DIRS;SANITIZED_ARGS" ${ARGN})
    if(NOT ANALYSIS_CONFIG_DIR)
        set(ANALYSIS_CONFIG_DIR conf)
    endif()
    get_filename_component(CONFIG_DIR "${ANALYSIS_CONFIG_DIR}" ABSOLUTE
        BASE_DIR "${PROJECT_SOURCE_DIR}")

    if(NOT CMAKE_EXPORT_COMPILE_COMMANDS)
        message(FATAL_ERROR "add_static_analysis() needs CMAKE_EXPORT_COMPILE_COMMANDS to be ON")
    endif()

    # The behaviour and style policies are those of the top-level project, and have all
    # been declared by now: behaviour_policy() and style_policy() stop if they come later.
    set(HAS_POLICIES FALSE)
    set(HAS_STYLE FALSE)
    if(PROJECT_IS_TOP_LEVEL)
        set_property(GLOBAL PROPERTY _STYLE_ANALYSIS_ADDED TRUE)
        set_property(GLOBAL PROPERTY _BEHAVIOUR_ANALYSIS_ADDED TRUE)
        get_property(IS_DECLARED GLOBAL PROPERTY _BEHAVIOUR_STARTED)
        if(IS_DECLARED AND BEHAVIOUR_ENFORCE)
            set(HAS_POLICIES TRUE)
        endif()
        get_property(IS_STYLE_DECLARED GLOBAL PROPERTY _STYLE_STARTED)
        if(IS_STYLE_DECLARED AND STYLE_ENFORCE)
            set(HAS_STYLE TRUE)
        endif()
    endif()
    if(HAS_POLICIES AND EXISTS "${CONFIG_DIR}/clang-tidy")
        set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${CONFIG_DIR}/clang-tidy")
        file(READ "${CONFIG_DIR}/clang-tidy" TIDY_SETTINGS)
        if(TIDY_SETTINGS MATCHES "(^|[\n{,])[ \t]*[\"']?Checks[\"']?[ \t]*:")
            file(RELATIVE_PATH TIDY_NAME "${PROJECT_SOURCE_DIR}" "${CONFIG_DIR}/clang-tidy")
            message(FATAL_ERROR "${TIDY_NAME} has Checks, but the behaviour policies choose the checks. Turn a check on or off with behaviour_policy(GLOBAL CHECK <name> <level>), and keep only the options and HeaderFilterRegex in the file.")
        endif()
    endif()
    # With policies, each finding that is kept needs a rule and a reason.
    set(KEPT_FILE "${CONFIG_DIR}/reviewed.txt")
    if(HAS_POLICIES)
        set(KEPT_FILE "${CONFIG_DIR}/behaviour_accepted.txt")
        if(EXISTS "${CONFIG_DIR}/reviewed.txt")
            set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${CONFIG_DIR}/reviewed.txt")
            file(STRINGS "${CONFIG_DIR}/reviewed.txt" ENTRIES REGEX "^[ \t]*[^# \t\r]")
            if(NOT "${ENTRIES}" STREQUAL "")
                file(RELATIVE_PATH OLD_NAME "${PROJECT_SOURCE_DIR}" "${CONFIG_DIR}/reviewed.txt")
                file(RELATIVE_PATH NEW_NAME "${PROJECT_SOURCE_DIR}" "${KEPT_FILE}")
                message(FATAL_ERROR "${OLD_NAME} has entries, but with behaviour policies the accepted findings are in ${NEW_NAME}, as <rule> | <path> | <reason> | <the line of code>. To move them, remove them from ${OLD_NAME}, build the check-full target, and copy the line that each warning then prints to ${NEW_NAME}, with the reason.")
            endif()
        endif()
    endif()
    if(HAS_POLICIES AND ANALYSIS_FLAWFINDER_DIRS)
        _behaviour_wants_flawfinder(IS_WANTED)
        if(NOT IS_WANTED)
            set(ANALYSIS_FLAWFINDER_DIRS "")
        endif()
    endif()

    # What the compiler finds at FAIL also stops the build. behaviour.cmake sets that up
    # once all the targets are there, and writes which warnings it made errors to
    # BUILD_FILE, for the checks.
    set(BUILD_ARGS)
    if(HAS_POLICIES)
        set(BUILD_FILE "${PROJECT_BINARY_DIR}/static-analysis/behaviour/build.cmake")
        set(BUILD_ARGS "-DBUILD_FILE=${BUILD_FILE}")
        set(DIRS)
        foreach(DIR IN LISTS ANALYSIS_SOURCE_DIRS ANALYSIS_FULL_SOURCE_DIRS)
            cmake_path(ABSOLUTE_PATH DIR BASE_DIRECTORY "${PROJECT_SOURCE_DIR}" NORMALIZE)
            list(APPEND DIRS "${DIR}")
        endforeach()
        _behaviour_set(BUILD_FILE "${BUILD_FILE}")
        _behaviour_set(SOURCE_DIRS "${DIRS}")
    endif()

    find_program(CLANG_TIDY_EXECUTABLE clang-tidy)
    find_program(CPPCHECK_EXECUTABLE cppcheck)
    set(MISSING_TOOLS)
    if(NOT CLANG_TIDY_EXECUTABLE)
        list(APPEND MISSING_TOOLS clang-tidy)
    endif()
    if(NOT CPPCHECK_EXECUTABLE)
        list(APPEND MISSING_TOOLS cppcheck)
    endif()
    if(ANALYSIS_FLAWFINDER_DIRS)
        find_program(FLAWFINDER_EXECUTABLE flawfinder)
        if(NOT FLAWFINDER_EXECUTABLE)
            list(APPEND MISSING_TOOLS flawfinder)
        endif()
    endif()
    if(MISSING_TOOLS)
        list(JOIN MISSING_TOOLS ", " MISSING_TOOLS)
        _add_static_analysis_stubs("Static analysis needs these tools: ${MISSING_TOOLS}. Install them and reconfigure.")
        return()
    endif()

    set(TIDY_CONFIG)
    if(EXISTS "${CONFIG_DIR}/clang-tidy")
        set(TIDY_CONFIG CONFIG "${CONFIG_DIR}/clang-tidy")
    endif()

    set(RESULTS_DIR "${PROJECT_BINARY_DIR}/static-analysis")

    # What the behaviour policies have each tool run. Without them, the runner and
    # clang-tidy's file say that.
    set(RUN_TIDY_QUICK TRUE)
    set(RUN_TIDY_FULL TRUE)
    set(TIDY_QUICK_ARGS)
    set(TIDY_FULL_ARGS)
    set(COMPILER_ARGS)
    set(CXX_COMPILER_ARGS)
    set(CPPCHECK_SUPPRESSIONS)
    set(REPORT_ARGS)
    set(QUICK_LEFT_OUT)
    set(REPORT_ONLY_QUICK)
    if(HAS_POLICIES)
        set(GCC "")
        if(CMAKE_C_COMPILER_ID STREQUAL "GNU")
            set(GCC "${CMAKE_C_COMPILER}")
        endif()
        set(REPORT_SETTINGS "${RESULTS_DIR}/behaviour/report.cmake")
        _behaviour_find_tool_checks(WANTED "${CLANG_TIDY_EXECUTABLE}" "${CPPCHECK_EXECUTABLE}"
            "${GCC}" "${REPORT_SETTINGS}")
        set(REPORT_ARGS -DBEHAVIOUR=${REPORT_SETTINGS})
        set(REPORT_ONLY_QUICK -DIS_QUICK=ON)

        # What waits for the push is left out of check-quick. The tools whose results
        # both checks share are only left out if none of them is wanted before.
        if(NOT WANTED_CPPCHECK_IN_QUICK)
            list(APPEND QUICK_LEFT_OUT "${RESULTS_DIR}/cppcheck.txt")
        endif()
        if(ANALYSIS_FLAWFINDER_DIRS)
            _behaviour_wants_flawfinder(IS_WANTED BEFORE_PUSH)
            if(NOT IS_WANTED)
                list(APPEND QUICK_LEFT_OUT "${RESULTS_DIR}/flawfinder.txt")
            endif()
        endif()

        set(TIDY_FULL_LIST ${WANTED_TIDY})
        set(TIDY_QUICK_LIST ${WANTED_TIDY_QUICK})
        foreach(KIND QUICK FULL)
            if("${TIDY_${KIND}_LIST}" STREQUAL "")
                # clang-tidy refuses to run without a check of its own.
                set(RUN_TIDY_${KIND} FALSE)
            endif()
            list(JOIN TIDY_${KIND}_LIST "," CHECKS)
            # The compiler's warnings. The report leaves out those that are off.
            set(TIDY_${KIND}_ARGS "-DTIDY_CHECKS=-*,${CHECKS},clang-diagnostic-*" "${BUILD_ARGS}")
        endforeach()

        set(ANALYZER OFF)
        if(WANTED_ANALYZER)
            set(ANALYZER ON)
        endif()
        list(JOIN WANTED_ANALYZER_OFF "," ANALYZER_OFF)
        list(JOIN WANTED_C_WARNINGS "," C_WARNINGS)
        list(JOIN WANTED_CXX_WARNINGS "," CXX_WARNINGS)
        set(COMPILER_ARGS -DANALYZER=${ANALYZER} -DANALYZER_OFF=${ANALYZER_OFF}
            "-DWARNINGS=${C_WARNINGS}" "${BUILD_ARGS}")
        # GCC's analyzer is only for C.
        set(CXX_COMPILER_ARGS -DANALYZER=OFF "-DWARNINGS=${CXX_WARNINGS}" "${BUILD_ARGS}")

        foreach(ID IN LISTS WANTED_CPPCHECK_OFF)
            list(APPEND CPPCHECK_SUPPRESSIONS "--suppress=${ID}")
        endforeach()
    endif()
    set(CASE_CONFIG_C "")
    set(CASE_CONFIG_CXX "")
    set(STYLE_CHECKS_NAMES FALSE)
    if(HAS_STYLE)
        # style.cmake writes the policies there once all of the project has been read.
        set(STYLE_SETTINGS "${RESULTS_DIR}/style/report.cmake")
        _policies_set(style SETTINGS_FILE "${STYLE_SETTINGS}")
        # For the project's words, which style.cmake reads then too.
        _policies_set(style CONFIG_DIR "${CONFIG_DIR}")
        list(APPEND REPORT_ARGS "-DSTYLE=${STYLE_SETTINGS}"
            "-DSTYLE_ACCEPTED=${CONFIG_DIR}/style_accepted.txt")

        set(DIRS)
        set(TEST_DIRS)
        foreach(KIND SOURCE FULL_SOURCE)
            foreach(DIR IN LISTS ANALYSIS_${KIND}_DIRS)
                cmake_path(ABSOLUTE_PATH DIR BASE_DIRECTORY "${PROJECT_SOURCE_DIR}" NORMALIZE)
                file(RELATIVE_PATH DIR "${PROJECT_SOURCE_DIR}" "${DIR}")
                string(REGEX REPLACE "/+$" "" DIR "${DIR}")
                if(DIR STREQUAL "")
                    set(DIR .)
                endif()
                list(APPEND DIRS "${DIR}")
                if(KIND STREQUAL "FULL_SOURCE")
                    list(APPEND TEST_DIRS "${DIR}")
                endif()
            endforeach()
        endforeach()
        _policies_set(style CASE_DIRS "${DIRS}")
        _policies_set(style TEST_DIRS "${TEST_DIRS}")
        # Its policies and names have all been declared by now.
        foreach(LANGUAGE C CXX)
            _style_wants_rule(IS_WANTED CASE_STYLE ${LANGUAGE})
            if(IS_WANTED)
                string(TOLOWER "case-${LANGUAGE}.yaml" NAME)
                _style_write_case_config(CASE_CONFIG_${LANGUAGE} ${LANGUAGE}
                    "${RESULTS_DIR}/style/${NAME}" "${DIRS}")
            endif()
        endforeach()
        _style_prepare_names("${RESULTS_DIR}/style")
    endif()
    _add_policy_dependency(TIDY_QUICK_DEPENDS ${HAS_POLICIES} tidy-quick "${TIDY_QUICK_ARGS}")
    _add_policy_dependency(TIDY_FULL_DEPENDS ${HAS_POLICIES} tidy-full "${TIDY_FULL_ARGS}")
    _add_policy_dependency(COMPILER_DEPENDS ${HAS_POLICIES} compiler "${COMPILER_ARGS}")
    _add_policy_dependency(CXX_COMPILER_DEPENDS ${HAS_POLICIES} compiler-cxx
        "${CXX_COMPILER_ARGS}")
    _add_policy_dependency(CPPCHECK_DEPENDS ${HAS_POLICIES} cppcheck "${CPPCHECK_SUPPRESSIONS}")

    set(SHARED_RESULTS)
    set(QUICK_RESULTS)
    set(FULL_RESULTS)
    set(METRICS_RESULTS)
    # Both checks have these, but what builds only the objects mustn't wait for them.
    set(STYLE_RESULTS)
    set(CHECKED_FILES)
    foreach(DIR IN LISTS ANALYSIS_SOURCE_DIRS ANALYSIS_FULL_SOURCE_DIRS)
        set(DIR_PATH "${PROJECT_SOURCE_DIR}/${DIR}")
        file(GLOB_RECURSE HEADERS CONFIGURE_DEPENDS
             "${DIR_PATH}/*.h" "${DIR_PATH}/*.hpp")
        file(GLOB_RECURSE C_SOURCES CONFIGURE_DEPENDS "${DIR_PATH}/*.c")
        file(GLOB_RECURSE CXX_SOURCES CONFIGURE_DEPENDS
             "${DIR_PATH}/*.cpp" "${DIR_PATH}/*.cc" "${DIR_PATH}/*.cxx")

        foreach(FILE IN LISTS HEADERS C_SOURCES CXX_SOURCES)
            _add_file_check(SHARED_RESULTS format "${CLANG_FORMAT_EXECUTABLE}" "${FILE}"
                CONFIG "${_ENFORCE_STYLE_FILE}")
        endforeach()
        foreach(FILE IN LISTS C_SOURCES)
            _add_file_check(SHARED_RESULTS compiler "${CMAKE_C_COMPILER_ID}" "${FILE}" COMPILED
                ARGS ${COMPILER_ARGS} DEPENDS ${COMPILER_DEPENDS})
        endforeach()
        foreach(LANGUAGE C CXX)
            if(CASE_CONFIG_${LANGUAGE})
                string(TOLOWER "case-${LANGUAGE}" CASE_CHECK)
                foreach(FILE IN LISTS ${LANGUAGE}_SOURCES)
                    _add_file_check(STYLE_RESULTS ${CASE_CHECK} "${CLANG_TIDY_EXECUTABLE}"
                        "${FILE}" COMPILED CONFIG "${CASE_CONFIG_${LANGUAGE}}")
                endforeach()
            endif()
        endforeach()
        # The names of a file are all in it. What only a compiler can tell about them is
        # found by way of the sources, which cover the headers that they include.
        if(STYLE_CHECKS_NAMES)
            foreach(FILE IN LISTS HEADERS C_SOURCES CXX_SOURCES)
                set(LANGUAGE CXX)
                if(FILE MATCHES "[.]c$" OR (FILE MATCHES "[.]h$" AND NOT CMAKE_CXX_COMPILER_LOADED))
                    set(LANGUAGE C)
                elseif(FILE MATCHES "[.]h$")
                    set(LANGUAGE H)
                endif()
                set(QUERY)
                set(COMPILED)
                if(STYLE_QUERY AND NOT FILE IN_LIST HEADERS)
                    set(QUERY "${STYLE_QUERY}")
                    set(COMPILED COMPILED)
                endif()
                # STYLE_WORDS and QUERY aren't quoted below, as they can be empty.
                _add_file_check(STYLE_RESULTS names "${STYLE_CTAGS}" "${FILE}" ${COMPILED}
                    ARGS "-DCHECKER=${STYLE_CHECKER}" "-DWORDS=${STYLE_WORDS}"
                         "-DNAME_SETTINGS=${STYLE_NAME_SETTINGS_${LANGUAGE}}"
                         -DLANGUAGE=${LANGUAGE} "-DQUERY=${QUERY}"
                    DEPENDS "${STYLE_CHECKER}" ${STYLE_WORDS} "${STYLE_NAME_SETTINGS_${LANGUAGE}}"
                            ${QUERY})
            endforeach()
        endif()
        # Without policies, clang-tidy says what there is to say about C++.
        if(HAS_POLICIES)
            # C++ tests take long to compile, so check-quick leaves them out.
            set(CXX_RESULTS SHARED_RESULTS)
            if(DIR IN_LIST ANALYSIS_FULL_SOURCE_DIRS)
                set(CXX_RESULTS FULL_RESULTS)
            endif()
            foreach(FILE IN LISTS CXX_SOURCES)
                _add_file_check(${CXX_RESULTS} compiler "${CMAKE_CXX_COMPILER_ID}" "${FILE}"
                    COMPILED ARGS ${CXX_COMPILER_ARGS} DEPENDS ${CXX_COMPILER_DEPENDS})
            endforeach()
        endif()
        # Without policies, clang-tidy's file can limit functions, which isn't for
        # tests. The policies leave that to the architecture.
        set(TIDY_CHECK tidy-unlimited)
        if(DIR IN_LIST ANALYSIS_SOURCE_DIRS OR HAS_POLICIES)
            set(TIDY_CHECK tidy-full)
        endif()
        if(RUN_TIDY_FULL)
            foreach(FILE IN LISTS C_SOURCES CXX_SOURCES)
                _add_file_check(FULL_RESULTS ${TIDY_CHECK} "${CLANG_TIDY_EXECUTABLE}" "${FILE}"
                    COMPILED ${TIDY_CONFIG} ARGS ${TIDY_FULL_ARGS} DEPENDS ${TIDY_FULL_DEPENDS})
            endforeach()
        endif()

        if(DIR IN_LIST ANALYSIS_SOURCE_DIRS)
            foreach(FILE IN LISTS C_SOURCES CXX_SOURCES)
                if(RUN_TIDY_QUICK)
                    _add_file_check(QUICK_RESULTS tidy-quick "${CLANG_TIDY_EXECUTABLE}" "${FILE}"
                        COMPILED ${TIDY_CONFIG} ARGS ${TIDY_QUICK_ARGS}
                        DEPENDS ${TIDY_QUICK_DEPENDS})
                endif()
                _add_file_check(METRICS_RESULTS metrics "${CLANG_TIDY_EXECUTABLE}" "${FILE}"
                    COMPILED ARGS ${BUILD_ARGS})
            endforeach()
            list(APPEND CHECKED_FILES ${HEADERS} ${C_SOURCES} ${CXX_SOURCES})
        endif()
    endforeach()

    file(MAKE_DIRECTORY "${RESULTS_DIR}/cppcheck-cache")

    # Cppcheck looks at all the files together, and keeps its own record of
    # which have changed.
    set(CPPCHECK_ARGS)
    foreach(DIR IN LISTS ANALYSIS_SOURCE_DIRS)
        list(APPEND CPPCHECK_ARGS "--file-filter=${PROJECT_SOURCE_DIR}/${DIR}/*")
    endforeach()
    set(CORES "$ENV{CMAKEITSO_JOBS}")
    if(NOT "${CORES}" MATCHES "^[1-9][0-9]*$")
        cmake_host_system_information(RESULT CORES QUERY NUMBER_OF_LOGICAL_CORES)
    endif()
    add_custom_command(OUTPUT "${RESULTS_DIR}/cppcheck.txt"
        COMMAND ${CPPCHECK_EXECUTABLE}
                --project=${PROJECT_BINARY_DIR}/compile_commands.json
                --cppcheck-build-dir=${RESULTS_DIR}/cppcheck-cache
                --enable=warning,style,performance,portability
                --suppress=missingIncludeSystem
                ${CPPCHECK_SUPPRESSIONS}
                --template=gcc
                --quiet
                -j ${CORES}
                --output-file=${RESULTS_DIR}/cppcheck.txt
                ${CPPCHECK_ARGS}
        DEPENDS ${CHECKED_FILES} "${PROJECT_BINARY_DIR}/compile_commands.json"
                ${CPPCHECK_DEPENDS}
        COMMENT "Checking ${ANALYSIS_SOURCE_DIRS} (cppcheck)"
        VERBATIM)
    list(APPEND SHARED_RESULTS "${RESULTS_DIR}/cppcheck.txt")

    if(ANALYSIS_FLAWFINDER_DIRS)
        set(FLAWFINDER_FILES)
        foreach(DIR IN LISTS ANALYSIS_FLAWFINDER_DIRS)
            set(DIR_PATH "${PROJECT_SOURCE_DIR}/${DIR}")
            file(GLOB_RECURSE FILES CONFIGURE_DEPENDS
                 "${DIR_PATH}/*.h" "${DIR_PATH}/*.hpp" "${DIR_PATH}/*.c"
                 "${DIR_PATH}/*.cpp" "${DIR_PATH}/*.cc" "${DIR_PATH}/*.cxx")
            list(APPEND FLAWFINDER_FILES ${FILES})
        endforeach()
        add_custom_command(OUTPUT "${RESULTS_DIR}/flawfinder.txt"
            COMMAND ${CMAKE_COMMAND}
                    -DCHECK=flawfinder
                    -DTOOL=${FLAWFINDER_EXECUTABLE}
                    -DRESULT=${RESULTS_DIR}/flawfinder.txt
                    -DSOURCE_DIR=${PROJECT_SOURCE_DIR}
                    -P ${_ANALYSIS_RUNNER} -- ${FLAWFINDER_FILES}
            DEPENDS ${FLAWFINDER_FILES} "${_ANALYSIS_RUNNER}"
            COMMENT "Checking ${ANALYSIS_FLAWFINDER_DIRS} (flawfinder)"
            VERBATIM)
        list(APPEND SHARED_RESULTS "${RESULTS_DIR}/flawfinder.txt")
    endif()

    # The compiler check leaves an object file next to each result.
    list(JOIN CHECKED_FILES "\n" CHECKED_LINES)
    file(WRITE "${RESULTS_DIR}/checked-files.txt" "${CHECKED_LINES}\n")
    # It only needs the objects, and mustn't have quick run what it leaves out.
    set(COMPILED_RESULTS ${SHARED_RESULTS})
    if(QUICK_LEFT_OUT)
        list(REMOVE_ITEM COMPILED_RESULTS ${QUICK_LEFT_OUT})
    endif()
    add_custom_command(OUTPUT "${RESULTS_DIR}/dependencies.txt"
        BYPRODUCTS "${RESULTS_DIR}/dependencies.txt.table"
        COMMAND ${CMAKE_COMMAND}
                -DCHECK=dependencies
                -DTOOL=${CMAKE_NM}
                -DRESULT=${RESULTS_DIR}/dependencies.txt
                -DFILES_LIST=${RESULTS_DIR}/checked-files.txt
                -DOBJECTS_DIR=${RESULTS_DIR}/compiler
                -DSOURCE_DIR=${PROJECT_SOURCE_DIR}
                -P ${_ANALYSIS_RUNNER}
        DEPENDS ${CHECKED_FILES} ${COMPILED_RESULTS} "${_ANALYSIS_RUNNER}"
                "${_ANALYSIS_LOOP_FINDER}"
        COMMENT "Checking ${ANALYSIS_SOURCE_DIRS} (dependencies)"
        VERBATIM)

    list(JOIN METRICS_RESULTS "\n" METRICS_LINES)
    file(WRITE "${RESULTS_DIR}/metrics-results.txt" "${METRICS_LINES}\n")
    set(METRICS_ARGS
        -DMETRICS_LIST=${RESULTS_DIR}/metrics-results.txt
        -DDEPENDENCIES=${RESULTS_DIR}/dependencies.txt.table)
    add_custom_target(metrics
        COMMAND ${CMAKE_COMMAND} -DCHECK=print-metrics ${METRICS_ARGS}
                -DSOURCE_DIR=${PROJECT_SOURCE_DIR}
                -P ${_ANALYSIS_RUNNER}
        DEPENDS ${METRICS_RESULTS} "${RESULTS_DIR}/dependencies.txt"
        COMMENT "Collecting the metrics"
        VERBATIM)

    # Architecture policies look for loops of files and measure the functions themselves,
    # so only the metrics target does then.
    set(HAS_ARCHITECTURE FALSE)
    if(PROJECT_IS_TOP_LEVEL)
        if(COMMAND _arch_is_declared AND ARCHITECTURE_ENFORCE)
            _arch_is_declared(HAS_ARCHITECTURE)
        endif()
        if(NOT HAS_ARCHITECTURE)
            # For architecture.cmake to say so if they come later.
            set_property(GLOBAL PROPERTY _ANALYSIS_LOOKS_FOR_LOOPS TRUE)
        endif()
    endif()
    set(REPORT_METRICS_ARGS)
    set(REPORT_METRICS_RESULTS)
    if(NOT HAS_ARCHITECTURE)
        list(APPEND SHARED_RESULTS "${RESULTS_DIR}/dependencies.txt")
        set(REPORT_METRICS_ARGS ${METRICS_ARGS})
        set(REPORT_METRICS_RESULTS ${METRICS_RESULTS})
    endif()

    set(FIND_UNUSED_REVIEWS_quick OFF)
    set(FIND_UNUSED_REVIEWS_full ON)
    foreach(KIND quick full)
        string(TOUPPER ${KIND} KIND_UPPER)
        set(RESULTS ${SHARED_RESULTS} ${STYLE_RESULTS} ${${KIND_UPPER}_RESULTS})
        set(ONLY_HERE)
        if("${KIND}" STREQUAL "quick")
            set(ONLY_HERE ${REPORT_ONLY_QUICK})
            if(QUICK_LEFT_OUT)
                list(REMOVE_ITEM RESULTS ${QUICK_LEFT_OUT})
            endif()
        endif()
        list(JOIN RESULTS "\n" RESULT_LINES)
        file(WRITE "${RESULTS_DIR}/${KIND}-results.txt" "${RESULT_LINES}\n")
        set(REPORT_${KIND_UPPER}
            COMMAND ${CMAKE_COMMAND}
                    -DCHECK=report
                    -DRESULTS_LIST=${RESULTS_DIR}/${KIND}-results.txt
                    -DREPORT=${RESULTS_DIR}/${KIND}
                    -DREVIEWED=${KEPT_FILE}
                    -DFIND_UNUSED_REVIEWS=${FIND_UNUSED_REVIEWS_${KIND}}
                    -DBUILD_DIR=${PROJECT_BINARY_DIR}
                    ${REPORT_METRICS_ARGS}
                    -DSOURCE_DIR=${PROJECT_SOURCE_DIR}
                    ${REPORT_ARGS}
                    ${ONLY_HERE}
                    -P ${_ANALYSIS_RUNNER})
        set(${KIND_UPPER}_RESULTS ${RESULTS} ${REPORT_METRICS_RESULTS})
    endforeach()

    add_custom_target(check-quick
        ${REPORT_QUICK}
        DEPENDS ${QUICK_RESULTS}
        COMMENT "Collecting the findings"
        VERBATIM)

    # The sanitized build has flags of its own, so it needs its own directory.
    set(SANITIZED_DIR "${PROJECT_BINARY_DIR}/sanitized")
    if(COMMAND add_subsystem)
        # The policies are already enforced in this one.
        list(PREPEND ANALYSIS_SANITIZED_ARGS -DARCHITECTURE_ENFORCE=OFF)
    endif()
    get_property(IS_DECLARED GLOBAL PROPERTY _BEHAVIOUR_STARTED)
    if(PROJECT_IS_TOP_LEVEL AND IS_DECLARED)
        # This one is for the tests, and the sanitizers make stacks larger.
        list(PREPEND ANALYSIS_SANITIZED_ARGS -DBEHAVIOUR_ENFORCE=OFF)
    endif()
    set(CONFIGURE_SANITIZED ${CMAKE_COMMAND} -S ${PROJECT_SOURCE_DIR} -B ${SANITIZED_DIR}
        -G ${CMAKE_GENERATOR} --log-level=WARNING
        -DCMAKE_BUILD_TYPE=Sanitized ${ANALYSIS_SANITIZED_ARGS})

    # Without policies, the report comes first, and a test that fails or a build that
    # doesn't stop the target. With them, what the tests show is findings, so they run
    # first, and only if a policy asks for them.
    set(TEST_FIRST)
    set(TEST_AFTER
        COMMAND ${CONFIGURE_SANITIZED}
        COMMAND ${CMAKE_COMMAND} --build ${SANITIZED_DIR} --parallel ${CORES}
        COMMAND ${CMAKE_CTEST_COMMAND} --test-dir ${SANITIZED_DIR}
                --output-on-failure --parallel ${CORES})
    set(FULL_COMMENT "Collecting the findings, then testing a sanitized build")
    if(HAS_POLICIES)
        set(TEST_AFTER)
        set(FULL_COMMENT "Collecting the findings")
        _behaviour_is_wanted(RUN_SANITIZED SANITIZED_TESTS "")
        _behaviour_is_wanted(RUN_COVERAGE MIN_COVERAGE "")
        if(RUN_SANITIZED OR RUN_COVERAGE)
            set(TESTS_DIR "${RESULTS_DIR}/tests")
            set(TEST_FIRST COMMAND ${CMAKE_COMMAND}
                -DCHECK=run-tests
                -DBEHAVIOUR=${REPORT_SETTINGS}
                -DTESTS_DIR=${TESTS_DIR}
                -DBUILD_DIR=${PROJECT_BINARY_DIR}
                -DSANITIZED_DIR=${SANITIZED_DIR}
                -DSANITIZED=${RUN_SANITIZED}
                -DCOVERAGE=${RUN_COVERAGE}
                -DCONFIG=$<CONFIG>
                -DCTEST=${CMAKE_CTEST_COMMAND}
                -DCORES=${CORES}
                -P ${_ANALYSIS_RUNNER} -- ${CONFIGURE_SANITIZED})
            list(INSERT REPORT_FULL 2 -DTESTS_DIR=${TESTS_DIR})
            set(FULL_COMMENT "Running the tests, then collecting the findings")
        endif()
    endif()
    add_custom_target(check-full
        ${TEST_FIRST}
        ${REPORT_FULL}
        ${TEST_AFTER}
        DEPENDS ${FULL_RESULTS}
        COMMENT "${FULL_COMMENT}"
        USES_TERMINAL
        VERBATIM)
endfunction()
