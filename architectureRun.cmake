# The part of architecture.cmake that compiles one file of a subsystem, given
# after --, and checks what it includes. It runs with cmake -P.
#
# architecture.cmake and architectureCheck.cmake include it as well, for the
# functions that they share.
cmake_policy(VERSION 3.24)

# Findings are kept in files. Each is this character, its level, its key and a
# newline, then the finding as it is printed. The key is <rule>|<subject>|<value>,
# which stays the same when the code around the finding changes.
string(ASCII 30 _ARCH_SEPARATOR)

# _arch_format(<out> <level> <place> <text> <rule> <why> <instead>
#              <default why> <fixes...>)
#
# Sets the first argument to a finding as it is printed. <why> and <instead>
# come from the policy. Where they are empty, the default and the fixes, best
# one first, are used.
function(_arch_format OUT_VAR LEVEL PLACE TEXT RULE WHY INSTEAD WHY_DEFAULT)
    set(WORD_FAIL error)
    set(WORD_WARN warning)
    set(WORD_INFO note)
    string(TOLOWER "${RULE}" RULE)
    string(REPLACE "_" "-" RULE "${RULE}")
    if("${WHY}" STREQUAL "")
        set(WHY "${WHY_DEFAULT}")
    endif()
    set(FINDING "${PLACE}: ${WORD_${LEVEL}}: ${TEXT} [${RULE}]\n    Why: ${WHY}\n")
    if(NOT "${INSTEAD}" STREQUAL "")
        string(APPEND FINDING "    Instead: ${INSTEAD}\n")
    elseif(ARGC EQUAL 9)
        string(APPEND FINDING "    Instead: ${ARGV8}\n")
    elseif(ARGC GREATER 9)
        string(APPEND FINDING "    Do one of these, the best first:\n")
        math(EXPR LAST "${ARGC} - 1")
        foreach(INDEX RANGE 8 ${LAST})
            math(EXPR NUMBER "${INDEX} - 7")
            string(APPEND FINDING "      ${NUMBER}. ${ARGV${INDEX}}\n")
        endforeach()
    endif()
    set(${OUT_VAR} "${FINDING}" PARENT_SCOPE)
endfunction()

# Sets OUT_VAR to the record of FINDING, which is about VALUE of SUBJECT. A
# warning also says how to accept it in ACCEPTED_NAME, the file for that.
function(_arch_record OUT_VAR LEVEL RULE SUBJECT VALUE FINDING ACCEPTED_NAME)
    string(TOLOWER "${RULE}" RULE)
    string(REPLACE "_" "-" RULE "${RULE}")
    foreach(PART SUBJECT VALUE)
        string(REPLACE "|" "/" ${PART} "${${PART}}")
        string(REPLACE ";" "," ${PART} "${${PART}}")
        string(REPLACE "\n" " " ${PART} "${${PART}}")
        string(STRIP "${${PART}}" ${PART})
    endforeach()
    if("${LEVEL}" STREQUAL "WARN")
        string(APPEND FINDING
            "    To keep it, add this to ${ACCEPTED_NAME}, with the reason:\n"
            "      ${RULE} | ${SUBJECT} | ${VALUE} | <why it is right here>\n")
    endif()
    set(${OUT_VAR} "${_ARCH_SEPARATOR}${LEVEL}${RULE}|${SUBJECT}|${VALUE}\n${FINDING}"
        PARENT_SCOPE)
endfunction()

# Sets OUT_VAR to the record of a warning that some rules can't be checked. SUBJECT is
# what is in the way. Like any other, it can be accepted.
function(_arch_record_unchecked OUT_VAR SUBJECT PLACE TEXT FIX ACCEPTED_NAME)
    _arch_format(FINDING WARN "${PLACE}" "${TEXT}" unchecked "" ""
        "a rule that isn't checked looks as if everything were fine."
        "${FIX}"
        "Accept it, if another build of the project does check them.")
    _arch_record(RECORD WARN unchecked "${SUBJECT}" "" "${FINDING}" "${ACCEPTED_NAME}")
    set(${OUT_VAR} "${RECORD}" PARENT_SCOPE)
endfunction()

# Takes the first record off TEXT_VAR, and sets the others to its parts.
function(_arch_take_finding TEXT_VAR LEVEL_VAR KEY_VAR FINDING_VAR)
    string(SUBSTRING "${${TEXT_VAR}}" 1 4 LEVEL)
    string(SUBSTRING "${${TEXT_VAR}}" 5 -1 REST)
    string(FIND "${REST}" "\n" KEY_END)
    string(SUBSTRING "${REST}" 0 ${KEY_END} KEY)
    math(EXPR KEY_END "${KEY_END} + 1")
    string(SUBSTRING "${REST}" ${KEY_END} -1 REST)
    set(${KEY_VAR} "${KEY}" PARENT_SCOPE)
    string(FIND "${REST}" "${_ARCH_SEPARATOR}" END)
    string(SUBSTRING "${REST}" 0 ${END} FINDING)
    if(END EQUAL -1)
        set(REST "")
    else()
        string(SUBSTRING "${REST}" ${END} -1 REST)
    endif()
    set(${TEXT_VAR} "${REST}" PARENT_SCOPE)
    set(${LEVEL_VAR} "${LEVEL}" PARENT_SCOPE)
    set(${FINDING_VAR} "${FINDING}" PARENT_SCOPE)
endfunction()

# The last thing printed whenever there are warnings.
function(_arch_close)
    message(NOTICE "DO NOT IGNORE WARNINGS: Either fix or suppress them but YOU MUST JUSTIFY YOUR CHOICE")
endfunction()

# Escapes what has a meaning in regular expressions, except for *.
function(_arch_escape OUT_VAR TEXT)
    string(REGEX REPLACE "([][+.?^$()|\\\\])" "\\\\\\1" TEXT "${TEXT}")
    set(${OUT_VAR} "${TEXT}" PARENT_SCOPE)
endfunction()

# Keeps those of the paths in LIST_VAR that end in /TEXT.
function(_arch_filter_ending LIST_VAR TEXT)
    _arch_escape(PATTERN "${TEXT}")
    string(REPLACE "*" "\\*" PATTERN "${PATTERN}")
    set(FOUND ${${LIST_VAR}})
    list(FILTER FOUND INCLUDE REGEX "/${PATTERN}$")
    set(${LIST_VAR} "${FOUND}" PARENT_SCOPE)
endfunction()

# Sets OUT_VAR to the identifier in NAME, a function or variable as objdump -C prints
# it, or to nothing if it has none, such as an operator. That is once in
# audio::mix(int)::once, and mix in audio::mix(int).
function(_arch_identifier OUT_VAR NAME)
    # Compilers add these to variables inside functions: calls.0 or use.calls.
    string(REGEX REPLACE "\\.[0-9]+$" "" NAME "${NAME}")
    string(REGEX REPLACE "\\[abi:[^]]*\\]" "" NAME "${NAME}")
    if(NOT "${NAME}" MATCHES "(^|[:.])[A-Za-z_][A-Za-z0-9_]*$")
        string(REPLACE "(anonymous namespace)::" "" NAME "${NAME}")
        string(REGEX REPLACE "[(].*$" "" NAME "${NAME}")
        string(REGEX REPLACE "<.*>$" "" NAME "${NAME}")
    endif()
    set(${OUT_VAR} "" PARENT_SCOPE)
    # The last match is the one that sets CMAKE_MATCH_2.
    if(NOT "${NAME}" MATCHES "operator[^:]*$" AND "${NAME}" MATCHES "(^|[:. ])([A-Za-z_][A-Za-z0-9_]*)$")
        set(${OUT_VAR} "${CMAKE_MATCH_2}" PARENT_SCOPE)
    endif()
endfunction()

# Sets OUT_VAR to the functions after it as policies about who may use what see them:
# ()<name>, without parameters.
function(_arch_function_names OUT_VAR)
    set(NAMES ${ARGN})
    list(TRANSFORM NAMES REPLACE "[(]anonymous namespace[)]" "{anonymous}")
    list(TRANSFORM NAMES REPLACE "operator[(][)]" "operator{}")
    list(TRANSFORM NAMES REPLACE "[(].*$" "")
    list(TRANSFORM NAMES REPLACE "[|]" "/")
    list(TRANSFORM NAMES PREPEND "()")
    list(REMOVE_DUPLICATES NAMES)
    set(${OUT_VAR} "${NAMES}" PARENT_SCOPE)
endfunction()

# Sets NUMBER_VAR to the first line of FILE that has the word NAME, and LINE_VAR to
# its text up to there. Lines that start like a comment only count if there is no
# other. NUMBER_VAR is 0 if there is none.
function(_arch_find_line NUMBER_VAR LINE_VAR FILE NAME)
    set(${NUMBER_VAR} 0 PARENT_SCOPE)
    set(${LINE_VAR} "" PARENT_SCOPE)
    if("${NAME}" STREQUAL "" OR NOT EXISTS "${FILE}")
        return()
    endif()
    file(READ "${FILE}" CONTENT)
    set(CONTENT "\n${CONTENT}\n")
    string(REGEX MATCH "\n[ \t]*([^ \t\n/*][^\n]*[^A-Za-z0-9_\n]|)${NAME}[^A-Za-z0-9_]" LINE "${CONTENT}")
    if("${LINE}" STREQUAL "")
        string(REGEX MATCH "\n([^\n]*[^A-Za-z0-9_\n]|)${NAME}[^A-Za-z0-9_]" LINE "${CONTENT}")
    endif()
    if("${LINE}" STREQUAL "")
        return()
    endif()
    string(FIND "${CONTENT}" "${LINE}" AT)
    string(SUBSTRING "${CONTENT}" 0 ${AT} BEFORE)
    string(REGEX REPLACE "[^\n]+" "" BEFORE "${BEFORE}")
    string(LENGTH "${BEFORE}" NUMBER)
    math(EXPR NUMBER "${NUMBER} + 1")
    set(${NUMBER_VAR} ${NUMBER} PARENT_SCOPE)
    set(${LINE_VAR} "${LINE}" PARENT_SCOPE)
endfunction()

# ---- Compiling a file --------------------------------------------------------
#
# CONFIG describes the subsystem that the file belongs to:
#
#   SUBSYSTEM, LIBRARY, DEPENDS, PRIVATE_DEPENDS
#   OBJDUMP, SYMBOLS_DIR     what lists the symbols, and where they are kept for
#                            architectureSymbols.cmake
#   USERS                    the subsystems that depend on it, also through others
#   VIA_<subsystem>          one of DEPENDS that uses that subsystem
#   HEADERS_ALONE            whether headers are also compiled on their own
#   RULE_<rule>_{RULE,LEVEL,WHY,INSTEAD}
#   ROW_COUNT, ROW_<n>_...   policies about who may use what
#   SOURCE_DIR, BUILD_DIR, FINDINGS_DIR, HEADERS_FILE, WARNINGS_AS_ERRORS
#   ACCEPTED_NAME, ACCEPTED_FILE, KNOWN_FILE  see architectureCheck.cmake
#
# HEADERS_FILE has the files of all the subsystems:
#
#   OWNER_OF_<path>          <subsystem>|<public, shared, private or source>
#   DIR_OWNER_<directory>    the subsystem with files in it, or * for several
#   LIBRARY_OF_<subsystem>
#   LISTED_HEADERS
#
# CHECKED_HEADER_<path> and CHECKED_RULE_<path>, in CONFIG, are set for sources
# that only include one header, to see whether it compiles on its own.

# Ends the script as failed.
macro(fail)
    if(CMAKE_VERSION VERSION_GREATER_EQUAL 3.29)
        cmake_language(EXIT 1)
    endif()
    message(FATAL_ERROR "Stopped by the compiler or the architecture policies")
endmacro()

# Takes the first line off TEXT_VAR.
function(_arch_take_line TEXT_VAR LINE_VAR)
    string(FIND "${${TEXT_VAR}}" "\n" END)
    string(SUBSTRING "${${TEXT_VAR}}" 0 ${END} LINE)
    if(END EQUAL -1)
        set(REST "")
    else()
        math(EXPR END "${END} + 1")
        string(SUBSTRING "${${TEXT_VAR}}" ${END} -1 REST)
    endif()
    set(${TEXT_VAR} "${REST}" PARENT_SCOPE)
    set(${LINE_VAR} "${LINE}" PARENT_SCOPE)
endfunction()

# Sets OUT_VAR to the findings in TEXT, without explanations that an earlier one of the
# same rule and level has given already.
function(_arch_explain_once OUT_VAR TEXT)
    set(SHOWN "")
    set(KIND "")
    set(PART "")
    set(HAS_MORE TRUE)
    while(HAS_MORE)
        if("${TEXT}" STREQUAL "")
            set(HAS_MORE FALSE)
        endif()
        _arch_take_line(TEXT LINE)
        if(NOT HAS_MORE OR "${LINE}" MATCHES "^(    )?[^ ]")
            string(MD5 HASH "${KIND}${PART}")
            if(NOT "${PART}" MATCHES "^    (Why|Instead|Do one of these)" OR NOT DEFINED GIVEN_${HASH})
                string(APPEND SHOWN "${PART}")
            endif()
            set(GIVEN_${HASH} TRUE)
            set(PART "")
        endif()
        if("${LINE}" MATCHES ": (error|warning|note): .*(\\[[a-z-]+\\])$" AND NOT "${LINE}" MATCHES "^ ")
            string(REGEX REPLACE "^.*: (error|warning|note): .*(\\[[a-z-]+\\])$" "\\1\\2" KIND "${LINE}")
        endif()
        if(HAS_MORE)
            string(APPEND PART "${LINE}\n")
        endif()
    endwhile()
    set(${OUT_VAR} "${SHOWN}" PARENT_SCOPE)
endfunction()

# Prints the findings in TEXT, which stop the build. The check script reads them from the
# files instead, so that its log only has what others say.
function(_arch_print_errors TEXT)
    if(NOT DEFINED ENV{ARCHITECTURE_QUIET})
        _arch_explain_once(TEXT "${TEXT}")
        message(NOTICE "${TEXT}")
    endif()
endfunction()

# Reads the compiler's command line from after --. Sets COMMAND_CODE to it as
# CMake code, which keeps every character of the arguments as it is, and
# PREPROCESS_CODE to one that only prints the preprocessed source.
macro(read_command)
    set(COMMAND_CODE "")
    set(PREPROCESS_CODE "")
    set(COMPILED_SOURCE "")
    set(OBJECT "")
    set(DEPFILE "")
    set(QUOTE_DIRS)
    set(INCLUDE_DIRS)
    set(SYSTEM_DIRS)
    set(PREVIOUS "")
    set(IN_COMMAND FALSE)
    math(EXPR LAST_ARGUMENT "${CMAKE_ARGC} - 1")
    foreach(INDEX RANGE ${LAST_ARGUMENT})
        set(ARGUMENT "${CMAKE_ARGV${INDEX}}")
        if(NOT IN_COMMAND)
            if("${ARGUMENT}" STREQUAL "--")
                set(IN_COMMAND TRUE)
            endif()
            continue()
        endif()
        string(APPEND COMMAND_CODE " [=====[${ARGUMENT}]=====]")
        if("${ARGUMENT}" STREQUAL "-c")
            string(APPEND PREPROCESS_CODE " -E -dI")
        elseif(NOT "${ARGUMENT}" MATCHES "^-(o|MD|MMD|MF|MT|MQ)$"
               AND NOT "${PREVIOUS}" MATCHES "^-(o|MF|MT|MQ)$")
            string(APPEND PREPROCESS_CODE " [=====[${ARGUMENT}]=====]")
        endif()
        if("${PREVIOUS}" STREQUAL "-c")
            set(COMPILED_SOURCE "${ARGUMENT}")
        elseif("${PREVIOUS}" STREQUAL "-o")
            set(OBJECT "${ARGUMENT}")
        elseif("${PREVIOUS}" STREQUAL "-MF")
            set(DEPFILE "${ARGUMENT}")
        elseif("${PREVIOUS}" STREQUAL "-iquote")
            list(APPEND QUOTE_DIRS "${ARGUMENT}")
        elseif("${PREVIOUS}" STREQUAL "-I")
            list(APPEND INCLUDE_DIRS "${ARGUMENT}")
        elseif("${PREVIOUS}" STREQUAL "-isystem")
            list(APPEND SYSTEM_DIRS "${ARGUMENT}")
        elseif("${ARGUMENT}" MATCHES "^-I(.+)$")
            list(APPEND INCLUDE_DIRS "${CMAKE_MATCH_1}")
        elseif("${ARGUMENT}" MATCHES "^-isystem(.+)$")
            list(APPEND SYSTEM_DIRS "${CMAKE_MATCH_1}")
        endif()
        set(PREVIOUS "${ARGUMENT}")
    endforeach()
endmacro()

# Sets PATH_VAR to the file that FILE includes as TEXT, or to nothing if it
# isn't in the directories on the command line. MARK is < or ".
function(resolve_include PATH_VAR FILE MARK TEXT)
    set(DIRS ${INCLUDE_DIRS} ${SYSTEM_DIRS})
    if("${MARK}" STREQUAL "\"")
        cmake_path(GET FILE PARENT_PATH OWN_DIR)
        list(PREPEND DIRS "${OWN_DIR}" ${QUOTE_DIRS})
    endif()
    if(IS_ABSOLUTE "${TEXT}")
        set(DIRS "/")
    endif()
    set(${PATH_VAR} "" PARENT_SCOPE)
    foreach(DIR IN LISTS DIRS)
        set(FOUND "${TEXT}")
        cmake_path(ABSOLUTE_PATH FOUND BASE_DIRECTORY "${DIR}")
        if(EXISTS "${FOUND}")
            cmake_path(ABSOLUTE_PATH FOUND NORMALIZE)
            set(${PATH_VAR} "${FOUND}" PARENT_SCOPE)
            return()
        endif()
    endforeach()
endfunction()

# Sets OWNER_VAR to the subsystem, or the target in OUTSIDE, that PATH belongs to,
# and KIND_VAR to public, shared, private or source. A file that none lists belongs
# to the one that has files in its directory, or the nearest one above it. If
# several subsystems have, the owner is * instead. It is empty for files that are
# none of ours, such as what is in a submodule below a directory of a target.
function(classify OWNER_VAR KIND_VAR PATH)
    set(OWNER "")
    set(KIND private)
    if(DEFINED "OWNER_OF_${PATH}")
        string(REPLACE "|" ";" ENTRY "${OWNER_OF_${PATH}}")
        list(GET ENTRY 0 OWNER)
        list(GET ENTRY 1 KIND)
    elseif(NOT "${PATH}" STREQUAL "")
        cmake_path(IS_PREFIX SOURCE_DIR "${PATH}" IN_PROJECT)
        cmake_path(IS_PREFIX BUILD_DIR "${PATH}" IN_BUILD)
        set(DIR "${PATH}")
        while(IN_PROJECT AND NOT IN_BUILD AND "${OWNER}" STREQUAL ""
              AND NOT "${DIR}" STREQUAL "${SOURCE_DIR}")
            cmake_path(GET DIR PARENT_PATH DIR)
            set(OWNER "${DIR_OWNER_${DIR}}")
        endwhile()
        if(NOT "${OWNER}" STREQUAL "" AND OWNER IN_LIST OUTSIDE)
            set(DIR "${PATH}")
            while(NOT "${DIR}" STREQUAL "${SOURCE_DIR}")
                cmake_path(GET DIR PARENT_PATH DIR)
                if(NOT "${DIR}" STREQUAL "${SOURCE_DIR}" AND EXISTS "${DIR}/.git")
                    set(OWNER "")
                    break()
                endif()
            endwhile()
        endif()
    endif()
    set(${OWNER_VAR} "${OWNER}" PARENT_SCOPE)
    set(${KIND_VAR} "${KIND}" PARENT_SCOPE)
endfunction()

# ---- Policies for paths ------------------------------------------------------
#
# The pattern of a PATHS policy is relative to the project, and may end in *, which
# also matches /. arch_policy() and behaviour_policy() both use these.

# Stops if PATTERN can't be one. CALL is the policy that has it, and NEXT what comes
# after it there.
function(_arch_check_pattern CALL PATTERN NEXT)
    if("${NEXT}" MATCHES "[*/]")
        message(FATAL_ERROR "${CALL}: PATHS takes one pattern. Give ${NEXT} a policy of its own.")
    elseif("${PATTERN}" MATCHES "[*].")
        message(FATAL_ERROR "${CALL}: a pattern can only have * at its end")
    elseif(IS_ABSOLUTE "${PATTERN}" OR "${PATTERN}" MATCHES "(^|/)[.][.](/|$)")
        message(FATAL_ERROR "${CALL}: a pattern is relative to the project, and stays in it")
    elseif("${PATTERN}" MATCHES "/$")
        message(FATAL_ERROR "${CALL}: that is a directory, so write ${PATTERN}* for what is in it")
    endif()
endfunction()

# Sets OUT_VAR to whether PATTERN matches PATH, which is relative to the project.
function(_arch_path_covers OUT_VAR PATTERN PATH)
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

# Sets OUT_VAR to the longest of the patterns after it, or to nothing if there are none.
# A whole path is longer than the same text with * after it.
function(_arch_find_longest OUT_VAR)
    set(BEST "")
    set(BEST_LENGTH -1)
    foreach(PATTERN IN LISTS ARGN)
        string(REGEX REPLACE "[*]$" "" TEXT "${PATTERN}")
        string(LENGTH "${TEXT}" LENGTH)
        math(EXPR LENGTH "2 * ${LENGTH}")
        if("${TEXT}" STREQUAL "${PATTERN}")
            math(EXPR LENGTH "${LENGTH} + 1")
        endif()
        if(LENGTH GREATER BEST_LENGTH)
            set(BEST "${PATTERN}")
            set(BEST_LENGTH ${LENGTH})
        endif()
    endforeach()
    set(${OUT_VAR} "${BEST}" PARENT_SCOPE)
endfunction()

# Sets OUT_VAR to the owners of the files that PATTERN can match, with "-" for those of
# no single one. OWNED_FILES and OWNED_DIRS are the files and directories that classify()
# knows of.
function(_arch_find_reach OUT_VAR PATTERN)
    string(REGEX REPLACE "[*]$" "" START "${PATTERN}")
    set(PLACES "${SOURCE_DIR}/${START}")
    if(NOT "${START}" STREQUAL "${PATTERN}")
        # Some file that starts like this, and what is further in.
        set(PLACES "${SOURCE_DIR}/${START}x")
        foreach(PLACE IN LISTS OWNED_DIRS OWNED_FILES)
            cmake_path(RELATIVE_PATH PLACE BASE_DIRECTORY "${SOURCE_DIR}"
                OUTPUT_VARIABLE RELATIVE)
            if(PLACE IN_LIST OWNED_DIRS)
                string(APPEND RELATIVE "/")
                set(PLACE "${PLACE}/x")
            endif()
            _arch_path_covers(IS_MATCH "${PATTERN}" "${RELATIVE}")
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

# Sets OUT_VAR to the number of the PATHS policy about RULE that holds in FILE, or to
# nothing. PATHS_FOR_<rule> are the numbers of those about it, and PATH_<n>_NAME are
# their patterns.
function(_arch_find_path_policy OUT_VAR RULE FILE)
    set(${OUT_VAR} "" PARENT_SCOPE)
    if("${PATHS_FOR_${RULE}}" STREQUAL "")
        return()
    endif()
    if(IS_ABSOLUTE "${FILE}")
        cmake_path(RELATIVE_PATH FILE BASE_DIRECTORY "${SOURCE_DIR}")
    endif()
    set(PATTERNS)
    foreach(NUMBER IN LISTS "PATHS_FOR_${RULE}")
        _arch_path_covers(IS_MATCH "${PATH_${NUMBER}_NAME}" "${FILE}")
        if(IS_MATCH)
            list(APPEND PATTERNS "${PATH_${NUMBER}_NAME}")
            set("NUMBER_OF_${PATH_${NUMBER}_NAME}" ${NUMBER})
        endif()
    endforeach()
    _arch_find_longest(PATTERN ${PATTERNS})
    if(NOT "${PATTERN}" STREQUAL "")
        set(${OUT_VAR} "${NUMBER_OF_${PATTERN}}" PARENT_SCOPE)
    endif()
endfunction()

# Sets OUT_VAR to the start of the names of the variables of the policy about RULE that
# holds in FILE. That is WIDE, the one for whoever owns the file, unless a PATHS policy
# matches it, which is narrower.
function(_arch_policy_in OUT_VAR WIDE RULE FILE)
    set(${OUT_VAR} "${WIDE}" PARENT_SCOPE)
    _arch_find_path_policy(NUMBER ${RULE} "${FILE}")
    if("${NUMBER}" STREQUAL "")
        return()
    endif()
    set(PREFIX "PATH_${NUMBER}_OVER_${WIDE}")
    foreach(KEY LEVEL LIMIT HARD_LEVEL HARD_LIMIT HELPERS WHY INSTEAD CALL)
        set(${PREFIX}_${KEY} "${PATH_${NUMBER}_${KEY}}" PARENT_SCOPE)
    endforeach()
    set(${PREFIX}_RULE ${RULE} PARENT_SCOPE)
    set(IS_FINAL "${PATH_${NUMBER}_IS_FINAL}")
    if("${${WIDE}_IS_FINAL}")
        set(IS_FINAL TRUE)
    endif()
    set(${PREFIX}_IS_FINAL "${IS_FINAL}" PARENT_SCOPE)
    set(${OUT_VAR} "${PREFIX}" PARENT_SCOPE)
endfunction()

# Sets OUT_VAR to whether the compiler gets to see that FILE includes TEXT. It
# doesn't if an #if leaves the line out, or a comment. If the source doesn't
# compile, it is whether the compiler can't find TEXT. Preprocessing the source
# again is slow, so this is only for when there is something to report.
function(is_active OUT_VAR FILE TEXT)
    get_property(HAS_RUN GLOBAL PROPERTY HAS_PREPROCESSED)
    if(NOT HAS_RUN)
        set_property(GLOBAL PROPERTY HAS_PREPROCESSED TRUE)
        cmake_language(EVAL CODE
            "execute_process(COMMAND ${PREPROCESS_CODE} OUTPUT_VARIABLE OUTPUT ERROR_VARIABLE PROBLEMS)")
        set_property(GLOBAL PROPERTY PREPROCESSOR_PROBLEMS "${PROBLEMS}")
        # Lines like # 1 "file.h" say which file the ones after them are from.
        string(REGEX MATCHALL
            "\n#( [0-9]+ \"[^\"\n]*\"|include(_next)? *[<\"][^<>\"\n]*[>\"])" LINES "\n${OUTPUT}")
        set(CURRENT "")
        foreach(LINE IN LISTS LINES)
            if("${LINE}" MATCHES "^\n# [0-9]+ \"(.*)\"$")
                set(CURRENT "${CMAKE_MATCH_1}")
            elseif("${LINE}" MATCHES "[<\"](.*)[>\"]$")
                set(INCLUDED "${CMAKE_MATCH_1}")
                cmake_path(ABSOLUTE_PATH CURRENT NORMALIZE OUTPUT_VARIABLE INCLUDER)
                set_property(GLOBAL PROPERTY "ACTIVE_${INCLUDER}_${INCLUDED}" TRUE)
            endif()
        endforeach()
    endif()
    if(HAS_COMPILED)
        get_property(IS_KNOWN GLOBAL PROPERTY "ACTIVE_${FILE}_${TEXT}")
    else()
        get_property(PROBLEMS GLOBAL PROPERTY PREPROCESSOR_PROBLEMS)
        set(IS_KNOWN FALSE)
        string(FIND "${PROBLEMS}" "${TEXT}" AT)
        if(NOT AT EQUAL -1)
            set(IS_KNOWN TRUE)
        endif()
    endif()
    set(${OUT_VAR} "${IS_KNOWN}" PARENT_SCOPE)
endfunction()

# Keeps FINDING, and prints it later if LEVEL stops the build. A file for VALUE is
# given by its path in the project.
function(keep_finding LEVEL RULE SUBJECT VALUE FINDING)
    if(IS_ABSOLUTE "${VALUE}")
        cmake_path(RELATIVE_PATH VALUE BASE_DIRECTORY "${SOURCE_DIR}")
    endif()
    _arch_record(RECORD "${LEVEL}" "${RULE}" "${SUBJECT}" "${VALUE}" "${FINDING}"
        "${ACCEPTED_NAME}")
    set_property(GLOBAL APPEND_STRING PROPERTY FINDINGS "${RECORD}")
    set(IS_ERROR FALSE)
    if("${LEVEL}" STREQUAL "FAIL")
        set(IS_ERROR TRUE)
    elseif("${LEVEL}" STREQUAL "WARN" AND WARNINGS_AS_ERRORS)
        include("${CMAKE_CURRENT_FUNCTION_LIST_DIR}/architectureCheck.cmake")
        _arch_read_accepted("${ACCEPTED_FILE}" "${ACCEPTED_NAME}")
        include("${KNOWN_FILE}" OPTIONAL)
        _arch_take_finding(RECORD LEVEL KEY FINDING)
        _arch_find_state(STATE "${KEY}")
        if("${STATE}" STREQUAL "open")
            set(IS_ERROR TRUE)
        endif()
    endif()
    if(IS_ERROR)
        set_property(GLOBAL APPEND_STRING PROPERTY ERRORS "${FINDING}")
    endif()
endfunction()

# add_finding(<policy> <used> <text> <default why> <fixes...>)
#
# Adds a finding about LINE of FILE, which includes INCLUDED_AS, unless that file
# has one for the same policy and what it uses. <policy> is the start of the names
# of the policy's variables.
function(add_finding POLICY USED_NAME TEXT WHY_DEFAULT)
    set(LEVEL "${${POLICY}_LEVEL}")
    get_property(IS_KNOWN GLOBAL PROPERTY "FOUND_${POLICY}_${FILE}_${USED_NAME}")
    if("${LEVEL}" STREQUAL "OFF" OR IS_KNOWN)
        return()
    endif()
    is_active(IS_ACTIVE "${FILE}" "${INCLUDED_AS}")
    if(NOT IS_ACTIVE)
        return()
    endif()
    set_property(GLOBAL PROPERTY "FOUND_${POLICY}_${FILE}_${USED_NAME}" TRUE)

    string(FIND "${CONTENT}" "${LINE}" AT)
    string(SUBSTRING "${CONTENT}" 0 ${AT} BEFORE)
    string(REGEX MATCHALL "\n" BEFORE "${BEFORE}")
    list(LENGTH BEFORE NUMBER)
    math(EXPR NUMBER "${NUMBER} + 1")
    cmake_path(RELATIVE_PATH FILE BASE_DIRECTORY "${SOURCE_DIR}" OUTPUT_VARIABLE PLACE)
    _arch_format(FINDING "${LEVEL}" "${PLACE}:${NUMBER}" "${TEXT}"
        "${${POLICY}_RULE}" "${${POLICY}_WHY}" "${${POLICY}_INSTEAD}"
        "${WHY_DEFAULT}" ${ARGN})
    keep_finding("${LEVEL}" "${${POLICY}_RULE}" "${SUBSYSTEM}" "${USED_NAME}" "${FINDING}")
endfunction()

# Checks that TEXT, which FILE includes, doesn't go up from a directory and isn't a whole
# path. Only those can lead out of a subsystem without a directory that CMake knows of.
# OWNER is whose the header is. What the build makes may use any path.
function(check_include_path)
    cmake_path(IS_PREFIX BUILD_DIR "${FILE}" IN_BUILD)
    # Any target outside subsystems may compile the files of another one.
    if(IS_OUTSIDE AND FILE_OWNER IN_LIST OUTSIDE)
        set(SUBSYSTEM "${FILE_OWNER}")
    endif()
    if(IN_BUILD OR NOT "${FILE_OWNER}" STREQUAL "${SUBSYSTEM}"
       OR (NOT IS_ABSOLUTE "${TEXT}" AND NOT "${TEXT}" MATCHES "(^|[/\\])[.][.]([/\\]|$)"))
        return()
    endif()
    if("${OWNER}" STREQUAL "${SUBSYSTEM}")
        set(FIXES
            "Include it by its path from an include directory of ${SUBSYSTEM}. target_include_directories(${SUBSYSTEM} PRIVATE <dir>) adds one for private headers.")
    elseif("${OWNER}" MATCHES "^([*]?)$")
        set(FIXES
            "Move it to the subsystem that it belongs to. If several need it, make it a public header of one that they depend on."
            "If it is from outside the project, give it a target with its include directory, add that to the DEPENDS of ${SUBSYSTEM}, and include it by its path from there.")
    else()
        set(FIXES
            "Include a public header of ${OWNER} by its path from the include directory, with ${OWNER} in the DEPENDS of ${SUBSYSTEM}.")
    endif()
    set(WHY "such a path can lead to any file, whether or not ${SUBSYSTEM} says that it depends on it.")
    if(IS_OUTSIDE)
        set(WHY "such a path can lead to any file, whether or not ${SUBSYSTEM} links to what it is part of.")
        if("${OWNER}" STREQUAL "${SUBSYSTEM}")
            # The first one holds.
        elseif("${OWNER}" MATCHES "^([*]?)$")
            set(FIXES
                "Move it to a directory of the project that ${SUBSYSTEM} includes from, and include it by its path from there."
                "If it is from outside the project, give it a target with its include directory, link ${SUBSYSTEM} to that, and include it by its path from there.")
        else()
            set(FIXES
                "Include a header of ${OWNER} by its path from the include directory, and link ${SUBSYSTEM} to ${OWNER}.")
        endif()
    endif()
    _arch_policy_in(INCLUDE_POLICY RULE_PARENT_INCLUDE PARENT_INCLUDE "${FILE}")
    add_finding(${INCLUDE_POLICY} "${TEXT}"
        "${FILE_NAME} includes ${TEXT}, which goes around the include directories"
        "${WHY}"
        ${FIXES})
endfunction()

# Checks that FILE may include TEXT, a header at PATH that belongs to OWNER as
# KIND. FILE_KIND is what FILE itself is.
function(check_owner)
    if("${OWNER}" STREQUAL "*")
        add_finding(RULE_UNOWNED_HEADER "${PATH}"
            "${TEXT} belongs to no subsystem"
            "nothing checks who may use a header that no subsystem owns."
            "List it in the PUBLIC_HEADERS or SHARED_HEADERS of the subsystem that owns it, or in its SOURCES if it is private.")
        return()
    endif()

    set(OWNER_LIBRARY "${LIBRARY_OF_${OWNER}}")
    set(IS_HIDDEN FALSE)
    if("${KIND}" MATCHES "^(private|source)$")
        set(IS_HIDDEN TRUE)
    endif()
    set(MOVE_INCLUDE "Move the #include to the sources, and declare only what ${FILE_NAME} needs.")

    if("${OWNER}" STREQUAL "${SUBSYSTEM}")
        # A header that others can use has to lead only to ones that they can.
        if(("${FILE_KIND}" STREQUAL "public" AND NOT "${KIND}" STREQUAL "public")
           OR ("${FILE_KIND}" STREQUAL "shared" AND IS_HIDDEN))
            add_finding(RULE_PRIVATE_HEADER "${PATH}"
                "${FILE_NAME} is ${FILE_KIND}, but includes ${TEXT}, which is ${KIND}"
                "everyone who includes ${FILE_NAME} then depends on details that ${SUBSYSTEM} means to hide."
                "${MOVE_INCLUDE}"
                "Make ${TEXT} ${FILE_KIND} too, if others really need what is in it.")
        endif()
    elseif(IS_HIDDEN)
        add_finding(RULE_PRIVATE_HEADER "${PATH}"
            "${SUBSYSTEM} uses ${TEXT}, which is private to ${OWNER}"
            "${OWNER} can't change its own details if others rely on them."
            "Use what the public headers of ${OWNER} offer."
            "Have ${OWNER} offer what is missing, as a small function that says what it is for."
            "List ${TEXT} in the PUBLIC_HEADERS or SHARED_HEADERS of ${OWNER}, if all of it is meant for others.")
    elseif("${KIND}" STREQUAL "shared" AND NOT "${LIBRARY}" STREQUAL "${OWNER_LIBRARY}")
        add_finding(RULE_PRIVATE_HEADER "${PATH}"
            "${SUBSYSTEM} uses ${TEXT}, which ${OWNER} only shares within ${OWNER_LIBRARY}"
            "shared headers are details of ${OWNER_LIBRARY}, which it can't change if others rely on them."
            "Use what the public headers of ${OWNER_LIBRARY} offer."
            "Move ${TEXT} to the PUBLIC_HEADERS of ${OWNER}, if it is meant for users of ${OWNER_LIBRARY}.")
    elseif(NOT OWNER IN_LIST DEPENDS AND NOT OWNER IN_LIST PRIVATE_DEPENDS)
        set(SOURCE_OF_IT "a subsystem that")
        if(VIA_${OWNER})
            set(SOURCE_OF_IT "${VIA_${OWNER}}, which")
        endif()
        set(FIXES
            "Get what it needs from ${SOURCE_OF_IT} ${SUBSYSTEM} already depends on."
            "Move the code that needs ${OWNER} to a subsystem that may use it.")
        if(OWNER IN_LIST USERS)
            list(PREPEND FIXES
                "Have the caller pass in what ${SUBSYSTEM} needs. ${OWNER} already depends on ${SUBSYSTEM}, so adding it to the DEPENDS would make a loop.")
        else()
            list(APPEND FIXES
                "Add ${OWNER} to the DEPENDS of ${SUBSYSTEM}, or to PRIVATE_DEPENDS if only its sources need it, if ${SUBSYSTEM} really should know about it.")
        endif()
        add_finding(RULE_UNDECLARED_DEPENDENCY "${OWNER}"
            "${SUBSYSTEM} uses ${OWNER}, which is not in its DEPENDS"
            "hidden dependencies make a subsystem hard to change or test on its own."
            ${FIXES})
    elseif("${FILE_KIND}" MATCHES "^(public|shared)$" AND NOT OWNER IN_LIST DEPENDS)
        add_finding(RULE_UNDECLARED_DEPENDENCY "${OWNER}"
            "${FILE_NAME} is ${FILE_KIND}, but uses ${OWNER}, which is only in the PRIVATE_DEPENDS of ${SUBSYSTEM}"
            "everyone who includes ${FILE_NAME} then depends on ${OWNER} too."
            "${MOVE_INCLUDE}"
            "Move ${OWNER} to the DEPENDS of ${SUBSYSTEM}, if its users have to see it.")
    elseif("${FILE_KIND}" STREQUAL "public" AND "${KIND}" STREQUAL "shared")
        add_finding(RULE_PRIVATE_HEADER "${PATH}"
            "${FILE_NAME} is public, but includes ${TEXT}, which ${OWNER} only shares within ${LIBRARY}"
            "users of ${LIBRARY} then depend on its details."
            "${MOVE_INCLUDE}"
            "Move ${TEXT} to the PUBLIC_HEADERS of ${OWNER}, if users of ${LIBRARY} need what is in it.")
    endif()
endfunction()

# Checks the same #include against the policies about who may use what. Those
# between whole subsystems have been checked while configuring.
function(check_rows)
    cmake_path(RELATIVE_PATH FILE BASE_DIRECTORY "${SOURCE_DIR}" OUTPUT_VARIABLE USER)
    set(USED "")
    if(NOT "${PATH}" STREQUAL "")
        cmake_path(RELATIVE_PATH PATH BASE_DIRECTORY "${SOURCE_DIR}" OUTPUT_VARIABLE USED)
    endif()
    set(USED "${OWNER}|${USED}|${TEXT}")
    foreach(NUMBER RANGE 1 ${ROW_COUNT})
        set(ROW "ROW_${NUMBER}")
        if((NOT "${${ROW}_USER}" STREQUAL "" AND NOT "${USER}" MATCHES "${${ROW}_USER}")
           OR (NOT "${${ROW}_USER_EXCEPT}" STREQUAL "" AND "${USER}" MATCHES "${${ROW}_USER_EXCEPT}")
           OR NOT "${USED}" MATCHES "${${ROW}_USED}"
           OR (NOT "${${ROW}_EXCEPT}" STREQUAL "" AND "${USED}" MATCHES "${${ROW}_EXCEPT}"))
            continue()
        endif()
        add_finding(${ROW} "${TEXT}"
            "${FILE_NAME} uses ${TEXT}, but ${${ROW}_TEXT}"
            "the project's policies rule it out."
            "Have the caller pass in what this code needs."
            "Move the code to a part of the project that may use ${TEXT}."
            "${${ROW}_ALLOW}")
    endforeach()
endfunction()

# Checks what the compiled file includes, and what the subsystem's own headers
# that it reaches include. Public and shared headers are left out if they are
# compiled on their own as well, so that each is reported once.
function(check_includes)
    set(QUEUE "${COMPILED_SOURCE}")
    set(QUEUED "${COMPILED_SOURCE}")
    while(NOT "${QUEUE}" STREQUAL "")
        list(POP_FRONT QUEUE FILE)
        classify(FILE_OWNER FILE_KIND "${FILE}")
        cmake_path(GET FILE FILENAME FILE_NAME)
        file(READ "${FILE}" CONTENT)
        string(REGEX MATCHALL
            "(^|\n)[ \t]*#[ \t]*include[ \t]*[<\"][^<>\"\n]+[>\"]" LINES "${CONTENT}")
        foreach(LINE IN LISTS LINES)
            string(REGEX REPLACE "^\n" "" LINE "${LINE}")
            string(REGEX MATCH "([<\"])([^<>\"]+)[>\"]$" LINE_END "${LINE}")
            set(MARK "${CMAKE_MATCH_1}")
            set(TEXT "${CMAKE_MATCH_2}")
            set(INCLUDED_AS "${TEXT}")
            resolve_include(PATH "${FILE}" "${MARK}" "${TEXT}")
            set(IS_FOUND TRUE)
            if("${PATH}" STREQUAL "")
                set(IS_FOUND FALSE)
                # Perhaps the compiler can't find it because it isn't declared.
                if(NOT HAS_COMPILED)
                    set(PATH ${LISTED_HEADERS})
                    _arch_filter_ending(PATH "${TEXT}")
                    list(LENGTH PATH COUNT)
                    if(NOT COUNT EQUAL 1)
                        continue()
                    endif()
                endif()
            endif()
            classify(OWNER KIND "${PATH}")
            set(IS_OWN FALSE)
            if("${OWNER}" STREQUAL "${SUBSYSTEM}" OR (IS_OUTSIDE AND OWNER IN_LIST OUTSIDE))
                set(IS_OWN TRUE)
            elseif(NOT IS_OUTSIDE AND OWNER IN_LIST OUTSIDE)
                # To a subsystem, it is like any file that no subsystem has.
                set(OWNER "")
            endif()

            set(ONLY_CHECKS_HEADER FALSE)
            if(NOT "${CHECKED_HEADER}" STREQUAL "" AND "${FILE}" STREQUAL "${COMPILED_SOURCE}")
                set(ONLY_CHECKS_HEADER TRUE)
            elseif(NOT HAS_COMPILED AND IS_FOUND AND NOT IS_OWN)
                # The compiler's own message comes first.
                continue()
            endif()

            if(NOT ONLY_CHECKS_HEADER)
                check_include_path()
                # Outside subsystems, there are no boundaries.
                if(NOT "${OWNER}" STREQUAL "" AND NOT IS_OUTSIDE)
                    check_owner()
                endif()
                if(ROW_COUNT GREATER 0)
                    check_rows()
                endif()
            endif()

            if(NOT IS_OWN OR NOT IS_FOUND OR PATH IN_LIST QUEUED)
                continue()
            endif()
            if(ONLY_CHECKS_HEADER OR NOT HEADERS_ALONE
               OR NOT "${KIND}" MATCHES "^(public|shared)$")
                list(APPEND QUEUE "${PATH}")
                list(APPEND QUEUED "${PATH}")
            endif()
        endforeach()
    endwhile()
endfunction()

# Sets OUT_VAR to the files of the project that the compiler has opened, apart from the
# source itself.
function(read_depfile OUT_VAR)
    file(READ "${DEPFILE}" TEXT)
    # Spaces in a path have a backslash. Outside of paths, they separate them.
    string(ASCII 31 SPACE)
    string(REPLACE "\\ " "${SPACE}" TEXT "${TEXT}")
    string(REPLACE "\\\n" " " TEXT "${TEXT}")
    string(REGEX REPLACE "^[^:]*:" "" TEXT "${TEXT}")
    set(FOUND)
    set(DIRS "${SOURCE_DIR}")
    cmake_path(IS_PREFIX SOURCE_DIR "${BUILD_DIR}" IS_INSIDE)
    if(NOT IS_INSIDE)
        list(APPEND DIRS "${BUILD_DIR}")
    endif()
    foreach(DIR IN LISTS DIRS)
        string(REPLACE " " "${SPACE}" DIR "${DIR}")
        _arch_escape(DIR "${DIR}")
        string(REPLACE "*" "\\*" DIR "${DIR}")
        string(REGEX MATCHALL " ${DIR}/[^ \n]+" PATHS "${TEXT}")
        foreach(PATH IN LISTS PATHS)
            string(STRIP "${PATH}" PATH)
            string(REPLACE "${SPACE}" " " PATH "${PATH}")
            cmake_path(NORMAL_PATH PATH)
            list(APPEND FOUND "${PATH}")
        endforeach()
    endforeach()
    list(REMOVE_DUPLICATES FOUND)
    list(REMOVE_ITEM FOUND "${COMPILED_SOURCE}")
    set(${OUT_VAR} "${FOUND}" PARENT_SCOPE)
endfunction()

# Sets PLACE_VAR to where the source first mentions IDENTIFIER, or else where a header
# of the same subsystem does, as <path>:<line>, and LINE_VAR to that line up to there.
# PLACE_VAR is empty if neither does.
function(find_own_line PLACE_VAR LINE_VAR IDENTIFIER)
    set(${PLACE_VAR} "" PARENT_SCOPE)
    set(${LINE_VAR} "" PARENT_SCOPE)
    foreach(FILE IN LISTS COMPILED_SOURCE OPENED)
        classify(OWNER KIND "${FILE}")
        if("${OWNER}" STREQUAL "${SUBSYSTEM}" OR "${FILE}" STREQUAL "${COMPILED_SOURCE}")
            _arch_find_line(NUMBER LINE "${FILE}" "${IDENTIFIER}")
            if(NUMBER GREATER 0)
                cmake_path(RELATIVE_PATH FILE BASE_DIRECTORY "${SOURCE_DIR}")
                set(${PLACE_VAR} "${FILE}:${NUMBER}" PARENT_SCOPE)
                set(${LINE_VAR} "${LINE}" PARENT_SCOPE)
                return()
            endif()
        endif()
    endforeach()
endfunction()

# Adds a finding about SYMBOL, which the object uses or defines, at PLACE.
function(add_symbol_finding POLICY PLACE SYMBOL TEXT WHY_DEFAULT)
    get_property(IS_KNOWN GLOBAL PROPERTY "FOUND_${POLICY}_${SYMBOL}")
    if("${${POLICY}_LEVEL}" STREQUAL "OFF" OR IS_KNOWN)
        return()
    endif()
    set_property(GLOBAL PROPERTY "FOUND_${POLICY}_${SYMBOL}" TRUE)
    _arch_format(FINDING "${${POLICY}_LEVEL}" "${PLACE}" "${TEXT}"
        "${${POLICY}_RULE}" "${${POLICY}_WHY}" "${${POLICY}_INSTEAD}" "${WHY_DEFAULT}" ${ARGN})
    keep_finding("${${POLICY}_LEVEL}" "${${POLICY}_RULE}" "${SUBSYSTEM}" "${SYMBOL}" "${FINDING}")
endfunction()

# Checks the functions in NEEDS against the policies about who may use what. They are
# written as ()<name> for those, without parameters.
function(check_functions)
    cmake_path(RELATIVE_PATH COMPILED_SOURCE BASE_DIRECTORY "${SOURCE_DIR}" OUTPUT_VARIABLE USER)
    cmake_path(GET COMPILED_SOURCE FILENAME FILE_NAME)
    _arch_function_names(NAMES ${NEEDS})
    foreach(NUMBER RANGE 1 ${ROW_COUNT})
        set(ROW "ROW_${NUMBER}")
        if((NOT "${${ROW}_USER}" STREQUAL "" AND NOT "${USER}" MATCHES "${${ROW}_USER}")
           OR (NOT "${${ROW}_USER_EXCEPT}" STREQUAL "" AND "${USER}" MATCHES "${${ROW}_USER_EXCEPT}"))
            continue()
        endif()
        set(USED ${NAMES})
        list(FILTER USED INCLUDE REGEX "${${ROW}_USED}")
        if(NOT "${${ROW}_EXCEPT}" STREQUAL "")
            list(FILTER USED EXCLUDE REGEX "${${ROW}_EXCEPT}")
        endif()
        foreach(NAME IN LISTS USED)
            string(SUBSTRING "${NAME}" 2 -1 NAME)
            _arch_identifier(IDENTIFIER "${NAME}")
            set(KEYWORD "")
            if("${NAME}" MATCHES "^operator (new|delete)")
                set(KEYWORD "${CMAKE_MATCH_1}")
            elseif("${NAME}" MATCHES "^__cxa_(re)?throw$")
                set(KEYWORD throw)
            endif()
            if(NOT "${KEYWORD}" STREQUAL "")
                set(IDENTIFIER "${KEYWORD}")
            endif()
            find_own_line(PLACE LINE "${IDENTIFIER}")
            if(NOT "${KEYWORD}" STREQUAL "" AND "${LINE}" MATCHES "//|/[*]|^\n[ \t]*[*]")
                # Comments have these words too.
                set(PLACE "")
            endif()
            set(WHY "the project's policies rule it out.")
            if("${PLACE}" STREQUAL "")
                set(PLACE "${USER}:1")
                set(WHY "the project's policies rule it out. No line here names it, so it comes with something else that is used, such as a macro, or a type like std::string.")
            endif()
            add_symbol_finding(${ROW} "${PLACE}" "${NAME}"
                "${FILE_NAME} uses ${NAME}, but ${${ROW}_TEXT}"
                "${WHY}"
                "Have the caller pass in what this code needs."
                "Move the code to a part of the project that may use ${NAME}."
                "${${ROW}_ALLOW}")
        endforeach()
    endforeach()
endfunction()

# Looks in TABLE for variables that can change. What compilers add themselves doesn't
# count: names that start with __, tables of functions, and constants.
function(check_state)
    if("${RULE_WRITABLE_GLOBAL_LEVEL}${RULE_HIDDEN_STATE_LEVEL}" STREQUAL "OFFOFF"
       AND "${PATHS_FOR_WRITABLE_GLOBAL}${PATHS_FOR_HIDDEN_STATE}" STREQUAL "")
        return()
    endif()
    string(REGEX MATCHALL "\n[0-9a-f]+ [lgu !][w ][^\t\n]*\t[0-9a-f]+ [^\n]+" SYMBOLS "${TABLE}")
    list(FILTER SYMBOLS INCLUDE REGEX "^\n[0-9a-f]+ .....[^dD](O [^\t]+|. ([.]t(data|bss)[^\t]*|[*]COM[*]))\t")
    list(FILTER SYMBOLS EXCLUDE REGEX " [.](rodata|data[.]rel[.]ro|text|init|fini|eh_)[^\t]*\t")
    list(FILTER SYMBOLS EXCLUDE REGEX
        "\t[0-9a-f]+ ([.]hidden )?([.]|__|_GLOBAL_|CSWTCH|DW[.]|llvm|.* for )")
    foreach(LINE IN LISTS SYMBOLS)
        string(REGEX MATCH "^\n[0-9a-f]+ (.).....[^ ]* +([^\t]+)\t[0-9a-f]+ ([.]hidden )?(.*)$"
            IGNORED "${LINE}")
        set(BINDING "${CMAKE_MATCH_1}")
        set(SECTION "${CMAKE_MATCH_2}")
        set(NAME "${CMAKE_MATCH_4}")
        if(NOT "${SECTION}" MATCHES "^([.](data|bss|tdata|tbss|sdata|sbss|noinit)([.]|$)|[*]COM[*])")
            # The project's own section. Only GNU objdump says whether it is constant.
            _arch_escape(SECTION "${SECTION}")
            string(REGEX MATCH "\n +[0-9]+ ${SECTION} [^\n]*\n[A-Z_, ]+" FLAGS "${TABLE}")
            if(NOT "${FLAGS}" MATCHES " ALLOC" OR "${FLAGS}" MATCHES "READONLY")
                continue()
            endif()
        endif()
        _arch_identifier(IDENTIFIER "${NAME}")
        find_own_line(PLACE DECLARED "${IDENTIFIER}")
        if("${PLACE}" STREQUAL "")
            # From someone else's header, such as a variable in an inline function.
            continue()
        endif()
        if(IS_OUTSIDE)
            # Several targets can compile a file, so it counts for the one that has it.
            # Subsystems report their own.
            string(REGEX REPLACE ":[0-9]+$" "" DECLARED_IN "${PLACE}")
            cmake_path(ABSOLUTE_PATH DECLARED_IN BASE_DIRECTORY "${SOURCE_DIR}" NORMALIZE)
            classify(SUBSYSTEM IGNORED "${DECLARED_IN}")
            if(NOT SUBSYSTEM IN_LIST OUTSIDE)
                continue()
            endif()
        endif()
        # The line can start with something else, such as the function that it is in, and
        # use the variable after declaring it.
        string(REGEX MATCH "[^A-Za-z0-9_]${IDENTIFIER}[^A-Za-z0-9_]" WORD "${DECLARED}")
        string(FIND "${DECLARED}" "${WORD}" AT)
        string(LENGTH "${WORD}" LENGTH)
        math(EXPR LENGTH "${AT} + ${LENGTH}")
        string(SUBSTRING "${DECLARED}" 0 ${LENGTH} DECLARED)
        string(REGEX REPLACE "[;{}]$" " " DECLARED "${DECLARED}")
        string(REGEX REPLACE "^.*[;{}]" " " DECLARED "${DECLARED}")
        # In C++, constants can be set when the program starts, which looks the same
        # here as a variable.
        if(NOT "${COMPILED_SOURCE}" MATCHES "\\.c$"
           AND "${DECLARED}" MATCHES "[^A-Za-z0-9_](const|constexpr)[^A-Za-z0-9_]"
           AND NOT "${DECLARED}" MATCHES "[*] *${IDENTIFIER}.$")
            continue()
        endif()
        string(REGEX REPLACE ":[0-9]+$" "" DECLARED_IN "${PLACE}")
        _arch_policy_in(HIDDEN_POLICY RULE_HIDDEN_STATE HIDDEN_STATE "${DECLARED_IN}")
        if("${BINDING}" STREQUAL "l" OR "${NAME}" MATCHES "[)][a-z& ]*::[A-Za-z0-9_]+$")
            add_symbol_finding(${HIDDEN_POLICY} "${PLACE}" "${IDENTIFIER}"
                "${SUBSYSTEM} keeps ${IDENTIFIER} between calls, so there can only be one of it"
                "what a function does then depends on every earlier call, also those of other tests and threads."
                "Make it const, if it never changes."
                "Put it in a struct that the caller creates and passes in."
                "Accept it with the reason, if there really is only one, such as a device.")
        else()
            set(ONLY_ONE "Make it static, with functions that say what may be done with it, if there really is only one, such as a device.")
            if(NOT "${${HIDDEN_POLICY}_LEVEL}" STREQUAL "OFF")
                string(APPEND ONLY_ONE " HIDDEN_STATE still reports that, so that the reason is written down.")
            endif()
            _arch_policy_in(GLOBAL_POLICY RULE_WRITABLE_GLOBAL WRITABLE_GLOBAL "${DECLARED_IN}")
            add_symbol_finding(${GLOBAL_POLICY} "${PLACE}" "${IDENTIFIER}"
                "${IDENTIFIER} can be changed from anywhere"
                "nobody can tell who changes it or when, so nothing that uses it can be understood on its own."
                "Make it const, if it never changes."
                "Put it in a struct that the caller creates and passes in."
                "${ONLY_ONE}")
        endif()
    endforeach()
endfunction()

# Checks what the object uses and defines, and keeps that for
# architectureSymbols.cmake, which looks at all of them together.
function(check_symbols)
    execute_process(COMMAND "${OBJDUMP}" -h -t -C "${OBJECT}"
        OUTPUT_VARIABLE TABLE ERROR_QUIET RESULT_VARIABLE STATUS)
    set(IS_READABLE TRUE)
    if(NOT "${STATUS}" STREQUAL "0" OR "${TABLE}" MATCHES "__gnu_lto_slim")
        # Link-time optimization leaves the real symbols for later.
        set(IS_READABLE FALSE)
        set(TABLE "")
    endif()
    string(REGEX MATCHALL "[*]UND[*]\t[0-9a-f]+ [^\n]+" NEEDS "${TABLE}")
    string(REGEX MATCHALL "\n[0-9a-f]+ g[^\t\n]*\t[0-9a-f]+ [^\n]+" DEFINES "${TABLE}")
    foreach(KIND NEEDS DEFINES)
        list(TRANSFORM ${KIND} REPLACE "^[^\t]*\t[0-9a-f]+ ([.]hidden )?" "")
        list(REMOVE_DUPLICATES ${KIND})
    endforeach()
    read_depfile(OPENED)
    if(ROW_COUNT GREATER 0)
        check_functions()
    endif()
    check_state()

    set(RECORD_FILE "${SYMBOLS_DIR}/${SUBSYSTEM}/${RECORD}.cmake")
    if(IS_OUTSIDE)
        # Another target can compile a file of a subsystem too. What that file uses is
        # for the subsystem to say.
        classify(OWNER IGNORED "${COMPILED_SOURCE}")
        if(NOT OWNER IN_LIST OUTSIDE)
            file(REMOVE "${RECORD_FILE}")
            return()
        endif()
        # The one that has the file, whichever target compiled it.
        set(SUBSYSTEM "${OWNER}")
    endif()
    set(CODE "list(APPEND FILES [=====[${COMPILED_SOURCE}]=====])\n")
    set(DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}")
    set(COMMAND "${PREPROCESS_CODE}")
    foreach(KEY SUBSYSTEM IS_READABLE NEEDS DEFINES OPENED DIRECTORY COMMAND)
        # The command has brackets of its own.
        string(APPEND CODE
            "set([=====[${KEY}_${COMPILED_SOURCE}]=====] [======[${${KEY}}]======])\n")
    endforeach()
    file(WRITE "${RECORD_FILE}" "${CODE}")
endfunction()

# Adds the finding that CHECKED_HEADER doesn't compile, with what the compiler
# said in OUTPUT.
function(add_header_finding)
    if(NOT "${OUTPUT}" MATCHES "error: ([^\n]+)")
        # The compiler itself has failed.
        keep_finding(FAIL compiler "${SUBSYSTEM}" "${CHECKED_HEADER}" "${OUTPUT}${STATUS}\n")
        return()
    endif()
    set(PROBLEM ": ${CMAKE_MATCH_1}")
    cmake_path(GET CHECKED_HEADER FILENAME NAME)
    # It may be in a header that this one includes.
    set(PLACE "${CHECKED_HEADER}")
    set(NUMBER 1)
    if("\n${OUTPUT}" MATCHES "\n([^\n:]+):([0-9]+):[0-9:]* (fatal )?error: ")
        set(PLACE "${CMAKE_MATCH_1}")
        set(NUMBER ${CMAKE_MATCH_2})
    endif()
    cmake_path(ABSOLUTE_PATH PLACE NORMALIZE)
    cmake_path(RELATIVE_PATH PLACE BASE_DIRECTORY "${SOURCE_DIR}")

    set(POLICY "RULE_${CHECKED_RULE}")
    if("${CHECKED_RULE}" STREQUAL "HEADERS_COMPILE_AS_CXX")
        set(TEXT "${NAME} doesn't compile as C++${PROBLEM}")
        set(WHY "the project wants C++ code to be able to use it.")
        set(FIXES "Wrap its declarations in extern \"C\" if __cplusplus is defined, and leave out what C++ doesn't have.")
    else()
        set(TEXT "${NAME} doesn't compile on its own${PROBLEM}")
        set(WHY "everyone who includes ${NAME} has to know what to include before it.")
        set(FIXES
            "Include what it uses in the header itself."
            "Only declare a type in it, if it just needs a pointer to that type.")
    endif()
    _arch_format(FINDING "${${POLICY}_LEVEL}" "${PLACE}:${NUMBER}" "${TEXT}"
        "${CHECKED_RULE}" "${${POLICY}_WHY}" "${${POLICY}_INSTEAD}" "${WHY}" ${FIXES})
    keep_finding("${${POLICY}_LEVEL}" "${CHECKED_RULE}" "${SUBSYSTEM}" "${CHECKED_HEADER}"
        "${FINDING}")
endfunction()

# Runs the compiler, then checks what it compiled. If that breaks a policy, the
# object is deleted, so the build stops and tries again next time.
macro(compile)
    read_command()
    include("${CONFIG}")
    include("${HEADERS_FILE}")
    set(CHECKED_HEADER "")
    if(NOT "${COMPILED_SOURCE}" STREQUAL "")
        cmake_path(ABSOLUTE_PATH COMPILED_SOURCE NORMALIZE)
        set(CHECKED_HEADER "${CHECKED_HEADER_${COMPILED_SOURCE}}")
        set(CHECKED_RULE "${CHECKED_RULE_${COMPILED_SOURCE}}")
    endif()

    set(CAPTURE "")
    if(NOT "${CHECKED_HEADER}" STREQUAL "")
        set(CAPTURE "OUTPUT_VARIABLE OUTPUT ERROR_VARIABLE OUTPUT")
    endif()
    cmake_language(EVAL CODE
        "execute_process(COMMAND ${COMMAND_CODE} RESULT_VARIABLE STATUS ${CAPTURE})")
    set(HAS_COMPILED FALSE)
    if("${STATUS}" STREQUAL "0")
        set(HAS_COMPILED TRUE)
    endif()

    # Without these, it wasn't an ordinary compilation.
    if(NOT "${COMPILED_SOURCE}" STREQUAL "" AND NOT "${OBJECT}" STREQUAL ""
       AND NOT "${DEPFILE}" STREQUAL "" AND EXISTS "${COMPILED_SOURCE}")
        cmake_path(RELATIVE_PATH COMPILED_SOURCE BASE_DIRECTORY "${SOURCE_DIR}"
            OUTPUT_VARIABLE RECORD)
        string(REPLACE "../" "" RECORD "${RECORD}")
        check_includes()
        if(HAS_COMPILED AND "${CHECKED_HEADER}" STREQUAL "" AND NOT "${OBJDUMP}" STREQUAL "")
            check_symbols()
        endif()
        set(HAS_FAILED TRUE)
        get_property(FINDINGS GLOBAL PROPERTY FINDINGS)
        if(HAS_COMPILED)
            set(HAS_FAILED FALSE)
        elseif(NOT "${CHECKED_HEADER}" STREQUAL "")
            # Something undeclared explains it better than the compiler does.
            if("${FINDINGS}" STREQUAL "")
                add_header_finding()
            endif()
            get_property(ERRORS GLOBAL PROPERTY ERRORS)
            if("${ERRORS}" STREQUAL "")
                # The policy only warns, so the build goes on.
                file(WRITE "${OBJECT}" "")
                file(WRITE "${DEPFILE}" "${OBJECT}: ${COMPILED_SOURCE} ${CHECKED_HEADER}\n")
                set(HAS_FAILED FALSE)
            endif()
        endif()

        get_property(FINDINGS GLOBAL PROPERTY FINDINGS)
        get_property(ERRORS GLOBAL PROPERTY ERRORS)
        file(WRITE "${FINDINGS_DIR}/${SUBSYSTEM}/${RECORD}.txt" "${FINDINGS}")
        if(NOT "${ERRORS}" STREQUAL "")
            _arch_print_errors("${ERRORS}")
            file(REMOVE "${OBJECT}")
            set(HAS_FAILED TRUE)
        endif()
        if(HAS_FAILED)
            fail()
        endif()
    elseif(NOT HAS_COMPILED)
        fail()
    endif()
endmacro()

if("${CMAKE_SCRIPT_MODE_FILE}" STREQUAL "${CMAKE_CURRENT_LIST_FILE}")
    compile()
endif()
