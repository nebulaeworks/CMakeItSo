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
#   behaviour_policy(GLOBAL LEAK WARN AT PUSH)
#
# Include the policies before add_static_analysis(). Only those of the top-level
# project count. -DBEHAVIOUR_ENFORCE=OFF turns them off.
#
# The rules, and what behaviour_preset(recommended) sets them to:
#
#   WARN  MEMORY_ERROR, UNINITIALISED, LEAK, BAD_ARITHMETIC, LOSSY_CONVERSION,
#         MISSED_CASE, IGNORED_FAILURE, SUSPICIOUS_CODE, MISSING_CONST, WASTED_WORK,
#         NOT_PORTABLE
#   FAIL  SANITIZED_TESTS, which can only be GLOBAL
#   OFF   UNSAFE_CALL, FLOAT_EQUALITY, RECURSION, VARIABLE_ARRAY, and the two with a
#         number: MAX_STACK_BYTES, the most bytes, and MIN_COVERAGE, the fewest
#         percents
#
# Without a preset, everything is OFF that the project doesn't set.
cmake_policy(VERSION 3.24)
if(POLICY CMP0174)
    # Empty arguments stay empty.
    cmake_policy(SET CMP0174 NEW)
endif()

option(BEHAVIOUR_ENFORCE "Enforce the project's behaviour policies" ON)

include("${CMAKE_CURRENT_LIST_DIR}/architectureCheck.cmake")

set(_BEHAVIOUR_RULES MEMORY_ERROR UNINITIALISED LEAK BAD_ARITHMETIC LOSSY_CONVERSION
    MISSED_CASE IGNORED_FAILURE SUSPICIOUS_CODE MISSING_CONST WASTED_WORK NOT_PORTABLE
    UNSAFE_CALL FLOAT_EQUALITY RECURSION VARIABLE_ARRAY MAX_STACK_BYTES SANITIZED_TESTS
    MIN_COVERAGE)
# These need a number, or two with a level each.
set(_BEHAVIOUR_NUMBER_RULES MAX_STACK_BYTES MIN_COVERAGE)
set(_BEHAVIOUR_GLOBAL_RULES SANITIZED_TESTS)
set(_BEHAVIOUR_PRESETS recommended)
set(_BEHAVIOUR_PRESET_recommended
    MEMORY_ERROR=WARN UNINITIALISED=WARN LEAK=WARN BAD_ARITHMETIC=WARN
    LOSSY_CONVERSION=WARN MISSED_CASE=WARN IGNORED_FAILURE=WARN SUSPICIOUS_CODE=WARN
    MISSING_CONST=WARN WASTED_WORK=WARN NOT_PORTABLE=WARN SANITIZED_TESTS=FAIL)
# What a policy has, besides its reason.
set(_BEHAVIOUR_KEYS LEVEL LIMIT HARD_LEVEL HARD_LIMIT AT)
# For _behaviour_finish(), which runs in the top directory.
foreach(_BEHAVIOUR_NAME RULES NUMBER_RULES GLOBAL_RULES PRESETS PRESET_recommended KEYS)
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

# behaviour_preset(recommended)
#
# Sets the levels that are listed at the top of this file. It is wider than GLOBAL, so
# any policy for the same rule replaces it, with BECAUSE if it is looser.
function(behaviour_preset NAME)
    if(NOT PROJECT_IS_TOP_LEVEL)
        return()
    endif()
    _behaviour_get(EXISTING PRESET)
    if(ARGC GREATER 1)
        message(FATAL_ERROR "behaviour_preset(${NAME}): unknown arguments: ${ARGN}")
    elseif(NOT "${NAME}" IN_LIST _BEHAVIOUR_PRESETS)
        list(JOIN _BEHAVIOUR_PRESETS " " KNOWN)
        message(FATAL_ERROR "behaviour_preset(${NAME}): there is no such preset. There are: ${KNOWN}")
    elseif(EXISTING)
        message(FATAL_ERROR "behaviour_preset(${NAME}): there already is behaviour_preset(${EXISTING})")
    endif()
    _behaviour_set(PRESET ${NAME})
    foreach(ENTRY IN LISTS _BEHAVIOUR_PRESET_${NAME})
        string(REPLACE "=" ";" PARTS "${ENTRY}")
        list(GET PARTS 0 RULE_NAME)
        list(GET PARTS 1 LEVEL)
        _behaviour_set("PRESET_${RULE_NAME}" ${LEVEL})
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
#            tool, which takes no number
#   <level>  FAIL  can't be accepted, and stops the build if the compiler finds it
#            WARN  stops a commit, unless it is accepted with a reason
#            INFO  is only counted
#            OFF   isn't checked
#   <step>   BUILD, COMMIT or PUSH: from when on it is checked
#
# The two rules with a number can have two with a level each, such as 512 WARN
# 1024 FAIL for MAX_STACK_BYTES, and 80 WARN 60 FAIL for MIN_COVERAGE.
#
# The narrowest scope that has the rule wins. Of two groups, the stricter one does, and
# of two patterns, the longer one. In the same scope, CHECK wins over the rule that the
# check belongs to. A policy that is looser than what holds without it needs BECAUSE,
# and where a wider one is FINAL, nothing narrower may be looser than what applies there.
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
        if("${NEXT}" MATCHES "[*/]")
            message(FATAL_ERROR "behaviour_policy(${WHERE}): PATHS takes one pattern. Give ${NEXT} a policy of its own.")
        elseif("${NAME}" MATCHES "[*].")
            message(FATAL_ERROR "behaviour_policy(${WHERE}): a pattern can only have * at its end")
        elseif(IS_ABSOLUTE "${NAME}" OR "${NAME}" MATCHES "(^|/)[.][.](/|$)")
            message(FATAL_ERROR "behaviour_policy(${WHERE}): a pattern is relative to the project, and stays in it")
        elseif("${NAME}" MATCHES "/$")
            message(FATAL_ERROR "behaviour_policy(${WHERE}): that is a directory, so write ${NAME}* for what is in it")
        endif()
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
        set(SUBJECT "CHECK_${CHECK_NAME}")
        set(CALL "behaviour_policy(${WHERE} CHECK ${CHECK_NAME})")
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

# Sets OUT_VAR to the policy for SUBJECT in SCOPE that holds for NAMES, the groups,
# subsystem or patterns that a place has there, or to nothing. Of several groups, that
# is the strictest one, and of several patterns, the longest.
function(_behaviour_find_policy OUT_VAR SCOPE SUBJECT NAMES)
    set(BEST "")
    set(BEST_LENGTH -1)
    if("${SCOPE}" STREQUAL "GLOBAL")
        _behaviour_get(BEST "SET_GLOBAL__${SUBJECT}")
        set(${OUT_VAR} "${BEST}" PARENT_SCOPE)
        return()
    endif()
    foreach(NAME IN LISTS NAMES)
        _behaviour_get(FOUND "SET_${SCOPE}_${NAME}_${SUBJECT}")
        if(NOT FOUND)
            continue()
        endif()
        if("${SCOPE}" STREQUAL "PATHS")
            # A whole path is longer than the same text with * after it.
            string(REGEX REPLACE "[*]$" "" TEXT "${NAME}")
            string(LENGTH "${TEXT}" LENGTH)
            math(EXPR LENGTH "2 * ${LENGTH}")
            if("${TEXT}" STREQUAL "${NAME}")
                math(EXPR LENGTH "${LENGTH} + 1")
            endif()
            if(LENGTH GREATER BEST_LENGTH)
                set(BEST ${FOUND})
                set(BEST_LENGTH ${LENGTH})
            endif()
            continue()
        endif()
        if(NOT "${BEST}" STREQUAL "")
            _behaviour_read_policy(NEW ${FOUND})
            _behaviour_read_policy(OLD ${BEST})
            _behaviour_is_looser(IS_LOOSER "${SUBJECT}" NEW OLD)
            if(IS_LOOSER)
                continue()
            endif()
        endif()
        set(BEST ${FOUND})
    endforeach()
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
                _arch_expand(MEMBERS ${NAMES})
                if("${SUBSYSTEM}" IN_LIST MEMBERS)
                    list(APPEND FOUND ${GROUP})
                endif()
            endif()
        endforeach()
    endif()
    set(${OUT_VAR} "${FOUND}" PARENT_SCOPE)
endfunction()

# Sets OUT_VAR to whether PATTERN matches PATH, which is relative to the project.
function(_behaviour_covers OUT_VAR PATTERN PATH)
    set(${OUT_VAR} FALSE PARENT_SCOPE)
    if("${PATTERN}" MATCHES "^(.*)[*]$")
        string(FIND "${PATH}" "${CMAKE_MATCH_1}" AT)
        if(AT EQUAL 0)
            set(${OUT_VAR} TRUE PARENT_SCOPE)
        endif()
    elseif("${PATTERN}" STREQUAL "${PATH}")
        set(${OUT_VAR} TRUE PARENT_SCOPE)
    endif()
endfunction()

# Sets <PREFIX>_LEVEL, _LIMIT, _HARD_LEVEL, _HARD_LIMIT, _WHY, _INSTEAD and _AT to what
# holds at PATH for CHECK, which belongs to the rule RULE_NAME. Either can be empty. PATH
# is relative to the project, or whole.
function(_behaviour_find_level PREFIX RULE_NAME CHECK PATH)
    cmake_path(ABSOLUTE_PATH PATH BASE_DIRECTORY "${CMAKE_SOURCE_DIR}" NORMALIZE)
    _behaviour_read_owners()
    classify(OWNER KIND "${PATH}")
    if("${OWNER}" STREQUAL "*")
        set(OWNER "")
    endif()
    _behaviour_find_groups(GROUPS "${OWNER}")

    cmake_path(RELATIVE_PATH PATH BASE_DIRECTORY "${CMAKE_SOURCE_DIR}" OUTPUT_VARIABLE RELATIVE)
    set(MATCHING)
    get_property(PATTERNS GLOBAL PROPERTY _BEHAVIOUR_PATTERNS)
    list(REMOVE_DUPLICATES PATTERNS)
    foreach(PATTERN IN LISTS PATTERNS)
        _behaviour_covers(IS_MATCH "${PATTERN}" "${RELATIVE}")
        if(IS_MATCH)
            list(APPEND MATCHING "${PATTERN}")
        endif()
    endforeach()

    set(HOLDS_LEVEL OFF)
    foreach(KEY LIMIT HARD_LEVEL HARD_LIMIT AT)
        set(HOLDS_${KEY} "")
    endforeach()
    set(WHY "")
    set(INSTEAD "")
    if(NOT "${RULE_NAME}" STREQUAL "")
        _behaviour_get(PRESET_LEVEL "PRESET_${RULE_NAME}")
        if(PRESET_LEVEL)
            set(HOLDS_LEVEL ${PRESET_LEVEL})
        endif()
    endif()
    set(SUBJECTS ${RULE_NAME})
    if(NOT "${CHECK}" STREQUAL "")
        list(APPEND SUBJECTS "CHECK_${CHECK}")
    endif()
    set(NAMES_GLOBAL "")
    set(NAMES_GROUP ${GROUPS})
    set(NAMES_SUBSYSTEM ${OWNER})
    set(NAMES_PATHS ${MATCHING})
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
endfunction()

# ---- Once the project has been read ------------------------------------------

# Sets OUT_VAR to the subsystems that PATTERN can match files of, with "-" for the files
# of none.
function(_behaviour_find_reach OUT_VAR PATTERN)
    _behaviour_read_owners()
    string(REGEX REPLACE "[*]$" "" START "${PATTERN}")
    set(PLACES "${CMAKE_SOURCE_DIR}/${START}")
    if(NOT "${START}" STREQUAL "${PATTERN}")
        # Some file that starts like this, and what is further in.
        set(PLACES "${CMAKE_SOURCE_DIR}/${START}x")
        foreach(PLACE IN LISTS OWNED_DIRS OWNED_FILES)
            cmake_path(RELATIVE_PATH PLACE BASE_DIRECTORY "${CMAKE_SOURCE_DIR}"
                OUTPUT_VARIABLE RELATIVE)
            if(PLACE IN_LIST OWNED_DIRS)
                string(APPEND RELATIVE "/")
                set(PLACE "${PLACE}/x")
            endif()
            _behaviour_covers(IS_MATCH "${PATTERN}" "${RELATIVE}")
            if(IS_MATCH)
                list(APPEND PLACES "${PLACE}")
            endif()
        endforeach()
    endif()
    set(FOUND)
    foreach(PLACE IN LISTS PLACES)
        classify(OWNER KIND "${PLACE}")
        if("${OWNER}" MATCHES "^[*]?$")
            set(OWNER -)
        endif()
        list(APPEND FOUND "${OWNER}")
    endforeach()
    list(REMOVE_DUPLICATES FOUND)
    set(${OUT_VAR} "${FOUND}" PARENT_SCOPE)
endfunction()

# Stops if the policy with NUMBER is looser than what holds without it at a place of
# SUBSYSTEM, or "-" for none, and has no BECAUSE, or a wider one is FINAL.
function(_behaviour_check_looser NUMBER SUBSYSTEM)
    foreach(KEY SCOPE NAME SUBJECT CALL BECAUSE)
        _behaviour_get(${KEY} "POLICY_${NUMBER}_${KEY}")
    endforeach()
    _behaviour_read_policy(NEW ${NUMBER})
    if("${SUBSYSTEM}" STREQUAL "-")
        set(SUBSYSTEM "")
    endif()
    _behaviour_find_groups(GROUPS "${SUBSYSTEM}")

    # What is wider, from the widest to the narrowest: WIDER has the policy of each scope
    # that holds without this one. Any of the others can be FINAL.
    set(WIDER)
    set(FINAL_CALL "")
    foreach(OTHER GLOBAL GROUP SUBSYSTEM PATHS)
        if("${OTHER}" STREQUAL "${SCOPE}" AND NOT "${SCOPE}" STREQUAL "PATHS")
            break()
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
                _behaviour_covers(IS_WIDER "${PATTERN}" "${START}")
                if(IS_WIDER AND "${PATTERN}" MATCHES "[*]$" AND NOT "${PATTERN}" STREQUAL "${NAME}")
                    list(APPEND NAMES "${PATTERN}")
                endif()
            endforeach()
        endif()
        if("${OTHER}" STREQUAL "GLOBAL")
            _behaviour_get(CANDIDATES "SET_GLOBAL__${SUBJECT}")
        else()
            set(CANDIDATES)
            foreach(OTHER_NAME IN LISTS NAMES)
                _behaviour_get(FOUND "SET_${OTHER}_${OTHER_NAME}_${SUBJECT}")
                list(APPEND CANDIDATES ${FOUND})
            endforeach()
        endif()
        foreach(FOUND IN LISTS CANDIDATES)
            _behaviour_get(IS_FINAL "POLICY_${FOUND}_FINAL")
            if(IS_FINAL)
                _behaviour_get(FINAL_CALL "POLICY_${FOUND}_CALL")
            endif()
        endforeach()
        _behaviour_find_policy(FOUND ${OTHER} "${SUBJECT}" "${NAMES}")
        if(NOT "${FOUND}" STREQUAL "")
            list(APPEND WIDER ${FOUND})
        endif()
        if("${OTHER}" STREQUAL "${SCOPE}")
            break()
        endif()
    endforeach()

    # What holds without it is the narrowest of them, or else the preset.
    set(WIDE_LEVEL OFF)
    foreach(KEY LIMIT HARD_LEVEL HARD_LIMIT)
        set(WIDE_${KEY} "")
    endforeach()
    _behaviour_get(PRESET_LEVEL "PRESET_${SUBJECT}")
    if(WIDER)
        list(GET WIDER -1 FOUND)
        _behaviour_read_policy(WIDE ${FOUND})
        _behaviour_get(OTHER_CALL "POLICY_${FOUND}_CALL")
    elseif(PRESET_LEVEL)
        set(WIDE_LEVEL ${PRESET_LEVEL})
        _behaviour_get(PRESET PRESET)
        set(OTHER_CALL "behaviour_preset(${PRESET})")
    endif()
    _behaviour_is_looser(IS_LOOSER "${SUBJECT}" NEW WIDE)
    if(NOT IS_LOOSER)
        return()
    endif()
    if(NOT "${FINAL_CALL}" STREQUAL "")
        set(THERE "there")
        if(NOT "${SUBSYSTEM}" STREQUAL "")
            set(THERE "to ${SUBSYSTEM}")
        endif()
        message(FATAL_ERROR "${CALL} is looser than what applies ${THERE}, which is FINAL with ${FINAL_CALL}")
    elseif("${BECAUSE}" STREQUAL "")
        message(FATAL_ERROR "${CALL} is looser than ${OTHER_CALL}, so it needs BECAUSE")
    endif()
endfunction()

# Checks what can only be checked once all of the project has been read: that the groups
# and subsystems of the policies are there, and that those that are looser say why.
function(_behaviour_finish)
    if(NOT BEHAVIOUR_ENFORCE)
        return()
    endif()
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
        foreach(SUBSYSTEM IN LISTS REACH)
            _behaviour_check_looser(${NUMBER} "${SUBSYSTEM}")
        endforeach()
    endforeach()
endfunction()
