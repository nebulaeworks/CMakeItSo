option(GIT_HOOKS "Have git check the code before each commit and push" ON)

# Runs git in the project and puts what it prints in OUT_VAR, or nothing if it
# fails.
function(_run_git OUT_VAR)
    execute_process(
        COMMAND "${GIT_EXECUTABLE}" ${ARGN}
        WORKING_DIRECTORY "${PROJECT_SOURCE_DIR}"
        RESULT_VARIABLE STATUS
        OUTPUT_VARIABLE OUTPUT
        ERROR_QUIET
        OUTPUT_STRIP_TRAILING_WHITESPACE)
    if(NOT STATUS EQUAL 0)
        set(OUTPUT "")
    endif()
    set(${OUT_VAR} "${OUTPUT}" PARENT_SCOPE)
endfunction()

# add_git_hooks()
#
# Has git use the hooks in the hooks directory next to this file, which run the
# check script: `check quick` before a commit, and `check full` before a push.
# Git's --no-verify skips them. Call it after add_static_analysis().
#
# It sets git's core.hooksPath in this clone instead of copying the hooks, so
# they always match the version of CMakeItSo that is checked out. Nothing is
# changed if the clone already has hooks of its own, as git only uses one
# directory of them, or if a tool that the checks need is missing.
# -DGIT_HOOKS=OFF turns the hooks off again.
#
# The build directory that the hooks use is the first one that is configured,
# for as long as it exists. It is recorded in git's directory, so each worktree
# has its own.
function(add_git_hooks)
    if(NOT TARGET check-quick)
        message(FATAL_ERROR "add_git_hooks() has to come after add_static_analysis()")
    endif()
    find_package(Git QUIET)
    if(NOT PROJECT_IS_TOP_LEVEL OR NOT GIT_EXECUTABLE)
        return()
    endif()
    _run_git(TOP_LEVEL rev-parse --show-toplevel)
    _run_git(GIT_DIR rev-parse --absolute-git-dir)
    if(NOT TOP_LEVEL OR NOT GIT_DIR)
        return()
    endif()

    # Git takes this from the top of each worktree.
    set(HOOKS_DIR "${CMAKE_CURRENT_FUNCTION_LIST_DIR}/hooks")
    file(RELATIVE_PATH HOOKS_PATH "${TOP_LEVEL}" "${HOOKS_DIR}")
    _run_git(CURRENT_PATH config --get core.hooksPath)

    if(NOT GIT_HOOKS)
        if(CURRENT_PATH STREQUAL HOOKS_PATH)
            _run_git(IGNORED config --local --unset core.hooksPath)
            message(STATUS "Git hooks turned off")
        endif()
        return()
    endif()

    if(NOT CURRENT_PATH STREQUAL HOOKS_PATH)
        get_property(UNAVAILABLE GLOBAL PROPERTY STATIC_ANALYSIS_UNAVAILABLE)
        if(UNAVAILABLE)
            message(NOTICE "Git hooks not set up. ${UNAVAILABLE}")
            return()
        endif()
        if(CURRENT_PATH)
            message(NOTICE "Git hooks not set up, as core.hooksPath is already ${CURRENT_PATH}. -DGIT_HOOKS=OFF hides this message.")
            return()
        endif()
        _run_git(OWN_HOOKS_DIR rev-parse --git-path hooks)
        get_filename_component(OWN_HOOKS_DIR "${OWN_HOOKS_DIR}" ABSOLUTE
            BASE_DIR "${PROJECT_SOURCE_DIR}")
        file(GLOB OWN_HOOKS "${OWN_HOOKS_DIR}/*")
        list(FILTER OWN_HOOKS EXCLUDE REGEX "\\.sample$")
        if(OWN_HOOKS)
            message(NOTICE "Git hooks not set up, as there are some in ${OWN_HOOKS_DIR} already. -DGIT_HOOKS=OFF hides this message.")
            return()
        endif()
        _run_git(IGNORED config --local core.hooksPath "${HOOKS_PATH}")
        message(STATUS "Git hooks set up: the code is checked before each commit and push (${HOOKS_PATH})")
    endif()

    set(RECORD "${GIT_DIR}/cmakeitso-build-dir")
    set(RECORDED "")
    if(EXISTS "${RECORD}")
        file(STRINGS "${RECORD}" RECORDED LIMIT_COUNT 1)
    endif()
    if(NOT EXISTS "${RECORDED}/CMakeCache.txt")
        file(WRITE "${RECORD}" "${PROJECT_BINARY_DIR}\n")
    endif()
endfunction()
