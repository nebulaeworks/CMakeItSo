# The part of architecture.cmake that writes a page about the subsystems, with cmake -P.
# It has a diagram of what depends on what, and for each subsystem what it is for, what it
# uses, who uses it and what its headers offer.
#
# PAGE is the file to write, in Markdown. The diagram is in Mermaid, which GitHub, GitLab
# and many editors draw. SETTINGS is the file that architecture.cmake has written for
# this:
#
#   PROJECT, SOURCE_DIR, API_DIR, HAS_CTAGS, SUBSYSTEMS
#   PURPOSE_<subsystem>, LIBRARY_<subsystem>
#   DEPENDS_<subsystem>, PRIVATE_DEPENDS_<subsystem>
#   PUBLIC_HEADERS_<subsystem>, SHARED_HEADERS_<subsystem>
#
# API_DIR has what architectureSymbols.cmake has found in the headers.
cmake_policy(VERSION 3.24)

include("${SETTINGS}")

# ---- The diagram -------------------------------------------------------------

# Sets OUT_VAR to TEXT as a label in the diagram.
function(make_label OUT_VAR TEXT)
    string(REPLACE "&" "&amp;" TEXT "${TEXT}")
    string(REPLACE "<" "&lt;" TEXT "${TEXT}")
    string(REPLACE ">" "&gt;" TEXT "${TEXT}")
    string(REPLACE "\"" "&quot;" TEXT "${TEXT}")
    set(${OUT_VAR} "\"${TEXT}\"" PARENT_SCOPE)
endfunction()

# Adds the subsystems of LIBRARY to DIAGRAM, or the ones that are in none if it is empty,
# and sets ID_<name> for each. A name can be a word that means something in Mermaid, so
# they have numbers there.
macro(add_nodes LIBRARY INDENT)
    foreach(SUBSYSTEM IN LISTS SUBSYSTEMS)
        if("${LIBRARY_${SUBSYSTEM}}" STREQUAL "${LIBRARY}")
            math(EXPR COUNT "${COUNT} + 1")
            set("ID_${SUBSYSTEM}" "n${COUNT}")
            make_label(LABEL "${SUBSYSTEM}")
            string(APPEND DIAGRAM "${INDENT}n${COUNT}[${LABEL}]\n")
        endif()
    endforeach()
endmacro()

# Adds an ARROW to DIAGRAM from SUBSYSTEM to each of the names after it. One that is no
# subsystem or library is from outside the project, and has round ends.
macro(add_arrows SUBSYSTEM ARROW)
    foreach(USED ${ARGN})
        if(NOT DEFINED "ID_${USED}")
            math(EXPR COUNT "${COUNT} + 1")
            set("ID_${USED}" "n${COUNT}")
            make_label(LABEL "${USED}")
            string(APPEND DIAGRAM "    n${COUNT}([${LABEL}])\n")
        endif()
        string(APPEND DIAGRAM "    ${ID_${SUBSYSTEM}} ${ARROW} ${ID_${USED}}\n")
    endforeach()
endmacro()

# Sets DIAGRAM to all of it.
macro(draw)
    set(DIAGRAM "```mermaid\nflowchart TD\n")
    set(COUNT 0)
    set(LIBRARIES)
    foreach(SUBSYSTEM IN LISTS SUBSYSTEMS)
        list(APPEND LIBRARIES ${LIBRARY_${SUBSYSTEM}})
    endforeach()
    list(REMOVE_DUPLICATES LIBRARIES)
    foreach(LIBRARY IN LISTS LIBRARIES)
        math(EXPR COUNT "${COUNT} + 1")
        set("ID_${LIBRARY}" "n${COUNT}")
        make_label(LABEL "${LIBRARY}")
        string(APPEND DIAGRAM "    subgraph n${COUNT}[${LABEL}]\n")
        add_nodes("${LIBRARY}" "        ")
        string(APPEND DIAGRAM "    end\n")
    endforeach()
    add_nodes("" "    ")
    foreach(SUBSYSTEM IN LISTS SUBSYSTEMS)
        add_arrows("${SUBSYSTEM}" "-->" ${DEPENDS_${SUBSYSTEM}})
        add_arrows("${SUBSYSTEM}" "-.->" ${PRIVATE_DEPENDS_${SUBSYSTEM}})
    endforeach()
    string(APPEND DIAGRAM "```\n")
endmacro()

# ---- The subsystems ----------------------------------------------------------

# Sets OUT_VAR to the names after it, as code, with commas.
function(join_names OUT_VAR)
    set(TEXT "")
    foreach(NAME IN LISTS ARGN)
        string(APPEND TEXT ", `${NAME}`")
    endforeach()
    string(REGEX REPLACE "^, " "" TEXT "${TEXT}")
    set(${OUT_VAR} "${TEXT}" PARENT_SCOPE)
endfunction()

# Sets OUT_VAR to the subsystems that depend on SUBSYSTEM, or on its library, as code.
function(find_users OUT_VAR SUBSYSTEM)
    set(USERS)
    set(LIBRARY "${LIBRARY_${SUBSYSTEM}}")
    foreach(OTHER IN LISTS SUBSYSTEMS)
        set(USED ${DEPENDS_${OTHER}} ${PRIVATE_DEPENDS_${OTHER}})
        if(SUBSYSTEM IN_LIST USED)
            list(APPEND USERS "`${OTHER}`")
        elseif(NOT "${LIBRARY}" STREQUAL "" AND LIBRARY IN_LIST USED)
            list(APPEND USERS "`${OTHER}` (through `${LIBRARY}`)")
        endif()
    endforeach()
    list(JOIN USERS ", " USERS)
    set(${OUT_VAR} "${USERS}" PARENT_SCOPE)
endfunction()

# Adds a list of the headers after KIND to TEXT, each with what it offers.
macro(add_headers SUBSYSTEM KIND)
    foreach(HEADER ${ARGN})
        set(NAMES)
        foreach(ENTRY IN LISTS API_NAMES_${SUBSYSTEM})
            string(REGEX MATCH "^(.*)[|]([^|]*)[|]([0-9]+)$" IGNORED "${ENTRY}")
            if(NOT "${CMAKE_MATCH_2}" STREQUAL "${HEADER}")
                continue()
            endif()
            set(NAME "${CMAKE_MATCH_1}")
            set(LINE "${CMAKE_MATCH_3}")
            string(REGEX REPLACE "^.*::" "" ITEM "${NAME}")
            string(REGEX REPLACE "^::" "" NAME "${NAME}")
            set(TYPE "${ITEM}|${HEADER}|${LINE}")
            if(NOT TYPE IN_LIST API_TYPES_${SUBSYSTEM})
                string(APPEND NAME "()")
            endif()
            list(APPEND NAMES "${NAME}")
        endforeach()
        cmake_path(RELATIVE_PATH HEADER BASE_DIRECTORY "${SOURCE_DIR}")
        string(APPEND TEXT "- `${HEADER}`${KIND}")
        if(NAMES)
            join_names(NAMES ${NAMES})
            string(APPEND TEXT ": ${NAMES}")
        endif()
        string(APPEND TEXT "\n")
    endforeach()
endmacro()

# Adds what there is to say about SUBSYSTEM to TEXT.
macro(add_subsystem_text SUBSYSTEM)
    string(REGEX REPLACE "[.]$" "" PURPOSE "${PURPOSE_${SUBSYSTEM}}")
    string(APPEND TEXT "\n## ${SUBSYSTEM}\n\n${PURPOSE}.\n\n")
    if(NOT "${LIBRARY_${SUBSYSTEM}}" STREQUAL "")
        string(APPEND TEXT "- Part of: `${LIBRARY_${SUBSYSTEM}}`\n")
    endif()
    join_names(USED ${DEPENDS_${SUBSYSTEM}})
    if(NOT "${USED}" STREQUAL "")
        string(APPEND TEXT "- Uses: ${USED}\n")
    endif()
    join_names(USED ${PRIVATE_DEPENDS_${SUBSYSTEM}})
    if(NOT "${USED}" STREQUAL "")
        string(APPEND TEXT "- Uses only inside: ${USED}\n")
    endif()
    find_users(USERS "${SUBSYSTEM}")
    if("${USERS}" STREQUAL "")
        set(USERS "no other subsystem")
    endif()
    string(APPEND TEXT "- Used by: ${USERS}\n")
    if(PUBLIC_HEADERS_${SUBSYSTEM} OR SHARED_HEADERS_${SUBSYSTEM})
        string(APPEND TEXT "\nIts headers:\n\n")
        include("${API_DIR}/${SUBSYSTEM}.cmake" OPTIONAL)
        add_headers("${SUBSYSTEM}" "" ${PUBLIC_HEADERS_${SUBSYSTEM}})
        add_headers("${SUBSYSTEM}" " (only for `${LIBRARY_${SUBSYSTEM}}`)"
            ${SHARED_HEADERS_${SUBSYSTEM}})
    endif()
endmacro()

# ---- The page ----------------------------------------------------------------

draw()
set(TEXT "# The architecture of ${PROJECT}\n\n")
string(APPEND TEXT "Made by the target architecture-page from the project's add_subsystem() calls and headers.\n\n")
string(APPEND TEXT "${DIAGRAM}\n")
string(APPEND TEXT "An arrow goes from a subsystem to what it uses. A dashed one is for what only its sources and private headers use. Names with round ends are from outside the project.\n")
if(NOT HAS_CTAGS)
    string(APPEND TEXT "\nWhat the headers offer is missing, as Universal Ctags wasn't found.\n")
endif()
foreach(SUBSYSTEM IN LISTS SUBSYSTEMS)
    add_subsystem_text("${SUBSYSTEM}")
endforeach()
file(WRITE "${PAGE}" "${TEXT}")
