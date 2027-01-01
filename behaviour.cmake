# Behaviour policies: what the program may do when it runs. How its code is organised
# is for the architecture policies (see architecture.cmake).
#
#   include(behaviour)
#   include(behaviour_policies.cmake)
#
# and in behaviour_policies.cmake, for example:
#
#   behaviour_preset(recommended)
#
#   behaviour_policy(GROUP portable MAX_STACK_BYTES 1024 FAIL
#       BECAUSE "it has to run on a microcontroller"
#       INSTEAD "Have the caller pass in the buffer")
#   behaviour_policy(PATHS test/* LOSSY_CONVERSION OFF
#       BECAUSE "the numbers in tests are small and fixed")
#   behaviour_policy(GLOBAL CHECK bugprone-signed-bitwise OFF
#       BECAUSE "C promotes every small unsigned number to int")
#   behaviour_policy(GLOBAL LEAK WARN AT PUSH
#       BECAUSE "looking for leaks takes too long for every commit")
#
# Include the policies before add_static_analysis(), which then runs the checks that
# they ask for: those above OFF in some scope. Which rule each check belongs to is in
# behaviourChecks.cmake. conf/clang-tidy only gives the checks their options, and may not
# have Checks. Only the policies of the top-level project count. -DBEHAVIOUR_ENFORCE=OFF
# turns them off.
#
# The report gives each finding the level that holds at the place that it is about, which
# for a header is its own: FAIL makes it an error, WARN a warning and INFO a note, which
# is only counted. What is OFF there is left out. What several checks say about one line,
# for one rule, is one finding, with why it matters and what to do instead.
#
# docs/behaviour.md has the rules. behaviour_preset() sets the levels that are listed in
# behaviour/presets/<name>_preset.cmake: recommended, or embedded, which is more for a
# program that runs on a microcontroller. Without a preset, everything is OFF that the
# project doesn't set.
#
# SANITIZED_TESTS can only be GLOBAL. Two rules have a number: MAX_STACK_BYTES, the most
# bytes, and MIN_COVERAGE, the fewest percents.
#
# SANITIZED_TESTS has check-full build the project with the build type Sanitized (see
# add_sanitized_build_type()) and run its tests there. A test that fails is a finding, and
# so is a project without tests. Where the rule is OFF, there is no sanitized build.
#
# MIN_COVERAGE has check-full run the coverage target (see add_coverage_target()). Each
# file counts for the policy that holds for it, and the lines of the files of a policy are
# added up. A policy whose files can't be measured is a finding too.
#
# What these two find isn't about a line of code. In behaviour_accepted.txt, their entries
# have the scope of the policy in place of the path, such as GLOBAL or SUBSYSTEM wire, and *
# in place of the code.
cmake_policy(VERSION 3.24)
if(POLICY CMP0174)
    # Empty arguments stay empty.
    cmake_policy(SET CMP0174 NEW)
endif()

option(BEHAVIOUR_ENFORCE "Enforce the project's behaviour policies" ON)

include("${CMAKE_CURRENT_LIST_DIR}/common/policies.cmake")

set(_BEHAVIOUR_RULES MEMORY_ERROR UNINITIALISED LEAK BAD_ARITHMETIC LOSSY_CONVERSION
    MISSED_CASE IGNORED_FAILURE SUSPICIOUS_CODE MISSING_CONST WASTED_WORK NOT_PORTABLE
    UNSAFE_CALL FLOAT_EQUALITY RECURSION VARIABLE_ARRAY MAX_STACK_BYTES SANITIZED_TESTS
    MIN_COVERAGE)
# These need a number, or two with a level each.
set(_BEHAVIOUR_NUMBER_RULES MAX_STACK_BYTES MIN_COVERAGE)
set(_BEHAVIOUR_GLOBAL_RULES SANITIZED_TESTS)
# These take a test run, which only check-full has.
set(_BEHAVIOUR_PUSH_RULES SANITIZED_TESTS MIN_COVERAGE)
# What a finding of each rule says, unless the policy has BECAUSE or INSTEAD. STYLE is for
# the checks that only CHECK can turn on. Only the report reads these.
function(_behaviour_text RULE_NAME WHY INSTEAD)
    set(_BEHAVIOUR_WHY_${RULE_NAME} "${WHY}" PARENT_SCOPE)
    set(_BEHAVIOUR_INSTEAD_${RULE_NAME} "${INSTEAD}" PARENT_SCOPE)
endfunction()
_behaviour_text(MEMORY_ERROR
    "memory that is gone or was never there makes the program fail at random"
    "Check the pointer or index first, or have one owner decide when memory goes")
_behaviour_text(UNINITIALISED
    "the value is whatever was there before, so it differs between runs"
    "Give it a value where it is declared")
_behaviour_text(LEAK
    "what is never given back runs out in the end"
    "Give it back on every way out, or let an object own it")
_behaviour_text(BAD_ARITHMETIC
    "the result is undefined, so the compiler may do anything"
    "Check the operands first, or use a type that is large enough")
_behaviour_text(LOSSY_CONVERSION
    "a value that doesn't fit is changed without a word"
    "Use one type throughout, or check the range and then convert explicitly")
_behaviour_text(MISSED_CASE
    "a value that no one thought of does something that no one decided"
    "Handle each case, and make the default an error")
_behaviour_text(IGNORED_FAILURE
    "the program goes on as if it had worked"
    "Handle the failure, or pass it on to the caller")
_behaviour_text(SUSPICIOUS_CODE
    "it probably does something else than it seems to"
    "Write what is meant")
_behaviour_text(MISSING_CONST
    "anyone can change it by mistake, and a reader has to check whether something does"
    "Make it `const`, or `constexpr` if it is known when compiling")
_behaviour_text(WASTED_WORK
    "it does work that no one needs"
    "Do what the tool suggests, if the code stays as clear")
_behaviour_text(NOT_PORTABLE
    "it can behave in another way on another platform"
    "Use what the standard guarantees")
_behaviour_text(UNSAFE_CALL
    "the function can be misused in a way that attackers know"
    "Use one that is told the size, or show that the input fits")
_behaviour_text(FLOAT_EQUALITY
    "rounding makes numbers differ that should be equal"
    "Compare with a tolerance that suits the values")
_behaviour_text(RECURSION
    "how much stack it needs depends on the input"
    "Use a loop, with a list of what is left to do")
_behaviour_text(VARIABLE_ARRAY
    "the stack can't be checked for room, so a large size crashes"
    "Use an array of the largest size that is allowed, or have the caller pass it in")
_behaviour_text(MAX_STACK_BYTES
    "a stack that is too small overwrites other memory or crashes"
    "Have the caller pass in the buffer")
_behaviour_text(SANITIZED_TESTS
    "the sanitizers only see what the tests run"
    "Fix what the test shows. If there are no tests, write one")
_behaviour_text(MIN_COVERAGE
    "what no test runs, no one has seen working"
    "Test the lines that are listed in the coverage report")
_behaviour_text(STYLE
    "the behaviour policies ask for this check"
    "Do what the tool says")
# What a policy has, besides its reason.
set(_BEHAVIOUR_KEYS LEVEL LIMIT HARD_LEVEL HARD_LIMIT AT)
# What common/policies.cmake needs to know besides.
set(_BEHAVIOUR_SCOPES GLOBAL GROUP SUBSYSTEM PATHS)
set(_BEHAVIOUR_OPTIONS AT)
set(_BEHAVIOUR_PRESET_KEY LIMIT)
# For _behaviour_finish(), which runs in the top directory.
foreach(_BEHAVIOUR_NAME RULES NUMBER_RULES GLOBAL_RULES PUSH_RULES KEYS SCOPES OPTIONS
        PRESET_KEY)
    set(_BEHAVIOUR_${_BEHAVIOUR_NAME} "${_BEHAVIOUR_${_BEHAVIOUR_NAME}}" CACHE INTERNAL "")
endforeach()

# ---- Declarations ------------------------------------------------------------

# staticAnalysis.cmake and the report call these too.
macro(_behaviour_get OUT_VAR KEY)
    _policies_get(behaviour ${OUT_VAR} "${KEY}")
endmacro()

function(_behaviour_set KEY VALUE)
    _policies_set(behaviour "${KEY}" "${VALUE}")
endfunction()

# One line of a preset file, such as behaviour/presets/recommended_preset.cmake. It
# takes what a policy takes after GLOBAL.
function(behaviour_preset_rule RULE_NAME)
    _policies_preset_rule(behaviour ${ARGV})
    set(_BEHAVIOUR_PRESET_RULES "${_BEHAVIOUR_PRESET_RULES}" PARENT_SCOPE)
endfunction()

# Sets OUT_VAR to the rules of behaviour/presets/<NAME>_preset.cmake, each as
# <rule>=<level>, or <rule>=<number>=<level> for a rule with a number.
function(_behaviour_read_preset OUT_VAR NAME)
    _policies_read_preset(behaviour ENTRIES
        "${CMAKE_CURRENT_FUNCTION_LIST_DIR}/behaviour/presets" "${NAME}")
    set(${OUT_VAR} "${ENTRIES}" PARENT_SCOPE)
endfunction()

# behaviour_preset(<recommended|embedded>)
#
# Sets the levels that are listed in behaviour/presets/<name>_preset.cmake. embedded is
# recommended, and more for a program that runs on a microcontroller. A preset is wider
# than GLOBAL, so any policy for the same rule replaces it, with BECAUSE if it is looser.
function(behaviour_preset NAME)
    _policies_preset(behaviour "${CMAKE_CURRENT_FUNCTION_LIST_DIR}/behaviour/presets"
        "${NAME}" ${ARGN})
endfunction()

# Sets <PREFIX>_LEVEL, _LIMIT, _HARD_LEVEL and _HARD_LIMIT from the numbers and the level
# of a policy for RULE_NAME, which CALL is.
function(_behaviour_read_numbers PREFIX CALL RULE_NAME LEVEL)
    set(NUMBERS ${ARGN})
    set(LIMIT "")
    set(HARD_LEVEL "")
    set(HARD_LIMIT "")
    if(NOT "${RULE_NAME}" IN_LIST _BEHAVIOUR_NUMBER_RULES)
        if(NOT "${NUMBERS}" STREQUAL "")
            string(REPLACE ";" " " NUMBERS "${NUMBERS}")
            message(FATAL_ERROR "${CALL}: unknown arguments: ${NUMBERS}")
        endif()
    elseif("${LEVEL}" STREQUAL "OFF")
        if(NOT "${NUMBERS}" STREQUAL "")
            message(FATAL_ERROR "${CALL}: OFF takes no number")
        endif()
    elseif("${NUMBERS}" STREQUAL "")
        message(FATAL_ERROR "${CALL} needs a number before ${LEVEL}")
    elseif("${NUMBERS};${LEVEL}"
           MATCHES "^[1-9][0-9]*;(INFO;[1-9][0-9]*;(WARN|FAIL)|WARN;[1-9][0-9]*;FAIL)$")
        list(GET NUMBERS 0 LIMIT)
        list(GET NUMBERS 2 HARD_LIMIT)
        set(HARD_LEVEL "${LEVEL}")
        list(GET NUMBERS 1 LEVEL)
    elseif("${NUMBERS}" MATCHES "^[1-9][0-9]*$")
        set(LIMIT "${NUMBERS}")
    else()
        set(EXAMPLE "512 WARN 1024 FAIL")
        if("${RULE_NAME}" STREQUAL "MIN_COVERAGE")
            set(EXAMPLE "80 WARN 60 FAIL")
        endif()
        message(FATAL_ERROR "${CALL} needs one number, or two with a level each, such as ${EXAMPLE}")
    endif()

    if("${RULE_NAME}" STREQUAL "MIN_COVERAGE")
        foreach(NUMBER IN LISTS LIMIT HARD_LIMIT)
            if(NUMBER GREATER 100)
                message(FATAL_ERROR "${CALL}: ${NUMBER} isn't from 1 to 100")
            endif()
        endforeach()
        if(NOT "${HARD_LIMIT}" STREQUAL "" AND NOT HARD_LIMIT LESS LIMIT)
            message(FATAL_ERROR "${CALL}: the number for ${HARD_LEVEL} has to be lower than the one for ${LEVEL}")
        endif()
    elseif(NOT "${HARD_LIMIT}" STREQUAL "" AND NOT HARD_LIMIT GREATER LIMIT)
        message(FATAL_ERROR "${CALL}: the number for ${HARD_LEVEL} has to be higher than the one for ${LEVEL}")
    endif()
    foreach(KEY LEVEL LIMIT HARD_LEVEL HARD_LIMIT)
        set(${PREFIX}_${KEY} "${${KEY}}" PARENT_SCOPE)
    endforeach()
endfunction()

# behaviour_policy(<scope> <rule> [<number>] <level>
#     [AT <step>]
#     [BECAUSE <text>]
#     [INSTEAD <text>]
#     [FINAL]
# )
#   <scope>  GLOBAL, GROUP <name>, SUBSYSTEM <name> or PATHS <pattern>. Those of
#            arch_group() and add_subsystem(). A pattern is relative to the project,
#            and may end in *, which also matches /
#   <rule>   one of those at the top of this file, or CHECK <name> for one check of a
#            tool, which takes no number. The name is the one that the tool reports,
#            with cppcheck- before Cppcheck's. Checks that are about how the code is
#            organised are refused: arch_policy() has them
#   <level>  FAIL  can't be accepted, and stops the build if the compiler finds it
#            WARN  stops a commit, unless it is accepted with a reason
#            INFO  is only counted
#            OFF   isn't checked
#   <step>   BUILD, COMMIT or PUSH: from when on it is checked. check-quick, and so a
#            commit, leaves out what is at PUSH. Without AT, the Clang analyzer's
#            checks are at PUSH and all others at COMMIT. BUILD is only for what the
#            compiler finds, and SANITIZED_TESTS and MIN_COVERAGE only take PUSH
#
# A warning of the compiler at FAIL stops the build, and one at WARN AT BUILD is printed by
# it. When the build stops, `cmake/check quick` says which rule it is, why it matters and
# what to do instead, except for C++ in FULL_SOURCE_DIRS, which takes `cmake/check full`.
# Both hold for the sources in SOURCE_DIRS and FULL_SOURCE_DIRS of add_static_analysis(),
# in the top-level project, with GCC or Clang. The compiler decides by source file, so a
# header stops the build if a source that includes it has the warning at FAIL, and that
# goes for a dependency's header too, if it isn't a SYSTEM one.
#
# The findings that the policy holds for say why it matters with the text of BECAUSE, and
# what to do with that of INSTEAD, where the policy has them.
#
# The two rules with a number can have two with a level each, such as 512 WARN
# 1024 FAIL for MAX_STACK_BYTES, and 80 WARN 60 FAIL for MIN_COVERAGE.
#
# MAX_STACK_BYTES is for the stack of one function, not of the program, as calls add up, and
# without end where there is recursion, which RECURSION reports. The size depends on the
# optimization, and sanitizers make it larger. The build stops at the number for FAIL. The
# checks compile C++ as the build does, and C with GCC at -O1, for its analyzer, so a size
# there can differ a little from the one in the build.
#
# The narrowest scope that has the rule wins. Of two groups, the stricter one does, and
# of two patterns, the longer one. In the same scope, CHECK wins over the rule that the
# check belongs to. A policy that is looser than what holds without it needs BECAUSE,
# and where a wider one is FINAL, nothing narrower may be looser than what applies there.
# That goes for a CHECK and the rule of the check as well. Looser is a lower level, a
# weaker number, or a later step for some check, also one that comes from leaving AT out.
function(behaviour_policy SCOPE)
    if(NOT PROJECT_IS_TOP_LEVEL)
        return()
    endif()
    cmake_parse_arguments(PARSE_ARGV 1 ARG "FINAL" "AT;BECAUSE;INSTEAD" "")
    _policies_read_scope(behaviour WHERE NAME REST "${SCOPE}" ${ARG_UNPARSED_ARGUMENTS})
    list(POP_FRONT REST RULE_NAME)
    set(SUBJECT "${RULE_NAME}")
    set(CALL "behaviour_policy(${WHERE} ${RULE_NAME})")
    if("${RULE_NAME}" STREQUAL "CHECK")
        list(LENGTH REST COUNT)
        if(COUNT LESS 2)
            message(FATAL_ERROR "behaviour_policy(${WHERE} CHECK): CHECK needs the name of a check and a level")
        endif()
        list(POP_FRONT REST CHECK_NAME)
        set(CALL "behaviour_policy(${WHERE} CHECK ${CHECK_NAME})")
        include("${CMAKE_CURRENT_FUNCTION_LIST_DIR}/behaviour/behaviourChecks.cmake")
        behaviour_normalise_check(CHECK_NAME "" "${CHECK_NAME}")
        behaviour_find_rule(PLACE "${CHECK_NAME}")
        if("${PLACE}" MATCHES "^ARCHITECTURE;(.+)$")
            message(FATAL_ERROR "${CALL}: that is about how the code is organised. Use ${CMAKE_MATCH_1} in arch_policy()")
        endif()
        set(SUBJECT "CHECK_${CHECK_NAME}")
    else()
        _policies_check_rule(behaviour "${CALL}" "${RULE_NAME}")
        if("${RULE_NAME}" IN_LIST _BEHAVIOUR_GLOBAL_RULES AND NOT "${SCOPE}" STREQUAL "GLOBAL")
            message(FATAL_ERROR "${CALL}: ${RULE_NAME} can only be GLOBAL")
        endif()
    endif()

    _policies_check_values("${CALL}")
    set(AT "${ARG_AT}")
    if(NOT "${AT}" STREQUAL "" AND NOT "${AT}" MATCHES "^(BUILD|COMMIT|PUSH)$")
        message(FATAL_ERROR "${CALL}: there is no step ${AT}. There are: BUILD, COMMIT and PUSH")
    elseif(NOT "${AT}" STREQUAL "" AND NOT "${AT}" STREQUAL "PUSH"
           AND "${RULE_NAME}" IN_LIST _BEHAVIOUR_PUSH_RULES)
        message(FATAL_ERROR "${CALL}: ${RULE_NAME} can only be AT PUSH")
    elseif("${AT}" STREQUAL "BUILD")
        # The build only has the compiler's warnings, and not GCC's analyzer.
        include("${CMAKE_CURRENT_FUNCTION_LIST_DIR}/behaviour/behaviourChecks.cmake")
        if("${RULE_NAME}" STREQUAL "CHECK")
            set(WARNINGS "${CHECK_NAME}")
            set(PROBLEM "${CHECK_NAME} isn't a compiler warning")
        else()
            set(WARNINGS ${_BEHAVIOUR_CHECKS_${RULE_NAME}})
            set(PROBLEM "no compiler warning belongs to ${RULE_NAME}")
        endif()
        list(FILTER WARNINGS INCLUDE REGEX "^-W")
        list(FILTER WARNINGS EXCLUDE REGEX "^-Wanalyzer-")
        if("${WARNINGS}" STREQUAL "")
            message(FATAL_ERROR "${CALL}: AT BUILD is only for what the compiler finds, and ${PROBLEM}")
        endif()
    endif()
    _policies_read_level(behaviour LEVEL REST "${CALL}" ${REST})
    _behaviour_read_numbers(NEW "${CALL}" "${SUBJECT}" ${LEVEL} ${REST})
    _policies_add(behaviour "${SCOPE}" "${NAME}" "${SUBJECT}" "${CALL}")
    if("${RULE_NAME}" STREQUAL "CHECK")
        set_property(GLOBAL APPEND PROPERTY _BEHAVIOUR_CHECK_NAMES "${CHECK_NAME}")
    endif()
endfunction()

# ---- What holds where --------------------------------------------------------

# Sets OUT_VAR to whether POLICY is looser than OTHER, two policies for SUBJECT.
function(_behaviour_is_looser OUT_VAR SUBJECT POLICY OTHER)
    if("${SUBJECT}" STREQUAL "MIN_COVERAGE")
        # Its numbers are the fewest that will do. Turned round, they are the most that
        # may be left uncovered, as _arch_is_looser() takes a number to be.
        foreach(NAME ${POLICY} ${OTHER})
            foreach(KEY LIMIT HARD_LIMIT)
                if(NOT "${${NAME}_${KEY}}" STREQUAL "")
                    math(EXPR ${NAME}_${KEY} "100 - ${${NAME}_${KEY}}")
                endif()
            endforeach()
        endforeach()
    endif()
    _arch_is_looser(IS_LOOSER ${POLICY} ${OTHER})
    set(${OUT_VAR} ${IS_LOOSER} PARENT_SCOPE)
endfunction()

# Sets OUT_VAR to the step from which CHECK runs at LEVEL, where AT is what the policy that
# holds for it says, if anything. Only the compiler has its warnings in the build, where
# those at FAIL are without AT too. The Clang analyzer is slow, so it is left for the push.
function(_behaviour_find_step OUT_VAR AT CHECK LEVEL)
    set(IS_COMPILER FALSE)
    if("${CHECK}" MATCHES "^-W" AND NOT "${CHECK}" MATCHES "^-Wanalyzer-")
        set(IS_COMPILER TRUE)
    endif()
    set(STEP "${AT}")
    if("${STEP}" STREQUAL "")
        set(STEP COMMIT)
        if("${CHECK}" MATCHES "^clang-analyzer-")
            set(STEP PUSH)
        elseif(IS_COMPILER AND "${LEVEL}" STREQUAL "FAIL")
            set(STEP BUILD)
        endif()
    elseif("${STEP}" STREQUAL "BUILD" AND NOT IS_COMPILER)
        set(STEP COMMIT)
    endif()
    set(${OUT_VAR} ${STEP} PARENT_SCOPE)
endfunction()

# Sets OUT_VAR to whether POLICY has a check of SUBJECT, a rule or CHECK_<name>, wait for a
# later step than OTHER does.
function(_behaviour_is_later OUT_VAR SUBJECT POLICY OTHER)
    set(${OUT_VAR} FALSE PARENT_SCOPE)
    if("${SUBJECT}" MATCHES "^CHECK_(.+)$")
        set(CHECKS "${CMAKE_MATCH_1}")
    else()
        include("${CMAKE_CURRENT_FUNCTION_LIST_DIR}/behaviour/behaviourChecks.cmake")
        set(NAMES ${_BEHAVIOUR_CHECKS_${SUBJECT}})
        list(TRANSFORM NAMES REPLACE "[|].*$" "")
        # Its checks are of three kinds, which have steps of their own, so one of each
        # will do.
        set(ANALYZER ${NAMES})
        list(FILTER ANALYZER INCLUDE REGEX "^clang-analyzer-")
        set(COMPILER ${NAMES})
        list(FILTER COMPILER INCLUDE REGEX "^-W")
        list(FILTER COMPILER EXCLUDE REGEX "^-Wanalyzer-")
        set(REST ${NAMES})
        if(ANALYZER OR COMPILER)
            list(REMOVE_ITEM REST ${ANALYZER} ${COMPILER})
        endif()
        set(CHECKS)
        foreach(KIND ANALYZER COMPILER REST)
            list(SUBLIST ${KIND} 0 1 FIRST)
            list(APPEND CHECKS ${FIRST})
        endforeach()
    endif()

    set(STEPS BUILD COMMIT PUSH)
    foreach(NAME ${POLICY} ${OTHER})
        set(${NAME}_STRICTEST "${${NAME}_LEVEL}")
        if("${${NAME}_HARD_LEVEL}" STREQUAL "FAIL")
            set(${NAME}_STRICTEST FAIL)
        endif()
    endforeach()
    foreach(CHECK_NAME IN LISTS CHECKS)
        foreach(NAME ${POLICY} ${OTHER})
            _behaviour_find_step(STEP "${${NAME}_AT}" "${CHECK_NAME}" "${${NAME}_STRICTEST}")
            list(FIND STEPS ${STEP} ${NAME}_STEP)
        endforeach()
        if(${POLICY}_STEP GREATER ${OTHER}_STEP)
            set(${OUT_VAR} TRUE PARENT_SCOPE)
            return()
        endif()
    endforeach()
endfunction()

# Sets OUT_VAR to whether POLICY is the looser of two policies for SUBJECT of which neither
# has a looser level or number: the one that checks later.
function(_behaviour_break_tie OUT_VAR SUBJECT POLICY OTHER)
    _behaviour_is_later(IS_LOOSER "${SUBJECT}" ${POLICY} ${OTHER})
    # Each can be sooner for some checks. Then it is the one with AT, which has them all at
    # the commit.
    _behaviour_is_later(IS_STRICTER "${SUBJECT}" ${OTHER} ${POLICY})
    if(IS_STRICTER AND NOT "${${POLICY}_AT}" STREQUAL "")
        set(IS_LOOSER FALSE)
    endif()
    set(${OUT_VAR} ${IS_LOOSER} PARENT_SCOPE)
endfunction()

# A later step is looser too, for SUBJECT, unless there is nothing to wait for.
function(_behaviour_find_delay OUT_LOOSER OUT_HOW SUBJECT POLICY OTHER)
    _behaviour_is_later(IS_LOOSER "${SUBJECT}" ${POLICY} ${OTHER})
    set(${OUT_LOOSER} ${IS_LOOSER} PARENT_SCOPE)
    set(${OUT_HOW} " (some checks would wait longer)" PARENT_SCOPE)
endfunction()

# The parts of a rule are its checks: CHECK_<name>. A policy for one sets its level and
# step.
macro(_behaviour_hold_part HOLDS NEW)
    set(${HOLDS}_LEVEL "${${NEW}_LEVEL}")
    set(${HOLDS}_HARD_LEVEL "")
    set(${HOLDS}_HARD_LIMIT "")
    set(${HOLDS}_AT "${${NEW}_AT}")
endmacro()

# A check has no number of its own, so it keeps that of its rule.
macro(_behaviour_fill_part NEW WIDE)
    set(${NEW}_LIMIT "${${WIDE}_LIMIT}")
    set(${NEW}_HARD_LEVEL "")
    set(${NEW}_HARD_LIMIT "")
endmacro()

# The report calls these too.
macro(_behaviour_read_owners)
    _policies_read_owners()
endmacro()

function(_behaviour_find_groups OUT_VAR SUBSYSTEM)
    _policies_find_groups(FOUND "${SUBSYSTEM}")
    set(${OUT_VAR} "${FOUND}" PARENT_SCOPE)
endfunction()

function(_behaviour_find_place OUT_OWNER OUT_PATTERNS PATH)
    _policies_find_place(behaviour OWNER PATTERNS "${PATH}")
    set(${OUT_OWNER} "${OWNER}" PARENT_SCOPE)
    set(${OUT_PATTERNS} "${PATTERNS}" PARENT_SCOPE)
endfunction()

# Sets <PREFIX>_LEVEL, _LIMIT, _HARD_LEVEL, _HARD_LIMIT, _WHY, _INSTEAD and _AT to what
# holds for CHECK, which belongs to the rule RULE_NAME, at a place of the subsystem OWNER
# that PATTERNS cover, and <PREFIX>_WHERE to the scope of the rule's policy that holds
# there, such as SUBSYSTEM wire, or to nothing if no policy is for it. All but PREFIX can
# be empty.
function(_behaviour_find_level_at PREFIX RULE_NAME CHECK OWNER PATTERNS)
    set(PART "")
    if(NOT "${CHECK}" STREQUAL "")
        set(PART "CHECK_${CHECK}")
    endif()
    _policies_find_level_at(behaviour IS "${RULE_NAME}" "${PART}" "${OWNER}" "${PATTERNS}")
    foreach(KEY IN LISTS _BEHAVIOUR_KEYS ITEMS WHY INSTEAD WHERE)
        set(${PREFIX}_${KEY} "${IS_${KEY}}" PARENT_SCOPE)
    endforeach()
endfunction()

# The same as _behaviour_find_level_at(), at PATH, which is relative to the project, or
# whole.
function(_behaviour_find_level PREFIX RULE_NAME CHECK PATH)
    _behaviour_read_owners()
    _behaviour_find_place(OWNER PATTERNS "${PATH}")
    _behaviour_find_level_at(IS "${RULE_NAME}" "${CHECK}" "${OWNER}" "${PATTERNS}")
    foreach(KEY IN LISTS _BEHAVIOUR_KEYS ITEMS WHY INSTEAD)
        set(${PREFIX}_${KEY} "${IS_${KEY}}" PARENT_SCOPE)
    endforeach()
endfunction()

# ---- In the build ------------------------------------------------------------

# Sets OUT_VAR to the compiler warnings that the rules and the CHECKs name, without those
# of GCC's analyzer. Call it with behaviourChecks.cmake included.
function(_behaviour_list_warnings OUT_VAR)
    set(WARNINGS ${_BEHAVIOUR_PATTERN_WARNINGS})
    foreach(RULE_NAME IN LISTS _BEHAVIOUR_RULES)
        list(APPEND WARNINGS ${_BEHAVIOUR_CHECKS_${RULE_NAME}})
    endforeach()
    get_property(NAMES GLOBAL PROPERTY _BEHAVIOUR_CHECK_NAMES)
    list(APPEND WARNINGS ${NAMES})
    list(FILTER WARNINGS INCLUDE REGEX "^-W[^*]+$")
    list(FILTER WARNINGS EXCLUDE REGEX "^-Wanalyzer-")
    list(REMOVE_DUPLICATES WARNINGS)
    set(${OUT_VAR} "${WARNINGS}" PARENT_SCOPE)
endfunction()

# Sets OUT_VAR to the sources in DIRS that the targets in DIR and below compile, each as
# <target>|<file>, and once for each directory of targets. Those of submodules and in the
# build directory are someone else's.
function(_behaviour_find_sources OUT_VAR DIR DIRS)
    set(FOUND)
    set(SEEN)
    get_property(TARGETS DIRECTORY "${DIR}" PROPERTY BUILDSYSTEM_TARGETS)
    foreach(TARGET IN LISTS TARGETS)
        get_target_property(TYPE ${TARGET} TYPE)
        get_target_property(SOURCES ${TARGET} SOURCES)
        if(NOT "${TYPE}" MATCHES "^((STATIC|SHARED|MODULE|OBJECT)_LIBRARY|EXECUTABLE)$" OR NOT SOURCES)
            continue()
        endif()
        foreach(FILE IN LISTS SOURCES)
            # Those that the checks look at. A generator expression doesn't end like this.
            if(NOT "${FILE}" MATCHES "[.](c|cc|cpp|cxx)$")
                continue()
            endif()
            cmake_path(ABSOLUTE_PATH FILE BASE_DIRECTORY "${DIR}" NORMALIZE)
            set(IS_OURS FALSE)
            foreach(SOURCE_DIR IN LISTS DIRS)
                cmake_path(IS_PREFIX SOURCE_DIR "${FILE}" NORMALIZE IS_INSIDE)
                if(IS_INSIDE)
                    set(IS_OURS TRUE)
                endif()
            endforeach()
            cmake_path(IS_PREFIX CMAKE_BINARY_DIR "${FILE}" NORMALIZE IS_BUILT)
            if(IS_BUILT AND NOT "${CMAKE_BINARY_DIR}" STREQUAL "${CMAKE_SOURCE_DIR}")
                set(IS_OURS FALSE)
            endif()
            cmake_path(GET FILE PARENT_PATH PARENT)
            cmake_path(IS_PREFIX CMAKE_SOURCE_DIR "${PARENT}" NORMALIZE IS_INSIDE)
            while(IS_OURS AND IS_INSIDE AND NOT "${PARENT}" STREQUAL "${CMAKE_SOURCE_DIR}")
                if(EXISTS "${PARENT}/.git")
                    set(IS_OURS FALSE)
                endif()
                cmake_path(GET PARENT PARENT_PATH PARENT)
            endwhile()
            if(IS_OURS AND NOT "${FILE}" IN_LIST SEEN)
                list(APPEND SEEN "${FILE}")
                list(APPEND FOUND "${TARGET}|${FILE}")
            endif()
        endforeach()
    endforeach()
    get_property(SUBDIRS DIRECTORY "${DIR}" PROPERTY SUBDIRECTORIES)
    foreach(SUBDIR IN LISTS SUBDIRS)
        _behaviour_find_sources(BELOW "${SUBDIR}" "${DIRS}")
        list(APPEND FOUND ${BELOW})
    endforeach()
    set(${OUT_VAR} "${FOUND}" PARENT_SCOPE)
endfunction()

# Sets OUT_VAR to whether the compiler of LANGUAGE knows the warning. The answer is kept in
# the cache.
function(_behaviour_has_warning OUT_VAR LANGUAGE WARNING)
    string(MAKE_C_IDENTIFIER "_BEHAVIOUR_${LANGUAGE}_HAS${WARNING}" RESULT)
    set(CMAKE_REQUIRED_QUIET TRUE)
    if("${CMAKE_${LANGUAGE}_COMPILER_ID}" MATCHES "Clang$")
        # Without this, Clang only warns about one that it doesn't know.
        set(CMAKE_REQUIRED_FLAGS -Werror=unknown-warning-option)
    endif()
    check_compiler_flag(${LANGUAGE} "${WARNING}" ${RESULT})
    set(${OUT_VAR} "${${RESULT}}" PARENT_SCOPE)
endfunction()

# Sets OUT_FLAGS to the options for a source in LANGUAGE, at a place of the subsystem OWNER
# that PATTERNS cover, and OUT_ERRORS to the names of the warnings that they make errors.
# WARNINGS are those to look at.
function(_behaviour_find_build_flags OUT_FLAGS OUT_ERRORS LANGUAGE WARNINGS OWNER PATTERNS)
    set(FLAGS)
    set(ERRORS)
    set(LAST_FLAGS)
    get_property(NAMES GLOBAL PROPERTY _BEHAVIOUR_CHECK_NAMES)
    foreach(WARNING IN LISTS WARNINGS)
        behaviour_find_rule(RULE_NAME "${WARNING}")
        if("${RULE_NAME}" MATCHES "^(STYLE$|ARCHITECTURE)")
            set(RULE_NAME "")
        endif()
        _behaviour_find_level_at(IS "${RULE_NAME}" "${WARNING}" "${OWNER}" "${PATTERNS}")
        set(LEVEL "${IS_LEVEL}")
        set(LIMIT "${IS_LIMIT}")
        if("${IS_HARD_LEVEL}" STREQUAL "FAIL")
            set(LEVEL FAIL)
            set(LIMIT "${IS_HARD_LIMIT}")
        endif()
        _behaviour_find_step(STEP "${IS_AT}" "${WARNING}" "${LEVEL}")
        string(REGEX REPLACE "^-W" "" NAME "${WARNING}")
        if(NOT "${STEP}" STREQUAL "BUILD" OR NOT "${LEVEL}" MATCHES "^(FAIL|WARN)$")
            # Another warning of the rule can turn this one on as part of its group.
            if(NOT "${RULE_NAME}" STREQUAL "" AND "${WARNING}" IN_LIST NAMES)
                _behaviour_find_level_at(RULE "${RULE_NAME}" "" "${OWNER}" "${PATTERNS}")
                if("${RULE_LEVEL}" STREQUAL "FAIL" AND "${LEVEL}" STREQUAL "OFF")
                    list(APPEND LAST_FLAGS "-Wno-${NAME}")
                elseif("${RULE_LEVEL}" STREQUAL "FAIL")
                    list(APPEND LAST_FLAGS "-Wno-error=${NAME}")
                endif()
            endif()
            continue()
        endif()

        set(OPTION "${WARNING}")
        set(PROBE "${WARNING}")
        set(ERROR "-Werror=${NAME}")
        if("${NAME}" STREQUAL "frame-larger-than")
            # A CHECK has no number if its rule is off.
            if("${LIMIT}" STREQUAL "")
                continue()
            endif()
            set(OPTION "${WARNING}=${LIMIT}")
            set(PROBE "${WARNING}=1024")
            if("${CMAKE_${LANGUAGE}_COMPILER_ID}" STREQUAL "GNU")
                set(ERROR "-Werror=${NAME}=${LIMIT}")
            endif()
        endif()
        _behaviour_has_warning(IS_KNOWN ${LANGUAGE} "${PROBE}")
        if(NOT IS_KNOWN)
            continue()
        endif()
        list(APPEND FLAGS "${OPTION}")
        if("${LEVEL}" STREQUAL "FAIL")
            list(APPEND FLAGS "${ERROR}")
            list(APPEND ERRORS "${NAME}")
        endif()
    endforeach()
    # These only have something to undo if there are errors.
    if(ERRORS)
        list(APPEND FLAGS ${LAST_FLAGS})
    endif()
    set(${OUT_FLAGS} "${FLAGS}" PARENT_SCOPE)
    set(${OUT_ERRORS} "${ERRORS}" PARENT_SCOPE)
endfunction()

# Has the build stop at what the compiler finds for a rule at FAIL, and print what is at
# WARN AT BUILD. Each source gets the warnings that hold at its place, as the compiler only
# sees a header through the sources that include it. Which warnings are errors in which
# source is written to the file that the checks read, to have them as warnings again.
function(_behaviour_add_build_flags)
    _behaviour_get(BUILD_FILE BUILD_FILE)
    _behaviour_get(DIRS SOURCE_DIRS)
    if("${BUILD_FILE}" STREQUAL "")
        return()
    endif()
    include("${CMAKE_CURRENT_FUNCTION_LIST_DIR}/behaviour/behaviourChecks.cmake")
    include(CheckCompilerFlag)

    # GCC's analyzer doesn't run in the build.
    _behaviour_list_warnings(WARNINGS)

    _behaviour_read_owners()
    _behaviour_find_sources(SOURCES "${CMAKE_SOURCE_DIR}" "${DIRS}")
    set(TEXT "")
    foreach(ENTRY IN LISTS SOURCES)
        string(REGEX MATCH "^([^|]+)[|](.+)$" IGNORED "${ENTRY}")
        set(TARGET "${CMAKE_MATCH_1}")
        set(FILE "${CMAKE_MATCH_2}")
        get_source_file_property(LANGUAGE "${FILE}" TARGET_DIRECTORY ${TARGET} LANGUAGE)
        if(NOT LANGUAGE)
            set(LANGUAGE CXX)
            if("${FILE}" MATCHES "[.]c$")
                set(LANGUAGE C)
            endif()
        endif()
        # MSVC has other names for its warnings.
        if(NOT "${LANGUAGE}" MATCHES "^(C|CXX)$"
           OR NOT "${CMAKE_${LANGUAGE}_COMPILER_ID}" MATCHES "^(GNU|Clang|AppleClang)$"
           OR "${CMAKE_${LANGUAGE}_COMPILER_FRONTEND_VARIANT}" STREQUAL "MSVC")
            continue()
        endif()
        _behaviour_find_place(OWNER PATTERNS "${FILE}")
        string(SHA1 KEY "${LANGUAGE}|${OWNER}|${PATTERNS}")
        if(NOT DEFINED "FLAGS_${KEY}")
            _behaviour_find_build_flags("FLAGS_${KEY}" "ERRORS_${KEY}" ${LANGUAGE}
                "${WARNINGS}" "${OWNER}" "${PATTERNS}")
        endif()
        if(NOT "${FLAGS_${KEY}}" STREQUAL "")
            set_property(SOURCE "${FILE}" TARGET_DIRECTORY ${TARGET} APPEND PROPERTY
                COMPILE_OPTIONS ${FLAGS_${KEY}})
        endif()
        if(NOT "${ERRORS_${KEY}}" STREQUAL "")
            string(SHA1 HASH "${FILE}")
            string(APPEND TEXT "set(BUILD_ERRORS_${HASH} \"${ERRORS_${KEY}}\")\n")
        endif()
    endforeach()
    file(WRITE "${BUILD_FILE}" "${TEXT}")
endfunction()

# ---- Which checks to run -----------------------------------------------------

# These need behaviourChecks.cmake, which the functions that call them include.

# Sets OUT_VAR to the places that the map has CHECK in: more than one if it depends on
# what a finding says, and ARCHITECTURE for those of arch_policy().
function(_behaviour_find_places OUT_VAR CHECK)
    behaviour_find_rule(FOUND "${CHECK}")
    if("${FOUND}" MATCHES "^ARCHITECTURE;")
        set(${OUT_VAR} ARCHITECTURE PARENT_SCOPE)
        return()
    endif()
    foreach(ENTRY IN LISTS _BEHAVIOUR_CHECK_MESSAGES)
        string(REGEX MATCH "^([^|]+)[|]([^|]+)[|]" IGNORED "${ENTRY}")
        if("${CMAKE_MATCH_2}" STREQUAL "${CHECK}")
            list(APPEND FOUND ${CMAKE_MATCH_1})
        endif()
    endforeach()
    list(REMOVE_DUPLICATES FOUND)
    set(${OUT_VAR} "${FOUND}" PARENT_SCOPE)
endfunction()

# Sets OUT_VAR to whether CHECK, as one of the rule RULE_NAME, is above OFF in any scope.
# Without CHECK, whether the rule is. With BEFORE_PUSH after them, only the scopes count
# where it doesn't wait for the push.
function(_behaviour_is_wanted OUT_VAR RULE_NAME CHECK)
    set(${OUT_VAR} FALSE PARENT_SCOPE)
    get_property(PLACES GLOBAL PROPERTY _BEHAVIOUR_PLACES)
    list(PREPEND PLACES "GLOBAL|")
    list(REMOVE_DUPLICATES PLACES)
    foreach(PLACE IN LISTS PLACES)
        string(REPLACE "|" "_" KEY "${PLACE}")
        set(NUMBER "")
        if(NOT "${CHECK}" STREQUAL "")
            _behaviour_get(NUMBER "SET_${KEY}_CHECK_${CHECK}")
        endif()
        if("${NUMBER}" STREQUAL "")
            _behaviour_get(NUMBER "SET_${KEY}_${RULE_NAME}")
        endif()
        set(LEVEL "")
        if(NOT "${NUMBER}" STREQUAL "")
            _behaviour_get(LEVEL "POLICY_${NUMBER}_LEVEL")
        elseif("${PLACE}" STREQUAL "GLOBAL|")
            _behaviour_get(LEVEL "PRESET_${RULE_NAME}")
        endif()
        if("${LEVEL}" STREQUAL "" OR "${LEVEL}" STREQUAL "OFF")
            continue()
        endif()
        if("${ARGN}" STREQUAL "BEFORE_PUSH")
            set(AT "")
            if(NOT "${NUMBER}" STREQUAL "")
                _behaviour_get(AT "POLICY_${NUMBER}_AT")
            endif()
            _behaviour_find_step(STEP "${AT}" "${CHECK}" "${LEVEL}")
            if("${STEP}" STREQUAL "PUSH")
                continue()
            endif()
        endif()
        set(${OUT_VAR} TRUE PARENT_SCOPE)
        return()
    endforeach()
endfunction()

# Sets OUT_VAR to whether the tool has to run CHECK. BEFORE_PUSH after it is as for
# _behaviour_is_wanted().
function(_behaviour_is_run OUT_VAR CHECK)
    set(${OUT_VAR} FALSE PARENT_SCOPE)
    _behaviour_find_places(PLACES "${CHECK}")
    # No policy is for STYLE, so only a CHECK turns one of those on.
    list(REMOVE_ITEM PLACES ARCHITECTURE)
    foreach(PLACE IN LISTS PLACES)
        _behaviour_is_wanted(IS_WANTED ${PLACE} "${CHECK}" ${ARGN})
        if(IS_WANTED)
            set(${OUT_VAR} TRUE PARENT_SCOPE)
            return()
        endif()
    endforeach()
endfunction()

# Sets OUT_VAR to whether Flawfinder has to run. BEFORE_PUSH after it is as for
# _behaviour_is_wanted().
function(_behaviour_wants_flawfinder OUT_VAR)
    include("${CMAKE_CURRENT_FUNCTION_LIST_DIR}/behaviour/behaviourChecks.cmake")
    _behaviour_is_wanted(IS_WANTED UNSAFE_CALL "" ${ARGN})
    get_property(NAMES GLOBAL PROPERTY _BEHAVIOUR_CHECK_NAMES)
    foreach(NAME IN LISTS NAMES)
        if("${NAME}" MATCHES "^flawfinder-")
            _behaviour_is_run(IS_RUN "${NAME}" ${ARGN})
            if(IS_RUN)
                set(IS_WANTED TRUE)
            endif()
        endif()
    endforeach()
    set(${OUT_VAR} ${IS_WANTED} PARENT_SCOPE)
endfunction()

# Sets OUT_VAR to the options that have the compiler of LANGUAGE look for what is above OFF
# in some scope, for the checks. The report gives each warning its level, or leaves it out.
# -Wframe-larger-than takes one number, so it gets the lowest of MAX_STACK_BYTES. Without a
# compiler for the language, there are none.
function(_behaviour_find_check_warnings OUT_VAR LANGUAGE)
    set(${OUT_VAR} "" PARENT_SCOPE)
    get_property(LANGUAGES GLOBAL PROPERTY ENABLED_LANGUAGES)
    if(NOT "${LANGUAGE}" IN_LIST LANGUAGES)
        return()
    endif()
    include("${CMAKE_CURRENT_FUNCTION_LIST_DIR}/behaviour/behaviourChecks.cmake")
    include(CheckCompilerFlag)

    _behaviour_get(LOWEST PRESET_LIMIT_MAX_STACK_BYTES)
    _behaviour_get(COUNT COUNT)
    if(COUNT)
        foreach(NUMBER RANGE 1 ${COUNT})
            _behaviour_get(SUBJECT "POLICY_${NUMBER}_SUBJECT")
            _behaviour_get(LIMIT "POLICY_${NUMBER}_LIMIT")
            if("${SUBJECT}" STREQUAL "MAX_STACK_BYTES" AND NOT "${LIMIT}" STREQUAL ""
               AND ("${LOWEST}" STREQUAL "" OR LIMIT LESS LOWEST))
                set(LOWEST "${LIMIT}")
            endif()
        endforeach()
    endif()

    _behaviour_list_warnings(WARNINGS)
    set(FOUND)
    foreach(WARNING IN LISTS WARNINGS)
        _behaviour_is_run(IS_RUN "${WARNING}")
        if(NOT IS_RUN)
            continue()
        endif()
        set(OPTION "${WARNING}")
        set(PROBE "${WARNING}")
        if("${WARNING}" STREQUAL "-Wframe-larger-than")
            # A CHECK has no number if no scope gives its rule one.
            if("${LOWEST}" STREQUAL "")
                continue()
            endif()
            set(OPTION "${WARNING}=${LOWEST}")
            set(PROBE "${WARNING}=1024")
        endif()
        _behaviour_has_warning(IS_KNOWN ${LANGUAGE} "${PROBE}")
        if(IS_KNOWN)
            list(APPEND FOUND "${OPTION}")
        endif()
    endforeach()
    set(${OUT_VAR} "${FOUND}" PARENT_SCOPE)
endfunction()

# Finds what the tools have to run, for add_static_analysis(). Sets
#   <PREFIX>_TIDY          the checks of clang-tidy to run
#   <PREFIX>_TIDY_QUICK    those of them that don't wait for the push
#   <PREFIX>_ANALYZER      whether GCC's analyzer is to run
#   <PREFIX>_ANALYZER_OFF  the options that turn off those of its warnings that aren't
#                          wanted
#   <PREFIX>_CPPCHECK_OFF  the checks of Cppcheck that aren't wanted
#   <PREFIX>_CPPCHECK_IN_QUICK
#                          whether any of its checks doesn't wait for the push
#   <PREFIX>_C_WARNINGS    the options that have the compiler look for what is wanted
#   <PREFIX>_CXX_WARNINGS  the same for C++
# and has what the report needs to know written to the file SETTINGS. GCC is the C compiler
# if it is GCC, and else empty. Which checks there are, the tools say themselves.
function(_behaviour_find_tool_checks PREFIX TIDY CPPCHECK GCC SETTINGS)
    include("${CMAKE_CURRENT_FUNCTION_LIST_DIR}/behaviour/behaviourChecks.cmake")

    execute_process(COMMAND "${TIDY}" "--config={}" --list-checks "--checks=*"
        OUTPUT_VARIABLE OUTPUT COMMAND_ERROR_IS_FATAL ANY)
    string(REGEX MATCHALL "\n +[^ \n]+" NAMES "${OUTPUT}")
    list(TRANSFORM NAMES STRIP)
    set(TIDY_CHECKS)
    set(TIDY_QUICK_CHECKS)
    foreach(NAME IN LISTS NAMES)
        _behaviour_is_run(IS_RUN "${NAME}")
        if(IS_RUN)
            list(APPEND TIDY_CHECKS "${NAME}")
            _behaviour_is_run(IS_RUN "${NAME}" BEFORE_PUSH)
            if(IS_RUN)
                list(APPEND TIDY_QUICK_CHECKS "${NAME}")
            endif()
        endif()
    endforeach()

    set(ANALYZER FALSE)
    set(ANALYZER_OFF)
    if(NOT "${GCC}" STREQUAL "")
        execute_process(COMMAND "${GCC}" -Q --help=warnings
            OUTPUT_VARIABLE OUTPUT COMMAND_ERROR_IS_FATAL ANY)
        string(REGEX MATCHALL "-Wanalyzer-[a-z0-9-]+" NAMES "${OUTPUT}")
        list(REMOVE_DUPLICATES NAMES)
        foreach(NAME IN LISTS NAMES)
            _behaviour_is_run(IS_RUN "${NAME}")
            if(IS_RUN)
                set(ANALYZER TRUE)
            else()
                string(REPLACE "-Wanalyzer-" "-Wno-analyzer-" NAME "${NAME}")
                list(APPEND ANALYZER_OFF "${NAME}")
            endif()
        endforeach()
    endif()

    execute_process(COMMAND "${CPPCHECK}" --errorlist
        OUTPUT_VARIABLE OUTPUT COMMAND_ERROR_IS_FATAL ANY)
    string(REGEX MATCHALL "<error id=\"[^\"]+\" severity=\"[a-z]+\"" NAMES "${OUTPUT}")
    # What says that the code can't be checked is always an error, and information isn't
    # asked for anyway.
    list(FILTER NAMES EXCLUDE REGEX
        "id=\"(syntaxError|preprocessorErrorDirective)\"|severity=\"information\"")
    list(TRANSFORM NAMES REPLACE "^<error id=\"([^\"]+)\".*$" "\\1")
    list(REMOVE_DUPLICATES NAMES)
    set(CPPCHECK_OFF)
    set(CPPCHECK_IN_QUICK FALSE)
    foreach(NAME IN LISTS NAMES)
        _behaviour_is_run(IS_RUN "cppcheck-${NAME}")
        if(NOT IS_RUN)
            list(APPEND CPPCHECK_OFF "${NAME}")
        elseif(NOT CPPCHECK_IN_QUICK)
            _behaviour_is_run(CPPCHECK_IN_QUICK "cppcheck-${NAME}" BEFORE_PUSH)
        endif()
    endforeach()

    # Not all of the subsystems may be there yet, so it is written later.
    _behaviour_set(SETTINGS_FILE "${SETTINGS}")

    foreach(LANGUAGE C CXX)
        _behaviour_find_check_warnings(WARNINGS ${LANGUAGE})
        set(${PREFIX}_${LANGUAGE}_WARNINGS "${WARNINGS}" PARENT_SCOPE)
    endforeach()
    set(${PREFIX}_TIDY "${TIDY_CHECKS}" PARENT_SCOPE)
    set(${PREFIX}_TIDY_QUICK "${TIDY_QUICK_CHECKS}" PARENT_SCOPE)
    set(${PREFIX}_ANALYZER ${ANALYZER} PARENT_SCOPE)
    set(${PREFIX}_ANALYZER_OFF "${ANALYZER_OFF}" PARENT_SCOPE)
    set(${PREFIX}_CPPCHECK_OFF "${CPPCHECK_OFF}" PARENT_SCOPE)
    set(${PREFIX}_CPPCHECK_IN_QUICK ${CPPCHECK_IN_QUICK} PARENT_SCOPE)
endfunction()

# ---- What the report needs ---------------------------------------------------

# Writes what _behaviour_find_level() reads to the file that the report includes. The
# report runs as `cmake -P`, which knows nothing of the project, so the subsystems and
# groups are written out as well.
function(_behaviour_write_settings)
    _behaviour_get(SETTINGS SETTINGS_FILE)
    if("${SETTINGS}" STREQUAL "")
        return()
    endif()

    set(PROPERTIES _BEHAVIOUR_PATTERNS _ARCH_SUBSYSTEMS _ARCH_GROUPS _BEHAVIOUR_COUNT
        _COVERAGE_SUMMARY _COVERAGE_PROBLEM _COVERAGE_HOW)
    foreach(RULE_NAME IN LISTS _BEHAVIOUR_RULES)
        list(APPEND PROPERTIES _BEHAVIOUR_PRESET_${RULE_NAME} _BEHAVIOUR_PRESET_LIMIT_${RULE_NAME})
    endforeach()
    _behaviour_get(COUNT COUNT)
    if(COUNT)
        foreach(NUMBER RANGE 1 ${COUNT})
            foreach(KEY SCOPE NAME SUBJECT)
                _behaviour_get(${KEY} "POLICY_${NUMBER}_${KEY}")
            endforeach()
            list(APPEND PROPERTIES "_BEHAVIOUR_SET_${SCOPE}_${NAME}_${SUBJECT}")
            foreach(KEY IN LISTS _BEHAVIOUR_KEYS ITEMS SCOPE NAME SUBJECT BECAUSE INSTEAD)
                list(APPEND PROPERTIES "_BEHAVIOUR_POLICY_${NUMBER}_${KEY}")
            endforeach()
        endforeach()
    endif()
    get_property(SUBSYSTEMS GLOBAL PROPERTY _ARCH_SUBSYSTEMS)
    foreach(SUBSYSTEM IN LISTS SUBSYSTEMS)
        foreach(KEY ENFORCED PUBLIC_HEADERS SHARED_HEADERS SOURCES)
            list(APPEND PROPERTIES "_ARCH_${KEY}_${SUBSYSTEM}")
        endforeach()
    endforeach()

    set(TEXT "set(CMAKE_SOURCE_DIR [=====[${CMAKE_SOURCE_DIR}]=====])\n")
    string(APPEND TEXT "set(CMAKE_BINARY_DIR [=====[${CMAKE_BINARY_DIR}]=====])\n")
    foreach(PROPERTY IN LISTS PROPERTIES)
        get_property(VALUE GLOBAL PROPERTY "${PROPERTY}")
        if(NOT "${VALUE}" STREQUAL "")
            string(APPEND TEXT
                "set_property(GLOBAL PROPERTY [=====[${PROPERTY}]=====] [=====[${VALUE}]=====])\n")
        endif()
    endforeach()
    get_property(GROUPS GLOBAL PROPERTY _ARCH_GROUPS)
    foreach(GROUP IN LISTS GROUPS)
        get_property(NAMES GLOBAL PROPERTY "_ARCH_GROUP_${GROUP}_SUBSYSTEMS")
        if(NAMES)
            _arch_expand(MEMBERS ${NAMES})
            string(APPEND TEXT
                "set_property(GLOBAL PROPERTY _ARCH_GROUP_${GROUP}_SUBSYSTEMS [=====[${MEMBERS}]=====])\n")
        endif()
    endforeach()
    file(WRITE "${SETTINGS}" "${TEXT}")
endfunction()

# ---- Once the project has been read ------------------------------------------

# Sets OUT_VAR to what the policy with NUMBER is about, each as <rule>|CHECK_<name>, where
# "-" is for none: its rule, or its CHECK with each rule that the check belongs to, and
# for a rule also the checks of it that have a CHECK of their own elsewhere.
function(_behaviour_find_subjects OUT_VAR NUMBER)
    include("${CMAKE_CURRENT_FUNCTION_LIST_DIR}/behaviour/behaviourChecks.cmake")
    foreach(KEY SCOPE NAME SUBJECT)
        _behaviour_get(${KEY} "POLICY_${NUMBER}_${KEY}")
    endforeach()
    set(FOUND)
    if("${SUBJECT}" MATCHES "^CHECK_(.+)$")
        set(CHECK_NAME "${CMAKE_MATCH_1}")
        _behaviour_find_places(PLACES "${CHECK_NAME}")
        list(TRANSFORM PLACES REPLACE "^STYLE$" "-")
        foreach(PLACE IN LISTS PLACES)
            list(APPEND FOUND "${PLACE}|CHECK_${CHECK_NAME}")
        endforeach()
    else()
        list(APPEND FOUND "${SUBJECT}|-")
        get_property(CHECK_NAMES GLOBAL PROPERTY _BEHAVIOUR_CHECK_NAMES)
        list(REMOVE_DUPLICATES CHECK_NAMES)
        foreach(CHECK_NAME IN LISTS CHECK_NAMES)
            _behaviour_find_places(PLACES "${CHECK_NAME}")
            # Where the check has a CHECK of its own, the rule doesn't count for it.
            _behaviour_get(OWN "SET_${SCOPE}_${NAME}_CHECK_${CHECK_NAME}")
            if("${SUBJECT}" IN_LIST PLACES AND "${OWN}" STREQUAL "")
                list(APPEND FOUND "${SUBJECT}|CHECK_${CHECK_NAME}")
            endif()
        endforeach()
    endif()
    set(${OUT_VAR} "${FOUND}" PARENT_SCOPE)
endfunction()

# Checks what can only be checked once all of the project has been read: that the checks
# have been set up, that the groups and subsystems of the policies are there, and that
# those that are looser say why.
function(_behaviour_finish)
    if(NOT BEHAVIOUR_ENFORCE)
        return()
    endif()
    _policies_check_added(behaviour)
    _behaviour_write_settings()
    _behaviour_add_build_flags()
    _policies_check_all(behaviour)
endfunction()
