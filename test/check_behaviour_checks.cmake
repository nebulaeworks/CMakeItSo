# The map in behaviourChecks.cmake: how it looks up a check, and that it has a place for
# every check of the installed tools, of the families that behaviour rules use.
#
#   cmake -P test/check_behaviour_checks.cmake
cmake_minimum_required(VERSION 3.24)

get_filename_component(SOURCE_DIR "${CMAKE_CURRENT_LIST_DIR}" DIRECTORY)
list(APPEND CMAKE_MODULE_PATH "${SOURCE_DIR}")
include("${SOURCE_DIR}/behaviour/behaviourChecks.cmake")
# For the names of the rules.
include(behaviour)

set_property(GLOBAL PROPERTY PROBLEMS "")

function(problem TEXT)
    set_property(GLOBAL APPEND_STRING PROPERTY PROBLEMS "${TEXT}\n")
endfunction()

function(expect_name EXPECTED TOOL NAME)
    behaviour_normalise_check(FOUND ${TOOL} "${NAME}")
    if(NOT "${FOUND}" STREQUAL "${EXPECTED}")
        problem("${NAME} from ${TOOL} should be ${EXPECTED}, not ${FOUND}")
    endif()
endfunction()

# The third argument is the message of the finding.
function(expect EXPECTED CHECK)
    set(MESSAGE "")
    if(ARGC GREATER 2)
        set(MESSAGE "${ARGV2}")
    endif()
    behaviour_find_rule(FOUND "${CHECK}" "${MESSAGE}")
    if(NOT "${FOUND}" STREQUAL "${EXPECTED}")
        problem("${CHECK} ${MESSAGE} should be ${EXPECTED}, not ${FOUND}")
    endif()
endfunction()

function(expect_all EXPECTED)
    foreach(CHECK IN LISTS ARGN)
        expect("${EXPECTED}" "${CHECK}")
    endforeach()
endfunction()

# ---- The names of a check ----------------------------------------------------

expect_name(-Wreturn-type gcc -Wreturn-type)
expect_name(-Wimplicit-fallthrough gcc -Wimplicit-fallthrough=)
expect_name(-Wstringop-overflow gcc -Wstringop-overflow=3)
expect_name(-Wreturn-type gcc -Werror=return-type)
expect_name(-Wshift-overflow gcc -Werror=shift-overflow=)
expect_name(-Wunused-result clang-tidy clang-diagnostic-unused-result)
expect_name(cppcheck-memleak cppcheck memleak)
expect_name(cppcheck-memleak cppcheck cppcheck-memleak)
expect_name(bugprone-use-after-move clang-tidy bugprone-use-after-move)
expect_name(flawfinder-strcpy flawfinder flawfinder-strcpy)

# ---- What goes where ---------------------------------------------------------

expect_all(MEMORY_ERROR -Wuse-after-free -Warray-bounds -Wstringop-overflow
    -Waggressive-loop-optimizations -Wreturn-local-addr -Wreturn-stack-address
    -Wdangling-pointer -Wnonnull -Wfree-nonheap-object -Wanalyzer-use-after-free
    bugprone-dangling-handle bugprone-use-after-move bugprone-unchecked-optional-access
    clang-analyzer-core.NullDereference clang-analyzer-core.StackAddressEscape
    clang-analyzer-core.VLASize clang-analyzer-cplusplus.NewDelete
    clang-analyzer-unix.MismatchedDeallocator clang-analyzer-security.ArrayBound
    cppcheck-arrayIndexOutOfBoundsCond cppcheck-deallocuse cppcheck-doubleFree
    cppcheck-nullPointerRedundantCheck cppcheck-danglingLifetime
    cppcheck-returnDanglingLifetime cppcheck-invalidLifetime
    cppcheck-invalidContainerLoop)
expect_all(UNINITIALISED -Wuninitialized -Wmaybe-uninitialized -Wsometimes-uninitialized
    -Wanalyzer-use-of-uninitialized-value clang-analyzer-core.uninitialized.Assign
    clang-analyzer-optin.cplusplus.UninitializedObject cppcheck-uninitvar)
expect_all(LEAK -Wanalyzer-malloc-leak -Wanalyzer-file-leak -Wanalyzer-fd-leak
    -Wanalyzer-va-list-leak clang-analyzer-cplusplus.NewDeleteLeaks
    cppcheck-memleakOnRealloc cppcheck-resourceLeak cppcheck-leakNoVarFunctionCall)
expect_all(BAD_ARITHMETIC -Wdiv-by-zero -Wdivision-by-zero -Wshift-count-overflow
    -Woverflow -Winteger-overflow -Wanalyzer-shift-count-negative
    clang-analyzer-core.DivideZero clang-analyzer-core.BitwiseShift
    bugprone-integer-division cppcheck-zerodivcond cppcheck-shiftTooManyBits
    cppcheck-integerOverflow)
expect_all(LOSSY_CONVERSION -Wconversion -Wsign-conversion -Wfloat-conversion
    -Wimplicit-int-conversion -Wimplicit-float-conversion -Wshorten-64-to-32
    bugprone-narrowing-conversions bugprone-implicit-widening-of-multiplication-result
    bugprone-misplaced-widening-cast bugprone-signed-char-misuse
    cppcheck-truncLongCastReturn)
expect_all(MISSED_CASE -Wimplicit-fallthrough -Wswitch-enum -Wreturn-type
    bugprone-switch-missing-default-case bugprone-unhandled-code-paths
    cppcheck-missingReturn)
expect_all(IGNORED_FAILURE -Wunused-result bugprone-unused-return-value
    bugprone-empty-catch bugprone-exception-escape bugprone-posix-return cert-err33-c
    clang-analyzer-security.insecureAPI.UncheckedReturn cppcheck-ignoredReturnValue)
expect_all(UNSAFE_CALL flawfinder-strcpy bugprone-unsafe-functions
    bugprone-command-processor misc-predictable-rand cert-msc30-c
    clang-analyzer-security.insecureAPI.gets)
expect_all(WASTED_WORK performance-for-range-copy
    clang-analyzer-optin.performance.Padding cppcheck-passedByValue)
expect_all(NOT_PORTABLE portability-simd-intrinsics
    clang-analyzer-optin.portability.UnixAPI cppcheck-invalidPointerCast)
expect_all(FLOAT_EQUALITY -Wfloat-equal)
expect_all(RECURSION misc-no-recursion)
expect_all(VARIABLE_ARRAY -Wvla -Wvla-cxx-extension)
expect_all(MAX_STACK_BYTES -Wframe-larger-than)
expect_all(MISSING_CONST misc-const-correctness cppcheck-constParameterPointer
    cppcheck-functionConst)
expect_all(SUSPICIOUS_CODE bugprone-branch-clone misc-redundant-expression
    clang-analyzer-deadcode.DeadStores -Wunused-variable cppcheck-knownConditionTrueFalse)
expect_all(STYLE misc-unused-using-decls misc-unused-alias-decls cppcheck-variableScope
    cppcheck-useStlAlgorithm cppcheck-cstyleCast cppcheck-functionStatic
    portability-avoid-pragma-once performance-enum-size readability-magic-numbers
    modernize-use-auto misc-include-cleaner
    misc-non-private-member-variables-in-classes misc-use-anonymous-namespace
    bugprone-signed-bitwise clang-format)
# Families that are for one platform or library.
expect_all(STYLE android-cloexec-fopen concurrency-mt-unsafe darwin-dispatch-once-nonstatic
    mpi-type-mismatch objc-super-self openmp-use-default-none linuxkernel-not-there-yet)
expect(IGNORED_FAILURE linuxkernel-must-check-errs)

foreach(PAIR
        readability-function-size=MAX_FUNCTION_LINES
        readability-function-cognitive-complexity=MAX_FUNCTION_COMPLEXITY
        bugprone-easily-swappable-parameters=SWAPPABLE_PARAMETERS
        misc-use-internal-linkage=COULD_BE_PRIVATE
        misc-header-include-cycle=NO_FILE_LOOPS
        cppcoreguidelines-owning-memory=RAW_OWNERSHIP
        cppcoreguidelines-avoid-non-const-global-variables=WRITABLE_GLOBAL
        dependency-loop=NO_FILE_LOOPS)
    string(REGEX MATCH "^(.*)=(.*)$" IGNORED "${PAIR}")
    expect("ARCHITECTURE;${CMAKE_MATCH_2}" "${CMAKE_MATCH_1}")
endforeach()

# What the message says matters.
expect(LEAK clang-analyzer-unix.Malloc "Potential leak of memory pointed to by 'p'")
expect(MEMORY_ERROR clang-analyzer-unix.Malloc "Use of memory after it is released")
expect(LEAK clang-analyzer-unix.Stream
    "Opened stream never closed. Potential resource leak")
expect(MEMORY_ERROR clang-analyzer-unix.Stream "Stream pointer might be NULL")
expect(LEAK clang-analyzer-security.VAList "Initialized va_list 'args' is leaked")
expect(MEMORY_ERROR clang-analyzer-security.VAList "va_end() is called on a used va_list")
expect(UNINITIALISED clang-analyzer-core.CallAndMessage
    "1st function call argument is an uninitialized value")
expect(MEMORY_ERROR clang-analyzer-core.CallAndMessage
    "Called function pointer is null")

# Without a message, what the caller was given isn't taken for one.
function(find_from_a_caller ONE TWO THREE)
    behaviour_find_rule(FOUND clang-analyzer-unix.Malloc)
    if(NOT "${FOUND}" STREQUAL "MEMORY_ERROR")
        problem("without a message, ${THREE} was taken for one: ${FOUND}")
    endif()
endfunction()
find_from_a_caller(one two leak)

# An exact name wins over a pattern.
expect(SUSPICIOUS_CODE cppcheck-constStatement)
expect(SUSPICIOUS_CODE -Wdangling-else)
expect(STYLE performance-enum-size)
expect(MEMORY_ERROR cppcheck-stlcstr)

# What no list has.
expect(SUSPICIOUS_CODE bugprone-not-there-yet)
expect(SUSPICIOUS_CODE cppcheck-notThereYet)
expect(SUSPICIOUS_CODE -Wnot-there-yet)
expect(MEMORY_ERROR -Wanalyzer-not-there-yet)

# A longer pattern wins over a shorter one, in whichever order they are.
block()
    list(APPEND _BEHAVIOUR_CHECK_PATTERNS "LEAK|zz-*" "UNSAFE_CALL|zz-long-er-*"
        "RECURSION|zz-long-*")
    expect(LEAK zz-short)
    expect(RECURSION zz-long-one)
    expect(UNSAFE_CALL zz-long-er-one)
endblock()

# ---- The lists themselves ----------------------------------------------------

set(NAMES)
foreach(PLACE IN LISTS _BEHAVIOUR_CHECK_PLACES ITEMS ARCHITECTURE)
    if(NOT "${PLACE}" MATCHES "^(STYLE|ARCHITECTURE)$" AND NOT PLACE IN_LIST _BEHAVIOUR_RULES)
        problem("${PLACE} isn't a behaviour rule")
    endif()
    set(SORTED ${_BEHAVIOUR_CHECKS_${PLACE}})
    list(SORT SORTED)
    set(PREVIOUS "")
    foreach(ENTRY WANTED IN ZIP_LISTS _BEHAVIOUR_CHECKS_${PLACE} SORTED)
        if(NOT "${ENTRY}" STREQUAL "${WANTED}")
            problem("the list of ${PLACE} isn't sorted: ${WANTED} should be where ${ENTRY} is")
            break()
        endif()
    endforeach()
    foreach(ENTRY IN LISTS _BEHAVIOUR_CHECKS_${PLACE})
        string(REGEX REPLACE "=.*$" "" NAME "${ENTRY}")
        if(NAME IN_LIST NAMES)
            problem("${NAME} is in more than one list, or twice in one")
        endif()
        list(APPEND NAMES "${NAME}")
    endforeach()
endforeach()

# ---- The installed tools -----------------------------------------------------

# Adds CHECK to the property UNSORTED if no list has it.
function(look_for CHECK)
    _behaviour_find_listed(PLACE "${CHECK}" "")
    if("${PLACE}" STREQUAL "")
        set_property(GLOBAL APPEND_STRING PROPERTY UNSORTED "  ${CHECK}\n")
    endif()
endfunction()

set(ENV{LC_ALL} C)

find_program(CLANG_TIDY clang-tidy)
if(CLANG_TIDY)
    execute_process(COMMAND "${CLANG_TIDY}" "--checks=*" --list-checks
        OUTPUT_VARIABLE OUTPUT ERROR_QUIET)
    string(REGEX MATCHALL "\n    [^\n ]+" CHECKS "${OUTPUT}")
    list(TRANSFORM CHECKS STRIP)
    list(FILTER CHECKS INCLUDE REGEX "^(bugprone|misc|performance|portability|clang-analyzer)-")
    # What is for other systems, and what only helps the analyzer.
    list(FILTER CHECKS EXCLUDE
        REGEX "^clang-analyzer-(optin[.])?(osx|webkit|fuchsia|apiModeling)[.]")
    if("${CHECKS}" STREQUAL "")
        problem("couldn't read the checks of ${CLANG_TIDY}")
    endif()
    foreach(CHECK IN LISTS CHECKS)
        look_for("${CHECK}")
    endforeach()
    list(LENGTH CHECKS COUNT)
    message(STATUS "clang-tidy: looked for ${COUNT} checks")
else()
    message(STATUS "clang-tidy isn't installed: skipped")
endif()

find_program(CPPCHECK cppcheck)
if(CPPCHECK)
    execute_process(COMMAND "${CPPCHECK}" --errorlist OUTPUT_VARIABLE OUTPUT ERROR_QUIET)
    string(REGEX MATCHALL "<error id=\"[^\"]+\" severity=\"[a-z]+\"" CHECKS "${OUTPUT}")
    # Those are about cppcheck's own run.
    list(FILTER CHECKS EXCLUDE REGEX "severity=\"information\"$")
    list(TRANSFORM CHECKS REPLACE "^<error id=\"([^\"]+)\".*$" "\\1")
    list(REMOVE_DUPLICATES CHECKS)
    if("${CHECKS}" STREQUAL "")
        problem("couldn't read the checks of ${CPPCHECK}")
    endif()
    foreach(CHECK IN LISTS CHECKS)
        look_for("cppcheck-${CHECK}")
    endforeach()
    list(LENGTH CHECKS COUNT)
    message(STATUS "cppcheck: looked for ${COUNT} checks")
else()
    message(STATUS "cppcheck isn't installed: skipped")
endif()

find_program(GCC gcc)
set(CHECKS)
if(GCC)
    execute_process(COMMAND "${GCC}" -Q --help=warnings OUTPUT_VARIABLE OUTPUT ERROR_QUIET)
    string(REGEX MATCHALL "-Wanalyzer-[a-z0-9-]+" CHECKS "${OUTPUT}")
    list(REMOVE_DUPLICATES CHECKS)
endif()
if("${CHECKS}" STREQUAL "")
    message(STATUS "gcc with -fanalyzer isn't installed: skipped")
else()
    foreach(CHECK IN LISTS CHECKS)
        look_for("${CHECK}")
    endforeach()
    list(LENGTH CHECKS COUNT)
    message(STATUS "gcc: looked for ${COUNT} checks")
endif()

get_property(UNSORTED GLOBAL PROPERTY UNSORTED)
if(NOT "${UNSORTED}" STREQUAL "")
    problem("behaviourChecks.cmake has no place for these, which only a general rule covers:\n${UNSORTED}")
endif()
get_property(PROBLEMS GLOBAL PROPERTY PROBLEMS)
if(NOT "${PROBLEMS}" STREQUAL "")
    message(FATAL_ERROR "${PROBLEMS}")
endif()
