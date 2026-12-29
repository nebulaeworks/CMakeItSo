# The part of architecture.cmake that looks at what the subsystems define, use and
# offer, with cmake -P:
#
#   CHECK=symbols  who uses whose functions and variables, and which files do so in a
#                  loop, from what architectureRun.cmake has kept for each file
#   CHECK=api      what the headers of the subsystem NAME offer, from ctags
#   CHECK=link     runs the command after --, which links the subsystem NAME alone
#
# SETTINGS is the file that architectureCheck.cmake describes. These use:
#
#   SYMBOLS_DIR, API_DIR, CTAGS
#   C_HEADERS_<subsystem>  whether its .h files are C
#   HEADERS_<subsystem>    its public and shared headers
#   LIBRARY_<subsystem>
#   REACH_COUNT, REACH_<n>_{SUBSYSTEM,USER,USED,EXCEPT,TEXT,ALLOW,LEVEL,WHY,INSTEAD}
#                          the MAY_NOT_REACH policies
#
# STAMP is made if nothing stops the build.
cmake_policy(VERSION 3.24)
if(NOT COMMAND _arch_find_notes)
    include("${CMAKE_CURRENT_LIST_DIR}/architectureCheck.cmake")
endif()
include("${CMAKE_CURRENT_LIST_DIR}/../common/fileLoops.cmake")

# Keeps the caller's FOUND in FILE, and prints the errors in it. Makes STAMP if there
# are none that stop the build, and stops otherwise.
macro(finish_check FILE)
    file(WRITE "${FILE}" "${FOUND}")
    _arch_find_errors(ERRORS HINT "${FOUND}")
    if(NOT "${ERRORS}" STREQUAL "")
        _arch_print_errors("${ERRORS}${HINT}")
        file(REMOVE "${STAMP}")
        fail()
    endif()
    file(WRITE "${STAMP}" "")
endmacro()

# Adds a record to FOUND about VALUE in SUBSYSTEM. POLICY is the start of the names of
# the policy's variables. The rest is as for _arch_format().
function(add_record POLICY RULE SUBSYSTEM VALUE PLACE TEXT WHY)
    if("${${POLICY}_LEVEL}" MATCHES "^(OFF)?$")
        return()
    endif()
    _arch_format(FINDING "${${POLICY}_LEVEL}" "${PLACE}" "${TEXT}" ${RULE}
        "${${POLICY}_WHY}" "${${POLICY}_INSTEAD}" "${WHY}" ${ARGN})
    _arch_record(NEW "${${POLICY}_LEVEL}" ${RULE} "${SUBSYSTEM}" "${VALUE}" "${FINDING}"
        "${ACCEPTED_NAME}")
    set(FOUND "${FOUND}${NEW}" PARENT_SCOPE)
endfunction()

# Sets OUT_VAR to where FILE first mentions SYMBOL, as <path>:<line>.
function(find_place OUT_VAR FILE SYMBOL)
    _arch_identifier(IDENTIFIER "${SYMBOL}")
    _arch_find_line(NUMBER LINE "${FILE}" "${IDENTIFIER}")
    if(NUMBER EQUAL 0)
        set(NUMBER 1)
    endif()
    cmake_path(RELATIVE_PATH FILE BASE_DIRECTORY "${SOURCE_DIR}")
    set(${OUT_VAR} "${FILE}:${NUMBER}" PARENT_SCOPE)
endfunction()

# ---- Who uses what -----------------------------------------------------------

# Sets OUT_VAR to the headers that DEFINER has opened and that mention IDENTIFIER.
function(find_declaring OUT_VAR DEFINER IDENTIFIER)
    set(FOUND_IN)
    foreach(HEADER IN LISTS "OPENED_${DEFINER}")
        get_property(IS_READ GLOBAL PROPERTY "IS_READ_${HEADER}")
        if(NOT IS_READ)
            set(TEXT "")
            if(EXISTS "${HEADER}")
                file(READ "${HEADER}" TEXT)
            endif()
            set_property(GLOBAL PROPERTY "IS_READ_${HEADER}" TRUE)
            set_property(GLOBAL PROPERTY "TEXT_${HEADER}" " ${TEXT} ")
        endif()
        get_property(TEXT GLOBAL PROPERTY "TEXT_${HEADER}")
        # Looking for a plain string first is much faster.
        string(FIND "${TEXT}" "${IDENTIFIER}" AT)
        if(NOT AT EQUAL -1 AND "${TEXT}" MATCHES "[^A-Za-z0-9_]${IDENTIFIER}[^A-Za-z0-9_]")
            list(APPEND FOUND_IN "${HEADER}")
        endif()
    endforeach()
    set(${OUT_VAR} "${FOUND_IN}" PARENT_SCOPE)
endfunction()

# Sets OUT_VAR to whether USER declares IDENTIFIER itself, in the source or a header
# of its own subsystem, and DEFINER doesn't see that. Macros can hide a declaration,
# so this has the source of USER preprocessed.
function(is_declared_by_hand OUT_VAR USER IDENTIFIER DEFINER)
    set(${OUT_VAR} FALSE PARENT_SCOPE)
    get_property(IS_READ GLOBAL PROPERTY "IS_PREPROCESSED_${USER}")
    if(NOT IS_READ)
        cmake_language(EVAL CODE "execute_process(COMMAND ${COMMAND_${USER}}
            WORKING_DIRECTORY [=====[${DIRECTORY_${USER}}]=====]
            OUTPUT_VARIABLE OUTPUT ERROR_QUIET)")
        # These have a meaning in lists.
        string(REGEX REPLACE "[][;\\]" " " OUTPUT "${OUTPUT}")
        set_property(GLOBAL PROPERTY "IS_PREPROCESSED_${USER}" TRUE)
        set_property(GLOBAL PROPERTY "PREPROCESSED_${USER}" "${OUTPUT}")
    endif()
    get_property(OUTPUT GLOBAL PROPERTY "PREPROCESSED_${USER}")
    # Lines like # 1 "file.h" say which file the ones after them are from.
    string(REGEX MATCHALL
        "\n# [0-9]+ \"[^\"\n]*\"|[^A-Za-z0-9_]${IDENTIFIER}[^A-Za-z0-9_]" PARTS "\n${OUTPUT}")
    set(CURRENT "${USER}")
    set(HAS_FOUND FALSE)
    foreach(PART IN LISTS PARTS)
        if("${PART}" MATCHES "^\n# [0-9]+ \"(.*)\"$")
            cmake_path(ABSOLUTE_PATH CMAKE_MATCH_1 BASE_DIRECTORY "${DIRECTORY_${USER}}"
                NORMALIZE OUTPUT_VARIABLE CURRENT)
            continue()
        endif()
        set(HAS_FOUND TRUE)
        if("${CURRENT}" STREQUAL "${USER}")
            continue()
        endif()
        # Someone else's header has it, or the definer goes by our declaration.
        classify(OWNER KIND "${CURRENT}")
        if(NOT "${OWNER}" STREQUAL "${SUBSYSTEM_${USER}}" OR CURRENT IN_LIST "OPENED_${DEFINER}")
            return()
        endif()
    endforeach()
    set(${OUT_VAR} ${HAS_FOUND} PARENT_SCOPE)
endfunction()

# Reports the use of SYMBOL in USER, which DEFINER in another subsystem has, if no
# header declares it for both of them.
macro(check_declaration)
    _arch_identifier(IDENTIFIER "${SYMBOL}")
    set(IS_BY_HAND FALSE)
    if(NOT "${IDENTIFIER}" STREQUAL "")
        if(NOT DEFINED "DECLARING_${SYMBOL}")
            find_declaring("DECLARING_${SYMBOL}" "${DEFINER}" "${IDENTIFIER}")
        endif()
        set(IS_BY_HAND TRUE)
        foreach(HEADER IN LISTS "DECLARING_${SYMBOL}")
            if(HEADER IN_LIST "OPENED_${USER}")
                set(IS_BY_HAND FALSE)
                break()
            endif()
        endforeach()
    endif()
    if(IS_BY_HAND)
        is_declared_by_hand(IS_BY_HAND "${USER}" "${IDENTIFIER}" "${DEFINER}")
    endif()
    if(IS_BY_HAND)
        find_place(PLACE "${USER}" "${SYMBOL}")
        cmake_path(RELATIVE_PATH DEFINER BASE_DIRECTORY "${SOURCE_DIR}" OUTPUT_VARIABLE WHERE)
        add_record(CALL_WITHOUT_HEADER_${OWNER} CALL_WITHOUT_HEADER ${OWNER} "${SYMBOL}" "${PLACE}"
            "${OWNER} uses ${IDENTIFIER} from ${DEFINER_OWNER}, but declares it itself"
            "the compiler can't tell when the two no longer match, and nothing shows that ${OWNER} depends on ${WHERE}."
            "Use what the headers of ${DEFINER_OWNER} offer, and include the one that declares it."
            "Have ${DEFINER_OWNER} offer what is missing, as a small function that says what it is for."
            "Declare it in a header of ${OWNER} that ${WHERE} includes, if ${DEFINER_OWNER} is meant to provide it for ${OWNER}.")
    endif()
endmacro()

# Finds the files from which linking leads to something that matches USED and not
# EXCEPT. Sets REACHED to them, nearest first, and NEXT_<file> to the file after each
# on the way there, or END_<file> to the function that it uses.
macro(find_reaching)
    foreach(FILE IN LISTS REACHED)
        unset("NEXT_${FILE}")
        unset("END_${FILE}")
    endforeach()
    set(REACHED)
    foreach(FILE IN LISTS FILES)
        set(NAMES ${NAMES_${FILE}})
        list(FILTER NAMES INCLUDE REGEX "${USED}")
        if(NOT "${EXCEPT}" STREQUAL "")
            list(FILTER NAMES EXCLUDE REGEX "${EXCEPT}")
        endif()
        cmake_path(RELATIVE_PATH FILE BASE_DIRECTORY "${SOURCE_DIR}" OUTPUT_VARIABLE WHERE)
        set(WHERE "${SUBSYSTEM_${FILE}}|${WHERE}|")
        if("${WHERE}" MATCHES "${USED}"
           AND ("${EXCEPT}" STREQUAL "" OR NOT "${WHERE}" MATCHES "${EXCEPT}"))
            list(APPEND REACHED "${FILE}")
            set("END_${FILE}" "")
        elseif(NAMES)
            list(GET NAMES 0 NAME)
            string(SUBSTRING "${NAME}" 2 -1 NAME)
            list(APPEND REACHED "${FILE}")
            set("END_${FILE}" "${NAME}")
        endif()
    endforeach()
    set(QUEUE ${REACHED})
    while(QUEUE)
        list(POP_FRONT QUEUE FILE)
        foreach(USER IN LISTS "USERS_${FILE}")
            if(NOT DEFINED "NEXT_${USER}" AND NOT DEFINED "END_${USER}")
                set("NEXT_${USER}" "${FILE}")
                list(APPEND REACHED "${USER}")
                list(APPEND QUEUE "${USER}")
            endif()
        endforeach()
    endwhile()
endmacro()

# Reports the first file of each subsystem that leads to something it may not reach.
macro(check_reach NUMBER)
    set(REACH "REACH_${NUMBER}")
    # Policies often only differ in who they are for.
    if(NOT "${USED}|${EXCEPT}" STREQUAL "${${REACH}_USED}|${${REACH}_EXCEPT}")
        set(USED "${${REACH}_USED}")
        set(EXCEPT "${${REACH}_EXCEPT}")
        find_reaching()
    endif()
    foreach(FILE IN LISTS REACHED)
        cmake_path(RELATIVE_PATH FILE BASE_DIRECTORY "${SOURCE_DIR}" OUTPUT_VARIABLE WHERE)
        if(NOT "${SUBSYSTEM_${FILE}}" STREQUAL "${${REACH}_SUBSYSTEM}"
           OR (DEFINED "END_${FILE}" AND "${END_${FILE}}" STREQUAL "")
           OR (NOT "${${REACH}_USER}" STREQUAL "" AND NOT "${WHERE}" MATCHES "${${REACH}_USER}"))
            continue()
        endif()
        # Follows the way from here.
        cmake_path(GET FILE FILENAME WAY)
        set(FIRST_SYMBOL "")
        set(AT "${FILE}")
        while(DEFINED "NEXT_${AT}")
            set(NEXT "${NEXT_${AT}}")
            # A reference can't have the | in it.
            set(VIA "VIA_${AT}|${NEXT}")
            set(SYMBOL "${${VIA}}")
            if("${FIRST_SYMBOL}" STREQUAL "")
                set(FIRST_SYMBOL "${SYMBOL}")
            endif()
            _arch_identifier(IDENTIFIER "${SYMBOL}")
            cmake_path(GET NEXT FILENAME NEXT_NAME)
            string(APPEND WAY " -> ${IDENTIFIER} in ${NEXT_NAME}")
            set(LAST "${SUBSYSTEM_${NEXT}}")
            set(AT "${NEXT}")
        endwhile()
        set(TARGET "${END_${AT}}")
        if("${TARGET}" STREQUAL "")
            set(TARGET "${LAST}")
        else()
            string(APPEND WAY " -> ${TARGET}")
        endif()
        if("${FIRST_SYMBOL}" STREQUAL "")
            set(FIRST_SYMBOL "${TARGET}")
        endif()
        find_place(PLACE "${FILE}" "${FIRST_SYMBOL}")
        add_record(${REACH} MAY_NOT_REACH ${${REACH}_SUBSYSTEM} "${TARGET}" "${PLACE}"
            "${${REACH}_SUBSYSTEM} leads to ${TARGET}, but ${${REACH}_TEXT}: ${WAY}"
            "linking one of these files brings in the ones after it, whichever of their functions are called."
            "Have the caller of ${${REACH}_SUBSYSTEM} pass in what it gets this way."
            "Split the file that uses ${TARGET}, if the part that is needed here doesn't."
            "${${REACH}_ALLOW}")
        break()
    endforeach()
endmacro()

# ---- Loops of files ----------------------------------------------------------

# Sets OUT_VAR to what module_of() says about FILE, by its path in the project, so that
# where the project is doesn't matter.
function(find_module_path OUT_VAR FILE)
    cmake_path(RELATIVE_PATH FILE BASE_DIRECTORY "${SOURCE_DIR}")
    module_of(FOUND "/${FILE}")
    set(${OUT_VAR} "${FOUND}" PARENT_SCOPE)
endfunction()

# Sets OUT_VAR to the module that HEADER is part of, or to nothing if it is part of none.
function(find_header_module OUT_VAR HEADER)
    classify(OWNER IGNORED "${HEADER}")
    find_module_path(MODULE_PATH "${HEADER}")
    set(FOUND "${OWNER}:${MODULE_PATH}")
    if(NOT FOUND IN_LIST MODULES)
        set(FOUND "")
        # Several owners have files where it is, so its source says whose it is.
        list(LENGTH "MODULES_AT_${MODULE_PATH}" COUNT)
        if("${OWNER}" MATCHES "^[*]?$" AND COUNT EQUAL 1)
            set(FOUND "${MODULES_AT_${MODULE_PATH}}")
        endif()
    endif()
    set(${OUT_VAR} "${FOUND}" PARENT_SCOPE)
endfunction()

# Keeps that the module FROM uses TO, as WHAT in IN_FILE shows. Only NO_LOOPS is about
# subsystems that use each other.
macro(keep_use)
    set(OWNER "${OWNER_OF_MODULE_${FROM}}")
    set(TO_OWNER "${OWNER_OF_MODULE_${TO}}")
    if(NOT "${TO}" STREQUAL "" AND NOT "${TO}" STREQUAL "${FROM}"
       AND ("${OWNER}" STREQUAL "${TO_OWNER}" OR NOT OWNER IN_LIST SUBSYSTEMS
            OR NOT TO_OWNER IN_LIST SUBSYSTEMS))
        list(APPEND "USES_${FROM}" "${TO}")
        if(NOT DEFINED "SHOWN_IN_${FROM}>${TO}")
            set("SHOWN_IN_${FROM}>${TO}" "${IN_FILE}")
            set("SHOWN_BY_${FROM}>${TO}" "${WHAT}")
        endif()
    endif()
endmacro()

# A C source uses what has the symbols that it needs. Of several that have one, it is the
# one with the same owner.
macro(find_symbol_uses)
    set(IN_FILE "${USER}")
    foreach(WHAT IN LISTS "NEEDS_${USER}")
        set(DEFINERS ${DEFINERS_${WHAT}})
        set(OWN)
        foreach(DEFINER IN LISTS DEFINERS)
            if("${SUBSYSTEM_${DEFINER}}" STREQUAL "${SUBSYSTEM_${USER}}")
                list(APPEND OWN "${DEFINER}")
            endif()
        endforeach()
        if(OWN)
            set(DEFINERS ${OWN})
        endif()
        list(LENGTH DEFINERS COUNT)
        if(COUNT EQUAL 1)
            set(TO "${MODULE_OF_${DEFINERS}}")
            keep_use()
        endif()
    endforeach()
endmacro()

# A C++ source uses what it includes the headers of, itself or in its own header.
macro(find_include_uses)
    set(OWN_FILES "${USER}")
    foreach(HEADER IN LISTS "OPENED_${USER}")
        if(NOT DEFINED "MODULE_OF_${HEADER}")
            find_header_module("MODULE_OF_${HEADER}" "${HEADER}")
        endif()
        if("${MODULE_OF_${HEADER}}" STREQUAL "${FROM}")
            list(APPEND OWN_FILES "${HEADER}")
        endif()
    endforeach()
    foreach(IN_FILE IN LISTS OWN_FILES)
        find_included(INCLUDED "${IN_FILE}" ${OPENED_${USER}})
        foreach(HEADER IN LISTS INCLUDED)
            set(TO "${MODULE_OF_${HEADER}}")
            cmake_path(GET HEADER FILENAME WHAT)
            keep_use()
        endforeach()
    endforeach()
endmacro()

# Sets NAMES_<module> in the caller to what the modules after it are called: by their
# file names, or by their paths if two of those are the same.
function(find_loop_names)
    set(NAMES)
    foreach(MODULE IN LISTS ARGN)
        list(GET "SOURCES_${MODULE}" 0 FILE)
        cmake_path(GET FILE FILENAME NAME)
        list(APPEND NAMES "${NAME}")
        set("NAMES_${MODULE}" "${NAME}")
    endforeach()
    set(DIFFERENT ${NAMES})
    list(REMOVE_DUPLICATES DIFFERENT)
    foreach(MODULE IN LISTS ARGN)
        if(NOT "${NAMES}" STREQUAL "${DIFFERENT}")
            list(GET "SOURCES_${MODULE}" 0 FILE)
            cmake_path(RELATIVE_PATH FILE BASE_DIRECTORY "${SOURCE_DIR}"
                OUTPUT_VARIABLE "NAMES_${MODULE}")
        endif()
        set("NAMES_${MODULE}" "${NAMES_${MODULE}}" PARENT_SCOPE)
    endforeach()
endfunction()

# Adds the record of the loop that the module FIRST is in to FOUND.
function(add_loop_record FIRST)
    set(LOOP ${LOOP_${FIRST}})
    find_loop_names(${LOOP})
    set(VALUE)
    set(PARTS)
    set(NEXT "")
    foreach(MEMBER IN LISTS LOOP)
        set(USED_NAMES)
        foreach(USED IN LISTS "USES_${MEMBER}")
            if(USED IN_LIST LOOP)
                list(APPEND USED_NAMES "${NAMES_${USED}}")
                if("${MEMBER}" STREQUAL "${FIRST}" AND "${NEXT}" STREQUAL "")
                    set(NEXT "${USED}")
                endif()
            endif()
        endforeach()
        list(JOIN USED_NAMES " and " USED_NAMES)
        list(APPEND PARTS "${NAMES_${MEMBER}} uses ${USED_NAMES}")
        list(APPEND VALUE "${NAMES_${MEMBER}}")
    endforeach()
    list(LENGTH LOOP COUNT)
    list(JOIN PARTS ", " PARTS)
    list(JOIN VALUE ", " VALUE)

    # Where FIRST uses the next one.
    set(SHOWN "SHOWN_IN_${FIRST}>${NEXT}")
    set(FILE "${${SHOWN}}")
    set(SHOWN "SHOWN_BY_${FIRST}>${NEXT}")
    set(WHAT "${${SHOWN}}")
    if("${FILE}" MATCHES "\\.c$")
        find_place(PLACE "${FILE}" "${WHAT}")
    else()
        _arch_escape(WHAT "${WHAT}")
        _arch_find_line(NUMBER IGNORED "${FILE}" "${WHAT}")
        if(NUMBER EQUAL 0)
            set(NUMBER 1)
        endif()
        cmake_path(RELATIVE_PATH FILE BASE_DIRECTORY "${SOURCE_DIR}" OUTPUT_VARIABLE PLACE)
        string(APPEND PLACE ":${NUMBER}")
    endif()

    set(OWNER "${OWNER_OF_MODULE_${FIRST}}")
    _arch_policy_in(POLICY "NO_FILE_LOOPS_${OWNER}" NO_FILE_LOOPS "${FILE}")
    add_record(${POLICY} NO_FILE_LOOPS ${OWNER} "${VALUE}" "${PLACE}"
        "${OWNER} has ${COUNT} files that use each other in a loop: ${PARTS}"
        "none of them can be understood, tested or changed without the others."
        "Move what they need of each other to a file of its own, which uses none of them."
        "Have the caller pass in what is needed, such as a function to call."
        "Merge them, if they are one thing.")
    set(FOUND "${FOUND}" PARENT_SCOPE)
endfunction()

# Reports the source files that use each other in a loop, and adds the records to FOUND.
# A module is the files of one owner that module_of() puts together. C says who uses whom
# with symbols, and C++ with #include lines.
function(check_file_loops)
    set(IS_ON FALSE)
    foreach(OWNER IN LISTS OWNERS)
        if(NOT "${NO_FILE_LOOPS_${OWNER}_LEVEL}" MATCHES "^(OFF)?$")
            set(IS_ON TRUE)
        endif()
    endforeach()
    if(NOT IS_ON AND "${PATHS_FOR_NO_FILE_LOOPS}" STREQUAL "")
        return()
    endif()

    set(MODULES)
    foreach(FILE IN LISTS FILES)
        find_module_path(MODULE_PATH "${FILE}")
        set(MODULE "${SUBSYSTEM_${FILE}}:${MODULE_PATH}")
        if(NOT MODULE IN_LIST MODULES)
            list(APPEND MODULES "${MODULE}")
            list(APPEND "MODULES_AT_${MODULE_PATH}" "${MODULE}")
        endif()
        list(APPEND "SOURCES_${MODULE}" "${FILE}")
        set("OWNER_OF_MODULE_${MODULE}" "${SUBSYSTEM_${FILE}}")
        set("MODULE_OF_${FILE}" "${MODULE}")
        foreach(SYMBOL IN LISTS "DEFINES_${FILE}")
            list(APPEND "DEFINERS_${SYMBOL}" "${FILE}")
        endforeach()
    endforeach()
    list(SORT MODULES)

    foreach(USER IN LISTS FILES)
        set(FROM "${MODULE_OF_${USER}}")
        if("${USER}" MATCHES "\\.c$")
            find_symbol_uses()
        else()
            find_include_uses()
        endif()
    endforeach()
    foreach(MODULE IN LISTS MODULES)
        list(REMOVE_DUPLICATES "USES_${MODULE}")
        list(SORT "USES_${MODULE}")
    endforeach()

    find_loops(${MODULES})
    foreach(FIRST IN LISTS LOOPS)
        add_loop_record("${FIRST}")
    endforeach()
    set(FOUND "${FOUND}" PARENT_SCOPE)
endfunction()

# ---- Putting the objects together --------------------------------------------

macro(symbols)
    include("${SETTINGS}")
    include("${DIR}/headers.cmake")
    set(FILES)
    file(GLOB_RECURSE RECORDS "${SYMBOLS_DIR}/*.cmake")
    list(SORT RECORDS)
    foreach(RECORD IN LISTS RECORDS)
        include("${RECORD}")
    endforeach()
    # Several targets can compile a file.
    list(REMOVE_DUPLICATES FILES)

    set(FOUND "")
    check_file_loops()
    # The rest is only about who uses what among the subsystems.
    foreach(FILE IN LISTS FILES)
        if("${SUBSYSTEM_${FILE}}" IN_LIST OUTSIDE)
            set("NEEDS_${FILE}" "")
            set("DEFINES_${FILE}" "")
        endif()
    endforeach()

    set(UNREADABLE)
    foreach(FILE IN LISTS FILES)
        if(NOT "${IS_READABLE_${FILE}}")
            list(APPEND UNREADABLE "${FILE}")
        endif()
        foreach(SYMBOL IN LISTS "DEFINES_${FILE}")
            # Several files may have one that only some programs use, such as main.
            if(NOT DEFINED "DEFINER_OF_${SYMBOL}")
                set("DEFINER_OF_${SYMBOL}" "${FILE}")
            else()
                set("DEFINER_OF_${SYMBOL}" "")
            endif()
        endforeach()
    endforeach()

    foreach(USER IN LISTS FILES)
        set(OWNER "${SUBSYSTEM_${USER}}")
        foreach(SYMBOL IN LISTS "NEEDS_${USER}")
            set(DEFINER "${DEFINER_OF_${SYMBOL}}")
            if("${DEFINER}" STREQUAL "")
                continue()
            endif()
            if(NOT DEFINED "VIA_${USER}|${DEFINER}")
                set("VIA_${USER}|${DEFINER}" "${SYMBOL}")
                list(APPEND "USERS_${DEFINER}" "${USER}")
            endif()
            set(DEFINER_OWNER "${SUBSYSTEM_${DEFINER}}")
            if(NOT "${OWNER}" STREQUAL "${DEFINER_OWNER}"
               AND NOT "${CALL_WITHOUT_HEADER_${OWNER}_LEVEL}" MATCHES "^(OFF)?$")
                check_declaration()
            endif()
        endforeach()
    endforeach()

    if(REACH_COUNT GREATER 0)
        foreach(FILE IN LISTS FILES)
            _arch_function_names("NAMES_${FILE}" ${NEEDS_${FILE}})
        endforeach()
        set(REACHED)
        set(USED "")
        set(EXCEPT "")
        foreach(NUMBER RANGE 1 ${REACH_COUNT})
            check_reach(${NUMBER})
        endforeach()
    endif()

    if(UNREADABLE)
        list(LENGTH UNREADABLE COUNT)
        list(GET UNREADABLE 0 FILE)
        cmake_path(RELATIVE_PATH FILE BASE_DIRECTORY "${SOURCE_DIR}")
        _arch_record_unchecked(NEW objects "${FILE}:1"
            "what this and other files use and define can't be checked (${COUNT} in all), as ${OBJDUMP} can't read their objects"
            "Turn off link-time optimization in the build that is checked."
            "${ACCEPTED_NAME}")
        string(APPEND FOUND "${NEW}")
    endif()
    finish_check("${DIR}/findings/symbols.txt")
endmacro()

# ---- What the headers offer --------------------------------------------------

# Writes the functions and types that the headers of NAME offer, for
# architectureCheck.cmake, as:
#
#   API_FUNCTIONS_<subsystem>, API_TYPES_<subsystem>  <name>|<path>|<line>, each
#                                                     name once
#   API_NAMES_<subsystem>                             both, as <scope>::<name>|...
#
# Keeps the lines of FILE in the caller's LINE_<path>|<number>, without what would break
# a list.
macro(read_lines FILE)
    if(NOT DEFINED "HAS_LINES_${FILE}")
        set("HAS_LINES_${FILE}" TRUE)
        file(READ "${FILE}" TEXT)
        string(REGEX REPLACE "[][;\\\\\r]" " " TEXT "${TEXT}")
        string(REPLACE "\n" ";" TEXT "${TEXT}")
        set(NUMBER 0)
        foreach(TEXT_LINE IN LISTS TEXT)
            math(EXPR NUMBER "${NUMBER} + 1")
            set("LINE_${FILE}|${NUMBER}" "${TEXT_LINE}")
        endforeach()
    endif()
endmacro()

# Sets OUT_VAR to whether there is a comment with words in it on LINE of FILE, or above it
# before the next blank line. A comment can be about several declarations below it.
function(is_documented OUT_VAR FILE LINE)
    set(${OUT_VAR} TRUE PARENT_SCOPE)
    set(AT "${FILE}|${LINE}")
    if("${LINE_${AT}}" MATCHES "(//|/[*]).*[A-Za-z]")
        return()
    endif()
    set(IN_COMMENT FALSE)
    while(LINE GREATER 1)
        math(EXPR LINE "${LINE} - 1")
        set(AT "${FILE}|${LINE}")
        set(TEXT "${LINE_${AT}}")
        if("${TEXT}" MATCHES "[*]/[ \t]*$")
            set(IN_COMMENT TRUE)
        endif()
        if("${TEXT}" MATCHES "^[ \t]*//.*[A-Za-z]" OR (IN_COMMENT AND "${TEXT}" MATCHES "[A-Za-z]"))
            return()
        elseif("${TEXT}" MATCHES "/[*]")
            set(IN_COMMENT FALSE)
        elseif(NOT IN_COMMENT AND "${TEXT}" MATCHES "^[ \t]*$|{[ \t]*$")
            break()
        endif()
    endwhile()
    set(${OUT_VAR} FALSE PARENT_SCOPE)
endfunction()

# Adds the name that the caller's TAG gives something to PUBLIC_NAMES_FOUND or
# PUBLIC_CONSTANT_NAMES_FOUND, as <name>|<path>|<line>, if it is visible outside of any
# class. SPACE_<enum> is what is around the enumerators that are.
macro(find_public_name)
    set(IN_SPACE "")
    if(NOT "${SCOPE}" STREQUAL "")
        set(IN_SPACE "${SCOPE}::")
    endif()
    set(QUALIFIED "${IN_SPACE}${ITEM}")
    if("${KIND}" STREQUAL "macro")
        if(NOT "${SIGNATURE}" MATCHES "^-?[|]$")
            list(APPEND PUBLIC_CONSTANT_NAMES_FOUND "${ITEM}|${FILE}|${LINE}")
        endif()
    elseif("${KIND}" STREQUAL "enumerator")
        if(DEFINED "SPACE_${SCOPE}")
            list(APPEND PUBLIC_CONSTANT_NAMES_FOUND "${SPACE_${SCOPE}}${ITEM}|${FILE}|${LINE}")
        endif()
    # A type has to add to std:: to have a hash, for example.
    elseif("${ACCESS}" MATCHES "^-?$" AND NOT "${SCOPE}" MATCHES "^std(::|$)")
        if("${KIND}" STREQUAL "enum" AND NOT "${PROPERTIES}" MATCHES "scopedenum")
            set("SPACE_${QUALIFIED}" "${IN_SPACE}")
        endif()
        if("${ITEM}" MATCHES "^__anon")
        elseif("${KIND}" MATCHES "^(variable|externvar)$"
               AND "${REFERS_TO},${PROPERTIES}" MATCHES ":const |constexpr")
            list(APPEND PUBLIC_CONSTANT_NAMES_FOUND "${QUALIFIED}|${FILE}|${LINE}")
        elseif("${KIND}" MATCHES
               "^(function|prototype|variable|externvar|class|struct|union|enum|typedef)$")
            list(APPEND PUBLIC_NAMES_FOUND "${QUALIFIED}|${FILE}|${LINE}")
        endif()
    endif()
endmacro()

# Reports the ones in <RULE>_FOUND that fit none of the patterns of RULE. WHAT they are.
macro(check_names RULE WHAT)
    if(NOT "${${RULE}_${NAME}_LEVEL}" MATCHES "^(OFF)?$")
        # A name in the code can't have a - in it.
        string(REPLACE "-" "_" OWN_NAME "${NAME}")
        string(REPLACE "-" "_" LIBRARY_NAME "${LIBRARY_${NAME}}")
        _arch_name_pattern(PATTERN IGNORED "${OWN_NAME}" "${LIBRARY_NAME}"
            ${${RULE}_${NAME}_LIMIT})
        list(JOIN ${RULE}_${NAME}_LIMIT " or " SHOWN)
        foreach(ENTRY IN LISTS ${RULE}_FOUND)
            string(REGEX MATCH "^([^|]*)[|](.*)[|]([0-9]+)$" IGNORED "${ENTRY}")
            set(ITEM "${CMAKE_MATCH_1}")
            set(FILE "${CMAKE_MATCH_2}")
            set(LINE "${CMAKE_MATCH_3}")
            if("${ITEM}" MATCHES "${PATTERN}" OR DEFINED "IS_REPORTED_${ITEM}")
                continue()
            endif()
            set("IS_REPORTED_${ITEM}" TRUE)
            cmake_path(RELATIVE_PATH FILE BASE_DIRECTORY "${SOURCE_DIR}")
            add_record(${RULE}_${NAME} ${RULE} ${NAME} "${ITEM}" "${FILE}:${LINE}"
                "${ITEM} doesn't fit how the public ${WHAT} of ${NAME} are called: ${SHOWN}"
                "whoever reads it somewhere else can't tell that it comes from ${NAME}, and it can clash with another."
                "Rename it."
                "Take it out of the public and shared headers, if only its own subsystem needs it."
                "Move it, if it is named after the subsystem that it should be in.")
        endforeach()
    endif()
endmacro()

macro(api)
    include("${SETTINGS}")
    set(LANGUAGE_ARGS)
    if(C_HEADERS_${NAME})
        set(LANGUAGE_ARGS --map-C++=-.h --map-C=+.h)
    endif()
    # The fields of C are empty for C++ or have the same, and the other way round.
    execute_process(
        COMMAND "${CTAGS}" --options=NONE -o - --sort=no --output-format=xref
                --languages=C,C++ ${LANGUAGE_ARGS} --kinds-C=+px --kinds-C++=+px
                --fields=+aSt "--fields-C=+{properties}{macrodef}"
                "--fields-C++=+{properties}{macrodef}"
                "--_xformat=%K|%{access}|%n|%{C.properties}%{C++.properties}|%{typeref}|%{signature}|%{C.macrodef}%{C++.macrodef}|%s|%N|%F"
                ${HEADERS_${NAME}}
        OUTPUT_VARIABLE TAGS
        ERROR_VARIABLE PROBLEMS
        RESULT_VARIABLE STATUS)
    if(NOT "${STATUS}" STREQUAL "0")
        message(NOTICE "${CTAGS} failed (${STATUS}): ${PROBLEMS}")
        fail()
    endif()
    # Names of operators can have these, but aren't needed.
    string(REGEX REPLACE "[][;]" " " TAGS "${TAGS}")
    string(REGEX MATCHALL "[^\n]+" TAGS "${TAGS}")
    set(FUNCTIONS)
    set(TYPES)
    set(FUNCTION_NAMES)
    set(TYPE_NAMES)
    set(OFFERED)
    set(PUBLIC_NAMES_FOUND)
    set(PUBLIC_CONSTANT_NAMES_FOUND)
    set(HAS_DOCS TRUE)
    if("${UNDOCUMENTED_API_${NAME}_LEVEL}" MATCHES "^(OFF)?$")
        set(HAS_DOCS FALSE)
    endif()
    foreach(TAG IN LISTS TAGS)
        if(NOT "${TAG}" MATCHES
           "^([a-z]+)[|]([a-z-]*)[|]([0-9]+)[|]([^|]*)[|]([^|]*)[|](.*)[|]([^|]*)[|]([A-Za-z_][A-Za-z0-9_]*)[|]([^|]+)$")
            continue()
        endif()
        set(KIND "${CMAKE_MATCH_1}")
        set(ACCESS "${CMAKE_MATCH_2}")
        set(LINE "${CMAKE_MATCH_3}")
        set(PROPERTIES "${CMAKE_MATCH_4}")
        set(REFERS_TO "${CMAKE_MATCH_5}")
        # Followed by what a macro stands for.
        set(SIGNATURE "${CMAKE_MATCH_6}")
        set(SCOPE "${CMAKE_MATCH_7}")
        set(ITEM "${CMAKE_MATCH_8}")
        set(FILE "${CMAKE_MATCH_9}")
        if("${ACCESS}" MATCHES "^(private|protected)$"
           OR "${SCOPE}::" MATCHES "(^|:)(detail|internal|impl)::")
            continue()
        endif()
        read_lines("${FILE}")
        set(AT "${FILE}|${LINE}")
        # It takes calls in a requires-expression for functions.
        if("${KIND}" STREQUAL "prototype" AND "${LINE_${AT}}" MATCHES "([.]|->)[ \t]*${ITEM}[ \t]*[(]")
            continue()
        endif()
        find_public_name()
        if("${ITEM}" MATCHES "^__anon" OR "${SCOPE}::" MATCHES "(^|:)__anon[0-9a-f]*::")
            continue()
        endif()
        # What a base class says about a method doesn't have to be said again.
        set(QUALIFIED "${SCOPE}::${ITEM}")
        if(HAS_DOCS AND "${PROPERTIES}" MATCHES "override")
            set("HAS_DOCS_${QUALIFIED}" TRUE)
        elseif(HAS_DOCS AND NOT "${HAS_DOCS_${QUALIFIED}}")
            is_documented("HAS_DOCS_${QUALIFIED}" "${FILE}" ${LINE})
        endif()
        if("${KIND}" STREQUAL "function" OR "${KIND}" STREQUAL "prototype"
           OR ("${KIND}" STREQUAL "macro" AND "${SIGNATURE}" MATCHES "^[(]"))
            # A constructor belongs to its class.
            if(NOT "::${SCOPE}" MATCHES "::${ITEM}$" AND NOT "${SCOPE}::${ITEM}" IN_LIST FUNCTION_NAMES)
                list(APPEND FUNCTION_NAMES "${SCOPE}::${ITEM}")
                list(APPEND FUNCTIONS "${ITEM}|${FILE}|${LINE}")
                list(APPEND OFFERED "${SCOPE}::${ITEM}|${FILE}|${LINE}")
            endif()
        elseif("${KIND}" MATCHES "^(class|struct|union|enum|typedef)$" AND "${ACCESS}" MATCHES "^-?$")
            if(NOT "${SCOPE}::${ITEM}" IN_LIST TYPE_NAMES)
                list(APPEND TYPE_NAMES "${SCOPE}::${ITEM}")
                list(APPEND TYPES "${ITEM}|${FILE}|${LINE}")
                list(APPEND OFFERED "${SCOPE}::${ITEM}|${FILE}|${LINE}")
            endif()
        endif()
    endforeach()
    file(WRITE "${API_DIR}/${NAME}.cmake"
        "set(API_FUNCTIONS_${NAME} [=====[${FUNCTIONS}]=====])\n"
        "set(API_TYPES_${NAME} [=====[${TYPES}]=====])\n"
        "set(API_NAMES_${NAME} [=====[${OFFERED}]=====])\n")

    set(FOUND "")
    list(LENGTH FUNCTIONS COUNT)
    set(PLACE "${PLACE_${NAME}}")
    _arch_raise(MAX_PUBLIC_FUNCTIONS_${NAME} ${COUNT})
    set(LIMIT "${MAX_PUBLIC_FUNCTIONS_${NAME}_LIMIT}")
    if(NOT "${LIMIT}" STREQUAL "" AND COUNT GREATER LIMIT)
        add_record(MAX_PUBLIC_FUNCTIONS_${NAME} MAX_PUBLIC_FUNCTIONS ${NAME} ${COUNT} "${PLACE}"
            "${NAME} offers ${COUNT} functions, and the limit is ${LIMIT}"
            "everyone who uses ${NAME} has to find their way through them, and none of them can be changed freely."
            "Take the ones that only ${NAME} needs out of its public and shared headers."
            "Join functions that are always called together into one that says what they are for."
            "Split ${NAME}, if groups of them have nothing to do with each other."
            "Give it a limit of its own with BECAUSE, if they all belong together. A function with a mode argument in place of several only lowers the number.")
    endif()
    set(LIMIT "${MAX_API_DENSITY_${NAME}_LIMIT}")
    if(NOT "${LIMIT}" STREQUAL "" AND HAS_SOURCES_${NAME})
        _arch_count_lines(LINES ${FILES_${NAME}})
        if(LINES GREATER 0)
            math(EXPR DENSITY "${COUNT} * 100 / ${LINES}")
            _arch_raise(MAX_API_DENSITY_${NAME} ${DENSITY})
            set(LIMIT "${MAX_API_DENSITY_${NAME}_LIMIT}")
            if(DENSITY GREATER LIMIT)
                add_record(MAX_API_DENSITY_${NAME} MAX_API_DENSITY ${NAME} ${DENSITY} "${PLACE}"
                    "${NAME} offers ${COUNT} functions for its ${LINES} lines, which is ${DENSITY} for every 100, and the limit is ${LIMIT}"
                    "it hides little: using it takes nearly as much knowledge as doing the same without it."
                    "Move more of what its users do around these calls into them."
                    "Join it with the subsystem that uses it most."
                    "Give it a limit of its own with BECAUSE, if it is meant to be thin, such as a layer around a device.")
            endif()
        endif()
    endif()
    check_names(PUBLIC_NAMES "functions, types and variables")
    check_names(PUBLIC_CONSTANT_NAMES "constants and macros")
    if(NOT HAS_DOCS)
        set(OFFERED)
    endif()
    foreach(ENTRY IN LISTS OFFERED)
        string(REGEX MATCH "^([^|]*)[|](.*)[|]([0-9]+)$" IGNORED "${ENTRY}")
        set(ITEM "${CMAKE_MATCH_1}")
        set(FILE "${CMAKE_MATCH_2}")
        set(LINE "${CMAKE_MATCH_3}")
        # Several declarations can be about the same thing. One that says it is enough.
        if(NOT "${HAS_DOCS_${ITEM}}")
            string(REGEX REPLACE "^::(.*)$" "\\1" ITEM "${ITEM}")
            cmake_path(RELATIVE_PATH FILE BASE_DIRECTORY "${SOURCE_DIR}")
            add_record(UNDOCUMENTED_API_${NAME} UNDOCUMENTED_API ${NAME} "${ITEM}" "${FILE}:${LINE}"
                "${ITEM} is public, but no comment says what it is for"
                "whoever uses it has to read how it works, and relies on whatever it does now."
                "Say what it does for its caller, and what they have to know: units, who owns what, and what happens if it fails."
                "Give it a better name or fewer duties, if that takes many words. A comment that only repeats the name helps nobody."
                "Take it out of the public and shared headers, if only its own subsystem needs it.")
        endif()
    endforeach()
    finish_check("${DIR}/findings/api/${NAME}.txt")
endmacro()

# ---- Linking a subsystem alone -----------------------------------------------

# Runs the linker, and reports what is missing. If the policy only warns, it makes an
# empty program so that the build goes on.
macro(link)
    include("${SETTINGS}")
    set(CODE "")
    set(PROGRAM "")
    set(PREVIOUS "")
    set(IN_COMMAND FALSE)
    math(EXPR LAST_ARGUMENT "${CMAKE_ARGC} - 1")
    foreach(INDEX RANGE ${LAST_ARGUMENT})
        set(ARGUMENT "${CMAKE_ARGV${INDEX}}")
        if(IN_COMMAND)
            string(APPEND CODE " [=====[${ARGUMENT}]=====]")
            if("${PREVIOUS}" STREQUAL "-o")
                set(PROGRAM "${ARGUMENT}")
            endif()
            set(PREVIOUS "${ARGUMENT}")
        elseif("${ARGUMENT}" STREQUAL "--")
            set(IN_COMMAND TRUE)
        endif()
    endforeach()
    cmake_language(EVAL CODE
        "execute_process(COMMAND ${CODE} RESULT_VARIABLE STATUS OUTPUT_VARIABLE OUTPUT ERROR_VARIABLE OUTPUT)")
    set(FOUND "")
    if(NOT "${STATUS}" STREQUAL "0")
        string(REGEX MATCHALL "undefined (reference to|symbol:) [^\n]+" LINES "${OUTPUT}")
        set(MISSING)
        foreach(LINE IN LISTS LINES)
            string(REGEX REPLACE "^undefined (reference to|symbol:) [`'\"]?" "" LINE "${LINE}")
            string(REGEX REPLACE "['\"]$" "" LINE "${LINE}")
            list(APPEND MISSING "${LINE}")
        endforeach()
        list(REMOVE_DUPLICATES MISSING)
        list(LENGTH MISSING COUNT)
        set(NEEDED ${MISSING})
        if(COUNT GREATER 5)
            list(SUBLIST MISSING 0 5 NEEDED)
            math(EXPR COUNT "${COUNT} - 5")
            list(APPEND NEEDED "${COUNT} more")
        endif()
        list(JOIN NEEDED ", " NEEDED)
        set(TEXT "${NAME} doesn't link on its own: nothing in its DEPENDS has ${NEEDED}")
        list(JOIN MISSING ", " VALUE)
        if(NOT MISSING)
            string(REGEX MATCH "[^\n]*[^\n ]" FIRST_LINE "${OUTPUT}")
            set(TEXT "${NAME} doesn't link on its own: ${FIRST_LINE}")
            set(VALUE "")
        endif()
        add_record(LINKS_ALONE_${NAME} LINKS_ALONE ${NAME} "${VALUE}" "${PLACE_${NAME}}" "${TEXT}"
            "it can't be tested or reused without parts that it doesn't say it needs."
            "Have the caller pass in what is missing, such as a function to call."
            "Move what is missing to ${NAME}, or to something that it depends on."
            "Add the subsystem or library that has it to the DEPENDS of ${NAME}, if ${NAME} really should know about it. That can't be one that depends on ${NAME}.")
        if("${LINKS_ALONE_${NAME}_LEVEL}" STREQUAL "FAIL")
            file(REMOVE "${PROGRAM}")
        else()
            file(WRITE "${PROGRAM}" "")
        endif()
    endif()
    set(STAMP "${DIR}/alone/${NAME}.stamp")
    finish_check("${DIR}/findings/alone/${NAME}.txt")
endmacro()

if("${CMAKE_SCRIPT_MODE_FILE}" STREQUAL "${CMAKE_CURRENT_LIST_FILE}")
    if("${CHECK}" STREQUAL "symbols")
        symbols()
    elseif("${CHECK}" STREQUAL "api")
        api()
    elseif("${CHECK}" STREQUAL "link")
        link()
    endif()
endif()
