# Adds the test <NAME>-<KIND>, which runs <NAME>-<KIND> for SECONDS.
function(_add_fuzz_run NAME KIND SECONDS)
    # Input that reached something new is kept, and so is any that fails,
    # which the next run then tries first.
    # Long input is tried from the start (-len_control=0), as a short run would
    # hardly get to any.
    set(CORPUS_DIR "${PROJECT_BINARY_DIR}/fuzz-corpus/${NAME}")
    file(MAKE_DIRECTORY "${CORPUS_DIR}")
    target_compile_options(${NAME}-${KIND} PRIVATE -fsanitize=fuzzer)
    target_link_options(${NAME}-${KIND} PRIVATE -fsanitize=fuzzer)
    add_test(NAME ${NAME}-${KIND}
        COMMAND ${NAME}-${KIND} -max_total_time=${SECONDS} -timeout=5
                -len_control=0 -verbosity=0 "-artifact_prefix=${CORPUS_DIR}/" "${CORPUS_DIR}")
    set_tests_properties(${NAME}-${KIND} PROPERTIES LABELS fuzz)
endfunction()

# Compiles the sources of LIBRARY into TARGET, as LIBRARY itself does. If it is made
# of subsystems (see architecture.cmake), those have the sources.
function(_compile_into TARGET LIBRARY)
    get_property(SUBSYSTEMS GLOBAL PROPERTY "_ARCH_MEMBERS_${LIBRARY}")
    foreach(SUBSYSTEM IN LISTS SUBSYSTEMS)
        get_target_property(TYPE ${SUBSYSTEM} TYPE)
        if(NOT TYPE STREQUAL "INTERFACE_LIBRARY")
            _compile_into(${TARGET} ${SUBSYSTEM})
        endif()
    endforeach()
    get_target_property(SOURCES ${LIBRARY} SOURCES)
    if(NOT SOURCES)
        return()
    endif()
    get_target_property(LIBRARY_DIR ${LIBRARY} SOURCE_DIR)
    foreach(SOURCE IN LISTS SOURCES)
        if(NOT SOURCE MATCHES "^\\$<")
            get_filename_component(SOURCE "${SOURCE}" ABSOLUTE BASE_DIR "${LIBRARY_DIR}")
        endif()
        target_sources(${TARGET} PRIVATE "${SOURCE}")
    endforeach()
    target_include_directories(${TARGET} PRIVATE
        $<TARGET_PROPERTY:${LIBRARY},INCLUDE_DIRECTORIES>)
    target_compile_definitions(${TARGET} PRIVATE
        $<TARGET_PROPERTY:${LIBRARY},COMPILE_DEFINITIONS>)
endfunction()

# add_fuzz_test(<name>
#     SOURCES <files...>
#     [LIBRARIES <targets...>]
#     [MEMORY]
#     [SECONDS <seconds>]
# )
#   SOURCES    the fuzz test, in C or C++. It defines LLVMFuzzerTestOneInput()
#              and has no main(); see https://llvm.org/docs/LibFuzzer.html
#   LIBRARIES  the project's own libraries that it tests, and any that those
#              need. The fuzzer sees which parts of their code it has reached
#   MEMORY     also run it with MemorySanitizer, which finds memory that is
#              used before it is written. Everything has to be compiled for
#              that, so it is for C only: the fuzz test, LIBRARIES, and all
#              that they use except the C library
#   SECONDS    how long each run takes as part of the tests (default: 10)
#
# Every build compiles SOURCES, as the object library <name>, so that a change
# that breaks them is noticed and static analysis covers them. A build that
# Clang does with AddressSanitizer, such as add_sanitized_build_type()'s, also
# has these programs, each of them a test with the label "fuzz":
#
#   <name>-address  has the sanitizers of that build
#   <name>-memory   has MemorySanitizer instead, if MEMORY is given
#
# check-full tests a sanitized build, so it runs them if SANITIZED_ARGS has it
# use Clang. To run one for longer:
#
#   <name>-address -max_total_time=600 <build>/fuzz-corpus/<name>
#
# Call it after the targets in LIBRARIES are defined and enable_testing() has
# been called. It needs a generator with a single configuration, such as Ninja.
function(add_fuzz_test NAME)
    cmake_parse_arguments(FUZZ "MEMORY" "SECONDS" "SOURCES;LIBRARIES" ${ARGN})
    if(NOT FUZZ_SOURCES)
        message(FATAL_ERROR "add_fuzz_test(${NAME}) needs SOURCES")
    endif()
    if(NOT FUZZ_SECONDS)
        set(FUZZ_SECONDS 10)
    endif()

    add_library(${NAME} OBJECT ${FUZZ_SOURCES})
    target_link_libraries(${NAME} PRIVATE ${FUZZ_LIBRARIES})

    set(LANGUAGE CXX)
    if(NOT FUZZ_SOURCES MATCHES "\\.(cpp|cc|cxx)(;|$)")
        set(LANGUAGE C)
    endif()
    string(TOUPPER "${CMAKE_BUILD_TYPE}" BUILD_TYPE)
    set(FLAGS "${CMAKE_${LANGUAGE}_FLAGS} ${CMAKE_${LANGUAGE}_FLAGS_${BUILD_TYPE}}")
    if(NOT CMAKE_${LANGUAGE}_COMPILER_ID STREQUAL "Clang"
       OR NOT FLAGS MATCHES "-fsanitize=[a-z,-]*address")
        return()
    endif()

    add_executable(${NAME}-address ${FUZZ_SOURCES})
    target_link_libraries(${NAME}-address PRIVATE ${FUZZ_LIBRARIES})
    foreach(LIBRARY IN LISTS FUZZ_LIBRARIES)
        # Records what has been reached. The sanitizers bring what that needs,
        # so other programs can still use the library.
        get_target_property(TYPE ${LIBRARY} TYPE)
        if(NOT TYPE STREQUAL "INTERFACE_LIBRARY")
            target_compile_options(${LIBRARY} PRIVATE -fsanitize=fuzzer-no-link)
        endif()
    endforeach()
    _add_fuzz_run(${NAME} address ${FUZZ_SECONDS})

    if(FUZZ_MEMORY)
        if(LANGUAGE STREQUAL "CXX")
            message(FATAL_ERROR "add_fuzz_test(${NAME}): MEMORY is for C only")
        endif()
        add_executable(${NAME}-memory ${FUZZ_SOURCES})
        foreach(LIBRARY IN LISTS FUZZ_LIBRARIES)
            _compile_into(${NAME}-memory ${LIBRARY})
        endforeach()
        # These come after the build's own flags, and replace its sanitizers.
        set(MEMORY_ARGS -fno-sanitize=all -fsanitize=memory)
        target_compile_options(${NAME}-memory PRIVATE
            ${MEMORY_ARGS} -fsanitize-memory-track-origins)
        target_link_options(${NAME}-memory PRIVATE ${MEMORY_ARGS})
        _add_fuzz_run(${NAME} memory ${FUZZ_SECONDS})
    endif()
endfunction()
