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

include("${CMAKE_CURRENT_LIST_DIR}/architecture/architectureCheck.cmake")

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
# For _behaviour_finish(), which runs in the top directory.
foreach(_BEHAVIOUR_NAME RULES NUMBER_RULES GLOBAL_RULES PUSH_RULES KEYS)
    set(_BEHAVIOUR_${_BEHAVIOUR_NAME} "${_BEHAVIOUR_${_BEHAVIOUR_NAME}}" CACHE INTERNAL "")
endforeach()

# ---- Declarations ------------------------------------------------------------

# The declarations are kept in global properties, as they come from any
# directory, in any order.
macro(_behaviour_get OUT_VAR KEY)
    get_property(${OUT_VAR} GLOBAL PROPERTY "_BEHAVIOUR_${KEY}")
endmacro()

function(_behaviour_set KEY VALUE)
    set_property(GLOBAL PROPERTY "_BEHAVIOUR_${KEY}" "${VALUE}")
endfunction()

# Has _behaviour_finish() run once the top-level project has been read.
function(_behaviour_start)
    _behaviour_get(HAS_STARTED STARTED)
    if(NOT HAS_STARTED)
        _behaviour_set(STARTED TRUE)
        cmake_language(DEFER DIRECTORY "${CMAKE_SOURCE_DIR}" CALL _behaviour_finish)
    endif()
endfunction()

# Stops if add_static_analysis() has been called, as it has chosen the checks by then.
function(_behaviour_check_order CALL)
    get_property(IS_ADDED GLOBAL PROPERTY _BEHAVIOUR_ANALYSIS_ADDED)
    if(IS_ADDED AND BEHAVIOUR_ENFORCE)
        message(FATAL_ERROR "${CALL} has to come before add_static_analysis()")
    endif()
endfunction()

# One line of a preset file, such as behaviour/presets/recommended_preset.cmake. It
# takes what a policy takes after GLOBAL.
function(behaviour_preset_rule RULE_NAME)
    if(NOT DEFINED _BEHAVIOUR_PRESET_RULES)
        message(FATAL_ERROR "behaviour_preset_rule(${RULE_NAME}): this is only for preset files. Use behaviour_policy() in policies")
    endif()
    list(JOIN ARGV "=" ENTRY)
    list(APPEND _BEHAVIOUR_PRESET_RULES "${ENTRY}")
    set(_BEHAVIOUR_PRESET_RULES "${_BEHAVIOUR_PRESET_RULES}" PARENT_SCOPE)
endfunction()

# Sets OUT_VAR to the rules of behaviour/presets/<NAME>_preset.cmake, each as
# <rule>=<level>, or <rule>=<number>=<level> for a rule with a number.
function(_behaviour_read_preset OUT_VAR NAME)
    set(_BEHAVIOUR_PRESET_RULES "")
    include("${CMAKE_CURRENT_FUNCTION_LIST_DIR}/behaviour/presets/${NAME}_preset.cmake")
    set(${OUT_VAR} "${_BEHAVIOUR_PRESET_RULES}" PARENT_SCOPE)
endfunction()

# behaviour_preset(<recommended|embedded>)
#
# Sets the levels that are listed in behaviour/presets/<name>_preset.cmake. embedded is
# recommended, and more for a program that runs on a microcontroller. A preset is wider
# than GLOBAL, so any policy for the same rule replaces it, with BECAUSE if it is looser.
function(behaviour_preset NAME)
    if(NOT PROJECT_IS_TOP_LEVEL)
        return()
    endif()
    _behaviour_get(EXISTING PRESET)
    set(DIR "${CMAKE_CURRENT_FUNCTION_LIST_DIR}/behaviour/presets")
    if(ARGC GREATER 1)
        message(FATAL_ERROR "behaviour_preset(${NAME}): unknown arguments: ${ARGN}")
    elseif(NOT "${NAME}" MATCHES "^[A-Za-z_]+$" OR NOT EXISTS "${DIR}/${NAME}_preset.cmake")
        file(GLOB KNOWN RELATIVE "${DIR}" "${DIR}/*_preset.cmake")
        list(TRANSFORM KNOWN REPLACE "_preset[.]cmake$" "")
        list(JOIN KNOWN " " KNOWN)
        message(FATAL_ERROR "behaviour_preset(${NAME}): there is no such preset. There are: ${KNOWN}")
    elseif(EXISTING)
        message(FATAL_ERROR "behaviour_preset(${NAME}): there already is behaviour_preset(${EXISTING})")
    endif()
    _behaviour_check_order("behaviour_preset(${NAME})")
    _behaviour_set(PRESET ${NAME})
    _behaviour_read_preset(ENTRIES ${NAME})
    foreach(ENTRY IN LISTS ENTRIES)
        string(REPLACE "=" ";" PARTS "${ENTRY}")
        list(POP_FRONT PARTS RULE_NAME)
        list(POP_BACK PARTS LEVEL)
        _behaviour_set("PRESET_${RULE_NAME}" ${LEVEL})
        _behaviour_set("PRESET_LIMIT_${RULE_NAME}" "${PARTS}")
    endforeach()
    _behaviour_start()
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
    set(REST ${ARG_UNPARSED_ARGUMENTS})

    set(NAME "")
    if("${SCOPE}" MATCHES "^(GROUP|SUBSYSTEM|PATHS)$")
        list(POP_FRONT REST NAME)
    elseif(NOT "${SCOPE}" STREQUAL "GLOBAL")
        message(FATAL_ERROR "behaviour_policy(${SCOPE}): the scope has to be GLOBAL, or GROUP, SUBSYSTEM or PATHS with a name")
    endif()
    set(WHERE "${SCOPE}")
    if(NOT "${NAME}" STREQUAL "")
        set(WHERE "${SCOPE} ${NAME}")
    endif()

    if("${SCOPE}" STREQUAL "PATHS")
        string(REGEX REPLACE "^([.]/)+" "" NAME "${NAME}")
        set(WHERE "PATHS ${NAME}")
        set(NEXT "")
        if(NOT "${REST}" STREQUAL "")
            list(GET REST 0 NEXT)
        endif()
        _arch_check_pattern("behaviour_policy(${WHERE})" "${NAME}" "${NEXT}")
    endif()

    if("${REST}" STREQUAL "")
        message(FATAL_ERROR "behaviour_policy(${WHERE}) needs a rule and a level")
    endif()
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
    elseif(NOT "${RULE_NAME}" IN_LIST _BEHAVIOUR_RULES)
        list(JOIN _BEHAVIOUR_RULES " " KNOWN)
        message(FATAL_ERROR "${CALL}: there is no such rule. There are: ${KNOWN}")
    elseif("${RULE_NAME}" IN_LIST _BEHAVIOUR_GLOBAL_RULES AND NOT "${SCOPE}" STREQUAL "GLOBAL")
        message(FATAL_ERROR "${CALL}: ${RULE_NAME} can only be GLOBAL")
    endif()

    foreach(KEY IN LISTS ARG_KEYWORDS_MISSING_VALUES)
        message(FATAL_ERROR "${CALL}: ${KEY} needs a value")
    endforeach()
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
    set(LEVEL "")
    # A list that only has OFF is false to if(), so compare the text.
    if(NOT "${REST}" STREQUAL "")
        list(POP_BACK REST LEVEL)
    endif()
    if(NOT "${LEVEL}" MATCHES "^(FAIL|WARN|INFO|OFF)$")
        message(FATAL_ERROR "${CALL} has to end in FAIL, WARN, INFO or OFF, before AT, BECAUSE, INSTEAD and FINAL")
    endif()
    _behaviour_read_numbers(NEW "${CALL}" "${SUBJECT}" ${LEVEL} ${REST})
    _behaviour_check_order("${CALL}")

    _behaviour_get(EXISTING "SET_${SCOPE}_${NAME}_${SUBJECT}")
    if(EXISTING)
        message(FATAL_ERROR "${CALL} has already been set")
    endif()
    _behaviour_get(NUMBER COUNT)
    if("${NUMBER}" STREQUAL "")
        set(NUMBER 0)
    endif()
    math(EXPR NUMBER "${NUMBER} + 1")
    _behaviour_set(COUNT ${NUMBER})
    _behaviour_set("SET_${SCOPE}_${NAME}_${SUBJECT}" ${NUMBER})
    if("${SCOPE}" STREQUAL "PATHS")
        set_property(GLOBAL APPEND PROPERTY _BEHAVIOUR_PATTERNS "${NAME}")
    endif()
    set_property(GLOBAL APPEND PROPERTY _BEHAVIOUR_PLACES "${SCOPE}|${NAME}")
    if("${RULE_NAME}" STREQUAL "CHECK")
        set_property(GLOBAL APPEND PROPERTY _BEHAVIOUR_CHECK_NAMES "${CHECK_NAME}")
    endif()
    foreach(KEY SCOPE NAME SUBJECT CALL)
        _behaviour_set("POLICY_${NUMBER}_${KEY}" "${${KEY}}")
    endforeach()
    foreach(KEY LEVEL LIMIT HARD_LEVEL HARD_LIMIT)
        _behaviour_set("POLICY_${NUMBER}_${KEY}" "${NEW_${KEY}}")
    endforeach()
    foreach(KEY AT BECAUSE INSTEAD FINAL)
        _behaviour_set("POLICY_${NUMBER}_${KEY}" "${ARG_${KEY}}")
    endforeach()
    _behaviour_start()
endfunction()

# ---- What holds where --------------------------------------------------------

# Sets <PREFIX>_<key> to what the policy with NUMBER has there.
macro(_behaviour_read_policy PREFIX NUMBER)
    foreach(_BEHAVIOUR_KEY IN LISTS _BEHAVIOUR_KEYS)
        _behaviour_get(${PREFIX}_${_BEHAVIOUR_KEY} "POLICY_${NUMBER}_${_BEHAVIOUR_KEY}")
    endforeach()
endmacro()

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

# Sets OUT_VAR to the policy for SUBJECT in SCOPE that holds for NAMES, the groups,
# subsystem or patterns that a place has there, or to nothing. Of several groups, that
# is the strictest one, which at the same levels is the one that checks sooner, and of
# several patterns, the longest.
function(_behaviour_find_policy OUT_VAR SCOPE SUBJECT NAMES)
    set(BEST "")
    if("${SCOPE}" STREQUAL "GLOBAL")
        _behaviour_get(BEST "SET_GLOBAL__${SUBJECT}")
    elseif("${SCOPE}" STREQUAL "PATHS")
        set(PATTERNS)
        foreach(NAME IN LISTS NAMES)
            _behaviour_get(FOUND "SET_PATHS_${NAME}_${SUBJECT}")
            if(FOUND)
                list(APPEND PATTERNS "${NAME}")
            endif()
        endforeach()
        _arch_find_longest(PATTERN ${PATTERNS})
        if(NOT "${PATTERN}" STREQUAL "")
            _behaviour_get(BEST "SET_PATHS_${PATTERN}_${SUBJECT}")
        endif()
    else()
        foreach(NAME IN LISTS NAMES)
            _behaviour_get(FOUND "SET_${SCOPE}_${NAME}_${SUBJECT}")
            if(NOT FOUND)
                continue()
            endif()
            if(NOT "${BEST}" STREQUAL "")
                _behaviour_read_policy(NEW ${FOUND})
                _behaviour_read_policy(OLD ${BEST})
                _behaviour_is_looser(IS_LOOSER "${SUBJECT}" NEW OLD)
                if(NOT IS_LOOSER)
                    _behaviour_is_looser(IS_STRICTER "${SUBJECT}" OLD NEW)
                    if(NOT IS_STRICTER)
                        _behaviour_is_later(IS_LOOSER "${SUBJECT}" NEW OLD)
                        # Each can be sooner for some checks. Then it is the one with AT,
                        # which has them all at the commit.
                        _behaviour_is_later(IS_STRICTER "${SUBJECT}" OLD NEW)
                        if(IS_STRICTER AND NOT "${NEW_AT}" STREQUAL "")
                            set(IS_LOOSER FALSE)
                        endif()
                    endif()
                endif()
                if(IS_LOOSER)
                    continue()
                endif()
            endif()
            set(BEST ${FOUND})
        endforeach()
    endif()
    set(${OUT_VAR} "${BEST}" PARENT_SCOPE)
endfunction()

# Sets OUT_VAR to the subsystems of the project.
function(_behaviour_find_subsystems OUT_VAR)
    set(FOUND)
    get_property(SUBSYSTEMS GLOBAL PROPERTY _ARCH_SUBSYSTEMS)
    foreach(SUBSYSTEM IN LISTS SUBSYSTEMS)
        get_property(IS_OURS GLOBAL PROPERTY "_ARCH_ENFORCED_${SUBSYSTEM}")
        if(IS_OURS)
            list(APPEND FOUND ${SUBSYSTEM})
        endif()
    endforeach()
    set(${OUT_VAR} "${FOUND}" PARENT_SCOPE)
endfunction()

# Sets OWNER_OF_<path>, DIR_OWNER_<directory>, OWNED_FILES and OWNED_DIRS in the caller to
# whose each file of a subsystem is, for classify() in architectureRun.cmake.
macro(_behaviour_read_owners)
    set(OWNED_FILES)
    set(OWNED_DIRS)
    _behaviour_find_subsystems(_BEHAVIOUR_SUBSYSTEMS)
    foreach(_BEHAVIOUR_SUBSYSTEM IN LISTS _BEHAVIOUR_SUBSYSTEMS)
        foreach(_BEHAVIOUR_KIND PUBLIC_HEADERS SHARED_HEADERS SOURCES)
            get_property(_BEHAVIOUR_FILES GLOBAL PROPERTY
                "_ARCH_${_BEHAVIOUR_KIND}_${_BEHAVIOUR_SUBSYSTEM}")
            foreach(_BEHAVIOUR_FILE IN LISTS _BEHAVIOUR_FILES)
                set("OWNER_OF_${_BEHAVIOUR_FILE}" "${_BEHAVIOUR_SUBSYSTEM}|source")
                list(APPEND OWNED_FILES "${_BEHAVIOUR_FILE}")
                cmake_path(GET _BEHAVIOUR_FILE PARENT_PATH _BEHAVIOUR_DIR)
                if(NOT DEFINED "DIR_OWNER_${_BEHAVIOUR_DIR}")
                    set("DIR_OWNER_${_BEHAVIOUR_DIR}" "${_BEHAVIOUR_SUBSYSTEM}")
                    list(APPEND OWNED_DIRS "${_BEHAVIOUR_DIR}")
                elseif(NOT "${DIR_OWNER_${_BEHAVIOUR_DIR}}" STREQUAL "${_BEHAVIOUR_SUBSYSTEM}")
                    set("DIR_OWNER_${_BEHAVIOUR_DIR}" "*")
                endif()
            endforeach()
        endforeach()
    endforeach()
    set(SOURCE_DIR "${CMAKE_SOURCE_DIR}")
    set(BUILD_DIR "${CMAKE_BINARY_DIR}")
    set(OUTSIDE "")
endmacro()

# Sets OUT_VAR to the groups that SUBSYSTEM is in.
function(_behaviour_find_groups OUT_VAR SUBSYSTEM)
    set(FOUND)
    get_property(GROUPS GLOBAL PROPERTY _ARCH_GROUPS)
    if(NOT "${SUBSYSTEM}" STREQUAL "")
        foreach(GROUP IN LISTS GROUPS)
            get_property(NAMES GLOBAL PROPERTY "_ARCH_GROUP_${GROUP}_SUBSYSTEMS")
            if(NAMES)
                # The report has no _arch_expand(), and gets the names written out.
                set(MEMBERS ${NAMES})
                if(COMMAND _arch_expand)
                    _arch_expand(MEMBERS ${NAMES})
                endif()
                if("${SUBSYSTEM}" IN_LIST MEMBERS)
                    list(APPEND FOUND ${GROUP})
                endif()
            endif()
        endforeach()
    endif()
    set(${OUT_VAR} "${FOUND}" PARENT_SCOPE)
endfunction()

# Sets OUT_OWNER to the subsystem that PATH is in, or to nothing, and OUT_PATTERNS to the
# patterns of the policies that cover it. PATH is relative to the project, or whole. Call
# _behaviour_read_owners() first.
function(_behaviour_find_place OUT_OWNER OUT_PATTERNS PATH)
    cmake_path(ABSOLUTE_PATH PATH BASE_DIRECTORY "${CMAKE_SOURCE_DIR}" NORMALIZE)
    classify(OWNER KIND "${PATH}")
    if("${OWNER}" STREQUAL "*")
        set(OWNER "")
    endif()

    cmake_path(RELATIVE_PATH PATH BASE_DIRECTORY "${CMAKE_SOURCE_DIR}" OUTPUT_VARIABLE RELATIVE)
    set(MATCHING)
    get_property(PATTERNS GLOBAL PROPERTY _BEHAVIOUR_PATTERNS)
    list(REMOVE_DUPLICATES PATTERNS)
    foreach(PATTERN IN LISTS PATTERNS)
        _arch_path_covers(IS_MATCH "${PATTERN}" "${RELATIVE}")
        if(IS_MATCH)
            list(APPEND MATCHING "${PATTERN}")
        endif()
    endforeach()
    set(${OUT_OWNER} "${OWNER}" PARENT_SCOPE)
    set(${OUT_PATTERNS} "${MATCHING}" PARENT_SCOPE)
endfunction()

# Sets <PREFIX>_LEVEL, _LIMIT, _HARD_LEVEL, _HARD_LIMIT, _WHY, _INSTEAD and _AT to what
# holds for CHECK, which belongs to the rule RULE_NAME, at a place of the subsystem OWNER
# that PATTERNS cover, and <PREFIX>_WHERE to the scope of the rule's policy that holds
# there, such as SUBSYSTEM wire, or to nothing if no policy is for it. All but PREFIX can
# be empty.
function(_behaviour_find_level_at PREFIX RULE_NAME CHECK OWNER PATTERNS)
    _behaviour_find_groups(GROUPS "${OWNER}")

    set(HOLDS_LEVEL OFF)
    foreach(KEY LIMIT HARD_LEVEL HARD_LIMIT AT)
        set(HOLDS_${KEY} "")
    endforeach()
    set(WHY "")
    set(INSTEAD "")
    set(WHERE "")
    if(NOT "${RULE_NAME}" STREQUAL "")
        _behaviour_get(PRESET_LEVEL "PRESET_${RULE_NAME}")
        if(PRESET_LEVEL)
            set(HOLDS_LEVEL ${PRESET_LEVEL})
            _behaviour_get(HOLDS_LIMIT "PRESET_LIMIT_${RULE_NAME}")
        endif()
    endif()
    set(SUBJECTS ${RULE_NAME})
    if(NOT "${CHECK}" STREQUAL "")
        list(APPEND SUBJECTS "CHECK_${CHECK}")
    endif()
    set(NAMES_GLOBAL "")
    set(NAMES_GROUP ${GROUPS})
    set(NAMES_SUBSYSTEM ${OWNER})
    set(NAMES_PATHS ${PATTERNS})
    foreach(SCOPE GLOBAL GROUP SUBSYSTEM PATHS)
        foreach(SUBJECT IN LISTS SUBJECTS)
            _behaviour_find_policy(FOUND ${SCOPE} "${SUBJECT}" "${NAMES_${SCOPE}}")
            if("${FOUND}" STREQUAL "")
                continue()
            endif()
            _behaviour_read_policy(NEW ${FOUND})
            if("${SUBJECT}" MATCHES "^CHECK_")
                # A check has no number of its own, so it keeps that of its rule.
                set(HOLDS_LEVEL "${NEW_LEVEL}")
                set(HOLDS_HARD_LEVEL "")
                set(HOLDS_HARD_LIMIT "")
                set(HOLDS_AT "${NEW_AT}")
            else()
                foreach(KEY IN LISTS _BEHAVIOUR_KEYS)
                    set(HOLDS_${KEY} "${NEW_${KEY}}")
                endforeach()
                _behaviour_get(WHERE "POLICY_${FOUND}_SCOPE")
                _behaviour_get(WHERE_NAME "POLICY_${FOUND}_NAME")
                if(NOT "${WHERE_NAME}" STREQUAL "")
                    string(APPEND WHERE " ${WHERE_NAME}")
                endif()
            endif()
            _behaviour_get(WHY "POLICY_${FOUND}_BECAUSE")
            _behaviour_get(INSTEAD "POLICY_${FOUND}_INSTEAD")
        endforeach()
    endforeach()
    foreach(KEY IN LISTS _BEHAVIOUR_KEYS)
        set(${PREFIX}_${KEY} "${HOLDS_${KEY}}" PARENT_SCOPE)
    endforeach()
    set(${PREFIX}_WHY "${WHY}" PARENT_SCOPE)
    set(${PREFIX}_INSTEAD "${INSTEAD}" PARENT_SCOPE)
    set(${PREFIX}_WHERE "${WHERE}" PARENT_SCOPE)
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

# Sets OUT_VAR to the subsystems that PATTERN can match files of, with "-" for the files
# of none.
function(_behaviour_find_reach OUT_VAR PATTERN)
    _behaviour_read_owners()
    _arch_find_reach(FOUND "${PATTERN}")
    set(${OUT_VAR} "${FOUND}" PARENT_SCOPE)
endfunction()

# Stops if the policy with NUMBER is looser than what holds without it for CHECK, of the
# rule RULE_NAME, at a place of SUBSYSTEM, or "-" for none, and has no BECAUSE, or a wider
# one is FINAL. CHECK can be empty, for the rule itself, and so can RULE_NAME, for a check
# without one.
function(_behaviour_check_looser NUMBER SUBSYSTEM RULE_NAME CHECK)
    foreach(KEY SCOPE NAME SUBJECT CALL BECAUSE)
        _behaviour_get(${KEY} "POLICY_${NUMBER}_${KEY}")
    endforeach()
    _behaviour_read_policy(NEW ${NUMBER})
    if("${SUBSYSTEM}" STREQUAL "-")
        set(SUBSYSTEM "")
    endif()
    _behaviour_find_groups(GROUPS "${SUBSYSTEM}")
    set(SUBJECTS ${RULE_NAME})
    if(NOT "${CHECK}" STREQUAL "")
        list(APPEND SUBJECTS "CHECK_${CHECK}")
    endif()

    # What holds without it: the preset, and then whatever is wider, from the widest to
    # the narrowest, as _behaviour_find_level() reads it. Any of them can be FINAL.
    set(WIDE_LEVEL OFF)
    foreach(KEY LIMIT HARD_LEVEL HARD_LIMIT AT)
        set(WIDE_${KEY} "")
    endforeach()
    if(NOT "${RULE_NAME}" STREQUAL "")
        _behaviour_get(PRESET_LEVEL "PRESET_${RULE_NAME}")
        if(PRESET_LEVEL)
            set(WIDE_LEVEL ${PRESET_LEVEL})
            _behaviour_get(WIDE_LIMIT "PRESET_LIMIT_${RULE_NAME}")
            _behaviour_get(PRESET PRESET)
            set(OTHER_CALL "behaviour_preset(${PRESET})")
        endif()
    endif()
    set(FINAL_CALL "")
    foreach(OTHER GLOBAL GROUP SUBSYSTEM PATHS)
        foreach(WHAT IN LISTS SUBJECTS)
            # In its own scope, only what it wins over is wider, which for a CHECK is
            # its rule.
            set(IS_ITS_RULE FALSE)
            if("${SUBJECT}" MATCHES "^CHECK_" AND NOT "${WHAT}" MATCHES "^CHECK_")
                set(IS_ITS_RULE TRUE)
            endif()
            if("${OTHER}" STREQUAL "${SCOPE}" AND NOT "${SCOPE}" STREQUAL "PATHS"
               AND NOT IS_ITS_RULE)
                continue()
            endif()
            set(NAMES ${GROUPS})
            if("${OTHER}" STREQUAL "GLOBAL")
                set(NAMES "")
            elseif("${OTHER}" STREQUAL "SUBSYSTEM")
                set(NAMES ${SUBSYSTEM})
            elseif("${OTHER}" STREQUAL "PATHS")
                # Those that match all that this one does.
                set(NAMES)
                get_property(PATTERNS GLOBAL PROPERTY _BEHAVIOUR_PATTERNS)
                list(REMOVE_DUPLICATES PATTERNS)
                string(REGEX REPLACE "[*]$" "" START "${NAME}")
                foreach(PATTERN IN LISTS PATTERNS)
                    _arch_path_covers(IS_WIDER "${PATTERN}" "${START}")
                    if(IS_WIDER AND "${PATTERN}" MATCHES "[*]$" AND NOT "${PATTERN}" STREQUAL "${NAME}")
                        list(APPEND NAMES "${PATTERN}")
                    endif()
                endforeach()
                if(IS_ITS_RULE)
                    list(APPEND NAMES "${NAME}")
                endif()
            endif()
            if("${OTHER}" STREQUAL "GLOBAL")
                _behaviour_get(CANDIDATES "SET_GLOBAL__${WHAT}")
            else()
                set(CANDIDATES)
                foreach(OTHER_NAME IN LISTS NAMES)
                    _behaviour_get(FOUND "SET_${OTHER}_${OTHER_NAME}_${WHAT}")
                    list(APPEND CANDIDATES ${FOUND})
                endforeach()
            endif()
            foreach(FOUND IN LISTS CANDIDATES)
                _behaviour_get(IS_FINAL "POLICY_${FOUND}_FINAL")
                if(IS_FINAL)
                    _behaviour_get(FINAL_CALL "POLICY_${FOUND}_CALL")
                endif()
            endforeach()
            _behaviour_find_policy(FOUND ${OTHER} "${WHAT}" "${NAMES}")
            if("${FOUND}" STREQUAL "")
                continue()
            endif()
            _behaviour_read_policy(THERE ${FOUND})
            _behaviour_get(OTHER_CALL "POLICY_${FOUND}_CALL")
            if("${WHAT}" MATCHES "^CHECK_")
                set(WIDE_LEVEL "${THERE_LEVEL}")
                set(WIDE_HARD_LEVEL "")
                set(WIDE_HARD_LIMIT "")
                set(WIDE_AT "${THERE_AT}")
            else()
                foreach(KEY IN LISTS _BEHAVIOUR_KEYS)
                    set(WIDE_${KEY} "${THERE_${KEY}}")
                endforeach()
            endif()
        endforeach()
        if("${OTHER}" STREQUAL "${SCOPE}")
            break()
        endif()
    endforeach()

    if("${SUBJECT}" MATCHES "^CHECK_")
        # A check has no number of its own, so it keeps that of its rule.
        set(NEW_LIMIT "${WIDE_LIMIT}")
        set(NEW_HARD_LEVEL "")
        set(NEW_HARD_LIMIT "")
    endif()
    _behaviour_is_looser(IS_LOOSER "${RULE_NAME}" NEW WIDE)
    # A later step is looser too, unless there is nothing to wait for.
    set(HOW "")
    if(NOT IS_LOOSER AND NOT "${WIDE_LEVEL}" STREQUAL "OFF")
        set(WHAT "${RULE_NAME}")
        if(NOT "${CHECK}" STREQUAL "")
            set(WHAT "CHECK_${CHECK}")
        endif()
        _behaviour_is_later(IS_LOOSER "${WHAT}" NEW WIDE)
        set(HOW " (some checks would wait longer)")
    endif()
    if(NOT IS_LOOSER)
        return()
    endif()
    if(NOT "${FINAL_CALL}" STREQUAL "")
        set(THERE "there")
        if(NOT "${SUBSYSTEM}" STREQUAL "")
            set(THERE "to ${SUBSYSTEM}")
        endif()
        message(FATAL_ERROR "${CALL} is looser than what applies ${THERE}${HOW}, which is FINAL with ${FINAL_CALL}")
    elseif("${BECAUSE}" STREQUAL "")
        message(FATAL_ERROR "${CALL} is looser than ${OTHER_CALL}${HOW}, so it needs BECAUSE")
    endif()
endfunction()

# Sets OUT_VAR to what the policy with NUMBER is about, each as <rule>|<check>, where "-"
# is for none: its rule, or its CHECK with each rule that the check belongs to, and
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
            list(APPEND FOUND "${PLACE}|${CHECK_NAME}")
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
                list(APPEND FOUND "${SUBJECT}|${CHECK_NAME}")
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
    get_property(IS_ADDED GLOBAL PROPERTY _BEHAVIOUR_ANALYSIS_ADDED)
    if(NOT IS_ADDED)
        message(FATAL_ERROR "There are behaviour policies, but add_static_analysis() is never called, so nothing would check them")
    endif()
    _behaviour_write_settings()
    _behaviour_add_build_flags()
    _behaviour_find_subsystems(SUBSYSTEMS)
    get_property(GROUPS GLOBAL PROPERTY _ARCH_GROUPS)
    _behaviour_get(COUNT COUNT)
    if(NOT COUNT)
        return()
    endif()
    foreach(NUMBER RANGE 1 ${COUNT})
        foreach(KEY SCOPE NAME CALL)
            _behaviour_get(${KEY} "POLICY_${NUMBER}_${KEY}")
        endforeach()
        if("${SCOPE}" STREQUAL "GROUP")
            if(NOT "${NAME}" IN_LIST GROUPS)
                message(FATAL_ERROR "${CALL}: there is no group called ${NAME}. arch_group() makes one.")
            endif()
            get_property(MEMBERS GLOBAL PROPERTY "_ARCH_GROUP_${NAME}_SUBSYSTEMS")
            if(NOT MEMBERS)
                message(FATAL_ERROR "${CALL}: arch_group(${NAME}) has no subsystems, so the policy would cover nothing")
            endif()
        elseif("${SCOPE}" STREQUAL "SUBSYSTEM" AND NOT "${NAME}" IN_LIST SUBSYSTEMS)
            message(FATAL_ERROR "${CALL}: there is no subsystem called ${NAME}. add_subsystem() makes one.")
        endif()
    endforeach()

    foreach(NUMBER RANGE 1 ${COUNT})
        _behaviour_get(SCOPE "POLICY_${NUMBER}_SCOPE")
        _behaviour_get(NAME "POLICY_${NUMBER}_NAME")
        # Each subsystem that it can hold in may have something else without it.
        set(REACH -)
        if("${SCOPE}" STREQUAL "SUBSYSTEM")
            set(REACH ${NAME})
        elseif("${SCOPE}" STREQUAL "PATHS")
            _behaviour_find_reach(REACH "${NAME}")
        endif()
        _behaviour_find_subjects(SUBJECTS ${NUMBER})
        foreach(SUBSYSTEM IN LISTS REACH)
            foreach(SUBJECT IN LISTS SUBJECTS)
                string(REGEX MATCH "^([^|]+)[|](.+)$" IGNORED "${SUBJECT}")
                set(RULE_NAME "${CMAKE_MATCH_1}")
                set(CHECK_NAME "${CMAKE_MATCH_2}")
                string(REGEX REPLACE "^-$" "" RULE_NAME "${RULE_NAME}")
                string(REGEX REPLACE "^-$" "" CHECK_NAME "${CHECK_NAME}")
                _behaviour_check_looser(${NUMBER} "${SUBSYSTEM}" "${RULE_NAME}" "${CHECK_NAME}")
            endforeach()
        endforeach()
    endforeach()
endfunction()
