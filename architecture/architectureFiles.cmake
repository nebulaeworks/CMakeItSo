# The part of architecture.cmake that looks at the subsystems' files themselves, with
# cmake -P:
#
#   CHECK=files  what they are called, where they are, and what is in them twice
#
# SETTINGS is the file that architectureCheck.cmake describes. This uses:
#
#   CTAGS, CTAGS_VERSION, FILES_<subsystem>, LIBRARY_<subsystem>
#
# It writes STAMP.d with the files that it has read, and makes STAMP if nothing stops
# the build.
cmake_policy(VERSION 3.24)
include("${CMAKE_CURRENT_LIST_DIR}/architectureSymbols.cmake")

# ---- Which files -------------------------------------------------------------

# Sets FILES to the files of all the subsystems and targets outside them, OWNER_<path>
# to whose each is, and KIND_<path> to public, shared, private or source. Headers that
# no subsystem lists are private to the one that they are next to. What the build makes
# is left out.
macro(find_files)
    set(FILES)
    foreach(SUBSYSTEM IN LISTS OWNERS)
        list(APPEND FILES ${FILES_${SUBSYSTEM}})
    endforeach()
    _arch_git(HEADERS -c core.quotePath=off ls-files --cached --others --exclude-standard
        -- *.h *.hh *.hpp *.hxx *.inl *.ipp *.tpp *.inc)
    string(REPLACE "\n" ";" HEADERS "${HEADERS}")
    list(TRANSFORM HEADERS PREPEND "${SOURCE_DIR}/")
    list(APPEND FILES ${HEADERS})
    list(REMOVE_DUPLICATES FILES)
    list(SORT FILES)
    set(ALL_FILES ${FILES})
    set(FILES)
    foreach(FILE IN LISTS ALL_FILES)
        classify(OWNER KIND "${FILE}")
        cmake_path(IS_PREFIX BUILD_DIR "${FILE}" IN_BUILD)
        if(OWNER IN_LIST OWNERS AND NOT IN_BUILD AND EXISTS "${FILE}")
            list(APPEND FILES "${FILE}")
            set("OWNER_${FILE}" "${OWNER}")
            set("KIND_${FILE}" "${KIND}")
        endif()
    endforeach()
endmacro()

# Sets OUT_VAR to those of FILES that RULE is on for.
function(find_checked OUT_VAR RULE)
    set(FOUND)
    foreach(FILE IN LISTS FILES)
        _arch_policy_in(POLICY "${RULE}_${OWNER_${FILE}}" ${RULE} "${FILE}")
        if(NOT "${${POLICY}_LEVEL}" MATCHES "^(OFF)?$")
            list(APPEND FOUND "${FILE}")
        endif()
    endforeach()
    set(${OUT_VAR} "${FOUND}" PARENT_SCOPE)
endfunction()

# ---- Names and places --------------------------------------------------------

# Sets POLICY to the one of RULE that holds in FILE, whose owner is the caller's OWNER,
# and PATTERN and SHOWN to its patterns, as a regular expression and as they are shown.
macro(find_pattern RULE FILE)
    _arch_policy_in(POLICY "${RULE}_${OWNER}" ${RULE} "${FILE}")
    if(NOT DEFINED PATTERN_OF_${POLICY})
        _arch_name_pattern(PATTERN_OF_${POLICY} IGNORED "${OWNER}" "${LIBRARY_${OWNER}}"
            ${${POLICY}_LIMIT})
    endif()
    set(PATTERN "${PATTERN_OF_${POLICY}}")
    list(JOIN ${POLICY}_LIMIT " or " SHOWN)
endmacro()

macro(check_file_names)
    find_checked(CHECKED FILE_NAMES)
    foreach(FILE IN LISTS CHECKED)
        set(OWNER "${OWNER_${FILE}}")
        find_pattern(FILE_NAMES "${FILE}")
        cmake_path(GET FILE FILENAME ITEM)
        cmake_path(RELATIVE_PATH FILE BASE_DIRECTORY "${SOURCE_DIR}")
        if(NOT "${ITEM}" MATCHES "${PATTERN}")
            add_record(${POLICY} FILE_NAMES ${OWNER} "${FILE}" "${FILE}:1"
                "${ITEM} doesn't fit how the files of ${OWNER} are called: ${SHOWN}"
                "a name that breaks the pattern is hard to guess, and looks as if it meant something."
                "Rename it."
                "Move it, if it is named after the subsystem that it should be in.")
        endif()
    endforeach()
endmacro()

# Checks the files of the kinds after WHAT with RULE.
macro(check_paths RULE WHAT)
    find_checked(CHECKED ${RULE})
    foreach(FILE IN LISTS CHECKED)
        set(OWNER "${OWNER_${FILE}}")
        find_pattern(${RULE} "${FILE}")
        set(KINDS ${ARGN})
        if(NOT "${KIND_${FILE}}" IN_LIST KINDS)
            continue()
        endif()
        cmake_path(RELATIVE_PATH FILE BASE_DIRECTORY "${SOURCE_DIR}")
        if(NOT "${FILE}" MATCHES "${PATTERN}")
            add_record(${POLICY} ${RULE} ${OWNER} "${FILE}" "${FILE}:1"
                "this isn't where the ${WHAT} of ${OWNER} are: ${SHOWN}"
                "whoever looks for it there won't find it, and may write it again."
                "Move it there."
                "List it in the subsystem that it is next to, if it belongs there.")
        endif()
    endforeach()
endmacro()

# ---- Copied code -------------------------------------------------------------

# These stand for what would break a list or a regular expression.
string(ASCII 1 COMMENT_END)
string(ASCII 2 COMMENT_START)
string(ASCII 3 QUOTE)
string(ASCII 4 SEMICOLON)
string(ASCII 5 LEFT_BRACKET)
string(ASCII 6 RIGHT_BRACKET)
string(ASCII 7 BACKSLASH)
# This is after each word.
string(ASCII 8 WORD_END)

# Sets WORDS_VAR to a list of the lines of FILE without comments, spaces, braces and
# what is in strings, and SHAPES_VAR to the same without any words, which are names,
# keywords and numbers. This isn't a parser: what it gets wrong is wrong in every copy.
function(read_code WORDS_VAR SHAPES_VAR FILE)
    file(READ "${FILE}" TEXT)
    string(REPLACE "\\\"" "${QUOTE}" TEXT "${TEXT}")
    string(REPLACE "'\"'" "'${QUOTE}'" TEXT "${TEXT}")
    string(REPLACE "\\" "${BACKSLASH}" TEXT "${TEXT}")
    string(REPLACE ";" "${SEMICOLON}" TEXT "${TEXT}")
    string(REPLACE "[" "${LEFT_BRACKET}" TEXT "${TEXT}")
    string(REPLACE "]" "${RIGHT_BRACKET}" TEXT "${TEXT}")
    string(REPLACE "*/" "${COMMENT_END}" TEXT "${TEXT}")
    string(REPLACE "/*" "${COMMENT_START}" TEXT "${TEXT}")
    # Whichever comes first is what it is: a string can have // in it.
    set(COMMENT "${COMMENT_START}[^${COMMENT_END}]*${COMMENT_END}")
    string(REGEX REPLACE "(\"[^\"\n]*\"|${COMMENT})|//[^\n${COMMENT_END}]*" "\\1" TEXT "${TEXT}")
    string(REGEX MATCHALL "${COMMENT}" COMMENTS "${TEXT}")
    foreach(ONE IN LISTS COMMENTS)
        string(REGEX REPLACE "[^\n]+" "" LINES "${ONE}")
        string(REPLACE "${ONE}" "${LINES}" TEXT "${TEXT}")
    endforeach()
    string(REGEX REPLACE "\"[^\"\n]*\"" "\"\"" TEXT "${TEXT}")
    string(REGEX REPLACE "([A-Za-z0-9_]+)" "\\1${WORD_END}" TEXT "${TEXT}")
    # Some write a brace on a line of its own.
    string(REGEX REPLACE "[ \t\r{}]+" "" TEXT "${TEXT}")
    string(REPLACE "\n" ";" WORDS "${TEXT}")
    string(REGEX REPLACE "[A-Za-z0-9_]+" "" TEXT "${TEXT}")
    string(REPLACE "\n" ";" SHAPES "${TEXT}")
    set(${WORDS_VAR} "${WORDS}" PARENT_SCOPE)
    set(${SHAPES_VAR} "${SHAPES}" PARENT_SCOPE)
endfunction()

# Sets OUT_VAR to whether the WINDOW lines up to number SECOND are the ones up to number
# FIRST with some other names, which has to be the same one each time, and some other
# numbers. In a list of similar declarations nearly all of them differ, so at most a
# third of them may. Sets
# HAS_OTHER_NAMES to whether any does.
function(is_copy OUT_VAR FIRST SECOND)
    set(${OUT_VAR} FALSE PARENT_SCOPE)
    set(FIRST_TEXT "")
    set(SECOND_TEXT "")
    foreach(BACK RANGE 1 ${WINDOW})
        math(EXPR ONE "${FIRST} - ${WINDOW} + ${BACK}")
        math(EXPR OTHER "${SECOND} - ${WINDOW} + ${BACK}")
        string(APPEND FIRST_TEXT "${WORDS_${ONE}}")
        string(APPEND SECOND_TEXT "${WORDS_${OTHER}}")
    endforeach()
    if("${FIRST_TEXT}" STREQUAL "${SECOND_TEXT}")
        set(${OUT_VAR} TRUE PARENT_SCOPE)
        return()
    endif()
    set(KEYWORDS if else for while do switch case return break continue goto default)
    set(ALL_COUNT 0)
    set(OTHER_COUNT 0)
    string(REGEX MATCHALL "[A-Za-z0-9_]+" FIRST_WORDS "${FIRST_TEXT}")
    string(REGEX MATCHALL "[A-Za-z0-9_]+" SECOND_WORDS "${SECOND_TEXT}")
    foreach(ONE OTHER IN ZIP_LISTS FIRST_WORDS SECOND_WORDS)
        if("${ONE} ${OTHER}" MATCHES "(^| )[0-9]")
            # The same number can mean several things.
            math(EXPR ALL_COUNT "${ALL_COUNT} + 1")
            if(NOT "${ONE}" STREQUAL "${OTHER}")
                math(EXPR OTHER_COUNT "${OTHER_COUNT} + 1")
            endif()
        elseif(DEFINED "TO_${ONE}")
            if(NOT "${TO_${ONE}}" STREQUAL "${OTHER}")
                return()
            endif()
        elseif(DEFINED "FROM_${OTHER}")
            return()
        else()
            set("TO_${ONE}" "${OTHER}")
            set("FROM_${OTHER}" "${ONE}")
            math(EXPR ALL_COUNT "${ALL_COUNT} + 1")
            if(NOT "${ONE}" STREQUAL "${OTHER}")
                math(EXPR OTHER_COUNT "${OTHER_COUNT} + 1")
                if(ONE IN_LIST KEYWORDS OR OTHER IN_LIST KEYWORDS)
                    return()
                endif()
            endif()
        endif()
    endforeach()
    math(EXPR OTHER_COUNT "${OTHER_COUNT} * 3")
    if(OTHER_COUNT LESS_EQUAL ALL_COUNT)
        set(${OUT_VAR} TRUE PARENT_SCOPE)
        set(HAS_OTHER_NAMES TRUE PARENT_SCOPE)
    endif()
endfunction()

# Numbers the lines that count in all CHECKED files, and sets for each number:
#
#   WORDS_<n>, SHAPE_<n>  what read_code() makes of it. The second is the number of the
#                         first line of that shape
#   FILE_<n>, LINE_<n>    where it is
#   IS_REPEATED_<shape>   whether several lines have it
#
# LAST_OF_<path> is the last number in that file.
macro(number_lines)
    set(COUNT 0)
    # What is left of a line on its own that anyone would write.
    set(TRIVIAL "^#|^((else|break|return|public|private|protected|default)${WORD_END})?[^A-Za-z0-9_]*$")
    foreach(FILE IN LISTS CHECKED)
        read_code(FILE_WORDS FILE_SHAPES "${FILE}")
        set(NUMBER 0)
        foreach(WORDS SHAPE IN ZIP_LISTS FILE_WORDS FILE_SHAPES)
            math(EXPR NUMBER "${NUMBER} + 1")
            if("${WORDS}" MATCHES "${TRIVIAL}")
                continue()
            endif()
            math(EXPR COUNT "${COUNT} + 1")
            if(DEFINED "FIRST_${SHAPE}")
                set(IS_REPEATED_${FIRST_${SHAPE}} TRUE)
            else()
                set("FIRST_${SHAPE}" ${COUNT})
            endif()
            set(WORDS_${COUNT} "${WORDS}")
            set(SHAPE_${COUNT} "${FIRST_${SHAPE}}")
            set(FILE_${COUNT} "${FILE}")
            set(LINE_${COUNT} ${NUMBER})
        endforeach()
        set("LAST_OF_${FILE}" ${COUNT})
    endforeach()
endmacro()

# Ends the piece that is being followed, and counts it for its two files.
macro(end_piece)
    if(PIECE_LENGTH GREATER 0)
        math(EXPR AT "${PIECE_END} - ${PIECE_LENGTH} + 1")
        math(EXPR FROM "${PIECE_FROM_END} - ${PIECE_LENGTH} + 1")
        set(PAIR "${FILE_${AT}}|${FILE_${FROM}}")
        if(NOT PAIR IN_LIST PAIRS)
            list(APPEND PAIRS "${PAIR}")
            set("LONGEST_${PAIR}" 0)
        endif()
        list(APPEND "PIECES_${PAIR}" ${PIECE_LENGTH})
        if(PIECE_LENGTH GREATER "${LONGEST_${PAIR}}")
            set("LONGEST_${PAIR}" ${PIECE_LENGTH})
            set("AT_${PAIR}" ${AT})
            set("FROM_${PAIR}" ${FROM})
            set("IS_RENAMED_${PAIR}" ${HAS_OTHER_NAMES})
        endif()
        set(LAST_REPORTED ${PIECE_END})
        set(PIECE_LENGTH 0)
    endif()
endmacro()

# Finds the pieces of WINDOW lines or more that are there twice. WINDOWS_<shapes> are the
# numbers of the last lines of the pieces with those shapes so far.
macro(find_pieces)
    set(PAIRS)
    set(LAST_REPORTED 0)
    set(PIECE_LENGTH 0)
    set(NUMBER 0)
    foreach(FILE IN LISTS CHECKED)
        set(RUN "")
        set(RUN_LENGTH 0)
        while(NUMBER LESS "${LAST_OF_${FILE}}")
            math(EXPR NUMBER "${NUMBER} + 1")
            set(SHAPE ${SHAPE_${NUMBER}})
            if(NOT IS_REPEATED_${SHAPE})
                set(RUN "")
                set(RUN_LENGTH 0)
                continue()
            endif()
            string(APPEND RUN ",${SHAPE}")
            math(EXPR RUN_LENGTH "${RUN_LENGTH} + 1")
            if(RUN_LENGTH LESS WINDOW)
                continue()
            elseif(RUN_LENGTH GREATER WINDOW)
                string(REGEX REPLACE "^,[0-9]+(.*)$" "\\1" RUN "${RUN}")
            endif()
            find_origin()
            # The first few are enough. There can be thousands in a table.
            list(LENGTH "WINDOWS_${RUN}" LENGTH)
            if(LENGTH LESS 10)
                list(APPEND "WINDOWS_${RUN}" ${NUMBER})
            endif()
        endwhile()
        end_piece()
    endforeach()
endmacro()

# Looks for an earlier piece like the one that ends at NUMBER. It goes on with the one
# that is being followed if it can.
macro(find_origin)
    set(CANDIDATES ${WINDOWS_${RUN}})
    if(PIECE_LENGTH GREATER 0)
        math(EXPR NEXT "${PIECE_FROM_END} + 1")
        math(EXPR GAP "${NUMBER} - ${NEXT}")
        math(EXPR PIECE_NEXT "${PIECE_END} + 1")
        set(IS_FOLLOWED FALSE)
        if(NUMBER EQUAL PIECE_NEXT AND GAP GREATER PIECE_LENGTH AND NEXT IN_LIST CANDIDATES)
            is_copy(IS_FOLLOWED ${NEXT} ${NUMBER})
        endif()
        if(IS_FOLLOWED)
            set(PIECE_END ${NUMBER})
            set(PIECE_FROM_END ${NEXT})
            math(EXPR PIECE_LENGTH "${PIECE_LENGTH} + 1")
            set(CANDIDATES)
        else()
            end_piece()
        endif()
    endif()
    math(EXPR START "${NUMBER} - ${WINDOW}")
    if(START GREATER_EQUAL LAST_REPORTED)
        foreach(CANDIDATE IN LISTS CANDIDATES)
            # Not a piece that overlaps with this one.
            if(CANDIDATE GREATER START)
                break()
            endif()
            set(HAS_OTHER_NAMES FALSE)
            is_copy(IS_FOUND ${CANDIDATE} ${NUMBER})
            if(IS_FOUND)
                set(PIECE_END ${NUMBER})
                set(PIECE_FROM_END ${CANDIDATE})
                set(PIECE_LENGTH ${WINDOW})
                break()
            endif()
        endforeach()
    endif()
endmacro()

# Reports the pieces that are longer than the limit of either of their subsystems, one
# finding for each two files.
macro(check_copies)
    find_checked(CHECKED MAX_COPIED_LINES)
    set(LIMITS)
    foreach(FILE IN LISTS CHECKED)
        _arch_policy_in("POLICY_OF_${FILE}" "MAX_COPIED_LINES_${OWNER_${FILE}}" MAX_COPIED_LINES
            "${FILE}")
        list(APPEND LIMITS "${${POLICY_OF_${FILE}}_LIMIT}")
    endforeach()
    if(LIMITS)
        list(SORT LIMITS COMPARE NATURAL)
        list(GET LIMITS 0 WINDOW)
        math(EXPR WINDOW "${WINDOW} + 1")
        number_lines()
        find_pieces()
    endif()
    foreach(PAIR IN LISTS PAIRS)
        set(AT "${AT_${PAIR}}")
        set(FROM "${FROM_${PAIR}}")
        set(FILE "${FILE_${AT}}")
        set(FROM_FILE "${FILE_${FROM}}")
        set(OWNER "${OWNER_${FILE}}")
        set(POLICY "${POLICY_OF_${FILE}}")
        set(LIMIT "${${POLICY}_LIMIT}")
        set(FROM_POLICY "${POLICY_OF_${FROM_FILE}}")
        if("${${FROM_POLICY}_LIMIT}" LESS LIMIT)
            set(OWNER "${OWNER_${FROM_FILE}}")
            set(POLICY "${FROM_POLICY}")
            set(LIMIT "${${POLICY}_LIMIT}")
        endif()
        set(TOTAL 0)
        set(PIECE_COUNT 0)
        foreach(LENGTH IN LISTS "PIECES_${PAIR}")
            if(LENGTH GREATER LIMIT)
                math(EXPR TOTAL "${TOTAL} + ${LENGTH}")
                math(EXPR PIECE_COUNT "${PIECE_COUNT} + 1")
            endif()
        endforeach()
        if(PIECE_COUNT EQUAL 0)
            continue()
        endif()
        set(SAME "the same as")
        if("${IS_RENAMED_${PAIR}}")
            set(SAME "the same, except for some names, as")
        endif()
        set(MORE "")
        if(PIECE_COUNT GREATER 1)
            set(MORE ". There are ${PIECE_COUNT} such pieces, with ${TOTAL} lines in all")
        endif()
        cmake_path(RELATIVE_PATH FILE BASE_DIRECTORY "${SOURCE_DIR}")
        cmake_path(RELATIVE_PATH FROM_FILE BASE_DIRECTORY "${SOURCE_DIR}")
        set(BOTH "${FILE} ${FROM_FILE}")
        if("${FILE}" STREQUAL "${FROM_FILE}")
            set(BOTH "${FILE}")
        endif()
        foreach(KEY LEVEL LIMIT HARD_LEVEL HARD_LIMIT WHY INSTEAD)
            set(COPIES_${KEY} "${${POLICY}_${KEY}}")
        endforeach()
        _arch_raise(COPIES ${LONGEST_${PAIR}})
        set(LIMIT "${COPIES_LIMIT}")
        add_record(COPIES MAX_COPIED_LINES "${BOTH}" ${TOTAL} "${FILE}:${LINE_${AT}}"
            "${LONGEST_${PAIR}} lines from here are ${SAME} those from ${FROM_FILE}:${LINE_${FROM}}, and the limit is ${LIMIT}${MORE}"
            "whoever changes or corrects one of them has to know about the other, and nothing tells them."
            "Give what they do a function, in a subsystem that both can use, with what differs as parameters."
            "Go through a table with one piece of code, if they only differ in their values."
            "Keep both, if they are only alike by chance and will change for different reasons. Joining those makes both harder to change, and so does a function with a flag for each difference.")
    endforeach()
endmacro()

# ---- What is defined twice ---------------------------------------------------

# Sets, for the types and constants in the CHECKED files:
#
#   TYPES, CONSTANTS        <path>|<name with its scope>
#   PLACE_OF_<definition>   <path>|<line>
#   MEMBERS_OF_<type>       its fields or enumerators
#   VALUE_OF_<constant>     what it stands for
macro(read_definitions)
    set(TYPES)
    set(CONSTANTS)
    # %C is the line that it is on.
    execute_process(
        COMMAND "${CTAGS}" --options=NONE -o - --sort=no --output-format=xref
                --languages=C,C++ --fields=+aSt "--fields-C=+{properties}{macrodef}"
                "--fields-C++=+{properties}{macrodef}"
                "--_xformat=%K|%n|%{C++.properties}|%{typeref}|%s|%N|%F|%{signature}|%{C.macrodef}|%C"
                ${CHECKED}
        OUTPUT_VARIABLE TAGS
        ERROR_VARIABLE PROBLEMS
        RESULT_VARIABLE STATUS)
    if(NOT "${STATUS}" STREQUAL "0")
        message(NOTICE "${CTAGS} failed (${STATUS}): ${PROBLEMS}")
        fail()
    endif()
    string(REPLACE "[" "${LEFT_BRACKET}" TAGS "${TAGS}")
    string(REPLACE "]" "${RIGHT_BRACKET}" TAGS "${TAGS}")
    string(REPLACE ";" "${SEMICOLON}" TAGS "${TAGS}")
    string(REPLACE "\\" "${BACKSLASH}" TAGS "${TAGS}")
    string(REGEX MATCHALL "[^\n]+" TAGS "${TAGS}")
    foreach(TAG IN LISTS TAGS)
        if(NOT "${TAG}" MATCHES
           "^([a-z]+)[|]([0-9]+)[|]([^|]*)[|]([^|]*)[|]([^|]*)[|]([A-Za-z_][A-Za-z0-9_]*)[|]([^|]*)[|]([^|]*)[|](.*)$")
            continue()
        endif()
        set(KIND "${CMAKE_MATCH_1}")
        set(LINE "${CMAKE_MATCH_2}")
        set(PROPERTIES "${CMAKE_MATCH_3}")
        set(REFERS_TO "${CMAKE_MATCH_4}")
        set(SCOPE "${CMAKE_MATCH_5}")
        set(ITEM "${CMAKE_MATCH_6}")
        set(FILE "${CMAKE_MATCH_7}")
        set(SIGNATURE "${CMAKE_MATCH_8}")
        set(REST "${CMAKE_MATCH_9}")
        set(DEFINITION "${FILE}|${ITEM}")
        if(NOT "${SCOPE}" STREQUAL "")
            set(DEFINITION "${FILE}|${SCOPE}::${ITEM}")
        endif()
        if("${KIND}" MATCHES "^(struct|class|union|enum)$")
            list(APPEND TYPES "${DEFINITION}")
            set("NAME_OF_${DEFINITION}" "${ITEM}")
            set("PLACE_OF_${DEFINITION}" "${FILE}|${LINE}")
        elseif("${KIND}" STREQUAL "typedef" AND "${REFERS_TO}" MATCHES "^[a-z]+:(__anon.*)$")
            set("NAME_OF_${FILE}|${CMAKE_MATCH_1}" "${ITEM}")
        elseif("${KIND}" MATCHES "^(member|enumerator)$")
            list(APPEND "MEMBERS_OF_${FILE}|${SCOPE}" "${REFERS_TO} ${ITEM}")
        elseif("${KIND}" STREQUAL "macro" AND "${SIGNATURE}" MATCHES "^-?$")
            string(REGEX REPLACE "[|]#[ \t]*define.*$" "" VALUE "${REST}")
            add_constant()
        elseif("${KIND}" STREQUAL "variable"
               AND "${REFERS_TO},${PROPERTIES}" MATCHES ":const |constexpr"
               AND "${REST}" MATCHES
               "[^A-Za-z0-9_]${ITEM}[ \t]*(=[ \t]*|{([^{}]*)}[ \t]*)([^${SEMICOLON}]*)${SEMICOLON}")
            # One that goes on in the next line isn't compared.
            set(VALUE "${CMAKE_MATCH_2}${CMAKE_MATCH_3}")
            add_constant()
        endif()
    endforeach()
endmacro()

# Keeps the constant that the caller's TAG is about, if it has a VALUE.
macro(add_constant)
    string(STRIP "${VALUE}" VALUE)
    if(NOT "${VALUE}" STREQUAL "" AND NOT DEFINED "VALUE_OF_${DEFINITION}")
        list(APPEND CONSTANTS "${DEFINITION}")
        set("NAME_OF_${DEFINITION}" "${ITEM}")
        set("PLACE_OF_${DEFINITION}" "${FILE}|${LINE}")
        set("VALUE_OF_${DEFINITION}" "${VALUE}")
    endif()
endmacro()

# Sets FROM_PLACE to <path>:<line> of the caller's FIRST, and PLACE to that of SECOND.
# Sets OWNER to whose the second is.
macro(find_both)
    string(REGEX MATCH "^(.*)[|]([0-9]+)$" IGNORED "${PLACE_OF_${FIRST}}")
    set(FROM_LINE "${CMAKE_MATCH_2}")
    set(FROM_PLACE "${CMAKE_MATCH_1}")
    cmake_path(RELATIVE_PATH FROM_PLACE BASE_DIRECTORY "${SOURCE_DIR}")
    string(APPEND FROM_PLACE ":${FROM_LINE}")
    string(REGEX MATCH "^(.*)[|]([0-9]+)$" IGNORED "${PLACE_OF_${SECOND}}")
    set(LINE "${CMAKE_MATCH_2}")
    set(PLACE "${CMAKE_MATCH_1}")
    set(OWNER "${OWNER_${PLACE}}")
    cmake_path(RELATIVE_PATH PLACE BASE_DIRECTORY "${SOURCE_DIR}")
    string(APPEND PLACE ":${LINE}")
endmacro()

# Reports that ITEM is there twice, as FIRST and SECOND. HOW they compare.
macro(add_repeated HOW)
    find_both()
    string(REGEX REPLACE ":[0-9]+$" "" SECOND_FILE "${PLACE}")
    _arch_policy_in(POLICY "REPEATED_DEFINITION_${OWNER}" REPEATED_DEFINITION "${SECOND_FILE}")
    add_record(${POLICY} REPEATED_DEFINITION ${OWNER} "${ITEM}" "${PLACE}"
        "${ITEM} is defined here and at ${FROM_PLACE}, ${HOW}"
        "a change to one of them is easily forgotten in the other, and then they silently disagree."
        "Define it once, in a header of the subsystem that decides about it, and include that."
        "Give them different names, if they aren't the same thing.")
endmacro()

# Compares each type with the first ones of that name in other files.
macro(check_types)
    foreach(TYPE IN LISTS TYPES)
        set(ITEM "${NAME_OF_${TYPE}}")
        list(LENGTH "MEMBERS_OF_${TYPE}" COUNT)
        if(COUNT EQUAL 0 OR "${ITEM}" MATCHES "^__anon")
            continue()
        endif()
        string(REGEX REPLACE "[|].*$" "" FILE "${TYPE}")
        foreach(FIRST IN LISTS "TYPES_CALLED_${ITEM}")
            string(REGEX REPLACE "[|].*$" "" FIRST_FILE "${FIRST}")
            if("${FIRST_FILE}" STREQUAL "${FILE}")
                continue()
            endif()
            set(COMMON 0)
            foreach(MEMBER IN LISTS "MEMBERS_OF_${TYPE}")
                if(MEMBER IN_LIST "MEMBERS_OF_${FIRST}")
                    math(EXPR COMMON "${COMMON} + 1")
                endif()
            endforeach()
            list(LENGTH "MEMBERS_OF_${FIRST}" LARGEST)
            if(COUNT GREATER LARGEST)
                set(LARGEST ${COUNT})
            endif()
            math(EXPR TWICE "${COMMON} * 2")
            set(SECOND "${TYPE}")
            if("${MEMBERS_OF_${TYPE}}" STREQUAL "${MEMBERS_OF_${FIRST}}")
                add_repeated("with the same contents")
                break()
            elseif(TWICE GREATER_EQUAL LARGEST)
                add_repeated("and they have ${COMMON} of ${LARGEST} parts in common")
                break()
            endif()
        endforeach()
        list(APPEND "TYPES_CALLED_${ITEM}" "${TYPE}")
    endforeach()
endmacro()

# The same for constants. If neither is in a header, one with another value is a
# different constant.
macro(check_constants)
    foreach(CONSTANT IN LISTS CONSTANTS)
        set(ITEM "${NAME_OF_${CONSTANT}}")
        string(REGEX REPLACE "[|].*$" "" FILE "${CONSTANT}")
        set(VALUE "${VALUE_OF_${CONSTANT}}")
        foreach(FIRST IN LISTS "CONSTANTS_CALLED_${ITEM}")
            string(REGEX REPLACE "[|].*$" "" FIRST_FILE "${FIRST}")
            if("${FIRST_FILE}" STREQUAL "${FILE}")
                continue()
            endif()
            set(SECOND "${CONSTANT}")
            if("${VALUE_OF_${FIRST}}" STREQUAL "${VALUE}")
                add_repeated("with the same value")
                break()
            elseif("${KIND_${FILE}} ${KIND_${FIRST_FILE}}" MATCHES "public|shared|private")
                add_repeated("with different values")
                break()
            endif()
        endforeach()
        list(APPEND "CONSTANTS_CALLED_${ITEM}" "${CONSTANT}")
    endforeach()
endmacro()

# ---- Putting it together -----------------------------------------------------

# Writes what STAMP depends on, as make does.
macro(write_depfile)
    set(PATHS ${FILES})
    list(TRANSFORM PATHS REPLACE "([ #])" "\\\\\\1")
    list(TRANSFORM PATHS REPLACE "[$]" "$$")
    list(JOIN PATHS " \\\n  " PATHS)
    string(REGEX REPLACE "([ #])" "\\\\\\1" TARGET_PATH "${STAMP}")
    file(WRITE "${STAMP}.d" "${TARGET_PATH}: \\\n  ${PATHS}\n")
endmacro()

macro(files)
    include("${SETTINGS}")
    include("${DIR}/headers.cmake")
    set(FOUND "")
    find_files()
    write_depfile()
    check_file_names()
    check_paths(SOURCE_PATHS "source files" source)
    check_paths(PUBLIC_HEADER_PATHS "public headers" public)
    check_paths(PRIVATE_HEADER_PATHS "headers that aren't public" shared private)
    find_checked(CHECKED REPEATED_DEFINITION)
    if(CHECKED AND NOT "${CTAGS_VERSION}" STREQUAL "")
        read_definitions()
        check_types()
        check_constants()
    endif()
    check_copies()
    finish_check("${DIR}/findings/files.txt")
endmacro()

if("${CMAKE_SCRIPT_MODE_FILE}" STREQUAL "${CMAKE_CURRENT_LIST_FILE}")
    if("${CHECK}" STREQUAL "files")
        files()
    endif()
endif()
