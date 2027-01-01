# Style policies: how the code reads. How it is organised is for the architecture policies
# (see architecture.cmake), and what the program may do for the behaviour policies (see
# behaviour.cmake).
#
#   include(style)
#   include(style_policies.cmake)
#
# and in style_policies.cmake, for example:
#
#   style_preset(recommended)
#
#   style_policy(LANGUAGE CXX NOUN_NAME FAIL)
#   style_policy(PATHS test/* MISSING_COMMENT OFF
#       BECAUSE "tests say it themselves")
#
# Include the policies before add_static_analysis(). Only the policies of the top-level
# project count. -DSTYLE_ENFORCE=OFF turns them off. Nothing is checked yet: the policies
# say what level each rule has, and where.
#
# style_preset() sets the levels that are listed in style/presets/<name>_preset.cmake.
# Without a preset, everything is OFF that the project doesn't set.
cmake_policy(VERSION 3.24)
if(POLICY CMP0174)
    # Empty arguments stay empty.
    cmake_policy(SET CMP0174 NEW)
endif()

option(STYLE_ENFORCE "Enforce the project's style policies" ON)

include("${CMAKE_CURRENT_LIST_DIR}/common/policies.cmake")

set(_STYLE_RULES BOOL_NAME QUERY_NAME ACCESSOR_NAME VERB_FIRST CONVERSION_NAME NOUN_NAME
    PLURAL_NAME ENUM_NAME TEMPLATE_PARAMETER_NAME SINGLE_LETTER UNKNOWN_WORD CASE_STYLE
    FORMAT MISSING_COMMENT INCOMPLETE_COMMENT COMMENT_FORM IMPLEMENTATION_COMMENT
    SCENARIO_COMMENT)
# What a finding of each rule says, unless the policy has BECAUSE or INSTEAD. Only the
# report reads these.
function(_style_text RULE_NAME WHY INSTEAD)
    set(_STYLE_WHY_${RULE_NAME} "${WHY}" PARENT_SCOPE)
    set(_STYLE_INSTEAD_${RULE_NAME} "${INSTEAD}" PARENT_SCOPE)
endfunction()
_style_text(BOOL_NAME
    "a reader can't tell what true means"
    "End it in a state word, such as enabled or header_present, without not or disable")
_style_text(QUERY_NAME
    "a call that answers yes or no should read as a question"
    "Start it with a question word, such as is or can, or a verb such as contains")
_style_text(ACCESSOR_NAME
    "a reader can't tell that it only reads or sets a value"
    "Start a getter with get, and a setter with set")
_style_text(VERB_FIRST
    "a function does something, and its first word should say what"
    "Put the verb first, also before a module name, as in setMadClock")
_style_text(CONVERSION_NAME
    "the name should say whether the result is a copy, a view or made from something"
    "Use to for a new value, as for the same data seen another way, and from for a source")
_style_text(NOUN_NAME
    "one thing is named by what it is"
    "Use a singular noun for what it is or points to, or a callback's event or role")
_style_text(PLURAL_NAME
    "the name should tell whether there is one or many"
    "Use a plural for a container, value_by_key for a map and a singular for a number")
_style_text(ENUM_NAME
    "enumerators that differ in form don't read as one set"
    "Give them all one form, and the enum a singular noun, or a plural one for flags")
_style_text(TEMPLATE_PARAMETER_NAME
    "a reader should see whether it is a type or a value, and what it is for"
    "Name it <descriptor>_T for a type, or <descriptor>_V for a value")
_style_text(SINGLE_LETTER
    "one letter says nothing about what it is"
    "Write what it is, and keep i, j and k for the counter of a for loop")
_style_text(UNKNOWN_WORD
    "a word that no list has may be misspelt, or mean nothing to a reader"
    "Write the whole word, or add it to style_words.txt")
_style_text(CASE_STYLE
    "the case of a name tells what kind of thing it is"
    "Write it in the case that is configured for its kind")
_style_text(FORMAT
    "code that is laid out in one way is easier to read and to compare"
    "Build the format target")
_style_text(MISSING_COMMENT
    "a reader has to work out what it is for"
    "Say it in a /** */ comment above it")
_style_text(INCOMPLETE_COMMENT
    "what the comment leaves out, a caller has to find in the code"
    "Fill in the block, with each @param, @tparam, @return and @throws")
_style_text(COMMENT_FORM
    "comments of one form are read alike, by people and by Doxygen"
    "Write /** */, with tags that start with @ and without @brief")
_style_text(IMPLEMENTATION_COMMENT
    "what the code is for belongs to its declaration, and how it works to its definition"
    "Give the definition a block, with notes on how it works after @internal")
_style_text(SCENARIO_COMMENT
    "a test should say what it shows without its code being read"
    "Describe it with @GIVEN, @WHEN and @THEN")
set(_STYLE_LANGUAGES C CXX)
# What common/policies.cmake needs to know.
set(_STYLE_KEYS LEVEL)
set(_STYLE_SCOPES GLOBAL LANGUAGE GROUP SUBSYSTEM PATHS)
set(_STYLE_OPTIONS "")
set(_STYLE_PRESET_KEY "")
# For _style_finish(), which runs in the top directory.
foreach(_STYLE_NAME RULES LANGUAGES KEYS SCOPES OPTIONS PRESET_KEY)
    set(_STYLE_${_STYLE_NAME} "${_STYLE_${_STYLE_NAME}}" CACHE INTERNAL "")
endforeach()

# ---- Declarations ------------------------------------------------------------

# One line of a preset file, such as style/presets/recommended_preset.cmake. It takes
# what a policy takes after GLOBAL.
function(style_preset_rule RULE_NAME)
    _policies_preset_rule(style ${ARGV})
    set(_STYLE_PRESET_RULES "${_STYLE_PRESET_RULES}" PARENT_SCOPE)
endfunction()

# style_preset(recommended)
#
# Sets the levels that are listed in style/presets/<name>_preset.cmake. A preset is wider
# than GLOBAL, so any policy for the same rule replaces it, with BECAUSE if it is looser.
function(style_preset NAME)
    _policies_preset(style "${CMAKE_CURRENT_FUNCTION_LIST_DIR}/style/presets" "${NAME}"
        ${ARGN})
endfunction()

# style_policy(<scope> <rule> <level>
#     [BECAUSE <text>]
#     [INSTEAD <text>]
#     [FINAL]
# )
#   <scope>  GLOBAL, LANGUAGE <C|CXX>, GROUP <name>, SUBSYSTEM <name> or PATHS <pattern>.
#            Groups and subsystems are those of arch_group() and add_subsystem(). A pattern
#            is relative to the project, and may end in *, which also matches /
#   <rule>   one of those at the top of this file
#   <level>  FAIL  can't be accepted
#            WARN  stops a commit, unless it is accepted with a reason
#            OFF   isn't checked
#
# The narrowest scope that has the rule wins, in the order above. Of two groups, the
# stricter one does, and of two patterns, the longer one. A policy that is looser than what
# holds without it needs BECAUSE, and where a wider one is FINAL, nothing narrower may be
# looser than what applies there. Which language a group, subsystem or pattern has isn't
# known when configuring, so its policy is compared with what holds for C and for C++.
function(style_policy SCOPE)
    if(NOT PROJECT_IS_TOP_LEVEL)
        return()
    endif()
    cmake_parse_arguments(PARSE_ARGV 1 ARG "FINAL" "BECAUSE;INSTEAD" "")
    _policies_read_scope(style WHERE NAME REST "${SCOPE}" ${ARG_UNPARSED_ARGUMENTS})
    list(POP_FRONT REST RULE_NAME)
    set(CALL "style_policy(${WHERE} ${RULE_NAME})")
    if("${SCOPE}" STREQUAL "LANGUAGE" AND NOT "${NAME}" IN_LIST _STYLE_LANGUAGES)
        message(FATAL_ERROR "${CALL}: there is no language ${NAME}. There are: C and CXX")
    endif()
    _policies_check_rule(style "${CALL}" "${RULE_NAME}")
    _policies_check_values("${CALL}")

    # Not _policies_read_level(), as style has no INFO.
    set(NEW_LEVEL "")
    # A list that only has OFF is false to if(), so compare the text.
    if(NOT "${REST}" STREQUAL "")
        list(POP_BACK REST NEW_LEVEL)
    endif()
    if(NOT "${NEW_LEVEL}" MATCHES "^(FAIL|WARN|OFF)$")
        message(FATAL_ERROR "${CALL} has to end in FAIL, WARN or OFF, before BECAUSE, INSTEAD and FINAL")
    elseif(NOT "${REST}" STREQUAL "")
        string(REPLACE ";" " " REST "${REST}")
        message(FATAL_ERROR "${CALL}: unknown arguments: ${REST}")
    endif()
    _policies_add(style "${SCOPE}" "${NAME}" "${RULE_NAME}" "${CALL}")
endfunction()

# ---- What holds where --------------------------------------------------------

# Sets <PREFIX>_LEVEL to what holds for the rule RULE_NAME in a file of LANGUAGE, C or CXX,
# at PATH, which is relative to the project, or whole. <PREFIX>_WHY and _INSTEAD are what
# the policy there says, and <PREFIX>_WHERE its scope, such as SUBSYSTEM wire, or nothing
# if no policy is for it.
function(_style_find_level PREFIX RULE_NAME LANGUAGE PATH)
    _policies_read_owners()
    _policies_find_place(style OWNER PATTERNS "${PATH}")
    set(NAMES_LANGUAGE "${LANGUAGE}")
    _policies_find_level_at(style IS "${RULE_NAME}" "" "${OWNER}" "${PATTERNS}")
    foreach(KEY LEVEL WHY INSTEAD WHERE)
        set(${PREFIX}_${KEY} "${IS_${KEY}}" PARENT_SCOPE)
    endforeach()
endfunction()

# ---- Once the project has been read ------------------------------------------

# Checks what can only be checked once all of the project has been read: that the checks
# have been set up, that the groups and subsystems of the policies are there, and that
# those that are looser say why.
function(_style_finish)
    if(NOT STYLE_ENFORCE)
        return()
    endif()
    _policies_check_added(style)
    # Once for each language. Checked with both at a time, a looser policy for one language
    # would hide what holds for the other, which is stricter.
    foreach(NAMES_LANGUAGE IN LISTS _STYLE_LANGUAGES)
        _policies_check_all(style)
    endforeach()
endfunction()
