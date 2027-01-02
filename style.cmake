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
# project count. -DSTYLE_ENFORCE=OFF turns them off. Of the rules, only FORMAT,
# CASE_STYLE, SINGLE_LETTER and UNKNOWN_WORD are checked so far: the others have levels,
# but nothing that finds them.
#
# The rules for names and comments, all but FORMAT, have a checker of their own, in
# style/checker/. Where one of them is above OFF, configuring builds it, which needs Go.
# -DSTYLE_CHECKER_EXECUTABLE=<path> names a built one to use instead. CASE_STYLE needs it
# too where a C++ namespace is written in lower_case, as it then has to be one word.
# Universal Ctags lists the names for it, and configuring stops without it. What ctags
# can't tell about a source and its headers, such as whether i counts a loop, clang-query
# finds, where the code needs that. Where a rule for names is on, configuring stops without
# it too. Where clang can't compile some code, nothing is said about what it didn't make
# sense of. A header that no source includes is only checked for what ctags lists.
#
# The rules for names also need words. Where one of them is above OFF, configuring
# downloads the word file of LanguageTool's English tagger and indexes it, with
# CMakeItSo's words in style/words/ and the project's own. Those go in style_words.txt, in
# the configuration directory of add_static_analysis():
#
#   <word> <kind>     noun, plural, verb, adjective or collective
#   !<word> <kind>    instead of what the word was before
#
# -DSTYLE_TAGGER_FILE=<path> names a copy of the word file, to configure without a network.
#
# style_preset() sets the levels and the ways of writing names that are listed in
# style/presets/<name>_preset.cmake. Without a preset, everything is OFF that the project
# doesn't set, but formatting.
#
# An accepted finding goes in style_accepted.txt, in the configuration directory of
# add_static_analysis():
#
#   <rule> | <path> | <reason> | <the line of code>
#
# FORMAT is what add_static_analysis() has clang-format check. Where a preset or a policy
# gives it a level, that holds. A formatting finding is about the whole file, so * stands
# for its code. Where nothing says what level FORMAT has, formatting is checked as it is
# without style policies.
#
# CASE_STYLE is a name that isn't written as style_name() or the preset says for its kind.
# clang-tidy's readability-identifier-naming finds it, with a configuration of its own, so
# the project's clang-tidy file has no say in it. Each source is checked with the
# configuration of its language, and each header by the sources of the language that it is
# for: a .hpp header is C++, and a .h header C if a C source includes it. Standard member
# names, such as push_back and value_type, include guards, macros whose names start with _
# and test functions aren't checked.
cmake_policy(VERSION 3.24)
if(POLICY CMP0174)
    # Empty arguments stay empty.
    cmake_policy(SET CMP0174 NEW)
endif()

option(STYLE_ENFORCE "Enforce the project's style policies" ON)

include("${CMAKE_CURRENT_LIST_DIR}/common/policies.cmake")
include("${CMAKE_CURRENT_LIST_DIR}/style/checker.cmake")
include("${CMAKE_CURRENT_LIST_DIR}/style/words.cmake")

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
    "Write a whole word, or add a line <word> <kind> to style_words.txt in the configuration directory, or to CMakeItSo's style/words/ for every project")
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
# What style_name() takes.
set(_STYLE_KINDS TYPE CONCEPT FUNCTION VARIABLE PARAMETER MEMBER PRIVATE_MEMBER GLOBAL
    STATIC CONSTANT ENUMERATOR MACRO NAMESPACE)
set(_STYLE_CASES lower_case UPPER_CASE camelBack CamelCase)
# What common/policies.cmake needs to know.
set(_STYLE_KEYS LEVEL)
set(_STYLE_SCOPES GLOBAL LANGUAGE GROUP SUBSYSTEM PATHS)
set(_STYLE_OPTIONS "")
set(_STYLE_PRESET_KEY "")
# For _style_finish(), which runs in the top directory.
foreach(_STYLE_NAME RULES LANGUAGES KINDS CASES KEYS SCOPES OPTIONS PRESET_KEY)
    set(_STYLE_${_STYLE_NAME} "${_STYLE_${_STYLE_NAME}}" CACHE INTERNAL "")
endforeach()

# ---- Declarations ------------------------------------------------------------

# One line of a preset file, such as style/presets/recommended_preset.cmake. It takes
# what a policy takes after GLOBAL.
function(style_preset_rule RULE_NAME)
    _policies_preset_rule(style ${ARGV})
    set(_STYLE_PRESET_RULES "${_STYLE_PRESET_RULES}" PARENT_SCOPE)
endfunction()

# Reads the arguments of CALL, which is style_name() or style_preset_name(), and keeps
# what they say in the property PREFIX_<kind>_<language>, which is ALL without LANGUAGE.
function(_style_keep_name PREFIX CALL)
    cmake_parse_arguments(PARSE_ARGV 2 ARG "" "PREFIX;SUFFIX;LANGUAGE" "")
    list(LENGTH ARG_UNPARSED_ARGUMENTS COUNT)
    list(JOIN ARG_UNPARSED_ARGUMENTS " " GIVEN)
    set(CALL "${CALL}(${GIVEN})")
    _policies_check_values("${CALL}")
    if(COUNT LESS 2)
        message(FATAL_ERROR "${CALL} needs a kind and a case")
    endif()
    list(POP_FRONT ARG_UNPARSED_ARGUMENTS KIND CASE)
    if(NOT KIND IN_LIST _STYLE_KINDS)
        list(JOIN _STYLE_KINDS " " KNOWN)
        message(FATAL_ERROR "${CALL}: there is no such kind. There are: ${KNOWN}")
    elseif(NOT CASE IN_LIST _STYLE_CASES)
        list(JOIN _STYLE_CASES " " KNOWN)
        message(FATAL_ERROR "${CALL}: there is no such case. There are: ${KNOWN}")
    elseif(NOT "${ARG_UNPARSED_ARGUMENTS}" STREQUAL "")
        list(JOIN ARG_UNPARSED_ARGUMENTS " " REST)
        message(FATAL_ERROR "${CALL}: unknown arguments: ${REST}")
    endif()
    # These are written into clang-tidy's configuration.
    foreach(KEY PREFIX SUFFIX)
        if(NOT "${ARG_${KEY}}" MATCHES "^[A-Za-z0-9_]*$")
            message(FATAL_ERROR "${CALL}: ${KEY} can only have letters, digits and _")
        endif()
    endforeach()
    set(LANGUAGE ALL)
    if(DEFINED ARG_LANGUAGE)
        set(LANGUAGE "${ARG_LANGUAGE}")
        if(NOT LANGUAGE IN_LIST _STYLE_LANGUAGES)
            message(FATAL_ERROR "${CALL}: there is no language ${LANGUAGE}. There are: C and CXX")
        endif()
    endif()
    get_property(IS_SET GLOBAL PROPERTY "${PREFIX}_${KIND}_${LANGUAGE}" SET)
    if(IS_SET)
        message(FATAL_ERROR "${CALL} has already been set")
    endif()
    # Not a list, as an affix can be empty.
    set_property(GLOBAL PROPERTY "${PREFIX}_${KIND}_${LANGUAGE}"
        "${CASE}|${ARG_PREFIX}|${ARG_SUFFIX}")
endfunction()

# One line of a preset file that says how a kind of name is written. It takes what
# style_name() takes.
function(style_preset_name)
    if(NOT DEFINED _STYLE_PRESET_RULES)
        message(FATAL_ERROR "style_preset_name(): this is only for preset files. Use style_name() in policies")
    endif()
    _style_keep_name(_STYLE_PRESET_NAME style_preset_name ${ARGV})
endfunction()

# style_name(<kind> <case> [PREFIX <text>] [SUFFIX <text>] [LANGUAGE <C|CXX>])
#   <kind>  TYPE, CONCEPT, FUNCTION, VARIABLE, PARAMETER, MEMBER, PRIVATE_MEMBER (which
#           includes protected ones), GLOBAL, STATIC, CONSTANT, ENUMERATOR, MACRO or
#           NAMESPACE. A constant is constexpr, or const at file or namespace scope, or a
#           static const member. A const local or parameter is a variable, and a const
#           member that isn't static is a member
#   <case>  lower_case, UPPER_CASE, camelBack or CamelCase
#
# How a kind of name is written, for both languages without LANGUAGE. It replaces what the
# preset says about the kind, and PREFIX and SUFFIX with it, which a name then has to have.
# The one with LANGUAGE holds over one without.
#
# A kind that neither this nor the preset says anything about follows another: PARAMETER,
# MEMBER, GLOBAL and STATIC follow VARIABLE, and PRIVATE_MEMBER follows MEMBER. Any other
# isn't checked.
function(style_name)
    if(NOT PROJECT_IS_TOP_LEVEL)
        return()
    endif()
    list(JOIN ARGV " " GIVEN)
    _policies_check_order(style "style_name(${GIVEN})")
    _style_keep_name(_STYLE_NAME style_name ${ARGV})
    _policies_start(style)
endfunction()

# style_preset(recommended)
#
# Sets the levels that are listed in style/presets/<name>_preset.cmake, and the ways of
# writing names. A preset is wider than GLOBAL, so any policy for the same rule replaces
# it, with BECAUSE if it is looser.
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
# The findings that the policy holds for say why it matters with the text of BECAUSE, and
# what to do with that of INSTEAD, where the policy has them.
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

# Sets OUT_VAR to the language of the file at PATH, which is whole: C or CXX. A .h file is
# C if a C source includes it, as C_INCLUDES says, or if it is in a subsystem whose headers
# are for C, or if the project has no C++.
function(_style_find_language OUT_VAR PATH C_INCLUDES)
    set(${OUT_VAR} CXX PARENT_SCOPE)
    get_property(C_HEADERS GLOBAL PROPERTY _STYLE_C_HEADERS)
    get_property(ONLY_C GLOBAL PROPERTY _STYLE_ONLY_C)
    if("${PATH}" MATCHES "[.]c$"
       OR ("${PATH}" MATCHES "[.]h$"
           AND (ONLY_C OR "${PATH}" IN_LIST C_HEADERS OR "${PATH}" IN_LIST C_INCLUDES)))
        set(${OUT_VAR} C PARENT_SCOPE)
    endif()
endfunction()

# ---- Case styles -------------------------------------------------------------

# Sets OUT_VAR to whether RULE_NAME can be WARN or FAIL in a file of LANGUAGE: if it is for
# the language as a whole, or a narrower policy has it so.
function(_style_wants_rule OUT_VAR RULE_NAME LANGUAGE)
    _policies_get(style WHOLE "PRESET_${RULE_NAME}")
    set(GLOBAL_LEVEL "")
    set(LANGUAGE_LEVEL "")
    set(NARROWER "")
    _policies_get(style COUNT COUNT)
    if(COUNT)
        foreach(NUMBER RANGE 1 ${COUNT})
            foreach(KEY SUBJECT SCOPE NAME LEVEL)
                _policies_get(style ${KEY} "POLICY_${NUMBER}_${KEY}")
            endforeach()
            if(NOT "${SUBJECT}" STREQUAL "${RULE_NAME}")
                continue()
            elseif(SCOPE STREQUAL "GLOBAL")
                set(GLOBAL_LEVEL "${LEVEL}")
            elseif(NOT SCOPE STREQUAL "LANGUAGE")
                list(APPEND NARROWER "${LEVEL}")
            elseif(NAME STREQUAL LANGUAGE)
                set(LANGUAGE_LEVEL "${LEVEL}")
            endif()
        endforeach()
    endif()
    foreach(LEVEL GLOBAL_LEVEL LANGUAGE_LEVEL)
        if(NOT "${${LEVEL}}" STREQUAL "")
            set(WHOLE "${${LEVEL}}")
        endif()
    endforeach()
    set(${OUT_VAR} FALSE PARENT_SCOPE)
    if("${WHOLE};${NARROWER}" MATCHES "WARN|FAIL")
        set(${OUT_VAR} TRUE PARENT_SCOPE)
    endif()
endfunction()

# Sets OUT_VAR to how KIND is written in LANGUAGE, as <case>|<prefix>|<suffix>, or to
# nothing if it isn't checked.
function(_style_find_name OUT_VAR KIND LANGUAGE)
    # What a kind that nothing is said about follows.
    set(FOLLOWS_PARAMETER VARIABLE)
    set(FOLLOWS_MEMBER VARIABLE)
    set(FOLLOWS_GLOBAL VARIABLE)
    set(FOLLOWS_STATIC VARIABLE)
    set(FOLLOWS_PRIVATE_MEMBER MEMBER)

    set(${OUT_VAR} "" PARENT_SCOPE)
    while(NOT "${KIND}" STREQUAL "")
        foreach(PROPERTY _STYLE_NAME_${KIND}_${LANGUAGE} _STYLE_NAME_${KIND}_ALL
                         _STYLE_PRESET_NAME_${KIND}_${LANGUAGE} _STYLE_PRESET_NAME_${KIND}_ALL)
            get_property(NAME GLOBAL PROPERTY ${PROPERTY})
            if(NOT "${NAME}" STREQUAL "")
                set(${OUT_VAR} "${NAME}" PARENT_SCOPE)
                return()
            endif()
        endforeach()
        set(KIND "${FOLLOWS_${KIND}}")
    endwhile()
endfunction()

# Writes the configuration with which clang-tidy checks the names of LANGUAGE to FILE, and
# sets OUT_VAR to FILE, or to nothing if no kind is checked. DIRS are the directories of the
# code, whose headers are the ones to check.
function(_style_write_case_config OUT_VAR LANGUAGE FILE DIRS)
    set(${OUT_VAR} "" PARENT_SCOPE)
    # clang-tidy's names for each kind. It takes a name that has no option of its own from
    # a wider one, so all that belong to another kind than their wider one are here.
    set(TIDY_TYPE Class Struct Union Enum Typedef TypeAlias)
    set(TIDY_CONCEPT Concept)
    set(TIDY_FUNCTION Function Method)
    set(TIDY_VARIABLE Variable LocalConstant)
    set(TIDY_PARAMETER Parameter ConstantParameter)
    set(TIDY_MEMBER Member)
    set(TIDY_PRIVATE_MEMBER PrivateMember ProtectedMember)
    set(TIDY_GLOBAL GlobalVariable)
    # StaticConstant is a const local that is static.
    set(TIDY_STATIC StaticVariable StaticConstant ClassMember)
    # Not Constant or ConstantMember: with them, a const member that isn't static would be
    # a constant rather than a member.
    set(TIDY_CONSTANT ConstexprVariable GlobalConstant ClassConstant)
    set(TIDY_ENUMERATOR EnumConstant)
    set(TIDY_MACRO MacroDefinition)
    set(TIDY_NAMESPACE Namespace)

    # Names that the language or its library give a meaning, which code has to use as they
    # are written.
    set(TYPES
        "value_type|size_type|difference_type|reference|const_reference|pointer|const_pointer"
        "iterator|const_iterator|reverse_iterator|const_reverse_iterator|local_iterator"
        "const_local_iterator|iterator_category|iterator_concept|element_type|key_type"
        "mapped_type|key_compare|value_compare|key_equal|hasher|allocator_type|container_type"
        "node_type|insert_return_type|char_type|traits_type|int_type|pos_type|off_type"
        "state_type|result_type|first_type|second_type|mutex_type|time_point|type|rebind|other"
        "is_transparent|is_always_equal|propagate_on_container_copy_assignment"
        "propagate_on_container_move_assignment|propagate_on_container_swap|promise_type")
    set(FUNCTIONS
        "begin|end|cbegin|cend|rbegin|rend|crbegin|crend|size|ssize|max_size|length|empty|data"
        "front|back|at|capacity|reserve|resize|shrink_to_fit|clear|swap|assign|insert|erase"
        "emplace|emplace_hint|try_emplace|insert_or_assign|push|pop|top|push_back|pop_back"
        "push_front|pop_front|emplace_back|emplace_front|find|count|contains|lower_bound"
        "upper_bound|equal_range|key_comp|value_comp|key_eq|hash_function|bucket|bucket_count"
        "bucket_size|max_bucket_count|load_factor|max_load_factor|rehash|c_str|get|value"
        "has_value|value_or|reset|release|use_count|lock|unlock|try_lock|try_lock_for"
        "try_lock_until|lock_shared|unlock_shared|try_lock_shared|try_lock_shared_for"
        "try_lock_shared_until|what|allocate|deallocate|construct|destroy|get_allocator"
        "select_on_container_copy_construction|get_return_object"
        "get_return_object_on_allocation_failure|initial_suspend|final_suspend|return_void"
        "return_value|unhandled_exception|await_ready|await_suspend|await_resume"
        "await_transform|yield_value|LLVMFuzzerTestOneInput")
    set(CONSTANTS "value|npos|digits|is_steady|is_always_lock_free")
    foreach(LIST TYPES FUNCTIONS CONSTANTS)
        string(REPLACE ";" "|" ${LIST} "${${LIST}}")
    endforeach()

    set(OPTIONS "  readability-identifier-naming.GetConfigPerFile: false\n")
    set(IS_CHECKED FALSE)
    foreach(KIND IN LISTS _STYLE_KINDS)
        _style_find_name(NAME ${KIND} ${LANGUAGE})
        # An option that says nothing would be taken from a wider one.
        set(CASE aNy_CasE)
        set(PREFIX "")
        set(SUFFIX "")
        if("${NAME}" MATCHES "^([^|]*)\\|([^|]*)\\|([^|]*)$")
            set(CASE "${CMAKE_MATCH_1}")
            set(PREFIX "${CMAKE_MATCH_2}")
            set(SUFFIX "${CMAKE_MATCH_3}")
            set(IS_CHECKED TRUE)
        endif()
        set(IGNORED "")
        if(KIND STREQUAL "TYPE")
            set(IGNORED "${TYPES}")
        elseif(KIND STREQUAL "FUNCTION")
            set(IGNORED "${FUNCTIONS}")
        elseif(KIND STREQUAL "CONSTANT")
            set(IGNORED "${CONSTANTS}")
        elseif(KIND STREQUAL "MACRO")
            set(IGNORED "_.*")
        endif()
        foreach(OPTION IN LISTS TIDY_${KIND})
            set(OPTION "readability-identifier-naming.${OPTION}")
            string(APPEND OPTIONS "  ${OPTION}Case: ${CASE}\n")
            if(NOT "${PREFIX}" STREQUAL "")
                string(APPEND OPTIONS "  ${OPTION}Prefix: '${PREFIX}'\n")
            endif()
            if(NOT "${SUFFIX}" STREQUAL "")
                string(APPEND OPTIONS "  ${OPTION}Suffix: '${SUFFIX}'\n")
            endif()
            if(NOT "${IGNORED}" STREQUAL "")
                # clang-tidy looks for it anywhere in the name.
                string(APPEND OPTIONS "  ${OPTION}IgnoredRegexp: '^(${IGNORED})$'\n")
            endif()
        endforeach()
    endforeach()
    if(NOT IS_CHECKED)
        return()
    endif()

    # Only the project's headers, as a dependency's can have thousands of names.
    set(PLACES)
    foreach(DIR IN LISTS DIRS)
        set(PLACE "${PROJECT_SOURCE_DIR}/")
        if(NOT DIR STREQUAL ".")
            string(APPEND PLACE "${DIR}/")
        endif()
        string(REGEX REPLACE "([][+.*()^$?|{}\\\\])" "\\\\\\1" PLACE "${PLACE}")
        list(APPEND PLACES "${PLACE}")
    endforeach()
    list(JOIN PLACES "|" PLACES)
    string(REPLACE "'" "''" PLACES "${PLACES}")

    string(CONCAT TEXT "Checks: '-*,readability-identifier-naming'\n"
        "HeaderFilterRegex: '^(${PLACES})'\n"
        "CheckOptions:\n"
        "${OPTIONS}")
    file(CONFIGURE OUTPUT "${FILE}" CONTENT "@TEXT@" @ONLY)
    set(${OUT_VAR} "${FILE}" PARENT_SCOPE)
endfunction()

# ---- Names -------------------------------------------------------------------

# Sets OUT_VAR to Universal Ctags, which lists the names of a file, and stops if it isn't
# there or can't write JSON.
function(_style_find_ctags OUT_VAR)
    find_program(CTAGS_EXECUTABLE NAMES universal-ctags uctags ctags)
    mark_as_advanced(CTAGS_EXECUTABLE)
    set(FEATURES "")
    if(CTAGS_EXECUTABLE)
        # There are other programs called ctags, which have no such list.
        execute_process(COMMAND "${CTAGS_EXECUTABLE}" --list-features
            OUTPUT_VARIABLE FEATURES ERROR_QUIET)
    endif()
    if(NOT FEATURES MATCHES "(^|\n)json[ \t\n]")
        message(FATAL_ERROR "The style rules for names need Universal Ctags with JSON output, "
            "and it wasn't found. Install it, set CTAGS_EXECUTABLE to it, or turn those rules "
            "OFF.")
    endif()
    set(${OUT_VAR} "${CTAGS_EXECUTABLE}" PARENT_SCOPE)
endfunction()

# Writes to FILE what the checker has to know about how names of LANGUAGES, C, CXX or
# both, are written. The file only changes if that does.
function(_style_write_name_settings FILE LANGUAGES)
    # The checker's groups of names, and the kinds of style_name() that ctags can't tell
    # apart within each.
    set(GROUP_type TYPE)
    set(GROUP_function FUNCTION)
    set(GROUP_variable VARIABLE GLOBAL STATIC CONSTANT)
    set(GROUP_parameter PARAMETER)
    set(GROUP_member MEMBER PRIVATE_MEMBER STATIC CONSTANT)
    set(GROUP_enumerator ENUMERATOR)
    set(GROUP_macro MACRO)
    set(GROUP_namespace NAMESPACE)
    set(GROUP_concept CONCEPT)

    set(LINES)
    foreach(LANGUAGE IN LISTS LANGUAGES)
        foreach(GROUP type function variable parameter member enumerator macro namespace concept)
            foreach(KIND IN LISTS GROUP_${GROUP})
                _style_find_name(NAME ${KIND} ${LANGUAGE})
                if("${NAME}" MATCHES "^[^|]*\\|([^|]*)\\|([^|]*)$")
                    set(PREFIX "${CMAKE_MATCH_1}")
                    set(SUFFIX "${CMAKE_MATCH_2}")
                    if(NOT "${PREFIX}" STREQUAL "")
                        list(APPEND LINES "prefix ${GROUP} ${PREFIX}")
                    endif()
                    if(NOT "${SUFFIX}" STREQUAL "")
                        list(APPEND LINES "suffix ${GROUP} ${SUFFIX}")
                    endif()
                endif()
            endforeach()
        endforeach()
    endforeach()
    # A namespace in small letters is one word, as _ would join two in a way that no other
    # kind of name in such a project does.
    _style_find_name(NAME NAMESPACE CXX)
    if("CXX" IN_LIST LANGUAGES AND "${NAME}" MATCHES "^lower_case\\|")
        list(APPEND LINES "namespace-one-word")
    endif()
    list(REMOVE_DUPLICATES LINES)
    list(JOIN LINES "\n" TEXT)
    file(CONFIGURE OUTPUT "${FILE}" CONTENT "@TEXT@\n" @ONLY)
endfunction()

# Writes to FILE what the checker needs to have clang-query look at a source, which is
# where ctags can't tell enough, and stops if clang-query isn't there.
function(_style_write_query FILE)
    find_program(CLANG_QUERY_EXECUTABLE clang-query)
    mark_as_advanced(CLANG_QUERY_EXECUTABLE)
    # A path that was given isn't looked at by find_program().
    if(NOT EXISTS "${CLANG_QUERY_EXECUTABLE}")
        message(FATAL_ERROR "The style rules for names need clang-query, and it wasn't found. "
            "Install it, set CLANG_QUERY_EXECUTABLE to it, or turn those rules OFF.")
    endif()
    _policies_get(style DIRS CASE_DIRS)
    set(COMMON --clang-query "${CLANG_QUERY_EXECUTABLE}" --database "${PROJECT_BINARY_DIR}"
        --root "${PROJECT_SOURCE_DIR}")
    foreach(CHECKED_DIR IN LISTS DIRS)
        cmake_path(ABSOLUTE_PATH CHECKED_DIR BASE_DIRECTORY "${PROJECT_SOURCE_DIR}" NORMALIZE)
        list(APPEND COMMON --dir "${CHECKED_DIR}")
    endforeach()
    set(TEXT "")
    foreach(LANGUAGE C CXX)
        set(ARGS ${COMMON})
        # CMake leaves out the standard where it is the compiler's default. Clang can have
        # another.
        set(STANDARD "${CMAKE_${LANGUAGE}_STANDARD_COMPUTED_DEFAULT}")
        set(KIND STANDARD)
        if(CMAKE_${LANGUAGE}_EXTENSIONS_COMPUTED_DEFAULT)
            set(KIND EXTENSION)
        endif()
        foreach(OPTION IN LISTS CMAKE_${LANGUAGE}${STANDARD}_${KIND}_COMPILE_OPTION)
            list(APPEND ARGS --clang-arg "--extra-arg-before=${OPTION}")
        endforeach()
        foreach(OPTION IN LISTS ARCHITECTURE_CLANG_ARGS)
            list(APPEND ARGS --clang-arg "--extra-arg=${OPTION}")
        endforeach()
        string(APPEND TEXT "set(QUERY_ARGS_${LANGUAGE} [==[${ARGS}]==])\n")
    endforeach()
    file(CONFIGURE OUTPUT "${FILE}" CONTENT "@TEXT@" @ONLY)
endfunction()

# Gets what the rules for names and comments need, for add_static_analysis(), which has
# all of the policies before it: the checker where such a rule is on, and the words where
# one looks them up. Sets STYLE_CHECKS_NAMES in the caller to whether the names of each
# file are to be checked, and if they are, STYLE_CTAGS, STYLE_CHECKER, STYLE_WORDS, which
# is empty where no rule looks words up, STYLE_NAME_SETTINGS_<C|CXX|H> to the files in
# DIR that say how names of that language are written, H being a .h header, and
# STYLE_QUERY to the file for the sources that clang-query may look at, or to nothing.
function(_style_prepare_names DIR)
    # Every rule but these two is about a name or a comment, which the checker reads.
    set(CHECKER_RULES ${_STYLE_RULES})
    list(REMOVE_ITEM CHECKER_RULES CASE_STYLE FORMAT)
    # Those that look words up.
    set(WORD_RULES BOOL_NAME QUERY_NAME ACCESSOR_NAME VERB_FIRST CONVERSION_NAME NOUN_NAME
        PLURAL_NAME ENUM_NAME SINGLE_LETTER UNKNOWN_WORD)
    # Those that the checker has so far.
    set(CHECKED_RULES SINGLE_LETTER UNKNOWN_WORD)
    set(NEEDS_CHECKER FALSE)
    set(NEEDS_WORDS FALSE)
    set(CHECKS_NAMES FALSE)
    set(CHECKS_WORDS FALSE)
    foreach(RULE_NAME IN LISTS CHECKER_RULES)
        foreach(LANGUAGE IN LISTS _STYLE_LANGUAGES)
            _style_wants_rule(WANTED ${RULE_NAME} ${LANGUAGE})
            if(WANTED)
                set(NEEDS_CHECKER TRUE)
                if(RULE_NAME IN_LIST WORD_RULES)
                    set(NEEDS_WORDS TRUE)
                endif()
                if(RULE_NAME IN_LIST CHECKED_RULES)
                    set(CHECKS_NAMES TRUE)
                    set(CHECKS_WORDS TRUE)
                endif()
            endif()
        endforeach()
    endforeach()
    # clang-tidy checks the case styles, but can't say that a namespace is one word.
    _style_wants_rule(WANTED CASE_STYLE CXX)
    _style_find_name(NAME NAMESPACE CXX)
    if(WANTED AND "${NAME}" MATCHES "^lower_case\\|")
        set(NEEDS_CHECKER TRUE)
        set(CHECKS_NAMES TRUE)
    endif()

    set(STYLE_CHECKS_NAMES ${CHECKS_NAMES} PARENT_SCOPE)
    if(CHECKS_NAMES)
        _style_find_ctags(CTAGS)
        set(STYLE_CTAGS "${CTAGS}" PARENT_SCOPE)
    endif()
    if(NEEDS_CHECKER)
        _style_checker()
    endif()
    if(NEEDS_WORDS)
        _style_words()
    endif()
    if(NOT CHECKS_NAMES)
        return()
    endif()

    get_property(CHECKER GLOBAL PROPERTY _STYLE_CHECKER)
    get_property(WORDS GLOBAL PROPERTY _STYLE_WORD_INDEX)
    set(STYLE_CHECKER "${CHECKER}" PARENT_SCOPE)
    set(STYLE_WORDS "${WORDS}" PARENT_SCOPE)
    # Which of the two a .h header is, is only known once it has been compiled.
    set(LANGUAGES_C C)
    set(LANGUAGES_CXX CXX)
    set(LANGUAGES_H C CXX)
    foreach(LANGUAGE C CXX H)
        string(TOLOWER "names-${LANGUAGE}.txt" NAME)
        _style_write_name_settings("${DIR}/${NAME}" "${LANGUAGES_${LANGUAGE}}")
        set(STYLE_NAME_SETTINGS_${LANGUAGE} "${DIR}/${NAME}" PARENT_SCOPE)
    endforeach()
    # A namespace is one word whatever clang makes of the code.
    set(STYLE_QUERY "" PARENT_SCOPE)
    if(CHECKS_WORDS)
        _style_write_query("${DIR}/names-query.cmake")
        set(STYLE_QUERY "${DIR}/names-query.cmake" PARENT_SCOPE)
    endif()
endfunction()

# ---- For the report ----------------------------------------------------------

# Writes what _style_find_level() and _style_find_language() read to the file that the
# report includes. The report runs as `cmake -P`, which knows nothing of the project, so
# the subsystems and groups are written out as well.
function(_style_write_settings)
    _policies_get(style SETTINGS SETTINGS_FILE)
    if("${SETTINGS}" STREQUAL "")
        return()
    endif()

    set(PROPERTIES _STYLE_PATTERNS _STYLE_COUNT _STYLE_C_HEADERS _STYLE_ONLY_C
        _STYLE_CASE_DIRS _STYLE_TEST_DIRS _ARCH_SUBSYSTEMS _ARCH_GROUPS)
    foreach(RULE_NAME IN LISTS _STYLE_RULES)
        list(APPEND PROPERTIES _STYLE_PRESET_${RULE_NAME})
    endforeach()
    _policies_get(style COUNT COUNT)
    if(COUNT)
        foreach(NUMBER RANGE 1 ${COUNT})
            foreach(KEY SCOPE NAME SUBJECT)
                _policies_get(style ${KEY} "POLICY_${NUMBER}_${KEY}")
            endforeach()
            list(APPEND PROPERTIES "_STYLE_SET_${SCOPE}_${NAME}_${SUBJECT}")
            foreach(KEY IN LISTS _STYLE_KEYS ITEMS SCOPE NAME SUBJECT BECAUSE INSTEAD)
                list(APPEND PROPERTIES "_STYLE_POLICY_${NUMBER}_${KEY}")
            endforeach()
        endforeach()
    endif()
    set(C_HEADERS)
    get_property(SUBSYSTEMS GLOBAL PROPERTY _ARCH_SUBSYSTEMS)
    foreach(SUBSYSTEM IN LISTS SUBSYSTEMS)
        foreach(KEY ENFORCED PUBLIC_HEADERS SHARED_HEADERS SOURCES)
            list(APPEND PROPERTIES "_ARCH_${KEY}_${SUBSYSTEM}")
        endforeach()
        if(COMMAND _arch_has_c_headers)
            _arch_has_c_headers(HAS_C ${SUBSYSTEM})
            if(HAS_C)
                foreach(KEY PUBLIC_HEADERS SHARED_HEADERS)
                    get_property(HEADERS GLOBAL PROPERTY "_ARCH_${KEY}_${SUBSYSTEM}")
                    list(APPEND C_HEADERS ${HEADERS})
                endforeach()
            endif()
        endif()
    endforeach()
    set_property(GLOBAL PROPERTY _STYLE_C_HEADERS "${C_HEADERS}")
    if(NOT CMAKE_CXX_COMPILER_LOADED)
        set_property(GLOBAL PROPERTY _STYLE_ONLY_C TRUE)
    endif()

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
    _style_write_settings()
endfunction()
