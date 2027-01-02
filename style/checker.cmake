# Finds or builds the style checker, the Go program in checker/. style.cmake includes this,
# and calls _style_checker() where a rule needs the checker.
#
# -DSTYLE_CHECKER_EXECUTABLE=<path> names a checker to use, and nothing is built then.

set(STYLE_CHECKER_EXECUTABLE "" CACHE FILEPATH
    "Style checker to use instead of building the one in CMakeItSo")

# Sets the global property _STYLE_CHECKER to the checker: STYLE_CHECKER_EXECUTABLE, or else
# the one that this builds from checker/ into the build directory.
function(_style_checker)
    if(NOT "${STYLE_CHECKER_EXECUTABLE}" STREQUAL "")
        if(NOT EXISTS "${STYLE_CHECKER_EXECUTABLE}"
           OR IS_DIRECTORY "${STYLE_CHECKER_EXECUTABLE}")
            message(FATAL_ERROR "STYLE_CHECKER_EXECUTABLE is ${STYLE_CHECKER_EXECUTABLE}, "
                "and there is no such file")
        endif()
        set_property(GLOBAL PROPERTY _STYLE_CHECKER "${STYLE_CHECKER_EXECUTABLE}")
        return()
    endif()

    find_program(STYLE_GO_EXECUTABLE go DOC "go, which builds the style checker")
    if(NOT STYLE_GO_EXECUTABLE OR NOT EXISTS "${STYLE_GO_EXECUTABLE}")
        message(FATAL_ERROR "The style rules for names and comments need Go, which builds "
            "their checker, and it wasn't found. Install it, name a built checker with "
            "-DSTYLE_CHECKER_EXECUTABLE=<path>, or turn those rules OFF.")
    endif()

    set(SOURCE_DIR "${CMAKE_CURRENT_FUNCTION_LIST_DIR}/checker")
    set(CHECKER "${CMAKE_BINARY_DIR}/_deps/style-checker/style-checker")
    if(CMAKE_HOST_WIN32)
        string(APPEND CHECKER .exe)
    endif()
    # The checker runs here, also where the project is built for somewhere else. A go.work
    # or flags of the project's own must not change how it is built, and it needs no
    # version from Git, which can't always be read in a submodule.
    execute_process(
        COMMAND ${CMAKE_COMMAND} -E env --unset=GOOS --unset=GOARCH
                CGO_ENABLED=0 GOWORK=off GOFLAGS=
                "${STYLE_GO_EXECUTABLE}" build -trimpath -buildvcs=false -o "${CHECKER}.new" .
        WORKING_DIRECTORY "${SOURCE_DIR}"
        RESULT_VARIABLE RESULT
        ERROR_VARIABLE ERROR)
    if(NOT RESULT EQUAL 0)
        message(FATAL_ERROR "Building the style checker with ${STYLE_GO_EXECUTABLE} failed: "
            "${ERROR}")
    endif()
    # go writes the program every time. Only a changed one replaces the checker, so that
    # what depends on it isn't made again after every configure.
    file(COPY_FILE "${CHECKER}.new" "${CHECKER}" ONLY_IF_DIFFERENT)
    # So that a newer CMakeItSo gets a newer checker.
    file(GLOB_RECURSE SOURCES CONFIGURE_DEPENDS "${SOURCE_DIR}/*.go")
    set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS
        ${SOURCES} "${SOURCE_DIR}/go.mod")
    set_property(GLOBAL PROPERTY _STYLE_CHECKER "${CHECKER}")
endfunction()
