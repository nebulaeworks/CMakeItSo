# The part of architecture.cmake that looks at the project as a whole and at its
# history, with cmake -P:
#
#   CHECK=summary   prints the warnings at the end of a build
#   CHECK=check     the same for check-architecture, which fails if there are any,
#                   and compares with an earlier commit even if that has to be
#                   built first
#   CHECK=start     records the warnings that there are now as known
#   CHECK=script    runs one of the project's own checks, given after --
#   CHECK=coverage  adds the coverage to the history
#   CHECK=history   prints the history
#
# SETTINGS is the file that architecture.cmake has written for them:
#
#   SOURCE_DIR, BUILD_DIR, DIR, GENERATOR, WARNINGS_AS_ERRORS
#   ACCEPTED_NAME, ACCEPTED_FILE   the accepted warnings
#   SUBSYSTEMS
#   OUTSIDE                        the project's own targets outside subsystems
#   OWNERS                         both
#   PLACE_<subsystem>, FILES_<subsystem>, USES_<subsystem>
#   PUBLIC_COUNT_<subsystem>, USED_BY_COUNT_<subsystem>
#   OTHER_LIBRARIES                those in OUTSIDE that are libraries, if there
#                                  are subsystems
#   <rule>_<subsystem>_{LEVEL,LIMIT,HARD_LEVEL,HARD_LIMIT,HELPERS,WHY,INSTEAD}  those about
#   the whole project and those that are only for architectureSymbols.cmake or
#   architectureFiles.cmake, which describe them
#
# The history is in Git notes, in refs/notes/metrics. Each note belongs to a tree,
# which is one exact set of files, and has lines like these:
#
#   subsystem=card lines=812 public-headers=2 uses=audio,rates used-by=1 tools=cmakeitso-1
#   api=card functions=14 tools=ctags-6.2.1
#   size=card longest=48 complexity=11 tools=clang-tidy-22.1.0
#   coverage lines=93.1 branches=81.0 tools=gcovr-8.4
#   known rule=max-dependencies subject=card value=4
#
# A line "measured" is for a project without subsystems that has nothing else to say.
#
# The known ones are warnings that aren't shown, as they are older than the
# history. A line that is just "start" says that --start made the note, so its
# numbers are for the files on disk at the time.
cmake_policy(VERSION 3.24)
if(NOT COMMAND _arch_format)
    include("${CMAKE_CURRENT_LIST_DIR}/architectureRun.cmake")
endif()

# How the lines are counted. Numbers with other tools can't be compared.
set(_ARCH_TOOLS cmakeitso-1)
set(_ARCH_NOTES refs/notes/metrics)
# The lines of a note that measuring a commit again replaces.
set(_ARCH_MEASURED "^(subsystem|api|size|known|measured)")

# ---- Accepted and known warnings ---------------------------------------------
#
# ACCEPTED_<rule>|<subject> and KNOWN_<rule>|<subject> are lists of the values that
# are covered, each after a =. A number covers smaller ones too.

# Sets OUT_VAR to the patterns after LIBRARY, with the names that arch_policy() describes
# instead of {subsystem}, {library} and the like.
function(_arch_fill_names OUT_VAR SUBSYSTEM LIBRARY)
    set(PATTERNS "${ARGN}")
    if("${LIBRARY}" STREQUAL "")
        set(LIBRARY "${SUBSYSTEM}")
    endif()
    foreach(WHAT SUBSYSTEM LIBRARY)
        string(TOLOWER "${WHAT}" LOWER)
        string(SUBSTRING "${WHAT}" 0 1 FIRST)
        string(SUBSTRING "${LOWER}" 1 -1 REST)
        set(CAMEL "")
        string(REGEX MATCHALL "[A-Za-z0-9]+" PARTS "${${WHAT}}")
        foreach(PART IN LISTS PARTS)
            string(SUBSTRING "${PART}" 0 1 INITIAL)
            string(SUBSTRING "${PART}" 1 -1 PART)
            string(TOUPPER "${INITIAL}" INITIAL)
            string(APPEND CAMEL "${INITIAL}${PART}")
        endforeach()
        string(TOUPPER "${${WHAT}}" UPPER)
        string(REPLACE "{${LOWER}}" "${${WHAT}}" PATTERNS "${PATTERNS}")
        string(REPLACE "{${WHAT}}" "${UPPER}" PATTERNS "${PATTERNS}")
        string(REPLACE "{${FIRST}${REST}}" "${CAMEL}" PATTERNS "${PATTERNS}")
    endforeach()
    set(${OUT_VAR} "${PATTERNS}" PARENT_SCOPE)
endfunction()

# Sets OUT_VAR to a regular expression for names that fit one of the patterns after
# LIBRARY, which arch_policy() describes, and UNKNOWN_VAR to something in them that it
# doesn't know, if there is any.
function(_arch_name_pattern OUT_VAR UNKNOWN_VAR SUBSYSTEM LIBRARY)
    _arch_fill_names(PATTERNS "${SUBSYSTEM}" "${LIBRARY}" ${ARGN})
    set("NAME_{lower_case}" "[a-z][a-z0-9]*(_[a-z0-9]+)*")
    set("NAME_{UPPER_CASE}" "[A-Z][A-Z0-9]*(_[A-Z0-9]+)*")
    set("NAME_{camelBack}" "[a-z][A-Za-z0-9]*")
    set("NAME_{CamelCase}" "[A-Z][A-Za-z0-9]*")

    set(ALL "")
    set(${UNKNOWN_VAR} "" PARENT_SCOPE)
    foreach(PATTERN IN LISTS PATTERNS)
        string(REGEX MATCHALL "{[^{}]*}" USED "${PATTERN}")
        _arch_escape(PATTERN "${PATTERN}")
        string(REPLACE "*" ".*" PATTERN "${PATTERN}")
        foreach(NAME IN LISTS USED)
            if(NOT DEFINED "NAME_${NAME}")
                set(${UNKNOWN_VAR} "${NAME}" PARENT_SCOPE)
            endif()
            string(REPLACE "${NAME}" "${NAME_${NAME}}" PATTERN "${PATTERN}")
        endforeach()
        string(APPEND ALL "|${PATTERN}")
    endforeach()
    if(NOT "${ALL}" STREQUAL "")
        string(SUBSTRING "${ALL}" 1 -1 ALL)
    endif()
    set(${OUT_VAR} "^(${ALL})$" PARENT_SCOPE)
endfunction()

# A policy is in variables that start with the same name: <policy>_LEVEL and _LIMIT, and
# if it has two levels, _HARD_LEVEL and _HARD_LIMIT for the higher one. _HELPERS is only
# for MAX_ROUTING_COMPLEXITY.

# Makes the level and limit of POLICY those of its higher level, if COUNT is over that.
macro(_arch_raise POLICY COUNT)
    if(NOT "${${POLICY}_HARD_LIMIT}" STREQUAL "" AND "${COUNT}" GREATER "${${POLICY}_HARD_LIMIT}")
        set(${POLICY}_LEVEL "${${POLICY}_HARD_LEVEL}")
        set(${POLICY}_LIMIT "${${POLICY}_HARD_LIMIT}")
    endif()
endmacro()

# Sets OUT_VAR to how strict POLICY is about COUNT, from 0 for not at all.
function(_arch_find_rank OUT_VAR POLICY COUNT)
    set(LEVELS OFF INFO WARN FAIL)
    _arch_raise(${POLICY} "${COUNT}")
    if("${COUNT}" GREATER "${${POLICY}_LIMIT}")
        list(FIND LEVELS "${${POLICY}_LEVEL}" RANK)
        set(${OUT_VAR} ${RANK} PARENT_SCOPE)
    else()
        set(${OUT_VAR} 0 PARENT_SCOPE)
    endif()
endfunction()

# Sets OUT_VAR to whether POLICY is looser than OTHER: whether there is a number that it
# is less strict about. If the limits are patterns, it can't tell, so any that aren't the
# same are.
function(_arch_is_looser OUT_VAR POLICY OTHER)
    set(LEVELS OFF INFO WARN FAIL)
    set(${OUT_VAR} FALSE PARENT_SCOPE)
    set(LIMIT "${${POLICY}_LIMIT}")
    set(OTHER_LIMIT "${${OTHER}_LIMIT}")
    if("${${OTHER}_LEVEL}" STREQUAL "OFF")
        return()
    elseif("${${POLICY}_HELPERS}" GREATER "${${OTHER}_HELPERS}")
        # The limit goes down more slowly.
        set(${OUT_VAR} TRUE PARENT_SCOPE)
        return()
    elseif("${LIMIT}" MATCHES "^[0-9]+$" AND "${OTHER_LIMIT}" MATCHES "^[0-9]+$"
           AND NOT "${${POLICY}_LEVEL}" STREQUAL "OFF")
        foreach(COUNT IN LISTS OTHER_LIMIT ${OTHER}_HARD_LIMIT)
            math(EXPR COUNT "${COUNT} + 1")
            _arch_find_rank(RANK ${POLICY} ${COUNT})
            _arch_find_rank(OTHER_RANK ${OTHER} ${COUNT})
            if(RANK LESS OTHER_RANK)
                set(${OUT_VAR} TRUE PARENT_SCOPE)
            endif()
        endforeach()
        return()
    endif()
    list(FIND LEVELS "${${POLICY}_LEVEL}" RANK)
    list(FIND LEVELS "${${OTHER}_LEVEL}" OTHER_RANK)
    if(RANK LESS OTHER_RANK OR (NOT "${LIMIT}" STREQUAL "" AND NOT "${OTHER_LIMIT}" STREQUAL ""
                                AND NOT "${LIMIT}" STREQUAL "${OTHER_LIMIT}"))
        set(${OUT_VAR} TRUE PARENT_SCOPE)
    endif()
endfunction()

# Sets OUT_VAR to whether one of the VALUES covers VALUE.
function(_arch_covers OUT_VAR VALUE VALUES)
    set(${OUT_VAR} FALSE PARENT_SCOPE)
    foreach(COVERED IN LISTS VALUES)
        string(SUBSTRING "${COVERED}" 1 -1 COVERED)
        if("${COVERED}" STREQUAL "${VALUE}"
           OR ("${COVERED}" MATCHES "^[0-9]+$" AND "${VALUE}" MATCHES "^[0-9]+$"
               AND VALUE LESS COVERED))
            set(${OUT_VAR} TRUE PARENT_SCOPE)
            return()
        endif()
    endforeach()
endfunction()

# Sets OUT_VAR to accepted, known or open, for the finding with this KEY.
function(_arch_find_state OUT_VAR KEY)
    string(REGEX MATCH "^([^|]*[|][^|]*)[|](.*)$" IGNORED "${KEY}")
    set(ABOUT "${CMAKE_MATCH_1}")
    set(VALUE "${CMAKE_MATCH_2}")
    set(${OUT_VAR} open PARENT_SCOPE)
    foreach(STATE KNOWN ACCEPTED)
        _arch_covers(IS_COVERED "${VALUE}" "${${STATE}_${ABOUT}}")
        if(IS_COVERED)
            string(TOLOWER "${STATE}" WORD)
            set(${OUT_VAR} "${WORD}" PARENT_SCOPE)
        endif()
    endforeach()
endfunction()

# Reads the accepted warnings from FILE, which findings call NAME. Its lines are
# <rule> | <subject> | <value> | <reason>. Sets the ACCEPTED_... variables,
# ACCEPTED_COUNT, ACCEPTED_<n>_{ABOUT,VALUE,LINE}, and ACCEPTED_ERRORS to records
# of the lines that aren't right.
function(_arch_read_accepted FILE NAME)
    set(TEXT "")
    if(EXISTS "${FILE}")
        file(READ "${FILE}" TEXT)
    endif()
    set(ERRORS "")
    set(COUNT 0)
    set(NUMBER 0)
    while(NOT "${TEXT}" STREQUAL "")
        _arch_take_line(TEXT LINE)
        math(EXPR NUMBER "${NUMBER} + 1")
        string(STRIP "${LINE}" LINE)
        if("${LINE}" STREQUAL "" OR "${LINE}" MATCHES "^#")
            continue()
        endif()
        set(REASON "")
        if("${LINE}" MATCHES "^([^|]+)[|]([^|]*)[|]([^|]*)[|](.*)$")
            set(RULE "${CMAKE_MATCH_1}")
            set(SUBJECT "${CMAKE_MATCH_2}")
            set(VALUE "${CMAKE_MATCH_3}")
            set(REASON "${CMAKE_MATCH_4}")
            foreach(PART RULE SUBJECT VALUE REASON)
                string(STRIP "${${PART}}" ${PART})
            endforeach()
        endif()
        # The finding suggests a line with <why ...> in it.
        if("${REASON}" STREQUAL "" OR "${REASON}" MATCHES "^<.*>$")
            _arch_format(FINDING FAIL "${NAME}:${NUMBER}"
                "this has to be <rule> | <subject> | <value> | <reason>, with a reason"
                accepted "" ""
                "a warning that is accepted without a reason is just ignored."
                "Fix what the warning is about, and remove this line."
                "Write down why it is right in this case.")
            _arch_record(RECORD FAIL accepted "${NAME}" "${NUMBER}" "${FINDING}" "")
            string(APPEND ERRORS "${RECORD}")
            continue()
        endif()
        math(EXPR COUNT "${COUNT} + 1")
        set(ABOUT "${RULE}|${SUBJECT}")
        list(APPEND "ACCEPTED_${ABOUT}" "=${VALUE}")
        set("ACCEPTED_${ABOUT}" "${ACCEPTED_${ABOUT}}" PARENT_SCOPE)
        set(ACCEPTED_${COUNT}_ABOUT "${ABOUT}" PARENT_SCOPE)
        set(ACCEPTED_${COUNT}_VALUE "${VALUE}" PARENT_SCOPE)
        set(ACCEPTED_${COUNT}_LINE ${NUMBER} PARENT_SCOPE)
    endwhile()
    set(ACCEPTED_COUNT ${COUNT} PARENT_SCOPE)
    set(ACCEPTED_ERRORS "${ERRORS}" PARENT_SCOPE)
endfunction()

# ---- Git ---------------------------------------------------------------------

# Runs git in SOURCE_DIR, and sets OUT_VAR to what it prints and OUT_VAR_FAILED to
# whether it failed.
function(_arch_git OUT_VAR)
    find_program(GIT_EXECUTABLE git)
    execute_process(
        COMMAND "${GIT_EXECUTABLE}" ${ARGN}
        WORKING_DIRECTORY "${SOURCE_DIR}"
        RESULT_VARIABLE STATUS
        OUTPUT_VARIABLE OUTPUT
        ERROR_QUIET
        OUTPUT_STRIP_TRAILING_WHITESPACE)
    set(${OUT_VAR}_STATUS "${STATUS}" PARENT_SCOPE)
    set(${OUT_VAR}_FAILED FALSE PARENT_SCOPE)
    if(NOT "${STATUS}" STREQUAL "0")
        set(OUTPUT "")
        set(${OUT_VAR}_FAILED TRUE PARENT_SCOPE)
    endif()
    set(${OUT_VAR} "${OUTPUT}" PARENT_SCOPE)
endfunction()

# Sets OUT_VAR to the files that differ from the last commit, as the hooks do: not
# those that Git doesn't know, unless they are sources.
function(_arch_find_changes OUT_VAR)
    _arch_git(CHANGED diff --name-only --ignore-submodules=dirty HEAD)
    _arch_git(NEW ls-files --others --exclude-standard --
        *.c *.cc *.cpp *.cxx *.h *.hpp)
    string(STRIP "${CHANGED}\n${NEW}" CHANGED)
    set(${OUT_VAR} "${CHANGED}" PARENT_SCOPE)
endfunction()

# Sets NOTED_<tree>, for each tree that has a note, to the refs that have it: our
# own, and those that were fetched from remotes.
macro(_arch_find_notes)
    _arch_git(NOTE_REFS for-each-ref "--format=%(refname)"
        ${_ARCH_NOTES} "refs/notes/remotes/*/metrics")
    string(REPLACE "\n" ";" NOTE_REFS "${NOTE_REFS}")
    foreach(NOTE_REF IN LISTS NOTE_REFS)
        _arch_git(NOTE_LIST notes --ref=${NOTE_REF} list)
        string(REGEX MATCHALL "[0-9a-f]+(\n|$)" NOTE_LIST "${NOTE_LIST}")
        foreach(NOTE_TREE IN LISTS NOTE_LIST)
            string(STRIP "${NOTE_TREE}" NOTE_TREE)
            list(APPEND NOTED_${NOTE_TREE} ${NOTE_REF})
        endforeach()
    endforeach()
endmacro()

# Sets OUT_VAR to the lines of the notes that TREE has.
function(_arch_read_note OUT_VAR TREE)
    set(TEXT "")
    foreach(REF IN LISTS NOTED_${TREE})
        _arch_git(NOTE notes --ref=${REF} show ${TREE})
        string(APPEND TEXT "${NOTE}\n")
    endforeach()
    set(${OUT_VAR} "${TEXT}" PARENT_SCOPE)
endfunction()

# Puts LINES in the note of TREE. They replace the lines that match REPLACED.
function(_arch_write_note TREE LINES REPLACED)
    _arch_git(OLD notes --ref=${_ARCH_NOTES} show ${TREE})
    set(TEXT "")
    while(NOT "${OLD}" STREQUAL "")
        _arch_take_line(OLD LINE)
        if(NOT "${LINE}" STREQUAL "" AND NOT "${LINE}" MATCHES "${REPLACED}")
            string(APPEND TEXT "${LINE}\n")
        endif()
    endwhile()
    file(WRITE "${DIR}/new-note.txt" "${TEXT}${LINES}")
    _arch_git(IGNORED notes --ref=${_ARCH_NOTES} add --force
        --file=${DIR}/new-note.txt ${TREE})
    if(IGNORED_FAILED)
        message(NOTICE "The history couldn't be written. Try: git notes --ref=metrics add --file=${DIR}/new-note.txt ${TREE}")
    endif()
endfunction()

# In notes, spaces are between fields.
function(_arch_encode OUT_VAR TEXT)
    string(REPLACE "%" "%25" TEXT "${TEXT}")
    string(REPLACE " " "%20" TEXT "${TEXT}")
    set(${OUT_VAR} "${TEXT}" PARENT_SCOPE)
endfunction()

# Sets FIELD_<name> for each field of LINE, a line of a note, and KIND to
# subsystem, api, size, coverage, known or start.
macro(_arch_read_fields LINE)
    foreach(FIELD subsystem lines public-headers uses used-by api functions size longest
            complexity tools branches rule subject value)
        set(FIELD_${FIELD} "")
    endforeach()
    string(REGEX MATCH "^[a-z]*" KIND "${LINE}")
    string(REGEX MATCHALL "[a-z-]+=[^ ]*" FIELDS "${LINE}")
    foreach(FIELD IN LISTS FIELDS)
        string(REGEX MATCH "^([a-z-]+)=(.*)$" IGNORED "${FIELD}")
        set(FIELD_NAME "${CMAKE_MATCH_1}")
        string(REPLACE "%20" " " FIELD_VALUE "${CMAKE_MATCH_2}")
        string(REPLACE "%25" "%" FIELD_${FIELD_NAME} "${FIELD_VALUE}")
    endforeach()
endmacro()

# Sets TREES_VAR to the trees to compare HEADS with, which are commits: the
# nearest ones before them that have a note. After a merge, that is one on each
# side, so that what was there on either side isn't new. Empty if there are none.
function(_arch_find_baseline TREES_VAR)
    set(TREES)
    set(QUEUE)
    _arch_git(LOG log --max-count=1000 "--format=%H %T %P," ${ARGN})
    string(REGEX MATCHALL "[0-9a-f][0-9a-f ]*," LOG "${LOG}")
    foreach(LINE IN LISTS LOG)
        string(REGEX REPLACE "[ ,]+" ";" LINE "${LINE}")
        list(POP_FRONT LINE COMMIT TREE_OF)
        list(REMOVE_ITEM LINE "")
        set(TREE_${COMMIT} ${TREE_OF})
        set(PARENTS_${COMMIT} ${LINE})
    endforeach()
    foreach(HEAD IN LISTS ARGN)
        _arch_git(COMMIT rev-parse --verify --quiet "${HEAD}^{commit}")
        list(APPEND QUEUE ${COMMIT})
    endforeach()
    while(QUEUE)
        list(POP_FRONT QUEUE COMMIT)
        if(DEFINED VISITED_${COMMIT})
            continue()
        endif()
        set(VISITED_${COMMIT} TRUE)
        if(DEFINED NOTED_${TREE_${COMMIT}})
            list(APPEND TREES ${TREE_${COMMIT}})
        else()
            list(APPEND QUEUE ${PARENTS_${COMMIT}})
        endif()
    endwhile()
    list(REMOVE_DUPLICATES TREES)
    set(${TREES_VAR} "${TREES}" PARENT_SCOPE)
endfunction()

# Reads the notes of TREES: sets the KNOWN_... variables, BASE_SUBSYSTEMS,
# BASE_USES_<subsystem>, and BASE_API_<subsystem> to how many functions it offered.
# Also sets KNOWN_CODE, which sets the first ones again.
macro(_arch_read_baseline)
    set(BASE_SUBSYSTEMS)
    set(KNOWN_CODE "")
    foreach(TREE ${ARGN})
        _arch_read_note(NOTE ${TREE})
        while(NOT "${NOTE}" STREQUAL "")
            _arch_take_line(NOTE LINE)
            _arch_read_fields("${LINE}")
            if("${KIND}" STREQUAL "subsystem")
                list(APPEND BASE_SUBSYSTEMS "${FIELD_subsystem}")
                string(REPLACE "," ";" FIELD_uses "${FIELD_uses}")
                list(APPEND "BASE_USES_${FIELD_subsystem}" ${FIELD_uses})
            elseif("${KIND}" STREQUAL "api")
                # Another version may count them differently.
                if("${FIELD_tools}" STREQUAL "${API_TOOL}"
                   AND (NOT DEFINED "BASE_API_${FIELD_api}"
                        OR "${FIELD_functions}" GREATER "${BASE_API_${FIELD_api}}"))
                    set("BASE_API_${FIELD_api}" ${FIELD_functions})
                endif()
            elseif("${KIND}" STREQUAL "known")
                set(ABOUT "${FIELD_rule}|${FIELD_subject}")
                list(APPEND "KNOWN_${ABOUT}" "=${FIELD_value}")
                string(APPEND KNOWN_CODE
                    "list(APPEND [=====[KNOWN_${ABOUT}]=====] [=====[=${FIELD_value}]=====])\n")
            endif()
        endwhile()
    endforeach()
endmacro()

# Sets HEADS to the commits that the files on disk come from. That is two during a
# merge, and none before the first commit.
macro(_arch_find_heads)
    set(HEADS)
    foreach(HEAD HEAD MERGE_HEAD)
        _arch_git(COMMIT rev-parse --verify --quiet "${HEAD}^{commit}")
        list(APPEND HEADS ${COMMIT})
    endforeach()
endmacro()

# ---- Measuring ---------------------------------------------------------------

# Sets OUT_VAR to how many of the lines in the files after it aren't blank.
function(_arch_count_lines OUT_VAR)
    set(COUNT 0)
    foreach(FILE IN LISTS ARGN)
        if(EXISTS "${FILE}")
            file(READ "${FILE}" TEXT)
            string(REGEX REPLACE "[ \t\r]+" "" TEXT "${TEXT}")
            string(REGEX REPLACE "[^\n]+" "x" TEXT "${TEXT}")
            string(REPLACE "\n" "" TEXT "${TEXT}")
            string(LENGTH "${TEXT}" LENGTH)
            math(EXPR COUNT "${COUNT} + ${LENGTH}")
        endif()
    endforeach()
    set(${OUT_VAR} ${COUNT} PARENT_SCOPE)
endfunction()

# Sets OUT_VAR to the lines of a note for the files on disk. The arguments after
# it are the keys of the warnings that are known.
function(_arch_measure_files OUT_VAR)
    set(TEXT "")
    foreach(SUBSYSTEM IN LISTS SUBSYSTEMS)
        _arch_count_lines(LINES ${FILES_${SUBSYSTEM}})
        set(USES ${USES_${SUBSYSTEM}})
        list(SORT USES)
        list(JOIN USES "," USES)
        string(APPEND TEXT "subsystem=${SUBSYSTEM} lines=${LINES}"
            " public-headers=${PUBLIC_COUNT_${SUBSYSTEM}} uses=${USES}"
            " used-by=${USED_BY_COUNT_${SUBSYSTEM}} tools=${_ARCH_TOOLS}\n")
        if(DEFINED "API_FUNCTIONS_${SUBSYSTEM}")
            list(LENGTH "API_FUNCTIONS_${SUBSYSTEM}" COUNT)
            string(APPEND TEXT "api=${SUBSYSTEM} functions=${COUNT} tools=${API_TOOL}\n")
        endif()
        if(DEFINED "LONGEST_${SUBSYSTEM}")
            string(APPEND TEXT "size=${SUBSYSTEM} longest=${LONGEST_${SUBSYSTEM}}"
                " complexity=${COMPLEXITY_${SUBSYSTEM}} tools=clang-tidy-${CLANG_TIDY_VERSION}\n")
        endif()
    endforeach()
    foreach(KEY IN LISTS ARGN)
        string(REGEX MATCH "^([^|]*)[|]([^|]*)[|](.*)$" IGNORED "${KEY}")
        set(RULE "${CMAKE_MATCH_1}")
        _arch_encode(SUBJECT "${CMAKE_MATCH_2}")
        _arch_encode(VALUE "${CMAKE_MATCH_3}")
        string(APPEND TEXT "known rule=${RULE} subject=${SUBJECT} value=${VALUE}\n")
    endforeach()
    if("${TEXT}" STREQUAL "")
        # Git takes an empty note away, and then this wouldn't count as measured.
        set(TEXT "measured tools=${_ARCH_TOOLS}\n")
    endif()
    set(${OUT_VAR} "${TEXT}" PARENT_SCOPE)
endfunction()

# Removes the separate checkout of an earlier commit. The submodules in it are
# checkouts of the project's own ones.
function(_arch_remove_checkout CHECKOUT)
    _arch_git(TOP_LEVEL rev-parse --show-toplevel)
    if(EXISTS "${DIR}/earlier/submodules.txt")
        file(STRINGS "${DIR}/earlier/submodules.txt" SUBMODULES)
        list(REVERSE SUBMODULES)
        foreach(SUBMODULE IN LISTS SUBMODULES)
            _arch_git(IGNORED -C "${TOP_LEVEL}/${SUBMODULE}" worktree remove --force
                "${CHECKOUT}/${SUBMODULE}")
        endforeach()
        file(REMOVE "${DIR}/earlier/submodules.txt")
    endif()
    if(EXISTS "${CHECKOUT}")
        _arch_git(IGNORED worktree remove --force "${CHECKOUT}")
    endif()
endfunction()

# Checks out the submodules of the commit in CHECKOUT, from the project's own ones
# so that nothing is downloaded. INSIDE is the submodule to look in, with a / after
# it, or empty. Sets OUT_VAR to whether that worked.
function(_arch_check_out_submodules OUT_VAR CHECKOUT INSIDE)
    set(${OUT_VAR} TRUE PARENT_SCOPE)
    _arch_git(ENTRIES -C "${CHECKOUT}/${INSIDE}" ls-tree -r HEAD)
    string(REGEX MATCHALL "160000 commit [0-9a-f]+\t[^\n]+" ENTRIES "${ENTRIES}")
    foreach(ENTRY IN LISTS ENTRIES)
        string(REGEX MATCH "commit ([0-9a-f]+)\t(.*)$" IGNORED "${ENTRY}")
        set(COMMIT ${CMAKE_MATCH_1})
        set(SUBMODULE "${INSIDE}${CMAKE_MATCH_2}")
        if(NOT EXISTS "${TOP_LEVEL}/${SUBMODULE}/.git")
            # It isn't used, or the configuring will say so.
            continue()
        endif()
        _arch_git(ADDED -C "${TOP_LEVEL}/${SUBMODULE}" -c core.hooksPath=/dev/null
            worktree add --quiet --force --detach "${CHECKOUT}/${SUBMODULE}" ${COMMIT})
        if(ADDED_FAILED)
            set(${OUT_VAR} FALSE PARENT_SCOPE)
            return()
        endif()
        file(APPEND "${DIR}/earlier/submodules.txt" "${SUBMODULE}\n")
        _arch_check_out_submodules(IS_COMPLETE "${CHECKOUT}" "${SUBMODULE}/")
        if(NOT IS_COMPLETE)
            set(${OUT_VAR} FALSE PARENT_SCOPE)
            return()
        endif()
    endforeach()
endfunction()

# Writes what this build was configured with to FILE, for configuring the project
# in CHECKOUT in the same way. Dependencies that have been downloaded are used
# again.
function(_arch_write_cache FILE CHECKOUT)
    file(STRINGS "${BUILD_DIR}/CMakeCache.txt" ENTRIES
        REGEX "^[^#/:]+:(BOOL|STRING|PATH|FILEPATH|UNINITIALIZED)=")
    set(CODE "")
    foreach(ENTRY IN LISTS ENTRIES)
        string(REGEX MATCH "^([^:]+):([A-Z]+)=(.*)$" IGNORED "${ENTRY}")
        set(NAME "${CMAKE_MATCH_1}")
        set(TYPE "${CMAKE_MATCH_2}")
        set(VALUE "${CMAKE_MATCH_3}")
        if("${NAME}" STREQUAL "FETCHCONTENT_BASE_DIR")
            set(DEPENDENCIES_DIR "${VALUE}")
            continue()
        elseif("${NAME}" MATCHES "^FETCHCONTENT_SOURCE_DIR_(.*)$" AND "${VALUE}" STREQUAL "")
            string(TOLOWER "${CMAKE_MATCH_1}" DEPENDENCY)
            set(VALUE "${DEPENDENCIES_DIR}/${DEPENDENCY}-src")
            if(NOT IS_DIRECTORY "${VALUE}")
                continue()
            endif()
        elseif("${TYPE}" STREQUAL "UNINITIALIZED")
            set(TYPE STRING)
        endif()
        # Files of the project come from the earlier commit as well.
        string(FIND "${VALUE}" "${BUILD_DIR}" IN_BUILD)
        if(IN_BUILD EQUAL -1)
            string(REPLACE "${TOP_LEVEL}/" "${CHECKOUT}/" VALUE "${VALUE}")
        endif()
        string(APPEND CODE "set([=====[${NAME}]=====] [=====[${VALUE}]=====] CACHE ${TYPE} \"\")\n")
    endforeach()
    file(WRITE "${FILE}" "${CODE}")
endfunction()

# Builds COMMIT in a separate checkout, and sets OUT_VAR to the lines of its note,
# or to nothing if that isn't possible. The checkout stays for the next one, until
# _arch_remove_checkout().
function(_arch_measure_commit OUT_VAR COMMIT)
    set(${OUT_VAR} "" PARENT_SCOPE)
    set(WORK "${DIR}/earlier")
    set(CHECKOUT "${WORK}/source")
    set(LOG "${WORK}/log.txt")
    _arch_git(TOP_LEVEL rev-parse --show-toplevel)
    _arch_git(PREFIX rev-parse --show-prefix)
    _arch_remove_checkout("${CHECKOUT}")
    file(MAKE_DIRECTORY "${WORK}")
    _arch_git(IGNORED worktree prune)
    _arch_git(ADDED -c core.hooksPath=/dev/null worktree add --quiet --force --detach
        "${CHECKOUT}" ${COMMIT})
    if(ADDED_FAILED)
        return()
    endif()
    _arch_check_out_submodules(IS_COMPLETE "${CHECKOUT}" "")
    if(NOT IS_COMPLETE)
        return()
    endif()
    _arch_write_cache("${WORK}/cache.cmake" "${CHECKOUT}")

    # A make that runs this would have the other one report to it.
    foreach(NAME MAKEFLAGS MFLAGS MAKELEVEL)
        unset(ENV{${NAME}})
    endforeach()
    set(ENV{CMAKEITSO_MEASURING} 1)
    set(CORES "$ENV{CMAKEITSO_JOBS}")
    if(NOT "${CORES}" MATCHES "^[1-9][0-9]*$")
        cmake_host_system_information(RESULT CORES QUERY NUMBER_OF_LOGICAL_CORES)
    endif()
    file(REMOVE "${WORK}/build/architecture/note.txt")
    execute_process(
        COMMAND "${CMAKE_COMMAND}" -G "${GENERATOR}" -C "${WORK}/cache.cmake"
                -S "${CHECKOUT}/${PREFIX}" -B "${WORK}/build"
        RESULT_VARIABLE STATUS OUTPUT_FILE "${LOG}" ERROR_FILE "${LOG}")
    if("${STATUS}" STREQUAL "0")
        execute_process(
            COMMAND "${CMAKE_COMMAND}" --build "${WORK}/build"
                    --target check-architecture --parallel ${CORES}
            RESULT_VARIABLE STATUS OUTPUT_FILE "${LOG}" ERROR_FILE "${LOG}")
    endif()
    unset(ENV{CMAKEITSO_MEASURING})
    if("${STATUS}" STREQUAL "0" AND EXISTS "${WORK}/build/architecture/note.txt")
        file(READ "${WORK}/build/architecture/note.txt" TEXT)
        set(${OUT_VAR} "${TEXT}" PARENT_SCOPE)
    endif()
endfunction()

# Sets OUT_VAR to whether COMMIT has anything to check: subsystems, or this module
# with a policy or preset. A file of policies that nothing includes doesn't count.
function(_arch_has_policies OUT_VAR COMMIT)
    set(${OUT_VAR} TRUE PARENT_SCOPE)
    _arch_git(FOUND grep --quiet -E "^[[:space:]]*add_subsystem[[:space:]]*[(]" ${COMMIT}
        -- *CMakeLists.txt *.cmake)
    if(NOT FOUND_FAILED)
        return()
    endif()
    set(${OUT_VAR} FALSE PARENT_SCOPE)
    foreach(PATTERN "include[[:space:]]*[(]([^)]*/)?architecture([.]cmake)?\"?[[:space:]]*[)]"
                    "^[[:space:]]*arch_(preset|policy)[[:space:]]*[(]")
        _arch_git(FOUND grep --quiet -E "${PATTERN}" ${COMMIT} -- *CMakeLists.txt *.cmake)
        if(FOUND_FAILED)
            return()
        endif()
    endforeach()
    set(${OUT_VAR} TRUE PARENT_SCOPE)
endfunction()

# Measures the last commit, for a project that has no history to compare with, and
# starts the history with it. If some commits haven't been pushed, it is the last
# one that has, so that what they add counts as new. Adds to BASELINE if it works,
# and sets PROBLEM otherwise.
macro(_arch_start_history)
    _arch_git(BOUNDARY rev-list --boundary HEAD --not --remotes)
    _arch_git(EARLIER rev-parse HEAD)
    if("${BOUNDARY}" MATCHES "(^|\n)-([0-9a-f]+)")
        set(EARLIER ${CMAKE_MATCH_2})
    endif()
    _arch_has_policies(HAS_POLICIES ${EARLIER})
    if(NOT HAS_POLICIES)
        set(PROBLEM "no earlier commit has subsystems or architecture policies")
    else()
        _arch_git(EARLIER_NAME log -1 "--format=%h (%s)" ${EARLIER})
        message(NOTICE "There is no history yet, so this builds ${EARLIER_NAME} once to compare with it...")
        _arch_measure_commit(EARLIER_LINES ${EARLIER})
        _arch_remove_checkout("${DIR}/earlier/source")
        if("${EARLIER_LINES}" STREQUAL "")
            set(PROBLEM "${EARLIER_NAME} couldn't be built. See ${DIR}/earlier/log.txt")
            set(COMPARES_WITH_NOTHING TRUE)
        else()
            _arch_git(TREE rev-parse "${EARLIER}^{tree}")
            _arch_write_note(${TREE} "${EARLIER_LINES}" "${_ARCH_MEASURED}")
            set(BASELINE ${TREE})
            set(NOTED_${TREE} ${_ARCH_NOTES})
        endif()
    endif()
endmacro()

# ---- The whole project -------------------------------------------------------

# Adds a record to FOUND about a rule for the whole project, at PLACE.
function(_arch_find_change RULE SUBSYSTEM VALUE PLACE TEXT WHY)
    string(REGEX REPLACE ":[0-9]+$" "" FILE "${PLACE}")
    _arch_policy_in(POLICY "${RULE}_${SUBSYSTEM}" ${RULE} "${FILE}")
    if("${${POLICY}_LEVEL}" STREQUAL "OFF")
        return()
    endif()
    _arch_format(FINDING "${${POLICY}_LEVEL}" "${PLACE}" "${TEXT}" ${RULE}
        "${${POLICY}_WHY}" "${${POLICY}_INSTEAD}" "${WHY}" ${ARGN})
    _arch_record(RECORD "${${POLICY}_LEVEL}" ${RULE} "${SUBSYSTEM}" "${VALUE}" "${FINDING}"
        "${ACCEPTED_NAME}")
    set(FOUND "${FOUND}${RECORD}" PARENT_SCOPE)
endfunction()

# Compares the subsystems and what they use with the baseline.
macro(_arch_compare)
    foreach(SUBSYSTEM IN LISTS SUBSYSTEMS)
        if(NOT SUBSYSTEM IN_LIST BASE_SUBSYSTEMS)
            _arch_find_change(NEW_SUBSYSTEM ${SUBSYSTEM} "" "${PLACE_${SUBSYSTEM}}"
                "${SUBSYSTEM} is a new subsystem"
                "every part is one more thing to know about, and its boundary is hard to move later."
                "Put the code in a subsystem that already has this purpose."
                "Keep it, if it has a purpose of its own that fits in one sentence.")
            if(BASE_SUBSYSTEMS)
                continue()
            endif()
        endif()
        foreach(USED IN LISTS USES_${SUBSYSTEM})
            if(NOT USED IN_LIST BASE_USES_${SUBSYSTEM})
                _arch_find_change(NEW_DEPENDENCY ${SUBSYSTEM} "${USED}" "${PLACE_${SUBSYSTEM}}"
                    "${SUBSYSTEM} now depends on ${USED}, which it didn't before"
                    "each dependency is one more thing that can break ${SUBSYSTEM}, and it is easier to leave out now than to remove later."
                    "Get what it needs from something that ${SUBSYSTEM} already depends on."
                    "Have the caller pass it in."
                    "Keep it, if ${SUBSYSTEM} really should know about ${USED}.")
            endif()
        endforeach()
        list(LENGTH "API_FUNCTIONS_${SUBSYSTEM}" COUNT)
        if(DEFINED "BASE_API_${SUBSYSTEM}" AND COUNT GREATER "${BASE_API_${SUBSYSTEM}}")
            _arch_find_change(API_GROWTH ${SUBSYSTEM} ${COUNT} "${PLACE_${SUBSYSTEM}}"
                "${SUBSYSTEM} now offers ${COUNT} functions, up from ${BASE_API_${SUBSYSTEM}}"
                "what is offered once is hard to take back, as others come to rely on it."
                "Do it with the functions that ${SUBSYSTEM} already offers."
                "Take the new ones out of its headers, if only ${SUBSYSTEM} needs them."
                "Keep them, if its users can't do without.")
        endif()
    endforeach()
endmacro()

# Sets OUT_VAR to the lines of FILE_OF_NAMES that the project's sources mention, one on
# each line, apart from the files after it. Searching takes longer than all the rest of
# a build with nothing to do, so FILE_OF_NAMES.found keeps the answer until something
# changes. FILES_KEY is the caller's, and says when the files were changed.
function(_arch_find_mentions OUT_VAR FILE_OF_NAMES)
    set(SOURCES *.c *.cc *.cpp *.cxx *.h *.hh *.hpp *.hxx *.inl *.ipp *.tpp *.inc)
    if("${FILES_KEY}" STREQUAL "")
        _arch_git(PATHS -c core.quotePath=off ls-files --cached --others --exclude-standard
            -- ${SOURCES})
        string(REPLACE "\n" ";" PATHS "${PATHS}")
        set(TIMES "")
        foreach(FILE IN LISTS PATHS)
            file(TIMESTAMP "${SOURCE_DIR}/${FILE}" TIME "%s.%f")
            string(APPEND TIMES "${FILE} ${TIME}\n")
        endforeach()
        string(SHA256 FILES_KEY "${TIMES}")
        set(FILES_KEY "${FILES_KEY}" PARENT_SCOPE)
    endif()
    file(READ "${FILE_OF_NAMES}" NAMES)
    string(SHA256 KEY "${FILES_KEY}\n${ARGN}\n${NAMES}")
    set(FOUND "")
    if(EXISTS "${FILE_OF_NAMES}.found")
        file(READ "${FILE_OF_NAMES}.found" FOUND)
    endif()
    if(NOT "${FOUND}" MATCHES "^${KEY}\n")
        set(OTHERS ${SOURCES})
        foreach(FILE IN LISTS ARGN)
            cmake_path(RELATIVE_PATH FILE BASE_DIRECTORY "${SOURCE_DIR}")
            list(APPEND OTHERS ":(exclude,literal)${FILE}")
        endforeach()
        # -h leaves out the names of the files.
        _arch_git(FOUND grep --untracked --only-matching -h --no-line-number --no-column
            --no-color --word-regexp --fixed-strings -f "${FILE_OF_NAMES}" -- ${OTHERS})
        if(NOT "${FOUND_STATUS}" MATCHES "^[01]$")
            # It is 1 if there are none. Otherwise nobody knows, so nobody is blamed.
            set(FOUND "${NAMES}")
        endif()
        string(REPLACE "\n" ";" FOUND "${FOUND}")
        list(REMOVE_DUPLICATES FOUND)
        list(JOIN FOUND "\n" FOUND)
        set(FOUND "${KEY}\n${FOUND}\n")
        file(WRITE "${FILE_OF_NAMES}.found" "${FOUND}")
    endif()
    set(${OUT_VAR} "${FOUND}" PARENT_SCOPE)
endfunction()

# Adds a finding for each public function or type that the project's other files never
# mention. A mention in a comment is enough, so this misses some but blames none.
macro(_arch_find_unused_api)
    set(FILES_KEY "")
    foreach(SUBSYSTEM IN LISTS SUBSYSTEMS)
        if("${UNUSED_API_${SUBSYSTEM}_LEVEL}" MATCHES "^(OFF)?$"
           OR "${API_FUNCTIONS_${SUBSYSTEM}}${API_TYPES_${SUBSYSTEM}}" STREQUAL "")
            continue()
        endif()
        set(OFFERED ${API_FUNCTIONS_${SUBSYSTEM}} ${API_TYPES_${SUBSYSTEM}})
        set(PATTERNS ${OFFERED})
        list(TRANSFORM PATTERNS REPLACE "[|].*$" "")
        list(REMOVE_DUPLICATES PATTERNS)
        list(JOIN PATTERNS "\n" PATTERNS)
        file(WRITE "${API_DIR}/${SUBSYSTEM}.names" "${PATTERNS}\n")
        _arch_find_mentions(MENTIONED "${API_DIR}/${SUBSYSTEM}.names" ${FILES_${SUBSYSTEM}})
        set(HEADERS_TEXT "")
        foreach(FILE IN LISTS HEADERS_${SUBSYSTEM})
            file(READ "${FILE}" TEXT)
            string(APPEND HEADERS_TEXT " ${TEXT} ")
        endforeach()
        foreach(ITEM IN LISTS OFFERED)
            string(REGEX MATCH "^([^|]*)[|]([^|]*)[|](.*)$" IGNORED "${ITEM}")
            set(ITEM_NAME "${CMAKE_MATCH_1}")
            set(ITEM_FILE "${CMAKE_MATCH_2}")
            set(ITEM_LINE "${CMAKE_MATCH_3}")
            string(FIND "${MENTIONED}" "\n${ITEM_NAME}\n" AT)
            if(NOT AT EQUAL -1)
                continue()
            endif()
            if(ITEM IN_LIST API_TYPES_${SUBSYSTEM})
                # A type that others get from one of the functions needs no name.
                string(REGEX MATCHALL "[^A-Za-z0-9_]${ITEM_NAME}[^A-Za-z0-9_]" ITEM_USES
                    "${HEADERS_TEXT}")
                list(LENGTH ITEM_USES COUNT)
                if(COUNT GREATER 1)
                    continue()
                endif()
            endif()
            cmake_path(RELATIVE_PATH ITEM_FILE BASE_DIRECTORY "${SOURCE_DIR}")
            _arch_find_change(UNUSED_API ${SUBSYSTEM} "${ITEM_NAME}" "${ITEM_FILE}:${ITEM_LINE}"
                "nothing in the project uses ${ITEM_NAME} outside ${SUBSYSTEM}"
                "what is offered can't be changed freely, and is one more thing to read."
                "Take it out of the public and shared headers, if only its own subsystem needs it."
                "Remove it, if nothing does."
                "Keep it, if users of the project do.")
        endforeach()
    endforeach()
endmacro()

# Adds a finding for each function that only one file, class or subsystem calls, if it
# should be there. architectureFunctions.cmake has written FEW_CALLERS, which describes
# them. It only sees calls from subsystems, so these are left out if the project
# mentions them anywhere else. That leaves out too many, but blames none.
macro(_arch_find_few_callers)
    set(FEW_CALLERS)
    include("${DIR}/callers.cmake" OPTIONAL)
    set(CANDIDATES)
    set(NAMES "")
    foreach(ITEM IN LISTS FEW_CALLERS)
        string(REGEX MATCH "^([^|]*)[|]([^|]*)[|]([^|]*)[|]([^|]*)[|]" IGNORED "${ITEM}")
        set(ITEM_RULE "${CMAKE_MATCH_1}")
        set(ITEM_SUBSYSTEM "${CMAKE_MATCH_2}")
        set(ITEM_FILE "${CMAKE_MATCH_4}")
        string(REGEX REPLACE "^.*::" "" ITEM_NAME "${CMAKE_MATCH_3}")
        _arch_policy_in(ITEM_POLICY "${ITEM_RULE}_${ITEM_SUBSYSTEM}" "${ITEM_RULE}" "${ITEM_FILE}")
        set(ITEM_LEVEL "${${ITEM_POLICY}_LEVEL}")
        if(NOT "${ITEM_LEVEL}" MATCHES "^(OFF)?$")
            list(APPEND CANDIDATES "${ITEM}")
            string(APPEND NAMES "${ITEM_NAME}\n")
        endif()
    endforeach()
    if(CANDIDATES)
        file(WRITE "${DIR}/callers.names" "${NAMES}")
        _arch_git(MENTIONS grep --untracked --only-matching --no-line-number --no-column
            --no-color --word-regexp --fixed-strings -f "${DIR}/callers.names" --
            *.c *.cc *.cpp *.cxx *.h *.hh *.hpp *.hxx *.inl *.ipp *.tpp *.inc)
        string(REPLACE "\n" ";" MENTIONS "${MENTIONS}")
        list(REMOVE_DUPLICATES MENTIONS)
        foreach(MENTION IN LISTS MENTIONS)
            if("${MENTION}" MATCHES "^(.*):([^:]+)$")
                list(APPEND "MENTIONED_IN_${CMAKE_MATCH_2}" "${SOURCE_DIR}/${CMAKE_MATCH_1}")
            endif()
        endforeach()
    endif()
    foreach(ITEM IN LISTS CANDIDATES)
        string(REPLACE "|" ";" ITEM "${ITEM}")
        list(GET ITEM 0 RULE)
        list(GET ITEM 1 SUBSYSTEM)
        list(GET ITEM 2 ITEM_FUNCTION)
        list(GET ITEM 3 ITEM_FILE)
        list(GET ITEM 4 ITEM_LINE)
        list(GET ITEM 5 WHO)
        list(GET ITEM 6 PATHS)
        string(REPLACE "," ";" PATHS "${PATHS}")
        string(REGEX REPLACE "^.*::" "" ITEM_NAME "${ITEM_FUNCTION}")
        set(OTHERS ${MENTIONED_IN_${ITEM_NAME}})
        list(REMOVE_ITEM OTHERS ${PATHS})
        cmake_path(RELATIVE_PATH ITEM_FILE BASE_DIRECTORY "${SOURCE_DIR}")
        set(ITEM_PLACE "${ITEM_FILE}:${ITEM_LINE}")
        if("${RULE}" STREQUAL "BELONGS_ELSEWHERE")
            _arch_find_change(${RULE} ${SUBSYSTEM} "${ITEM_FUNCTION}" "${ITEM_PLACE}"
                "of all the subsystems, only ${WHO} calls ${ITEM_FUNCTION}, not even ${SUBSYSTEM} itself"
                "it could be a part of ${WHO} that ended up here, and then changing one means changing both."
                "Move it to ${WHO}, if it is about what that does."
                "Keep it, if it needs what ${SUBSYSTEM} knows and nobody else should.")
        elseif(NOT "${OTHERS}" STREQUAL "")
            continue()
        elseif("${RULE}" STREQUAL "COULD_BE_PRIVATE")
            _arch_find_change(${RULE} ${SUBSYSTEM} "${ITEM_FUNCTION}" "${ITEM_PLACE}"
                "other files can call ${ITEM_FUNCTION}, but only its own does"
                "whoever changes it has to look for calls everywhere, and its name can clash with another."
                "Make it static, or put it in a namespace without a name, and take it out of the header."
                "Have the others use it, if they do the same thing in their own way.")
        else()
            _arch_find_change(${RULE} ${SUBSYSTEM} "${ITEM_FUNCTION}" "${ITEM_PLACE}"
                "only ${WHO} calls ${ITEM_FUNCTION}, but any file can"
                "it is a part of ${WHO} that looks as if it was for everyone."
                "Hide it in the source file of ${WHO}, if it only needs its parameters."
                "Make it a private method, if it works on what ${WHO} has."
                "Keep it, if it makes sense without ${WHO} and others will need it.")
        endif()
    endforeach()
endmacro()

# Adds a finding for each line of the accepted warnings that covers nothing.
macro(_arch_find_unused_lines)
    foreach(NUMBER RANGE 1 ${ACCEPTED_COUNT})
        if(ACCEPTED_COUNT EQUAL 0)
            break()
        endif()
        set(IS_USED FALSE)
        foreach(VALUE IN LISTS "CURRENT_${ACCEPTED_${NUMBER}_ABOUT}")
            string(SUBSTRING "${VALUE}" 1 -1 VALUE)
            _arch_covers(IS_COVERED "${VALUE}" "=${ACCEPTED_${NUMBER}_VALUE}")
            if(IS_COVERED)
                set(IS_USED TRUE)
            endif()
        endforeach()
        if(NOT IS_USED)
            _arch_format(FINDING WARN "${ACCEPTED_NAME}:${ACCEPTED_${NUMBER}_LINE}"
                "this line no longer covers anything" accepted "" ""
                "it would hide the same problem if that came back."
                "Remove it, or correct it if its warning has changed.")
            string(APPEND FOUND "${_ARCH_SEPARATOR}WARNaccepted|${ACCEPTED_NAME}|"
                "${ACCEPTED_${NUMBER}_LINE}\n${FINDING}")
        endif()
    endforeach()
endmacro()

# Sets OUT_VAR to whether any file of the subsystems after MADE has changed since the
# file MADE was made. Headers that nobody lists are looked for next to the others.
function(_arch_has_changed OUT_VAR MADE)
    set(FILES)
    foreach(SUBSYSTEM IN LISTS ARGN)
        list(APPEND FILES ${FILES_${SUBSYSTEM}})
    endforeach()
    set(DIRS ${FILES})
    list(TRANSFORM DIRS REPLACE "/[^/]*$" "")
    list(REMOVE_DUPLICATES DIRS)
    foreach(HEADER_DIR IN LISTS DIRS)
        file(GLOB HEADERS "${HEADER_DIR}/*.h" "${HEADER_DIR}/*.hh" "${HEADER_DIR}/*.hpp"
            "${HEADER_DIR}/*.hxx" "${HEADER_DIR}/*.inl" "${HEADER_DIR}/*.inc")
        list(APPEND FILES ${HEADERS})
    endforeach()
    set(${OUT_VAR} FALSE PARENT_SCOPE)
    foreach(FILE IN LISTS FILES)
        if(EXISTS "${FILE}" AND "${FILE}" IS_NEWER_THAN "${MADE}")
            set(${OUT_VAR} TRUE PARENT_SCOPE)
            return()
        endif()
    endforeach()
endfunction()

# For a build that has stopped: takes the findings from TEXT_VAR, the contents of FILE,
# that may no longer be true. Those about one file are, if that is still the same. Adds
# to OUTDATED what hasn't been checked again.
function(_arch_leave_out_old TEXT_VAR FILE)
    cmake_path(RELATIVE_PATH FILE BASE_DIRECTORY "${DIR}/findings" OUTPUT_VARIABLE NAME)
    if("${NAME}" STREQUAL "configure.txt")
        return()
    endif()
    set(WHAT "")
    set(ABOUT ${OWNERS})
    if("${NAME}" STREQUAL "symbols.txt")
        set(WHAT "who uses what")
    elseif("${NAME}" STREQUAL "functions.txt")
        set(WHAT "the size of functions and types")
    elseif("${NAME}" STREQUAL "files.txt")
        set(WHAT "names, places and copies")
    elseif("${NAME}" MATCHES "^api/(.*)[.]txt$")
        set(WHAT "what the headers offer")
        set(ABOUT "${CMAKE_MATCH_1}")
    elseif("${NAME}" MATCHES "^alone/")
        set(WHAT "what links on its own")
    elseif("${NAME}" MATCHES "^scripts/")
        set(WHAT "the project's own checks")
    endif()
    if(NOT "${WHAT}" STREQUAL "")
        _arch_has_changed(HAS_CHANGED "${FILE}" ${ABOUT})
        if(NOT HAS_CHANGED)
            return()
        endif()
        if(NOT WHAT IN_LIST OUTDATED)
            list(APPEND OUTDATED "${WHAT}")
            set(OUTDATED "${OUTDATED}" PARENT_SCOPE)
        endif()
        if("${NAME}" MATCHES "^api/")
            set("API_FUNCTIONS_${ABOUT}" "" PARENT_SCOPE)
            set("API_TYPES_${ABOUT}" "" PARENT_SCOPE)
        endif()
    endif()
    set(KEPT "")
    if("${WHAT}" MATCHES "^(the size of functions and types)?$")
        set(TEXT "${${TEXT_VAR}}")
        while(NOT "${TEXT}" STREQUAL "")
            _arch_take_finding(TEXT LEVEL KEY FINDING)
            string(REGEX MATCH "^([^\n]*):[0-9]+: " IGNORED "${FINDING}")
            set(PLACE "${SOURCE_DIR}/${CMAKE_MATCH_1}")
            if(EXISTS "${PLACE}" AND NOT "${PLACE}" IS_NEWER_THAN "${FILE}")
                string(APPEND KEPT "${_ARCH_SEPARATOR}${LEVEL}${KEY}\n${FINDING}")
            endif()
        endwhile()
    endif()
    set(${TEXT_VAR} "${KEPT}" PARENT_SCOPE)
endfunction()

# Sets OUT_VAR to whether the finding with this LEVEL and KEY is an error that can be left
# for later: a limit that code from before the history exceeds. Nothing else can be, as
# the others stop the compiler.
function(_arch_is_old_error OUT_VAR LEVEL KEY)
    set(IS_OLD FALSE)
    if("${LEVEL}" STREQUAL "FAIL"
       AND "${KEY}" MATCHES "^(max-[^|]*[|][^|]*)[|]([0-9]+)$")
        _arch_covers(IS_OLD "${CMAKE_MATCH_2}" "${KNOWN_${CMAKE_MATCH_1}}")
        # All of them are, for an earlier commit or with --start.
        if(DEFINED ENV{CMAKEITSO_MEASURING} OR DEFINED ENV{ARCHITECTURE_STARTING})
            set(IS_OLD TRUE)
        endif()
    endif()
    set(${OUT_VAR} "${IS_OLD}" PARENT_SCOPE)
endfunction()

# Sets OUT_VAR to the errors in RECORDS that stop the build. HINT_VAR says how to leave
# those for later that can be.
function(_arch_find_errors OUT_VAR HINT_VAR RECORDS)
    set(ERRORS "")
    set(HINT "")
    set(HAS_HISTORY FALSE)
    set(HAS_READ FALSE)
    while(NOT "${RECORDS}" STREQUAL "")
        _arch_take_finding(RECORDS LEVEL KEY FINDING)
        if(NOT "${LEVEL}" STREQUAL "FAIL")
            continue()
        endif()
        if("${KEY}" MATCHES "^max-" AND NOT HAS_READ)
            set(HAS_READ TRUE)
            _arch_find_notes()
            _arch_find_heads()
            if(HEADS)
                _arch_find_baseline(BASELINE ${HEADS})
                _arch_read_baseline(${BASELINE})
            endif()
            if(HEADS AND NOT BASELINE)
                set(HINT "To leave the limits that older code exceeds for later, run once: check architecture --start")
            endif()
        endif()
        _arch_is_old_error(IS_OLD "${LEVEL}" "${KEY}")
        if(NOT IS_OLD)
            string(APPEND ERRORS "${FINDING}")
        endif()
    endwhile()
    set(${OUT_VAR} "${ERRORS}" PARENT_SCOPE)
    set(${HINT_VAR} "${HINT}" PARENT_SCOPE)
endfunction()

# Collects the findings, and sets ERRORS, WARNINGS and NOTES to the ones to show,
# <level>_COUNT and <state>_COUNT, OPEN_KEYS and KNOWN_KEYS. OLD_COUNT is how many of the
# OPEN_KEYS are errors, which only happens with --start. IS_COMPLETE is whether
# everything has been built, so that nothing is missing. If not, OUTDATED is what hasn't
# been checked again.
macro(_arch_collect IS_COMPLETE)
    set(FOUND "${ACCEPTED_ERRORS}")
    file(GLOB_RECURSE FILES "${DIR}/findings/*.txt")
    if("${IS_INCOMPLETE}" STREQUAL "configure")
        # Everything else is from before the change that stops it.
        set(FILES "${DIR}/findings/configure.txt")
    endif()
    set(OUTDATED)
    list(SORT FILES)
    foreach(FILE IN LISTS FILES)
        file(READ "${FILE}" TEXT)
        if(NOT ${IS_COMPLETE})
            _arch_leave_out_old(TEXT "${FILE}")
        endif()
        string(APPEND FOUND "${TEXT}")
    endforeach()
    if(NOT "${IS_INCOMPLETE}" STREQUAL "configure")
        if(BASELINE OR COMPARES_WITH_NOTHING)
            _arch_compare()
        endif()
        _arch_find_unused_api()
    endif()
    # What was measured before can be about code that has changed.
    if(${IS_COMPLETE} AND NOT "${CLANG_TIDY_VERSION}" STREQUAL "")
        _arch_find_few_callers()
    endif()
    foreach(SUBSYSTEM IN LISTS SUBSYSTEMS)
        # A reason for a dependency stays as long as the dependency does, and one for a
        # number of functions covers fewer too.
        list(APPEND "CURRENT_new-subsystem|${SUBSYSTEM}" "=")
        list(LENGTH "API_FUNCTIONS_${SUBSYSTEM}" COUNT)
        list(APPEND "CURRENT_api-growth|${SUBSYSTEM}" "=${COUNT}")
        foreach(USED IN LISTS USES_${SUBSYSTEM})
            list(APPEND "CURRENT_new-dependency|${SUBSYSTEM}" "=${USED}")
        endforeach()
    endforeach()

    set(ERRORS "")
    set(WARNINGS "")
    set(ALL "")
    set(OPEN_KEYS)
    set(KNOWN_KEYS)
    foreach(COUNTED FAIL WARN INFO accepted known OLD)
        set(${COUNTED}_COUNT 0)
    endforeach()
    set(HAS_LOOKED_FOR_UNUSED FALSE)
    while(TRUE)
        if("${FOUND}" STREQUAL "")
            if(HAS_LOOKED_FOR_UNUSED OR NOT ${IS_COMPLETE})
                break()
            endif()
            set(HAS_LOOKED_FOR_UNUSED TRUE)
            _arch_find_unused_lines()
            continue()
        endif()
        _arch_take_finding(FOUND LEVEL KEY FINDING)
        string(MD5 HASH "${KEY}${FINDING}")
        if(DEFINED SEEN_${HASH})
            continue()
        endif()
        set(SEEN_${HASH} TRUE)
        string(REGEX MATCH "^([^|]*[|][^|]*)[|](.*)$" IGNORED "${KEY}")
        list(APPEND "CURRENT_${CMAKE_MATCH_1}" "=${CMAKE_MATCH_2}")
        set(STATE open)
        if("${LEVEL}" STREQUAL "WARN")
            _arch_find_state(STATE "${KEY}")
        endif()
        _arch_is_old_error(IS_OLD "${LEVEL}" "${KEY}")
        if(IS_OLD AND (DEFINED ENV{CMAKEITSO_MEASURING} OR DEFINED ENV{ARCHITECTURE_STARTING}))
            # It is about to become known.
            math(EXPR OLD_COUNT "${OLD_COUNT} + 1")
            list(APPEND OPEN_KEYS "${KEY}")
            continue()
        elseif(IS_OLD)
            set(STATE known)
        endif()
        if("${STATE}" STREQUAL "open")
            string(APPEND ALL "${FINDING}")
            math(EXPR ${LEVEL}_COUNT "${${LEVEL}_COUNT} + 1")
            if("${LEVEL}" STREQUAL "FAIL")
                string(APPEND ERRORS "${FINDING}")
            elseif("${LEVEL}" STREQUAL "WARN")
                string(APPEND WARNINGS "${FINDING}")
                list(APPEND OPEN_KEYS "${KEY}")
            endif()
        else()
            math(EXPR ${STATE}_COUNT "${${STATE}_COUNT} + 1")
            string(REGEX REPLACE "    To keep it, .*$" "    (${STATE})\n" FINDING "${FINDING}")
            string(APPEND ALL "${FINDING}")
            if("${STATE}" STREQUAL "known")
                list(APPEND KNOWN_KEYS "${KEY}")
            endif()
        endif()
    endwhile()
    list(REMOVE_DUPLICATES OPEN_KEYS)
    list(REMOVE_DUPLICATES KNOWN_KEYS)
    file(WRITE "${DIR}/report.txt" "${ALL}")
endmacro()

# Reads the settings, what the headers offer, the accepted warnings and the history.
macro(_arch_read_project)
    include("${SETTINGS}")
    set(API_TOOL "ctags-${CTAGS_VERSION}")
    # Nothing needs these while configuring, and CMake would configure again each time
    # that the build writes them.
    if(NOT "${CMAKE_SCRIPT_MODE_FILE}" STREQUAL "")
        if(NOT "${CTAGS_VERSION}" STREQUAL "")
            foreach(SUBSYSTEM IN LISTS SUBSYSTEMS)
                include("${API_DIR}/${SUBSYSTEM}.cmake" OPTIONAL)
            endforeach()
        endif()
        if(NOT "${CLANG_TIDY_VERSION}" STREQUAL "")
            include("${DIR}/functions.cmake" OPTIONAL)
        endif()
    endif()
    _arch_read_accepted("${ACCEPTED_FILE}" "${ACCEPTED_NAME}")
    set(BASELINE)
    set(COMPARES_WITH_NOTHING FALSE)
    if(NOT DEFINED ENV{CMAKEITSO_MEASURING})
        _arch_find_notes()
        _arch_find_heads()
        if(HEADS)
            _arch_find_baseline(BASELINE ${HEADS})
        endif()
    endif()
endmacro()

# Writes the warnings that are known, for compiling with warnings as errors.
macro(_arch_write_known)
    set(OLD_CODE "")
    if(EXISTS "${DIR}/known.cmake")
        file(READ "${DIR}/known.cmake" OLD_CODE)
    endif()
    if(NOT "${OLD_CODE}" STREQUAL "${KNOWN_CODE}")
        file(WRITE "${DIR}/known.cmake" "${KNOWN_CODE}")
    endif()
endmacro()

# Sets TOTALS to a line with how many findings there are.
macro(_arch_add_up)
    set(TOTALS "Architecture warnings: ${WARN_COUNT}, notes: ${INFO_COUNT}")
    if(FAIL_COUNT GREATER 0)
        set(TOTALS "Architecture errors: ${FAIL_COUNT}, warnings: ${WARN_COUNT}, notes: ${INFO_COUNT}")
    endif()
    if(accepted_COUNT GREATER 0)
        string(APPEND TOTALS ", accepted: ${accepted_COUNT}")
    endif()
    if(known_COUNT GREATER 0)
        string(APPEND TOTALS ", older than the history: ${known_COUNT}")
    endif()
    if(NOT "${ALL}" STREQUAL "")
        string(APPEND TOTALS ". All of them: ${DIR}/report.txt")
    endif()
endmacro()

# Prints the warnings that the build found, and how many of the others there are.
macro(summary)
    _arch_read_project()
    _arch_read_baseline(${BASELINE})
    _arch_write_known()
    _arch_collect(TRUE)
    set(SHOWN "")
    set(SHOWN_COUNT 0)
    while(NOT "${WARNINGS}" STREQUAL "" AND SHOWN_COUNT LESS 20)
        string(REGEX MATCH "^[^\n]*\n(    [^\n]*\n)*" FINDING "${WARNINGS}")
        string(LENGTH "${FINDING}" LENGTH)
        if(LENGTH EQUAL 0)
            break()
        endif()
        string(SUBSTRING "${WARNINGS}" ${LENGTH} -1 WARNINGS)
        string(APPEND SHOWN "${FINDING}")
        math(EXPR SHOWN_COUNT "${SHOWN_COUNT} + 1")
    endwhile()
    if(WARN_COUNT GREATER SHOWN_COUNT)
        math(EXPR MORE "${WARN_COUNT} - ${SHOWN_COUNT}")
        string(APPEND SHOWN "... and ${MORE} more\n")
    endif()
    _arch_explain_once(SHOWN "${SHOWN}${ERRORS}")
    _arch_add_up()
    if(NOT "${SHOWN}" STREQUAL "" OR INFO_COUNT GREATER 0)
        message(NOTICE "${SHOWN}${TOTALS}")
    endif()
    if(WARN_COUNT GREATER 0)
        _arch_close()
    endif()
    if(FAIL_COUNT GREATER 0 OR (WARNINGS_AS_ERRORS AND WARN_COUNT GREATER 0))
        fail()
    endif()
endmacro()

# Writes result.txt for the check script: <errors> <warnings> <how much couldn't be
# checked because of them> <the name of ACCEPTED_FILE>, and then the findings. Writes
# note.txt if there is nothing to fix. If something has stopped, IS_INCOMPLETE says what:
# findings, the build because of something else, or already to configure it.
macro(check)
    _arch_read_project()
    file(REMOVE "${DIR}/note.txt")
    set(PROBLEM "")
    if(HEADS AND NOT BASELINE AND NOT IS_INCOMPLETE MATCHES "^(build|configure)$")
        _arch_start_history()
    endif()
    _arch_read_baseline(${BASELINE})
    _arch_write_known()
    set(IS_WHOLE TRUE)
    if(IS_INCOMPLETE)
        set(IS_WHOLE FALSE)
    endif()
    _arch_collect(${IS_WHOLE})
    _arch_add_up()
    if("${IS_INCOMPLETE}" STREQUAL "configure")
        string(APPEND TOTALS "\nNothing else was checked, as configuring stopped")
    elseif(OUTDATED)
        list(JOIN OUTDATED ", " TEXT)
        string(APPEND TOTALS "\nNot checked again, as the build stopped: ${TEXT}")
    endif()

    if(DEFINED ENV{CMAKEITSO_MEASURING})
        # Everything that an earlier commit has is known.
        _arch_measure_files(LINES ${OPEN_KEYS})
        file(WRITE "${DIR}/note.txt" "${LINES}")
        return()
    endif()
    if(NOT "${PROBLEM}" STREQUAL "" AND (WARN_COUNT GREATER 0 OR FAIL_COUNT GREATER 0))
        string(APPEND TOTALS "\nNothing to compare with: ${PROBLEM}. To only be told about new and worse things from now on, look at each of these first, then run: check architecture --start")
        if(FAIL_COUNT GREATER 0)
            string(APPEND TOTALS ". That can only leave errors about limits for later")
        endif()
    endif()
    if(FAIL_COUNT EQUAL 0 AND WARN_COUNT EQUAL 0 AND NOT IS_INCOMPLETE)
        _arch_measure_files(LINES ${KNOWN_KEYS})
        file(WRITE "${DIR}/note.txt" "${LINES}")
    endif()
    if(OTHER_LIBRARIES)
        list(JOIN OTHER_LIBRARIES ", " TEXT)
        string(APPEND TOTALS "\nBoundaries aren't checked for these libraries, as they aren't subsystems: ${TEXT}")
    endif()
    list(LENGTH OUTDATED UNCHECKED_COUNT)
    if(IS_INCOMPLETE AND NOT EXISTS "${DIR}/findings/symbols.txt")
        # What it needs has never been built.
        math(EXPR UNCHECKED_COUNT "${UNCHECKED_COUNT} + 1")
    endif()
    file(WRITE "${DIR}/totals.txt" "${TOTALS}\n")
    file(WRITE "${DIR}/result.txt"
        "${FAIL_COUNT} ${WARN_COUNT} ${UNCHECKED_COUNT} ${ACCEPTED_NAME}\n${WARNINGS}${ERRORS}")
    if(DEFINED ENV{ARCHITECTURE_QUIET})
        return()
    endif()
    _arch_explain_once(SHOWN "${WARNINGS}${ERRORS}")
    message(NOTICE "${SHOWN}${TOTALS}")
    if(WARN_COUNT GREATER 0)
        _arch_close()
    endif()
    if(FAIL_COUNT GREATER 0 OR WARN_COUNT GREATER 0)
        fail()
    endif()
endmacro()

# Starts the history with the warnings that there are now, in the note of the last
# commit.
macro(start)
    _arch_read_project()
    if(NOT HEADS)
        message(NOTICE "There is no commit yet to start the history with")
        fail()
    elseif(BASELINE)
        message(NOTICE "There already is a history. Fix the warnings, or accept them in ${ACCEPTED_NAME}.")
        fail()
    endif()
    _arch_collect(TRUE)
    if(FAIL_COUNT GREATER 0)
        message(NOTICE "${ERRORS}Only errors about limits can be left for later. Fix these, or change the policy.")
        fail()
    endif()
    _arch_measure_files(LINES ${OPEN_KEYS})
    _arch_git(TREE rev-parse "HEAD^{tree}")
    _arch_write_note(${TREE} "${LINES}start\n" "${_ARCH_MEASURED}")
    message(NOTICE "Started the history. Now known, and only reported again if they get worse: ${OLD_COUNT} errors, ${WARN_COUNT} warnings")
endmacro()

# ---- The project's own checks ------------------------------------------------

# Runs the command after -- for the check called NAME, and keeps what it finds.
# Prints the errors, and only makes STAMP if there are none.
function(run_script)
    include("${SETTINGS}")
    set(CODE "")
    set(IN_COMMAND FALSE)
    math(EXPR LAST_ARGUMENT "${CMAKE_ARGC} - 1")
    foreach(INDEX RANGE ${LAST_ARGUMENT})
        if(IN_COMMAND)
            string(APPEND CODE " [=====[${CMAKE_ARGV${INDEX}}]=====]")
        elseif("${CMAKE_ARGV${INDEX}}" STREQUAL "--")
            set(IN_COMMAND TRUE)
        endif()
    endforeach()
    cmake_language(EVAL CODE "execute_process(COMMAND ${CODE}
        WORKING_DIRECTORY [=====[${SOURCE_DIR}]=====]
        RESULT_VARIABLE STATUS OUTPUT_VARIABLE OUTPUT ERROR_VARIABLE OUTPUT)")

    set(RECORDS "")
    set(ERRORS "")
    set(FINDING "")
    set(TEXT "${OUTPUT}")
    # The empty line at the end finishes the last finding.
    string(APPEND TEXT "\n\n")
    while(NOT "${TEXT}" STREQUAL "")
        _arch_take_line(TEXT LINE)
        if("${LINE}" MATCHES "^[ \t]+[^ \t]" AND NOT "${FINDING}" STREQUAL "")
            string(APPEND FINDING "    ${LINE}\n")
            continue()
        endif()
        if(NOT "${FINDING}" STREQUAL "")
            _arch_record(RECORD ${LEVEL} "${RULE}" "${PLACE}" "${ABOUT}" "${FINDING}"
                "${ACCEPTED_NAME}")
            string(APPEND RECORDS "${RECORD}")
            if("${LEVEL}" STREQUAL "FAIL")
                string(APPEND ERRORS "${FINDING}")
            endif()
            set(FINDING "")
        endif()
        if("${LINE}" MATCHES "^([^:]+):([0-9]+): (error|warning|note): (.*) \\[([^][ ]+)\\]$")
            set(PLACE "${CMAKE_MATCH_1}")
            set(LEVEL_error FAIL)
            set(LEVEL_warning WARN)
            set(LEVEL_note INFO)
            set(LEVEL ${LEVEL_${CMAKE_MATCH_3}})
            set(ABOUT "${CMAKE_MATCH_4}")
            set(RULE "${CMAKE_MATCH_5}")
            set(FINDING "${LINE}\n")
        endif()
    endwhile()
    if(NOT "${STATUS}" STREQUAL "0" AND "${RECORDS}" STREQUAL "")
        set(ERRORS "The check ${NAME} failed (${STATUS}):\n${OUTPUT}")
        _arch_record(RECORDS FAIL script "${NAME}" "" "${ERRORS}" "")
    endif()
    file(WRITE "${DIR}/findings/scripts/${NAME}.txt" "${RECORDS}")
    if(NOT "${ERRORS}" STREQUAL "")
        _arch_print_errors("${ERRORS}")
        file(REMOVE "${STAMP}")
        fail()
    endif()
    file(WRITE "${STAMP}" "")
endfunction()

# ---- The history -------------------------------------------------------------

# Adds the coverage in REPORT, a JSON summary from gcovr, to the note of the last
# commit, if that is what has been tested.
function(add_coverage)
    if(NOT EXISTS "${SETTINGS}")
        return()
    endif()
    include("${SETTINGS}")
    _arch_git(TREE rev-parse --verify --quiet "HEAD^{tree}")
    _arch_find_changes(CHANGED)
    if("${TREE}" STREQUAL "" OR NOT "${CHANGED}" STREQUAL "")
        message(NOTICE "The coverage isn't added to the history, as the files on disk differ from the last commit")
        return()
    endif()
    file(READ "${REPORT}" JSON)
    string(JSON LINES GET "${JSON}" line_percent)
    string(JSON BRANCHES ERROR_VARIABLE IGNORED GET "${JSON}" branch_percent)
    _arch_write_note(${TREE}
        "coverage lines=${LINES} branches=${BRANCHES} tools=${TOOL}\n"
        "^coverage .*tools=${TOOL}$")
endfunction()

# Adds spaces to TEXT until it is WIDTH long, before it if it is a number.
function(_arch_pad OUT_VAR TEXT WIDTH)
    string(LENGTH "${TEXT}" LENGTH)
    set(SPACES "")
    if(LENGTH LESS WIDTH)
        math(EXPR LENGTH "${WIDTH} - ${LENGTH}")
        string(REPEAT " " ${LENGTH} SPACES)
    endif()
    if("${TEXT}" MATCHES "^[0-9.]+%?$|^-$")
        set(${OUT_VAR} "${SPACES}${TEXT}" PARENT_SCOPE)
    else()
        set(${OUT_VAR} "${TEXT}${SPACES}" PARENT_SCOPE)
    endif()
endfunction()

# Measures those of the last COUNT commits that have no note, oldest first. What
# they add to the warnings that were known before isn't known, so a check still
# finds it.
macro(_arch_fill COUNT)
    _arch_git(LOG log --first-parent --max-count=${COUNT} "--format=%H %T," HEAD)
    string(REGEX MATCHALL "[0-9a-f]+ [0-9a-f]+" LOG "${LOG}")
    list(REVERSE LOG)
    foreach(LINE IN LISTS LOG)
        string(REPLACE " " ";" LINE "${LINE}")
        list(GET LINE 0 COMMIT)
        list(GET LINE 1 TREE)
        _arch_has_policies(HAS_POLICIES ${COMMIT})
        if(DEFINED NOTED_${TREE} OR NOT HAS_POLICIES)
            continue()
        endif()
        _arch_git(COMMIT_NAME log -1 "--format=%h (%s)" ${COMMIT})
        message(NOTICE "Measuring ${COMMIT_NAME}...")
        _arch_measure_commit(LINES ${COMMIT})
        if("${LINES}" STREQUAL "")
            message(NOTICE "  It couldn't be built. See ${DIR}/earlier/log.txt")
            continue()
        endif()
        _arch_find_baseline(EARLIER_TREES ${COMMIT})
        if(EARLIER_TREES)
            _arch_keep_known(LINES ${EARLIER_TREES})
        endif()
        _arch_write_note(${TREE} "${LINES}" "${_ARCH_MEASURED}")
        set(NOTED_${TREE} ${_ARCH_NOTES})
    endforeach()
    _arch_remove_checkout("${DIR}/earlier/source")
endmacro()

# Takes the known warnings out of LINES_VAR that aren't known in TREES.
function(_arch_keep_known LINES_VAR)
    _arch_read_baseline(${ARGN})
    set(REST "${${LINES_VAR}}")
    set(KEPT "")
    while(NOT "${REST}" STREQUAL "")
        _arch_take_line(REST LINE)
        _arch_read_fields("${LINE}")
        if("${KIND}" STREQUAL "known")
            _arch_find_state(STATE "${FIELD_rule}|${FIELD_subject}|${FIELD_value}")
            if(NOT "${STATE}" STREQUAL "known")
                continue()
            endif()
        endif()
        string(APPEND KEPT "${LINE}\n")
    endwhile()
    set(${LINES_VAR} "${KEPT}" PARENT_SCOPE)
endfunction()

# Prints the numbers of the last COUNT commits that have some, newest first: those
# of the whole project, or of the subsystem ONLY. With CSV, prints every number on
# a line of its own instead, for other tools. FILL is how many commits to measure
# first.
function(history)
    include("${SETTINGS}")
    _arch_find_notes()
    if(FILL)
        _arch_fill(${FILL})
    endif()
    _arch_git(LOG log --first-parent --max-count=1000 "--format=%H %h %T %cs %s" HEAD)
    set(ROWS 0)
    set(SHOWN "")
    set(TABLE "date,commit,subsystem,metric,value\n")
    while(NOT "${LOG}" STREQUAL "" AND ROWS LESS COUNT)
        _arch_take_line(LOG LINE)
        if(NOT "${LINE}" MATCHES "^([0-9a-f]+) ([0-9a-f]+) ([0-9a-f]+) ([0-9-]+) (.*)$")
            continue()
        endif()
        set(COMMIT ${CMAKE_MATCH_1})
        set(SHORT ${CMAKE_MATCH_2})
        set(TREE ${CMAKE_MATCH_3})
        set(DATE ${CMAKE_MATCH_4})
        set(TITLE "${CMAKE_MATCH_5}")
        _arch_read_note(NOTE ${TREE})
        if("${NOTE}" STREQUAL "" OR "\n${NOTE}" MATCHES "\nstart\n")
            continue()
        endif()
        set(SEEN)
        set(SEEN_API)
        foreach(TOTAL lines uses known subsystems)
            set(TOTAL_${TOTAL} 0)
        endforeach()
        set(SEEN_SIZE)
        # Commits that were measured without ctags or clang-tidy don't have these.
        set(FUNCTIONS -)
        set(HIGHEST_longest -)
        set(HIGHEST_complexity -)
        set(USED_BY 0)
        set(COVERAGE -)
        while(NOT "${NOTE}" STREQUAL "")
            _arch_take_line(NOTE LINE)
            _arch_read_fields("${LINE}")
            if("${KIND}" STREQUAL "subsystem")
                if(FIELD_subsystem IN_LIST SEEN
                   OR (NOT "${ONLY}" STREQUAL "" AND NOT "${ONLY}" STREQUAL "${FIELD_subsystem}"))
                    continue()
                endif()
                list(APPEND SEEN "${FIELD_subsystem}")
                string(REPLACE "," ";" FIELD_uses "${FIELD_uses}")
                list(LENGTH FIELD_uses USES_COUNT)
                math(EXPR TOTAL_subsystems "${TOTAL_subsystems} + 1")
                math(EXPR TOTAL_lines "${TOTAL_lines} + ${FIELD_lines}")
                math(EXPR TOTAL_uses "${TOTAL_uses} + ${USES_COUNT}")
                set(USED_BY ${FIELD_used-by})
                set(START "${DATE},${COMMIT},${FIELD_subsystem}")
                string(APPEND TABLE "${START},lines,${FIELD_lines}\n"
                    "${START},public-headers,${FIELD_public-headers}\n"
                    "${START},uses,${USES_COUNT}\n${START},used-by,${FIELD_used-by}\n")
            elseif("${KIND}" STREQUAL "api")
                if(FIELD_api IN_LIST SEEN_API
                   OR (NOT "${ONLY}" STREQUAL "" AND NOT "${ONLY}" STREQUAL "${FIELD_api}"))
                    continue()
                endif()
                list(APPEND SEEN_API "${FIELD_api}")
                if("${FUNCTIONS}" STREQUAL "-")
                    set(FUNCTIONS 0)
                endif()
                math(EXPR FUNCTIONS "${FUNCTIONS} + ${FIELD_functions}")
                string(APPEND TABLE
                    "${DATE},${COMMIT},${FIELD_api},public-functions,${FIELD_functions}\n")
            elseif("${KIND}" STREQUAL "size")
                if(FIELD_size IN_LIST SEEN_SIZE
                   OR (NOT "${ONLY}" STREQUAL "" AND NOT "${ONLY}" STREQUAL "${FIELD_size}"))
                    continue()
                endif()
                list(APPEND SEEN_SIZE "${FIELD_size}")
                foreach(HIGHEST longest complexity)
                    if("${HIGHEST_${HIGHEST}}" STREQUAL "-"
                       OR "${FIELD_${HIGHEST}}" GREATER "${HIGHEST_${HIGHEST}}")
                        set(HIGHEST_${HIGHEST} ${FIELD_${HIGHEST}})
                    endif()
                endforeach()
                string(APPEND TABLE
                    "${DATE},${COMMIT},${FIELD_size},longest-function,${FIELD_longest}\n"
                    "${DATE},${COMMIT},${FIELD_size},highest-complexity,${FIELD_complexity}\n")
            elseif("${KIND}" STREQUAL "coverage")
                set(COVERAGE "${FIELD_lines}%")
                string(APPEND TABLE "${DATE},${COMMIT},,line-coverage,${FIELD_lines}\n"
                    "${DATE},${COMMIT},,branch-coverage,${FIELD_branches}\n")
            elseif("${KIND}" STREQUAL "known")
                math(EXPR TOTAL_known "${TOTAL_known} + 1")
            endif()
        endwhile()
        if(NOT "${ONLY}" STREQUAL "" AND NOT SEEN)
            continue()
        endif()
        math(EXPR ROWS "${ROWS} + 1")
        set(CELLS "${DATE}" "${SHORT}" ${TOTAL_subsystems} ${TOTAL_lines} ${FUNCTIONS}
            ${HIGHEST_longest} ${HIGHEST_complexity} ${TOTAL_uses} ${TOTAL_known} "${COVERAGE}")
        if(NOT "${ONLY}" STREQUAL "")
            set(CELLS "${DATE}" "${SHORT}" ${TOTAL_lines} ${FUNCTIONS} ${HIGHEST_longest}
                ${HIGHEST_complexity} ${TOTAL_uses} ${USED_BY})
        endif()
        set(ROW "")
        foreach(CELL IN LISTS CELLS)
            _arch_pad(CELL "${CELL}" 10)
            string(APPEND ROW "${CELL}  ")
        endforeach()
        string(APPEND SHOWN "${ROW}${TITLE}\n")
    endwhile()

    if(ROWS EQUAL 0 AND NOT "${ONLY}" STREQUAL "" AND NOT ONLY IN_LIST SUBSYSTEMS)
        list(JOIN SUBSYSTEMS ", " NAMES)
        message(NOTICE "There is no subsystem called ${ONLY}. There are: ${NAMES}")
        fail()
    elseif(ROWS EQUAL 0)
        message(NOTICE "There is no history yet. Commits are added to it if the hooks from add_git_hooks() have checked them, and --fill adds earlier ones.")
        return()
    elseif(CSV)
        set(SHOWN "${TABLE}")
    elseif("${ONLY}" STREQUAL "")
        string(PREPEND SHOWN "date        commit      subsystems       lines   functions     longest  complexity        uses       known    coverage  title\n")
    else()
        string(PREPEND SHOWN "date        commit           lines   functions     longest  complexity        uses     used by  title\n")
    endif()
    # message() would print to the error output.
    execute_process(COMMAND "${CMAKE_COMMAND}" -E echo_append "${SHOWN}")
endfunction()

if("${CMAKE_SCRIPT_MODE_FILE}" STREQUAL "${CMAKE_CURRENT_LIST_FILE}")
    if("${CHECK}" STREQUAL "summary")
        summary()
    elseif("${CHECK}" STREQUAL "check")
        check()
    elseif("${CHECK}" STREQUAL "start")
        start()
    elseif("${CHECK}" STREQUAL "script")
        run_script()
    elseif("${CHECK}" STREQUAL "coverage")
        add_coverage()
    elseif("${CHECK}" STREQUAL "history")
        history()
    else()
        message(FATAL_ERROR "Unknown check: ${CHECK}")
    endif()
endif()
