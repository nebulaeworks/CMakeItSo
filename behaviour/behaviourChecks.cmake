# The map of the tools' checks: which behaviour rule each one belongs to, or that it is
# about architecture or style. Tool names appear nowhere else.
#
#   behaviour_normalise_check(<out> <tool> <name>)
#   behaviour_find_rule(<out> <check> [<message>])
#
# A check has one name, whichever tool reports it, and behaviour_normalise_check() gives
# it. behaviour_find_rule() takes that name, and what the finding says if it is known.
# It returns a behaviour rule, STYLE, or ARCHITECTURE and the rule of arch_policy().
#
# To add a check, put its name in the list of the rule that it belongs to. Where that
# isn't clear cut, ask whether the program can do something wrong when it runs because of
# it. Keep each list sorted. An entry can be:
#
#   name          one check
#   start*        all that start like this. An exact name wins over such a pattern, and a
#                 longer pattern over a shorter one
#   name|regex    a check whose message matches, for one that reports more than one kind
#                 of defect. These are tried first
#
# A check that no list has counts as SUSPICIOUS_CODE, or as MEMORY_ERROR if it is one of
# GCC's -Wanalyzer- ones. test/check_behaviour_checks.cmake lists those of the installed
# tools.
cmake_policy(VERSION 3.24)

set(_BEHAVIOUR_CHECKS_MEMORY_ERROR
    -Waggressive-loop-optimizations -Wanalyzer-allocation-size
    -Wanalyzer-deref-before-check -Wanalyzer-double-fclose -Wanalyzer-double-free
    -Wanalyzer-fd-double-close -Wanalyzer-fd-use-after-close
    -Wanalyzer-free-of-non-heap -Wanalyzer-jump-through-null
    -Wanalyzer-mismatching-deallocation -Wanalyzer-null-argument
    -Wanalyzer-null-dereference -Wanalyzer-out-of-bounds
    -Wanalyzer-overlapping-buffers -Wanalyzer-possible-null-argument
    -Wanalyzer-possible-null-dereference -Wanalyzer-putenv-of-auto-var
    -Wanalyzer-stale-setjmp-buffer -Wanalyzer-tainted-allocation-size
    -Wanalyzer-tainted-array-index -Wanalyzer-tainted-offset -Wanalyzer-tainted-size
    -Wanalyzer-undefined-behavior-ptrdiff -Wanalyzer-undefined-behavior-strtok
    -Wanalyzer-use-after-free -Wanalyzer-use-of-pointer-in-stale-stack-frame
    -Wanalyzer-va-arg-type-mismatch -Wanalyzer-va-list-exhausted
    -Wanalyzer-va-list-use-after-va-end -Wanalyzer-write-to-const
    -Wanalyzer-write-to-string-literal
    -Warray-bounds -Wdangling* -Wfree-nonheap-object -Wnonnull -Wreturn-local-addr
    -Wreturn-stack-address -Wstringop-* -Wuse-after-free
    bugprone-capturing-this-in-member-variable bugprone-dangling-handle
    bugprone-default-operator-new-on-overaligned-type
    bugprone-misplaced-operator-in-strlen-in-alloc
    bugprone-misplaced-pointer-arithmetic-in-alloc bugprone-no-escape
    bugprone-not-null-terminated-result
    bugprone-pointer-arithmetic-on-polymorphic-object
    bugprone-raw-memory-call-on-non-trivial-type
    bugprone-return-const-ref-from-parameter bugprone-shared-ptr-array-mismatch
    bugprone-stringview-nullptr bugprone-suspicious-stringview-data-usage
    bugprone-unchecked-optional-access bugprone-undefined-memory-manipulation
    bugprone-unhandled-self-assignment bugprone-unique-ptr-array-mismatch
    bugprone-use-after-move
    cert-ctr56-cpp cert-mem57-cpp cert-oop54-cpp cert-oop57-cpp
    clang-analyzer-core.CallAndMessage clang-analyzer-core.NonNullParamChecker
    clang-analyzer-core.NullDereference clang-analyzer-core.NullPointerArithm
    clang-analyzer-core.StackAddressEscape clang-analyzer-core.VLASize
    clang-analyzer-cplusplus.* clang-analyzer-nullability.*
    clang-analyzer-optin.taint.TaintedAlloc clang-analyzer-security.ArrayBound
    clang-analyzer-security.PutenvStackArray clang-analyzer-security.VAList
    clang-analyzer-security.cert.env.InvalidPtr clang-analyzer-unix.*
    cppcheck-StlMissingComparison cppcheck-accessForwarded cppcheck-accessMoved
    cppcheck-algorithmOutOfBounds cppcheck-argumentSize cppcheck-arrayIndexOutOfBounds*
    cppcheck-arrayIndexThenCheck cppcheck-autoVariables
    cppcheck-autovarInvalidDeallocation cppcheck-bufferAccessOutOfBounds
    cppcheck-containerOutOfBounds cppcheck-containerOutOfBoundsIndexExpression
    cppcheck-copyCtorPointerCopying cppcheck-dangling* cppcheck-dealloc*
    cppcheck-derefInvalidIterator cppcheck-doubleFree cppcheck-eraseDereference
    cppcheck-eraseIteratorOutOfBounds* cppcheck-exceptDeallocThrow
    cppcheck-invalidContainer* cppcheck-invalidFree cppcheck-invalidIterator1
    cppcheck-invalidLifetime cppcheck-invalidScanfFormatWidth cppcheck-invalidscanf
    cppcheck-iterators1 cppcheck-iterators3 cppcheck-memsetClass
    cppcheck-memsetClassReference cppcheck-mismatchAllocDealloc
    cppcheck-mismatchingContainer* cppcheck-negativeArraySize
    cppcheck-negativeContainerIndex cppcheck-negativeIndex
    cppcheck-negativeMemoryAllocationSize cppcheck-nullPointer* cppcheck-objectIndex
    cppcheck-operatorEqToSelf cppcheck-overlappingWrite* cppcheck-pointerOutOfBounds*
    cppcheck-pureVirtualCall cppcheck-returnDanglingLifetime cppcheck-returnReference
    cppcheck-returnTempReference cppcheck-signedCharArrayIndex
    cppcheck-sprintfOverlappingData cppcheck-stlOutOfBounds cppcheck-stlcstr
    cppcheck-stlcstrthrow cppcheck-stringLiteralWrite cppcheck-terminateStrncpy
    cppcheck-thisUseAfterFree cppcheck-unsafeClassRefMember cppcheck-useClosedFile
    cppcheck-virtualDestructor)

set(_BEHAVIOUR_CHECKS_UNINITIALISED
    -Wanalyzer-exposure-through-uninit-copy -Wanalyzer-use-of-uninitialized-value
    -Wmaybe-uninitialized -Wsometimes-uninitialized -Wuninitialized
    clang-analyzer-core.CallAndMessage|uninitialized
    clang-analyzer-core.UndefinedBinaryOperatorResult
    clang-analyzer-core.uninitialized.*
    clang-analyzer-optin.cplusplus.UninitializedObject
    clang-analyzer-unix.cstring.UninitializedRead
    cppcheck-incompleteArrayFill cppcheck-legacyUninitvar cppcheck-mallocOnClass*
    cppcheck-missingMemberCopy cppcheck-noConstructor cppcheck-selfInitialization
    cppcheck-unassignedVariable cppcheck-uninit* cppcheck-va_list_usedBeforeStarted
    misc-static-initialization-cycle)

set(_BEHAVIOUR_CHECKS_LEAK
    -Wanalyzer-fd-leak -Wanalyzer-file-leak -Wanalyzer-malloc-leak
    -Wanalyzer-va-list-leak
    bugprone-multiple-new-in-one-expression bugprone-suspicious-realloc-usage
    clang-analyzer-cplusplus.NewDeleteLeaks clang-analyzer-security.VAList|leak
    clang-analyzer-unix.Malloc|leak clang-analyzer-unix.Stream|leak
    cppcheck-leak* cppcheck-memleak* cppcheck-noDestructor
    cppcheck-publicAllocationError cppcheck-resourceLeak cppcheck-unsafeClassCanLeak
    cppcheck-va_end_missing)

set(_BEHAVIOUR_CHECKS_BAD_ARITHMETIC
    -Wanalyzer-imprecise-fp-arithmetic -Wanalyzer-shift-*
    -Wanalyzer-tainted-divisor -Wdiv-by-zero -Wdivision-by-zero -Winteger-overflow
    -Woverflow -Wshift-*
    bugprone-float-loop-counter bugprone-integer-division
    bugprone-too-small-loop-variable
    cert-flp30-c
    clang-analyzer-core.BitwiseShift clang-analyzer-core.DivideZero
    clang-analyzer-optin.taint.TaintedDiv clang-analyzer-security.FloatLoopCounter
    cppcheck-floatConversionOverflow cppcheck-integerOverflow
    cppcheck-invalidTestForOverflow cppcheck-nanInArithmeticExpression cppcheck-shift*
    cppcheck-unpreciseMathCall cppcheck-wrongmathcall cppcheck-zerodiv*)

set(_BEHAVIOUR_CHECKS_LOSSY_CONVERSION
    -Wconversion -Wfloat-conversion -Wimplicit-float-conversion
    -Wimplicit-int-conversion -Wshorten-64-to-32 -Wsign-conversion
    bugprone-fold-init-type bugprone-implicit-widening-of-multiplication-result
    bugprone-incorrect-roundings bugprone-misplaced-widening-cast
    bugprone-narrowing-conversions bugprone-signed-char-misuse
    cert-str34-c
    cppcheck-charBitOp cppcheck-checkCastIntToCharAndBack
    cppcheck-memsetValueOutOfRange cppcheck-signConversion
    cppcheck-suspiciousFloatingPointCast cppcheck-truncLongCast*
    cppcoreguidelines-narrowing-conversions)

set(_BEHAVIOUR_CHECKS_MISSED_CASE
    -Wimplicit-fallthrough -Wreturn-type -Wswitch*
    bugprone-switch-missing-default-case bugprone-unhandled-code-paths
    cppcheck-missingReturn cppcheck-operatorEqMissingReturnStatement)

set(_BEHAVIOUR_CHECKS_IGNORED_FAILURE
    -Wanalyzer-fd-use-without-check -Wunused-result
    bugprone-empty-catch bugprone-exception-escape bugprone-posix-return
    bugprone-throw-keyword-missing bugprone-unchecked-string-to-number-conversion
    bugprone-unhandled-exception-at-new bugprone-unsafe-to-allow-exceptions
    bugprone-unused-return-value
    cert-err33-c cert-err34-c
    clang-analyzer-security.insecureAPI.UncheckedReturn
    cppcheck-exceptThrowInDestructor cppcheck-ignoredReturn* cppcheck-throwInEntryPoint
    cppcheck-throwInNoexceptFunction cppcheck-unhandledExceptionSpecification
    linuxkernel-must-check-errs)

set(_BEHAVIOUR_CHECKS_SUSPICIOUS_CODE
    -Wanalyzer-exposure-through-output-file -Wanalyzer-fd-access-mode-mismatch
    -Wanalyzer-fd-phase-mismatch -Wanalyzer-fd-type-mismatch -Wanalyzer-infinite-loop
    -Wanalyzer-infinite-recursion -Wanalyzer-tainted-assertion
    -Wanalyzer-throw-of-unexpected-type
    -Wanalyzer-unsafe-call-within-signal-handler -Wdangling-else
    bugprone-argument-comment bugprone-assert-side-effect
    bugprone-assignment-in-if-condition bugprone-assignment-in-selection-statement
    bugprone-bad-signal-to-kill-thread bugprone-bitwise-pointer-cast
    bugprone-bool-pointer-implicit-conversion bugprone-branch-clone
    bugprone-casting-through-void bugprone-chained-comparison
    bugprone-compare-pointer-to-member-virtual-function bugprone-copy-constructor-init
    bugprone-copy-constructor-mutates-argument
    bugprone-crtp-constructor-accessibility
    bugprone-derived-method-shadowing-base-method bugprone-dynamic-static-initializers
    bugprone-exception-copy-constructor-throws
    bugprone-forward-declaration-namespace bugprone-forwarding-reference-overload
    bugprone-inaccurate-erase bugprone-inc-dec-in-conditions
    bugprone-incorrect-enable-if bugprone-incorrect-enable-shared-from-this
    bugprone-infinite-loop bugprone-invalid-enum-default-initialization
    bugprone-lambda-function-name bugprone-macro-parentheses
    bugprone-macro-repeated-side-effects bugprone-misleading-setter-of-reference
    bugprone-missing-end-comparison bugprone-move-forwarding-reference
    bugprone-multi-level-implicit-pointer-conversion
    bugprone-multiple-statement-macro bugprone-non-zero-enum-to-bool-conversion
    bugprone-nondeterministic-pointer-iteration-order
    bugprone-optional-value-conversion bugprone-parent-virtual-call
    bugprone-redundant-branch-condition bugprone-signal-handler
    bugprone-sizeof-container bugprone-sizeof-expression
    bugprone-spuriously-wake-up-functions bugprone-standalone-empty
    bugprone-std-exception-baseclass bugprone-std-namespace-modification
    bugprone-string-constructor bugprone-string-integer-assignment
    bugprone-string-literal-with-embedded-nul bugprone-suspicious-enum-usage
    bugprone-suspicious-include bugprone-suspicious-memory-comparison
    bugprone-suspicious-memset-usage bugprone-suspicious-missing-comma
    bugprone-suspicious-semicolon bugprone-suspicious-string-compare
    bugprone-swapped-arguments bugprone-tagged-union-member-count
    bugprone-terminating-continue bugprone-throwing-static-initialization
    bugprone-undelegated-constructor bugprone-unintended-char-ostream-output
    bugprone-unused-local-non-trivial-variable bugprone-unused-raii
    bugprone-virtual-near-miss
    clang-analyzer-core.DynamicTypePropagation
    clang-analyzer-core.NonnilStringConstants clang-analyzer-core.builtin.*
    clang-analyzer-deadcode.DeadStores clang-analyzer-optin.core.EnumCastOutOfRange
    clang-analyzer-optin.core.UnconditionalVAArg
    clang-analyzer-optin.cplusplus.VirtualCall clang-analyzer-optin.mpi.MPI-Checker
    clang-analyzer-optin.taint.GenericTaint
    clang-analyzer-optin.taint.TaintPropagation clang-analyzer-security.PointerSub
    clang-analyzer-security.SetgidSetuidOrder
    clang-analyzer-unix.BlockInCriticalSection clang-analyzer-unix.Chroot
    clang-analyzer-unix.Errno clang-analyzer-unix.Vfork
    cppcheck-IOWithoutPositioning cppcheck-assertWithSideEffect
    cppcheck-assignBoolToFloat cppcheck-assignBoolToPointer cppcheck-assignIfError
    cppcheck-assignmentInAssert cppcheck-assignmentInCondition cppcheck-badBitmaskCheck
    cppcheck-bitwiseOnBoolean cppcheck-catchExceptionByValue
    cppcheck-charLiteralWithCharPtrCompare cppcheck-clarifyCalculation
    cppcheck-clarifyCondition cppcheck-clarifyStatement cppcheck-commaSeparatedReturn
    cppcheck-compareBoolExpressionWithInt cppcheck-comparePointers
    cppcheck-compareValueOutOfTypeRangeError cppcheck-comparisonError
    cppcheck-comparisonFunctionIsAlwaysTrueOrFalse
    cppcheck-comparisonOfBoolWithBoolError
    cppcheck-comparisonOfBoolWithInvalidComparator
    cppcheck-comparisonOfFuncReturningBoolError
    cppcheck-comparisonOfTwoFuncsReturningBoolError cppcheck-constStatement
    cppcheck-copyCtorAndEqOperator cppcheck-coutCerrMisusage
    cppcheck-ctuOneDefinitionRuleViolation cppcheck-dangerousTypeCast
    cppcheck-directiveAsMacroParameter cppcheck-divideSizeof
    cppcheck-duplInheritedMember cppcheck-duplicateAssignExpression
    cppcheck-duplicateBranch cppcheck-duplicateBreak cppcheck-duplicateCondition
    cppcheck-duplicateConditionalAssign cppcheck-duplicateExpression
    cppcheck-duplicateExpressionTernary cppcheck-duplicateValueTernary
    cppcheck-exceptRethrowCopy cppcheck-fcloseInLoopCondition
    cppcheck-funcArgOrderDifferent cppcheck-globalLockGuard
    cppcheck-identicalConditionAfterEarlyExit cppcheck-identicalInnerCondition
    cppcheck-includeNestedTooDeeply cppcheck-incompatibleFileOpen
    cppcheck-incorrectCharBooleanError cppcheck-incorrectLogicOperator
    cppcheck-incorrectStringBooleanError cppcheck-incorrectStringCompare
    cppcheck-incrementboolean cppcheck-initializerList cppcheck-invalidFunctionArg
    cppcheck-invalidFunctionArgBool cppcheck-invalidFunctionArgStr
    cppcheck-invalidLengthModifierError cppcheck-invalidPrintfArgType_float
    cppcheck-invalidPrintfArgType_n cppcheck-invalidPrintfArgType_p
    cppcheck-invalidPrintfArgType_s cppcheck-invalidPrintfArgType_sint
    cppcheck-invalidPrintfArgType_uint cppcheck-invalidScanfArgType_float
    cppcheck-invalidScanfArgType_int cppcheck-invalidScanfArgType_s
    cppcheck-invalidScanfFormatWidth_smaller cppcheck-invalidSuppression
    cppcheck-knownArgument cppcheck-knownArgumentHiddenVariableExpression
    cppcheck-knownConditionTrueFalse cppcheck-knownEmptyContainer
    cppcheck-knownPointerToBool cppcheck-literalWithCharPtrCompare cppcheck-localMutex
    cppcheck-memsetZeroBytes cppcheck-mismatchingBitAnd cppcheck-missingFile
    cppcheck-missingIncludeExplicit cppcheck-moduloAlwaysTrueFalse cppcheck-moduloofone
    cppcheck-multiCondition cppcheck-multiplySizeof cppcheck-noCopyConstructor
    cppcheck-noOperatorEq cppcheck-operatorEqRetRefThis
    cppcheck-operatorEqShouldBeLeftUnimplemented cppcheck-operatorEqVarError
    cppcheck-oppositeExpression cppcheck-oppositeInnerCondition
    cppcheck-overlappingInnerCondition
    cppcheck-overlappingStrcmp cppcheck-pointerAdditionResultNotNull
    cppcheck-pointerArithBool cppcheck-pointerLessThanZero cppcheck-pointerPositive
    cppcheck-pointerSize cppcheck-preprocessorErrorDirective
    cppcheck-raceAfterInterlockedDecrement cppcheck-readWriteOnlyFile
    cppcheck-redundantAssignInSwitch cppcheck-redundantAssignment
    cppcheck-redundantBitwiseOperationInSwitch cppcheck-redundantCondition
    cppcheck-rethrowNoCurrentException cppcheck-returnNonBoolInBooleanFunction
    cppcheck-sameIteratorExpression cppcheck-seekOnAppendedFile cppcheck-selfAssignment
    cppcheck-shadowArgument cppcheck-shadowFunction cppcheck-shadowMember
    cppcheck-shadowVariable cppcheck-sizeofCalculation cppcheck-sizeofDivisionMemfunc
    cppcheck-sizeofFunctionCall cppcheck-sizeofsizeof
    cppcheck-sizeofwithnumericparameter cppcheck-sizeofwithsilentarraypointer
    cppcheck-staticStringCompare cppcheck-stlBoundaries cppcheck-stlIfFind
    cppcheck-strPlusChar cppcheck-stringCompare cppcheck-subtractPointers
    cppcheck-suspiciousCase cppcheck-suspiciousSemicolon cppcheck-syntaxError
    cppcheck-thisSubtraction cppcheck-unhandledChar cppcheck-unknownEvaluationOrder
    cppcheck-unreachableCode cppcheck-unreachableSwitchCase cppcheck-unreadVariable
    cppcheck-unsignedLessThanZero cppcheck-unsignedPositive cppcheck-unusedLabel
    cppcheck-unusedLabelConfiguration cppcheck-unusedLabelSwitch
    cppcheck-unusedLabelSwitchConfiguration cppcheck-unusedScopedObject
    cppcheck-unusedVariable cppcheck-uselessAssignmentArg
    cppcheck-uselessAssignmentPtrArg cppcheck-uselessCallsCompare
    cppcheck-uselessCallsEmpty cppcheck-uselessCallsRemove
    cppcheck-va_start_referencePassed cppcheck-va_start_subsequentCalls
    cppcheck-va_start_wrongParameter cppcheck-virtualCallInConstructor
    cppcheck-writeReadOnlyFile cppcheck-wrongPrintfScanfArgNum
    cppcheck-wrongPrintfScanfParameterPositionError cppcheck-wrongfeofUsage
    cppcoreguidelines-slicing
    misc-anonymous-namespace-in-header misc-confusable-identifiers
    misc-coroutine-hostile-raii misc-definitions-in-headers
    misc-misleading-bidirectional misc-misleading-identifier misc-misplaced-const
    misc-new-delete-overloads misc-non-copyable-objects misc-redundant-expression
    misc-throw-by-value-catch-by-reference misc-unconventional-assign-operator
    misc-unused-parameters)

set(_BEHAVIOUR_CHECKS_MISSING_CONST
    cppcheck-const* cppcheck-functionConst misc-const-correctness)

set(_BEHAVIOUR_CHECKS_WASTED_WORK
    cert-oop11-cpp
    clang-analyzer-optin.performance.*
    cppcheck-passedByValue cppcheck-postfixOperator cppcheck-redundantCopy
    cppcheck-redundantCopyLocalConst cppcheck-returnByReference
    cppcheck-returnStdMoveLocal cppcheck-stlFindInsert cppcheck-stlIfStrFind
    cppcheck-stlSize cppcheck-stlcstrAssignment cppcheck-stlcstrConcat
    cppcheck-stlcstrConstructor cppcheck-stlcstrParam cppcheck-stlcstrReturn
    cppcheck-stlcstrStream cppcheck-unusedAllocatedMemory
    cppcheck-useInitializationList cppcheck-uselessCallsConstructor
    cppcheck-uselessCallsSubstr cppcheck-uselessCallsSwap
    performance-*)

set(_BEHAVIOUR_CHECKS_NOT_PORTABLE
    bugprone-reserved-identifier
    cert-dcl37-c cert-dcl51-cpp
    clang-analyzer-optin.core.FixedAddressDereference
    clang-analyzer-optin.portability.*
    cppcheck-AssignmentAddressToInteger cppcheck-AssignmentIntegerToAddress
    cppcheck-CastAddressToIntegerAtReturn cppcheck-CastIntegerToAddressAtReturn
    cppcheck-UnionZeroInit cppcheck-arithOperationsOnVoidPointer
    cppcheck-fflushOnInputStream cppcheck-intToPointerCast
    cppcheck-invalidConstFunctionType cppcheck-invalidPointerCast
    cppcheck-memsetClassFloat cppcheck-memsetFloat cppcheck-nonStandardCharLiteral
    cppcheck-simplecppPortability* cppcheck-sizeofDereferencedVoidPointer
    cppcheck-sizeofVoid cppcheck-unknownSignCharArrayIndex cppcheck-varFuncNullUB
    portability-*)

set(_BEHAVIOUR_CHECKS_UNSAFE_CALL
    bugprone-command-processor bugprone-random-generator-seed
    bugprone-unsafe-functions
    cert-env33-c cert-msc24-c cert-msc30-c cert-msc32-c cert-msc33-c cert-msc50-cpp
    cert-msc51-cpp
    clang-analyzer-security.MmapWriteExec clang-analyzer-security.insecureAPI.*
    flawfinder-*
    misc-predictable-rand)

set(_BEHAVIOUR_CHECKS_FLOAT_EQUALITY -Wfloat-equal)
set(_BEHAVIOUR_CHECKS_RECURSION misc-no-recursion)
set(_BEHAVIOUR_CHECKS_VARIABLE_ARRAY -Wvla -Wvla-cxx-extension)
set(_BEHAVIOUR_CHECKS_MAX_STACK_BYTES -Wframe-larger-than)

# What neither side reports, unless a project asks for it. The last few clang-tidy ones
# report a lot in good code, and some families are for one platform or library.
set(_BEHAVIOUR_CHECKS_STYLE
    -Wanalyzer-symbol-too-complex -Wanalyzer-too-complex
    abseil-* altera-* android-* boost-*
    bugprone-signed-bitwise
    cert-dcl03-c cert-dcl16-c cert-dcl50-cpp cert-err52-cpp cert-int09-c
    clang-format concurrency-*
    cppcheck-cstyleCast cppcheck-funcArgNamesDifferent cppcheck-functionStatic
    cppcheck-missingOverride cppcheck-noExplicitConstructor cppcheck-redundantContinue
    cppcheck-redundantIfRemove cppcheck-redundantInitialization
    cppcheck-redundantPointerOp cppcheck-unusedFunction cppcheck-unusedPrivateFunction
    cppcheck-unusedStructMember cppcheck-useStandardLibrary cppcheck-useStlAlgorithm
    cppcheck-uselessOverride cppcheck-variableScope
    cppcoreguidelines-*
    darwin-* fuchsia-* google-* hicpp-* linuxkernel-* llvm-* llvmlibc-*
    misc-explicit-constructor misc-include-cleaner misc-multiple-inheritance
    misc-non-private-member-variables-in-classes
    misc-override-with-different-visibility misc-static-assert
    misc-uniqueptr-reset-release misc-unused-alias-decls misc-unused-using-decls
    misc-use-anonymous-namespace
    modernize-* mpi-* objc-* openmp-*
    performance-enum-size
    portability-avoid-pragma-once
    readability-*
    zircon-*)

# Each with the rule of arch_policy() that it is about.
set(_BEHAVIOUR_CHECKS_ARCHITECTURE
    bugprone-easily-swappable-parameters=SWAPPABLE_PARAMETERS
    cppcheck-staticFunction=COULD_BE_PRIVATE
    cppcoreguidelines-avoid-non-const-global-variables=WRITABLE_GLOBAL
    cppcoreguidelines-owning-memory=RAW_OWNERSHIP
    dependency-loop=NO_FILE_LOOPS
    google-readability-function-size=MAX_FUNCTION_LINES
    misc-header-include-cycle=NO_FILE_LOOPS
    misc-use-internal-linkage=COULD_BE_PRIVATE
    readability-function-cognitive-complexity=MAX_FUNCTION_COMPLEXITY
    readability-function-size=MAX_FUNCTION_LINES)

# The warnings of the compilers that the patterns of the lists stand for, as the build has
# to turn them on by name. Those of -Wswitch* that ask for more than a case for each value
# or a default are only turned on by CHECK.
set(_BEHAVIOUR_PATTERN_WARNINGS
    -Wdangling -Wdangling-assignment -Wdangling-field -Wdangling-gsl
    -Wdangling-initializer-list -Wdangling-pointer -Wdangling-reference
    -Wshift-count-negative -Wshift-count-overflow -Wshift-negative-value
    -Wshift-overflow -Wshift-sign-overflow -Wstringop-overflow -Wstringop-overread
    -Wstringop-truncation -Wswitch -Wswitch-bool -Wswitch-outside-range
    -Wswitch-unreachable)

set(_BEHAVIOUR_CHECK_PLACES MEMORY_ERROR UNINITIALISED LEAK BAD_ARITHMETIC
    LOSSY_CONVERSION MISSED_CASE IGNORED_FAILURE SUSPICIOUS_CODE MISSING_CONST
    WASTED_WORK NOT_PORTABLE UNSAFE_CALL FLOAT_EQUALITY RECURSION VARIABLE_ARRAY
    MAX_STACK_BYTES STYLE)

# The entries that are more than a name, each after its place.
set(_BEHAVIOUR_CHECK_PATTERNS)
set(_BEHAVIOUR_CHECK_MESSAGES)
foreach(_BEHAVIOUR_PLACE IN LISTS _BEHAVIOUR_CHECK_PLACES)
    foreach(_BEHAVIOUR_ENTRY IN LISTS _BEHAVIOUR_CHECKS_${_BEHAVIOUR_PLACE})
        if("${_BEHAVIOUR_ENTRY}" MATCHES "[|]")
            list(APPEND _BEHAVIOUR_CHECK_MESSAGES "${_BEHAVIOUR_PLACE}|${_BEHAVIOUR_ENTRY}")
        elseif("${_BEHAVIOUR_ENTRY}" MATCHES "[*]$")
            list(APPEND _BEHAVIOUR_CHECK_PATTERNS "${_BEHAVIOUR_PLACE}|${_BEHAVIOUR_ENTRY}")
        endif()
    endforeach()
endforeach()

# Sets OUT_VAR to the name of the check that TOOL reports as NAME.
function(behaviour_normalise_check OUT_VAR TOOL NAME)
    # -Wx, -Wx=, -Wx=3, -Werror=x, -Werror=x= and clang-diagnostic-x are all -Wx.
    string(REGEX REPLACE "^(clang-diagnostic-|-Werror=)" "-W" NAME "${NAME}")
    string(REGEX REPLACE "^(-W[^=]+)=.*$" "\\1" NAME "${NAME}")
    if("${TOOL}" STREQUAL "cppcheck" AND NOT "${NAME}" MATCHES "^cppcheck-")
        set(NAME "cppcheck-${NAME}")
    endif()
    set(${OUT_VAR} "${NAME}" PARENT_SCOPE)
endfunction()

# Sets OUT_VAR to where the lists put CHECK with MESSAGE, or to nothing if they don't
# have it.
function(_behaviour_find_listed OUT_VAR CHECK MESSAGE)
    foreach(ENTRY IN LISTS _BEHAVIOUR_CHECK_MESSAGES)
        string(REGEX MATCH "^([^|]+)[|]([^|]+)[|](.+)$" IGNORED "${ENTRY}")
        set(PLACE "${CMAKE_MATCH_1}")
        set(NAME "${CMAKE_MATCH_2}")
        set(REGEX "${CMAKE_MATCH_3}")
        if("${NAME}" STREQUAL "${CHECK}" AND "${MESSAGE}" MATCHES "${REGEX}")
            set(${OUT_VAR} "${PLACE}" PARENT_SCOPE)
            return()
        endif()
    endforeach()
    foreach(ENTRY IN LISTS _BEHAVIOUR_CHECKS_ARCHITECTURE)
        string(REGEX MATCH "^([^=]+)=(.+)$" IGNORED "${ENTRY}")
        set(RULE_NAME "${CMAKE_MATCH_2}")
        if("${CMAKE_MATCH_1}" STREQUAL "${CHECK}")
            set(${OUT_VAR} "ARCHITECTURE;${RULE_NAME}" PARENT_SCOPE)
            return()
        endif()
    endforeach()
    foreach(PLACE IN LISTS _BEHAVIOUR_CHECK_PLACES)
        if("${CHECK}" IN_LIST _BEHAVIOUR_CHECKS_${PLACE})
            set(${OUT_VAR} "${PLACE}" PARENT_SCOPE)
            return()
        endif()
    endforeach()

    set(FOUND "")
    set(FOUND_LENGTH -1)
    foreach(ENTRY IN LISTS _BEHAVIOUR_CHECK_PATTERNS)
        string(REGEX MATCH "^([^|]+)[|](.*)[*]$" IGNORED "${ENTRY}")
        set(PLACE "${CMAKE_MATCH_1}")
        set(START "${CMAKE_MATCH_2}")
        string(FIND "${CHECK}" "${START}" AT)
        string(LENGTH "${START}" LENGTH)
        if(AT EQUAL 0 AND LENGTH GREATER FOUND_LENGTH)
            set(FOUND "${PLACE}")
            set(FOUND_LENGTH ${LENGTH})
        endif()
    endforeach()
    set(${OUT_VAR} "${FOUND}" PARENT_SCOPE)
endfunction()

# Sets OUT_VAR to the place of CHECK, a name from behaviour_normalise_check(). The third
# argument is the message of the finding.
function(behaviour_find_rule OUT_VAR CHECK)
    # Without a third argument, ARGV2 would be the caller's.
    set(MESSAGE "")
    if(ARGC GREATER 2)
        set(MESSAGE "${ARGV2}")
    endif()
    _behaviour_find_listed(PLACE "${CHECK}" "${MESSAGE}")
    if("${PLACE}" STREQUAL "")
        set(PLACE SUSPICIOUS_CODE)
        if("${CHECK}" MATCHES "^-Wanalyzer-")
            set(PLACE MEMORY_ERROR)
        endif()
    endif()
    set(${OUT_VAR} "${PLACE}" PARENT_SCOPE)
endfunction()
