# Lets a project declare its subsystems and the policies for its architecture,
# and enforces them while it is configured and built. Each finding says what is
# wrong, why that matters and what to do instead.
#
#   include(architecture)
#   include(${CMAKE_CURRENT_SOURCE_DIR}/architecture_policies.cmake)
#   add_subsystem(...)
#
# The order of add_subsystem(), arch_group() and arch_policy() doesn't matter, as
# the policies are applied once the whole project has been read.
#
# The rules that are about the code itself hold for all of the project's own code,
# also outside subsystems and in a project without any (see _ARCH_ANYWHERE_RULES).
# A policy for a subsystem or group replaces the global one there. The other rules
# need a boundary, so they are only for subsystems.
#
# Policies are only enforced for the top-level project, so they can't break the
# build of a project that uses this one as a dependency. That project's
# subsystems are still built. The top-level project has to be in a Git
# repository.
#
#   ARCHITECTURE_ENFORCE             turn it off for a quick experiment, or to
#                                    build from an archive without Git
#   ARCHITECTURE_WARNINGS_AS_ERRORS  have warnings stop the build too, unless they
#                                    are accepted or older than the history
#   ARCHITECTURE_ACCEPTED_FILE       where accepted warnings are
#   ARCHITECTURE_CLANG_ARGS          more arguments for clang, which measures the
#                                    functions whatever the compiler is
#
# While configuring, it checks which subsystems depend on which. The build checks
# what each file includes, by wrapping the compiler (see _arch_wrap_compiler()),
# which needs a Ninja or Makefile generator and GCC, Clang or a compiler with the
# same options.
#
# The target check-architecture checks everything, and fails if there is any
# warning. `cmake/check architecture` runs it and prints it in short, if this
# directory is <project>/cmake. With add_git_hooks(), Git does that before each
# commit and push.
#
# The target architecture-page writes architecture/architecture.md in the build
# directory: a diagram of the subsystems, and what each is for, uses and offers.
# docs/architecture.md, next to this file, says how to start and lists all the rules.
#
# To accept a warning, add a line to ARCHITECTURE_ACCEPTED_FILE. The warning says
# which:
#
#   # A line that starts with # is a comment.
#   <rule> | <subject> | <value> | <reason>
#
# It covers that value only, or smaller ones if it is a number, so the warning is
# back once things get worse. Lines that cover nothing are reported. Errors can't be
# accepted: change the policy instead.
#
# The history is in Git notes, in refs/notes/metrics. Each commit is compared with
# the nearest one before it that has a note, and warnings that it already had aren't
# shown. Errors always are. If a project has no history, check-architecture starts it
# by building the last commit that has been pushed, or else the last one. If that has
# no subsystems yet, `cmake/check architecture --start` leaves the warnings that there
# are for later. add_git_hooks() has Git share the notes with every push and fetch, so
# they are as public as the repository. `cmake/check history` prints them.
cmake_policy(VERSION 3.24)
if(POLICY CMP0174)
    # Empty arguments stay empty.
    cmake_policy(SET CMP0174 NEW)
endif()

option(ARCHITECTURE_ENFORCE "Enforce the project's architecture policies" ON)
option(ARCHITECTURE_WARNINGS_AS_ERRORS "Have architecture warnings stop the build" OFF)

set(ARCHITECTURE_ACCEPTED_FILE conf/architecture_accepted.txt CACHE STRING
    "The architecture warnings that are accepted, relative to the project")
set(ARCHITECTURE_CLANG_ARGS "" CACHE STRING
    "What clang needs to understand the project besides the compiler's own arguments")

set(_ARCH_RUNNER "${CMAKE_CURRENT_LIST_DIR}/architecture/architectureRun.cmake")
set(_ARCH_CHECKER "${CMAKE_CURRENT_LIST_DIR}/architecture/architectureCheck.cmake")
set(_ARCH_SYMBOL_CHECKER "${CMAKE_CURRENT_LIST_DIR}/architecture/architectureSymbols.cmake")
set(_ARCH_FUNCTION_CHECKER "${CMAKE_CURRENT_LIST_DIR}/architecture/architectureFunctions.cmake")
set(_ARCH_FILE_CHECKER "${CMAKE_CURRENT_LIST_DIR}/architecture/architectureFiles.cmake")
set(_ARCH_LOOP_FINDER "${CMAKE_CURRENT_LIST_DIR}/common/fileLoops.cmake")
set(_ARCH_PAGE_WRITER "${CMAKE_CURRENT_LIST_DIR}/architecture/architecturePage.cmake")
include("${_ARCH_CHECKER}")

# What each rule needs after its name, and which scopes it can have. Rules with
# one value apply to a subsystem with the value that is set most narrowly. The
# others add up, as each names who may use what.
set(_ARCH_VALUE_RULES UNDECLARED_DEPENDENCY PRIVATE_HEADER PARENT_INCLUDE UNOWNED_HEADER
    NO_LOOPS NO_FILE_LOOPS SELF_CONTAINED_HEADERS HEADERS_COMPILE_AS_CXX MAX_DEPENDENCIES
    NEW_DEPENDENCY
    NEW_SUBSYSTEM CALL_WITHOUT_HEADER WRITABLE_GLOBAL HIDDEN_STATE LINKS_ALONE
    MAX_PUBLIC_FUNCTIONS MAX_API_DENSITY API_GROWTH UNUSED_API
    MAX_FUNCTION_LINES MAX_FUNCTION_COMPLEXITY MAX_FUNCTION_NESTING MAX_FUNCTION_PARAMETERS
    MAX_CLASS_LINES MAX_CLASS_METHODS MAX_CLASS_FIELDS MAX_INHERITANCE_DEPTH
    BOOLEAN_PARAMETER PUBLIC_FIELDS SINGLE_IMPLEMENTATION FOREIGN_WRITE MAX_FIELD_USERS
    MAX_ROUTING_COMPLEXITY COULD_BE_PRIVATE ONLY_USED_BY_ONE_CLASS BELONGS_ELSEWHERE
    EXPOSED_LIBRARY MAX_COPIED_LINES REPEATED_DEFINITION UNDOCUMENTED_API PUBLIC_NAMES
    PUBLIC_CONSTANT_NAMES FILE_NAMES SOURCE_PATHS PUBLIC_HEADER_PATHS PRIVATE_HEADER_PATHS
    IGNORABLE_RESULT SWAPPABLE_PARAMETERS OWN_NAMESPACE ERROR_STYLE RAW_OWNERSHIP
    UNDOCUMENTED_POINTER)
# These need patterns, one of which has to fit. ERROR_STYLE has some for each of its parts.
set(_ARCH_PATTERN_RULES PUBLIC_NAMES PUBLIC_CONSTANT_NAMES FILE_NAMES SOURCE_PATHS
    PUBLIC_HEADER_PATHS PRIVATE_HEADER_PATHS IGNORABLE_RESULT OWN_NAMESPACE ERROR_STYLE)
# The ones that these have if a policy gives none.
set(_ARCH_PATTERNS_IGNORABLE_RESULT bool _Bool std::expected std::error_code
    *Error *Status *Result *_error *_status *_result)
set(_ARCH_PATTERNS_OWN_NAMESPACE "{library}::{subsystem}")
set(_ARCH_USE_RULES LAYERS MAY_NOT_USE MAY_NOT_REACH MAY_ONLY_USE ONLY_USED_BY MAY_USE)
set(_ARCH_GLOBAL_RULES NO_LOOPS LAYERS)
set(_ARCH_SCOPED_RULES ONLY_USED_BY MAY_USE)
# Which ones can be for one FUNCTION, or for one CLASS. That can also set those for all
# of its methods.
set(_ARCH_FUNCTION_RULES MAX_FUNCTION_LINES MAX_FUNCTION_COMPLEXITY MAX_FUNCTION_NESTING
    MAX_FUNCTION_PARAMETERS MAX_ROUTING_COMPLEXITY BOOLEAN_PARAMETER IGNORABLE_RESULT
    SWAPPABLE_PARAMETERS RAW_OWNERSHIP)
set(_ARCH_CLASS_RULES ${_ARCH_FUNCTION_RULES} MAX_CLASS_LINES MAX_CLASS_METHODS
    MAX_CLASS_FIELDS MAX_INHERITANCE_DEPTH PUBLIC_FIELDS SINGLE_IMPLEMENTATION FOREIGN_WRITE
    MAX_FIELD_USERS UNDOCUMENTED_POINTER)
# These are checked for the project as a whole, by the scripts next to this file. The
# others are when configuring, or for each file.
set(_ARCH_PROJECT_RULES NEW_DEPENDENCY NEW_SUBSYSTEM CALL_WITHOUT_HEADER LINKS_ALONE
    MAX_PUBLIC_FUNCTIONS MAX_API_DENSITY API_GROWTH UNUSED_API ${_ARCH_CLASS_RULES}
    COULD_BE_PRIVATE ONLY_USED_BY_ONE_CLASS BELONGS_ELSEWHERE
    MAX_COPIED_LINES REPEATED_DEFINITION UNDOCUMENTED_API NO_FILE_LOOPS
    ${_ARCH_PATTERN_RULES})
# Which tool each needs: objdump, ctags for headers, clang-tidy, clang-query with ctags
# for fields, calls, results and new, and ctags for types and namespaces. Those about
# files need none, except for one that needs ctags. SWAPPABLE_PARAMETERS needs clang-tidy
# and ctags, and ERROR_STYLE clang-query if it has THROWS.
set(_ARCH_SYMBOL_RULES CALL_WITHOUT_HEADER WRITABLE_GLOBAL HIDDEN_STATE NO_FILE_LOOPS)
set(_ARCH_API_RULES MAX_PUBLIC_FUNCTIONS MAX_API_DENSITY API_GROWTH UNUSED_API
    UNDOCUMENTED_API PUBLIC_NAMES PUBLIC_CONSTANT_NAMES)
set(_ARCH_FILE_RULES MAX_COPIED_LINES REPEATED_DEFINITION FILE_NAMES SOURCE_PATHS
    PUBLIC_HEADER_PATHS PRIVATE_HEADER_PATHS)
set(_ARCH_CLANG_RULES MAX_FUNCTION_LINES MAX_FUNCTION_COMPLEXITY MAX_FUNCTION_NESTING
    MAX_FUNCTION_PARAMETERS)
set(_ARCH_FIELD_RULES FOREIGN_WRITE MAX_FIELD_USERS)
set(_ARCH_CALL_RULES MAX_ROUTING_COMPLEXITY COULD_BE_PRIVATE ONLY_USED_BY_ONE_CLASS
    BELONGS_ELSEWHERE)
set(_ARCH_RESULT_RULES IGNORABLE_RESULT)
set(_ARCH_OWNER_RULES RAW_OWNERSHIP)
set(_ARCH_TYPE_RULES MAX_CLASS_LINES MAX_CLASS_METHODS MAX_CLASS_FIELDS
    MAX_INHERITANCE_DEPTH BOOLEAN_PARAMETER PUBLIC_FIELDS SINGLE_IMPLEMENTATION OWN_NAMESPACE
    ERROR_STYLE UNDOCUMENTED_POINTER)

# The rules that also hold for the code outside subsystems, as they are about the
# code itself. The others need a boundary.
set(_ARCH_ANYWHERE_RULES MAX_FUNCTION_LINES MAX_FUNCTION_COMPLEXITY MAX_ROUTING_COMPLEXITY
    MAX_FUNCTION_NESTING MAX_FUNCTION_PARAMETERS MAX_CLASS_LINES MAX_CLASS_METHODS
    MAX_CLASS_FIELDS MAX_INHERITANCE_DEPTH WRITABLE_GLOBAL HIDDEN_STATE RAW_OWNERSHIP
    UNDOCUMENTED_POINTER COULD_BE_PRIVATE ONLY_USED_BY_ONE_CLASS BOOLEAN_PARAMETER
    SWAPPABLE_PARAMETERS SINGLE_IMPLEMENTATION ERROR_STYLE MAX_COPIED_LINES
    REPEATED_DEFINITION FILE_NAMES SOURCE_PATHS PARENT_INCLUDE NO_FILE_LOOPS)

# What add_subsystem() stands for without any policies, written as after a rule's name.
set(_ARCH_DEFAULT_UNDECLARED_DEPENDENCY FAIL)
set(_ARCH_DEFAULT_PRIVATE_HEADER FAIL)
set(_ARCH_DEFAULT_PARENT_INCLUDE FAIL)
set(_ARCH_DEFAULT_UNOWNED_HEADER WARN)
set(_ARCH_DEFAULT_NO_LOOPS FAIL)
set(_ARCH_DEFAULT_NO_FILE_LOOPS OFF)
set(_ARCH_DEFAULT_SELF_CONTAINED_HEADERS FAIL)
set(_ARCH_DEFAULT_HEADERS_COMPILE_AS_CXX OFF)
set(_ARCH_DEFAULT_MAX_DEPENDENCIES OFF)
set(_ARCH_DEFAULT_NEW_DEPENDENCY OFF)
set(_ARCH_DEFAULT_NEW_SUBSYSTEM OFF)
set(_ARCH_DEFAULT_CALL_WITHOUT_HEADER FAIL)
set(_ARCH_DEFAULT_WRITABLE_GLOBAL OFF)
set(_ARCH_DEFAULT_HIDDEN_STATE OFF)
set(_ARCH_DEFAULT_LINKS_ALONE OFF)
set(_ARCH_DEFAULT_MAX_PUBLIC_FUNCTIONS OFF)
set(_ARCH_DEFAULT_MAX_API_DENSITY OFF)
set(_ARCH_DEFAULT_API_GROWTH OFF)
set(_ARCH_DEFAULT_UNUSED_API OFF)
set(_ARCH_DEFAULT_MAX_FUNCTION_LINES 50 WARN 60 FAIL)
set(_ARCH_DEFAULT_MAX_FUNCTION_COMPLEXITY 15 FAIL)
set(_ARCH_DEFAULT_MAX_FUNCTION_NESTING 4 FAIL)
set(_ARCH_DEFAULT_MAX_FUNCTION_PARAMETERS 5 FAIL)
set(_ARCH_DEFAULT_MAX_CLASS_LINES 300 FAIL)
set(_ARCH_DEFAULT_MAX_CLASS_METHODS 20 FAIL)
set(_ARCH_DEFAULT_MAX_CLASS_FIELDS 15 FAIL)
set(_ARCH_DEFAULT_MAX_INHERITANCE_DEPTH 3 FAIL)
set(_ARCH_DEFAULT_BOOLEAN_PARAMETER OFF)
set(_ARCH_DEFAULT_PUBLIC_FIELDS OFF)
set(_ARCH_DEFAULT_SINGLE_IMPLEMENTATION OFF)
set(_ARCH_DEFAULT_FOREIGN_WRITE OFF)
set(_ARCH_DEFAULT_MAX_FIELD_USERS OFF)
set(_ARCH_DEFAULT_EXPOSED_LIBRARY OFF)
set(_ARCH_DEFAULT_SWAPPABLE_PARAMETERS OFF)
set(_ARCH_DEFAULT_RAW_OWNERSHIP OFF)
set(_ARCH_DEFAULT_UNDOCUMENTED_POINTER OFF)
foreach(_ARCH_NAME ${_ARCH_CALL_RULES} MAX_COPIED_LINES REPEATED_DEFINITION UNDOCUMENTED_API
        ${_ARCH_PATTERN_RULES})
    set(_ARCH_DEFAULT_${_ARCH_NAME} OFF)
endforeach()

# What arch_preset() turns on, as <rule>=<level>, or <rule>=<limit>=<level> once or
# twice. It only has rules that make sense without knowing the project.
set(_ARCH_PRESETS recommended)
set(_ARCH_PRESET_recommended
    WRITABLE_GLOBAL=FAIL
    HIDDEN_STATE=WARN LINKS_ALONE=WARN NEW_DEPENDENCY=WARN NEW_SUBSYSTEM=WARN
    UNDOCUMENTED_API=WARN MAX_COPIED_LINES=10=WARN MAX_PUBLIC_FUNCTIONS=15=WARN=25=FAIL
    MAX_ROUTING_COMPLEXITY=50%=WARN COULD_BE_PRIVATE=WARN IGNORABLE_RESULT=WARN
    OWN_NAMESPACE=WARN RAW_OWNERSHIP=WARN NO_FILE_LOOPS=WARN
    REPEATED_DEFINITION=INFO UNUSED_API=INFO API_GROWTH=INFO EXPOSED_LIBRARY=INFO
    BOOLEAN_PARAMETER=INFO SINGLE_IMPLEMENTATION=INFO FOREIGN_WRITE=INFO
    ONLY_USED_BY_ONE_CLASS=INFO BELONGS_ELSEWHERE=INFO SWAPPABLE_PARAMETERS=INFO
    UNDOCUMENTED_POINTER=INFO)

# What a policy with a value is made of, after its name. HARD_LEVEL and HARD_LIMIT are
# the higher ones of two, and HELPERS is only for MAX_ROUTING_COMPLEXITY.
set(_ARCH_LEVEL_KEYS LEVEL LIMIT HARD_LEVEL HARD_LIMIT HELPERS)
set(_ARCH_DEFAULT_HELPERS 4)

# Groups of functions that are there without arch_group(), by their names in the
# object files. What compilers make of them is included: printf() can become puts().
set(_ARCH_STD_GROUPS std_heap std_io std_exceptions std_threads std_time)
# Without operator delete, as every class with a virtual destructor refers to it.
set(_ARCH_FUNCTIONS_std_heap malloc calloc realloc reallocarray free aligned_alloc
    strdup strndup "operator new*")
set(_ARCH_FUNCTIONS_std_io printf vprintf fprintf vfprintf __printf_chk __vprintf_chk
    __fprintf_chk __vfprintf_chk puts putchar putc fputs fputc fwrite perror scanf vscanf
    fscanf vfscanf __isoc*_scanf __isoc*_fscanf getchar getc fgets fgetc fread fopen
    freopen fclose fflush fseek ftell remove rename tmpfile std::cout std::cerr std::clog
    std::cin std::vprint* std::basic_filebuf* std::basic_ifstream* std::basic_ofstream*
    std::basic_fstream*)
set(_ARCH_FUNCTIONS_std_exceptions __cxa_throw __cxa_rethrow std::rethrow_exception)
set(_ARCH_FUNCTIONS_std_threads thrd_* mtx_* cnd_* tss_* pthread_* std::thread::*
    std::jthread::* std::condition_variable*)
set(_ARCH_FUNCTIONS_std_time time clock timespec_get clock_gettime gettimeofday
    localtime* gmtime* std::chrono::*clock::now)

# Policies are applied in the top-level directory, which doesn't see these if a
# subdirectory is what includes this file.
foreach(_ARCH_NAME RUNNER CHECKER SEPARATOR TOOLS NOTES
        SYMBOL_CHECKER VALUE_RULES USE_RULES GLOBAL_RULES SCOPED_RULES PROJECT_RULES
        SYMBOL_RULES API_RULES STD_GROUPS FUNCTION_CHECKER FUNCTION_RULES CLASS_RULES
        CLANG_RULES FIELD_RULES CALL_RULES RESULT_RULES OWNER_RULES LEVEL_KEYS
        DEFAULT_HELPERS TYPE_RULES PATTERNS_IGNORABLE_RESULT PATTERNS_OWN_NAMESPACE
        FILE_CHECKER FILE_RULES LOOP_FINDER
        PATTERN_RULES PRESETS PRESET_recommended PAGE_WRITER)
    set(_ARCH_${_ARCH_NAME} "${_ARCH_${_ARCH_NAME}}" CACHE INTERNAL "")
endforeach()
foreach(_ARCH_NAME IN LISTS _ARCH_STD_GROUPS)
    set(_ARCH_FUNCTIONS_${_ARCH_NAME} "${_ARCH_FUNCTIONS_${_ARCH_NAME}}" CACHE INTERNAL "")
endforeach()
foreach(_ARCH_NAME IN LISTS _ARCH_VALUE_RULES)
    set(_ARCH_DEFAULT_${_ARCH_NAME} "${_ARCH_DEFAULT_${_ARCH_NAME}}" CACHE INTERNAL "")
endforeach()

# ---- Declarations ------------------------------------------------------------

# The declarations are kept in global properties, as they come from any
# directory, in any order.
macro(_arch_get OUT_VAR KEY)
    get_property(${OUT_VAR} GLOBAL PROPERTY "_ARCH_${KEY}")
endmacro()

function(_arch_set KEY VALUE)
    set_property(GLOBAL PROPERTY "_ARCH_${KEY}" "${VALUE}")
endfunction()

function(_arch_append KEY)
    set_property(GLOBAL APPEND PROPERTY "_ARCH_${KEY}" ${ARGN})
endfunction()

# Sets the variables of POLICY to <level>, <limit> <level> or two of these. The limits
# can be percentages.
macro(_arch_read_levels POLICY)
    foreach(_ARCH_KEY IN LISTS _ARCH_LEVEL_KEYS)
        set(${POLICY}_${_ARCH_KEY} "")
    endforeach()
    string(REPLACE "%" "" _ARCH_LEVELS "${ARGN}")
    if(${ARGC} EQUAL 5)
        list(POP_BACK _ARCH_LEVELS ${POLICY}_HARD_LEVEL ${POLICY}_HARD_LIMIT)
    endif()
    list(POP_BACK _ARCH_LEVELS ${POLICY}_LEVEL ${POLICY}_LIMIT)
endmacro()

# Has _arch_finish() run once the top-level project has been read.
function(_arch_start)
    _arch_get(HAS_STARTED STARTED)
    if(NOT HAS_STARTED)
        _arch_set(STARTED TRUE)
        cmake_language(DEFER DIRECTORY "${CMAKE_SOURCE_DIR}" CALL _arch_finish)
    endif()
endfunction()

# Sets OUT_VAR to where the caller's file has COMMAND(NAME, as <path>:<line>.
function(_arch_find_place OUT_VAR COMMAND NAME)
    file(READ "${CMAKE_CURRENT_LIST_FILE}" TEXT)
    set(LINE 1)
    if("${TEXT}" MATCHES "(^|\n)[ \t]*${COMMAND}[ \t]*\\([ \t\n]*${NAME}[ \t\n)]")
        string(FIND "${TEXT}" "${CMAKE_MATCH_0}" AT)
        string(SUBSTRING "${TEXT}" 0 ${AT} BEFORE)
        string(REGEX MATCHALL "\n" LINES "${BEFORE}${CMAKE_MATCH_1}")
        list(LENGTH LINES LINE)
        math(EXPR LINE "${LINE} + 1")
    endif()
    file(RELATIVE_PATH FILE "${CMAKE_SOURCE_DIR}" "${CMAKE_CURRENT_LIST_FILE}")
    set(${OUT_VAR} "${FILE}:${LINE}" PARENT_SCOPE)
endfunction()

# Sets OUT_VAR to the absolute paths of the files after it.
function(_arch_absolute OUT_VAR)
    set(FILES)
    foreach(FILE IN LISTS ARGN)
        if(NOT "${FILE}" MATCHES "^\\$<")
            cmake_path(ABSOLUTE_PATH FILE BASE_DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}" NORMALIZE)
        endif()
        list(APPEND FILES "${FILE}")
    endforeach()
    set(${OUT_VAR} "${FILES}" PARENT_SCOPE)
endfunction()

# Sets OUT_VAR to the include directories of the headers after DIRS_VAR: those in
# DIRS_VAR that contain them, or else the nearest directory called include above
# each, or the directory of the CMakeLists.txt.
function(_arch_include_dirs OUT_VAR DIRS_VAR)
    set(FOUND)
    foreach(HEADER IN LISTS ARGN)
        set(HEADER_DIR "")
        foreach(DIR IN LISTS ${DIRS_VAR})
            cmake_path(IS_PREFIX DIR "${HEADER}" IS_INSIDE)
            if(IS_INSIDE)
                set(HEADER_DIR "${DIR}")
                break()
            endif()
        endforeach()
        if("${HEADER_DIR}" STREQUAL "" AND NOT "${${DIRS_VAR}}" STREQUAL "")
            message(FATAL_ERROR "add_subsystem(): ${HEADER} is in none of the INCLUDE_DIRS")
        elseif("${HEADER_DIR}" STREQUAL "" AND "${HEADER}" MATCHES "^(.*/include)/")
            set(HEADER_DIR "${CMAKE_MATCH_1}")
        elseif("${HEADER_DIR}" STREQUAL "")
            set(HEADER_DIR "${CMAKE_CURRENT_SOURCE_DIR}")
            cmake_path(IS_PREFIX HEADER_DIR "${HEADER}" IS_INSIDE)
            if(NOT IS_INSIDE)
                cmake_path(GET HEADER PARENT_PATH HEADER_DIR)
            endif()
        endif()
        list(APPEND FOUND "${HEADER_DIR}")
    endforeach()
    list(REMOVE_DUPLICATES FOUND)
    set(${OUT_VAR} "${FOUND}" PARENT_SCOPE)
endfunction()

# add_subsystem(<name>
#     PURPOSE <sentence>
#     [LIBRARY <library>]
#     [SOURCES <files...>]
#     [PUBLIC_HEADERS <files...>]
#     [SHARED_HEADERS <files...>]
#     [INCLUDE_DIRS <dirs...>]
#     [DEPENDS <names...>]
#     [PRIVATE_DEPENDS <names...>]
# )
#   PURPOSE          what the subsystem is for. If one sentence needs an "and",
#                    it may be two subsystems
#   LIBRARY          the library that it is part of. The first subsystem to name
#                    it creates it, unless the project already has
#   SOURCES          its source files, and its private headers if they are in a
#                    directory that it shares with other subsystems
#   PUBLIC_HEADERS   for anyone who uses the subsystem or its library
#   SHARED_HEADERS   only for the other subsystems of its LIBRARY
#   INCLUDE_DIRS     what those headers are included relative to (default: the
#                    nearest directory above each that is called include, or else
#                    the current source directory)
#   DEPENDS          what its headers and sources may use
#   PRIVATE_DEPENDS  what only its sources and private headers may use
#
# Defines a library target called <name>: a static one, or an INTERFACE one if it
# has no SOURCES. Dependencies are other subsystems, their libraries, or any other
# target. Using a LIBRARY only gives access to its PUBLIC_HEADERS. Link to anything
# that isn't a target with target_link_libraries().
#
# LIBRARY gathers its subsystems into one ordinary library, so whatever links to
# it doesn't have to know about them. They are compiled with the options,
# definitions and features that are set on it. If all of them are header-only,
# define it with add_library(<library> INTERFACE) first.
#
# These rules hold for every subsystem unless a policy changes them:
#
#   UNDECLARED_DEPENDENCY   FAIL  it only includes headers of what it depends on
#   PRIVATE_HEADER          FAIL  it doesn't include headers that aren't for it,
#                                 and its own public headers don't lead to
#                                 shared or private ones
#   PARENT_INCLUDE          FAIL  its files don't include anything by a path with ..
#                                 in it or a whole path, which can lead anywhere
#   SELF_CONTAINED_HEADERS  FAIL  its public and shared headers compile on their
#                                 own
#   NO_LOOPS                FAIL  subsystems don't depend on each other in a loop
#   CALL_WITHOUT_HEADER     FAIL  it doesn't declare functions or variables of other
#                                 subsystems itself instead of including a header
#   UNOWNED_HEADER          WARN  headers next to those of several subsystems are
#                                 listed by one of them
#
# So do these limits, which are for every function and type in its files. They are only
# meant to start a second look: arch_policy() can give one function or type a limit of
# its own, with a reason.
#
#   MAX_FUNCTION_LINES        50  WARN  after the one that its body starts on
#                             60  FAIL
#   MAX_FUNCTION_COMPLEXITY   15  FAIL  cognitive complexity, as clang-tidy counts it.
#                                       What macros stand for doesn't count
#   MAX_FUNCTION_NESTING       4  FAIL  conditions, loops and lambdas inside each other
#   MAX_FUNCTION_PARAMETERS    5  FAIL
#   MAX_CLASS_LINES          300  FAIL  a type counts with what is written inside it.
#                                       Structs and unions are types too
#   MAX_CLASS_METHODS         20  FAIL  without constructors and operators. Overloads
#                                       count once
#   MAX_CLASS_FIELDS          15  FAIL  without static ones
#   MAX_INHERITANCE_DEPTH      3  FAIL  classes above it, as far as they are in the
#                                       project
#
# Other headers are private to the subsystem that has files in their directory,
# or in the nearest one above it.
function(add_subsystem NAME)
    cmake_parse_arguments(PARSE_ARGV 1 ARG "" "LIBRARY;PURPOSE"
        "SOURCES;PUBLIC_HEADERS;SHARED_HEADERS;INCLUDE_DIRS;DEPENDS;PRIVATE_DEPENDS")
    set(CALL "add_subsystem(${NAME})")
    if(DEFINED ARG_UNPARSED_ARGUMENTS)
        message(FATAL_ERROR "${CALL}: unknown arguments: ${ARG_UNPARSED_ARGUMENTS}")
    elseif("${ARG_PURPOSE}" STREQUAL "")
        message(FATAL_ERROR "${CALL} needs a PURPOSE: one sentence that says what it is for")
    elseif(NOT ARG_SOURCES AND NOT ARG_PUBLIC_HEADERS AND NOT ARG_SHARED_HEADERS)
        message(FATAL_ERROR "${CALL} has no SOURCES or headers")
    elseif(ARG_SHARED_HEADERS AND NOT ARG_LIBRARY)
        message(FATAL_ERROR "${CALL}: SHARED_HEADERS are for the other subsystems of a LIBRARY, but it has none")
    elseif(ARG_PRIVATE_DEPENDS AND NOT ARG_SOURCES)
        message(FATAL_ERROR "${CALL}: PRIVATE_DEPENDS are for its SOURCES, but it has none")
    elseif(TARGET ${NAME})
        message(FATAL_ERROR "${CALL}: there already is a target called ${NAME}")
    endif()

    _arch_absolute(SOURCES ${ARG_SOURCES})
    _arch_absolute(PUBLIC_HEADERS ${ARG_PUBLIC_HEADERS})
    _arch_absolute(SHARED_HEADERS ${ARG_SHARED_HEADERS})
    _arch_absolute(INCLUDE_DIRS ${ARG_INCLUDE_DIRS})
    _arch_include_dirs(PUBLIC_DIRS INCLUDE_DIRS ${PUBLIC_HEADERS})
    _arch_include_dirs(SHARED_DIRS INCLUDE_DIRS ${SHARED_HEADERS})

    if(SOURCES)
        add_library(${NAME} STATIC ${SOURCES})
        # Compiling doesn't wait for what it depends on, unless that generates
        # files. So one build finds what is wrong with all of them.
        set_target_properties(${NAME} PROPERTIES OPTIMIZE_DEPENDENCIES ON)
        set(VISIBILITY PUBLIC)
        target_link_libraries(${NAME} PRIVATE ${ARG_PRIVATE_DEPENDS})
    else()
        add_library(${NAME} INTERFACE)
        set(VISIBILITY INTERFACE)
    endif()
    target_link_libraries(${NAME} ${VISIBILITY} ${ARG_DEPENDS})
    foreach(DIR IN LISTS PUBLIC_DIRS SHARED_DIRS)
        target_include_directories(${NAME} ${VISIBILITY} "$<BUILD_INTERFACE:${DIR}>")
    endforeach()

    set(LIBRARY "${ARG_LIBRARY}")
    if(LIBRARY)
        if(NOT TARGET ${LIBRARY})
            add_library(${LIBRARY})
            _arch_set("MADE_${LIBRARY}" TRUE)
        endif()
        # Imported targets may only be known in this directory, so they can't
        # wait for _arch_finish().
        foreach(KIND DEPENDS PRIVATE_DEPENDS)
            foreach(USED IN LISTS ARG_${KIND})
                if(TARGET ${USED})
                    get_target_property(IS_IMPORTED ${USED} IMPORTED)
                    if(IS_IMPORTED)
                        _arch_append("LINKED_${NAME}" ${USED})
                        _arch_link(${LIBRARY} ${KIND} ${USED})
                    endif()
                endif()
            endforeach()
        endforeach()
        _arch_append(LIBRARIES ${LIBRARY})
        _arch_append("MEMBERS_${LIBRARY}" ${NAME})
    endif()

    _arch_find_place(PLACE add_subsystem "${NAME}")
    _arch_append(SUBSYSTEMS ${NAME})
    _arch_set("ENFORCED_${NAME}" "${PROJECT_IS_TOP_LEVEL}")
    foreach(KEY PLACE LIBRARY SOURCES PUBLIC_HEADERS SHARED_HEADERS PUBLIC_DIRS)
        _arch_set("${KEY}_${NAME}" "${${KEY}}")
    endforeach()
    foreach(KEY PURPOSE DEPENDS PRIVATE_DEPENDS)
        _arch_set("${KEY}_${NAME}" "${ARG_${KEY}}")
    endforeach()
    foreach(USED IN LISTS ARG_DEPENDS ARG_PRIVATE_DEPENDS)
        if(TARGET ${USED})
            _arch_set("IS_TARGET_${USED}" TRUE)
        endif()
    endforeach()
    _arch_start()
endfunction()

# Links LIBRARY to USED. KIND is DEPENDS or PRIVATE_DEPENDS.
function(_arch_link LIBRARY KIND USED)
    get_target_property(TYPE ${LIBRARY} TYPE)
    if("${TYPE}" STREQUAL "INTERFACE_LIBRARY")
        target_link_libraries(${LIBRARY} INTERFACE ${USED})
    elseif("${KIND}" STREQUAL "DEPENDS")
        target_link_libraries(${LIBRARY} PUBLIC ${USED})
    else()
        target_link_libraries(${LIBRARY} PRIVATE ${USED})
    endif()
endfunction()

# arch_group(<name>
#     [SUBSYSTEMS <names...>]
#     [FILES <patterns...>]
#     [HEADERS <patterns...>]
#     [FUNCTIONS <patterns...>]
# )
#   SUBSYSTEMS  subsystems, or libraries for all of theirs
#   FILES       files of subsystems, by their path in the project
#   HEADERS     headers from anywhere, by how they are included. A pattern
#               without a / matches the name of the file alone
#   FUNCTIONS   functions and variables from anywhere, by their name in the object
#               file, without parameters: malloc, or std::thread::*
#
# Names a part of the project, or something outside it, for arch_policy(). Groups
# may overlap. A * in a pattern matches any number of characters, including /.
#
# These are there already, for what subsystems use directly of the standard library:
#
#   std_heap        malloc() and the like, and new
#   std_io          files and the console, but not snprintf()
#   std_exceptions  throwing them
#   std_threads     threads, and what they wait for
#   std_time        the current time
function(arch_group NAME)
    cmake_parse_arguments(PARSE_ARGV 1 ARG "" "" "SUBSYSTEMS;FILES;HEADERS;FUNCTIONS")
    _arch_get(GROUPS GROUPS)
    if(NOT PROJECT_IS_TOP_LEVEL)
        return()
    elseif(DEFINED ARG_UNPARSED_ARGUMENTS)
        message(FATAL_ERROR "arch_group(${NAME}): unknown arguments: ${ARG_UNPARSED_ARGUMENTS}")
    elseif(NAME IN_LIST GROUPS)
        message(FATAL_ERROR "arch_group(${NAME}): there already is a group called ${NAME}")
    elseif(NAME IN_LIST _ARCH_STD_GROUPS)
        message(FATAL_ERROR "arch_group(${NAME}): CMakeItSo has a group called ${NAME} already")
    elseif(NOT ARG_SUBSYSTEMS AND NOT ARG_FILES AND NOT ARG_HEADERS AND NOT ARG_FUNCTIONS)
        message(FATAL_ERROR "arch_group(${NAME}) is empty")
    endif()
    _arch_append(GROUPS ${NAME})
    foreach(KEY SUBSYSTEMS FILES HEADERS FUNCTIONS)
        _arch_set("GROUP_${NAME}_${KEY}" "${ARG_${KEY}}")
    endforeach()
    _arch_start()
endfunction()

# arch_policy(<scope> <rule> [<arguments...>] <level>
#     [BECAUSE <text>]
#     [INSTEAD <text>]
#     [FINAL]
# )
#   <scope>  GLOBAL, GROUP <name>, SUBSYSTEM <name>, PATHS <pattern>, CLASS <name> or
#            FUNCTION <name>
#   <level>  FAIL  stops the build. Fix the code, or change the policy
#            WARN  is listed at the end of every build, to be fixed or justified
#            INFO  is only counted
#            OFF   turns the rule off
#   BECAUSE  why the project wants this. Findings show it
#   INSTEAD  what to do rather than break it. Findings show it
#   FINAL    narrower policies can't loosen this one
#
# A rule with a number can have two of them with a level each, the lower one first, so
# that it warns before it fails:
#
#   arch_policy(GLOBAL MAX_FUNCTION_COMPLEXITY 10 WARN 15 FAIL)
#
# The rules in the comment above add_subsystem(), and these:
#
#   MAX_DEPENDENCIES <number>  how many subsystems and libraries each may depend
#                              on
#   HEADERS_COMPILE_AS_CXX     public and shared C headers compile as C++ as well
#   NEW_DEPENDENCY             something in DEPENDS or PRIVATE_DEPENDS that wasn't
#                              there in the last measured commit. That is found at
#                              the end of the build, so FAIL is no earlier than WARN
#   NEW_SUBSYSTEM              the same for a whole subsystem, in which case what it
#                              depends on isn't reported separately
#   WRITABLE_GLOBAL            a variable that other files can change
#   HIDDEN_STATE               a static variable that can change, in a file or in a
#                              function. For both, what comes from someone else's
#                              header is left alone
#   LINKS_ALONE                a subsystem links with nothing but what it depends on.
#                              This links a small program for each
#   MAX_PUBLIC_FUNCTIONS <number>  how many functions the public and shared headers
#                              of each may offer, with macros that take arguments, and
#                              methods. Overloads count once. What is in a namespace
#                              called detail, internal or impl doesn't count
#   MAX_API_DENSITY <number>   the same for every 100 lines of the subsystem. One that
#                              offers a lot for its size hides little
#   API_GROWTH                 more public functions than in the last measured commit
#   UNUSED_API                 a public function or type that nothing in the project
#                              mentions outside the subsystem, tests included. Users
#                              of the project may need it, so INFO suits it best
#   EXPOSED_LIBRARY            a library from outside the project in DEPENDS, so that
#                              everyone who uses the subsystem needs it too
#   BOOLEAN_PARAMETER          a function with several parameters, one of them a bool
#   SWAPPABLE_PARAMETERS       a public or shared function with parameters next to each
#                              other that the compiler accepts in the wrong order
#   IGNORABLE_RESULT [<types...>]  a public or shared function that returns one of these
#                              types, if callers can ignore it without the compiler
#                              saying so. Without types it is for bool, std::expected,
#                              std::error_code and names that end in Error, Status or
#                              Result, or _error, _status or _result. They are patterns
#                              for the type as the function has it, without const and
#                              what is in <>, or for what a typedef of the project
#                              stands for
#   OWN_NAMESPACE [<patterns...>]  C++ of a subsystem that isn't in or below a namespace
#                              that fits, which is {library}::{subsystem} without any.
#                              One without a LIBRARY has no {library}:: in it. This is
#                              also for private code, and for using namespace in a
#                              header. main(), extern "C", specialisations, and what
#                              only its own source can see are left alone
#   ERROR_STYLE [RETURNS <types...>] [THROWS <types...>]  how a subsystem reports that
#                              something failed. Both take patterns, or NOTHING, and what
#                              is left out isn't checked.
#                              RETURNS is for public and shared functions that return an
#                              error of another type. Those are the types that
#                              IGNORABLE_RESULT has without any, and all that some
#                              ERROR_STYLE names. A bool is never reported, as it can be
#                              an answer. IGNORABLE_RESULT without types is also for the
#                              ones that RETURNS has.
#                              THROWS is for each throw of another type, private code
#                              included, unless the same function catches it. What derives
#                              from a type that fits is fine. A throw; counts as the type
#                              that was caught, and is fine after catch (...)
#   RAW_OWNERSHIP              new and delete in C++, private code included. A new that goes
#                              straight into a std::unique_ptr or std::shared_ptr is fine,
#                              and so is placement new. For C, there is MAY_NOT_USE std_heap
#   UNDOCUMENTED_POINTER       a field in a type in a public or shared header that refers to
#                              something elsewhere, without a comment of its own: a pointer,
#                              a reference, a std::string_view, a std::span or a
#                              std::reference_wrapper. Fields right below each other can
#                              share one. Static ones and pointers to functions are left
#                              alone
#   PUBLIC_FIELDS              a type in a public header with public fields
#   FOREIGN_WRITE             a subsystem changes the fields of a type that belongs to
#                              another, by assigning to them. In a variable of its own
#                              that is fine
#   MAX_FIELD_USERS <number>   how many other subsystems may use the fields of a type
#   SINGLE_IMPLEMENTATION      an interface with one class that implements it, counting
#                              the ones in tests
#   MAX_COPIED_LINES <number>  how many lines in a row may be the same as in another
#                              place in the subsystems. Blank lines, comments, #include
#                              and the like, and lines with only braces don't count.
#                              Lines that only differ in some of their names, numbers
#                              and texts are the same
#   MAX_ROUTING_COMPLEXITY <percentage> [HELPERS <number>]  how complicated a function may
#                              be that leaves its steps to helpers, which are functions
#                              of its subsystem that only it calls. The limit goes down
#                              in equal steps from that of MAX_FUNCTION_COMPLEXITY to
#                              this percentage of it, which it reaches with that many
#                              helpers (default: 4). With 50% and a limit of 15 it is
#                              13, 11, 9 and then 8. A function that has a limit of its
#                              own with a reason, or none, is left alone
#   COULD_BE_PRIVATE           a function that other files can call, but only its own
#                              does. UNUSED_API is for the public and shared ones
#   ONLY_USED_BY_ONE_CLASS     a function that other files can call, but only the methods
#                              of one class do
#   BELONGS_ELSEWHERE          a public or shared function that only one other subsystem
#                              calls, though several depend on the one that has it
#   NO_FILE_LOOPS              source files that use each other in a loop. A source and
#                              the header of the same name count as one, if their paths
#                              only differ after /src/ or /include/. C goes by the
#                              symbols, and C++ by the #include lines. A loop through
#                              several subsystems is what NO_LOOPS is about, so this
#                              one leaves it out
#   REPEATED_DEFINITION        a type or constant that another file in the subsystems
#                              defines as well, with the same name and contents. So is a
#                              type that has at least half of its fields in common, and
#                              a macro from a header that has another value elsewhere
#   UNDOCUMENTED_API           a public function or type without a comment in its header:
#                              right before it, on the same line, or before the
#                              declarations that it is grouped with. One without any
#                              words doesn't count
#   PUBLIC_NAMES <patterns...>           what functions, types and variables in public
#                              and shared headers are called, with their namespaces.
#                              Members of a class belong to that
#   PUBLIC_CONSTANT_NAMES <patterns...>  the same for macros, enumerators that aren't in
#                              an enum class or a class, and const variables. Macros
#                              that stand for nothing, such as include guards, are free
#   FILE_NAMES <patterns...>             the names of source files and headers
#   SOURCE_PATHS <patterns...>           where source files are, relative to the project
#   PUBLIC_HEADER_PATHS <patterns...>    the same for public headers
#   PRIVATE_HEADER_PATHS <patterns...>   the same for shared and private ones. A header
#                              that isn't in or below a directory with files of a
#                              subsystem belongs to none, so no rule is about it
#   LAYERS <groups...>         each group may only use itself and those after it.
#                              Only GLOBAL
#   MAY_NOT_USE <names...>     what the scope may not use: groups, subsystems or
#                              libraries
#   MAY_NOT_REACH <names...>   the same, also through the other subsystems that it
#                              calls. It goes by file, as the linker does: using one
#                              function of a file leads to all that the file uses
#   MAY_ONLY_USE <names...>    the only things that the scope may use, apart from
#                              itself. Headers in no group or subsystem are left
#                              alone
#   ONLY_USED_BY <names...>    the only ones, apart from itself, that may use the
#                              scope. Not GLOBAL
#   MAY_USE <names...>         an exception to the MAY_NOT_USE, MAY_NOT_REACH,
#                              MAY_ONLY_USE and LAYERS policies of a wider scope. It
#                              has no level, needs BECAUSE, and can't be GLOBAL
#
# NO_LOOPS can only be GLOBAL. For the rules with one value, the narrowest scope
# wins, and the strictest group if a subsystem is in several. A narrower policy
# can always be stricter, but needs BECAUSE to be looser. So does a GLOBAL one that is
# looser than what holds without it.
#
# PATHS is for the files that match <pattern>, in subsystems or outside them. It is
# relative to the project, and names a file, or ends in *, which stands for anything, also
# a /. Only the rules that hold outside subsystems can be set like this, as the others are
# about a subsystem as a whole, or about who may use what. Of several patterns the longest
# wins, over SUBSYSTEM as well. A looser one needs BECAUSE, compared with each subsystem
# that it can match files of, and with wider patterns:
#
#   arch_policy(PATHS test/* MAX_FUNCTION_LINES OFF BECAUSE "a test is one long scenario")
#
# These can also be for one FUNCTION, or for one CLASS and all its methods:
# MAX_FUNCTION_..., MAX_ROUTING_COMPLEXITY, BOOLEAN_PARAMETER, SWAPPABLE_PARAMETERS,
# IGNORABLE_RESULT, RAW_OWNERSHIP. And these for one CLASS, which can be a struct or union
# as well: MAX_CLASS_..., MAX_INHERITANCE_DEPTH, PUBLIC_FIELDS, FOREIGN_WRITE,
# MAX_FIELD_USERS, SINGLE_IMPLEMENTATION, UNDOCUMENTED_POINTER. The name can have some or
# all of its scope in front, as in Decoder::read. Without that, it is for each one that is
# called so. A policy for something that isn't there is reported.
#
# Where a rule has patterns, one of them has to fit. A * stands for anything, also a /,
# and these for what they say:
#
#   {subsystem} {SUBSYSTEM} {Subsystem}  the subsystem's name, as it is, as CARD_SETUP or
#                                        as CardSetup
#   {library} {LIBRARY} {Library}        the same for its LIBRARY, or for the subsystem
#                                        itself if it has none
#   {lower_case} {UPPER_CASE} {camelBack} {CamelCase}  any name that is written so
#
#   arch_policy(GLOBAL PUBLIC_NAMES "{subsystem}_{lower_case}" WARN)       # C
#   arch_policy(GLOBAL PUBLIC_NAMES "{library}::{subsystem}::*" WARN)      # C++
#   arch_policy(GLOBAL PUBLIC_HEADER_PATHS "*/include/{library}/*" FAIL)
#   arch_policy(GLOBAL ERROR_STYLE RETURNS bool "*_status" THROWS NOTHING WARN)
#
# Nobody can tell which patterns are stricter, so a narrower policy with other ones needs
# BECAUSE. How names inside the subsystems are written is up to clang-tidy's
# readability-identifier-naming.
#
# Headers count as used by the files that include them directly. What those
# include in turn doesn't count. Functions count as used by the files whose objects
# refer to them, so what the optimizer has removed doesn't.
#
# The rules about who calls a function go by the source instead: MAX_ROUTING_COMPLEXITY,
# COULD_BE_PRIVATE, ONLY_USED_BY_ONE_CLASS and BELONGS_ELSEWHERE. They leave out virtual
# functions, and any whose address is taken, as nobody can tell what calls those. The two
# in the middle also leave out a function that any other file of the project mentions,
# such as a test.
#
# The rules about functions and variables need objdump, which comes with the compiler.
# Those about public functions and names, namespaces and types need Universal Ctags, and so
# does REPEATED_DEFINITION. The limits for functions need clang-tidy, whatever the
# compiler is, and SWAPPABLE_PARAMETERS needs both. FOREIGN_WRITE, MAX_FIELD_USERS,
# IGNORABLE_RESULT, RAW_OWNERSHIP, the THROWS of ERROR_STYLE and the rules about who calls a
# function also need clang-query. If one isn't there, a warning says so.
function(arch_policy SCOPE)
    if(NOT PROJECT_IS_TOP_LEVEL)
        return()
    endif()
    set(REST ${ARGN})
    set(NAME "")
    if("${SCOPE}" MATCHES "^(GROUP|SUBSYSTEM|PATHS|CLASS|FUNCTION)$")
        list(POP_FRONT REST NAME)
    elseif(NOT "${SCOPE}" STREQUAL "GLOBAL")
        message(FATAL_ERROR "arch_policy(${SCOPE}): the scope has to be GLOBAL, or GROUP, SUBSYSTEM, PATHS, CLASS or FUNCTION with a name")
    endif()
    if("${SCOPE}" STREQUAL "PATHS")
        string(REGEX REPLACE "^([.]/)+" "" NAME "${NAME}")
        set(NEXT "")
        # A list that only has OFF is false to if(), so compare the text.
        if(NOT "${REST}" STREQUAL "")
            list(GET REST 0 NEXT)
        endif()
        _arch_check_pattern("arch_policy(PATHS ${NAME})" "${NAME}" "${NEXT}")
    endif()
    list(POP_FRONT REST RULE)
    string(REPLACE ";" " " CALL "arch_policy(${SCOPE};${NAME};${RULE})")
    string(REPLACE "  " " " CALL "${CALL}")
    if(NOT "${RULE}" IN_LIST _ARCH_VALUE_RULES AND NOT "${RULE}" IN_LIST _ARCH_USE_RULES)
        list(JOIN _ARCH_VALUE_RULES " " KNOWN)
        list(JOIN _ARCH_USE_RULES " " KNOWN_USE)
        message(FATAL_ERROR "${CALL}: there is no such rule. There are: ${KNOWN} ${KNOWN_USE}")
    elseif("${SCOPE}" STREQUAL "PATHS" AND NOT "${RULE}" IN_LIST _ARCH_ANYWHERE_RULES)
        set(ABOUT "a subsystem as a whole")
        if("${RULE}" IN_LIST _ARCH_USE_RULES)
            set(ABOUT "who may use what")
        endif()
        list(JOIN _ARCH_ANYWHERE_RULES " " KNOWN)
        message(FATAL_ERROR "${CALL}: ${RULE} is about ${ABOUT}, so it can't be for PATHS. These can: ${KNOWN}")
    elseif("${RULE}" IN_LIST _ARCH_GLOBAL_RULES AND NOT "${SCOPE}" STREQUAL "GLOBAL")
        message(FATAL_ERROR "${CALL}: ${RULE} can only be GLOBAL")
    elseif("${RULE}" IN_LIST _ARCH_SCOPED_RULES AND "${SCOPE}" STREQUAL "GLOBAL")
        message(FATAL_ERROR "${CALL}: ${RULE} needs a GROUP or a SUBSYSTEM")
    elseif("${SCOPE}" MATCHES "^(CLASS|FUNCTION)$"
           AND NOT "${RULE}" IN_LIST _ARCH_${SCOPE}_RULES)
        list(JOIN _ARCH_${SCOPE}_RULES " " KNOWN)
        message(FATAL_ERROR "${CALL}: ${RULE} can't be for a ${SCOPE}. These can: ${KNOWN}")
    endif()

    # From the first of these on, the arguments are options.
    set(FIRST 2)
    if(NOT "${SCOPE}" STREQUAL "GLOBAL")
        set(FIRST 3)
    endif()
    cmake_parse_arguments(PARSE_ARGV ${FIRST} ARG "FINAL" "BECAUSE;INSTEAD;HELPERS" "")
    set(ARGUMENTS ${ARG_UNPARSED_ARGUMENTS})
    set(HELPERS "${ARG_HELPERS}")
    if("${RULE}" STREQUAL "MAX_ROUTING_COMPLEXITY")
        if("${HELPERS}" STREQUAL "")
            set(HELPERS ${_ARCH_DEFAULT_HELPERS})
        endif()
        if(NOT "${HELPERS}" MATCHES "^[1-9][0-9]*$")
            message(FATAL_ERROR "${CALL}: HELPERS needs a number above 0")
        endif()
    elseif(NOT "${HELPERS}" STREQUAL "")
        message(FATAL_ERROR "${CALL}: HELPERS is only for MAX_ROUTING_COMPLEXITY")
    endif()
    set(LEVEL FAIL)
    if("${RULE}" STREQUAL "MAY_USE")
        if("${ARG_BECAUSE}" STREQUAL "")
            message(FATAL_ERROR "${CALL} needs BECAUSE, as it is an exception")
        endif()
    else()
        list(POP_BACK ARGUMENTS LEVEL)
        if(NOT "${LEVEL}" MATCHES "^(FAIL|WARN|INFO|OFF)$")
            message(FATAL_ERROR "${CALL} has to end in FAIL, WARN, INFO or OFF, before BECAUSE, INSTEAD and FINAL")
        endif()
    endif()

    list(LENGTH ARGUMENTS COUNT)
    set(HARD_LEVEL "")
    set(HARD_LIMIT "")
    if("${RULE}" MATCHES "^MAX_")
        if("${RULE}" STREQUAL "MAX_ROUTING_COMPLEXITY" AND COUNT GREATER 0)
            foreach(ARGUMENT IN LISTS ARGUMENTS)
                if(NOT "${ARGUMENT}" MATCHES "^(([1-9][0-9]?|100)%|INFO|WARN)$")
                    message(FATAL_ERROR "${CALL} needs a percentage of MAX_FUNCTION_COMPLEXITY, such as 50%")
                endif()
            endforeach()
            string(REPLACE "%" "" ARGUMENTS "${ARGUMENTS}")
        endif()
        if("${LEVEL}" STREQUAL "OFF" AND COUNT EQUAL 0)
            set(ARGUMENTS 0)
        elseif("${ARGUMENTS};${LEVEL}" MATCHES "^[0-9]+;(INFO;[0-9]+;(WARN|FAIL)|WARN;[0-9]+;FAIL)$")
            _arch_read_levels(TWO ${ARGUMENTS} ${LEVEL})
            if(NOT TWO_LIMIT LESS TWO_HARD_LIMIT)
                message(FATAL_ERROR "${CALL}: the number for ${TWO_HARD_LEVEL} has to be higher than the one for ${TWO_LEVEL}")
            endif()
            set(ARGUMENTS "${TWO_LIMIT}")
            set(LEVEL "${TWO_LEVEL}")
            set(HARD_LEVEL "${TWO_HARD_LEVEL}")
            set(HARD_LIMIT "${TWO_HARD_LIMIT}")
        elseif(NOT "${ARGUMENTS}" MATCHES "^[0-9]+$")
            message(FATAL_ERROR "${CALL} needs one number, or two with a level each, the lower one first, such as 50 WARN 60 FAIL")
        endif()
    elseif("${RULE}" IN_LIST _ARCH_PATTERN_RULES)
        if("${RULE}" STREQUAL "ERROR_STYLE" AND (COUNT GREATER 0 OR NOT "${LEVEL}" STREQUAL "OFF"))
            _arch_split_style(STYLE ${ARGUMENTS})
            if(NOT "${STYLE_OTHER}" STREQUAL "")
                message(FATAL_ERROR "${CALL}: types have to come after RETURNS or THROWS: ${STYLE_OTHER}")
            elseif("${STYLE_RETURNS}" STREQUAL "" AND "${STYLE_THROWS}" STREQUAL "")
                message(FATAL_ERROR "${CALL} needs RETURNS or THROWS, or both, with types or NOTHING")
            endif()
            # The same whichever of them comes first.
            set(ARGUMENTS)
            foreach(PART RETURNS THROWS)
                if("NOTHING" IN_LIST STYLE_${PART} AND NOT "${STYLE_${PART}}" STREQUAL "NOTHING")
                    message(FATAL_ERROR "${CALL}: ${PART} has NOTHING, so it can't have types as well")
                elseif("${PART}" IN_LIST STYLE_EMPTY)
                    message(FATAL_ERROR "${CALL}: ${PART} needs types, or NOTHING")
                elseif(NOT "${STYLE_${PART}}" STREQUAL "")
                    list(APPEND ARGUMENTS ${PART} ${STYLE_${PART}})
                endif()
            endforeach()
        elseif(COUNT EQUAL 0 AND NOT "${LEVEL}" STREQUAL "OFF")
            if(NOT DEFINED "_ARCH_PATTERNS_${RULE}")
                message(FATAL_ERROR "${CALL} needs at least one pattern")
            endif()
            set(ARGUMENTS "${_ARCH_PATTERNS_${RULE}}")
        endif()
        _arch_name_pattern(IGNORED UNKNOWN "" "" ${ARGUMENTS})
        if(NOT "${UNKNOWN}" STREQUAL "")
            message(FATAL_ERROR "${CALL}: there is no ${UNKNOWN}. There are {subsystem}, {library}, {lower_case}, {UPPER_CASE}, {camelBack} and {CamelCase}")
        endif()
    elseif("${RULE}" STREQUAL "LAYERS" AND COUNT LESS 2)
        message(FATAL_ERROR "${CALL} needs at least two groups")
    elseif("${RULE}" IN_LIST _ARCH_USE_RULES AND COUNT EQUAL 0)
        message(FATAL_ERROR "${CALL} needs at least one name")
    elseif("${RULE}" IN_LIST _ARCH_VALUE_RULES AND COUNT GREATER 0)
        message(FATAL_ERROR "${CALL}: unknown arguments: ${ARGUMENTS}")
    endif()

    if("${RULE}" IN_LIST _ARCH_VALUE_RULES)
        _arch_get(EXISTING "SET_${SCOPE}_${NAME}_${RULE}")
        if(EXISTING)
            message(FATAL_ERROR "${CALL} has already been set")
        endif()
    endif()
    _arch_get(NUMBER POLICY_COUNT)
    math(EXPR NUMBER "${NUMBER} + 1")
    _arch_set(POLICY_COUNT ${NUMBER})
    if("${RULE}" IN_LIST _ARCH_VALUE_RULES)
        _arch_set("SET_${SCOPE}_${NAME}_${RULE}" ${NUMBER})
    endif()
    set(LIMIT "${ARGUMENTS}")
    foreach(KEY SCOPE NAME RULE ARGUMENTS ${_ARCH_LEVEL_KEYS} CALL)
        _arch_set("POLICY_${NUMBER}_${KEY}" "${${KEY}}")
    endforeach()
    foreach(KEY BECAUSE INSTEAD FINAL)
        _arch_set("POLICY_${NUMBER}_${KEY}" "${ARG_${KEY}}")
    endforeach()
    if("${SCOPE}" MATCHES "^(CLASS|FUNCTION)$")
        _arch_escape(PATTERN "${NAME}")
        _arch_find_place(PLACE arch_policy "${SCOPE}[ \t\n]+${PATTERN}[ \t\n]+${RULE}")
        _arch_set("POLICY_${NUMBER}_PLACE" "${PLACE}")
        _arch_append(NARROW_POLICIES ${NUMBER})
    elseif("${SCOPE}" STREQUAL "PATHS")
        _arch_append(PATH_POLICIES ${NUMBER})
    endif()
    _arch_start()
endfunction()

# Sets <PREFIX>_RETURNS and <PREFIX>_THROWS to what an ERROR_STYLE policy with the
# arguments after it has there, <PREFIX>_EMPTY to those of them without any types, and
# <PREFIX>_OTHER to what belongs to neither.
macro(_arch_split_style PREFIX)
    cmake_parse_arguments(${PREFIX} "" "" "RETURNS;THROWS" ${ARGN})
    set(${PREFIX}_OTHER "${${PREFIX}_UNPARSED_ARGUMENTS}")
    set(${PREFIX}_EMPTY "${${PREFIX}_KEYWORDS_MISSING_VALUES}")
endmacro()

# Sets OUT_VAR to a matcher of clang-query for the types after it, which can be patterns or
# NOTHING, and for classes that derive from them.
function(_arch_match_thrown OUT_VAR)
    if("${ARGN}" STREQUAL "NOTHING")
        set(${OUT_VAR} "unless(anything())" PARENT_SCOPE)
        return()
    endif()
    set(NAMES)
    foreach(TYPE IN LISTS ARGN)
        if("${TYPE}" MATCHES "[*{]")
            _arch_name_pattern(PATTERN IGNORED "" "" "${TYPE}")
            string(REGEX REPLACE "^.(.*).$" "\\1" PATTERN "${PATTERN}")
            list(APPEND NAMES "matchesName(\"::${PATTERN}$\")")
        else()
            # Unlike a pattern, this knows about namespaces such as std::__cxx11.
            list(APPEND NAMES "hasName(\"${TYPE}\")")
        endif()
    endforeach()
    list(JOIN NAMES ", " NAMES)
    set(NAMED "namedDecl(anyOf(${NAMES}, unless(anything())))")
    set(${OUT_VAR} "anyOf(cxxRecordDecl(isSameOrDerivedFrom(${NAMED})), enumDecl(${NAMED}))"
        PARENT_SCOPE)
endfunction()

# arch_preset(recommended)
#
# Turns on rules that most projects can use, besides those that always are on:
#
#   FAIL  WRITABLE_GLOBAL, MAX_PUBLIC_FUNCTIONS 25
#   WARN  HIDDEN_STATE, LINKS_ALONE, NEW_DEPENDENCY, NEW_SUBSYSTEM, UNDOCUMENTED_API,
#         MAX_COPIED_LINES 10, MAX_PUBLIC_FUNCTIONS 15, MAX_ROUTING_COMPLEXITY 50%,
#         COULD_BE_PRIVATE, IGNORABLE_RESULT, OWN_NAMESPACE, RAW_OWNERSHIP,
#         NO_FILE_LOOPS
#   INFO  REPEATED_DEFINITION, UNUSED_API, API_GROWTH, EXPOSED_LIBRARY,
#         BOOLEAN_PARAMETER, SINGLE_IMPLEMENTATION, FOREIGN_WRITE,
#         ONLY_USED_BY_ONE_CLASS, BELONGS_ELSEWHERE, SWAPPABLE_PARAMETERS,
#         UNDOCUMENTED_POINTER
#
# It is wider than GLOBAL, so any policy for the same rule replaces it, with BECAUSE if
# it is looser. What depends on the project is left to it: its layers, who may use what,
# and patterns for names and places.
function(arch_preset NAME)
    if(NOT PROJECT_IS_TOP_LEVEL)
        return()
    endif()
    _arch_get(EXISTING PRESET)
    if(ARGC GREATER 1)
        message(FATAL_ERROR "arch_preset(${NAME}): unknown arguments: ${ARGN}")
    elseif(NOT NAME IN_LIST _ARCH_PRESETS)
        list(JOIN _ARCH_PRESETS " " KNOWN)
        message(FATAL_ERROR "arch_preset(${NAME}): there is no such preset. There are: ${KNOWN}")
    elseif(EXISTING)
        message(FATAL_ERROR "arch_preset(${NAME}): there already is arch_preset(${EXISTING})")
    endif()
    _arch_set(PRESET ${NAME})
    foreach(ENTRY IN LISTS _ARCH_PRESET_${NAME})
        string(REGEX MATCH "^([A-Z_]+)=(.+)$" IGNORED "${ENTRY}")
        string(REPLACE "=" ";" HOLDS "${CMAKE_MATCH_2}")
        _arch_set("PRESET_${CMAKE_MATCH_1}" "${HOLDS}")
    endforeach()
    _arch_start()
endfunction()

# arch_script(<name>
#     COMMAND <command> [<arguments...>]
#     [DEPENDS <files...>]
# )
#   COMMAND  runs in the project's directory
#   DEPENDS  files that it reads, apart from those of the subsystems. It runs again
#            when any of them changes
#
# Adds a check of the project's own to every build. It prints its findings like a
# compiler does, with any explanation on indented lines after each:
#
#   <path>:<line>: <error, warning or note>: <text> [<rule>]
#
# An error stops the build, and a warning can be accepted like any other. To accept
# one, its subject is the path and its value is the text. A command that fails without
# printing a finding counts as an error.
function(arch_script NAME)
    cmake_parse_arguments(PARSE_ARGV 1 ARG "" "" "COMMAND;DEPENDS")
    _arch_get(SCRIPTS SCRIPTS)
    if(NOT PROJECT_IS_TOP_LEVEL)
        return()
    elseif(DEFINED ARG_UNPARSED_ARGUMENTS)
        message(FATAL_ERROR "arch_script(${NAME}): unknown arguments: ${ARG_UNPARSED_ARGUMENTS}")
    elseif(NOT "${NAME}" MATCHES "^[A-Za-z0-9_.-]+$")
        message(FATAL_ERROR "arch_script(${NAME}): the name can only have letters, digits, _, . and -")
    elseif(NAME IN_LIST SCRIPTS)
        message(FATAL_ERROR "arch_script(${NAME}): there already is a check called ${NAME}")
    elseif(NOT ARG_COMMAND)
        message(FATAL_ERROR "arch_script(${NAME}) needs a COMMAND")
    endif()
    _arch_append(SCRIPTS ${NAME})
    _arch_absolute(DEPENDS ${ARG_DEPENDS})
    _arch_set("SCRIPT_${NAME}_COMMAND" "${ARG_COMMAND}")
    _arch_set("SCRIPT_${NAME}_DEPENDS" "${DEPENDS}")
    _arch_start()
endfunction()

# ---- Gathering the libraries -------------------------------------------------

# Puts the objects and requirements of the subsystems in LIBRARY.
function(_arch_gather LIBRARY)
    _arch_get(MEMBERS "MEMBERS_${LIBRARY}")
    get_target_property(LIBRARY_TYPE ${LIBRARY} TYPE)
    get_target_property(IS_PIC ${LIBRARY} POSITION_INDEPENDENT_CODE)
    set(HAS_OBJECTS FALSE)
    foreach(MEMBER IN LISTS MEMBERS)
        get_target_property(TYPE ${MEMBER} TYPE)
        _arch_get(PUBLIC_HEADERS "PUBLIC_HEADERS_${MEMBER}")
        _arch_get(PUBLIC_DIRS "PUBLIC_DIRS_${MEMBER}")

        # First what the subsystem adds to the library, before it gets the
        # library's own settings.
        set(VISIBILITY PUBLIC)
        if("${LIBRARY_TYPE}" STREQUAL "INTERFACE_LIBRARY")
            set(VISIBILITY INTERFACE)
            if(NOT "${TYPE}" STREQUAL "INTERFACE_LIBRARY")
                message(FATAL_ERROR "${LIBRARY} is an INTERFACE library, but its subsystem ${MEMBER} has SOURCES")
            endif()
        elseif(NOT "${TYPE}" STREQUAL "INTERFACE_LIBRARY")
            set(HAS_OBJECTS TRUE)
            target_sources(${LIBRARY} PRIVATE "$<TARGET_OBJECTS:${MEMBER}>")
        endif()
        if(PUBLIC_HEADERS)
            target_sources(${LIBRARY} ${VISIBILITY}
                FILE_SET HEADERS BASE_DIRS ${PUBLIC_DIRS} FILES ${PUBLIC_HEADERS})
        endif()
        _arch_gather_links(${LIBRARY} ${MEMBER})
        foreach(KIND OPTIONS DEFINITIONS FEATURES)
            string(TOLOWER "${KIND}" COMMAND)
            get_target_property(OF_MEMBER ${MEMBER} INTERFACE_COMPILE_${KIND})
            get_target_property(OF_LIBRARY ${LIBRARY} COMPILE_${KIND})
            get_target_property(OF_LIBRARY_USERS ${LIBRARY} INTERFACE_COMPILE_${KIND})
            if(OF_LIBRARY AND NOT "${TYPE}" STREQUAL "INTERFACE_LIBRARY")
                cmake_language(CALL target_compile_${COMMAND} ${MEMBER} PRIVATE ${OF_LIBRARY})
            endif()
            if(OF_LIBRARY_USERS)
                cmake_language(CALL target_compile_${COMMAND}
                    ${MEMBER} INTERFACE ${OF_LIBRARY_USERS})
            endif()
            if(OF_MEMBER)
                cmake_language(CALL target_compile_${COMMAND} ${LIBRARY} INTERFACE ${OF_MEMBER})
            endif()
        endforeach()
        get_target_property(LINK_OPTIONS ${LIBRARY} LINK_OPTIONS)
        if(LINK_OPTIONS)
            # Such as --coverage, which a test of the subsystem alone needs.
            target_link_options(${MEMBER} INTERFACE ${LINK_OPTIONS})
        endif()
        if("${LIBRARY_TYPE}" MATCHES "^(SHARED|MODULE)_LIBRARY$" OR IS_PIC)
            set_target_properties(${MEMBER} PROPERTIES POSITION_INDEPENDENT_CODE ON)
        endif()
    endforeach()
    _arch_get(IS_OURS "MADE_${LIBRARY}")
    if(IS_OURS AND NOT HAS_OBJECTS)
        message(FATAL_ERROR "All the subsystems of ${LIBRARY} are header-only. Add add_library(${LIBRARY} INTERFACE) before the first one.")
    endif()
endfunction()

# Links LIBRARY to what MEMBER links to outside of it.
function(_arch_gather_links LIBRARY MEMBER)
    _arch_get(MEMBERS "MEMBERS_${LIBRARY}")
    _arch_get(LINKED "LINKED_${MEMBER}")
    get_target_property(OF_USERS ${MEMBER} INTERFACE_LINK_LIBRARIES)
    get_target_property(OF_MEMBER ${MEMBER} LINK_LIBRARIES)
    foreach(KIND DEPENDS PRIVATE_DEPENDS)
        set(USED_VAR OF_MEMBER)
        if("${KIND}" STREQUAL "DEPENDS")
            set(USED_VAR OF_USERS)
        endif()
        if(NOT ${USED_VAR})
            continue()
        endif()
        foreach(USED IN LISTS ${USED_VAR})
            # The markers are how CMake remembers which directory linked it.
            if("${USED}" MATCHES "^(::@|\\$<LINK_ONLY:)" OR USED IN_LIST MEMBERS
               OR USED IN_LIST LINKED)
                continue()
            endif()
            _arch_get(USED_LIBRARY "LIBRARY_${USED}")
            if(USED_LIBRARY)
                set(USED "${USED_LIBRARY}")
            endif()
            list(APPEND LINKED "${USED}")
            _arch_link(${LIBRARY} ${KIND} "${USED}")
        endforeach()
    endforeach()
endfunction()

# ---- Working out the policies ------------------------------------------------

# Sets OUT_VAR to the subsystems that the names after it stand for.
function(_arch_expand OUT_VAR)
    _arch_get(SUBSYSTEMS SUBSYSTEMS)
    set(FOUND)
    foreach(NAME IN LISTS ARGN)
        if(NAME IN_LIST SUBSYSTEMS)
            list(APPEND FOUND ${NAME})
        else()
            _arch_get(MEMBERS "MEMBERS_${NAME}")
            list(APPEND FOUND ${MEMBERS})
        endif()
    endforeach()
    list(REMOVE_DUPLICATES FOUND)
    set(${OUT_VAR} "${FOUND}" PARENT_SCOPE)
endfunction()

# Sets <PREFIX>_SUBSYSTEMS to the subsystems that the names after PREFIX stand
# for, and <PREFIX>_FILES and <PREFIX>_HEADERS to regular expressions for their
# files and headers, or nothing. The names are groups, subsystems or libraries.
# <PREFIX>_HEADERS also has their functions, written as ()<name>.
function(_arch_resolve CALL PREFIX)
    _arch_get(GROUPS GROUPS)
    _arch_get(SUBSYSTEMS SUBSYSTEMS)
    _arch_get(LIBRARIES LIBRARIES)
    set(NAMES)
    set(FILES "")
    set(NAMED "")
    set(PATHS "")
    set(FUNCTIONS "")
    foreach(NAME IN LISTS ARGN)
        if(NOT NAME IN_LIST GROUPS)
            if(NOT NAME IN_LIST SUBSYSTEMS AND NOT NAME IN_LIST LIBRARIES)
                message(FATAL_ERROR "${CALL}: ${NAME} is not a group, subsystem or library")
            endif()
            list(APPEND NAMES ${NAME})
            continue()
        endif()
        _arch_get(GROUP_SUBSYSTEMS "GROUP_${NAME}_SUBSYSTEMS")
        list(APPEND NAMES ${GROUP_SUBSYSTEMS})
        _arch_get(PATTERNS "GROUP_${NAME}_FILES")
        foreach(PATTERN IN LISTS PATTERNS)
            _arch_escape(PATTERN "${PATTERN}")
            string(REPLACE "*" "[^|]*" PATTERN "${PATTERN}")
            string(APPEND FILES "|${PATTERN}")
        endforeach()
        _arch_get(PATTERNS "GROUP_${NAME}_HEADERS")
        foreach(PATTERN IN LISTS PATTERNS)
            _arch_escape(ESCAPED "${PATTERN}")
            string(REPLACE "*" "[^|]*" ESCAPED "${ESCAPED}")
            if("${PATTERN}" MATCHES "/")
                string(APPEND PATHS "|${ESCAPED}")
            else()
                string(APPEND NAMED "|${ESCAPED}")
            endif()
        endforeach()
        _arch_get(PATTERNS "GROUP_${NAME}_FUNCTIONS")
        foreach(PATTERN IN LISTS PATTERNS)
            _arch_escape(PATTERN "${PATTERN}")
            string(REPLACE "*" ".*" PATTERN "${PATTERN}")
            string(APPEND FUNCTIONS "|${PATTERN}")
        endforeach()
    endforeach()
    _arch_expand(FOUND ${NAMES})
    set(HEADERS "")
    if(NAMED)
        string(SUBSTRING "${NAMED}" 1 -1 NAMED)
        string(APPEND HEADERS "|[|/](${NAMED})$")
    endif()
    if(PATHS)
        string(SUBSTRING "${PATHS}" 1 -1 PATHS)
        string(APPEND HEADERS "|[|](${PATHS})$")
    endif()
    if(FUNCTIONS)
        # The files that use them are compared with the same expression.
        string(SUBSTRING "${FUNCTIONS}" 1 -1 FUNCTIONS)
        string(APPEND HEADERS "|^[(][)](${FUNCTIONS})$")
    endif()
    foreach(KIND FILES HEADERS)
        if(${KIND})
            string(SUBSTRING "${${KIND}}" 1 -1 ${KIND})
        endif()
    endforeach()
    set(${PREFIX}_SUBSYSTEMS "${FOUND}" PARENT_SCOPE)
    set(${PREFIX}_FILES "${FILES}" PARENT_SCOPE)
    set(${PREFIX}_HEADERS "${HEADERS}" PARENT_SCOPE)
endfunction()

# Sets OUT_VAR to a regular expression for headers, written as
# <subsystem>|<path>|<how it is included>. The last arguments are subsystems.
function(_arch_used_pattern OUT_VAR FILES HEADERS)
    set(PARTS "")
    if(ARGN)
        list(JOIN ARGN "|" NAMES)
        string(APPEND PARTS "|^(${NAMES})[|]")
    endif()
    if(NOT "${FILES}" STREQUAL "")
        string(APPEND PARTS "|^[^|]*[|](${FILES})[|]")
    endif()
    if(NOT "${HEADERS}" STREQUAL "")
        string(APPEND PARTS "|${HEADERS}")
    endif()
    if(PARTS)
        string(SUBSTRING "${PARTS}" 1 -1 PARTS)
    endif()
    set(${OUT_VAR} "${PARTS}" PARENT_SCOPE)
endfunction()

# Adds the std_... groups that a policy names. The others would count as something
# with a name for MAY_ONLY_USE.
function(_arch_add_std_groups)
    _arch_get(COUNT POLICY_COUNT)
    set(NUMBER 1)
    while(NUMBER LESS_EQUAL COUNT)
        _arch_get(NAME "POLICY_${NUMBER}_NAME")
        _arch_get(ARGUMENTS "POLICY_${NUMBER}_ARGUMENTS")
        foreach(GROUP IN LISTS NAME ARGUMENTS)
            _arch_get(GROUPS GROUPS)
            if(GROUP IN_LIST _ARCH_STD_GROUPS AND NOT GROUP IN_LIST GROUPS)
                _arch_append(GROUPS ${GROUP})
                _arch_set("GROUP_${GROUP}_FUNCTIONS" "${_ARCH_FUNCTIONS_${GROUP}}")
            endif()
        endforeach()
        math(EXPR NUMBER "${NUMBER} + 1")
    endwhile()
endfunction()

# Stops with a usage error if a group or policy names something that isn't there.
function(_arch_check_names)
    _arch_add_std_groups()
    _arch_get(GROUPS GROUPS)
    _arch_get(SUBSYSTEMS SUBSYSTEMS)
    _arch_get(LIBRARIES LIBRARIES)
    foreach(GROUP IN LISTS GROUPS)
        if(GROUP IN_LIST SUBSYSTEMS OR GROUP IN_LIST LIBRARIES)
            message(FATAL_ERROR "arch_group(${GROUP}): there also is a subsystem or library called ${GROUP}")
        endif()
        _arch_get(NAMES "GROUP_${GROUP}_SUBSYSTEMS")
        foreach(NAME IN LISTS NAMES)
            if(NOT NAME IN_LIST SUBSYSTEMS AND NOT NAME IN_LIST LIBRARIES)
                message(FATAL_ERROR "arch_group(${GROUP}): ${NAME} is not a subsystem or library")
            endif()
        endforeach()
    endforeach()
    foreach(SUBSYSTEM IN LISTS SUBSYSTEMS)
        _arch_get(DEPENDS "DEPENDS_${SUBSYSTEM}")
        _arch_get(PRIVATE_DEPENDS "PRIVATE_DEPENDS_${SUBSYSTEM}")
        _arch_get(LIBRARY "LIBRARY_${SUBSYSTEM}")
        foreach(USED IN LISTS DEPENDS PRIVATE_DEPENDS)
            _arch_get(IS_TARGET "IS_TARGET_${USED}")
            if("${USED}" STREQUAL "${SUBSYSTEM}" OR "${USED}" STREQUAL "${LIBRARY}")
                message(FATAL_ERROR "add_subsystem(${SUBSYSTEM}) depends on ${USED}, which it is part of")
            elseif(NOT IS_TARGET AND NOT TARGET ${USED})
                message(FATAL_ERROR "add_subsystem(${SUBSYSTEM}) depends on ${USED}, which is not a subsystem or any other target. Link to anything else with target_link_libraries().")
            endif()
        endforeach()
    endforeach()

    _arch_get(COUNT POLICY_COUNT)
    foreach(NUMBER RANGE 1 ${COUNT})
        if(COUNT EQUAL 0)
            break()
        endif()
        foreach(KEY SCOPE NAME RULE ARGUMENTS CALL)
            _arch_get(${KEY} "POLICY_${NUMBER}_${KEY}")
        endforeach()
        if("${SCOPE}" STREQUAL "GROUP" AND NOT NAME IN_LIST GROUPS)
            message(FATAL_ERROR "${CALL}: there is no group called ${NAME}")
        elseif("${SCOPE}" STREQUAL "SUBSYSTEM" AND NOT NAME IN_LIST SUBSYSTEMS)
            message(FATAL_ERROR "${CALL}: there is no subsystem called ${NAME}")
        endif()
        if("${RULE}" IN_LIST _ARCH_USE_RULES)
            _arch_resolve("${CALL}" USED ${ARGUMENTS})
        endif()
        if("${SCOPE}" STREQUAL "GROUP"
           AND ("${RULE}" IN_LIST _ARCH_VALUE_RULES OR "${RULE}" STREQUAL "MAY_USE"))
            _arch_resolve("${CALL}" GROUP ${NAME})
            if(NOT "${GROUP_FILES}${GROUP_HEADERS}" STREQUAL "")
                message(FATAL_ERROR "${CALL}: ${RULE} is about whole subsystems, but the group ${NAME} has FILES, HEADERS or FUNCTIONS")
            endif()
        endif()
        if("${RULE}" STREQUAL "LAYERS")
            _arch_get(LEVEL "POLICY_${NUMBER}_LEVEL")
            _arch_check_layers("${CALL}" "${LEVEL}" ${ARGUMENTS})
        endif()
    endforeach()
endfunction()

# Stops if a subsystem is in more than one of the layers after LEVEL, or if another
# policy has two of them the other way round.
function(_arch_check_layers CALL LEVEL)
    list(JOIN ARGN " " ORDER)
    set(HIGHER)
    foreach(LAYER IN LISTS ARGN)
        _arch_resolve("${CALL}" LAYER ${LAYER})
        foreach(SUBSYSTEM IN LISTS LAYER_SUBSYSTEMS)
            if(DEFINED LAYER_OF_${SUBSYSTEM})
                message(FATAL_ERROR "${CALL}: ${SUBSYSTEM} is in two layers, ${LAYER_OF_${SUBSYSTEM}} and ${LAYER}")
            endif()
            set(LAYER_OF_${SUBSYSTEM} "${LAYER}")
            if("${LEVEL}" STREQUAL "OFF")
                continue()
            endif()
            foreach(ABOVE IN LISTS HIGHER)
                _arch_get(OTHER "ABOVE_${SUBSYSTEM}_${ABOVE}")
                if(OTHER)
                    message(FATAL_ERROR "arch_policy(GLOBAL LAYERS ${ORDER}) has ${ABOVE} above ${SUBSYSTEM}, but arch_policy(GLOBAL LAYERS ${OTHER}) has them the other way round")
                endif()
                _arch_set("ABOVE_${ABOVE}_${SUBSYSTEM}" "${ORDER}")
            endforeach()
        endforeach()
        list(APPEND HIGHER ${LAYER_SUBSYSTEMS})
    endforeach()
endfunction()

# Sets RULE_<rule>_{RULE,LEVEL,LIMIT,WHY,INSTEAD,IS_FINAL} in the caller, for SUBSYSTEM
# or, if that is empty, for the whole project. Stops if a policy is looser than a
# wider one or the preset without a reason, or than one that is FINAL. Policies for a
# CLASS or a FUNCTION come later, in architectureFunctions.cmake.
function(_arch_find_values SUBSYSTEM)
    _arch_get(GROUPS GROUPS)
    foreach(RULE IN LISTS _ARCH_VALUE_RULES)
        # WIDE is what holds so far, from the widest scope to the narrowest.
        set(HOLDS "${_ARCH_DEFAULT_${RULE}}")
        _arch_get(PRESET_HOLDS "PRESET_${RULE}")
        if(PRESET_HOLDS)
            set(HOLDS "${PRESET_HOLDS}")
        endif()
        _arch_read_levels(WIDE ${HOLDS})
        if("${RULE}" STREQUAL "MAX_ROUTING_COMPLEXITY")
            set(WIDE_HELPERS ${_ARCH_DEFAULT_HELPERS})
        endif()
        set(NUMBER "")
        # A FINAL policy of a wider scope, whether or not it is the one that holds.
        set(FINAL_NUMBER "")
        set(CANDIDATES_GLOBAL "GLOBAL_")
        set(CANDIDATES_GROUP)
        set(CANDIDATES_SUBSYSTEM)
        if(NOT "${SUBSYSTEM}" STREQUAL "")
            set(CANDIDATES_SUBSYSTEM "SUBSYSTEM_${SUBSYSTEM}")
            foreach(GROUP IN LISTS GROUPS)
                _arch_get(NAMES "GROUP_${GROUP}_SUBSYSTEMS")
                _arch_expand(MEMBERS ${NAMES})
                if(SUBSYSTEM IN_LIST MEMBERS)
                    list(APPEND CANDIDATES_GROUP "GROUP_${GROUP}")
                endif()
            endforeach()
        endif()
        foreach(SCOPE GLOBAL GROUP SUBSYSTEM)
            set(BEST "")
            set(SCOPE_FINAL "")
            foreach(CANDIDATE IN LISTS CANDIDATES_${SCOPE})
                _arch_get(FOUND "SET_${CANDIDATE}_${RULE}")
                if(NOT FOUND)
                    continue()
                endif()
                _arch_get(FOUND_FINAL "POLICY_${FOUND}_FINAL")
                if(FOUND_FINAL)
                    set(SCOPE_FINAL ${FOUND})
                endif()
                foreach(KEY IN LISTS _ARCH_LEVEL_KEYS)
                    _arch_get(NEW_${KEY} "POLICY_${FOUND}_${KEY}")
                endforeach()
                _arch_get(BECAUSE "POLICY_${FOUND}_BECAUSE")
                _arch_get(CALL "POLICY_${FOUND}_CALL")
                _arch_is_looser(IS_LOOSER NEW WIDE)
                if(IS_LOOSER AND "${SCOPE}" STREQUAL "GLOBAL")
                    if("${BECAUSE}" STREQUAL "")
                        set(WIDER "what holds without it")
                        if(PRESET_HOLDS)
                            _arch_get(PRESET PRESET)
                            set(WIDER "arch_preset(${PRESET})")
                        endif()
                        message(FATAL_ERROR "${CALL} is looser than ${WIDER}, so it needs BECAUSE")
                    endif()
                elseif(IS_LOOSER)
                    set(IS_LOOSER_THAN "is looser than")
                    if("${RULE}" IN_LIST _ARCH_PATTERN_RULES)
                        set(IS_LOOSER_THAN "isn't the same as")
                    endif()
                    if(FINAL_NUMBER)
                        _arch_get(FINAL_CALL "POLICY_${FINAL_NUMBER}_CALL")
                        message(FATAL_ERROR "${CALL} ${IS_LOOSER_THAN} what applies to ${SUBSYSTEM}, which is FINAL with ${FINAL_CALL}")
                    elseif("${BECAUSE}" STREQUAL "")
                        message(FATAL_ERROR "${CALL} ${IS_LOOSER_THAN} what applies more widely, so it needs BECAUSE")
                    endif()
                endif()
                if(NOT "${BEST}" STREQUAL "")
                    if("${RULE}" IN_LIST _ARCH_PATTERN_RULES
                       AND NOT "${NEW_LEVEL}" STREQUAL "OFF" AND NOT "${BEST_LEVEL}" STREQUAL "OFF"
                       AND NOT "${NEW_LIMIT}" STREQUAL "${BEST_LIMIT}")
                        _arch_get(OTHER "POLICY_${BEST}_CALL")
                        message(FATAL_ERROR "${CALL} and ${OTHER} have different patterns for ${SUBSYSTEM}, which is in both groups. Give it a policy of its own.")
                    endif()
                    _arch_is_looser(IS_LOOSER NEW BEST)
                    if(IS_LOOSER)
                        continue()
                    endif()
                endif()
                set(BEST ${FOUND})
                foreach(KEY IN LISTS _ARCH_LEVEL_KEYS)
                    set(BEST_${KEY} "${NEW_${KEY}}")
                endforeach()
            endforeach()
            if(NOT "${BEST}" STREQUAL "")
                set(NUMBER ${BEST})
                foreach(KEY IN LISTS _ARCH_LEVEL_KEYS)
                    set(WIDE_${KEY} "${BEST_${KEY}}")
                endforeach()
            endif()
            # Only now, as the policies of one scope don't bind each other.
            if(NOT "${SCOPE_FINAL}" STREQUAL "")
                set(FINAL_NUMBER ${SCOPE_FINAL})
            endif()
            # The preset leaves them out, so that a GLOBAL policy with others isn't looser.
            if("${WIDE_LIMIT}" STREQUAL "" AND NOT "${WIDE_LEVEL}" STREQUAL "OFF"
               AND DEFINED "_ARCH_PATTERNS_${RULE}")
                set(WIDE_LIMIT "${_ARCH_PATTERNS_${RULE}}")
            endif()
        endforeach()
        _arch_get(BECAUSE "POLICY_${NUMBER}_BECAUSE")
        _arch_get(INSTEAD "POLICY_${NUMBER}_INSTEAD")
        set(RULE_${RULE}_RULE "${RULE}" PARENT_SCOPE)
        foreach(KEY IN LISTS _ARCH_LEVEL_KEYS)
            set(RULE_${RULE}_${KEY} "${WIDE_${KEY}}" PARENT_SCOPE)
        endforeach()
        set(RULE_${RULE}_WHY "${BECAUSE}" PARENT_SCOPE)
        set(RULE_${RULE}_INSTEAD "${INSTEAD}" PARENT_SCOPE)
        set(IS_FINAL FALSE)
        if(FINAL_NUMBER)
            set(IS_FINAL TRUE)
        endif()
        set(RULE_${RULE}_IS_FINAL "${IS_FINAL}" PARENT_SCOPE)
        _arch_get(FINAL_CALL "POLICY_${FINAL_NUMBER}_CALL")
        set(RULE_${RULE}_FINAL_CALL "${FINAL_CALL}" PARENT_SCOPE)
    endforeach()
endfunction()

# Sets OUT_VAR to a regular expression for what SUBSYSTEM may use in spite of a
# policy with this SCOPE, because of a MAY_USE policy with a narrower one.
function(_arch_find_exceptions OUT_VAR SUBSYSTEM SCOPE)
    _arch_get(COUNT POLICY_COUNT)
    set(PATTERN "")
    set(NUMBER 1)
    while(NUMBER LESS_EQUAL COUNT)
        foreach(KEY SCOPE NAME RULE ARGUMENTS CALL)
            _arch_get(NEW_${KEY} "POLICY_${NUMBER}_${KEY}")
        endforeach()
        math(EXPR NUMBER "${NUMBER} + 1")
        if(NOT "${NEW_RULE}" STREQUAL "MAY_USE"
           OR ("${NEW_SCOPE}" STREQUAL "GROUP" AND NOT "${SCOPE}" STREQUAL "GLOBAL")
           OR "${SCOPE}" STREQUAL "SUBSYSTEM")
            continue()
        endif()
        _arch_resolve("${NEW_CALL}" FOR ${NEW_NAME})
        if(NOT SUBSYSTEM IN_LIST FOR_SUBSYSTEMS)
            continue()
        endif()
        _arch_resolve("${NEW_CALL}" USED ${NEW_ARGUMENTS})
        _arch_used_pattern(USED "${USED_FILES}" "${USED_HEADERS}" ${USED_SUBSYSTEMS})
        string(APPEND PATTERN "|${USED}")
    endwhile()
    if(PATTERN)
        string(SUBSTRING "${PATTERN}" 1 -1 PATTERN)
    endif()
    set(${OUT_VAR} "${PATTERN}" PARENT_SCOPE)
endfunction()

# _arch_add_row([USER <pattern>] [USER_EXCEPT <pattern>] [EXCEPT <pattern>]
#               [FILES <pattern>] [HEADERS <pattern>] [SUBSYSTEMS <names...>]
#               TEXT <text>)
#
# Adds a policy about what SUBSYSTEM may use to the caller's ROWS, as code that
# sets the variables that architectureRun.cmake reads, and checks what it depends
# on. USER is for the files that it is about, if it isn't all of them. FILES,
# HEADERS and SUBSYSTEMS are what they may not use.
function(_arch_add_row)
    cmake_parse_arguments(PARSE_ARGV 0 ROW "" "USER;USER_EXCEPT;EXCEPT;FILES;HEADERS;TEXT"
        "SUBSYSTEMS")
    set(EXCEPT "${ROW_EXCEPT}")
    set(ALLOW "Change ${CALL}, if the policy itself is wrong.")
    if(NOT "${RULE}" STREQUAL "ONLY_USED_BY" AND NOT IS_FINAL AND NOT "${SCOPE}" STREQUAL "SUBSYSTEM")
        set(ALLOW "Allow it with arch_policy(SUBSYSTEM ${SUBSYSTEM} MAY_USE ... BECAUSE ...), if this one case is different.")
        _arch_find_exceptions(EXCEPTIONS ${SUBSYSTEM} "${SCOPE}")
        if(NOT "${EXCEPTIONS}" STREQUAL "")
            if(NOT "${EXCEPT}" STREQUAL "")
                string(APPEND EXCEPT "|")
            endif()
            string(APPEND EXCEPT "${EXCEPTIONS}")
        endif()
    endif()

    if("${ROW_USER}" STREQUAL "")
        # This can be checked without looking at the files.
        foreach(USED IN LISTS EDGES)
            if(USED IN_LIST ROW_SUBSYSTEMS
               AND ("${EXCEPT}" STREQUAL "" OR NOT "${USED}||" MATCHES "${EXCEPT}"))
                _arch_find("${SUBSYSTEM}" "${USED}" "${LEVEL}" "${PLACE}"
                    "${SUBSYSTEM} depends on ${USED}, but ${ROW_TEXT}"
                    "${RULE}" "${BECAUSE}" "${INSTEAD}"
                    "the project's policies rule it out."
                    "Have the caller pass in what ${SUBSYSTEM} needs from ${USED}."
                    "Declare the function that ${SUBSYSTEM} needs in ${SUBSYSTEM}, and have a part of the project that may use both provide it."
                    "${ALLOW}")
            endif()
        endforeach()
        set(ROW_SUBSYSTEMS)
    endif()
    _arch_used_pattern(USED "${ROW_FILES}" "${ROW_HEADERS}" ${ROW_SUBSYSTEMS})
    if("${USED}" STREQUAL "")
        return()
    endif()

    math(EXPR ROW_COUNT "${ROW_COUNT} + 1")
    set(CODE "")
    foreach(KEY USER USER_EXCEPT TEXT)
        string(APPEND CODE "set(ROW_${ROW_COUNT}_${KEY} [=====[${ROW_${KEY}}]=====])\n")
    endforeach()
    foreach(KEY USED EXCEPT ALLOW RULE LEVEL INSTEAD)
        string(APPEND CODE "set(ROW_${ROW_COUNT}_${KEY} [=====[${${KEY}}]=====])\n")
    endforeach()
    string(APPEND CODE "set(ROW_${ROW_COUNT}_WHY [=====[${BECAUSE}]=====])\n")
    set(ROWS "${ROWS}${CODE}" PARENT_SCOPE)
    set(ROW_COUNT ${ROW_COUNT} PARENT_SCOPE)
endfunction()

# Applies the policies about who may use what to SUBSYSTEM. Sets ROWS to the ones
# that the build has to check, and ROW_COUNT to how many there are. EDGES are the
# subsystems that it depends on.
function(_arch_find_rows SUBSYSTEM EDGES)
    _arch_get(COUNT POLICY_COUNT)
    _arch_get(PLACE "PLACE_${SUBSYSTEM}")
    _arch_get(GROUPS GROUPS)
    _arch_get(SUBSYSTEMS SUBSYSTEMS)
    set(OTHERS ${SUBSYSTEMS})
    list(REMOVE_ITEM OTHERS ${SUBSYSTEM})
    _arch_resolve("arch_group()" ALL ${GROUPS})
    set(ROWS "")
    set(ROW_COUNT 0)
    set(NEXT 1)
    while(NEXT LESS_EQUAL COUNT)
        set(NUMBER ${NEXT})
        math(EXPR NEXT "${NEXT} + 1")
        foreach(KEY SCOPE NAME RULE ARGUMENTS LEVEL BECAUSE INSTEAD CALL)
            _arch_get(${KEY} "POLICY_${NUMBER}_${KEY}")
        endforeach()
        _arch_get(IS_FINAL "POLICY_${NUMBER}_FINAL")
        if(NOT "${RULE}" IN_LIST _ARCH_USE_RULES OR "${RULE}" STREQUAL "MAY_USE"
           OR "${LEVEL}" STREQUAL "OFF")
            continue()
        endif()
        list(JOIN ARGUMENTS ", " NAMES)
        if("${RULE}" STREQUAL "LAYERS")
            _arch_add_layer_rows()
            continue()
        endif()

        set(SCOPE_SUBSYSTEMS ${SUBSYSTEMS})
        set(SCOPE_FILES "")
        set(SCOPE_HEADERS "")
        if(NOT "${NAME}" STREQUAL "")
            _arch_resolve("${CALL}" SCOPE ${NAME})
        endif()
        _arch_resolve("${CALL}" NAMED ${ARGUMENTS})

        if("${RULE}" STREQUAL "ONLY_USED_BY")
            if(SUBSYSTEM IN_LIST SCOPE_SUBSYSTEMS OR SUBSYSTEM IN_LIST NAMED_SUBSYSTEMS)
                continue()
            endif()
            set(USER_EXCEPT "")
            foreach(FILES IN ITEMS "${SCOPE_FILES}" "${NAMED_FILES}")
                if(NOT "${FILES}" STREQUAL "")
                    string(APPEND USER_EXCEPT "|^(${FILES})$")
                endif()
            endforeach()
            if(USER_EXCEPT)
                string(SUBSTRING "${USER_EXCEPT}" 1 -1 USER_EXCEPT)
            endif()
            _arch_add_row(USER_EXCEPT "${USER_EXCEPT}" FILES "${SCOPE_FILES}"
                HEADERS "${SCOPE_HEADERS}" SUBSYSTEMS ${SCOPE_SUBSYSTEMS}
                TEXT "only ${NAMES} may use ${NAME}")
            continue()
        endif()

        set(USER "")
        if(NOT SUBSYSTEM IN_LIST SCOPE_SUBSYSTEMS)
            if("${SCOPE_FILES}" STREQUAL "")
                continue()
            endif()
            set(USER "^(${SCOPE_FILES})$")
        endif()
        set(WHO "${NAME}")
        if("${WHO}" STREQUAL "")
            set(WHO "nothing")
        endif()
        set(MAY_NOT "${WHO} may not")
        if("${WHO}" STREQUAL "nothing")
            set(MAY_NOT "nothing may")
        endif()
        if("${RULE}" MATCHES "^MAY_NOT_(USE|REACH)$")
            # One at a time, so that a finding says which of them it is about.
            foreach(ARGUMENT IN LISTS ARGUMENTS)
                _arch_resolve("${CALL}" NAMED ${ARGUMENT})
                if("${RULE}" STREQUAL "MAY_NOT_REACH")
                    _arch_add_reach()
                else()
                    _arch_add_row(USER "${USER}" FILES "${NAMED_FILES}"
                        HEADERS "${NAMED_HEADERS}" SUBSYSTEMS ${NAMED_SUBSYSTEMS}
                        TEXT "${MAY_NOT} use ${ARGUMENT}")
                endif()
            endforeach()
        else()
            # Everything that has a name, except for what is allowed.
            _arch_used_pattern(ALLOWED "${NAMED_FILES}" "${NAMED_HEADERS}"
                ${SUBSYSTEM} ${NAMED_SUBSYSTEMS} ${SCOPE_SUBSYSTEMS})
            if("${NAME}" STREQUAL "")
                _arch_used_pattern(ALLOWED "${NAMED_FILES}" "${NAMED_HEADERS}"
                    ${SUBSYSTEM} ${NAMED_SUBSYSTEMS})
                set(WHO "everything")
            endif()
            _arch_add_row(USER "${USER}" EXCEPT "${ALLOWED}" HEADERS "${ALL_HEADERS}"
                SUBSYSTEMS ${OTHERS} TEXT "${WHO} may only use ${NAMES}")
        endif()
    endwhile()
    set(ROWS "${ROWS}" PARENT_SCOPE)
    set(ROW_COUNT ${ROW_COUNT} PARENT_SCOPE)
endfunction()

# Keeps a MAY_NOT_REACH policy about ARGUMENT for SUBSYSTEM, as code that sets the
# variables that architectureSymbols.cmake reads.
macro(_arch_add_reach)
    if(NOT SUBSYSTEM IN_LIST NAMED_SUBSYSTEMS)
        _arch_used_pattern(USED "${NAMED_FILES}" "${NAMED_HEADERS}" ${NAMED_SUBSYSTEMS})
        _arch_find_exceptions(EXCEPT ${SUBSYSTEM} "${SCOPE}")
        set(TEXT "${MAY_NOT} reach ${ARGUMENT}")
        set(ALLOW "Change ${CALL}, if the policy itself is wrong.")
        if(IS_FINAL)
            set(EXCEPT "")
        elseif(NOT "${SCOPE}" STREQUAL "SUBSYSTEM")
            set(ALLOW "Allow it with arch_policy(SUBSYSTEM ${SUBSYSTEM} MAY_USE ... BECAUSE ...), if this one case is different.")
        endif()
        set(WHY "${BECAUSE}")
        _arch_get(REACH_COUNT REACH_COUNT)
        math(EXPR REACH_COUNT "${REACH_COUNT} + 1")
        _arch_set(REACH_COUNT ${REACH_COUNT})
        foreach(KEY SUBSYSTEM USER USED EXCEPT TEXT ALLOW LEVEL WHY INSTEAD)
            set_property(GLOBAL APPEND_STRING PROPERTY _ARCH_REACH_CODE
                "set(REACH_${REACH_COUNT}_${KEY} [=====[${${KEY}}]=====])\n")
        endforeach()
    endif()
endmacro()

# Adds the rows of a LAYERS policy: each layer may not use the ones before it.
macro(_arch_add_layer_rows)
    set(ABOVE)
    foreach(LAYER IN LISTS ARGUMENTS)
        if(ABOVE)
            _arch_resolve("${CALL}" LAYER ${LAYER})
            _arch_resolve("${CALL}" ABOVE ${ABOVE})
            list(JOIN ABOVE ", " ABOVE_NAMES)
            set(USER "")
            if(NOT SUBSYSTEM IN_LIST LAYER_SUBSYSTEMS AND NOT "${LAYER_FILES}" STREQUAL "")
                set(USER "^(${LAYER_FILES})$")
            endif()
            if(SUBSYSTEM IN_LIST LAYER_SUBSYSTEMS OR NOT "${USER}" STREQUAL "")
                _arch_add_row(USER "${USER}" FILES "${ABOVE_FILES}"
                    HEADERS "${ABOVE_HEADERS}" SUBSYSTEMS ${ABOVE_SUBSYSTEMS}
                    TEXT "the layer ${LAYER} may not use the ones above it: ${ABOVE_NAMES}")
            endif()
        endif()
        list(APPEND ABOVE ${LAYER})
    endforeach()
endmacro()

# ---- Checking while configuring ----------------------------------------------

# Keeps a finding about VALUE of SUBJECT. The rest is as for _arch_format().
function(_arch_find SUBJECT VALUE LEVEL PLACE TEXT RULE WHY INSTEAD WHY_DEFAULT)
    if("${LEVEL}" STREQUAL "OFF")
        return()
    endif()
    _arch_format(FINDING "${LEVEL}" "${PLACE}" "${TEXT}" "${RULE}"
        "${WHY}" "${INSTEAD}" "${WHY_DEFAULT}" ${ARGN})
    _arch_record(RECORD "${LEVEL}" "${RULE}" "${SUBJECT}" "${VALUE}" "${FINDING}"
        "${ARCHITECTURE_ACCEPTED_FILE}")
    set_property(GLOBAL APPEND_STRING PROPERTY _ARCH_FINDINGS "${RECORD}")
endfunction()

# Sets OUT_VAR to everything that NODE uses, directly or through others, where
# EDGES_<node> are what each uses.
function(_arch_reach OUT_VAR NODE)
    set(QUEUE ${EDGES_${NODE}})
    set(REACHED ${QUEUE})
    while(QUEUE)
        list(POP_FRONT QUEUE NEXT)
        foreach(USED IN LISTS EDGES_${NEXT})
            if(NOT USED IN_LIST REACHED)
                list(APPEND REACHED ${USED})
                list(APPEND QUEUE ${USED})
            endif()
        endforeach()
    endwhile()
    set(${OUT_VAR} "${REACHED}" PARENT_SCOPE)
endfunction()

# Reports the loops between the nodes after WHAT, which is what they are. Loops
# that share a node are reported as one, as they often have the same cause.
function(_arch_find_loops WHAT)
    set(IN_LOOP)
    foreach(START IN LISTS ARGN)
        if(START IN_LIST IN_LOOP)
            continue()
        endif()
        # Follows the uses until one leads back to the start.
        set(QUEUE ${START})
        set(SEEN)
        set(PATH)
        while(QUEUE AND NOT PATH)
            list(POP_FRONT QUEUE NODE)
            foreach(USED IN LISTS EDGES_${NODE})
                if("${USED}" STREQUAL "${START}")
                    set(PATH ${NODE})
                    while(NOT "${NODE}" STREQUAL "${START}")
                        set(NODE "${CAME_FROM_${NODE}}")
                        list(PREPEND PATH ${NODE})
                    endwhile()
                    break()
                elseif(NOT USED IN_LIST SEEN)
                    list(APPEND SEEN ${USED})
                    list(APPEND QUEUE ${USED})
                    set(CAME_FROM_${USED} ${NODE})
                endif()
            endforeach()
        endwhile()
        if(NOT PATH)
            continue()
        endif()
        list(JOIN PATH " -> " TEXT)
        set(TEXT "${TEXT} -> ${START}")
        set(ALSO)
        _arch_reach(REACHED ${START})
        foreach(NODE IN LISTS REACHED)
            _arch_reach(BACK ${NODE})
            if(START IN_LIST BACK)
                list(APPEND IN_LOOP ${NODE})
                if(NOT NODE IN_LIST PATH)
                    list(APPEND ALSO ${NODE})
                endif()
            endif()
        endforeach()
        if(ALSO)
            list(JOIN ALSO ", " ALSO)
            string(APPEND TEXT ", which also involves ${ALSO}")
        endif()
        _arch_get(PLACE "PLACE_${START}")
        if("${WHAT}" STREQUAL "libraries")
            _arch_get(MEMBERS "MEMBERS_${START}")
            list(GET MEMBERS 0 FIRST)
            _arch_get(PLACE "PLACE_${FIRST}")
        endif()
        _arch_find("${TEXT}" "" "${RULE_NO_LOOPS_LEVEL}" "${PLACE}"
            "${WHAT} depend on each other in a loop: ${TEXT}"
            NO_LOOPS "${RULE_NO_LOOPS_WHY}" "${RULE_NO_LOOPS_INSTEAD}"
            "none of them can be understood, tested or reused without the others."
            "Move what they both need to one that neither depends on yet, or a new one."
            "Turn one use around: have the lower one take a function or an interface that the higher one provides."
            "Join them, if they are really one thing.")
    endforeach()
endfunction()

# Prints the findings that aren't accepted or known, and stops if there are any that
# have to. Those about changes come at the end of the build.
function(_arch_report SETTINGS)
    include("${SETTINGS}")
    get_property(FINDINGS GLOBAL PROPERTY _ARCH_FINDINGS)
    _arch_write("${DIR}/findings/configure.txt" "${FINDINGS}" IGNORED)
    _arch_read_project()
    _arch_read_baseline(${BASELINE})
    _arch_write_known()
    string(APPEND FINDINGS "${ACCEPTED_ERRORS}")
    set(ERRORS "")
    set(WARNINGS "")
    set(ERROR_COUNT 0)
    set(HAS_WARNINGS FALSE)
    while(NOT "${FINDINGS}" STREQUAL "")
        _arch_take_finding(FINDINGS LEVEL KEY FINDING)
        if("${LEVEL}" STREQUAL "WARN")
            _arch_find_state(STATE "${KEY}")
            if(NOT "${STATE}" STREQUAL "open")
                continue()
            endif()
        endif()
        _arch_is_old_error(IS_OLD "${LEVEL}" "${KEY}")
        if(IS_OLD)
            continue()
        endif()
        if("${LEVEL}" STREQUAL "FAIL"
           OR ("${LEVEL}" STREQUAL "WARN" AND ARCHITECTURE_WARNINGS_AS_ERRORS))
            string(APPEND ERRORS "${FINDING}")
            math(EXPR ERROR_COUNT "${ERROR_COUNT} + 1")
        elseif("${LEVEL}" STREQUAL "WARN")
            string(APPEND WARNINGS "${FINDING}")
        endif()
        if("${LEVEL}" STREQUAL "WARN")
            set(HAS_WARNINGS TRUE)
        endif()
    endwhile()
    if(NOT "${WARNINGS}${ERRORS}" STREQUAL "")
        _arch_explain_once(SHOWN "${WARNINGS}${ERRORS}")
        message(NOTICE "${SHOWN}")
    endif()
    if(HAS_WARNINGS)
        _arch_close()
    endif()
    if(ERROR_COUNT GREATER 0)
        message(FATAL_ERROR "Problems with the architecture, listed above: ${ERROR_COUNT}. Fix the code, or change the policy.")
    endif()
endfunction()

# ---- Checking during the build -----------------------------------------------

# Writes TEXT to FILE if it isn't what is there, and sets OUT_VAR to whether it
# was. What depends on it is only built again if it has changed.
function(_arch_write FILE TEXT OUT_VAR)
    set(OLD "")
    if(EXISTS "${FILE}")
        file(READ "${FILE}" OLD)
    endif()
    set(${OUT_VAR} FALSE PARENT_SCOPE)
    if(NOT "${OLD}" STREQUAL "${TEXT}" OR NOT EXISTS "${FILE}")
        file(WRITE "${FILE}" "${TEXT}")
        set(${OUT_VAR} TRUE PARENT_SCOPE)
    endif()
endfunction()

# Writes which subsystem each file belongs to. Touches headers-moved if a file
# that was known before belongs somewhere else now, as files that include it have
# to be checked again. New files don't need that.
function(_arch_write_headers DIR)
    _arch_get(SUBSYSTEMS SUBSYSTEMS)
    set(DIRS)
    set(TEXT "")
    set(PATHS)
    set(LISTED)
    foreach(SUBSYSTEM IN LISTS SUBSYSTEMS)
        _arch_get(LIBRARY "LIBRARY_${SUBSYSTEM}")
        string(APPEND TEXT "set(LIBRARY_OF_${SUBSYSTEM} [=====[${LIBRARY}]=====])\n")
        foreach(KIND PUBLIC_HEADERS SHARED_HEADERS SOURCES)
            _arch_get(FILES "${KIND}_${SUBSYSTEM}")
            foreach(FILE IN LISTS FILES)
                if("${FILE}" MATCHES "^\\$<")
                    continue()
                endif()
                set(WORD_PUBLIC_HEADERS public)
                set(WORD_SHARED_HEADERS shared)
                set(WORD_SOURCES source)
                set(WORD "${WORD_${KIND}}")
                if("${KIND}" STREQUAL "SOURCES" AND "${FILE}" MATCHES "\\.(h|hh|hpp|hxx|inc|inl|ipp|tpp)$")
                    set(WORD private)
                endif()
                if(DEFINED "NEW_${FILE}")
                    string(REGEX REPLACE "[|].*" "" OTHER "${NEW_${FILE}}")
                    cmake_path(RELATIVE_PATH FILE BASE_DIRECTORY "${CMAKE_SOURCE_DIR}")
                    message(FATAL_ERROR "add_subsystem(${SUBSYSTEM}): ${FILE} is already listed by ${OTHER}")
                endif()
                set("NEW_${FILE}" "${SUBSYSTEM}|${WORD}")
                list(APPEND PATHS "${FILE}")
                if(NOT "${WORD}" STREQUAL "source")
                    list(APPEND LISTED "${FILE}")
                endif()
                string(APPEND TEXT "set([=====[OWNER_OF_${FILE}]=====] [=====[${SUBSYSTEM}|${WORD}]=====])\n")
                cmake_path(GET FILE PARENT_PATH FILE_DIR)
                if(NOT DEFINED "NEW_DIR_${FILE_DIR}")
                    set("NEW_DIR_${FILE_DIR}" "${SUBSYSTEM}")
                    list(APPEND DIRS "${FILE_DIR}")
                elseif(NOT "${NEW_DIR_${FILE_DIR}}" STREQUAL "${SUBSYSTEM}")
                    set("NEW_DIR_${FILE_DIR}" "*")
                endif()
            endforeach()
        endforeach()
    endforeach()
    # A target outside subsystems has its files, and the directories that they are in or
    # that it includes from, unless a subsystem has files there. Which of two such
    # targets gets a directory doesn't matter, as the same policies hold for both.
    set(OUTSIDE_PATHS)
    foreach(TARGET IN LISTS OUTSIDE)
        foreach(FILE IN LISTS OUTSIDE_FILES_${TARGET})
            set("NEW_${FILE}" "${TARGET}|source")
            list(APPEND OUTSIDE_PATHS "${FILE}")
            string(APPEND TEXT "set([=====[OWNER_OF_${FILE}]=====] [=====[${TARGET}|source]=====])\n")
        endforeach()
        foreach(FILE_DIR IN LISTS OUTSIDE_DIRS_${TARGET})
            # Below the project's own directory, anything could be someone else's.
            if(NOT DEFINED "NEW_DIR_${FILE_DIR}" AND NOT "${FILE_DIR}" STREQUAL "${CMAKE_SOURCE_DIR}")
                set("NEW_DIR_${FILE_DIR}" "${TARGET}")
                list(APPEND DIRS "${FILE_DIR}")
            endif()
        endforeach()
    endforeach()
    foreach(FILE_DIR IN LISTS DIRS)
        string(APPEND TEXT "set([=====[DIR_OWNER_${FILE_DIR}]=====] [=====[${NEW_DIR_${FILE_DIR}}]=====])\n")
    endforeach()
    string(APPEND TEXT "set(LISTED_HEADERS [=====[${LISTED}]=====])\n")
    string(APPEND TEXT "set(LISTED_FILES [=====[${PATHS}]=====])\n")
    string(APPEND TEXT "set(OUTSIDE [=====[${OUTSIDE}]=====])\n")
    string(APPEND TEXT "set(OUTSIDE_FILES [=====[${OUTSIDE_PATHS}]=====])\n")

    set(HAS_MOVED FALSE)
    if(EXISTS "${DIR}/headers.cmake")
        include("${DIR}/headers.cmake")
        foreach(FILE IN LISTS LISTED_FILES OUTSIDE_FILES)
            if(NOT "${OWNER_OF_${FILE}}" STREQUAL "${NEW_${FILE}}")
                set(HAS_MOVED TRUE)
                break()
            endif()
        endforeach()
    endif()
    _arch_write("${DIR}/headers.cmake" "${TEXT}" IGNORED)
    if(HAS_MOVED OR NOT EXISTS "${DIR}/headers-moved")
        file(TOUCH "${DIR}/headers-moved")
    endif()
endfunction()

# Sets OUT_VAR to whether the .h files of SUBSYSTEM are C, which they are if that is
# what it is written in.
function(_arch_has_c_headers OUT_VAR SUBSYSTEM)
    _arch_get(C_SOURCES "SOURCES_${SUBSYSTEM}")
    list(FILTER C_SOURCES INCLUDE REGEX "\\.c$")
    set(${OUT_VAR} FALSE PARENT_SCOPE)
    # Unlike ENABLED_LANGUAGES, these leave out what only a dependency has enabled.
    if(CMAKE_C_COMPILER_LOADED AND (C_SOURCES OR NOT CMAKE_CXX_COMPILER_LOADED))
        set(${OUT_VAR} TRUE PARENT_SCOPE)
    endif()
endfunction()

# Makes a library of sources that each include one header of SUBSYSTEM, to see
# whether it compiles on its own. Adds which source checks what to the caller's
# CODE, and sets OUT_VAR to the library.
function(_arch_add_header_checks OUT_VAR SUBSYSTEM DIR)
    set(${OUT_VAR} "" PARENT_SCOPE)
    _arch_get(PUBLIC_HEADERS "PUBLIC_HEADERS_${SUBSYSTEM}")
    _arch_get(SHARED_HEADERS "SHARED_HEADERS_${SUBSYSTEM}")
    _arch_has_c_headers(HAS_C ${SUBSYSTEM})

    set(CHECKS)
    set(NUMBER 0)
    foreach(HEADER IN LISTS PUBLIC_HEADERS SHARED_HEADERS)
        # Headers that the build makes may not exist by then.
        if(NOT EXISTS "${HEADER}")
            continue()
        endif()
        math(EXPR NUMBER "${NUMBER} + 1")
        cmake_path(GET HEADER STEM LAST_ONLY HEADER_NAME)
        set(RULES SELF_CONTAINED_HEADERS)
        set(EXTENSION cpp)
        if(HAS_C AND "${HEADER}" MATCHES "\\.h$")
            set(EXTENSION c)
            if(CMAKE_CXX_COMPILER_LOADED)
                list(APPEND RULES HEADERS_COMPILE_AS_CXX)
            endif()
        endif()
        foreach(CHECKED_RULE IN LISTS RULES)
            if("${RULE_${CHECKED_RULE}_LEVEL}" STREQUAL "OFF")
                continue()
            endif()
            if("${CHECKED_RULE}" STREQUAL "HEADERS_COMPILE_AS_CXX")
                set(EXTENSION cpp)
            endif()
            set(CHECK "${DIR}/headers/${SUBSYSTEM}/${NUMBER}_${HEADER_NAME}.${EXTENSION}")
            # Some compilers want a source to declare something.
            _arch_write("${CHECK}"
                "#include \"${HEADER}\"\ntypedef int cmakeitso_not_empty;\n" IGNORED)
            list(APPEND CHECKS "${CHECK}")
            string(APPEND CODE
                "set([=====[CHECKED_HEADER_${CHECK}]=====] [=====[${HEADER}]=====])\n"
                "set([=====[CHECKED_RULE_${CHECK}]=====] ${CHECKED_RULE})\n")
        endforeach()
    endforeach()
    if(NOT CHECKS)
        return()
    endif()

    set(TARGET "${SUBSYSTEM}_headers")
    add_library(${TARGET} OBJECT ${CHECKS})
    set_target_properties(${TARGET} PROPERTIES EXPORT_COMPILE_COMMANDS OFF)
    # What a user of the subsystem gets, without depending on its target, which
    # would link it.
    target_include_directories(${TARGET} PRIVATE
        "$<TARGET_PROPERTY:${SUBSYSTEM},INTERFACE_INCLUDE_DIRECTORIES>")
    target_compile_definitions(${TARGET} PRIVATE
        "$<TARGET_PROPERTY:${SUBSYSTEM},INTERFACE_COMPILE_DEFINITIONS>")
    target_compile_options(${TARGET} PRIVATE
        "$<TARGET_PROPERTY:${SUBSYSTEM},INTERFACE_COMPILE_OPTIONS>")
    target_compile_features(${TARGET} PRIVATE
        "$<TARGET_PROPERTY:${SUBSYSTEM},INTERFACE_COMPILE_FEATURES>")
    get_target_property(TYPE ${SUBSYSTEM} TYPE)
    if(NOT "${TYPE}" STREQUAL "INTERFACE_LIBRARY")
        foreach(PROPERTY C_STANDARD C_STANDARD_REQUIRED C_EXTENSIONS
                CXX_STANDARD CXX_STANDARD_REQUIRED CXX_EXTENSIONS)
            get_target_property(VALUE ${SUBSYSTEM} ${PROPERTY})
            if(NOT "${VALUE}" MATCHES "NOTFOUND$")
                set_target_properties(${TARGET} PROPERTIES ${PROPERTY} "${VALUE}")
            endif()
        endforeach()
        # Options such as -mcpu can change what a header needs.
        get_target_property(OPTIONS ${SUBSYSTEM} COMPILE_OPTIONS)
        if(OPTIONS)
            target_compile_options(${TARGET} PRIVATE ${OPTIONS})
        endif()
    endif()

    # After the subsystem, as that is what makes any headers that are generated.
    # The library has to wait for it, so that nothing links if it fails.
    add_dependencies(${TARGET} ${SUBSYSTEM})
    _arch_get(LIBRARY "LIBRARY_${SUBSYSTEM}")
    if(LIBRARY)
        add_dependencies(${LIBRARY} ${TARGET})
    endif()
    set(CODE "${CODE}" PARENT_SCOPE)
    set(${OUT_VAR} "${TARGET}" PARENT_SCOPE)
endfunction()

# Has the sources of TARGET compiled through architectureRun.cmake, with CONFIG.
# It goes before any launcher that is already there, such as ccache. The sources
# are compiled again if the policies change, as they aren't checked otherwise.
function(_arch_wrap_compiler TARGET CONFIG DIR)
    foreach(LANGUAGE C CXX)
        get_target_property(LAUNCHER ${TARGET} ${LANGUAGE}_COMPILER_LAUNCHER)
        if(LAUNCHER)
            list(PREPEND LAUNCHER "")
        else()
            set(LAUNCHER "")
        endif()
        set_target_properties(${TARGET} PROPERTIES ${LANGUAGE}_COMPILER_LAUNCHER
            "${CMAKE_COMMAND};-DCHECK=compile;-DCONFIG=${CONFIG};-P;${_ARCH_RUNNER};--${LAUNCHER}")
    endforeach()
    get_target_property(SOURCES ${TARGET} SOURCES)
    foreach(SOURCE IN LISTS SOURCES)
        if(NOT "${SOURCE}" MATCHES "^\\$<")
            set_property(SOURCE "${SOURCE}" TARGET_DIRECTORY ${TARGET} APPEND PROPERTY
                OBJECT_DEPENDS "${CONFIG}" "${DIR}/headers-moved" "${_ARCH_RUNNER}")
        endif()
    endforeach()
endfunction()

# Sets OUT_VAR to why the build can't check what files include, or nothing.
function(_arch_find_obstacle OUT_VAR)
    set(OBSTACLE "")
    if(NOT CMAKE_GENERATOR MATCHES "Ninja|Makefiles")
        set(OBSTACLE "the ${CMAKE_GENERATOR} generator can't wrap the compiler")
    endif()
    foreach(LANGUAGE C CXX)
        if("${CMAKE_${LANGUAGE}_COMPILER_ID}" STREQUAL "MSVC"
           OR "${CMAKE_${LANGUAGE}_COMPILER_FRONTEND_VARIANT}" STREQUAL "MSVC")
            set(OBSTACLE "${CMAKE_${LANGUAGE}_COMPILER} doesn't list the files that it opens")
        endif()
    endforeach()
    set(${OUT_VAR} "${OBSTACLE}" PARENT_SCOPE)
endfunction()

# Sets OUT_VAR to the version of Universal Ctags, or to nothing if it isn't there.
function(_arch_find_ctags OUT_VAR)
    find_program(CTAGS_EXECUTABLE NAMES universal-ctags uctags ctags)
    mark_as_advanced(CTAGS_EXECUTABLE)
    set(VERSION "")
    if(CTAGS_EXECUTABLE)
        # There are other programs called ctags.
        execute_process(COMMAND "${CTAGS_EXECUTABLE}" --version
            OUTPUT_VARIABLE OUTPUT ERROR_QUIET)
        if("${OUTPUT}" MATCHES "^Universal Ctags ([0-9.]+)")
            set(VERSION "${CMAKE_MATCH_1}")
        endif()
    endif()
    set(${OUT_VAR} "${VERSION}" PARENT_SCOPE)
endfunction()

# Warns that the rules after FIX can't be checked, as TOOL isn't there, if any of them
# is on for some subsystem. HAS_<rule> says whether it is.
function(_arch_report_tool TOOL FIX)
    set(UNCHECKED)
    foreach(RULE IN LISTS ARGN)
        if(HAS_${RULE})
            list(APPEND UNCHECKED ${RULE})
        endif()
    endforeach()
    if(UNCHECKED)
        list(JOIN UNCHECKED ", " UNCHECKED)
        _arch_record_unchecked(RECORD ${TOOL} "CMakeLists.txt:1"
            "these rules can't be checked, as ${TOOL} wasn't found: ${UNCHECKED}"
            "${FIX}" "${ARCHITECTURE_ACCEPTED_FILE}")
        set_property(GLOBAL APPEND_STRING PROPERTY _ARCH_FINDINGS "${RECORD}")
    endif()
endfunction()

# Adds the target architecture-symbols, which looks at what the subsystems after DIR
# use and define, once all of them are compiled. Sets OUT_VAR to it, or to nothing if
# none has any sources.
function(_arch_add_symbols OUT_VAR SETTINGS DIR)
    set(${OUT_VAR} "" PARENT_SCOPE)
    set(COMPILED)
    set(OBJECTS)
    foreach(SUBSYSTEM IN LISTS ARGN)
        get_target_property(TYPE ${SUBSYSTEM} TYPE)
        if(NOT "${TYPE}" STREQUAL "INTERFACE_LIBRARY")
            list(APPEND COMPILED ${SUBSYSTEM})
            list(APPEND OBJECTS "$<TARGET_OBJECTS:${SUBSYSTEM}>")
        endif()
    endforeach()
    if(NOT COMPILED)
        return()
    endif()
    add_custom_command(OUTPUT "${DIR}/symbols.stamp"
        COMMAND ${CMAKE_COMMAND}
                -DCHECK=symbols
                -DSETTINGS=${SETTINGS}
                -DSTAMP=${DIR}/symbols.stamp
                -P ${_ARCH_SYMBOL_CHECKER}
        DEPENDS ${OBJECTS} "${SETTINGS}" "${_ARCH_SYMBOL_CHECKER}" "${_ARCH_RUNNER}"
                "${_ARCH_LOOP_FINDER}"
        COMMENT "Checking the architecture (symbols)"
        VERBATIM)
    add_custom_target(architecture-symbols DEPENDS "${DIR}/symbols.stamp")
    add_dependencies(architecture-symbols ${COMPILED})
    set(${OUT_VAR} architecture-symbols PARENT_SCOPE)
endfunction()

# Adds the target architecture-api, which looks at what the headers of the subsystems
# after DIR offer. Sets OUT_VAR to it, or to nothing if there are none.
function(_arch_add_api OUT_VAR SETTINGS DIR)
    set(${OUT_VAR} "" PARENT_SCOPE)
    set(STAMPS)
    file(MAKE_DIRECTORY "${DIR}/api")
    foreach(SUBSYSTEM IN LISTS ARGN)
        if(NOT HEADERS_${SUBSYSTEM})
            continue()
        endif()
        set(STAMP "${DIR}/api/${SUBSYSTEM}.stamp")
        add_custom_command(OUTPUT "${STAMP}"
            COMMAND ${CMAKE_COMMAND}
                    -DCHECK=api
                    -DSETTINGS=${SETTINGS}
                    -DNAME=${SUBSYSTEM}
                    -DSTAMP=${STAMP}
                    -P ${_ARCH_SYMBOL_CHECKER}
            DEPENDS ${API_FILES_${SUBSYSTEM}} "${SETTINGS}" "${_ARCH_SYMBOL_CHECKER}"
            COMMENT "Checking the architecture (what ${SUBSYSTEM} offers)"
            VERBATIM)
        list(APPEND STAMPS "${STAMP}")
    endforeach()
    if(STAMPS)
        add_custom_target(architecture-api DEPENDS ${STAMPS})
        set(${OUT_VAR} architecture-api PARENT_SCOPE)
    endif()
endfunction()

# Finds clang-tidy, and clang-query if a policy needs it. Sets CLANG_TIDY_VERSION in the
# caller, which is empty if it isn't there, and CLANG_QUERY to the path of the other.
# Warns about what can't be checked without them.
function(_arch_find_clang CTAGS_VERSION)
    find_program(CLANG_TIDY_EXECUTABLE clang-tidy)
    mark_as_advanced(CLANG_TIDY_EXECUTABLE)
    set(VERSION "")
    if(CLANG_TIDY_EXECUTABLE)
        execute_process(COMMAND "${CLANG_TIDY_EXECUTABLE}" --version
            OUTPUT_VARIABLE OUTPUT ERROR_QUIET)
        if("${OUTPUT}" MATCHES "LLVM version ([0-9.]+)")
            set(VERSION "${CMAKE_MATCH_1}")
        endif()
    endif()
    # What a function returns is found without these.
    set(THROW_RULES)
    if(THROW_SETS)
        set(THROW_RULES ERROR_STYLE)
    endif()
    if("${VERSION}" STREQUAL "")
        _arch_report_tool(clang-tidy "Install it, or set CLANG_TIDY_EXECUTABLE to it."
            ${_ARCH_CLANG_RULES} ${_ARCH_FIELD_RULES} ${_ARCH_CALL_RULES} ${_ARCH_RESULT_RULES}
            ${_ARCH_OWNER_RULES}
            SWAPPABLE_PARAMETERS ${THROW_RULES})
    endif()

    set(QUERIES)
    if(THROW_SETS)
        list(APPEND QUERIES THROWS)
    endif()
    foreach(KIND FIELD CALL RESULT OWNER)
        foreach(RULE IN LISTS _ARCH_${KIND}_RULES)
            if(HAS_${RULE})
                list(APPEND QUERIES ${KIND}S)
            endif()
        endforeach()
    endforeach()
    list(REMOVE_DUPLICATES QUERIES)
    # Without ctags, nothing says which type a field belongs to, or what a function is
    # called with all of its scope.
    if(QUERIES AND NOT "${VERSION}" STREQUAL "")
        find_program(CLANG_QUERY_EXECUTABLE clang-query)
        mark_as_advanced(CLANG_QUERY_EXECUTABLE)
        if(NOT CLANG_QUERY_EXECUTABLE)
            _arch_report_tool(clang-query "Install it, or set CLANG_QUERY_EXECUTABLE to it."
                ${_ARCH_FIELD_RULES} ${_ARCH_CALL_RULES} ${_ARCH_RESULT_RULES}
                ${_ARCH_OWNER_RULES} ${THROW_RULES})
        endif()
    endif()
    if(NOT CLANG_QUERY_EXECUTABLE OR "${CTAGS_VERSION}" STREQUAL "")
        set(QUERIES)
    endif()
    set(CLANG_TIDY_VERSION "${VERSION}" PARENT_SCOPE)
    set(CLANG_QUERY "${CLANG_QUERY_EXECUTABLE}" PARENT_SCOPE)
    set(QUERIES "${QUERIES}" PARENT_SCOPE)
endfunction()

# Sets OUT_VAR to the options of clang's tools with which they compile the project's
# LANGUAGE like its compiler does. One for another machine brings its own headers.
function(_arch_find_clang_args OUT_VAR LANGUAGE)
    # CMake leaves this out where it is the compiler's default. Clang can have another.
    set(STANDARD "${CMAKE_${LANGUAGE}_STANDARD_COMPUTED_DEFAULT}")
    set(KIND STANDARD)
    if(CMAKE_${LANGUAGE}_EXTENSIONS_COMPUTED_DEFAULT)
        set(KIND EXTENSION)
    endif()
    set(BEFORE "${CMAKE_${LANGUAGE}${STANDARD}_${KIND}_COMPILE_OPTION}")
    list(TRANSFORM BEFORE PREPEND "--extra-arg-before=")
    set(ARGS)
    if(CMAKE_CROSSCOMPILING AND "${CMAKE_${LANGUAGE}_COMPILER_ID}" STREQUAL "GNU")
        execute_process(COMMAND "${CMAKE_${LANGUAGE}_COMPILER}" -dumpmachine
            OUTPUT_VARIABLE MACHINE OUTPUT_STRIP_TRAILING_WHITESPACE ERROR_QUIET)
        list(APPEND ARGS "--target=${MACHINE}")
        foreach(INCLUDE_DIR IN LISTS CMAKE_${LANGUAGE}_IMPLICIT_INCLUDE_DIRECTORIES)
            # Clang has its own instead of these.
            if(NOT "${INCLUDE_DIR}" MATCHES "/lib/gcc/.*/include(-fixed)?$")
                list(APPEND ARGS "-isystem${INCLUDE_DIR}")
            endif()
        endforeach()
    endif()
    list(APPEND ARGS ${ARCHITECTURE_CLANG_ARGS})
    list(TRANSFORM ARGS PREPEND "--extra-arg=")
    set(${OUT_VAR} "${BEFORE};${ARGS}" PARENT_SCOPE)
endfunction()

# Adds the target architecture-functions, which looks at how big and complicated the
# functions and types of the subsystems after DIR are. Sets OUT_VAR to it.
#
# Each source is measured on its own once everything is compiled, and nothing waits for
# that. MEASURED are the targets with sources to measure, as <subsystem>|<target>, and
# is empty if there is no clang-tidy.
function(_arch_add_functions OUT_VAR SETTINGS DIR)
    set(SOURCE_DIR "${CMAKE_SOURCE_DIR}")
    set(BUILD_DIR "${CMAKE_BINARY_DIR}")
    set(CLANG_TIDY "${CLANG_TIDY_EXECUTABLE}")
    set(CODE "")
    foreach(LANGUAGE C CXX)
        _arch_find_clang_args(CLANG_ARGS_${LANGUAGE} ${LANGUAGE})
    endforeach()
    set(GENERATOR "${CMAKE_GENERATOR}")
    foreach(KEY SOURCE_DIR BUILD_DIR GENERATOR CLANG_TIDY CLANG_QUERY QUERIES THROW_SETS
            CLANG_ARGS_C CLANG_ARGS_CXX)
        string(APPEND CODE "set(${KEY} [=====[${${KEY}}]=====])\n")
    endforeach()
    # This one is separate as measuring again takes long.
    set(CONFIG "${DIR}/measure.cmake")
    _arch_write("${CONFIG}" "${CODE}" IGNORED)

    set(RESULTS)
    set(TARGETS)
    foreach(TARGET IN LISTS MEASURED)
        string(REGEX REPLACE "^([^|]*)[|].*$" "\\1" SUBSYSTEM "${TARGET}")
        string(REGEX REPLACE "^[^|]*[|]" "" TARGET "${TARGET}")
        list(APPEND TARGETS ${TARGET})
        set_target_properties(${TARGET} PROPERTIES EXPORT_COMPILE_COMMANDS ON)
        get_target_property(SOURCES ${TARGET} SOURCES)
        if("${TARGET}" IN_LIST OUTSIDE)
            set(SOURCES "${OUTSIDE_SOURCES_${TARGET}}")
        endif()
        foreach(SOURCE IN LISTS SOURCES)
            if(NOT "${SOURCE}" MATCHES "\\.(c|cc|cpp|cxx|c\\+\\+|C)$")
                continue()
            endif()
            _arch_find_measured(RESULT "${DIR}" "${SUBSYSTEM}" "${SOURCE}")
            cmake_path(GET SOURCE FILENAME SOURCE_NAME)
            add_custom_command(OUTPUT "${RESULT}"
                COMMAND ${CMAKE_COMMAND}
                        -DCHECK=measure
                        -DCONFIG=${CONFIG}
                        -DSOURCE=${SOURCE}
                        -DRESULT=${RESULT}
                        -P ${_ARCH_FUNCTION_CHECKER}
                DEPENDS "${SOURCE}" "${CONFIG}" "${CMAKE_BINARY_DIR}/compile_commands.json"
                        "${_ARCH_FUNCTION_CHECKER}"
                DEPFILE "${RESULT}.d"
                COMMENT "Measuring the functions in ${SOURCE_NAME}"
                VERBATIM)
            list(APPEND RESULTS "${RESULT}")
        endforeach()
    endforeach()

    set(FILES)
    foreach(SUBSYSTEM IN LISTS ARGN)
        list(APPEND FILES ${API_FILES_${SUBSYSTEM}})
    endforeach()
    add_custom_command(OUTPUT "${DIR}/functions.stamp"
        COMMAND ${CMAKE_COMMAND}
                -DCHECK=functions
                -DSETTINGS=${SETTINGS}
                -DSTAMP=${DIR}/functions.stamp
                -P ${_ARCH_FUNCTION_CHECKER}
        DEPENDS ${RESULTS} ${FILES} "${SETTINGS}" "${DIR}/headers.cmake"
                "${_ARCH_FUNCTION_CHECKER}" "${_ARCH_SYMBOL_CHECKER}" "${_ARCH_RUNNER}"
        COMMENT "Checking the architecture (functions and types)"
        VERBATIM)
    add_custom_target(architecture-functions DEPENDS "${DIR}/functions.stamp")
    # For generated headers. What isn't built by default stays that way.
    _arch_find_targets(BUILT "${CMAKE_SOURCE_DIR}")
    foreach(TARGET IN LISTS TARGETS)
        if("${TARGET}" IN_LIST BUILT OR NOT "${TARGET}" IN_LIST OUTSIDE)
            add_dependencies(architecture-functions ${TARGET})
        endif()
    endforeach()
    set(${OUT_VAR} architecture-functions PARENT_SCOPE)
    set(MEASURED_RESULTS "${RESULTS}" PARENT_SCOPE)
endfunction()

# Adds the target architecture-files, which looks at what the files are called, where
# they are, and what is in them more than once. It doesn't wait for anything.
function(_arch_add_files SETTINGS DIR)
    set(STAMP "${DIR}/files.stamp")
    # The script finds the private headers itself, and says which ones it has read.
    add_custom_command(OUTPUT "${STAMP}"
        COMMAND ${CMAKE_COMMAND}
                -DCHECK=files
                -DSETTINGS=${SETTINGS}
                -DSTAMP=${STAMP}
                -P ${_ARCH_FILE_CHECKER}
        DEPENDS "${SETTINGS}" "${DIR}/headers.cmake" "${_ARCH_FILE_CHECKER}"
                "${_ARCH_SYMBOL_CHECKER}" "${_ARCH_CHECKER}" "${_ARCH_RUNNER}"
        DEPFILE "${STAMP}.d"
        COMMENT "Checking the architecture (files)"
        VERBATIM)
    add_custom_target(architecture-files DEPENDS "${STAMP}")
endfunction()

# Adds the target architecture-page, which writes a page about the subsystems after
# API_TARGET. That is the target that finds what their headers offer, or nothing.
function(_arch_add_page DIR CTAGS_VERSION API_TARGET)
    set(PROJECT "${CMAKE_PROJECT_NAME}")
    set(SOURCE_DIR "${CMAKE_SOURCE_DIR}")
    set(API_DIR "${DIR}/api")
    set(HAS_CTAGS TRUE)
    if("${CTAGS_VERSION}" STREQUAL "")
        set(HAS_CTAGS FALSE)
    endif()
    set(SUBSYSTEMS ${ARGN})
    set(CODE "")
    foreach(KEY PROJECT SOURCE_DIR API_DIR HAS_CTAGS SUBSYSTEMS)
        string(APPEND CODE "set(${KEY} [=====[${${KEY}}]=====])\n")
    endforeach()
    foreach(SUBSYSTEM IN LISTS SUBSYSTEMS)
        foreach(KEY PURPOSE LIBRARY DEPENDS PRIVATE_DEPENDS PUBLIC_HEADERS SHARED_HEADERS)
            _arch_get(VALUE "${KEY}_${SUBSYSTEM}")
            string(APPEND CODE "set(${KEY}_${SUBSYSTEM} [=====[${VALUE}]=====])\n")
        endforeach()
    endforeach()
    # Apart from the other settings, as changing a purpose shouldn't check anything again.
    _arch_write("${DIR}/page.cmake" "${CODE}" IGNORED)
    set(PAGE "${DIR}/architecture.md")
    add_custom_target(architecture-page
        COMMAND ${CMAKE_COMMAND}
                -DSETTINGS=${DIR}/page.cmake
                -DPAGE=${PAGE}
                -P ${_ARCH_PAGE_WRITER}
        COMMENT "Writing ${PAGE}"
        VERBATIM)
    if(API_TARGET)
        add_dependencies(architecture-page ${API_TARGET})
    endif()
endfunction()

# Sets OUT_VAR to the file for what SOURCE of SUBSYSTEM was measured at.
function(_arch_find_measured OUT_VAR DIR SUBSYSTEM SOURCE)
    cmake_path(RELATIVE_PATH SOURCE BASE_DIRECTORY "${CMAKE_SOURCE_DIR}")
    string(REPLACE "../" "" SOURCE "${SOURCE}")
    set(${OUT_VAR} "${DIR}/functions/${SUBSYSTEM}/${SOURCE}.cmake" PARENT_SCOPE)
endfunction()

# Adds a program for each subsystem after DIR that has to link alone: all its objects,
# and what it depends on. Sets OUT_VAR to them.
function(_arch_add_programs OUT_VAR SETTINGS DIR)
    set(PROGRAMS)
    foreach(SUBSYSTEM IN LISTS ARGN)
        get_target_property(TYPE ${SUBSYSTEM} TYPE)
        if("${LINKS_ALONE_${SUBSYSTEM}_LEVEL}" STREQUAL "OFF"
           OR "${TYPE}" STREQUAL "INTERFACE_LIBRARY")
            continue()
        endif()
        _arch_has_c_headers(IS_C ${SUBSYSTEM})
        set(MAIN "${DIR}/alone/main.cpp")
        if(IS_C)
            set(MAIN "${DIR}/alone/main.c")
        endif()
        _arch_write("${MAIN}" "int main(void) { return 0; }\n" IGNORED)
        set(PROGRAM "${SUBSYSTEM}_alone")
        add_executable(${PROGRAM} EXCLUDE_FROM_ALL "${MAIN}" "$<TARGET_OBJECTS:${SUBSYSTEM}>")
        target_link_libraries(${PROGRAM} PRIVATE ${SUBSYSTEM})
        set(LAUNCHER "${CMAKE_COMMAND};-DCHECK=link;-DSETTINGS=${SETTINGS};-DNAME=${SUBSYSTEM};-P;${_ARCH_SYMBOL_CHECKER};--")
        set_target_properties(${PROGRAM} PROPERTIES
            C_LINKER_LAUNCHER "${LAUNCHER}"
            CXX_LINKER_LAUNCHER "${LAUNCHER}"
            LINK_DEPENDS "${SETTINGS};${_ARCH_SYMBOL_CHECKER}"
            RUNTIME_OUTPUT_DIRECTORY "${DIR}/alone"
            EXPORT_COMPILE_COMMANDS OFF)
        list(APPEND PROGRAMS ${PROGRAM})
    endforeach()
    set(${OUT_VAR} "${PROGRAMS}" PARENT_SCOPE)
endfunction()

# Deletes the findings about files that are gone, and what was kept about them.
# FOUND_ELSEWHERE are the files with findings that aren't about one source.
function(_arch_remove_old_findings DIR)
    set(CURRENT "${DIR}/findings/configure.txt" ${FOUND_ELSEWHERE})
    _arch_get(SCRIPTS SCRIPTS)
    foreach(SCRIPT IN LISTS SCRIPTS)
        list(APPEND CURRENT "${DIR}/findings/scripts/${SCRIPT}.txt")
    endforeach()
    foreach(TARGET IN LISTS ARGN)
        string(REGEX REPLACE "^([^|]*)[|].*$" "\\1" SUBSYSTEM "${TARGET}")
        string(REGEX REPLACE "^[^|]*[|]" "" TARGET "${TARGET}")
        get_target_property(SOURCES ${TARGET} SOURCES)
        foreach(SOURCE IN LISTS SOURCES)
            get_target_property(TARGET_DIR ${TARGET} SOURCE_DIR)
            cmake_path(ABSOLUTE_PATH SOURCE BASE_DIRECTORY "${TARGET_DIR}" NORMALIZE)
            cmake_path(RELATIVE_PATH SOURCE BASE_DIRECTORY "${CMAKE_SOURCE_DIR}")
            string(REPLACE "../" "" SOURCE "${SOURCE}")
            list(APPEND CURRENT "${DIR}/findings/${SUBSYSTEM}/${SOURCE}.txt"
                "${DIR}/symbols/${SUBSYSTEM}/${SOURCE}.cmake")
        endforeach()
    endforeach()
    file(GLOB_RECURSE OLD "${DIR}/findings/*.txt" "${DIR}/symbols/*.cmake"
        "${DIR}/functions/*.cmake")
    list(REMOVE_ITEM OLD ${CURRENT})
    if(OLD)
        file(REMOVE ${OLD})
    endif()
endfunction()

# Sets OUT_VAR to the targets in DIR and below that are built by default.
function(_arch_find_targets OUT_VAR DIR)
    get_property(IS_EXCLUDED DIRECTORY "${DIR}" PROPERTY EXCLUDE_FROM_ALL)
    set(FOUND)
    if(NOT IS_EXCLUDED)
        get_property(TARGETS DIRECTORY "${DIR}" PROPERTY BUILDSYSTEM_TARGETS)
        foreach(TARGET IN LISTS TARGETS)
            get_target_property(TYPE ${TARGET} TYPE)
            get_target_property(IS_EXCLUDED ${TARGET} EXCLUDE_FROM_ALL)
            if("${TYPE}" MATCHES "(LIBRARY|EXECUTABLE)$" AND NOT IS_EXCLUDED)
                list(APPEND FOUND ${TARGET})
            endif()
        endforeach()
        get_property(SUBDIRS DIRECTORY "${DIR}" PROPERTY SUBDIRECTORIES)
        foreach(SUBDIR IN LISTS SUBDIRS)
            _arch_find_targets(BELOW "${SUBDIR}")
            list(APPEND FOUND ${BELOW})
        endforeach()
    endif()
    set(${OUT_VAR} "${FOUND}" PARENT_SCOPE)
endfunction()

# Sets OUT_VAR to the files that TARGET lists: its sources, and the headers in its file
# sets, which is all that a header-only library may have.
function(_arch_find_files_of OUT_VAR TARGET)
    set(FILES)
    get_target_property(SOURCES ${TARGET} SOURCES)
    if(SOURCES)
        set(FILES ${SOURCES})
    endif()
    get_target_property(TYPE ${TARGET} TYPE)
    set(PREFIX "")
    if("${TYPE}" STREQUAL "INTERFACE_LIBRARY")
        set(PREFIX INTERFACE_)
    endif()
    get_target_property(SETS ${TARGET} ${PREFIX}HEADER_SETS)
    if(SETS)
        foreach(SET_NAME IN LISTS SETS)
            set(SUFFIX "")
            if(NOT "${SET_NAME}" STREQUAL "HEADERS")
                set(SUFFIX "_${SET_NAME}")
            endif()
            get_target_property(HEADERS ${TARGET} HEADER_SET${SUFFIX})
            if(HEADERS)
                list(APPEND FILES ${HEADERS})
            endif()
        endforeach()
    endif()
    set(${OUT_VAR} "${FILES}" PARENT_SCOPE)
endfunction()

# Sets OUT_VAR to the libraries and programs in DIR and below that are the project's own,
# but aren't subsystems. Those in a submodule, the build directory or a SYSTEM directory
# are someone else's, as are ones without any files.
function(_arch_find_other_targets OUT_VAR DIR)
    set(${OUT_VAR} "" PARENT_SCOPE)
    cmake_path(IS_PREFIX CMAKE_SOURCE_DIR "${DIR}" NORMALIZE IS_INSIDE)
    cmake_path(IS_PREFIX CMAKE_BINARY_DIR "${DIR}" NORMALIZE IS_BUILT)
    get_property(IS_SYSTEM DIRECTORY "${DIR}" PROPERTY SYSTEM)
    if(NOT "${DIR}" STREQUAL "${CMAKE_SOURCE_DIR}"
       AND (NOT IS_INSIDE OR IS_BUILT OR IS_SYSTEM OR EXISTS "${DIR}/.git"))
        return()
    endif()
    _arch_get(SUBSYSTEMS SUBSYSTEMS)
    _arch_get(LIBRARIES LIBRARIES)
    set(FOUND)
    get_property(TARGETS DIRECTORY "${DIR}" PROPERTY BUILDSYSTEM_TARGETS)
    foreach(NAME IN LISTS TARGETS)
        get_target_property(TYPE ${NAME} TYPE)
        _arch_find_files_of(FILES ${NAME})
        if("${TYPE}" MATCHES "(LIBRARY|EXECUTABLE)$" AND FILES AND NOT NAME IN_LIST SUBSYSTEMS
           AND NOT NAME IN_LIST LIBRARIES)
            list(APPEND FOUND ${NAME})
        endif()
    endforeach()
    get_property(SUBDIRS DIRECTORY "${DIR}" PROPERTY SUBDIRECTORIES)
    foreach(SUBDIR IN LISTS SUBDIRS)
        _arch_find_other_targets(BELOW "${SUBDIR}")
        list(APPEND FOUND ${BELOW})
    endforeach()
    set(${OUT_VAR} "${FOUND}" PARENT_SCOPE)
endfunction()

# Sets OUT_VAR to whether PATH is a file or directory of the project itself: not outside
# of it, in the build directory or in a submodule.
function(_arch_is_own OUT_VAR PATH)
    set(${OUT_VAR} FALSE PARENT_SCOPE)
    cmake_path(IS_PREFIX CMAKE_SOURCE_DIR "${PATH}" NORMALIZE IS_INSIDE)
    cmake_path(IS_PREFIX CMAKE_BINARY_DIR "${PATH}" NORMALIZE IS_BUILT)
    if(NOT IS_INSIDE OR (IS_BUILT AND NOT "${CMAKE_BINARY_DIR}" STREQUAL "${CMAKE_SOURCE_DIR}"))
        return()
    endif()
    set(DIR "${PATH}")
    while(NOT "${DIR}" STREQUAL "${CMAKE_SOURCE_DIR}")
        if(EXISTS "${DIR}/.git")
            return()
        endif()
        cmake_path(GET DIR PARENT_PATH DIR)
    endwhile()
    set(${OUT_VAR} TRUE PARENT_SCOPE)
endfunction()

# Sets OUTSIDE to those of the targets after it that have files of the project's own
# which no subsystem and no earlier one of them has, and for each of them:
#
#   OUTSIDE_FILES_<target>    these files
#   OUTSIDE_SOURCES_<target>  those of them that are compiled
#   OUTSIDE_DIRS_<target>     the directories of the files, and the include directories
#                             of the project that the target has itself
function(_arch_find_outside)
    _arch_get(SUBSYSTEMS SUBSYSTEMS)
    foreach(SUBSYSTEM IN LISTS SUBSYSTEMS)
        foreach(KIND PUBLIC_HEADERS SHARED_HEADERS SOURCES)
            _arch_get(FILES "${KIND}_${SUBSYSTEM}")
            foreach(FILE IN LISTS FILES)
                set("IS_TAKEN_${FILE}" TRUE)
            endforeach()
        endforeach()
    endforeach()
    set(OUTSIDE)
    # Libraries come first, as a program is more likely to compile a file of one.
    set(LIBRARIES_FIRST)
    set(PROGRAMS)
    foreach(TARGET IN LISTS ARGN)
        get_target_property(TYPE ${TARGET} TYPE)
        if("${TYPE}" STREQUAL "EXECUTABLE")
            list(APPEND PROGRAMS ${TARGET})
        else()
            list(APPEND LIBRARIES_FIRST ${TARGET})
        endif()
    endforeach()
    foreach(TARGET IN LISTS LIBRARIES_FIRST PROGRAMS)
        get_target_property(TARGET_DIR ${TARGET} SOURCE_DIR)
        _arch_find_files_of(LISTED ${TARGET})
        set(FILES)
        set(COMPILED)
        set(DIRS)
        foreach(FILE IN LISTS LISTED)
            if("${FILE}" MATCHES "\\$<")
                continue()
            endif()
            cmake_path(ABSOLUTE_PATH FILE BASE_DIRECTORY "${TARGET_DIR}" NORMALIZE)
            _arch_is_own(IS_OWN "${FILE}")
            if(NOT IS_OWN OR IS_TAKEN_${FILE} OR NOT EXISTS "${FILE}")
                continue()
            endif()
            set("IS_TAKEN_${FILE}" TRUE)
            list(APPEND FILES "${FILE}")
            if("${FILE}" MATCHES "\\.(c|cc|cpp|cxx|c\\+\\+|C)$")
                list(APPEND COMPILED "${FILE}")
            endif()
            cmake_path(GET FILE PARENT_PATH FILE_DIR)
            list(APPEND DIRS "${FILE_DIR}")
        endforeach()
        if(NOT FILES)
            continue()
        endif()
        # What another target offers to it isn't in these.
        set(PREFIX "")
        get_target_property(TYPE ${TARGET} TYPE)
        if("${TYPE}" STREQUAL "INTERFACE_LIBRARY")
            set(PREFIX INTERFACE_)
        endif()
        get_target_property(SYSTEM_DIRS ${TARGET} INTERFACE_SYSTEM_INCLUDE_DIRECTORIES)
        foreach(PROPERTY ${PREFIX}INCLUDE_DIRECTORIES HEADER_DIRS)
            get_target_property(INCLUDE_DIRS ${TARGET} ${PROPERTY})
            if(NOT INCLUDE_DIRS)
                continue()
            endif()
            foreach(INCLUDE_DIR IN LISTS INCLUDE_DIRS)
                string(REGEX REPLACE "^\\$<BUILD_INTERFACE:(.*)>$" "\\1" INCLUDE_DIR "${INCLUDE_DIR}")
                if("${INCLUDE_DIR}" MATCHES "\\$<" OR INCLUDE_DIR IN_LIST SYSTEM_DIRS)
                    continue()
                endif()
                cmake_path(ABSOLUTE_PATH INCLUDE_DIR BASE_DIRECTORY "${TARGET_DIR}" NORMALIZE)
                string(REGEX REPLACE "/$" "" INCLUDE_DIR "${INCLUDE_DIR}")
                _arch_is_own(IS_OWN "${INCLUDE_DIR}")
                if(IS_OWN)
                    list(APPEND DIRS "${INCLUDE_DIR}")
                endif()
            endforeach()
        endforeach()
        list(REMOVE_DUPLICATES DIRS)
        list(APPEND OUTSIDE ${TARGET})
        set(OUTSIDE_FILES_${TARGET} "${FILES}" PARENT_SCOPE)
        set(OUTSIDE_SOURCES_${TARGET} "${COMPILED}" PARENT_SCOPE)
        set(OUTSIDE_DIRS_${TARGET} "${DIRS}" PARENT_SCOPE)
    endforeach()
    set(OUTSIDE "${OUTSIDE}" PARENT_SCOPE)
endfunction()

# Adds the target architecture-scripts, which runs the project's own checks. Sets
# OUT_VAR to it, or to nothing if there are none.
function(_arch_add_scripts OUT_VAR SETTINGS DIR)
    set(${OUT_VAR} "" PARENT_SCOPE)
    _arch_get(SCRIPTS SCRIPTS)
    if(NOT SCRIPTS)
        return()
    endif()
    include("${DIR}/headers.cmake")
    set(STAMPS)
    foreach(SCRIPT IN LISTS SCRIPTS)
        _arch_get(COMMAND "SCRIPT_${SCRIPT}_COMMAND")
        _arch_get(DEPENDS "SCRIPT_${SCRIPT}_DEPENDS")
        set(STAMP "${DIR}/scripts/${SCRIPT}.stamp")
        add_custom_command(OUTPUT "${STAMP}"
            COMMAND ${CMAKE_COMMAND}
                    -DCHECK=script
                    -DSETTINGS=${SETTINGS}
                    -DNAME=${SCRIPT}
                    -DSTAMP=${STAMP}
                    -P ${_ARCH_CHECKER} -- ${COMMAND}
            DEPENDS ${LISTED_FILES} ${DEPENDS} "${_ARCH_CHECKER}"
            COMMENT "Checking the architecture (${SCRIPT})"
            VERBATIM)
        list(APPEND STAMPS "${STAMP}")
    endforeach()
    add_custom_target(architecture-scripts DEPENDS ${STAMPS})
    set(${OUT_VAR} architecture-scripts PARENT_SCOPE)
endfunction()

# Prints the warnings at the end of every build, after everything else that is
# built by default. The arguments after SETTINGS are the targets that are checked,
# which are all that check-architecture builds.
function(_arch_add_targets SETTINGS)
    _arch_find_targets(TARGETS "${CMAKE_SOURCE_DIR}")
    add_custom_target(architecture-summary ALL
        COMMAND ${CMAKE_COMMAND}
                -DCHECK=summary
                -DSETTINGS=${SETTINGS}
                -P ${_ARCH_CHECKER}
        COMMENT ""
        VERBATIM)
    add_custom_target(check-architecture
        COMMAND ${CMAKE_COMMAND}
                -DCHECK=check
                -DSETTINGS=${SETTINGS}
                -P ${_ARCH_CHECKER}
        COMMENT ""
        USES_TERMINAL
        VERBATIM)
    if(TARGETS OR ARGN)
        add_dependencies(architecture-summary ${TARGETS} ${ARGN})
    endif()
    if(ARGN)
        add_dependencies(check-architecture ${ARGN})
    endif()
endfunction()

# Writes what architectureCheck.cmake needs to know to SETTINGS. EDGES_<subsystem>
# are the subsystems that each uses, <rule>_<subsystem>_... are the policies about the
# project as a whole, and the arguments after DIR are the subsystems.
function(_arch_write_settings SETTINGS DIR)
    set(SOURCE_DIR "${CMAKE_SOURCE_DIR}")
    set(BUILD_DIR "${CMAKE_BINARY_DIR}")
    set(GENERATOR "${CMAKE_GENERATOR}")
    set(WARNINGS_AS_ERRORS "${ARCHITECTURE_WARNINGS_AS_ERRORS}")
    set(ACCEPTED_NAME "${ARCHITECTURE_ACCEPTED_FILE}")
    set(SUBSYSTEMS ${ARGN})
    set(OWNERS ${ARGN} ${OUTSIDE})
    cmake_path(ABSOLUTE_PATH ARCHITECTURE_ACCEPTED_FILE BASE_DIRECTORY "${CMAKE_SOURCE_DIR}"
        OUTPUT_VARIABLE ACCEPTED_FILE)
    set(OBJDUMP "${CMAKE_OBJDUMP}")
    set(CTAGS "${CTAGS_EXECUTABLE}")
    set(SYMBOLS_DIR "${DIR}/symbols")
    set(API_DIR "${DIR}/api")
    set(FUNCTIONS_DIR "${DIR}/functions")
    _arch_get(REACH_COUNT REACH_COUNT)
    _arch_get(REACH_CODE REACH_CODE)
    set(KEYS SOURCE_DIR BUILD_DIR DIR GENERATOR WARNINGS_AS_ERRORS ACCEPTED_NAME
        ACCEPTED_FILE SUBSYSTEMS OUTSIDE OWNERS OBJDUMP CTAGS CTAGS_VERSION SYMBOLS_DIR API_DIR REACH_COUNT
        FUNCTIONS_DIR CLANG_TIDY_VERSION NARROW_COUNT OTHER_LIBRARIES RESULT_TYPES)
    set(RESULT_TYPES "${_ARCH_PATTERNS_IGNORABLE_RESULT}")
    _arch_get(NARROW_POLICIES NARROW_POLICIES)
    set(NARROW_COUNT 0)
    foreach(NUMBER IN LISTS NARROW_POLICIES)
        math(EXPR NARROW_COUNT "${NARROW_COUNT} + 1")
        set(NARROW "NARROW_${NARROW_COUNT}")
        foreach(KEY SCOPE NAME RULE CALL PLACE ${_ARCH_LEVEL_KEYS} INSTEAD)
            _arch_get(${NARROW}_${KEY} "POLICY_${NUMBER}_${KEY}")
        endforeach()
        _arch_get(${NARROW}_WHY "POLICY_${NUMBER}_BECAUSE")
        foreach(KEY SCOPE NAME RULE CALL PLACE ${_ARCH_LEVEL_KEYS} WHY INSTEAD)
            list(APPEND KEYS ${NARROW}_${KEY})
        endforeach()
    endforeach()
    foreach(SUBSYSTEM IN LISTS SUBSYSTEMS)
        set(USED_BY_COUNT_${SUBSYSTEM} 0)
        foreach(OTHER IN LISTS SUBSYSTEMS)
            if(SUBSYSTEM IN_LIST EDGES_${OTHER})
                math(EXPR USED_BY_COUNT_${SUBSYSTEM} "${USED_BY_COUNT_${SUBSYSTEM}} + 1")
            endif()
        endforeach()
        foreach(KEY PLACE LIBRARY SOURCES PUBLIC_HEADERS SHARED_HEADERS DEPENDS PRIVATE_DEPENDS)
            _arch_get(${KEY} "${KEY}_${SUBSYSTEM}")
        endforeach()
        set(PLACE_${SUBSYSTEM} "${PLACE}")
        set(LIBRARY_${SUBSYSTEM} "${LIBRARY}")
        set(FILES_${SUBSYSTEM} ${SOURCES} ${PUBLIC_HEADERS} ${SHARED_HEADERS})
        set(USES_${SUBSYSTEM} ${DEPENDS} ${PRIVATE_DEPENDS})
        list(REMOVE_DUPLICATES USES_${SUBSYSTEM})
        list(LENGTH PUBLIC_HEADERS PUBLIC_COUNT_${SUBSYSTEM})
        set(HAS_SOURCES_${SUBSYSTEM} FALSE)
        if(SOURCES)
            set(HAS_SOURCES_${SUBSYSTEM} TRUE)
        endif()
        _arch_has_c_headers(C_HEADERS_${SUBSYSTEM} ${SUBSYSTEM})
        foreach(KEY PLACE LIBRARY FILES USES PUBLIC_COUNT USED_BY_COUNT HEADERS HAS_SOURCES
                C_HEADERS)
            list(APPEND KEYS ${KEY}_${SUBSYSTEM})
        endforeach()
    endforeach()
    foreach(TARGET IN LISTS OUTSIDE)
        set(FILES_${TARGET} ${OUTSIDE_FILES_${TARGET}})
        set(C_SOURCES ${OUTSIDE_SOURCES_${TARGET}})
        list(FILTER C_SOURCES INCLUDE REGEX "\\.c$")
        set(C_HEADERS_${TARGET} FALSE)
        if(C_SOURCES)
            set(C_HEADERS_${TARGET} TRUE)
        endif()
        list(APPEND KEYS FILES_${TARGET} C_HEADERS_${TARGET})
    endforeach()
    foreach(OWNER IN LISTS OWNERS)
        foreach(KEY ERROR_RETURNS ERROR_THROWS THROW_SET)
            list(APPEND KEYS ${KEY}_${OWNER})
        endforeach()
        foreach(RULE IN LISTS _ARCH_PROJECT_RULES)
            foreach(KEY IN LISTS _ARCH_LEVEL_KEYS ITEMS WHY INSTEAD)
                list(APPEND KEYS ${RULE}_${OWNER}_${KEY})
            endforeach()
        endforeach()
        foreach(RULE IN LISTS _ARCH_CLASS_RULES)
            list(APPEND KEYS ${RULE}_${OWNER}_IS_FINAL)
        endforeach()
    endforeach()
    foreach(NUMBER IN LISTS PATH_POLICIES)
        _arch_get(RULE "POLICY_${NUMBER}_RULE")
        if("${RULE}" STREQUAL "ERROR_STYLE")
            foreach(OWNER IN LISTS OWNERS)
                foreach(KEY ERROR_RETURNS ERROR_THROWS THROW_SET)
                    list(APPEND KEYS ${KEY}_PATH_${NUMBER}_${OWNER})
                endforeach()
            endforeach()
        endif()
    endforeach()
    set(CODE "${REACH_CODE}")
    foreach(KEY IN LISTS KEYS)
        string(APPEND CODE "set(${KEY} [=====[${${KEY}}]=====])\n")
    endforeach()
    _arch_path_code(PATH_CODE)
    _arch_write("${SETTINGS}" "${CODE}${PATH_CODE}" IGNORED)
endfunction()

# Sets <rule>_<OWNER>_... in the caller to what _arch_find_values() has found, for those
# that are checked for the project as a whole.
macro(_arch_set_project_rules OWNER)
    foreach(RULE IN LISTS _ARCH_PROJECT_RULES)
        foreach(KEY IN LISTS _ARCH_LEVEL_KEYS ITEMS WHY INSTEAD IS_FINAL)
            set(${RULE}_${OWNER}_${KEY} "${RULE_${RULE}_${KEY}}")
        endforeach()
    endforeach()
endmacro()

# Sets HAS_<rule> in the caller for those that are on.
macro(_arch_find_used_rules)
    foreach(RULE IN LISTS _ARCH_SYMBOL_RULES _ARCH_API_RULES _ARCH_CLASS_RULES
            _ARCH_CALL_RULES _ARCH_TYPE_RULES _ARCH_FILE_RULES)
        if(NOT "${RULE_${RULE}_LEVEL}" STREQUAL "OFF")
            set(HAS_${RULE} TRUE)
        endif()
    endforeach()
endmacro()

# Sets what the ERROR_STYLE in LEVEL and TYPES allows for OWNER, whose library is
# LIBRARY, as ERROR_RETURNS_<KEY>, ERROR_THROWS_<KEY> and THROW_SET_<KEY> in the caller.
macro(_arch_find_style KEY OWNER LIBRARY LEVEL TYPES)
    set(STYLE)
    if(NOT "${LEVEL}" STREQUAL "OFF")
        set(STYLE ${TYPES})
    endif()
    _arch_fill_names(STYLE ${OWNER} "${LIBRARY}" ${STYLE})
    _arch_split_style(STYLE ${STYLE})
    set(ERROR_RETURNS_${KEY} "${STYLE_RETURNS}")
    set(ERROR_THROWS_${KEY} "${STYLE_THROWS}")
    set(THROW_SET_${KEY} "")
    if(NOT "${STYLE_THROWS}" STREQUAL "")
        _arch_match_thrown(MATCHER ${STYLE_THROWS})
        if(NOT MATCHER IN_LIST THROW_SETS)
            list(APPEND THROW_SETS "${MATCHER}")
        endif()
        list(FIND THROW_SETS "${MATCHER}" THROW_SET_${KEY})
    endif()
endmacro()

# Writes what architectureRun.cmake needs to check the files of OWNER, a subsystem or a
# target outside them, to DIR/OWNER.cmake. CODE is what it has to start with.
function(_arch_write_wrapper_config DIR OWNER CODE)
    set(SUBSYSTEM ${OWNER})
    set(IS_OUTSIDE FALSE)
    set(HEADERS_ALONE TRUE)
    if(OWNER IN_LIST OUTSIDE)
        set(IS_OUTSIDE TRUE)
        set(ROW_COUNT 0)
        set(HEADERS_ALONE FALSE)
    elseif("${RULE_SELF_CONTAINED_HEADERS_LEVEL}" STREQUAL "OFF")
        set(HEADERS_ALONE FALSE)
    endif()
    _arch_get(LIBRARY "LIBRARY_${OWNER}")
    _arch_get(DEPENDS "DEPENDS_${OWNER}")
    _arch_get(PRIVATE_DEPENDS "PRIVATE_DEPENDS_${OWNER}")
    _arch_expand(DEPENDS ${DEPENDS})
    _arch_expand(PRIVATE_DEPENDS ${PRIVATE_DEPENDS})
    set(SOURCE_DIR "${CMAKE_SOURCE_DIR}")
    set(BUILD_DIR "${CMAKE_BINARY_DIR}")
    set(FINDINGS_DIR "${DIR}/findings")
    set(HEADERS_FILE "${DIR}/headers.cmake")
    set(WARNINGS_AS_ERRORS "${ARCHITECTURE_WARNINGS_AS_ERRORS}")
    set(ACCEPTED_NAME "${ARCHITECTURE_ACCEPTED_FILE}")
    set(KNOWN_FILE "${DIR}/known.cmake")
    set(OBJDUMP "${CMAKE_OBJDUMP}")
    set(SYMBOLS_DIR "${DIR}/symbols")
    set(USERS "${USERS_${OWNER}}")
    foreach(KEY SUBSYSTEM IS_OUTSIDE LIBRARY DEPENDS PRIVATE_DEPENDS USERS HEADERS_ALONE
            ROW_COUNT SOURCE_DIR BUILD_DIR FINDINGS_DIR HEADERS_FILE WARNINGS_AS_ERRORS
            ACCEPTED_NAME ACCEPTED_FILE KNOWN_FILE OBJDUMP SYMBOLS_DIR)
        string(APPEND CODE "set(${KEY} [=====[${${KEY}}]=====])\n")
    endforeach()
    foreach(RULE UNDECLARED_DEPENDENCY PRIVATE_HEADER PARENT_INCLUDE UNOWNED_HEADER
            SELF_CONTAINED_HEADERS HEADERS_COMPILE_AS_CXX WRITABLE_GLOBAL HIDDEN_STATE)
        foreach(KEY RULE LEVEL WHY INSTEAD)
            string(APPEND CODE "set(RULE_${RULE}_${KEY} [=====[${RULE_${RULE}_${KEY}}]=====])\n")
        endforeach()
    endforeach()
    foreach(USED IN LISTS EDGES_${OWNER})
        foreach(VIA IN LISTS EDGES_${USED})
            if(NOT VIA IN_LIST EDGES_${OWNER} AND NOT DEFINED "VIA_${OWNER}_${VIA}")
                set("VIA_${OWNER}_${VIA}" "${USED}")
                string(APPEND CODE "set(VIA_${VIA} [=====[${USED}]=====])\n")
            endif()
        endforeach()
    endforeach()
    _arch_path_code(PATH_CODE)
    _arch_write("${DIR}/${OWNER}.cmake" "${CODE}${PATH_CODE}" IGNORED)
endfunction()

# ---- Policies for paths ------------------------------------------------------

# Sets REACH_<n> in the caller to the owners of the files that the pattern of the PATHS
# policy n can match, without "-". DIR has headers.cmake.
function(_arch_find_path_reach DIR)
    include("${DIR}/headers.cmake")
    set(SOURCE_DIR "${CMAKE_SOURCE_DIR}")
    set(BUILD_DIR "${CMAKE_BINARY_DIR}")
    set(OWNED_FILES ${LISTED_FILES} ${OUTSIDE_FILES})
    set(OWNED_DIRS)
    foreach(FILE IN LISTS OWNED_FILES)
        cmake_path(GET FILE PARENT_PATH FILE_DIR)
        list(APPEND OWNED_DIRS "${FILE_DIR}")
    endforeach()
    foreach(TARGET IN LISTS OUTSIDE)
        list(APPEND OWNED_DIRS ${OUTSIDE_DIRS_${TARGET}})
    endforeach()
    list(REMOVE_DUPLICATES OWNED_DIRS)
    list(REMOVE_ITEM OWNED_DIRS "${SOURCE_DIR}")
    _arch_get(NUMBERS PATH_POLICIES)
    foreach(NUMBER IN LISTS NUMBERS)
        _arch_get(NAME "POLICY_${NUMBER}_NAME")
        _arch_find_reach(REACH "${NAME}")
        list(REMOVE_ITEM REACH -)
        set(REACH_${NUMBER} "${REACH}" PARENT_SCOPE)
    endforeach()
endfunction()

# Sets OUT_VAR to the PATHS policies about RULE whose patterns match all that PATTERN
# does, apart from itself.
function(_arch_find_wider_paths OUT_VAR RULE PATTERN)
    string(REGEX REPLACE "[*]$" "" START "${PATTERN}")
    set(FOUND)
    _arch_get(NUMBERS PATH_POLICIES)
    foreach(NUMBER IN LISTS NUMBERS)
        _arch_get(OTHER_RULE "POLICY_${NUMBER}_RULE")
        _arch_get(OTHER "POLICY_${NUMBER}_NAME")
        _arch_path_covers(IS_WIDER "${OTHER}" "${START}")
        if("${OTHER_RULE}" STREQUAL "${RULE}" AND IS_WIDER AND "${OTHER}" MATCHES "[*]$"
           AND NOT "${OTHER}" STREQUAL "${PATTERN}")
            list(APPEND FOUND ${NUMBER})
        endif()
    endforeach()
    set(${OUT_VAR} "${FOUND}" PARENT_SCOPE)
endfunction()

# Stops if a PATHS policy that can hold in the files of OWNER is looser than what holds
# there without it, and has no BECAUSE, or a wider one is FINAL. With an empty OWNER,
# those that can't hold in anyone's files are compared with what holds for the whole
# project. RULE_<rule>_... in the caller are what holds there.
function(_arch_check_path_policies OWNER)
    _arch_get(NUMBERS PATH_POLICIES)
    foreach(NUMBER IN LISTS NUMBERS)
        if("${OWNER}" STREQUAL "")
            if(NOT "${REACH_${NUMBER}}" STREQUAL "")
                continue()
            endif()
        elseif(NOT "${OWNER}" IN_LIST REACH_${NUMBER})
            continue()
        endif()
        foreach(KEY NAME RULE BECAUSE CALL ${_ARCH_LEVEL_KEYS})
            _arch_get(NEW_${KEY} "POLICY_${NUMBER}_${KEY}")
        endforeach()
        foreach(KEY IN LISTS _ARCH_LEVEL_KEYS)
            set(WIDE_${KEY} "${RULE_${NEW_RULE}_${KEY}}")
        endforeach()
        set(FINAL_CALL "${RULE_${NEW_RULE}_FINAL_CALL}")

        _arch_find_wider_paths(WIDER ${NEW_RULE} "${NEW_NAME}")
        set(PATTERNS)
        foreach(OTHER IN LISTS WIDER)
            _arch_get(PATTERN "POLICY_${OTHER}_NAME")
            list(APPEND PATTERNS "${PATTERN}")
            set("NUMBER_OF_${PATTERN}" ${OTHER})
            _arch_get(IS_FINAL "POLICY_${OTHER}_FINAL")
            if(IS_FINAL)
                _arch_get(FINAL_CALL "POLICY_${OTHER}_CALL")
            endif()
        endforeach()
        _arch_find_longest(PATTERN ${PATTERNS})
        if(NOT "${PATTERN}" STREQUAL "")
            foreach(KEY IN LISTS _ARCH_LEVEL_KEYS)
                _arch_get(WIDE_${KEY} "POLICY_${NUMBER_OF_${PATTERN}}_${KEY}")
            endforeach()
        endif()

        _arch_is_looser(IS_LOOSER NEW WIDE)
        if(NOT IS_LOOSER)
            continue()
        endif()
        set(IS_LOOSER_THAN "is looser than")
        if("${NEW_RULE}" IN_LIST _ARCH_PATTERN_RULES)
            set(IS_LOOSER_THAN "isn't the same as")
        endif()
        set(THERE "more widely")
        if(NOT "${OWNER}" STREQUAL "")
            set(THERE "to ${OWNER}")
        endif()
        if(NOT "${FINAL_CALL}" STREQUAL "")
            message(FATAL_ERROR "${NEW_CALL} ${IS_LOOSER_THAN} what applies ${THERE}, which is FINAL with ${FINAL_CALL}")
        elseif("${NEW_BECAUSE}" STREQUAL "")
            message(FATAL_ERROR "${NEW_CALL} ${IS_LOOSER_THAN} what applies ${THERE}, so it needs BECAUSE")
        endif()
    endforeach()
endfunction()

# Sets OUT_VAR to code that sets PATHS_FOR_<rule> and PATH_<n>_..., which the scripts
# read the PATHS policies from.
function(_arch_path_code OUT_VAR)
    set(CODE "")
    set(RULES)
    _arch_get(NUMBERS PATH_POLICIES)
    foreach(NUMBER IN LISTS NUMBERS)
        _arch_get(RULE "POLICY_${NUMBER}_RULE")
        list(APPEND RULES ${RULE})
        list(APPEND PATHS_FOR_${RULE} ${NUMBER})
        foreach(KEY NAME CALL ${_ARCH_LEVEL_KEYS} INSTEAD BECAUSE FINAL)
            _arch_get(${KEY} "POLICY_${NUMBER}_${KEY}")
        endforeach()
        set(WHY "${BECAUSE}")
        set(IS_FINAL "${FINAL}")
        _arch_get(NAME "POLICY_${NUMBER}_NAME")
        _arch_find_wider_paths(WIDER ${RULE} "${NAME}")
        foreach(OTHER IN LISTS WIDER)
            _arch_get(OTHER_FINAL "POLICY_${OTHER}_FINAL")
            if(OTHER_FINAL)
                set(IS_FINAL TRUE)
            endif()
        endforeach()
        foreach(KEY NAME CALL ${_ARCH_LEVEL_KEYS} WHY INSTEAD IS_FINAL)
            string(APPEND CODE "set(PATH_${NUMBER}_${KEY} [=====[${${KEY}}]=====])\n")
        endforeach()
    endforeach()
    list(REMOVE_DUPLICATES RULES)
    foreach(RULE IN LISTS RULES)
        string(APPEND CODE "set(PATHS_FOR_${RULE} [=====[${PATHS_FOR_${RULE}}]=====])\n")
    endforeach()
    set(${OUT_VAR} "${CODE}" PARENT_SCOPE)
endfunction()

# ---- Putting it together -----------------------------------------------------

# Stops if the project isn't in a Git repository.
function(_arch_require_git)
    find_package(Git QUIET)
    set(STATUS 1)
    if(GIT_EXECUTABLE)
        execute_process(
            COMMAND "${GIT_EXECUTABLE}" rev-parse --git-dir
            WORKING_DIRECTORY "${CMAKE_SOURCE_DIR}"
            RESULT_VARIABLE STATUS
            OUTPUT_QUIET
            ERROR_QUIET)
    endif()
    if(NOT "${STATUS}" STREQUAL "0")
        message(FATAL_ERROR "The architecture policies need the project to be in a Git repository. To build without them, use -DARCHITECTURE_ENFORCE=OFF.")
    endif()
endfunction()

# Sets OUT_VAR to whether there is anything to enforce, as far as it has been declared.
function(_arch_is_declared OUT_VAR)
    _arch_get(COUNT POLICY_COUNT)
    _arch_get(PRESET PRESET)
    _arch_get(SUBSYSTEMS SUBSYSTEMS)
    set(FOUND FALSE)
    if(COUNT OR PRESET)
        set(FOUND TRUE)
    endif()
    foreach(SUBSYSTEM IN LISTS SUBSYSTEMS)
        _arch_get(IS_ENFORCED "ENFORCED_${SUBSYSTEM}")
        if(IS_ENFORCED)
            set(FOUND TRUE)
        endif()
    endforeach()
    set(${OUT_VAR} ${FOUND} PARENT_SCOPE)
endfunction()

# Runs once the top-level project has been read.
function(_arch_finish)
    _arch_get(SUBSYSTEMS SUBSYSTEMS)
    _arch_get(LIBRARIES LIBRARIES)
    list(REMOVE_DUPLICATES LIBRARIES)
    _arch_set(LIBRARIES "${LIBRARIES}")
    _arch_get(COUNT POLICY_COUNT)
    if(NOT COUNT)
        _arch_set(POLICY_COUNT 0)
    endif()
    # Before this adds any for its checks.
    _arch_find_other_targets(OTHER_TARGETS "${CMAKE_SOURCE_DIR}")
    _arch_check_names()
    foreach(LIBRARY IN LISTS LIBRARIES)
        _arch_gather(${LIBRARY})
    endforeach()

    set(ENFORCED)
    foreach(SUBSYSTEM IN LISTS SUBSYSTEMS)
        _arch_get(IS_ENFORCED "ENFORCED_${SUBSYSTEM}")
        if(IS_ENFORCED)
            list(APPEND ENFORCED ${SUBSYSTEM})
        endif()
    endforeach()
    # The check script and the hooks look at this first.
    set(DIR "${CMAKE_BINARY_DIR}/architecture")
    _arch_is_declared(IS_DECLARED)
    if(NOT IS_DECLARED)
        file(REMOVE "${DIR}/state.txt")
        return()
    elseif(NOT ARCHITECTURE_ENFORCE)
        message(STATUS "Architecture policies are not enforced, as ARCHITECTURE_ENFORCE is off")
        _arch_write("${DIR}/state.txt" "off\n" IGNORED)
        return()
    endif()
    get_property(IS_TOO_LATE GLOBAL PROPERTY _ANALYSIS_LOOKS_FOR_LOOPS)
    if(IS_TOO_LATE)
        message(WARNING "The architecture policies come after add_static_analysis(), so check quick and check full still look for loops of files and measure the functions themselves. Move add_static_analysis() after them.")
    endif()
    _arch_require_git()
    _arch_write("${DIR}/state.txt" "on\n" IGNORED)
    cmake_path(ABSOLUTE_PATH ARCHITECTURE_ACCEPTED_FILE BASE_DIRECTORY "${CMAKE_SOURCE_DIR}"
        OUTPUT_VARIABLE ACCEPTED_FILE)
    if(EXISTS "${ACCEPTED_FILE}")
        # Warnings that are found while configuring have to be looked at again.
        set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${ACCEPTED_FILE}")
    endif()

    _arch_find_outside(${OTHER_TARGETS})
    set(OTHER_LIBRARIES)
    if(ENFORCED)
        # Without any subsystem, there are no boundaries to speak of.
        foreach(TARGET IN LISTS OTHER_TARGETS)
            get_target_property(TYPE ${TARGET} TYPE)
            if("${TYPE}" MATCHES "LIBRARY$")
                list(APPEND OTHER_LIBRARIES ${TARGET})
            endif()
        endforeach()
    endif()
    _arch_write_headers("${DIR}")
    _arch_get(PATH_POLICIES PATH_POLICIES)
    # The rules that a PATHS policy turns on somewhere.
    set(PATH_RULES)
    foreach(NUMBER IN LISTS PATH_POLICIES)
        _arch_get(RULE "POLICY_${NUMBER}_RULE")
        _arch_get(LEVEL "POLICY_${NUMBER}_LEVEL")
        if(NOT "${LEVEL}" STREQUAL "OFF")
            list(APPEND PATH_RULES ${RULE})
            set(HAS_${RULE} TRUE)
        endif()
    endforeach()
    _arch_find_path_reach("${DIR}")
    _arch_find_obstacle(OBSTACLE)
    if(OBSTACLE)
        message(WARNING "What files include can't be checked against the architecture policies, as ${OBSTACLE}.")
    endif()

    foreach(SUBSYSTEM IN LISTS SUBSYSTEMS)
        _arch_get(DEPENDS "DEPENDS_${SUBSYSTEM}")
        _arch_get(PRIVATE_DEPENDS "PRIVATE_DEPENDS_${SUBSYSTEM}")
        _arch_expand(EDGES_${SUBSYSTEM} ${DEPENDS} ${PRIVATE_DEPENDS})
        _arch_get(LIBRARY "LIBRARY_${SUBSYSTEM}")
        if(LIBRARY)
            foreach(USED IN LISTS EDGES_${SUBSYSTEM})
                _arch_get(USED_LIBRARY "LIBRARY_${USED}")
                if(USED_LIBRARY AND NOT "${USED_LIBRARY}" STREQUAL "${LIBRARY}")
                    list(APPEND LIBRARY_EDGES_${LIBRARY} ${USED_LIBRARY})
                endif()
            endforeach()
        endif()
    endforeach()

    foreach(SUBSYSTEM IN LISTS SUBSYSTEMS)
        _arch_reach(REACHED ${SUBSYSTEM})
        foreach(USED IN LISTS REACHED)
            list(APPEND USERS_${USED} ${SUBSYSTEM})
        endforeach()
    endforeach()

    set(CHECKED)
    set(MEASURED)
    # What may be thrown, once for all the subsystems that have the same.
    set(THROW_SETS)
    # One function or type can have a policy for a rule that is off otherwise.
    _arch_get(NARROW_POLICIES NARROW_POLICIES)
    foreach(NUMBER IN LISTS NARROW_POLICIES)
        _arch_get(RULE "POLICY_${NUMBER}_RULE")
        _arch_get(LEVEL "POLICY_${NUMBER}_LEVEL")
        if(NOT "${LEVEL}" STREQUAL "OFF")
            set(HAS_${RULE} TRUE)
        endif()
    endforeach()
    foreach(SUBSYSTEM IN LISTS ENFORCED)
        _arch_find_values(${SUBSYSTEM})
        _arch_check_path_policies(${SUBSYSTEM})
        _arch_check_count()
        _arch_check_exposed()
        _arch_find_rows(${SUBSYSTEM} "${EDGES_${SUBSYSTEM}}")
        _arch_set_project_rules(${SUBSYSTEM})
        _arch_find_used_rules()
        _arch_get(LIBRARY "LIBRARY_${SUBSYSTEM}")
        _arch_find_style(${SUBSYSTEM} ${SUBSYSTEM} "${LIBRARY}" "${RULE_ERROR_STYLE_LEVEL}"
            "${RULE_ERROR_STYLE_LIMIT}")
        # Headers that the build makes may not exist by then.
        set(HEADERS_${SUBSYSTEM})
        set(API_FILES_${SUBSYSTEM})
        foreach(KIND PUBLIC_HEADERS SHARED_HEADERS SOURCES)
            _arch_get(FILES "${KIND}_${SUBSYSTEM}")
            foreach(FILE IN LISTS FILES)
                if(EXISTS "${FILE}")
                    list(APPEND API_FILES_${SUBSYSTEM} "${FILE}")
                    if(NOT "${KIND}" STREQUAL "SOURCES")
                        list(APPEND HEADERS_${SUBSYSTEM} "${FILE}")
                    endif()
                endif()
            endforeach()
        endforeach()
        if(OBSTACLE)
            continue()
        endif()
        _arch_get(LIBRARY "LIBRARY_${SUBSYSTEM}")
        _arch_get(DEPENDS "DEPENDS_${SUBSYSTEM}")
        _arch_get(PRIVATE_DEPENDS "PRIVATE_DEPENDS_${SUBSYSTEM}")
        _arch_expand(DEPENDS ${DEPENDS})
        _arch_expand(PRIVATE_DEPENDS ${PRIVATE_DEPENDS})

        set(CODE "${ROWS}")
        _arch_add_header_checks(HEADERS_TARGET ${SUBSYSTEM} "${DIR}")
        _arch_write_wrapper_config("${DIR}" ${SUBSYSTEM} "${CODE}")
        foreach(TARGET IN LISTS SUBSYSTEM HEADERS_TARGET)
            get_target_property(TYPE ${TARGET} TYPE)
            if(NOT "${TYPE}" STREQUAL "INTERFACE_LIBRARY")
                _arch_wrap_compiler(${TARGET} "${DIR}/${SUBSYSTEM}.cmake" "${DIR}")
                list(APPEND CHECKED "${SUBSYSTEM}|${TARGET}")
            endif()
        endforeach()
        get_target_property(TYPE ${SUBSYSTEM} TYPE)
        if(NOT "${TYPE}" STREQUAL "INTERFACE_LIBRARY")
            list(APPEND MEASURED "${SUBSYSTEM}|${SUBSYSTEM}")
        elseif(HEADERS_TARGET)
            # Perhaps no source includes its headers but these.
            list(APPEND MEASURED "${SUBSYSTEM}|${HEADERS_TARGET}")
        endif()
    endforeach()

    _arch_find_values("")
    # Those that can't hold in any file are compared with what holds for all of them.
    _arch_check_path_policies("")
    foreach(TARGET IN LISTS OUTSIDE)
        _arch_check_path_policies(${TARGET})
    endforeach()
    _arch_find_loops("subsystems" ${ENFORCED})
    foreach(LIBRARY IN LISTS LIBRARIES)
        set(EDGES_${LIBRARY} ${LIBRARY_EDGES_${LIBRARY}})
    endforeach()
    _arch_find_loops("libraries" ${LIBRARIES})

    # Outside subsystems, the global values hold of the rules about the code itself.
    set(CHECKED_LATER)
    set(BUILT_OUTSIDE)
    if(OUTSIDE)
        _arch_find_targets(BUILT "${CMAKE_SOURCE_DIR}")
        foreach(RULE IN LISTS _ARCH_VALUE_RULES)
            if(NOT "${RULE}" IN_LIST _ARCH_ANYWHERE_RULES)
                set(RULE_${RULE}_LEVEL OFF)
            endif()
        endforeach()
        _arch_find_used_rules()
    endif()
    foreach(TARGET IN LISTS OUTSIDE)
        _arch_set_project_rules(${TARGET})
        _arch_find_style(${TARGET} ${TARGET} "" "${RULE_ERROR_STYLE_LEVEL}"
            "${RULE_ERROR_STYLE_LIMIT}")
        set(API_FILES_${TARGET} ${OUTSIDE_FILES_${TARGET}})
        if(OBSTACLE OR "${OUTSIDE_SOURCES_${TARGET}}" STREQUAL "")
            continue()
        endif()
        list(APPEND MEASURED "${TARGET}|${TARGET}")
        if("${RULE_PARENT_INCLUDE_LEVEL}${RULE_WRITABLE_GLOBAL_LEVEL}${RULE_HIDDEN_STATE_LEVEL}"
           STREQUAL "OFFOFFOFF" AND "${RULE_NO_FILE_LOOPS_LEVEL}" STREQUAL "OFF"
           AND NOT "PARENT_INCLUDE" IN_LIST PATH_RULES
           AND NOT "WRITABLE_GLOBAL" IN_LIST PATH_RULES
           AND NOT "HIDDEN_STATE" IN_LIST PATH_RULES
           AND NOT "NO_FILE_LOOPS" IN_LIST PATH_RULES)
            continue()
        endif()
        _arch_write_wrapper_config("${DIR}" ${TARGET} "")
        _arch_wrap_compiler(${TARGET} "${DIR}/${TARGET}.cmake" "${DIR}")
        # Building what isn't built by default could fail for reasons of its own, so
        # that is only checked when somebody does build it.
        if("${TARGET}" IN_LIST BUILT)
            list(APPEND CHECKED "${TARGET}|${TARGET}")
            list(APPEND BUILT_OUTSIDE ${TARGET})
        else()
            list(APPEND CHECKED_LATER "${TARGET}|${TARGET}")
        endif()
    endforeach()

    foreach(NUMBER IN LISTS PATH_POLICIES)
        _arch_get(RULE "POLICY_${NUMBER}_RULE")
        if("${RULE}" STREQUAL "ERROR_STYLE")
            _arch_get(LEVEL "POLICY_${NUMBER}_LEVEL")
            _arch_get(TYPES "POLICY_${NUMBER}_LIMIT")
            foreach(OWNER IN LISTS ENFORCED OUTSIDE)
                _arch_get(LIBRARY "LIBRARY_${OWNER}")
                _arch_find_style("PATH_${NUMBER}_${OWNER}" ${OWNER} "${LIBRARY}" "${LEVEL}"
                    "${TYPES}")
            endforeach()
        endif()
    endforeach()

    _arch_find_ctags(CTAGS_VERSION)
    if("${CTAGS_VERSION}" STREQUAL "")
        _arch_report_tool(ctags "Install Universal Ctags, or set CTAGS_EXECUTABLE to it."
            ${_ARCH_API_RULES} ${_ARCH_TYPE_RULES} ${_ARCH_FIELD_RULES} ${_ARCH_CALL_RULES}
            ${_ARCH_RESULT_RULES} ${_ARCH_OWNER_RULES} SWAPPABLE_PARAMETERS REPEATED_DEFINITION)
    endif()
    _arch_find_clang("${CTAGS_VERSION}")
    if(OBSTACLE)
        # There is no compile_commands.json then either.
        set(CLANG_TIDY_VERSION "")
    endif()
    if("${CLANG_TIDY_VERSION}" STREQUAL "")
        set(MEASURED)
    endif()
    _arch_get(REACH_COUNT REACH_COUNT)
    if(REACH_COUNT)
        set(HAS_MAY_NOT_REACH TRUE)
    endif()
    if(NOT CMAKE_OBJDUMP)
        _arch_report_tool(objdump "Install it, or set CMAKE_OBJDUMP to it."
            ${_ARCH_SYMBOL_RULES} MAY_NOT_REACH)
    endif()

    # What each of these looks at comes from the settings.
    set(SETTINGS "${DIR}/settings.cmake")
    _arch_write_settings("${SETTINGS}" "${DIR}" ${ENFORCED})
    set(FOUND_ELSEWHERE)
    set(MORE_TARGETS)
    if(NOT "${CTAGS_VERSION}" STREQUAL "")
        _arch_add_api(API_TARGET "${SETTINGS}" "${DIR}" ${ENFORCED})
        list(APPEND MORE_TARGETS ${API_TARGET})
        foreach(SUBSYSTEM IN LISTS ENFORCED)
            list(APPEND FOUND_ELSEWHERE "${DIR}/findings/api/${SUBSYSTEM}.txt")
        endforeach()
    endif()
    if(NOT "${CTAGS_VERSION}${CLANG_TIDY_VERSION}" STREQUAL "")
        _arch_add_functions(FUNCTIONS_TARGET "${SETTINGS}" "${DIR}" ${ENFORCED} ${OUTSIDE})
        list(APPEND MORE_TARGETS ${FUNCTIONS_TARGET})
        list(APPEND FOUND_ELSEWHERE ${MEASURED_RESULTS})
        list(APPEND FOUND_ELSEWHERE "${DIR}/findings/functions.txt")
    endif()
    foreach(RULE IN LISTS _ARCH_FILE_RULES)
        if(HAS_${RULE} AND NOT TARGET architecture-files)
            _arch_add_files("${SETTINGS}" "${DIR}")
            list(APPEND MORE_TARGETS architecture-files)
            list(APPEND FOUND_ELSEWHERE "${DIR}/findings/files.txt")
        endif()
    endforeach()
    if(NOT OBSTACLE)
        if(CMAKE_OBJDUMP)
            set(WITH_SYMBOLS ${ENFORCED})
            if(NOT "${RULE_WRITABLE_GLOBAL_LEVEL}${RULE_HIDDEN_STATE_LEVEL}" STREQUAL "OFFOFF"
               OR NOT "${RULE_NO_FILE_LOOPS_LEVEL}" STREQUAL "OFF"
               OR "WRITABLE_GLOBAL" IN_LIST PATH_RULES OR "HIDDEN_STATE" IN_LIST PATH_RULES
               OR "NO_FILE_LOOPS" IN_LIST PATH_RULES)
                # For the loops of their files, and to report those whose objects can't
                # be read.
                list(APPEND WITH_SYMBOLS ${BUILT_OUTSIDE})
            endif()
            _arch_add_symbols(SYMBOLS_TARGET "${SETTINGS}" "${DIR}" ${WITH_SYMBOLS})
            list(APPEND MORE_TARGETS ${SYMBOLS_TARGET})
            list(APPEND FOUND_ELSEWHERE "${DIR}/findings/symbols.txt")
        endif()
        _arch_add_programs(PROGRAMS "${SETTINGS}" "${DIR}" ${ENFORCED})
        list(APPEND MORE_TARGETS ${PROGRAMS})
        foreach(PROGRAM IN LISTS PROGRAMS)
            string(REGEX REPLACE "_alone$" "" SUBSYSTEM "${PROGRAM}")
            list(APPEND FOUND_ELSEWHERE "${DIR}/findings/alone/${SUBSYSTEM}.txt")
        endforeach()
    endif()
    _arch_remove_old_findings("${DIR}" ${CHECKED} ${CHECKED_LATER})
    _arch_share_history()
    _arch_report("${SETTINGS}")
    _arch_add_scripts(SCRIPTS_TARGET "${SETTINGS}" "${DIR}")
    _arch_add_page("${DIR}" "${CTAGS_VERSION}" "${API_TARGET}" ${ENFORCED})
    list(TRANSFORM CHECKED REPLACE "^[^|]*[|]" "")
    _arch_add_targets("${SETTINGS}" ${CHECKED} ${MORE_TARGETS} ${SCRIPTS_TARGET})
endfunction()

# Has every fetch bring the history along, if add_git_hooks() has set up the hooks
# that push it. The first time, it is fetched right away.
function(_arch_share_history)
    get_property(HAS_HOOKS GLOBAL PROPERTY CMAKEITSO_HAS_GIT_HOOKS)
    if(NOT HAS_HOOKS)
        return()
    endif()
    set(SOURCE_DIR "${CMAKE_SOURCE_DIR}")
    _arch_git(REMOTES remote)
    string(REPLACE "\n" ";" REMOTES "${REMOTES}")
    foreach(REMOTE IN LISTS REMOTES)
        # Without the * at the end, every fetch fails if the remote has no history.
        set(REFSPEC "+refs/notes/metrics*:refs/notes/remotes/${REMOTE}/metrics*")
        _arch_git(EXISTING config --local --get-all "remote.${REMOTE}.fetch")
        string(FIND "\n${EXISTING}\n" "\n${REFSPEC}\n" AT)
        if(AT EQUAL -1)
            _arch_git(IGNORED config --local --add "remote.${REMOTE}.fetch" "${REFSPEC}")
            message(STATUS "Fetching the metrics history from ${REMOTE}, now and with every git fetch")
            execute_process(
                COMMAND "${CMAKE_COMMAND}" -E env GIT_TERMINAL_PROMPT=0
                        "${GIT_EXECUTABLE}" fetch --quiet --no-tags "${REMOTE}" "${REFSPEC}"
                WORKING_DIRECTORY "${CMAKE_SOURCE_DIR}"
                TIMEOUT 20
                RESULT_VARIABLE STATUS
                OUTPUT_QUIET ERROR_QUIET)
            if(NOT "${STATUS}" STREQUAL "0")
                message(STATUS "Fetching it from ${REMOTE} failed. The next git fetch tries again")
            endif()
        endif()
    endforeach()
endfunction()

# Reports the libraries from outside the project that SUBSYSTEM passes on to its users.
macro(_arch_check_exposed)
    _arch_get(DEPENDS "DEPENDS_${SUBSYSTEM}")
    foreach(USED IN LISTS DEPENDS)
        if(USED IN_LIST SUBSYSTEMS OR USED IN_LIST LIBRARIES)
            continue()
        endif()
        _arch_get(PLACE "PLACE_${SUBSYSTEM}")
        _arch_find("${SUBSYSTEM}" "${USED}" "${RULE_EXPOSED_LIBRARY_LEVEL}" "${PLACE}"
            "${SUBSYSTEM} has ${USED} in its DEPENDS, which is from outside the project"
            EXPOSED_LIBRARY "${RULE_EXPOSED_LIBRARY_WHY}" "${RULE_EXPOSED_LIBRARY_INSTEAD}"
            "everyone who uses ${SUBSYSTEM} depends on ${USED} too, so replacing it changes all of them."
            "Only use it in the sources of ${SUBSYSTEM}, and move it to PRIVATE_DEPENDS. Its public headers can have types of their own for what they pass on."
            "Keep it, if ${SUBSYSTEM} is about ${USED}, such as an addition to it.")
    endforeach()
endmacro()

# Checks how many subsystems and libraries SUBSYSTEM depends on.
macro(_arch_check_count)
    if(NOT "${RULE_MAX_DEPENDENCIES_LEVEL}" STREQUAL "OFF")
        _arch_get(DEPENDS "DEPENDS_${SUBSYSTEM}")
        _arch_get(PRIVATE_DEPENDS "PRIVATE_DEPENDS_${SUBSYSTEM}")
        set(NUMBER 0)
        foreach(USED IN LISTS DEPENDS PRIVATE_DEPENDS)
            if(USED IN_LIST SUBSYSTEMS OR USED IN_LIST LIBRARIES)
                math(EXPR NUMBER "${NUMBER} + 1")
            endif()
        endforeach()
        if(NUMBER GREATER RULE_MAX_DEPENDENCIES_LIMIT)
            _arch_raise(RULE_MAX_DEPENDENCIES ${NUMBER})
            _arch_get(PLACE "PLACE_${SUBSYSTEM}")
            _arch_find("${SUBSYSTEM}" "${NUMBER}" "${RULE_MAX_DEPENDENCIES_LEVEL}" "${PLACE}"
                "${SUBSYSTEM} depends on ${NUMBER} others, and the limit is ${RULE_MAX_DEPENDENCIES_LIMIT}"
                MAX_DEPENDENCIES "${RULE_MAX_DEPENDENCIES_WHY}" "${RULE_MAX_DEPENDENCIES_INSTEAD}"
                "a change to any of them can break ${SUBSYSTEM}, and nobody can follow it without knowing them all."
                "Split ${SUBSYSTEM}, if groups of its files each need only some of them."
                "Have the caller pass in what it gets from the ones that it uses least."
                "Give it a limit of its own with BECAUSE, if its purpose is to bring many parts together. Joining others only to lower the number makes the design worse.")
        endif()
    endif()
endmacro()
