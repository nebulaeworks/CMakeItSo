# The part of architecture.cmake that looks at how big and how complicated functions
# and types are, and who uses whose fields, with cmake -P:
#
#   CHECK=measure    keeps what clang says about the functions in SOURCE in RESULT.
#                    CONFIG is the file that architecture.cmake writes for this
#   CHECK=functions  compares that, and what ctags says about types, with the policies
#
# Measuring is slow and only depends on the code, so it doesn't know the policies, apart
# from which types they allow to be thrown: only clang knows what those derive from.
# CONFIG sets:
#
#   SOURCE_DIR, BUILD_DIR, GENERATOR, CLANG_TIDY
#   CLANG_QUERY, QUERIES        what policies are about: FIELDS for who uses which, CALLS,
#                               RESULTS for the ones that can be ignored, THROWS, and
#                               OWNERS for new and delete
#   THROW_SETS                  a matcher for the types that may be thrown, for each
#                               different ERROR_STYLE
#   CLANG_ARGS_C, CLANG_ARGS_CXX  more options for both of them
#
# RESULT adds to these lists, for all the files of the project that SOURCE leads to:
#
#   FAILED     <SOURCE>|<the first error>, if clang can't compile it
#   FUNCTIONS  <path>|<line>|<name>|<lines>|<complexity>|<nesting>|<parameters>
#   OPENED     the project's headers that it includes
#   FIELDS     <SOURCE>|<path>|<line> of each field that it uses, from any header
#   WRITES     <SOURCE>|<path>|<line>|<line of SOURCE>, for those that it changes,
#              unless they are in a variable of the function that does
#   VISIBLE    <path>|<line>|<name>, for functions in SOURCE that other files can call,
#              apart from methods. The line is where they start, and the name is
#              empty if it isn't on that line
#   CALLS      <path>|<line>|<name>|<path>|<line>|<name> of a function and what calls it,
#              without virtual ones
#   TAKEN      <path>|<line>|<name> of those that are also used without calling them, so
#              that anyone could
#   SWAPPABLE  <path>|<line>|<name>|<first>|<last>|<number>, for parameters in a row that
#              the compiler accepts in any order
#   IGNORABLE  <path>|<line>|<name> of functions in headers that return something, if the
#              compiler doesn't report a caller that ignores it
#   THROWN     <n>|<path>|<line>|<throws or passes on>|<type>|<path>|<line>|<name>, for each
#              throw that number n of THROW_SETS doesn't allow, and the function that it is
#              in. The type is empty if it isn't a class or enum, and the function if there
#              is none
#   OWNED      <new or delete>|<path>|<line>|<path>|<line>|<name>, for each one that no smart
#              pointer takes, and the function that it is in
#
# SETTINGS, for the other one, is the file that architectureCheck.cmake describes. This
# uses:
#
#   FUNCTIONS_DIR, CTAGS, CTAGS_VERSION, CLANG_TIDY_VERSION
#   C_HEADERS_<subsystem>, HEADERS_<subsystem>, FILES_<subsystem>
#   <rule>_<subsystem>_IS_FINAL
#   RESULT_TYPES                what IGNORABLE_RESULT is for if a policy doesn't say
#   ERROR_RETURNS_<subsystem>, ERROR_THROWS_<subsystem>  the types in its ERROR_STYLE
#   THROW_SET_<subsystem>       which one of THROW_SETS it has, or nothing
#   NARROW_COUNT, NARROW_<n>_{SCOPE,NAME,RULE,CALL,PLACE,LEVEL,LIMIT,HARD_LEVEL,
#   HARD_LIMIT,HELPERS,WHY,INSTEAD}  the policies for one CLASS or FUNCTION
cmake_policy(VERSION 3.24)
if(NOT COMMAND add_record)
    include("${CMAKE_CURRENT_LIST_DIR}/architectureSymbols.cmake")
endif()

# ---- Measuring a file --------------------------------------------------------

# Sets ARGS_VAR to the command that compiles SOURCE, without its output, and
# DIRECTORY_VAR to where it runs. ARGS_VAR is empty if nothing compiles it, which is so
# for a unity build.
function(read_compile_command ARGS_VAR DIRECTORY_VAR)
    file(READ "${BUILD_DIR}/compile_commands.json" COMMANDS)
    # Looking for the text is much faster than having string(JSON) read it all again
    # for each file.
    string(FIND "${COMMANDS}" "\"file\": \"${SOURCE}\"" AT)
    set(${ARGS_VAR} "" PARENT_SCOPE)
    if(AT EQUAL -1)
        return()
    endif()
    string(SUBSTRING "${COMMANDS}" 0 ${AT} BEFORE)
    string(FIND "${BEFORE}" "\n{" START REVERSE)
    string(SUBSTRING "${COMMANDS}" ${START} -1 COMMANDS)
    string(FIND "${COMMANDS}" "\n}" END)
    math(EXPR END "${END} + 2")
    string(SUBSTRING "${COMMANDS}" 0 ${END} COMMANDS)
    string(JSON COMMAND GET "${COMMANDS}" command)
    string(JSON DIRECTORY GET "${COMMANDS}" directory)
    separate_arguments(ARGS UNIX_COMMAND "${COMMAND}")
    list(FIND ARGS -o INDEX)
    if(NOT INDEX EQUAL -1)
        list(REMOVE_AT ARGS ${INDEX})
        list(REMOVE_AT ARGS ${INDEX})
    endif()
    list(REMOVE_ITEM ARGS -c --coverage)
    set(${ARGS_VAR} "${ARGS}" PARENT_SCOPE)
    set(${DIRECTORY_VAR} "${DIRECTORY}" PARENT_SCOPE)
endfunction()

# Sets OUT_VAR to the files in RESULT.opened apart from SOURCE. That is a copy of
# RESULT.d, which Ninja deletes once it has read it.
function(read_opened OUT_VAR)
    file(READ "${RESULT}.opened" TEXT)
    string(FIND "${TEXT}" ": " AT)
    string(SUBSTRING "${TEXT}" ${AT} -1 TEXT)
    string(REPLACE "\\\n" " " TEXT "${TEXT}")
    string(REPLACE "\\ " "\t" TEXT "${TEXT}")
    string(REGEX MATCHALL "[^ :\n][^ \n]*" PATHS "${TEXT}")
    set(FOUND)
    foreach(FILE IN LISTS PATHS)
        string(REPLACE "\t" " " FILE "${FILE}")
        cmake_path(ABSOLUTE_PATH FILE BASE_DIRECTORY "${COMPILE_DIRECTORY}" NORMALIZE)
        if(NOT "${FILE}" STREQUAL "${SOURCE}")
            list(APPEND FOUND "${FILE}")
        endif()
    endforeach()
    set(${OUT_VAR} "${FOUND}" PARENT_SCOPE)
endfunction()

# Sets OUT_VAR to the project's files that SOURCE includes, and writes RESULT.opened.
function(find_opened OUT_VAR)
    execute_process(
        COMMAND ${COMPILE_ARGS} -MM -MG -MQ "${RESULT}" -MF "${RESULT}.opened"
        WORKING_DIRECTORY "${COMPILE_DIRECTORY}"
        RESULT_VARIABLE STATUS
        OUTPUT_QUIET ERROR_QUIET)
    set(FOUND)
    if(NOT "${STATUS}" STREQUAL "0")
        # Something that never exists has this run again every time.
        string(REPLACE " " "\\ " TEXT "${RESULT}: |${SOURCE}|${RESULT}.unknown\n")
        string(REPLACE ":\\ |" ": " TEXT "${TEXT}")
        string(REPLACE "|" " " TEXT "${TEXT}")
        file(WRITE "${RESULT}.opened" "${TEXT}")
    else()
        read_opened(PATHS)
        foreach(FILE IN LISTS PATHS)
            is_ours(IS_OURS "${FILE}")
            if(IS_OURS)
                list(APPEND FOUND "${FILE}")
            endif()
        endforeach()
    endif()
    set(${OUT_VAR} "${FOUND}" PARENT_SCOPE)
endfunction()

# Sets OUT_VAR to whether FILE is part of the project, and not made by the build.
function(is_ours OUT_VAR FILE)
    cmake_path(IS_PREFIX SOURCE_DIR "${FILE}" IS_INSIDE)
    cmake_path(IS_PREFIX BUILD_DIR "${FILE}" IS_IN_BUILD)
    set(${OUT_VAR} FALSE PARENT_SCOPE)
    if(IS_INSIDE AND NOT IS_IN_BUILD)
        set(${OUT_VAR} TRUE PARENT_SCOPE)
    endif()
endfunction()

# Sets OUT_VAR to a regular expression for PATH that every tool understands. It can
# match a little more.
function(path_pattern OUT_VAR PATH)
    string(REGEX REPLACE "[^A-Za-z0-9_/-]" "." PATH "${PATH}")
    set(${OUT_VAR} "^${PATH}" PARENT_SCOPE)
endfunction()

# Takes what clang-tidy says in OUTPUT, and sets FUNCTIONS, SWAPPABLE and ERROR.
macro(read_functions)
    set(FUNCTIONS)
    set(SWAPPABLE)
    # Lists would split at these. Only names of operators have them.
    string(REPLACE "[]" "{}" OUTPUT "${OUTPUT}")
    string(REGEX REPLACE "[][;]" " " OUTPUT "${OUTPUT}")
    string(REGEX MATCHALL
        "\n[^\n:]+:[0-9]+:[0-9]+: (warning: function '[^\n]*' (exceeds|has cognitive)[^\n]*|warning: lambda has|warning: [0-9]+ adjacent parameters of [^\n]*|note: the (first|last) parameter in the range is [^\n]*|note: [0-9]+ (lines|parameters)|note: [^\n]*nesting level increased to [0-9]+|(fatal )?error: [^\n]*)"
        LINES "\n${OUTPUT}")
    set(KEYS)
    set(KEY "")
    foreach(LINE IN LISTS LINES)
        string(REGEX MATCH "^\n([^:]+):([0-9]+):([0-9]+): (.*)$" IGNORED "${LINE}")
        set(FILE "${CMAKE_MATCH_1}")
        set(NUMBER "${CMAKE_MATCH_2}")
        set(COLUMN "${CMAKE_MATCH_3}")
        set(TEXT "${CMAKE_MATCH_4}")
        if("${TEXT}" MATCHES "^(fatal )?error: (.*)$")
            if("${ERROR}" STREQUAL "")
                cmake_path(RELATIVE_PATH FILE BASE_DIRECTORY "${SOURCE_DIR}")
                set(ERROR "${FILE}:${NUMBER}: ${CMAKE_MATCH_2}")
            endif()
        elseif("${TEXT}" MATCHES "^warning: function '(.*)' (exceeds|has cognitive complexity of ([0-9]+))")
            set(NAME "${CMAKE_MATCH_1}")
            set(COMPLEXITY "${CMAKE_MATCH_3}")
            is_ours(IS_OURS "${FILE}")
            set(KEY "")
            if(NOT IS_OURS)
                continue()
            endif()
            set(AT "${FILE}|${NAME}")
            name_as_written(NAME "${FILE}" ${NUMBER} "${NAME}")
            set(KEY "${FILE}|${NUMBER}|${NAME}")
            set("LATEST_${AT}" "${KEY}")
            if(NOT DEFINED "LINES_${KEY}")
                list(APPEND KEYS "${KEY}")
                foreach(NUMBER_OF LINES COMPLEXITY NESTING PARAMETERS)
                    set("${NUMBER_OF}_${KEY}" 0)
                endforeach()
            endif()
            if(NOT "${COMPLEXITY}" STREQUAL "")
                set("COMPLEXITY_${KEY}" ${COMPLEXITY})
            endif()
        elseif("${TEXT}" MATCHES "^warning: lambda")
            # It also counts for the function that it is in.
            set(KEY "")
        elseif("${TEXT}" MATCHES "^warning: ([0-9]+) adjacent parameters of '(.*)' of ")
            # This is where the parameters are, so the function itself has come before.
            set(SWAP_COUNT "${CMAKE_MATCH_1}")
            set(AT "${FILE}|${CMAKE_MATCH_2}")
            set(SWAP_KEY "${LATEST_${AT}}")
        elseif("${TEXT}" MATCHES "^note: the first parameter in the range is '(.*)'")
            set(SWAP_FIRST "${CMAKE_MATCH_1}")
        elseif("${TEXT}" MATCHES "^note: the last parameter in the range is '(.*)'")
            if(NOT "${SWAP_KEY}" STREQUAL "")
                list(APPEND SWAPPABLE
                    "${SWAP_KEY}|${SWAP_FIRST}|${CMAKE_MATCH_1}|${SWAP_COUNT}")
            endif()
        elseif("${KEY}" STREQUAL "")
            continue()
        elseif("${TEXT}" MATCHES "^note: ([0-9]+) lines")
            set("LINES_${KEY}" ${CMAKE_MATCH_1})
        elseif("${TEXT}" MATCHES "^note: ([0-9]+) parameters")
            set("PARAMETERS_${KEY}" ${CMAKE_MATCH_1})
        elseif("${TEXT}" MATCHES "nesting level increased to ([0-9]+)")
            if("${CMAKE_MATCH_1}" GREATER "${NESTING_${KEY}}")
                set("NESTING_${KEY}" ${CMAKE_MATCH_1})
            endif()
        endif()
    endforeach()
    foreach(KEY IN LISTS KEYS)
        list(APPEND FUNCTIONS
            "${KEY}|${LINES_${KEY}}|${COMPLEXITY_${KEY}}|${NESTING_${KEY}}|${PARAMETERS_${KEY}}")
    endforeach()
endmacro()

# Runs the QUERIES of clang-query, which are any of FIELDS, CALLS, RESULTS, THROWS and
# OWNERS, and sets what they are about.
macro(run_queries)
    path_pattern(PATTERN "${SOURCE_DIR}/")
    # FetchContent puts libraries in here, which can be very big.
    path_pattern(FETCHED "${BUILD_DIR}/_deps/")
    set(OURS "isExpansionInFileMatching(\"${PATTERN}\"), unless(isExpansionInFileMatching(\"${FETCHED}\"))")
    # A lambda counts for the function that it is in, and nobody wrote the implicit ones.
    set(NAMED "functionDecl(unless(isImplicit()), unless(cxxMethodDecl(ofClass(cxxRecordDecl(isLambda())))))")
    file(WRITE "${RESULT}.query" "set bind-root false\nset output diag\n")
    if("FIELDS" IN_LIST QUERIES)
        ask_for_fields()
    endif()
    if("CALLS" IN_LIST QUERIES)
        ask_for_calls()
    endif()
    if("RESULTS" IN_LIST QUERIES)
        ask_for_results()
    endif()
    if("THROWS" IN_LIST QUERIES AND NOT "${SOURCE}" MATCHES "[.]c$")
        ask_for_throws()
    endif()
    if("OWNERS" IN_LIST QUERIES AND NOT "${SOURCE}" MATCHES "[.]c$")
        ask_for_owners()
    endif()
    execute_process(
        COMMAND "${CLANG_QUERY}" -p "${BUILD_DIR}" ${CLANG_ARGS} -f "${RESULT}.query" "${SOURCE}"
        WORKING_DIRECTORY "${COMPILE_DIRECTORY}"
        OUTPUT_VARIABLE OUTPUT
        ERROR_QUIET)
    if("${ERROR}" STREQUAL "" AND "\n${OUTPUT}" MATCHES "\n([0-9]+:[0-9]+: [^\n]*)")
        # It didn't understand the query, which has no file.
        set(ERROR "${CLANG_QUERY}: ${CMAKE_MATCH_1}")
    endif()
    string(REGEX REPLACE "[][;]" " " OUTPUT "${OUTPUT}")
    read_fields()
    read_calls()
    read_results()
    read_throws()
    read_owners()
endmacro()

macro(ask_for_fields)
    set(FIELD "member(fieldDecl(${OURS}).bind(\"field\"))")
    # Filling in a struct of its own is what a function has to do to call others.
    set(ELSEWHERE "anyOf(isArrow(), hasDescendant(memberExpr(isArrow())), unless(hasDescendant(declRefExpr(to(varDecl(hasLocalStorage(), unless(hasType(referenceType()))))))))")
    # What a pointer points to isn't part of the struct, but the elements of an array are.
    file(APPEND "${RESULT}.query"
        "let whole ignoringParenImpCasts(memberExpr(${FIELD}, ${ELSEWHERE}))\n"
        "let array ignoringParenImpCasts(expr(hasType(hasCanonicalType(arrayType()))))\n"
        "let element ignoringParenImpCasts(arraySubscriptExpr(hasBase(allOf(array, whole))))\n"
        "let deeper ignoringParenImpCasts(arraySubscriptExpr(hasBase(allOf(array, element))))\n"
        "let changed expr(anyOf(whole, element, deeper)).bind(\"change\")\n"
        "match binaryOperator(isExpansionInMainFile(), isAssignmentOperator(), hasLHS(changed))\n"
        "match cxxOperatorCallExpr(isExpansionInMainFile(), isAssignmentOperator(), hasArgument(0, changed))\n"
        "match unaryOperator(isExpansionInMainFile(), hasAnyOperatorName(\"++\", \"--\"), hasUnaryOperand(changed))\n"
        "match memberExpr(isExpansionInMainFile(), ${FIELD})\n")
endmacro()

# Looking downwards from the functions of the project is much faster than upwards from
# each call. Nobody can tell what calls a virtual function.
macro(ask_for_calls)
    file(APPEND "${RESULT}.query"
        "let ours decl(${OURS})\n"
        "let known functionDecl(ours, unless(cxxMethodDecl(isVirtual())))\n"
        "let body functionDecl(ours, isDefinition(), unless(cxxMethodDecl(ofClass(cxxRecordDecl(isLambda())))))\n"
        "let place decl(ours, anyOf(varDecl(hasGlobalStorage()), fieldDecl(), parmVarDecl()))\n"
        "match functionDecl(isExpansionInMainFile(), isDefinition(), hasExternalFormalLinkage(), unless(cxxMethodDecl()), unless(isMain())).bind(\"visible\")\n"
        "match functionDecl(body, forEachDescendant(callExpr(callee(functionDecl(known).bind(\"callee\")), callee(expr().bind(\"use\"))))).bind(\"caller\")\n"
        "match functionDecl(body, forEachDescendant(declRefExpr(to(functionDecl(known).bind(\"taken\"))).bind(\"where\")))\n"
        "match decl(place, forEachDescendant(declRefExpr(to(functionDecl(known).bind(\"value\")))))\n"
        "match functionDecl(body, forEachDescendant(unresolvedLookupExpr(hasAnyDeclaration(functionDecl(known).bind(\"value\")))))\n")
endmacro()

# Only looks at headers, as what others can call is declared there. The paths come last, as
# comparing them is the slowest.
macro(ask_for_results)
    set(MARKED "hasAttr(\"attr::WarnUnusedResult\")")
    file(APPEND "${RESULT}.query"
        "match functionDecl(unless(isImplicit()), unless(returns(voidType())), unless(${MARKED}), unless(returns(hasCanonicalType(hasDeclaration(decl(${MARKED}))))), unless(cxxMethodDecl(ofClass(cxxRecordDecl(isLambda())))), unless(isExpansionInMainFile()), ${OURS}).bind(\"ignorable\")\n")
endmacro()

# Finds each throw of a type that isn't in one of THROW_SETS, unless a catch in the same
# function takes it. "held" is what such a catch is for, which can be a base of the type,
# and "again" is what a throw; passes on. That is up to the innermost catch around it.
#
# A body of a try is the only compound statement right inside it. One in a lambda runs
# elsewhere, so that is a function of its own here.
macro(ask_for_throws)
    file(APPEND "${RESULT}.query"
        "let held hasDeclaration(cxxRecordDecl().bind(\"held\"))\n"
        "let fitsheld hasDeclaration(cxxRecordDecl(isSameOrDerivedFrom(equalsBoundNode(\"held\"))))\n"
        "let takes varDecl(hasType(qualType(anyOf(hasCanonicalType(held), hasCanonicalType(references(qualType(held)))))))\n"
        "let holds varDecl(hasType(qualType(anyOf(hasCanonicalType(fitsheld), hasCanonicalType(references(qualType(fitsheld)))))))\n"
        "let body compoundStmt(forCallable(equalsBoundNode(\"in\")))\n"
        "let takesall hasParent(cxxTryStmt(has(cxxCatchStmt(isCatchAll()))))\n"
        "let takessome hasParent(cxxTryStmt(forEach(cxxCatchStmt(has(takes)))))\n"
        "let same cxxThrowExpr(equalsBoundNode(\"throw\"), has(expr(hasType(hasCanonicalType(fitsheld)))))\n"
        "let named hasType(hasCanonicalType(hasDeclaration(tagDecl().bind(\"kind\"))))\n")
    set(NUMBER 0)
    foreach(ALLOWED IN LISTS THROW_SETS)
        file(APPEND "${RESULT}.query"
            "let fits hasDeclaration(namedDecl(${ALLOWED}))\n"
            "let new allOf(has(expr(unless(isTypeDependent()), unless(hasType(hasCanonicalType(fits))), optionally(named))), unless(hasAncestor(compoundStmt(body, takessome, hasDescendant(same)))))\n"
            "let other varDecl(unless(hasType(qualType(anyOf(hasCanonicalType(fits), hasCanonicalType(references(qualType(fits)))))))).bind(\"again\")\n"
            "let passed allOf(unless(has(expr())), hasAncestor(cxxCatchStmt().bind(\"handler\")), hasAncestor(cxxCatchStmt(equalsBoundNode(\"handler\"), has(other))), unless(hasAncestor(compoundStmt(body, takessome, hasDescendant(varDecl(equalsBoundNode(\"again\"), holds))))))\n"
            "match cxxThrowExpr(${OURS}, forCallable(decl().bind(\"in\")), optionally(hasAncestor(${NAMED}.bind(\"raiser\"))), stmt().bind(\"throw\"), anyOf(new, passed), unless(hasAncestor(compoundStmt(body, takesall))), stmt().bind(\"throw${NUMBER}\"))\n")
        math(EXPR NUMBER "${NUMBER} + 1")
    endforeach()
endmacro()

# Finds each delete, and each new that doesn't go straight into a smart pointer. In a
# template, nobody can tell what some initializers are for until it is used. Placement new
# makes nothing that has to be deleted, but std::nothrow looks like it. What few expressions
# are comes first, as the rest takes longer.
macro(ask_for_owners)
    file(APPEND "${RESULT}.query"
        "let smart cxxRecordDecl(isSameOrDerivedFrom(hasAnyName(\"std::unique_ptr\", \"std::shared_ptr\")))\n"
        "let issmart hasType(hasCanonicalType(anyOf(hasDeclaration(smart), pointsTo(smart))))\n"
        "let resets anyOf(cxxMemberCallExpr(callee(cxxMethodDecl(hasName(\"reset\"))), on(issmart)), callExpr(callee(cxxDependentScopeMemberExpr(hasMemberName(\"reset\")))))\n"
        "let takes expr(anyOf(cxxConstructExpr(issmart), cxxUnresolvedConstructExpr(), resets))\n"
        "let taken hasParent(expr(anyOf(takes, implicitCastExpr(hasParent(takes)))))\n"
        "let unclear allOf(isTypeDependent(), hasParent(expr(anyOf(parenListExpr(), initListExpr()))))\n"
        "let nothrow hasType(hasCanonicalType(hasDeclaration(namedDecl(hasName(\"std::nothrow_t\")))))\n"
        "let made cxxNewExpr(unless(hasAnyPlacementArg(unless(nothrow))), unless(taken), unless(unclear))\n"
        "match expr(anyOf(cxxNewExpr(), cxxDeleteExpr()), ${OURS}, anyOf(expr(made).bind(\"made\"), cxxDeleteExpr().bind(\"deleted\")), optionally(hasAncestor(${NAMED}.bind(\"by\"))))\n")
endmacro()

# Sets FIELDS and WRITES to what OUTPUT says about them.
macro(read_fields)
    string(REGEX MATCHALL "\n[^\n:]+:[0-9]+:[0-9]+: note: \"(field|change)\" binds here"
        LINES "${OUTPUT}")
    set(FIELDS)
    set(WRITES)
    set(PLACE "")
    foreach(LINE IN LISTS LINES)
        string(REGEX MATCH "^\n([^:]+):([0-9]+):[0-9]+: note: \"([a-z]+)\"" IGNORED "${LINE}")
        # They are in the order of their names, so the change comes first.
        if("${CMAKE_MATCH_3}" STREQUAL "change")
            set(PLACE "${CMAKE_MATCH_2}")
        else()
            set(FIELD "${SOURCE}|${CMAKE_MATCH_1}|${CMAKE_MATCH_2}")
            if("${CMAKE_MATCH_1}" STREQUAL "${SOURCE}")
                set(PLACE "")
                continue()
            endif()
            list(APPEND FIELDS "${FIELD}")
            if(NOT "${PLACE}" STREQUAL "" AND NOT DEFINED "WRITTEN_${FIELD}")
                set("WRITTEN_${FIELD}" TRUE)
                list(APPEND WRITES "${FIELD}|${PLACE}")
            endif()
            set(PLACE "")
        endif()
    endforeach()
    list(REMOVE_DUPLICATES FIELDS)
endmacro()

# Sets NAME to the function that starts at COLUMN of the line TEXT, or to nothing if its
# name isn't on that line.
macro(read_name)
    # Several can start on one line.
    string(LENGTH "${TEXT}" LENGTH)
    math(EXPR COLUMN "${COLUMN} - 1")
    if(COLUMN LESS LENGTH)
        string(SUBSTRING "${TEXT}" ${COLUMN} -1 TEXT)
    endif()
    string(REGEX REPLACE "__attribute__ *[(][(][^)]*[)]+" "" TEXT "${TEXT}")
    set(NAME "")
    if("${TEXT}" MATCHES "^([^(]*[^A-Za-z0-9_(])?([A-Za-z_][A-Za-z0-9_]*) *[(]")
        set(NAME "${CMAKE_MATCH_2}")
    endif()
endmacro()

# Sets IGNORABLE to what OUTPUT says about it.
macro(read_results)
    string(REGEX MATCHALL "\n[^\n:]+:[0-9]+:[0-9]+: note: \"ignorable\" binds here\n[^\n]*"
        LINES "${OUTPUT}")
    set(IGNORABLE)
    foreach(LINE IN LISTS LINES)
        string(REGEX MATCH "^\n([^:]+):([0-9]+):([0-9]+): [^\n]*\n[ 0-9]*[|] ?(.*)$"
            IGNORED "${LINE}")
        set(PLACE "${CMAKE_MATCH_1}|${CMAKE_MATCH_2}")
        set(COLUMN "${CMAKE_MATCH_3}")
        set(TEXT "${CMAKE_MATCH_4}")
        read_name()
        list(APPEND IGNORABLE "${PLACE}|${NAME}")
    endforeach()
    list(REMOVE_DUPLICATES IGNORABLE)
endmacro()

# Sets THROWN to what OUTPUT says about it. What belongs to a throw comes before it, in
# the order of the names.
macro(read_throws)
    string(REGEX MATCHALL
        "\n[^\n:]+:[0-9]+:[0-9]+: note: \"(again|kind|raiser|throw[0-9]+)\" binds here\n[^\n]*"
        LINES "${OUTPUT}")
    set(THROWN)
    foreach(PART again kind raiser)
        set("TEXT_OF_${PART}" "")
    endforeach()
    set(RAISER "||")
    foreach(LINE IN LISTS LINES)
        string(REGEX MATCH "^\n([^:]+):([0-9]+):([0-9]+): note: \"([a-z]+)([0-9]*)\" binds here\n[ 0-9]*[|] ?(.*)$"
            IGNORED "${LINE}")
        set(PLACE "${CMAKE_MATCH_1}|${CMAKE_MATCH_2}")
        set(COLUMN "${CMAKE_MATCH_3}")
        set(WHAT "${CMAKE_MATCH_4}")
        set(NUMBER "${CMAKE_MATCH_5}")
        set(TEXT "${CMAKE_MATCH_6}")
        read_name()
        if("${WHAT}" STREQUAL "raiser")
            set(RAISER "${PLACE}|${NAME}")
        elseif(NOT "${WHAT}" STREQUAL "throw")
            set("TEXT_OF_${WHAT}" "${TEXT}")
        else()
            set(HOW "throws")
            if(NOT "${TEXT_OF_again}" STREQUAL "")
                set(HOW "passes on")
            endif()
            read_thrown_type("${TEXT}")
            list(APPEND THROWN "${NUMBER}|${PLACE}|${HOW}|${TYPE}|${RAISER}")
            foreach(PART again kind)
                set("TEXT_OF_${PART}" "")
            endforeach()
            set(RAISER "||")
        endif()
    endforeach()
    list(REMOVE_DUPLICATES THROWN)
endmacro()

# Sets OUT_VAR to whether the project has written the new or delete that BLOCK is
# about, rather than a macro from outside of it, as those of test frameworks do:
# the note itself, or one of a macro of the project, has to point at the word.
function(is_written OUT_VAR BLOCK)
    set(${OUT_VAR} FALSE PARENT_SCOPE)
    # A line of a macro that goes on ends with a backslash, which would join two.
    string(REPLACE "\\" " " BLOCK "${BLOCK}")
    string(REGEX REPLACE "^\n" "" BLOCK "${BLOCK}")
    string(REPLACE "\n" ";" LINES "${BLOCK}")
    set(IS_OURS TRUE)
    set(SNIPPET "")
    foreach(LINE IN LISTS LINES)
        if("${LINE}" MATCHES "^([^ ].*):[0-9]+:[0-9]+: note: expanded from ")
            set(FILE "${CMAKE_MATCH_1}")
            cmake_path(ABSOLUTE_PATH FILE BASE_DIRECTORY "${COMPILE_DIRECTORY}" NORMALIZE)
            cmake_path(IS_PREFIX SOURCE_DIR "${FILE}" IN_PROJECT)
            cmake_path(IS_PREFIX BUILD_DIR "${FILE}" IN_BUILD)
            set(IS_OURS FALSE)
            if(IN_PROJECT AND (NOT IN_BUILD OR "${BUILD_DIR}" STREQUAL "${SOURCE_DIR}"))
                set(IS_OURS TRUE)
            endif()
        elseif("${LINE}" MATCHES "^ *[0-9]+ [|] (.*)$")
            set(SNIPPET "${CMAKE_MATCH_1}")
        elseif(IS_OURS AND "${LINE}" MATCHES "^ *[|] ([ ~]*)\\^")
            string(LENGTH "${CMAKE_MATCH_1}" COLUMN)
            string(LENGTH "${SNIPPET}" LENGTH)
            if(COLUMN LESS LENGTH)
                string(SUBSTRING "${SNIPPET}" ${COLUMN} -1 AT)
                if("${AT}" MATCHES "^(::)?(new|delete)([^A-Za-z0-9_]|$)")
                    set(${OUT_VAR} TRUE PARENT_SCOPE)
                    return()
                endif()
            endif()
        endif()
    endforeach()
endfunction()

# Sets OWNED to what OUTPUT says about it. The function comes before what it does.
macro(read_owners)
    # With each note come the lines of code and the macros that it is from.
    string(REGEX MATCHALL
        "\n[^\n:]+:[0-9]+:[0-9]+: note: \"(by|made|deleted)\" binds here(\n([ ][^\n]*|[^\n]*: note: expanded from [^\n]*))*"
        BLOCKS "${OUTPUT}")
    set(OWNED)
    set(BY "||")
    foreach(BLOCK IN LISTS BLOCKS)
        string(REGEX MATCH "^\n([^:]+):([0-9]+):([0-9]+): note: \"([a-z]+)\" binds here\n[ 0-9]*[|] ?([^\n]*)"
            IGNORED "${BLOCK}")
        set(PLACE "${CMAKE_MATCH_1}|${CMAKE_MATCH_2}")
        set(COLUMN "${CMAKE_MATCH_3}")
        set(WHAT "${CMAKE_MATCH_4}")
        set(TEXT "${CMAKE_MATCH_5}")
        if("${WHAT}" STREQUAL "by")
            read_name()
            set(BY "${PLACE}|${NAME}")
            continue()
        endif()
        set(HOW "new")
        if("${WHAT}" STREQUAL "deleted")
            set(HOW "delete")
        endif()
        set(IS_WRITTEN TRUE)
        if("${BLOCK}" MATCHES ": note: expanded from ")
            is_written(IS_WRITTEN "${BLOCK}")
        endif()
        if(IS_WRITTEN)
            list(APPEND OWNED "${HOW}|${PLACE}|${BY}")
        endif()
        set(BY "||")
    endforeach()
    list(REMOVE_DUPLICATES OWNED)
endmacro()

# Sets TYPE to what a throw is about, as the code has it: TEXT is the throw,
# TEXT_OF_again the variable of a catch, and TEXT_OF_kind where the type is defined.
macro(read_thrown_type TEXT)
    set(TYPE "")
    set(NAME_PATTERN "(::)?[A-Za-z_][A-Za-z0-9_]*(::[A-Za-z_][A-Za-z0-9_]*)*")
    if(NOT "${TEXT_OF_again}" STREQUAL "")
        if("${TEXT_OF_again}" MATCHES "^((const|volatile|struct|class|enum) )*(${NAME_PATTERN})")
            set(TYPE "${CMAKE_MATCH_3}")
        endif()
    elseif(NOT "${TEXT_OF_kind}" STREQUAL "")
        set(SHORT "")
        string(REGEX REPLACE "( final)?( *[:{<].*| *)$" "" DEFINED_AS "${TEXT_OF_kind}")
        if("${DEFINED_AS}" MATCHES "([A-Za-z_][A-Za-z0-9_]*)$")
            set(SHORT "${CMAKE_MATCH_1}")
        endif()
        set(TYPE "${SHORT}")
        # This has its scope as well, unless a function makes it.
        if("${TEXT}" MATCHES "^throw +(${NAME_PATTERN})")
            set(WRITTEN "${CMAKE_MATCH_1}")
            if("${WRITTEN}" MATCHES "(^|::)${SHORT}$")
                set(TYPE "${WRITTEN}")
            elseif("::${WRITTEN}" MATCHES "::${SHORT}::[^:]*$")
                # One of an enum.
                string(REGEX REPLACE "::[^:]*$" "" TYPE "${WRITTEN}")
            endif()
        endif()
    endif()
endmacro()

# Sets VISIBLE, CALLS and TAKEN to what OUTPUT says about them. It has where each
# function starts, and the first line of it.
macro(read_calls)
    string(REGEX MATCHALL
        "\n[^\n:]+:[0-9]+:[0-9]+: note: \"(visible|callee|caller|use|taken|where|value)\" binds here\n[^\n]*"
        LINES "${OUTPUT}")
    set(VISIBLE)
    set(CALLS)
    set(TAKEN)
    foreach(LINE IN LISTS LINES)
        string(REGEX MATCH "^\n([^:]+):([0-9]+):([0-9]+): note: \"([a-z]+)\" binds here\n[ 0-9]*[|] ?(.*)$"
            IGNORED "${LINE}")
        set(FILE "${CMAKE_MATCH_1}")
        set(NUMBER "${CMAKE_MATCH_2}")
        set(COLUMN "${CMAKE_MATCH_3}")
        set(WHAT "${CMAKE_MATCH_4}")
        set(TEXT "${CMAKE_MATCH_5}")
        if("${WHAT}" MATCHES "^(use|where)$")
            # These are the last ones of a match.
            set(PLACE "${FILE}|${NUMBER}|${COLUMN}")
            if("${WHAT}" STREQUAL "use")
                set("CALLED_AT_${PLACE}" TRUE)
                list(APPEND CALLS "${FOUND_callee}|${FOUND_caller}")
            elseif(NOT DEFINED "CALLED_AT_${PLACE}")
                list(APPEND TAKEN "${FOUND_taken}")
            endif()
            continue()
        endif()
        read_name()
        set("FOUND_${WHAT}" "${FILE}|${NUMBER}|${NAME}")
        if("${WHAT}" STREQUAL "visible")
            list(APPEND VISIBLE "${FOUND_visible}")
        elseif("${WHAT}" STREQUAL "value")
            list(APPEND TAKEN "${FOUND_value}")
        endif()
    endforeach()
    foreach(LIST VISIBLE CALLS TAKEN)
        list(REMOVE_DUPLICATES ${LIST})
    endforeach()
endmacro()

# Sets OUT_VAR to whether RESULT is newer than all that it was made from, and HASH is
# still that of the command. The list of compile commands is written again for any new
# file, which says nothing about SOURCE.
function(is_measured OUT_VAR HASH)
    set(${OUT_VAR} FALSE PARENT_SCOPE)
    set(OLD_HASH "")
    if(EXISTS "${RESULT}" AND EXISTS "${RESULT}.opened")
        file(STRINGS "${RESULT}" OLD_HASH LIMIT_COUNT 1)
    endif()
    if(NOT "${OLD_HASH}" STREQUAL "# ${HASH}")
        return()
    endif()
    read_opened(PATHS)
    foreach(FILE IN LISTS SOURCE PATHS CONFIG CMAKE_CURRENT_FUNCTION_LIST_FILE)
        # This is also true if one of them is gone, or never was there.
        if("${FILE}" IS_NEWER_THAN "${RESULT}")
            return()
        endif()
    endforeach()
    set(${OUT_VAR} TRUE PARENT_SCOPE)
endfunction()

# Sets OUT_VAR to NAME, unless the line that the function is defined at doesn't have it, as
# when a macro of a test framework names it: TestBody for every TEST(). The line then
# says more, and tells them apart: TEST(Sum,Adds). Nothing that splits an accepted
# warning or a note in the history is left in it.
function(name_as_written OUT_VAR FILE NUMBER NAME)
    set(${OUT_VAR} "${NAME}" PARENT_SCOPE)
    string(REGEX REPLACE "<.*" "" LAST "${NAME}")
    string(REGEX REPLACE ".*::" "" LAST "${LAST}")
    if("${NAME}" MATCHES "operator" OR NOT "${LAST}" MATCHES "^~?[A-Za-z_][A-Za-z0-9_]*$")
        return()
    endif()
    if(NOT DEFINED "CONTENT_${FILE}")
        file(READ "${FILE}" CONTENT)
        string(REGEX REPLACE "[][;|\\]" " " CONTENT "${CONTENT}")
        string(REPLACE "\n" ";" CONTENT "${CONTENT}")
        set("CONTENT_${FILE}" "${CONTENT}")
        set("CONTENT_${FILE}" "${CONTENT}" PARENT_SCOPE)
    endif()
    math(EXPR AT "${NUMBER} - 1")
    list(LENGTH "CONTENT_${FILE}" LINES)
    if(AT GREATER_EQUAL LINES)
        return()
    endif()
    list(GET "CONTENT_${FILE}" ${AT} LINE)
    string(FIND "${LINE}" "${LAST}" FOUND)
    if(NOT FOUND EQUAL -1)
        return()
    endif()
    string(REGEX REPLACE "{.*" "" LINE "${LINE}")
    string(STRIP "${LINE}" LINE)
    string(REGEX REPLACE ",[ \t]+" "," LINE "${LINE}")
    string(REGEX REPLACE "[ \t]+" "_" LINE "${LINE}")
    if(NOT "${LINE}" STREQUAL "")
        set(${OUT_VAR} "${LINE}" PARENT_SCOPE)
    endif()
endfunction()

macro(measure)
    include("${CONFIG}")
    set(ENV{LC_ALL} C)
    set(CLANG_ARGS ${CLANG_ARGS_CXX})
    if("${SOURCE}" MATCHES "[.]c$")
        set(CLANG_ARGS ${CLANG_ARGS_C})
    endif()
    read_compile_command(COMPILE_ARGS COMPILE_DIRECTORY)
    if("${COMPILE_ARGS}" STREQUAL "")
        set(ERROR "compile_commands.json doesn't have it, which is so for unity builds")
        file(WRITE "${RESULT}" "list(APPEND FAILED [=====[${SOURCE}|${ERROR}]=====])\n")
        file(WRITE "${RESULT}.d" "")
        return()
    endif()
    string(SHA256 HASH "${COMPILE_ARGS}|${COMPILE_DIRECTORY}")
    is_measured(IS_MEASURED "${HASH}")
    if(IS_MEASURED)
        file(COPY_FILE "${RESULT}.opened" "${RESULT}.d")
        # Ninja sees that nothing has changed. Make would run this every time.
        if(NOT "${GENERATOR}" MATCHES "Ninja")
            file(TOUCH "${RESULT}")
        endif()
        return()
    endif()
    cmake_path(GET RESULT PARENT_PATH RESULT_DIR)
    file(MAKE_DIRECTORY "${RESULT_DIR}")
    find_opened(OPENED)
    file(COPY_FILE "${RESULT}.opened" "${RESULT}.d")

    path_pattern(OURS "${SOURCE_DIR}/")
    # What a macro stands for isn't what someone reads.
    set(TIDY_CONFIG "{CheckOptions: {readability-function-cognitive-complexity.Threshold: 0, readability-function-cognitive-complexity.IgnoreMacros: true, readability-function-cognitive-complexity.DescribeBasicIncrements: true, readability-function-size.LineThreshold: 0, readability-function-size.ParameterThreshold: 0}}")
    execute_process(
        COMMAND "${CLANG_TIDY}" --quiet -p "${BUILD_DIR}" ${CLANG_ARGS}
                "--checks=-*,readability-function-cognitive-complexity,readability-function-size,bugprone-easily-swappable-parameters"
                "--config=${TIDY_CONFIG}" "--header-filter=${OURS}" --system-headers "${SOURCE}"
        WORKING_DIRECTORY "${COMPILE_DIRECTORY}"
        OUTPUT_VARIABLE OUTPUT
        ERROR_QUIET
        RESULT_VARIABLE STATUS)
    set(ERROR "")
    read_functions()
    if("${ERROR}" STREQUAL "" AND NOT "${STATUS}" MATCHES "^[0-9]+$")
        # It crashed.
        set(ERROR "${CLANG_TIDY}: ${STATUS}")
    endif()
    foreach(LIST FIELDS WRITES VISIBLE CALLS TAKEN IGNORABLE THROWN OWNED)
        set(${LIST})
    endforeach()
    if(NOT "${QUERIES}" STREQUAL "")
        run_queries()
    endif()

    set(CODE "# ${HASH}\n")
    if(NOT "${ERROR}" STREQUAL "")
        string(REPLACE "|" "/" ERROR "${ERROR}")
        string(APPEND CODE "list(APPEND FAILED [=====[${SOURCE}|${ERROR}]=====])\n")
    endif()
    foreach(LIST FUNCTIONS OPENED FIELDS WRITES VISIBLE CALLS TAKEN SWAPPABLE IGNORABLE THROWN
            OWNED)
        foreach(ITEM IN LISTS ${LIST})
            string(APPEND CODE "list(APPEND ${LIST} [=====[${ITEM}]=====])\n")
        endforeach()
    endforeach()
    file(WRITE "${RESULT}" "${CODE}")
endmacro()

# ---- What ctags says about types ---------------------------------------------

set(SOURCE_ENDING "[.](c|cc|cpp|cxx|c[+][+]|C)$")

# Sets OUT_VAR to NAME with its SCOPE, which can be empty.
macro(join_scope OUT_VAR SCOPE NAME)
    set(${OUT_VAR} "${NAME}")
    if(NOT "${SCOPE}" STREQUAL "")
        set(${OUT_VAR} "${SCOPE}::${NAME}")
    endif()
endmacro()

# Has ctags read the FILES of a subsystem, and adds to the caller's:
#
#   TYPES                      <path>|<name with its scope>, for structs, unions and
#                              classes that have a name
#   NAME_<type>                what the code calls it
#   PLACE_OF_<type>, LINES_OF_<type>, FIELDS_OF_<type>, METHODS_OF_<type>
#   BASES_OF_<type>            the names of its base classes
#   IS_PURE_<type>             whether some method has to come from a derived class
#   VISIBLE_FIELDS_OF_<type>   how many of its fields are public
#   TYPE_AT_<path>|<line>      the type that has the field there
#   SCOPE_AT_<path>|<line>|<function>  what the function there belongs to
#   NAMES_AT_<path>|<line>     the functions there
#   HEADERS_WITH_<function>    the headers that have it, with its scope in the name
#   IS_OFFERED_<function>      whether one of them is public or shared
#   FLAGS                      <path>|<line>|<name> of functions that have several
#                              parameters, one of them a bool
macro(read_types SUBSYSTEM)
    set(LANGUAGE_ARGS)
    if(C_HEADERS_${SUBSYSTEM})
        set(LANGUAGE_ARGS --map-C++=-.h --map-C=+.h)
    endif()
    execute_process(
        COMMAND "${CTAGS}" --options=NONE -o - --sort=no --output-format=xref
                --languages=C,C++ ${LANGUAGE_ARGS} --kinds-C=+pm --kinds-C++=+pm
                --fields=+aSeit "--fields-C++=+{properties}"
                "--_xformat=%K|%{access}|%n|%{end}|%{C++.properties}|%{typeref}|%{inherits}|%{signature}|%s|%N|%F"
                ${ARGN}
        OUTPUT_VARIABLE TAGS
        ERROR_VARIABLE PROBLEMS
        RESULT_VARIABLE STATUS)
    if(NOT "${STATUS}" STREQUAL "0")
        message(NOTICE "${CTAGS} failed (${STATUS}): ${PROBLEMS}")
        fail()
    endif()
    string(REPLACE "[]" "{}" TAGS "${TAGS}")
    string(REGEX REPLACE "[][;]" " " TAGS "${TAGS}")
    # What is in a namespace without a name goes by the name around that.
    string(REGEX MATCHALL "\nnamespace[|][^\n]*[|]__anon[0-9a-f]+[|]" SPACES "\n${TAGS}")
    foreach(SPACE IN LISTS SPACES)
        string(REGEX MATCH "__anon[0-9a-f]+" SPACE "${SPACE}")
        string(REPLACE "::${SPACE}" "" TAGS "${TAGS}")
        string(REPLACE "${SPACE}::" "" TAGS "${TAGS}")
        string(REPLACE "${SPACE}" "" TAGS "${TAGS}")
    endforeach()
    string(REGEX MATCHALL "[^\n]+" TAGS "${TAGS}")
    foreach(TAG IN LISTS TAGS)
        if(NOT "${TAG}" MATCHES
           "^([a-z]+)[|]([a-z-]*)[|]([0-9]+)[|]([0-9-]*)[|]([^|]*)[|]([^|]*)[|]([^|]*)[|](.*)$")
            continue()
        endif()
        set(KIND "${CMAKE_MATCH_1}")
        set(ACCESS "${CMAKE_MATCH_2}")
        set(LINE "${CMAKE_MATCH_3}")
        set(END "${CMAKE_MATCH_4}")
        set(PROPERTIES ",${CMAKE_MATCH_5},")
        set(REFERS_TO "${CMAKE_MATCH_6}")
        set(INHERITS "${CMAKE_MATCH_7}")
        # A signature can have a | in it.
        if(NOT "${CMAKE_MATCH_8}" MATCHES "^(.*)[|]([^|]*)[|]([^|]+)[|]([^|]+)$")
            continue()
        endif()
        set(SIGNATURE "${CMAKE_MATCH_1}")
        set(SCOPE "${CMAKE_MATCH_2}")
        set(ITEM "${CMAKE_MATCH_3}")
        set(FILE "${CMAKE_MATCH_4}")
        # Fields of a struct without a name in another one count for that.
        string(REGEX REPLACE "([^:])::__anon.*$" "\\1" SCOPE "${SCOPE}")
        set(IN_TYPE "${FILE}|${SCOPE}")
        if("${KIND}" MATCHES "^(class|struct|union)$")
            if("${SCOPE}" STREQUAL "")
                set(QUALIFIED "${ITEM}")
            else()
                set(QUALIFIED "${SCOPE}::${ITEM}")
            endif()
            set(TYPE "${FILE}|${QUALIFIED}")
            if(("${ITEM}" MATCHES "^__anon" AND NOT "${SCOPE}" STREQUAL "")
               OR DEFINED "PLACE_OF_${TYPE}")
                continue()
            endif()
            list(APPEND TYPES "${TYPE}")
            set("NAME_${TYPE}" "${QUALIFIED}")
            set("PLACE_OF_${TYPE}" "${FILE}:${LINE}")
            set("LINES_OF_${TYPE}" 1)
            if("${END}" MATCHES "^[0-9]+$")
                math(EXPR "LINES_OF_${TYPE}" "${END} - ${LINE} + 1")
            endif()
            set("FIELDS_OF_${TYPE}" 0)
            set("VISIBLE_FIELDS_OF_${TYPE}" 0)
            set("METHODS_OF_${TYPE}")
            set("IS_PURE_${TYPE}" FALSE)
            if("${INHERITS}" STREQUAL "-")
                set(INHERITS "")
            endif()
            read_bases("BASES_OF_${TYPE}" "${INHERITS}")
        elseif("${KIND}" STREQUAL "typedef")
            # typedef struct { ... } name;
            if("${REFERS_TO}" MATCHES "^(struct|union|class):(__anon[^:]*)$")
                set(TYPE "${FILE}|${CMAKE_MATCH_2}")
                if(DEFINED "PLACE_OF_${TYPE}")
                    set("NAME_${TYPE}" "${ITEM}")
                endif()
            else()
                set("STANDS_FOR_${ITEM}" "${REFERS_TO}")
            endif()
        elseif("${KIND}" STREQUAL "member" AND DEFINED "PLACE_OF_${IN_TYPE}")
            set(AT "${FILE}|${LINE}")
            set("TYPE_AT_${AT}" "${IN_TYPE}")
            # Statics aren't part of an object.
            if(NOT "${PROPERTIES}" MATCHES ",static,")
                if(HAS_POINTER_RULE AND (FILE IN_LIST HEADERS_${SUBSYSTEM}
                                         OR (IS_OUTSIDE AND NOT "${FILE}" MATCHES "${SOURCE_ENDING}"))
                   AND NOT "${SCOPE}::" MATCHES "(^|:)(detail|internal|impl)::")
                    list(APPEND POINTERS "${FILE}|${LINE}|${ITEM}|${REFERS_TO}|${SCOPE}")
                endif()
                math(EXPR "FIELDS_OF_${IN_TYPE}" "${FIELDS_OF_${IN_TYPE}} + 1")
                if("${ACCESS}" STREQUAL "public")
                    math(EXPR "VISIBLE_FIELDS_OF_${IN_TYPE}" "${VISIBLE_FIELDS_OF_${IN_TYPE}} + 1")
                endif()
            endif()
        elseif("${KIND}" MATCHES "^(function|prototype)$" AND NOT "${ITEM}" MATCHES "^__anon")
            set("SCOPE_AT_${FILE}|${LINE}|${ITEM}" "${SCOPE}")
            set("RETURNS_AT_${FILE}|${LINE}|${ITEM}" "${REFERS_TO}")
            list(APPEND "NAMES_AT_${FILE}|${LINE}" "${ITEM}")
            if(NOT "${FILE}" MATCHES "${SOURCE_ENDING}")
                join_scope(QUALIFIED "${SCOPE}" "${ITEM}")
                list(APPEND "HEADERS_WITH_${QUALIFIED}" "${FILE}")
                if(IS_OUTSIDE)
                    # What a header declares is what others can call. Nothing offers it.
                    set("IS_PUBLIC_${SUBSYSTEM}|${QUALIFIED}" TRUE)
                elseif(FILE IN_LIST HEADERS_${SUBSYSTEM})
                    set("IS_OFFERED_${QUALIFIED}" TRUE)
                    if(NOT "${ACCESS}" MATCHES "^(private|protected)$"
                       AND NOT "${SCOPE}::" MATCHES "(^|:)(detail|internal|impl)::")
                        set("IS_PUBLIC_${SUBSYSTEM}|${QUALIFIED}" TRUE)
                        if(NOT "${ERROR_RETURNS_${SUBSYSTEM}}" STREQUAL ""
                           OR DEFINED PATHS_FOR_ERROR_STYLE)
                            list(APPEND PUBLIC_FUNCTIONS "${FILE}|${LINE}|${ITEM}")
                        endif()
                    endif()
                endif()
            endif()
            # Not a pointer to one, or a function that returns one.
            if("${SIGNATURE}" MATCHES "," AND "${SIGNATURE}" MATCHES
               "[(,] *(const )?(bool|_Bool)( const)?( [A-Za-z_][A-Za-z0-9_]*)?( *=[^,)]*)? *[,)]")
                list(APPEND FLAGS "${FILE}|${LINE}|${ITEM}")
            endif()
            if(DEFINED "PLACE_OF_${IN_TYPE}")
                if("${PROPERTIES}" MATCHES ",pure,")
                    set("IS_PURE_${IN_TYPE}" TRUE)
                endif()
                # Every class can have these, and an overload does the same thing.
                if(NOT "::${SCOPE}" MATCHES "::${ITEM}$" AND NOT "${ITEM}" MATCHES "^(~|operator)"
                   AND NOT ITEM IN_LIST "METHODS_OF_${IN_TYPE}")
                    list(APPEND "METHODS_OF_${IN_TYPE}" "${ITEM}")
                endif()
            endif()
        endif()
    endforeach()
endmacro()

# Sets OUT_VAR to the names in INHERITS, base classes with commas between them,
# without their namespaces and template arguments.
function(read_bases OUT_VAR INHERITS)
    set(PREVIOUS "")
    while(NOT "${INHERITS}" STREQUAL "${PREVIOUS}")
        set(PREVIOUS "${INHERITS}")
        string(REGEX REPLACE "<[^<>]*>" "" INHERITS "${INHERITS}")
    endwhile()
    string(REPLACE "," ";" INHERITS "${INHERITS}")
    list(TRANSFORM INHERITS REPLACE "^.*::" "")
    list(TRANSFORM INHERITS STRIP)
    set(${OUT_VAR} "${INHERITS}" PARENT_SCOPE)
endfunction()

# Sets OUT_VAR to how many classes there are above the one called NAME, on the longest
# way up. BASES_BY_NAME_<name> are the bases of each. SEEN are the ones below it.
function(find_depth OUT_VAR NAME SEEN)
    set(DEPTH 0)
    foreach(BASE IN LISTS "BASES_BY_NAME_${NAME}")
        if(BASE IN_LIST SEEN)
            continue()
        endif()
        find_depth(ABOVE "${BASE}" "${SEEN};${BASE}")
        math(EXPR ABOVE "${ABOVE} + 1")
        if(ABOVE GREATER DEPTH)
            set(DEPTH ${ABOVE})
        endif()
    endforeach()
    set(${OUT_VAR} ${DEPTH} PARENT_SCOPE)
endfunction()

# ---- Comparing with the policies ---------------------------------------------

# Sets LIMITED_{LEVEL,LIMIT,HARD_LEVEL,HARD_LIMIT,HELPERS,WHY,INSTEAD} to the policy about
# RULE for NAME, a function or type of SUBSYSTEM in IN_FILE. IN_CLASS is what a function
# belongs to. A policy for a FUNCTION goes before one for its CLASS, which goes before one
# for the PATHS of the file, and that before those for its subsystem.
macro(find_policy RULE SUBSYSTEM IN_FILE KIND NAME IN_CLASS)
    _arch_policy_in(WIDE_POLICY "${RULE}_${SUBSYSTEM}" ${RULE} "${IN_FILE}")
    foreach(KEY LEVEL LIMIT HARD_LEVEL HARD_LIMIT HELPERS WHY INSTEAD)
        set(LIMITED_${KEY} "${${WIDE_POLICY}_${KEY}}")
    endforeach()
    set(NARROWEST "")
    foreach(NUMBER IN LISTS NARROW_FOR_${RULE})
        set(WANTED "${NARROW_${NUMBER}_NAME}")
        set(IS_FOR FALSE)
        if("${NARROW_${NUMBER}_SCOPE}" STREQUAL "FUNCTION")
            if("${KIND}" STREQUAL "FUNCTION")
                is_named(IS_FOR "${NAME}" "${WANTED}")
            endif()
        elseif("${KIND}" STREQUAL "CLASS")
            is_named(IS_FOR "${NAME}" "${WANTED}")
        elseif(NOT "${IN_CLASS}" STREQUAL "")
            is_named(IS_FOR "${IN_CLASS}" "${WANTED}")
        endif()
        if(NOT IS_FOR)
            continue()
        endif()
        set_property(GLOBAL PROPERTY "IS_USED_${NUMBER}" TRUE)
        if("${NARROWEST}" STREQUAL "" OR "${NARROW_${NUMBER}_SCOPE}" STREQUAL "FUNCTION")
            set(NARROWEST "${NUMBER}")
        endif()
    endforeach()
    if(NOT "${NARROWEST}" STREQUAL "")
        check_narrow("${NARROWEST}" "${RULE}" "${SUBSYSTEM}" "${WIDE_POLICY}")
        foreach(KEY LEVEL LIMIT HARD_LEVEL HARD_LIMIT HELPERS WHY INSTEAD)
            set(LIMITED_${KEY} "${NARROW_${NARROWEST}_${KEY}}")
        endforeach()
    endif()
endmacro()

# Sets OUT_VAR to whether WANTED names NAME, with all of its scope or a part of it.
function(is_named OUT_VAR NAME WANTED)
    set(${OUT_VAR} FALSE PARENT_SCOPE)
    if("${NAME}" STREQUAL "${WANTED}")
        set(${OUT_VAR} TRUE PARENT_SCOPE)
        return()
    endif()
    string(LENGTH "::${NAME}" LENGTH)
    string(LENGTH "::${WANTED}" WANTED_LENGTH)
    if(LENGTH GREATER WANTED_LENGTH)
        math(EXPR AT "${LENGTH} - ${WANTED_LENGTH}")
        string(SUBSTRING "::${NAME}" ${AT} -1 ENDING)
        if("${ENDING}" STREQUAL "::${WANTED}")
            set(${OUT_VAR} TRUE PARENT_SCOPE)
        endif()
    endif()
endfunction()

# Reports the policy NUMBER, for one function or type, if it is looser than WIDE_PREFIX,
# the one that holds where it is in SUBSYSTEM, and may not be. Where it is isn't known any
# sooner.
macro(check_narrow NUMBER RULE SUBSYSTEM WIDE_PREFIX)
    set(NARROW "NARROW_${NUMBER}")
    set(WIDE "${WIDE_PREFIX}")
    get_property(IS_CHECKED GLOBAL PROPERTY "IS_CHECKED_${NARROW}_${WIDE}")
    _arch_is_looser(IS_LOOSER ${NARROW} ${WIDE})
    if(IS_LOOSER AND NOT IS_CHECKED)
        set(PROBLEM "")
        if("${${WIDE}_IS_FINAL}")
            set(PROBLEM "${${NARROW}_CALL} is looser than what applies to ${SUBSYSTEM}, which is FINAL")
        elseif("${${NARROW}_WHY}" STREQUAL "")
            set(PROBLEM "${${NARROW}_CALL} is looser than what applies to ${SUBSYSTEM}, so it needs BECAUSE")
        endif()
        if(NOT "${PROBLEM}" STREQUAL "")
            set(POLICY_LEVEL FAIL)
            set(POLICY_WHY "")
            set(POLICY_INSTEAD "")
            add_record(POLICY POLICY "${${NARROW}_NAME}" "${RULE}" "${${NARROW}_PLACE}" "${PROBLEM}"
                "an exception that nobody can explain is hard to take away again."
                "Bring it within the wider policy."
                "Say why it is different.")
        endif()
    endif()
    set_property(GLOBAL PROPERTY "IS_CHECKED_${NARROW}_${WIDE}" TRUE)
endmacro()

# Reports the policies for a function or type that isn't there.
macro(find_unused_policies)
    foreach(NUMBER RANGE 1 ${NARROW_COUNT})
        get_property(IS_USED GLOBAL PROPERTY "IS_USED_${NUMBER}")
        if(NARROW_COUNT EQUAL 0 OR IS_USED)
            continue()
        endif()
        set(NARROW "NARROW_${NUMBER}")
        string(TOLOWER "${${NARROW}_SCOPE}" KIND)
        set(POLICY_LEVEL WARN)
        set(POLICY_WHY "")
        set(POLICY_INSTEAD "")
        add_record(POLICY POLICY "${${NARROW}_NAME}" "${${NARROW}_RULE}" "${${NARROW}_PLACE}"
            "there is no ${KIND} called ${${NARROW}_NAME}, so ${${NARROW}_CALL} does nothing"
            "it would hide the next one that gets this name."
            "Remove it, or correct the name.")
    endforeach()
endmacro()

# Reports NAME, a function or type of SUBSYSTEM, if COUNT is over the limit of RULE.
# TEXT says so, with <n> for the limit. The rest is as for add_record().
macro(check_limit RULE SUBSYSTEM KIND NAME IN_CLASS COUNT PLACE TEXT)
    # Nearly all are fine, so this has to be quick.
    if(DEFINED NARROW_FOR_${RULE} OR DEFINED PATHS_FOR_${RULE}
       OR ${COUNT} GREATER "${${RULE}_${SUBSYSTEM}_LIMIT}")
        string(REGEX REPLACE ":[0-9]+$" "" LIMITED_FILE "${PLACE}")
        find_policy(${RULE} ${SUBSYSTEM} "${LIMITED_FILE}" ${KIND} "${NAME}" "${IN_CLASS}")
        if(NOT "${LIMITED_LIMIT}" STREQUAL "" AND ${COUNT} GREATER "${LIMITED_LIMIT}")
            _arch_raise(LIMITED ${COUNT})
            string(REPLACE "{}" "[]" SHOWN "${TEXT}")
            string(REPLACE "<n>" "${LIMITED_LIMIT}" SHOWN "${SHOWN}")
            add_record(LIMITED ${RULE} "${SUBSYSTEM}:${NAME}" "${COUNT}" "${PLACE}" "${SHOWN}"
                ${ARGN})
        endif()
    endif()
endmacro()

macro(check_function)
    string(REPLACE "|" ";" PARTS "${FUNCTION}")
    list(GET PARTS 0 FILE)
    list(GET PARTS 1 LINE)
    list(GET PARTS 2 NAME)
    list(GET PARTS 3 LINES)
    list(GET PARTS 4 COMPLEXITY)
    list(GET PARTS 5 NESTING)
    list(GET PARTS 6 PARAMETERS)
    classify(OWNER KIND "${FILE}")
    if(OWNER IN_LIST OWNERS)
        set(AT "${FILE}|${LINE}|${NAME}")
        set(IN_CLASS "${SCOPE_AT_${AT}}")
        set(QUALIFIED "${NAME}")
        if(NOT "${IN_CLASS}" STREQUAL "")
            set(QUALIFIED "${IN_CLASS}::${NAME}")
        endif()
        cmake_path(RELATIVE_PATH FILE BASE_DIRECTORY "${SOURCE_DIR}" OUTPUT_VARIABLE PLACE)
        string(APPEND PLACE ":${LINE}")
        foreach(NUMBER_OF LINES COMPLEXITY)
            if(${NUMBER_OF} GREATER "${HIGHEST_${NUMBER_OF}_${OWNER}}")
                set(HIGHEST_${NUMBER_OF}_${OWNER} ${${NUMBER_OF}})
            endif()
        endforeach()
        check_limit(MAX_FUNCTION_LINES ${OWNER} FUNCTION "${QUALIFIED}" "${IN_CLASS}" ${LINES} "${PLACE}"
            "${QUALIFIED} is ${LINES} lines long, and the limit is <n>"
            "nobody can see all of it at once, so what one part does to another is easy to miss."
            "Find the steps that it takes, and give each that can be understood alone a function of its own, with a name that says what it is for."
            "Move the data that it handles together into a type, if the steps would need many parameters."
            "Give it a limit of its own with BECAUSE, if it is easier to follow in one piece, such as one flat switch. Cutting it at an arbitrary line only lowers the number.")
        check_limit(MAX_FUNCTION_COMPLEXITY ${OWNER} FUNCTION "${QUALIFIED}" "${IN_CLASS}" ${COMPLEXITY} "${PLACE}"
            "${QUALIFIED} has a cognitive complexity of ${COMPLEXITY}, and the limit is <n>"
            "there are more ways through it than someone can keep in mind, or than anyone tests."
            "Return early for the cases that are out of the ordinary, so that the rest needs no nesting."
            "Give a decision that has a meaning a function that is named after it."
            "Replace a chain of conditions with a table, if they choose between values."
            "Give it a limit of its own with BECAUSE, if the problem itself has this many cases.")
        check_limit(MAX_FUNCTION_NESTING ${OWNER} FUNCTION "${QUALIFIED}" "${IN_CLASS}" ${NESTING} "${PLACE}"
            "${QUALIFIED} has ${NESTING} conditions and loops inside each other, and the limit is <n>"
            "what the innermost one does depends on every condition around it."
            "Return or continue early, so that the ordinary case isn't inside a condition."
            "Give the body of the inner loop a function of its own, if it is a step with a meaning.")
        check_limit(MAX_FUNCTION_PARAMETERS ${OWNER} FUNCTION "${QUALIFIED}" "${IN_CLASS}" ${PARAMETERS} "${PLACE}"
            "${QUALIFIED} has ${PARAMETERS} parameters, and the limit is <n>"
            "callers have to know them all, and it is easy to mix them up."
            "Split it, if some of them only matter for part of what it does."
            "Join the ones that always go together into a type that has a meaning of its own."
            "Have it get what it can find out by itself. A struct that is only there to hold the parameters just hides them.")
        set(AT "${FILE}|${QUALIFIED}")
        set(HELPERS ${HELPERS_${QUALIFIED}} ${HELPERS_${AT}})
        if(DEFINED NARROW_FOR_MAX_ROUTING_COMPLEXITY OR NOT "${HELPERS}" STREQUAL "")
            check_routing()
        endif()
    endif()
endmacro()

macro(check_type)
    string(REGEX REPLACE "[|].*$" "" FILE "${TYPE}")
    classify(OWNER KIND "${FILE}")
    set(NAME "${NAME_${TYPE}}")
    if(OWNER IN_LIST OWNERS AND NOT "${NAME}" MATCHES "^__anon")
        set(PLACE "${PLACE_OF_${TYPE}}")
        cmake_path(RELATIVE_PATH PLACE BASE_DIRECTORY "${SOURCE_DIR}")
        list(LENGTH "METHODS_OF_${TYPE}" METHOD_COUNT)
        string(REGEX REPLACE "^.*::" "" SHORT "${NAME}")
        set(DEPTH 0)
        if(NOT "${BASES_OF_${TYPE}}" STREQUAL "")
            find_depth(DEPTH "${SHORT}" "${SHORT}")
        endif()
        check_limit(MAX_CLASS_LINES ${OWNER} CLASS "${NAME}" "" "${LINES_OF_${TYPE}}" "${PLACE}"
            "${NAME} is ${LINES_OF_${TYPE}} lines long, and the limit is <n>"
            "something this big rarely has one purpose, and all of it can change its state."
            "Find the fields that are only used together, and move them to a type of their own with what works on them."
            "Move what doesn't need its fields to functions outside it."
            "Give it a limit of its own with BECAUSE, if it really is one thing.")
        check_limit(MAX_CLASS_METHODS ${OWNER} CLASS "${NAME}" "" "${METHOD_COUNT}" "${PLACE}"
            "${NAME} has ${METHOD_COUNT} methods, and the limit is <n>"
            "it probably has several purposes, and whoever uses one of them has to look at all."
            "Split it along the groups of methods that use the same fields."
            "Move what only needs its public methods to functions outside it."
            "Give it a limit of its own with BECAUSE, if they all serve one purpose.")
        check_limit(MAX_CLASS_FIELDS ${OWNER} CLASS "${NAME}" "" "${FIELDS_OF_${TYPE}}" "${PLACE}"
            "${NAME} has ${FIELDS_OF_${TYPE}} fields, and the limit is <n>"
            "nobody can tell which combinations of them are valid."
            "Move the ones that change together to a type of their own, with a name that says what they are."
            "Leave out what can be worked out from the others."
            "Give it a limit of its own with BECAUSE, if its layout is given, such as by a device or a file format. Nesting them only to lower the number helps nobody.")
        check_limit(MAX_INHERITANCE_DEPTH ${OWNER} CLASS "${NAME}" "" "${DEPTH}" "${PLACE}"
            "${NAME} has ${DEPTH} classes above it, and the limit is <n>"
            "what it does is spread over all of them, and a change to any can break it."
            "Have it contain what it needs, rather than inherit it."
            "Join a level that adds little with the one below or above it.")
        if("${KIND}" STREQUAL "public" AND "${VISIBLE_FIELDS_OF_${TYPE}}" GREATER 0)
            find_policy(PUBLIC_FIELDS ${OWNER} "${FILE}" CLASS "${NAME}" "")
            add_record(LIMITED PUBLIC_FIELDS "${OWNER}:${NAME}" "${VISIBLE_FIELDS_OF_${TYPE}}" "${PLACE}"
                "everyone who uses ${OWNER} can change the fields of ${NAME}, as they are public (${VISIBLE_FIELDS_OF_${TYPE}} in all)"
                "they can't be changed any more without breaking someone, and nothing keeps them consistent."
                "Only declare it in the public header, and offer functions for what its users do with it."
                "Make them private, with methods for what its users do."
                "Keep it, if it is only a value that is passed around, and any combination of its fields is valid.")
        endif()
    endif()
endmacro()

# Reports the functions with a bool that says what to do.
macro(check_flags)
    list(REMOVE_DUPLICATES FLAGS)
    foreach(FLAG IN LISTS FLAGS)
        string(REPLACE "|" ";" PARTS "${FLAG}")
        list(GET PARTS 0 FILE)
        list(GET PARTS 1 LINE)
        list(GET PARTS 2 NAME)
        classify(OWNER KIND "${FILE}")
        set(IN_CLASS "${SCOPE_AT_${FLAG}}")
        if(NOT "${IN_CLASS}" STREQUAL "")
            set(NAME "${IN_CLASS}::${NAME}")
        endif()
        get_property(IS_KNOWN GLOBAL PROPERTY "HAS_FLAG_${OWNER}_${NAME}")
        # A function has a declaration and a definition.
        if(IS_KNOWN OR NOT OWNER IN_LIST OWNERS)
            continue()
        endif()
        cmake_path(RELATIVE_PATH FILE BASE_DIRECTORY "${SOURCE_DIR}")
        find_policy(BOOLEAN_PARAMETER ${OWNER} "${FILE}" FUNCTION "${NAME}" "${IN_CLASS}")
        if("${LIMITED_LEVEL}" MATCHES "^(OFF)?$")
            continue()
        endif()
        set_property(GLOBAL PROPERTY "HAS_FLAG_${OWNER}_${NAME}" TRUE)
        add_record(LIMITED BOOLEAN_PARAMETER "${OWNER}:${NAME}" "" "${FILE}:${LINE}"
            "${NAME} takes a bool besides other parameters"
            "a call with true or false in it doesn't say what that means, and it often makes one function out of two."
            "Offer two functions, if it chooses between two things to do."
            "Use an enum, whose names say what they mean."
            "Keep it, if it is only a value that is passed on.")
    endforeach()
endmacro()

# ---- Who uses whose fields ---------------------------------------------------

macro(check_fields)
    # Who changes them.
    foreach(WRITE IN LISTS WRITES)
        string(REGEX MATCH "^([^|]*)[|]((.*)[|][0-9]+)[|]([0-9]+)$" IGNORED "${WRITE}")
        set(USER "${CMAKE_MATCH_1}")
        set(FILE "${CMAKE_MATCH_3}")
        set(USER_LINE "${CMAKE_MATCH_4}")
        set(TYPE "${TYPE_AT_${CMAKE_MATCH_2}}")
        # A file often uses the same type many times.
        if("${TYPE}" STREQUAL "" OR DEFINED "IS_WRITE_SEEN_${USER}|${TYPE}")
            continue()
        endif()
        set("IS_WRITE_SEEN_${USER}|${TYPE}" TRUE)
        classify(OWNER KIND "${FILE}")
        classify(USER_OWNER KIND "${USER}")
        if("${OWNER}" STREQUAL "${USER_OWNER}"
           OR NOT OWNER IN_LIST SUBSYSTEMS OR NOT USER_OWNER IN_LIST SUBSYSTEMS
           OR DEFINED "IS_CHANGED_${USER_OWNER}|${TYPE}")
            continue()
        endif()
        set("IS_CHANGED_${USER_OWNER}|${TYPE}" TRUE)
        set(NAME "${NAME_${TYPE}}")
        cmake_path(RELATIVE_PATH USER BASE_DIRECTORY "${SOURCE_DIR}")
        find_policy(FOREIGN_WRITE ${USER_OWNER} "${FILE}" CLASS "${NAME}" "")
        add_record(LIMITED FOREIGN_WRITE "${USER_OWNER}" "${NAME}" "${USER}:${USER_LINE}"
            "${USER_OWNER} changes fields of ${NAME}, which belongs to ${OWNER}"
            "${OWNER} can't keep it consistent if others change it, and nobody can tell from ${OWNER} what can happen to it."
            "Have ${OWNER} offer a function that says what is being done, and does it."
            "Move the code to ${OWNER}, if it only works on ${NAME}."
            "Move ${NAME} to ${USER_OWNER}, if that is what decides about it.")
    endforeach()

    # And how many depend on how it looks.
    set(USED_TYPES)
    foreach(FIELD IN LISTS FIELDS)
        string(REGEX MATCH "^([^|]*)[|]((.*)[|][0-9]+)$" IGNORED "${FIELD}")
        set(USER "${CMAKE_MATCH_1}")
        set(FILE "${CMAKE_MATCH_3}")
        set(TYPE "${TYPE_AT_${CMAKE_MATCH_2}}")
        if("${TYPE}" STREQUAL "" OR DEFINED "IS_USE_SEEN_${USER}|${TYPE}")
            continue()
        endif()
        set("IS_USE_SEEN_${USER}|${TYPE}" TRUE)
        classify(OWNER KIND "${FILE}")
        classify(USER_OWNER KIND "${USER}")
        if(NOT "${OWNER}" STREQUAL "${USER_OWNER}"
           AND OWNER IN_LIST SUBSYSTEMS AND USER_OWNER IN_LIST SUBSYSTEMS
           AND NOT USER_OWNER IN_LIST "USERS_OF_${TYPE}")
            list(APPEND "USERS_OF_${TYPE}" ${USER_OWNER})
            list(APPEND USED_TYPES "${TYPE}")
            set("OWNER_OF_TYPE_${TYPE}" "${OWNER}")
        endif()
    endforeach()
    list(REMOVE_DUPLICATES USED_TYPES)
    foreach(TYPE IN LISTS USED_TYPES)
        set(NAME "${NAME_${TYPE}}")
        set(OWNER "${OWNER_OF_TYPE_${TYPE}}")
        set(PLACE "${PLACE_OF_${TYPE}}")
        cmake_path(RELATIVE_PATH PLACE BASE_DIRECTORY "${SOURCE_DIR}")
        list(LENGTH "USERS_OF_${TYPE}" COUNT)
        list(SORT "USERS_OF_${TYPE}")
        list(JOIN "USERS_OF_${TYPE}" ", " NAMES)
        check_limit(MAX_FIELD_USERS ${OWNER} CLASS "${NAME}" "" ${COUNT} "${PLACE}"
            "${COUNT} other subsystems use the fields of ${NAME} directly, and the limit is <n>: ${NAMES}"
            "none of its fields can change without changing all of them."
            "Offer functions for what they get from it, so that they don't depend on how it is stored."
            "Split it, if each of them only needs its own part."
            "Give it a limit of its own with BECAUSE, if it is a value that they agree on, such as a message.")
    endforeach()
endmacro()

# ---- Who calls what ----------------------------------------------------------
#
# A function goes by its name with its scope, after the path and a | if no other file can
# see it. Overloads count as one.

# Sets OUT_VAR to the function that starts at PLACE, or to nothing if ctags hasn't found
# it, such as one that a macro makes. NAMED_AT_<PLACE> is where its name is.
macro(find_function OUT_VAR PLACE)
    set(START "${PLACE}")
    if(NOT DEFINED "FUNCTION_AT_${START}")
        string(REGEX MATCH "^(.*)[|]([0-9]+)[|](.*)$" IGNORED "${START}")
        set(FILE "${CMAKE_MATCH_1}")
        set(LINE "${CMAKE_MATCH_2}")
        set(NAME "${CMAKE_MATCH_3}")
        set(CALLED_AS "")
        # What it returns, or that it is a template, can be on lines of its own.
        foreach(STEP RANGE 0 3)
            math(EXPR AT "${LINE} + ${STEP}")
            set(KEY "${FILE}|${AT}")
            set(NAMES "${NAMES_AT_${KEY}}")
            if(NOT "${NAMES}" STREQUAL "")
                if(NOT NAME IN_LIST NAMES)
                    list(GET NAMES 0 NAME)
                endif()
                set(KEY "${KEY}|${NAME}")
                set("NAMED_AT_${START}" "${KEY}")
                set(SCOPE "${SCOPE_AT_${KEY}}")
                set(IN_CLASS "")
                if(DEFINED "IS_TYPE_${SCOPE}")
                    set(IN_CLASS "${SCOPE}")
                endif()
                join_scope(CALLED_AS "${SCOPE}" "${NAME}")
                if("${FILE}" MATCHES "${SOURCE_ENDING}" AND "${IN_CLASS}" STREQUAL ""
                   AND NOT "${FILE}|${CALLED_AS}" IN_LIST SEEN_BY_OTHERS)
                    set(CALLED_AS "${FILE}|${CALLED_AS}")
                endif()
                set("FILE_OF_${CALLED_AS}" "${FILE}")
                set("CLASS_OF_${CALLED_AS}" "${IN_CLASS}")
                break()
            endif()
        endforeach()
        set("FUNCTION_AT_${START}" "${CALLED_AS}")
    endif()
    set(${OUT_VAR} "${FUNCTION_AT_${START}}")
endmacro()

# Sets, from CALLS, TAKEN and VISIBLE:
#
#   PLACES_SEEN              <function>|<path>|<line>, for those that other files can call
#   CALLERS_<function>       what calls it, apart from itself
#   CALLED_FROM_<function>   the files that these are in
#   HELPERS_<function>       what only it calls, in the same subsystem
#   IS_TAKEN_<function>      whether something could call it that nobody can see
macro(find_callers)
    foreach(TYPE IN LISTS TYPES)
        set("IS_TYPE_${NAME_${TYPE}}" TRUE)
    endforeach()
    set(SEEN_BY_OTHERS)
    set(PLACES_SEEN)
    foreach(PLACE IN LISTS VISIBLE)
        # At first, all of them look as if they were only for their own file.
        find_function(FUNCTION "${PLACE}")
        unset("FUNCTION_AT_${PLACE}")
        if("${FUNCTION}" MATCHES "^(.*)[|]([^|]*)$")
            list(APPEND PLACES_SEEN "${CMAKE_MATCH_2}|${CMAKE_MATCH_1}|${AT}")
            list(APPEND SEEN_BY_OTHERS "${FUNCTION}")
        endif()
    endforeach()
    foreach(PLACE IN LISTS TAKEN)
        find_function(FUNCTION "${PLACE}")
        set("IS_TAKEN_${FUNCTION}" TRUE)
    endforeach()
    set(CALLED)
    foreach(CALL IN LISTS CALLS)
        string(REGEX MATCH "^([^|]*[|][0-9]+[|][^|]*)[|](.*)$" IGNORED "${CALL}")
        set(CALLER_PLACE "${CMAKE_MATCH_2}")
        find_function(FUNCTION "${CMAKE_MATCH_1}")
        find_function(CALLER "${CALLER_PLACE}")
        if("${CALLER}" STREQUAL "")
            set("IS_TAKEN_${FUNCTION}" TRUE)
        elseif(NOT "${FUNCTION}" STREQUAL "" AND NOT "${FUNCTION}" STREQUAL "${CALLER}")
            string(REGEX REPLACE "[|].*$" "" FILE "${CALLER_PLACE}")
            list(APPEND "CALLERS_${FUNCTION}" "${CALLER}")
            list(APPEND "CALLED_FROM_${FUNCTION}" "${FILE}")
            list(APPEND CALLED "${FUNCTION}")
        endif()
    endforeach()
    list(REMOVE_DUPLICATES CALLED)
    foreach(FUNCTION IN LISTS CALLED)
        list(REMOVE_DUPLICATES "CALLERS_${FUNCTION}")
        list(REMOVE_DUPLICATES "CALLED_FROM_${FUNCTION}")
        list(LENGTH "CALLERS_${FUNCTION}" COUNT)
        string(REGEX REPLACE "^.*[|]" "" NAME "${FUNCTION}")
        if(COUNT EQUAL 1 AND NOT IS_TAKEN_${FUNCTION} AND NOT IS_OFFERED_${NAME})
            classify(OWNER KIND "${FILE_OF_${FUNCTION}}")
            classify(USER_OWNER KIND "${CALLED_FROM_${FUNCTION}}")
            if("${OWNER}" STREQUAL "${USER_OWNER}")
                list(APPEND "HELPERS_${CALLERS_${FUNCTION}}" "${NAME}")
            endif()
        endif()
    endforeach()
endmacro()

# Reports FUNCTION at PLACE, called QUALIFIED, if it is too complicated for one that
# leaves so much to others. HELPERS is what only it calls. The more there are, the
# further the limit goes down from that of MAX_FUNCTION_COMPLEXITY.
macro(check_routing)
    list(LENGTH HELPERS COUNT)
    find_policy(MAX_ROUTING_COMPLEXITY ${OWNER} "${FILE}" FUNCTION "${QUALIFIED}" "${IN_CLASS}")
    set(HAS_OWN TRUE)
    if("${NARROWEST}" STREQUAL "")
        set(HAS_OWN FALSE)
    endif()
    foreach(KEY LEVEL LIMIT HARD_LEVEL HARD_LIMIT HELPERS WHY INSTEAD)
        set(ROUTING_${KEY} "${LIMITED_${KEY}}")
    endforeach()
    if(COUNT GREATER 0 AND NOT "${ROUTING_LEVEL}" MATCHES "^(OFF)?$")
        find_policy(MAX_FUNCTION_COMPLEXITY ${OWNER} "${FILE}" FUNCTION "${QUALIFIED}" "${IN_CLASS}")
        if(NOT "${LIMITED_LEVEL}" MATCHES "^(OFF)?$"
           AND (HAS_OWN OR "${NARROWEST}" STREQUAL "" OR "${LIMITED_WHY}" STREQUAL ""))
            set(STEPS ${COUNT})
            if(STEPS GREATER ROUTING_HELPERS)
                set(STEPS ${ROUTING_HELPERS})
            endif()
            foreach(KEY LIMIT HARD_LIMIT)
                if(NOT "${ROUTING_${KEY}}" STREQUAL "")
                    # Rounded to the nearest one.
                    math(EXPR ROUTING_${KEY}
                        "(2 * ${LIMITED_LIMIT} * (100 * ${ROUTING_HELPERS} - (100 - ${ROUTING_${KEY}}) * ${STEPS}) + 100 * ${ROUTING_HELPERS}) / (200 * ${ROUTING_HELPERS})")
                endif()
            endforeach()
            if(COMPLEXITY GREATER ROUTING_LIMIT)
                _arch_raise(ROUTING ${COMPLEXITY})
                list(SUBLIST HELPERS 0 4 NAMES)
                list(JOIN NAMES ", " NAMES)
                if(COUNT GREATER 4)
                    math(EXPR MORE "${COUNT} - 4")
                    string(APPEND NAMES " and ${MORE} more")
                endif()
                set(WHAT "${COUNT} functions")
                if(COUNT EQUAL 1)
                    set(WHAT "a function")
                endif()
                add_record(ROUTING MAX_ROUTING_COMPLEXITY "${OWNER}:${QUALIFIED}" "${COMPLEXITY}" "${PLACE}"
                    "${QUALIFIED} has a cognitive complexity of ${COMPLEXITY}, and the limit is ${ROUTING_LIMIT} for one with ${WHAT} that only it calls: ${NAMES}"
                    "it leaves its steps to others, but still has some of the work in it, so neither can be read alone."
                    "Give what it still does itself a function too, so that it only says which steps there are, and when."
                    "Use a switch or a table to choose between values. A whole switch counts as one condition."
                    "Join steps that only make sense together, if it was cut into too many."
                    "Give it a limit of its own with BECAUSE, if all that is left in it is plain choices.")
            endif()
        endif()
    endif()
endmacro()

# Writes the functions that few others call to a file, as FEW_CALLERS. Which of them the
# rest of the project mentions is for architectureCheck.cmake to find out, as that can
# change without compiling a subsystem. Each is
# <rule>|<subsystem>|<function>|<path>|<line>|<who calls it>|<paths where it is known>
macro(find_few_callers)
    set(FEW_CALLERS)
    foreach(ENTRY IN LISTS PLACES_SEEN)
        string(REGEX MATCH "^([^|]*)[|](([^|]*)[|][0-9]+)$" IGNORED "${ENTRY}")
        set(FUNCTION "${CMAKE_MATCH_1}")
        set(PLACE "${CMAKE_MATCH_2}")
        set(FILE "${CMAKE_MATCH_3}")
        classify(OWNER KIND "${FILE}")
        if(NOT OWNER IN_LIST OWNERS OR IS_TAKEN_${FUNCTION}
           OR "${CALLERS_${FUNCTION}}" STREQUAL "")
            continue()
        endif()
        set(CLASSES)
        foreach(CALLER IN LISTS "CALLERS_${FUNCTION}")
            list(APPEND CLASSES "=${CLASS_OF_${CALLER}}")
        endforeach()
        set(USERS)
        foreach(USER IN LISTS "CALLED_FROM_${FUNCTION}")
            classify(USER_OWNER KIND "${USER}")
            # BELONGS_ELSEWHERE is about subsystems, so calls from tests don't count.
            if(USER_OWNER IN_LIST SUBSYSTEMS)
                list(APPEND USERS "=${USER_OWNER}")
            endif()
        endforeach()
        list(REMOVE_DUPLICATES CLASSES)
        list(REMOVE_DUPLICATES USERS)
        set(PATHS ${FILE} ${HEADERS_WITH_${FUNCTION}} ${CALLED_FROM_${FUNCTION}})
        list(REMOVE_DUPLICATES PATHS)
        list(JOIN PATHS "," PATHS)
        if("${CALLED_FROM_${FUNCTION}}" STREQUAL "${FILE}")
            # UNUSED_API is for those that are offered to others.
            if(NOT IS_OFFERED_${FUNCTION})
                list(APPEND FEW_CALLERS
                    "COULD_BE_PRIVATE|${OWNER}|${FUNCTION}|${PLACE}||${PATHS}")
            endif()
        elseif("${CLASSES}" MATCHES "^=([^;]+)$")
            list(APPEND FEW_CALLERS
                "ONLY_USED_BY_ONE_CLASS|${OWNER}|${FUNCTION}|${PLACE}|${CMAKE_MATCH_1}|${PATHS}")
        endif()
        # If nobody else uses the subsystem, this is so for all that it offers.
        if(IS_OFFERED_${FUNCTION} AND "${USERS}" MATCHES "^=[^;]+$"
           AND NOT "${USERS}" STREQUAL "=${OWNER}" AND USED_BY_COUNT_${OWNER} GREATER 1)
            string(SUBSTRING "${USERS}" 1 -1 USER_OWNER)
            list(APPEND FEW_CALLERS
                "BELONGS_ELSEWHERE|${OWNER}|${FUNCTION}|${PLACE}|${USER_OWNER}|")
        endif()
    endforeach()
    file(WRITE "${DIR}/callers.cmake" "set(FEW_CALLERS [=====[${FEW_CALLERS}]=====])\n")
endmacro()

# ---- What is easy to get wrong when calling ----------------------------------

# Sets PLACE to where the function <path>|<line>|<name> is, relative to the project, and
# NAME, IN_CLASS and OWNER to what is known about it. OWNER is empty if it isn't one that
# others can call.
macro(find_public FUNCTION)
    string(REGEX MATCH "^(.*)[|]([0-9]+)[|](.*)$" IGNORED "${FUNCTION}")
    set(FILE "${CMAKE_MATCH_1}")
    set(LINE "${CMAKE_MATCH_2}")
    set(NAME "${CMAKE_MATCH_3}")
    set(AT "${FUNCTION}")
    set(IN_CLASS "${SCOPE_AT_${AT}}")
    join_scope(NAME "${IN_CLASS}" "${NAME}")
    classify(OWNER KIND "${FILE}")
    set(AT "${OWNER}|${NAME}")
    if(NOT OWNER IN_LIST OWNERS OR NOT IS_PUBLIC_${AT})
        set(OWNER "")
    endif()
    cmake_path(RELATIVE_PATH FILE BASE_DIRECTORY "${SOURCE_DIR}" OUTPUT_VARIABLE PLACE)
    string(APPEND PLACE ":${LINE}")
endmacro()

# Reports the public functions whose parameters the compiler accepts in the wrong order.
macro(check_swappable)
    foreach(ENTRY IN LISTS SWAPPABLE)
        string(REGEX MATCH "^(.*)[|]([^|]*)[|]([^|]*)[|]([0-9]+)$" IGNORED "${ENTRY}")
        set(FUNCTION "${CMAKE_MATCH_1}")
        set(FIRST "${CMAKE_MATCH_2}")
        set(LAST "${CMAKE_MATCH_3}")
        set(COUNT "${CMAKE_MATCH_4}")
        find_public("${FUNCTION}")
        if("${OWNER}" STREQUAL "")
            continue()
        endif()
        find_policy(SWAPPABLE_PARAMETERS ${OWNER} "${FILE}" FUNCTION "${NAME}" "${IN_CLASS}")
        set(SHOWN "${FIRST} and ${LAST}")
        if(COUNT GREATER 2)
            set(SHOWN "the ${COUNT} parameters from ${FIRST} to ${LAST}")
        endif()
        add_record(LIMITED SWAPPABLE_PARAMETERS "${OWNER}:${NAME}" "${FIRST} ${LAST}" "${PLACE}"
            "${NAME} takes ${SHOWN} next to each other, and the compiler accepts them in any order"
            "a call that has them the wrong way round looks right, and compiles."
            "Give them types of their own, if they are different things, such as a width and a height."
            "Have it take a struct, whose fields are named in the call."
            "Keep it, if everybody knows the order, as with a pointer and a size, or x and y.")
    endforeach()
endmacro()

# Sets OUT_VAR to TYPE, as ctags has it, and what the typedefs of the project say that it
# stands for, without const and what is in <>.
function(find_type_names OUT_VAR TYPE)
    set(FOUND)
    foreach(STEP RANGE 0 4)
        string(REGEX REPLACE "^(typename|struct|union|class|enum):" "" TYPE "${TYPE}")
        string(REGEX REPLACE "<.*>" "" TYPE "${TYPE}")
        string(REGEX REPLACE "(^| )(const|volatile|struct|union|class|enum|typename) " "\\1" TYPE
            "${TYPE}")
        string(REGEX REPLACE "[ &]+$|^:+" "" TYPE "${TYPE}")
        if("${TYPE}" MATCHES "^-?$" OR "${TYPE}" IN_LIST FOUND)
            break()
        endif()
        list(APPEND FOUND "${TYPE}")
        string(REGEX REPLACE "^.*::" "" SHORT "${TYPE}")
        set(TYPE "${STANDS_FOR_${SHORT}}")
    endforeach()
    set(${OUT_VAR} "${FOUND}" PARENT_SCOPE)
endfunction()

# Reports the public functions that say whether something worked, if callers can ignore it
# without knowing.
macro(check_results)
    foreach(ENTRY IN LISTS IGNORABLE)
        find_function(FUNCTION "${ENTRY}")
        set(FUNCTION "${NAMED_AT_${ENTRY}}")
        # The compiler doesn't expect anyone to use what an operator returns.
        if("${FUNCTION}" STREQUAL "" OR "${FUNCTION}" MATCHES "[|]operator[^|]*$")
            continue()
        endif()
        find_public("${FUNCTION}")
        get_property(IS_KNOWN GLOBAL PROPERTY "IS_IGNORABLE_${OWNER}_${NAME}")
        if("${OWNER}" STREQUAL "" OR IS_KNOWN)
            continue()
        endif()
        find_policy(IGNORABLE_RESULT ${OWNER} "${FILE}" FUNCTION "${NAME}" "${IN_CLASS}")
        if("${LIMITED_LEVEL}" MATCHES "^(OFF)?$")
            continue()
        endif()
        set(EXPECTED ${LIMITED_LIMIT})
        if("${EXPECTED}" STREQUAL "${RESULT_TYPES}")
            find_style(STYLE ${OWNER} "${FILE}")
            list(APPEND EXPECTED ${ERROR_RETURNS_${STYLE}})
        endif()
        _arch_name_pattern(PATTERN IGNORED "${OWNER}" "" ${EXPECTED})
        find_type_names(NAMES "${RETURNS_AT_${FUNCTION}}")
        list(FILTER NAMES INCLUDE REGEX "${PATTERN}")
        if(NOT NAMES)
            continue()
        endif()
        # Overloads count as one.
        set_property(GLOBAL PROPERTY "IS_IGNORABLE_${OWNER}_${NAME}" TRUE)
        find_type_names(NAMES "${RETURNS_AT_${FUNCTION}}")
        list(GET NAMES 0 TYPE)
        list(GET NAMES -1 REAL_TYPE)
        set(FOR_TYPE)
        if(NOT "${REAL_TYPE}" MATCHES "^(bool|_Bool|int|unsigned|size_t|std::.*)$|[*]$")
            set(FOR_TYPE "Mark ${TYPE} itself instead, if no caller should ignore one.")
        endif()
        add_record(LIMITED IGNORABLE_RESULT "${OWNER}:${NAME}" "" "${PLACE}"
            "${NAME} returns ${TYPE}, and nothing tells a caller who ignores it"
            "a failure that nobody looks at goes on as if all was well, and shows up somewhere else."
            "Mark it with [[nodiscard]], or __attribute__((warn_unused_result)) in C before C23, so that the compiler reports each call that ignores it."
            ${FOR_TYPE}
            "Have it return nothing, if no caller can do anything about it."
            "Turn this off for it with BECAUSE, if callers may ignore it.")
    endforeach()
endmacro()

# ---- How failure is reported -------------------------------------------------

# Sets OUT_VAR to TYPES as a text, with WORD before the last one.
function(join_types OUT_VAR WORD)
    list(JOIN ARGN ", " TEXT)
    string(REGEX REPLACE ", ([^,]*)$" " ${WORD} \\1" TEXT "${TEXT}")
    set(${OUT_VAR} "${TEXT}" PARENT_SCOPE)
endfunction()

# Sets OUT_VAR to what the names of ERROR_RETURNS_, ERROR_THROWS_ and THROW_SET_ end with
# for FILE of OWNER: that of a PATHS policy about ERROR_STYLE, or else OWNER.
macro(find_style OUT_VAR OWNER IN_FILE)
    _arch_find_path_policy(STYLE_PATH ERROR_STYLE "${IN_FILE}")
    set(${OUT_VAR} "${OWNER}")
    if(NOT "${STYLE_PATH}" STREQUAL "")
        set(${OUT_VAR} "PATH_${STYLE_PATH}_${OWNER}")
    endif()
endmacro()

# Reports the public functions that return an error of another type than the ERROR_STYLE
# that holds for them.
macro(check_returned_errors)
    # What is an error to one subsystem is one to all of them.
    _arch_name_pattern(PATTERN IGNORED "" "" ${RESULT_TYPES})
    set(ERROR_PATTERNS "${PATTERN}")
    set(STYLES ${SUBSYSTEMS})
    foreach(NUMBER IN LISTS PATHS_FOR_ERROR_STYLE)
        foreach(SUBSYSTEM IN LISTS SUBSYSTEMS)
            list(APPEND STYLES "PATH_${NUMBER}_${SUBSYSTEM}")
        endforeach()
    endforeach()
    foreach(STYLE IN LISTS STYLES)
        if(NOT "${ERROR_RETURNS_${STYLE}}" STREQUAL "")
            _arch_name_pattern(RETURNS_PATTERN_${STYLE} IGNORED "" "" ${ERROR_RETURNS_${STYLE}})
            string(APPEND ERROR_PATTERNS "|${RETURNS_PATTERN_${STYLE}}")
        endif()
    endforeach()
    foreach(FUNCTION IN LISTS PUBLIC_FUNCTIONS)
        set(RETURNED "${RETURNS_AT_${FUNCTION}}")
        # A pointer or reference is to an error that was there already.
        if("${FUNCTION}" MATCHES "[|]operator[^|]*$" OR "${RETURNED}" MATCHES "[&*] *$|^-?$")
            continue()
        endif()
        find_type_names(NAMES "${RETURNED}")
        list(FILTER NAMES EXCLUDE REGEX "^$")
        if(NOT NAMES OR "bool" IN_LIST NAMES OR "_Bool" IN_LIST NAMES)
            continue()
        endif()
        set(ERRORS ${NAMES})
        list(FILTER ERRORS INCLUDE REGEX "${ERROR_PATTERNS}")
        if(NOT ERRORS)
            continue()
        endif()
        find_public("${FUNCTION}")
        find_style(STYLE ${OWNER} "${FILE}")
        if("${OWNER}" STREQUAL "" OR "${ERROR_RETURNS_${STYLE}}" STREQUAL "")
            continue()
        endif()
        list(FILTER NAMES INCLUDE REGEX "${RETURNS_PATTERN_${STYLE}}")
        list(GET ERRORS 0 TYPE)
        get_property(IS_KNOWN GLOBAL PROPERTY "IS_RETURNED_${OWNER}_${NAME}_${TYPE}")
        _arch_policy_in(STYLE_POLICY "ERROR_STYLE_${OWNER}" ERROR_STYLE "${FILE}")
        if(NAMES OR IS_KNOWN OR "${${STYLE_POLICY}_LEVEL}" STREQUAL "OFF")
            continue()
        endif()
        set_property(GLOBAL PROPERTY "IS_RETURNED_${OWNER}_${NAME}_${TYPE}" TRUE)
        set(TYPES_SHOWN "${ERROR_RETURNS_${STYLE}}")
        if("${TYPES_SHOWN}" STREQUAL "NOTHING")
            set(EXPECTED "${OWNER} should return no errors")
            set(ADVICE "Report it in the way that the rest of ${OWNER} does.")
            if(NOT "${ERROR_THROWS_${STYLE}}" MATCHES "^(NOTHING)?$")
                join_types(TYPES_SHOWN "or" ${ERROR_THROWS_${STYLE}})
                set(ADVICE "Throw ${TYPES_SHOWN} instead.")
            endif()
        else()
            join_types(TYPES_SHOWN "or" ${TYPES_SHOWN})
            set(EXPECTED "${OWNER} should return ${TYPES_SHOWN} for errors")
            set(ADVICE "Return ${TYPES_SHOWN} instead.")
        endif()
        add_record(${STYLE_POLICY} ERROR_STYLE "${OWNER}:${NAME}" "returns ${TYPE}" "${PLACE}"
            "${NAME} returns ${TYPE}, but ${EXPECTED}"
            "callers have to learn one more way to find out what went wrong, and sooner or later one of them forgets it."
            "${ADVICE}"
            "Give ${OWNER} an ERROR_STYLE of its own with BECAUSE, if failure means something else there."
            "Keep it, if this isn't about something that ${NAME} failed to do.")
    endforeach()
endmacro()

# Sets NAME to the function <path>|<line>|<name>, and IN_CLASS to its class. If there is none
# around LINE of FILE, NAME is the innermost class there, or else the file.
macro(find_around FUNCTION FILE LINE)
    set(IN_CLASS "")
    set(NAME "")
    if(NOT "${FUNCTION}" STREQUAL "||")
        find_function(NAME "${FUNCTION}")
        set(IN_CLASS "${CLASS_OF_${NAME}}")
        string(REGEX REPLACE "^.*[|]" "" NAME "${NAME}")
    endif()
    if("${NAME}" STREQUAL "")
        set(SMALLEST 0)
        foreach(TYPE_AROUND IN LISTS TYPES)
            if(NOT "${PLACE_OF_${TYPE_AROUND}}" MATCHES "^(.*):([0-9]+)$"
               OR NOT "${CMAKE_MATCH_1}" STREQUAL "${FILE}" OR CMAKE_MATCH_2 GREATER "${LINE}")
                continue()
            endif()
            set(SIZE "${LINES_OF_${TYPE_AROUND}}")
            math(EXPR AFTER "${CMAKE_MATCH_2} + ${SIZE}")
            if("${LINE}" LESS AFTER AND (SMALLEST EQUAL 0 OR SIZE LESS SMALLEST))
                set(SMALLEST "${SIZE}")
                set(IN_CLASS "${NAME_${TYPE_AROUND}}")
            endif()
        endforeach()
        set(NAME "${IN_CLASS}")
    endif()
    if("${NAME}" STREQUAL "")
        set(NAME "${FILE}")
        cmake_path(RELATIVE_PATH NAME BASE_DIRECTORY "${SOURCE_DIR}")
    endif()
endmacro()

# Reports each throw that the ERROR_STYLE of its subsystem doesn't allow, once for each
# function and type.
macro(check_thrown)
    foreach(ENTRY IN LISTS THROWN)
        string(REGEX MATCH "^([0-9]+)[|]([^|]*)[|]([0-9]+)[|]([^|]*)[|]([^|]*)[|](.*)$"
            IGNORED "${ENTRY}")
        set(NUMBER "${CMAKE_MATCH_1}")
        set(THROWN_IN "${CMAKE_MATCH_2}")
        set(THROWN_AT "${CMAKE_MATCH_3}")
        set(HOW "${CMAKE_MATCH_4}")
        set(TYPE "${CMAKE_MATCH_5}")
        set(RAISER "${CMAKE_MATCH_6}")
        classify(OWNER KIND "${THROWN_IN}")
        find_style(STYLE "${OWNER}" "${THROWN_IN}")
        if(NOT OWNER IN_LIST OWNERS OR NOT "${THROW_SET_${STYLE}}" STREQUAL "${NUMBER}")
            continue()
        endif()
        _arch_policy_in(STYLE_POLICY "ERROR_STYLE_${OWNER}" ERROR_STYLE "${THROWN_IN}")
        find_around("${RAISER}" "${THROWN_IN}" "${THROWN_AT}")
        cmake_path(RELATIVE_PATH THROWN_IN BASE_DIRECTORY "${SOURCE_DIR}")
        if("${TYPE}" STREQUAL "")
            set(TYPE "something that isn't a class")
        endif()
        get_property(IS_KNOWN GLOBAL PROPERTY "IS_THROWN_${OWNER}_${NAME}_${HOW}_${TYPE}")
        if(IS_KNOWN)
            continue()
        endif()
        set_property(GLOBAL PROPERTY "IS_THROWN_${OWNER}_${NAME}_${HOW}_${TYPE}" TRUE)
        set(EXPECTED "${OWNER} should throw nothing")
        if(NOT "${ERROR_THROWS_${STYLE}}" STREQUAL "NOTHING")
            join_types(TYPES_SHOWN "or" ${ERROR_THROWS_${STYLE}})
            set(EXPECTED "${OWNER} should only throw ${TYPES_SHOWN}")
            set(ADVICE "Throw ${TYPES_SHOWN} instead, or a type that derives from it.")
        elseif(NOT "${ERROR_RETURNS_${STYLE}}" MATCHES "^(NOTHING)?$")
            join_types(TYPES_SHOWN "or" ${ERROR_RETURNS_${STYLE}})
            set(ADVICE "Return ${TYPES_SHOWN} instead.")
        else()
            set(ADVICE "Have what it returns say that it failed.")
        endif()
        if("${HOW}" STREQUAL "passes on")
            string(PREPEND ADVICE "Catch it here, and add what the caller needs to know. ")
        endif()
        add_record(${STYLE_POLICY} ERROR_STYLE "${OWNER}:${NAME}" "${HOW} ${TYPE}"
            "${THROWN_IN}:${THROWN_AT}"
            "${NAME} ${HOW} ${TYPE}, but ${EXPECTED}"
            "callers handle the errors that they know about, and this one gets past them."
            "${ADVICE}"
            "Give ${OWNER} an ERROR_STYLE of its own with BECAUSE, if failure means something else there."
            "Keep it, if something else in ${OWNER} always catches it.")
    endforeach()
endmacro()

# ---- Who owns what -----------------------------------------------------------

# Reports the functions that use new or delete themselves, once for each of the two.
macro(check_owned)
    foreach(ENTRY IN LISTS OWNED)
        string(REGEX MATCH "^([a-z]+)[|]([^|]*)[|]([0-9]+)[|](.*)$" IGNORED "${ENTRY}")
        set(HOW "${CMAKE_MATCH_1}")
        set(OWNED_IN "${CMAKE_MATCH_2}")
        set(OWNED_AT "${CMAKE_MATCH_3}")
        set(BY "${CMAKE_MATCH_4}")
        classify(OWNER KIND "${OWNED_IN}")
        if(NOT OWNER IN_LIST OWNERS)
            continue()
        endif()
        find_around("${BY}" "${OWNED_IN}" "${OWNED_AT}")
        get_property(IS_KNOWN GLOBAL PROPERTY "IS_OWNED_${OWNER}_${NAME}_${HOW}")
        if(IS_KNOWN)
            continue()
        endif()
        find_policy(RAW_OWNERSHIP ${OWNER} "${OWNED_IN}" FUNCTION "${NAME}" "${IN_CLASS}")
        if("${LIMITED_LEVEL}" MATCHES "^(OFF)?$")
            continue()
        endif()
        set_property(GLOBAL PROPERTY "IS_OWNED_${OWNER}_${NAME}_${HOW}" TRUE)
        cmake_path(RELATIVE_PATH OWNED_IN BASE_DIRECTORY "${SOURCE_DIR}")
        set(TEXT "${NAME} makes something with new, so somebody has to remember to delete it")
        set(ADVICE "Make it with std::make_unique, or std::make_shared if several own it, and pass that on.")
        if("${HOW}" STREQUAL "delete")
            set(TEXT "${NAME} deletes something itself, so it has to know that nobody else does or still uses it")
            set(ADVICE "Have a std::unique_ptr own it from where it is made, with a deleter of its own if it needs one.")
        endif()
        add_record(LIMITED RAW_OWNERSHIP "${OWNER}:${NAME}" "${HOW}" "${OWNED_IN}:${OWNED_AT}"
            "${TEXT}"
            "nothing in the code says who owns it, and an early return or an exception in between loses it."
            "${ADVICE}"
            "Use a plain variable, or a container such as std::vector, if it doesn't need to be on the heap by itself."
            "Turn this off with BECAUSE for the CLASS whose only job is to own it.")
    endforeach()
endmacro()

# Sets OUT_VAR to what TYPE, as ctags has it, is if it refers to something elsewhere: a
# pointer, a reference or a view. It is empty if it doesn't, or if it is a pointer to a
# function or a member. Looks through the typedefs of the project.
function(find_reference OUT_VAR TYPE)
    set(${OUT_VAR} "" PARENT_SCOPE)
    foreach(STEP RANGE 0 4)
        string(REGEX REPLACE "^(typename|struct|union|class|enum):" "" TYPE "${TYPE}")
        string(REGEX REPLACE "<.*>" "" TYPE "${TYPE}")
        if("${TYPE}" MATCHES "[(]|::[*]")
            return()
        elseif("${TYPE}" MATCHES "[*]")
            set(${OUT_VAR} "a pointer" PARENT_SCOPE)
            return()
        elseif("${TYPE}" MATCHES "&")
            set(${OUT_VAR} "a reference" PARENT_SCOPE)
            return()
        elseif("${TYPE}" MATCHES "(^|[: ])((basic_|w|u8|u16|u32)?string_view|span|reference_wrapper)( |$)")
            set(${OUT_VAR} "a ${CMAKE_MATCH_2}" PARENT_SCOPE)
            return()
        endif()
        string(REGEX REPLACE "^.*[: ]" "" SHORT "${TYPE}")
        set(TYPE "${STANDS_FOR_${SHORT}}")
        if("${TYPE}" STREQUAL "")
            return()
        endif()
    endforeach()
endfunction()

# Sets OUT_VAR to whether the field on LINE of FILE has a comment with words in it, on the
# same line or right above it. The fields on the lines in IS_POINTER_AT_<path>|<line> can
# share the one above the first of them.
function(has_own_comment OUT_VAR FILE LINE)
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
        # A comment after a field is only about that one.
        if("${TEXT}" MATCHES "[*]/[ \t]*$" AND NOT "${TEXT}" MATCHES "[^ \t].*/[*]")
            set(IN_COMMENT TRUE)
        endif()
        if(IN_COMMENT OR "${TEXT}" MATCHES "^[ \t]*//")
            if("${TEXT}" MATCHES "[A-Za-z]")
                return()
            elseif("${TEXT}" MATCHES "/[*]")
                set(IN_COMMENT FALSE)
            endif()
        elseif(NOT DEFINED "IS_POINTER_AT_${AT}")
            # A line without an end is the start of the same field. read_lines() has replaced
            # each ; by a space.
            string(REGEX REPLACE "(//.*|/[*].*[*]/[ \t]*)$" "" TEXT "${TEXT}")
            if("${TEXT}" MATCHES "[{}: ][ \t]*$|^[ \t]*(#|$)")
                break()
            endif()
        endif()
    endwhile()
    set(${OUT_VAR} FALSE PARENT_SCOPE)
endfunction()

# Reports the fields of public types that refer to something elsewhere, if no comment says
# anything about them.
macro(check_pointers)
    set(FOUND_POINTERS)
    foreach(ENTRY IN LISTS POINTERS)
        string(REGEX MATCH "^([^|]*)[|]([0-9]+)[|]([^|]*)[|]([^|]*)[|](.*)$" IGNORED "${ENTRY}")
        set(AT "${CMAKE_MATCH_1}|${CMAKE_MATCH_2}")
        set(FIELD "${CMAKE_MATCH_3}")
        set(TYPE "${CMAKE_MATCH_1}|${CMAKE_MATCH_5}")
        find_reference(WHAT "${CMAKE_MATCH_4}")
        if(NOT "${WHAT}" STREQUAL "" AND NOT "${NAME_${TYPE}}" MATCHES "^(__anon.*)?$")
            set("IS_POINTER_AT_${AT}" TRUE)
            list(APPEND FOUND_POINTERS "${AT}|${FIELD}|${WHAT}|${NAME_${TYPE}}")
        endif()
    endforeach()
    foreach(ENTRY IN LISTS FOUND_POINTERS)
        string(REGEX MATCH "^([^|]*)[|]([0-9]+)[|]([^|]*)[|]([^|]*)[|](.*)$" IGNORED "${ENTRY}")
        set(FILE "${CMAKE_MATCH_1}")
        set(LINE "${CMAKE_MATCH_2}")
        set(FIELD "${CMAKE_MATCH_3}")
        set(WHAT "${CMAKE_MATCH_4}")
        set(NAME "${CMAKE_MATCH_5}")
        classify(OWNER KIND "${FILE}")
        find_policy(UNDOCUMENTED_POINTER ${OWNER} "${FILE}" CLASS "${NAME}" "")
        if("${LIMITED_LEVEL}" MATCHES "^(OFF)?$")
            continue()
        endif()
        read_lines("${FILE}")
        has_own_comment(HAS_COMMENT "${FILE}" "${LINE}")
        if(HAS_COMMENT)
            continue()
        endif()
        cmake_path(RELATIVE_PATH FILE BASE_DIRECTORY "${SOURCE_DIR}")
        set(HOLD "Hold the value itself")
        if(NOT C_HEADERS_${OWNER})
            string(APPEND HOLD ", or a std::unique_ptr to it")
        endif()
        add_record(LIMITED UNDOCUMENTED_POINTER "${OWNER}:${NAME}::${FIELD}" "" "${FILE}:${LINE}"
            "${NAME}::${FIELD} is ${WHAT}, and no comment says who owns what it refers to"
            "whoever sets it has to know how long that has to last, and whoever reads it whether to keep it or free it."
            "Say in a comment who owns it and how long it has to last, such as until the next call, or as long as the ${NAME}."
            "${HOLD}, if it belongs to the ${NAME}."
            "Move it to a private type, if no user has to see it.")
    endforeach()
endmacro()

# ---- Namespaces --------------------------------------------------------------

# Sets IN_C_<path>|<line> for the lines of FILE that are in an extern "C" { ... }, which
# ctags doesn't say anything about.
macro(find_c_lines FILE)
    read_lines("${FILE}")
    if(NOT DEFINED "HAS_C_LINES_${FILE}")
        set("HAS_C_LINES_${FILE}" TRUE)
        set(NUMBER 1)
        set(DEPTH -1)
        set(AT "${FILE}|1")
        while(DEFINED "LINE_${AT}")
            set(TEXT "${LINE_${AT}}")
            if(DEPTH LESS 0 AND "${TEXT}" MATCHES "extern[ \t]*\"C\"[ \t]*({|$)")
                set(DEPTH 0)
            endif()
            if(NOT DEPTH LESS 0)
                set("IN_C_${AT}" TRUE)
                string(REGEX MATCHALL "[{}]" BRACES "${TEXT}")
                foreach(BRACE IN LISTS BRACES)
                    if("${BRACE}" STREQUAL "{")
                        math(EXPR DEPTH "${DEPTH} + 1")
                    else()
                        math(EXPR DEPTH "${DEPTH} - 1")
                    endif()
                endforeach()
                if(BRACES AND DEPTH LESS 1)
                    set(DEPTH -1)
                endif()
            endif()
            math(EXPR NUMBER "${NUMBER} + 1")
            set(AT "${FILE}|${NUMBER}")
        endwhile()
    endif()
endmacro()

# Sets SPACE_PATTERN_<subsystem> to a regular expression for the namespaces that it may
# use, and SPACE_SHOWN_<subsystem> to what they are called.
macro(find_space_patterns)
    foreach(SUBSYSTEM IN LISTS SUBSYSTEMS)
        if("${OWN_NAMESPACE_${SUBSYSTEM}_LEVEL}" MATCHES "^(OFF)?$")
            continue()
        endif()
        # A name in the code can't have a - in it.
        string(REPLACE "-" "_" OWN_NAME "${SUBSYSTEM}")
        string(REPLACE "-" "_" LIBRARY_NAME "${LIBRARY_${SUBSYSTEM}}")
        set(PATTERNS "${OWN_NAMESPACE_${SUBSYSTEM}_LIMIT}")
        if("${LIBRARY_NAME}" STREQUAL "")
            string(REPLACE "{library}::" "" PATTERNS "${PATTERNS}")
        endif()
        _arch_name_pattern(PATTERN IGNORED "${OWN_NAME}" "${LIBRARY_NAME}" ${PATTERNS})
        string(REGEX REPLACE "[$]$" "(::.*)?$" PATTERN "${PATTERN}")
        set("SPACE_PATTERN_${SUBSYSTEM}" "${PATTERN}")
        string(REPLACE "{subsystem}" "${OWN_NAME}" PATTERNS "${PATTERNS}")
        string(REPLACE "{library}" "${LIBRARY_NAME}" PATTERNS "${PATTERNS}")
        list(JOIN PATTERNS " or " "SPACE_SHOWN_${SUBSYSTEM}")
    endforeach()
endmacro()

# Sets IS_OWN to whether SPACE is a namespace that SUBSYSTEM may use. What a header says
# in another namespace can leave out the names of the ones around it, which IN_SPACE is.
macro(is_own_space SPACE IN_SPACE)
    set(IS_OWN FALSE)
    set(AROUND "${IN_SPACE}")
    set(FULL "${SPACE}")
    while(NOT "${AROUND}" STREQUAL "")
        if(DEFINED "IS_SPACE_${AROUND}::${SPACE}")
            set(FULL "${AROUND}::${SPACE}")
            break()
        elseif(NOT "${AROUND}" MATCHES "::")
            break()
        endif()
        string(REGEX REPLACE "::[^:]*$" "" AROUND "${AROUND}")
    endwhile()
    if("${FULL}" MATCHES "${SPACE_PATTERN_${SUBSYSTEM}}")
        set(IS_OWN TRUE)
    endif()
endmacro()

# Adds what FILES of SUBSYSTEM declare in the wrong namespace to OUTSIDE_<namespace>, and
# those to OUTSIDE. USING are the ones that a header brings in, as <namespace>|<place>.
macro(find_outside SUBSYSTEM)
    set(OUTSIDE)
    set(USING)
    set(CXX_FILES ${ARGN})
    list(FILTER CXX_FILES EXCLUDE REGEX "[.]c$")
    if(C_HEADERS_${SUBSYSTEM})
        list(FILTER CXX_FILES EXCLUDE REGEX "[.]h$")
    endif()
    set(TAGS "")
    if(CXX_FILES)
        execute_process(
            COMMAND "${CTAGS}" --options=NONE -o - --sort=no --output-format=xref
                    --languages=C++ --map-C++=+.h --kinds-C++=cgstufpvxUn --fields=+aSt
                    "--fields-C++=+{properties}"
                    "--_xformat=%K|%{access}|%n|%{C++.properties}|%{typeref}|%s|%N|%F"
                    ${CXX_FILES}
            OUTPUT_VARIABLE TAGS
            ERROR_QUIET)
    endif()
    string(REGEX REPLACE "[][;]" " " TAGS "${TAGS}")
    string(REGEX MATCHALL "[^\n]+" TAGS "${TAGS}")
    foreach(TAG IN LISTS TAGS)
        if(NOT "${TAG}" MATCHES
           "^([a-z]+)[|]([a-z-]*)[|]([0-9]+)[|]([^|]*)[|](.*)[|]([^|]*)[|]([^|]*)[|]([^|]+)$")
            continue()
        endif()
        set(KIND "${CMAKE_MATCH_1}")
        set(ACCESS "${CMAKE_MATCH_2}")
        set(LINE "${CMAKE_MATCH_3}")
        set(PROPERTIES ",${CMAKE_MATCH_4},")
        set(REFERS_TO "${CMAKE_MATCH_5}")
        set(SCOPE "${CMAKE_MATCH_6}")
        set(ITEM "${CMAKE_MATCH_7}")
        set(FILE "${CMAKE_MATCH_8}")
        join_scope(QUALIFIED "${SCOPE}" "${ITEM}")
        if("${KIND}" STREQUAL "namespace")
            set("IS_SPACE_${QUALIFIED}" TRUE)
            continue()
        endif()
        set(IS_SOURCE FALSE)
        if("${FILE}" MATCHES "${SOURCE_ENDING}")
            set(IS_SOURCE TRUE)
        endif()
        # What is in a class or a function belongs to that. A namespace without a name
        # can't clash with anything.
        if(NOT ("${SCOPE}" STREQUAL "" OR DEFINED "IS_SPACE_${SCOPE}")
           OR "${SCOPE}::${ITEM}" MATCHES "(^|:)__anon")
            continue()
        endif()
        cmake_path(RELATIVE_PATH FILE BASE_DIRECTORY "${SOURCE_DIR}" OUTPUT_VARIABLE PLACE)
        string(APPEND PLACE ":${LINE}")
        if("${KIND}" STREQUAL "using")
            is_own_space("${ITEM}" "${SCOPE}")
            # Those of the standard library only have literals such as 10ms.
            if(NOT IS_SOURCE AND NOT IS_OWN AND NOT "${ITEM}" MATCHES "literals(::|$)")
                list(APPEND USING "${ITEM}|${PLACE}")
            endif()
            continue()
        elseif("${SCOPE}" MATCHES "${SPACE_PATTERN_${SUBSYSTEM}}"
               OR "${QUALIFIED}" STREQUAL "main"
               OR (IS_SOURCE AND "${PROPERTIES}" MATCHES ",static,")
               OR (IS_SOURCE AND "${KIND}" STREQUAL "variable"
                   AND "${PROPERTIES}${REFERS_TO}" MATCHES ",constexpr,|:const "))
            continue()
        endif()
        find_c_lines("${FILE}")
        set(AT "${FILE}|${LINE}")
        _arch_escape(ESCAPED "${ITEM}")
        # One with its scope in front has been declared in there before, and so has the
        # template of a specialisation.
        if(IN_C_${AT} OR "${LINE_${AT}}" MATCHES "extern[ \t]*\"C\""
           OR "${LINE_${AT}}" MATCHES "::[ \t]*${ESCAPED}([^A-Za-z0-9_]|$)"
           OR "${LINE_${AT}}" MATCHES "(^|[^A-Za-z0-9_])${ESCAPED}[ \t]*<")
            continue()
        endif()
        set(SPACE "::${SCOPE}")
        if(NOT SPACE IN_LIST OUTSIDE)
            list(APPEND OUTSIDE "${SPACE}")
            set("OUTSIDE_${SPACE}" "")
            set("OUTSIDE_AT_${SPACE}" "${PLACE}")
        endif()
        if(NOT ITEM IN_LIST "OUTSIDE_${SPACE}")
            list(APPEND "OUTSIDE_${SPACE}" "${ITEM}")
        endif()
    endforeach()
endmacro()

# Reports the C++ of SUBSYSTEM, whose files are after it, that isn't in its own namespace.
macro(check_namespaces SUBSYSTEM)
    find_outside(${SUBSYSTEM} ${ARGN})
    set(EXPECTED "${SPACE_SHOWN_${SUBSYSTEM}}")
    foreach(SPACE IN LISTS OUTSIDE)
        set(NAMES "${OUTSIDE_${SPACE}}")
        list(LENGTH NAMES COUNT)
        if(COUNT GREATER 4)
            list(SUBLIST NAMES 0 3 NAMES)
            math(EXPR MORE "${COUNT} - 3")
            list(APPEND NAMES "${MORE} more")
        endif()
        list(JOIN NAMES ", " NAMES)
        string(REGEX REPLACE ", ([^,]*)$" " and \\1" NAMES "${NAMES}")
        set(VERB "are")
        if(COUNT EQUAL 1)
            set(VERB "is")
        endif()
        string(REGEX REPLACE "^::" "" SPACE_NAME "${SPACE}")
        set(OTHER "")
        foreach(CANDIDATE IN LISTS SUBSYSTEMS)
            if(NOT "${CANDIDATE}" STREQUAL "${SUBSYSTEM}" AND NOT "${SPACE_NAME}" STREQUAL ""
               AND DEFINED "SPACE_PATTERN_${CANDIDATE}"
               AND "${SPACE_NAME}" MATCHES "${SPACE_PATTERN_${CANDIDATE}}")
                set(OTHER "${CANDIDATE}")
            endif()
        endforeach()
        # With the number, accepting it doesn't cover what is added later.
        set(SUBJECT "${SUBSYSTEM}:${SPACE_NAME}")
        set(WHERE "in the namespace ${SPACE_NAME}")
        set(WHY "whoever reads a name can't tell that it comes from ${SUBSYSTEM}, and it can clash with another.")
        set(ADVICE)
        if("${SPACE_NAME}" STREQUAL "")
            set(SUBJECT "${SUBSYSTEM}:global")
            set(WHERE "in no namespace")
        elseif(NOT "${OTHER}" STREQUAL "")
            string(APPEND WHERE ", which is that of ${OTHER}")
            set(WHY "code in there can use all of ${OTHER} without naming it, so nobody sees which of the two depends on the other.")
            set(ADVICE "Move it to ${OTHER}, if that is where it belongs.")
        endif()
        add_record(OWN_NAMESPACE_${SUBSYSTEM} OWN_NAMESPACE "${SUBJECT}" ${COUNT}
            "${OUTSIDE_AT_${SPACE}}"
            "${NAMES} of ${SUBSYSTEM} ${VERB} ${WHERE}, and not in ${EXPECTED}"
            "${WHY}"
            "Put it in ${EXPECTED}, or in a namespace inside that."
            ${ADVICE}
            "Put it in a namespace without a name, if only one source file needs it."
            "Give ${SUBSYSTEM} a pattern of its own with BECAUSE, if something else says what it has to be called.")
    endforeach()
    foreach(ENTRY IN LISTS USING)
        string(REGEX MATCH "^([^|]*)[|](.*)$" IGNORED "${ENTRY}")
        set(SPACE "${CMAKE_MATCH_1}")
        set(PLACE "${CMAKE_MATCH_2}")
        add_record(OWN_NAMESPACE_${SUBSYSTEM} OWN_NAMESPACE ${SUBSYSTEM} "using ${SPACE}" "${PLACE}"
            "a header of ${SUBSYSTEM} has using namespace ${SPACE}"
            "everyone who includes it gets all of those names as well, without seeing where they come from."
            "Write ${SPACE}:: in front of the names that the header needs."
            "Move it to the source files, or into the functions that need it.")
    endforeach()
endmacro()

# ---- Interfaces --------------------------------------------------------------

# Reports the interfaces that only one class in the whole project implements. A fake in
# a test counts as well.
macro(check_interfaces)
    set(INTERFACES)
    foreach(TYPE IN LISTS TYPES)
        string(REGEX REPLACE "[|].*$" "" FILE "${TYPE}")
        classify(OWNER KIND "${FILE}")
        _arch_policy_in(INTERFACE_POLICY "SINGLE_IMPLEMENTATION_${OWNER}" SINGLE_IMPLEMENTATION
            "${FILE}")
        if("${IS_PURE_${TYPE}}" AND OWNER IN_LIST OWNERS
           AND NOT "${${INTERFACE_POLICY}_LEVEL}" MATCHES "^(OFF)?$")
            list(APPEND INTERFACES "${TYPE}")
            set("OWNER_OF_TYPE_${TYPE}" "${OWNER}")
        endif()
    endforeach()
    if(INTERFACES)
        _arch_git(PATHS -c core.quotePath=off ls-files --cached --others --exclude-standard
            -- *.cc *.cpp *.cxx *.h *.hh *.hpp *.hxx)
        string(REPLACE "\n" ";" PATHS "${PATHS}")
        execute_process(
            COMMAND "${CTAGS}" --options=NONE -o - --sort=no --output-format=xref --languages=C++
                    --map-C++=+.h --kinds-C++=cs --fields=+i "--_xformat=%{inherits}|%N" ${PATHS}
            WORKING_DIRECTORY "${SOURCE_DIR}"
            OUTPUT_VARIABLE TAGS
            ERROR_QUIET)
        string(REGEX REPLACE "[][;]" " " TAGS "${TAGS}")
        string(REGEX MATCHALL "[^\n]+" TAGS "${TAGS}")
        foreach(TAG IN LISTS TAGS)
            if("${TAG}" MATCHES "^([^-].*)[|]([^|]+)$")
                set(NAME "${CMAKE_MATCH_2}")
                read_bases(BASES "${CMAKE_MATCH_1}")
                foreach(BASE IN LISTS BASES)
                    list(APPEND "IMPLEMENTATIONS_${BASE}" "${NAME}")
                endforeach()
            endif()
        endforeach()
    endif()
    foreach(TYPE IN LISTS INTERFACES)
        set(NAME "${NAME_${TYPE}}")
        string(REGEX REPLACE "^.*::" "" SHORT "${NAME}")
        list(REMOVE_DUPLICATES "IMPLEMENTATIONS_${SHORT}")
        list(LENGTH "IMPLEMENTATIONS_${SHORT}" COUNT)
        if(COUNT EQUAL 1)
            set(OWNER "${OWNER_OF_TYPE_${TYPE}}")
            set(PLACE "${PLACE_OF_${TYPE}}")
            cmake_path(RELATIVE_PATH PLACE BASE_DIRECTORY "${SOURCE_DIR}")
            string(REGEX REPLACE "[|].*$" "" FILE "${TYPE}")
            find_policy(SINGLE_IMPLEMENTATION ${OWNER} "${FILE}" CLASS "${NAME}" "")
            add_record(LIMITED SINGLE_IMPLEMENTATION "${OWNER}:${NAME}" "" "${PLACE}"
                "only ${IMPLEMENTATIONS_${SHORT}} implements ${NAME}"
                "it is one more thing to follow, for a choice that nobody makes."
                "Use ${IMPLEMENTATIONS_${SHORT}} itself, until there is a second one."
                "Write the test that needs a fake, if that is what it is for."
                "Keep it, if it is there so that ${OWNER} doesn't depend on ${IMPLEMENTATIONS_${SHORT}}.")
        endif()
    endforeach()
endmacro()

# ---- Putting it together -----------------------------------------------------

macro(functions)
    include("${SETTINGS}")
    include("${DIR}/headers.cmake")
    set(FOUND "")
    foreach(LIST FAILED FUNCTIONS OPENED FIELDS WRITES VISIBLE CALLS TAKEN SWAPPABLE IGNORABLE
            THROWN OWNED TYPES FLAGS PUBLIC_FUNCTIONS POINTERS)
        set(${LIST})
    endforeach()
    file(GLOB_RECURSE RESULTS "${FUNCTIONS_DIR}/*.cmake")
    list(SORT RESULTS)
    foreach(RESULT IN LISTS RESULTS)
        include("${RESULT}")
    endforeach()
    # Several files can have the same header.
    foreach(LIST FUNCTIONS OPENED FIELDS CALLS TAKEN SWAPPABLE IGNORABLE THROWN OWNED)
        list(REMOVE_DUPLICATES ${LIST})
    endforeach()
    foreach(NUMBER RANGE 1 ${NARROW_COUNT})
        if(NARROW_COUNT GREATER 0)
            list(APPEND NARROW_FOR_${NARROW_${NUMBER}_RULE} ${NUMBER})
        endif()
    endforeach()

    if(NOT "${CTAGS_VERSION}" STREQUAL "")
        # Headers that no subsystem lists are private to the one that they are next to.
        foreach(FILE IN LISTS OPENED)
            classify(OWNER KIND "${FILE}")
            list(APPEND FILES_OF_${OWNER} "${FILE}")
        endforeach()
        find_space_patterns()
        set(HAS_POINTER_RULE FALSE)
        if(DEFINED NARROW_FOR_UNDOCUMENTED_POINTER OR DEFINED PATHS_FOR_UNDOCUMENTED_POINTER)
            set(HAS_POINTER_RULE TRUE)
        endif()
        foreach(SUBSYSTEM IN LISTS OWNERS)
            if(NOT "${UNDOCUMENTED_POINTER_${SUBSYSTEM}_LEVEL}" MATCHES "^(OFF)?$")
                set(HAS_POINTER_RULE TRUE)
            endif()
        endforeach()
        foreach(SUBSYSTEM IN LISTS OWNERS)
            set(IS_OUTSIDE FALSE)
            if(SUBSYSTEM IN_LIST OUTSIDE)
                set(IS_OUTSIDE TRUE)
            endif()
            set(FILES ${FILES_${SUBSYSTEM}} ${FILES_OF_${SUBSYSTEM}})
            list(REMOVE_DUPLICATES FILES)
            set(EXISTING)
            foreach(FILE IN LISTS FILES)
                if(EXISTS "${FILE}")
                    list(APPEND EXISTING "${FILE}")
                endif()
            endforeach()
            if(EXISTING)
                read_types(${SUBSYSTEM} ${EXISTING})
                if(DEFINED "SPACE_PATTERN_${SUBSYSTEM}")
                    check_namespaces(${SUBSYSTEM} ${EXISTING})
                endif()
            endif()
        endforeach()
        foreach(TYPE IN LISTS TYPES)
            string(REGEX REPLACE "^.*(::|[|])" "" SHORT "${TYPE}")
            list(APPEND "BASES_BY_NAME_${SHORT}" ${BASES_OF_${TYPE}})
        endforeach()
    endif()

    if(FAILED)
        # These could have calls that nobody sees.
        set(VISIBLE)
        set(CALLS)
    endif()
    find_callers()
    find_few_callers()

    foreach(SUBSYSTEM IN LISTS OWNERS)
        set(HIGHEST_LINES_${SUBSYSTEM} 0)
        set(HIGHEST_COMPLEXITY_${SUBSYSTEM} 0)
    endforeach()
    foreach(FUNCTION IN LISTS FUNCTIONS)
        check_function()
    endforeach()
    foreach(TYPE IN LISTS TYPES)
        check_type()
    endforeach()
    check_flags()
    check_swappable()
    check_results()
    check_returned_errors()
    check_thrown()
    check_owned()
    check_pointers()
    check_fields()
    check_interfaces()

    if(FAILED)
        list(LENGTH FAILED COUNT)
        list(GET FAILED 0 FIRST)
        string(REGEX MATCH "^([^|]*)[|](.*)$" IGNORED "${FIRST}")
        set(FILE "${CMAKE_MATCH_1}")
        set(ERROR "${CMAKE_MATCH_2}")
        cmake_path(RELATIVE_PATH FILE BASE_DIRECTORY "${SOURCE_DIR}")
        _arch_record_unchecked(NEW clang "${FILE}:1"
            "the functions in this and other files can't all be checked (${COUNT} in all), as clang can't compile them: ${ERROR}"
            "Set ARCHITECTURE_CLANG_ARGS to what clang needs to compile the project."
            "${ACCEPTED_NAME}")
        string(APPEND FOUND "${NEW}")
    elseif(NOT "${CTAGS_VERSION}" STREQUAL "" AND NOT "${CLANG_TIDY_VERSION}" STREQUAL "")
        find_unused_policies()
    endif()

    # For the history.
    set(CODE "")
    if(NOT "${CLANG_TIDY_VERSION}" STREQUAL "")
        foreach(SUBSYSTEM IN LISTS SUBSYSTEMS)
            string(APPEND CODE
                "set(LONGEST_${SUBSYSTEM} ${HIGHEST_LINES_${SUBSYSTEM}})\n"
                "set(COMPLEXITY_${SUBSYSTEM} ${HIGHEST_COMPLEXITY_${SUBSYSTEM}})\n")
        endforeach()
    endif()
    file(WRITE "${DIR}/functions.cmake" "${CODE}")
    finish_check("${DIR}/findings/functions.txt")
endmacro()

if("${CMAKE_SCRIPT_MODE_FILE}" STREQUAL "${CMAKE_CURRENT_LIST_FILE}")
    if("${CHECK}" STREQUAL "measure")
        measure()
    elseif("${CHECK}" STREQUAL "functions")
        functions()
    endif()
endif()
