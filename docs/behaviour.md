# Behaviour policies

`behaviour.cmake` lets a C or C++ project say what its program may do when it runs, and how
much each kind of defect matters. From that, `check quick`, `check full` and the build know
what to run. Each finding says what is wrong, why it matters and what to do instead, for a
person or an agent that has just changed the code.

A rule names the problem, such as `LEAK`, not the tool that finds it. What several tools say
about one line, for one rule, is one finding.

This page says how to start, and lists the rules. The comments in `behaviour.cmake` and
`staticAnalysis.cmake` have the details of each function.

## Behaviour or architecture

- **Behaviour** is what the program may do when it runs. That is what this page is about.
- **Architecture** is how the code is organised, which can be wrong even if the program runs
  perfectly. That is for [the architecture policies](architecture.md).

Each check belongs to one side, and the other side refuses it. A `CHECK` for one of these
stops configuring, and names the rule of `arch_policy()` to use:

| Check                                                | Rule in `arch_policy()`   |
|------------------------------------------------------|---------------------------|
| `bugprone-easily-swappable-parameters`               | `SWAPPABLE_PARAMETERS`    |
| `cppcheck-staticFunction`                            | `COULD_BE_PRIVATE`        |
| `cppcoreguidelines-avoid-non-const-global-variables` | `WRITABLE_GLOBAL`         |
| `cppcoreguidelines-owning-memory`                    | `RAW_OWNERSHIP`           |
| `dependency-loop`                                    | `NO_FILE_LOOPS`           |
| `google-readability-function-size`                   | `MAX_FUNCTION_LINES`      |
| `misc-header-include-cycle`                          | `NO_FILE_LOOPS`           |
| `misc-use-internal-linkage`                          | `COULD_BE_PRIVATE`        |
| `readability-function-cognitive-complexity`          | `MAX_FUNCTION_COMPLEXITY` |
| `readability-function-size`                          | `MAX_FUNCTION_LINES`      |

Formatting belongs to neither side: both checks run clang-format as they do without
policies. Checks that are only about style are off, and a `CHECK` turns one on.

## Getting started

These examples take CMakeItSo to be in `cmake/`.

1. In `CMakeLists.txt`, include the policies before `add_static_analysis()`:

   ```cmake
   set(CMAKE_EXPORT_COMPILE_COMMANDS ON)
   list(APPEND CMAKE_MODULE_PATH "${CMAKE_CURRENT_SOURCE_DIR}/cmake")
   include(sanitizers)
   add_sanitized_build_type()

   include(behaviour)
   include("${CMAKE_CURRENT_SOURCE_DIR}/behaviour_policies.cmake")

   # ... add_library(), add_executable(), add_test() ...

   include(staticAnalysis)
   add_static_analysis(SOURCE_DIRS include src FULL_SOURCE_DIRS test)

   include(gitHooks)
   add_git_hooks()
   ```

2. In `behaviour_policies.cmake`, start with a preset, then add what only the project can
   know:

   ```cmake
   behaviour_preset(recommended)

   behaviour_policy(GLOBAL UNSAFE_CALL WARN)
   behaviour_policy(PATHS test/* LOSSY_CONVERSION OFF
       BECAUSE "the numbers in tests are small and fixed")
   ```

3. Run `cmake/check quick` between edits, and `cmake/check full` for everything. The hooks
   run the first before a commit, and the second before a push.

The checks need clang-format, clang-tidy and Cppcheck. `UNSAFE_CALL` also runs Flawfinder
on `FLAWFINDER_DIRS`, if `add_static_analysis()` has any.

`behaviour_preset(recommended)` is for any project. `behaviour_preset(embedded)` is the
same, and more for a program that runs on a microcontroller. Without a preset, everything
is off that the project doesn't set. The rules of each preset are listed in
`cmake/behaviour/presets/`.

A preset holds for all of the code, tests too. A test that runs on a computer has stack to
spare, so with `embedded`:

```cmake
behaviour_policy(PATHS test/* MAX_STACK_BYTES OFF BECAUSE "tests run on a computer")
```

Without any behaviour policy, the checks are as they were. Only the policies of the
top-level project count, and `-DBEHAVIOUR_ENFORCE=OFF` turns them off.

### In a project that has a lot to fix at first

Findings at `WARN` can be accepted one at a time, each with its reason. Where there are too
many of one rule for that, have them counted for now, and raise the level once they are
fixed:

```cmake
behaviour_policy(GLOBAL LOSSY_CONVERSION INFO BECAUSE "they are being worked through")
```

## Moving over from `conf/clang-tidy` and `conf/reviewed.txt`

With policies, `conf/clang-tidy` only gives the checks their options:

- **`Checks`** has to go, and configuring stops while it is there. The policies choose the
  checks.
  - A check that it turned on beyond the rules: `behaviour_policy(GLOBAL CHECK <name> WARN)`.
  - One that it turned off: `behaviour_policy(GLOBAL CHECK <name> OFF BECAUSE "...")`. The
    reason is the one that the file's comment gave.
  - One that is about how the code is organised, such as `readability-function-size`: see
    [the table above](#behaviour-or-architecture).
- **`CheckOptions`** and **`HeaderFilterRegex`** stay.

`conf/reviewed.txt` is replaced by `conf/behaviour_accepted.txt`, where each entry names a
rule and gives its reason. Configuring stops while the old file has entries. To move them:

1. Remove them from `conf/reviewed.txt`, and keep them at hand for their reasons.
2. Run `cmake/check full`.
3. For each warning that is right to keep, copy the line that it prints to
   `conf/behaviour_accepted.txt`, and put the reason in place of the `<...>`.

An old entry for a check that is about architecture, such as `misc-use-internal-linkage`,
has no place in the new file. If `check architecture` reports what it was about, accept it
there.

## What the levels mean

- **`FAIL`** can't be accepted. If the compiler finds it, it also stops the build.
- **`WARN`** blocks commits and pushes, until it is fixed or accepted with a reason.
- **`INFO`** is only counted. The report in the build directory has the text.
- **`OFF`** isn't checked.

A tool that fails and code that doesn't compile are always errors.

The two rules with a number can have two of them, with a level each, so that they warn
first. For `MAX_STACK_BYTES` the lower one comes first, and for `MIN_COVERAGE` the higher
one:

```cmake
behaviour_policy(GLOBAL MAX_STACK_BYTES 512 WARN 1024 FAIL)
behaviour_policy(GLOBAL MIN_COVERAGE 80 WARN 60 FAIL)
```

### Steps

A step says when a rule is checked. What is checked at a commit is checked at a push too.

| Without `AT`                                         | From   | Seen in                |
|------------------------------------------------------|--------|------------------------|
| What the compiler finds, for a rule at `FAIL`        | build  | the build, quick, full |
| What the compiler finds, otherwise                   | commit | quick, full            |
| GCC's `-fanalyzer`, clang-tidy, Cppcheck, Flawfinder | commit | quick, full            |
| The Clang analyzer, which is slow                    | push   | full                   |
| `SANITIZED_TESTS`, `MIN_COVERAGE`                    | push   | full                   |

C++ in `FULL_SOURCE_DIRS` is the exception, as compiling C++ tests takes long: only the
build and `check full` compile it. So a commit doesn't wait for what the compiler finds
there, whatever its level and step.

`AT BUILD`, `AT COMMIT` and `AT PUSH` change that:

```cmake
behaviour_policy(GLOBAL LEAK WARN AT PUSH BECAUSE "looking for leaks takes too long")
```

- With `AT`, all of a rule's checks run from that step on. So `LEAK WARN AT COMMIT` runs the
  Clang analyzer in `check quick`.
- `AT BUILD` is only for what the compiler finds. The rule's other checks run from the
  commit on.
- `SANITIZED_TESTS` and `MIN_COVERAGE` only take `AT PUSH`.
- A later step is looser, so it needs `BECAUSE` where it changes what would hold.

### Where a policy holds

The scopes, from wide to narrow, are the preset, `GLOBAL`, `GROUP <name>`,
`SUBSYSTEM <name>` and `PATHS <pattern>`:

```cmake
behaviour_policy(GROUP portable MAX_STACK_BYTES 256 FAIL
    BECAUSE "it has to run on a small device"
    INSTEAD "Have the caller pass in the buffer")
behaviour_policy(SUBSYSTEM wire UNSAFE_CALL WARN)
behaviour_policy(PATHS test/* FLOAT_EQUALITY OFF BECAUSE "they compare with exact values")
```

- `GROUP` and `SUBSYSTEM` are those of `arch_group()` and `add_subsystem()`.
- A pattern is relative to the project, and may end in `*`, which also matches `/`.
- The narrowest scope that has the rule wins. Of two groups, the stricter one does, and of
  two patterns, the longer one.
- A finding goes by the file that it is about. So a header has the levels of its own place,
  not those of the source that includes it. The build goes by the source file.
- A policy that is looser than what would hold without it needs `BECAUSE`. `FINAL` rules out
  anything looser further down.

`CHECK <name>` instead of a rule is about one check of a tool, and takes no number. The name
is the one that a finding shows after "Seen by". In the same scope it wins over the rule
that the check belongs to, but a rule in a narrower scope wins over it. So a project with
`PATHS src/* UNSAFE_CALL WARN` turns one of those checks off there with `PATHS src/*` too,
not with `GLOBAL`:

```cmake
behaviour_policy(GLOBAL CHECK bugprone-macro-parentheses OFF BECAUSE "they are all constants")
```

`BECAUSE` and `INSTEAD` also replace what a finding says about why it matters and what to do.

## Accepting a finding

A finding at `WARN` prints the line that accepts it:

```
src/list.c:20: warning: use after 'free' of 'p' [memory-error]
    Seen by: -Wanalyzer-use-after-free, -Wuse-after-free, cppcheck-deallocret
    Why: memory that is gone or was never there makes the program fail at random
    Instead: Check the pointer or index first, or have one owner decide when memory goes
    To keep it, add this to conf/behaviour_accepted.txt, with the reason:
      memory-error | src/list.c | <why it is right here> | return *p;
```

The entries are `<rule> | <path> | <reason> | <the line of code>`:

- The first part is the name in brackets at the end of the finding.
- The path may end in `*`, and the code may be `*`. Without either, an entry covers one
  line. Changing that line brings the finding back.
- The reason can't contain `|`. The code comes last, as it can.
- A finding about the stack of a function names the line where the function starts.
- For `SANITIZED_TESTS` and `MIN_COVERAGE`, which aren't about a line, the path is the scope
  of the policy, such as `GLOBAL` or `SUBSYSTEM wire`, and the code is `*`.
- An entry without a reason is an error, and so is one for a finding at `FAIL`.

`check full` lists the entries that match nothing. Committing a new entry prints it, so that
whoever commits sees which reasons go in. As with the architecture, a finding in a file with
nothing staged doesn't stop a commit, only the push.

Comments such as `NOLINT` aren't needed for any of this.

## The rules

- **For** is the language that the rule is about: C, C++, or both, as C/C++.
- **recommended** and **embedded** are what the presets set, written as in a policy. A
  number is the limit. A rule with nothing there is off until a policy turns it on.
- **Found by** says which tools look for it. "Compiler" is the warnings of GCC or Clang,
  "analyzer" is GCC's `-fanalyzer`, which is only for C, and the Clang analyzer runs
  through clang-tidy.

### Defects

| Rule               | For   | recommended | embedded | Found by                                                 | What it finds                           |
|--------------------|-------|-------------|----------|----------------------------------------------------------|-----------------------------------------|
| `MEMORY_ERROR`     | C/C++ | WARN        | WARN     | compiler, analyzer, clang-tidy, Clang analyzer, Cppcheck | Memory that is gone or was never there  |
| `UNINITIALISED`    | C/C++ | WARN        | WARN     | compiler, analyzer, clang-tidy, Clang analyzer, Cppcheck | Reading a value that was never set      |
| `LEAK`             | C/C++ | WARN        | WARN     | analyzer, clang-tidy, Clang analyzer, Cppcheck           | Memory or a file that isn't given back  |
| `BAD_ARITHMETIC`   | C/C++ | WARN        | WARN     | compiler, analyzer, clang-tidy, Clang analyzer, Cppcheck | Division by zero, overflow, bad shifts  |
| `LOSSY_CONVERSION` | C/C++ | WARN        | WARN     | compiler, clang-tidy, Cppcheck                           | A conversion that can change a value    |
| `MISSED_CASE`      | C/C++ | WARN        | WARN     | compiler, clang-tidy, Cppcheck                           | A value or a path that no code handles  |
| `IGNORED_FAILURE`  | C/C++ | WARN        | WARN     | compiler, analyzer, clang-tidy, Clang analyzer, Cppcheck | A failure that nobody looks at          |
| `SUSPICIOUS_CODE`  | C/C++ | WARN        | WARN     | compiler, analyzer, clang-tidy, Clang analyzer, Cppcheck | Code that probably isn't what was meant |

`SUSPICIOUS_CODE` also has every check and warning that no other rule names.

### Quality

| Rule            | For   | recommended | embedded | Found by                             | What it finds                               |
|-----------------|-------|-------------|----------|--------------------------------------|---------------------------------------------|
| `MISSING_CONST` | C/C++ | WARN        | WARN     | clang-tidy, Cppcheck                 | Something that could be `const`             |
| `WASTED_WORK`   | C/C++ | WARN        | WARN     | clang-tidy, Clang analyzer, Cppcheck | Work, such as a copy, that no one needs     |
| `NOT_PORTABLE`  | C/C++ | WARN        | WARN     | clang-tidy, Clang analyzer, Cppcheck | What can differ on another platform         |
| `UNSAFE_CALL`   | C/C++ |             |          | clang-tidy, Clang analyzer, Flawfinder | A function that attackers know how to use |

### Limits

| Rule              | For   | recommended | embedded  | Found by   | What it finds                                 |
|-------------------|-------|-------------|-----------|------------|-----------------------------------------------|
| `FLOAT_EQUALITY`  | C/C++ |             | WARN      | compiler   | `==` or `!=` on floating-point numbers        |
| `RECURSION`       | C/C++ |             | FAIL      | clang-tidy | A function that calls itself, maybe in steps  |
| `VARIABLE_ARRAY`  | C/C++ |             | FAIL      | compiler   | An array on the stack whose size isn't fixed  |
| `MAX_STACK_BYTES` | C/C++ |             | 1024 WARN | compiler   | A function that takes much of the stack       |

`MAX_STACK_BYTES` is about one function. Calls add up, and `RECURSION` has no end to it. The
size depends on the optimization, and sanitizers make it larger.

### What the tests show

| Rule              | For   | recommended | embedded | Found by                       | What it finds                               |
|-------------------|-------|-------------|----------|--------------------------------|---------------------------------------------|
| `SANITIZED_TESTS` | C/C++ | FAIL        | FAIL     | the tests, with the sanitizers | A test that fails, or a project without one |
| `MIN_COVERAGE`    | C/C++ |             |          | the tests, with gcovr          | Too little of the code that the tests run   |

- `SANITIZED_TESTS` can only be `GLOBAL`. `check full` builds the project with the build
  type of `add_sanitized_build_type()` and runs its tests with CTest.
- `MIN_COVERAGE` is in percent of lines. It needs `add_coverage_target()` and
  `-DENABLE_COVERAGE=ON`. Each file counts for the policy that holds for it, and the lines
  of the files of one policy are added up.

## What it can't see

- Only what the tools find. A rule without findings doesn't show that there is no defect.
- Only files in the directories that `add_static_analysis()` is given are checked. Cppcheck
  only looks at `SOURCE_DIRS`. `check quick` leaves `FULL_SOURCE_DIRS` out of clang-tidy,
  and doesn't compile their C++.
- The build only stops at warnings that a rule names. Another warning of the compiler is
  listed under `SUSPICIOUS_CODE` by the checks, but the build goes on, also at `FAIL`.
- The compiler decides by source file. So a header stops the build if a source that includes
  it has the rule at `FAIL`.
- Loops between headers that have no sources aren't found by either side.
