# What staticAnalysisRun.cmake and architectureSymbols.cmake share to find the source
# files that use each other in a loop. Each makes a graph of modules, with USES_<module>
# for the ones that a module uses.

# Sets OUT_VAR to what a source and its header have in common: where their
# library is, and their name.
function(module_of OUT_VAR FILE)
    get_filename_component(NAME "${FILE}" NAME_WE)
    get_filename_component(DIRECTORY "${FILE}" DIRECTORY)
    string(REGEX REPLACE "/(src|include)(/.*)?$" "" DIRECTORY "${DIRECTORY}")
    set(${OUT_VAR} "${DIRECTORY}/${NAME}" PARENT_SCOPE)
endfunction()

# Sets OUT_VAR to those of the headers after FILE that an #include line of it, with
# quotes, can mean.
function(find_included OUT_VAR FILE)
    set(FOUND)
    file(STRINGS "${FILE}" INCLUDES REGEX "^[ \t]*#[ \t]*include[ \t]+\"")
    foreach(INCLUDE IN LISTS INCLUDES)
        string(REGEX REPLACE "^[^\"]*\"([^\"]*)\".*$" "\\1" INCLUDE "${INCLUDE}")
        foreach(HEADER IN LISTS ARGN)
            string(LENGTH "${HEADER}" HEADER_LENGTH)
            string(LENGTH "/${INCLUDE}" INCLUDE_LENGTH)
            string(FIND "${HEADER}" "/${INCLUDE}" AT REVERSE)
            math(EXPR END "${AT} + ${INCLUDE_LENGTH}")
            if(NOT AT EQUAL -1 AND END EQUAL HEADER_LENGTH)
                list(APPEND FOUND "${HEADER}")
            endif()
        endforeach()
    endforeach()
    set(${OUT_VAR} "${FOUND}" PARENT_SCOPE)
endfunction()

# Finds the loops among the modules that are given, each once. Sets LOOPS to the first
# module of each, and LOOP_<module> to all that are in its loop, itself among them.
function(find_loops)
    # Everything that each module uses, directly or through others.
    foreach(MODULE IN LISTS ARGN)
        set(REACHED ${USES_${MODULE}})
        set(WAITING ${REACHED})
        while(WAITING)
            list(POP_FRONT WAITING NEXT)
            foreach(USED IN LISTS "USES_${NEXT}")
                if(NOT USED IN_LIST REACHED)
                    list(APPEND REACHED "${USED}")
                    list(APPEND WAITING "${USED}")
                endif()
            endforeach()
        endwhile()
        set("REACHED_${MODULE}" ${REACHED})
    endforeach()

    set(FIRSTS)
    set(IN_LOOP)
    foreach(MODULE IN LISTS ARGN)
        if(MODULE IN_LIST IN_LOOP OR NOT MODULE IN_LIST REACHED_${MODULE})
            continue()
        endif()
        set(LOOP)
        foreach(OTHER IN LISTS "REACHED_${MODULE}")
            if(MODULE IN_LIST REACHED_${OTHER})
                list(APPEND LOOP "${OTHER}")
            endif()
        endforeach()
        list(SORT LOOP)
        list(APPEND IN_LOOP ${LOOP})
        list(APPEND FIRSTS "${MODULE}")
        set("LOOP_${MODULE}" "${LOOP}" PARENT_SCOPE)
    endforeach()
    set(LOOPS "${FIRSTS}" PARENT_SCOPE)
endfunction()
