# Gets the words that the style checker looks names up in, and has the checker index them.
# style.cmake includes this, and calls _style_words() where a rule needs words, once
# add_static_analysis() has said where the configuration directory is.
#
# The words are the word file of LanguageTool's English tagger, which is downloaded into
# the build directory, then CMakeItSo's own in words/, then those in style_words.txt in
# the project's configuration directory. The word file is licensed under the LGPL-2.1,
# and CMakeItSo doesn't distribute it: https://github.com/languagetool-org/english-pos-dict
#
# -DSTYLE_TAGGER_FILE=<path> names a copy of the word file to use instead, as it is, and
# nothing is downloaded then. -DSTYLE_TAGGER_URL=<url> downloads it from another place.

set(STYLE_TAGGER_FILE "" CACHE FILEPATH "Word file to use instead of downloading it")
set(STYLE_TAGGER_URL "" CACHE STRING "Where to download the word file from, such as a mirror")

# Sets the global property _STYLE_WORD_INDEX to the index, which _style_checker() has to
# have come before.
function(_style_words)
    set(DIR "${CMAKE_BINARY_DIR}/_deps/style-words")
    file(MAKE_DIRECTORY "${DIR}")
    if(NOT "${STYLE_TAGGER_FILE}" STREQUAL "")
        if(NOT EXISTS "${STYLE_TAGGER_FILE}" OR IS_DIRECTORY "${STYLE_TAGGER_FILE}")
            message(FATAL_ERROR "STYLE_TAGGER_FILE is ${STYLE_TAGGER_FILE}, "
                "and there is no such file")
        endif()
        set(TAGGER "${STYLE_TAGGER_FILE}")
    else()
        set(TAGGER "${DIR}/english-tagger.txt")
        set(URL "${STYLE_TAGGER_URL}")
        if("${URL}" STREQUAL "")
            string(CONCAT URL "https://raw.githubusercontent.com/languagetool-org/"
                "english-pos-dict/4255da53c1d3/tagger-dict/english-tagger.txt")
        endif()
        set(PINNED 4eca8c5e22ba9d9c2074adcd95f2ac4a81b44f0bbbeab8b75593910425ce4540)
        set(DOWNLOADED "")
        if(EXISTS "${TAGGER}")
            file(SHA256 "${TAGGER}" DOWNLOADED)
        endif()
        # Also after a download that failed, which can leave a part of the file.
        if(NOT DOWNLOADED STREQUAL PINNED)
            message(STATUS "Downloading the words for the style rules from ${URL}. "
                "Without a network, name a copy with -DSTYLE_TAGGER_FILE=<path>")
            # Stops here if it fails.
            file(DOWNLOAD "${URL}" "${TAGGER}" TLS_VERIFY ON INACTIVITY_TIMEOUT 60
                EXPECTED_HASH SHA256=${PINNED})
        endif()
    endif()

    file(GLOB OWN CONFIGURE_DEPENDS "${CMAKE_CURRENT_FUNCTION_LIST_DIR}/words/*.txt")
    set(ARGUMENTS --tagger "${TAGGER}")
    foreach(WORD_FILE IN LISTS OWN)
        list(APPEND ARGUMENTS --words "${WORD_FILE}")
    endforeach()
    # A glob, so that configuring runs again when the project's file is added.
    _policies_get(style CONFIG_DIR CONFIG_DIR)
    file(GLOB PROJECT_WORDS CONFIGURE_DEPENDS "${CONFIG_DIR}/style_words.txt")
    if(PROJECT_WORDS)
        list(APPEND ARGUMENTS --project-words "${PROJECT_WORDS}")
    endif()
    set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS
        "${TAGGER}" ${OWN} ${PROJECT_WORDS})

    get_property(CHECKER GLOBAL PROPERTY _STYLE_CHECKER)
    set(INDEX "${DIR}/words.index")
    execute_process(
        COMMAND "${CHECKER}" index ${ARGUMENTS} --output "${INDEX}.new"
        RESULT_VARIABLE RESULT
        ERROR_VARIABLE ERROR)
    if(NOT RESULT EQUAL 0)
        message(FATAL_ERROR "Indexing the words for the style rules failed: ${ERROR}")
    endif()
    # As with the checker: only a changed index replaces the one there.
    file(COPY_FILE "${INDEX}.new" "${INDEX}" ONLY_IF_DIFFERENT)
    set_property(GLOBAL PROPERTY _STYLE_WORD_INDEX "${INDEX}")
endfunction()
