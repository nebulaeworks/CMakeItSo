# Architecture policies

`architecture.cmake` lets a C or C++ project say what its parts are and which design rules
they keep to. The build checks that. Each finding says what is wrong, why it matters and
what to do instead, for a person or an agent that has just changed the code.

The rules that are about the code itself, such as how long a function is, hold for all of
the project's own code. Subsystems add the rules about the boundaries between parts.

This page says how to start, and lists the rules. The comments in `architecture.cmake`
have the details of each function and rule.

What the program may do when it runs, such as whether it leaks, isn't architecture. That is
for [the behaviour policies](behaviour.md).

## Getting started

The project has to be in a Git repository. These examples take CMakeItSo to be in `cmake/`.

### Without subsystems

A project doesn't have to be split into parts to start. This checks every library and
program that it builds, tests among them:

```cmake
list(APPEND CMAKE_MODULE_PATH "${CMAKE_CURRENT_SOURCE_DIR}/cmake")
include(architecture)
arch_preset(recommended)

# ... add_library(), add_executable() ...

include(gitHooks)
add_git_hooks()
```

Policies for `GLOBAL`, a `FUNCTION` or a `CLASS` work as well. With neither a policy nor a
preset nor a subsystem, nothing is checked.

### With subsystems

1. Declare the subsystems. Each is a library target of its own:

   ```cmake
   list(APPEND CMAKE_MODULE_PATH "${CMAKE_CURRENT_SOURCE_DIR}/cmake")
   include(architecture)
   include("${CMAKE_CURRENT_SOURCE_DIR}/architecture_policies.cmake")

   add_subsystem(wire
       PURPOSE "Turns numbers into bytes"
       SOURCES wire/src/wire.c
       PUBLIC_HEADERS wire/include/wire/wire.h)
   add_subsystem(audio
       PURPOSE "Mixes sound"
       SOURCES audio/src/audio.c
       PUBLIC_HEADERS audio/include/audio/audio.h
       DEPENDS wire)
   ```

2. Put the policies in `architecture_policies.cmake`. Start with the preset, then add what
   only the project can know:

   ```cmake
   arch_preset(recommended)

   arch_group(app  SUBSYSTEMS audio)
   arch_group(base SUBSYSTEMS wire)
   arch_policy(GLOBAL LAYERS app base FAIL)
   arch_policy(GROUP base MAY_NOT_USE std_heap FAIL
       BECAUSE "it also runs on a device without a heap"
       INSTEAD "Have the caller pass in a buffer")
   ```

3. After the subsystems, have Git check each commit and push:

   ```cmake
   include(gitHooks)
   add_git_hooks()
   ```

4. Build. `cmake/check architecture` prints only what needs attention.

### In a project that has a lot to fix at first

Run `cmake/check architecture --start` once, before the first commit with these checks. It
leaves these for later:

- all warnings that there are
- errors from rules with a limit, such as `MAX_FUNCTION_LINES`. They are back as soon as the
  number goes up

Other errors have to be fixed first, or need a policy with a reason. Once there is a
history, a policy that is new or stricter shows its warnings for old code too, and so does
adding the preset.

### On a build server

```sh
git clone --recurse-submodules <url> project && cd project
cmake -S . -B build
cmake/check architecture -B build
```

The last one fails if there are warnings or errors. To tell what is new, it needs the
history. Configuring fetches that, unless the hooks are turned off with `GIT_HOOKS=OFF`. It
also needs the earlier commits, so with GitHub's `actions/checkout`, set `fetch-depth: 0`.
Without them it compares the commit with itself, and finds nothing new.

Everything uses all cores. To use fewer, set the environment variable `CMAKEITSO_JOBS` to a
number, before configuring as well.

## What the levels mean

- **`FAIL`** stops the build. Fix the code, or change the policy.
- **`WARN`** is listed at the end of each build, and blocks commits and pushes. Fix it, or
  accept it with a reason. With `ARCHITECTURE_WARNINGS_AS_ERRORS` it stops the build too.
- **`INFO`** is only counted. The report in the build directory has the text.
- **`OFF`** isn't checked.

A rule with a limit can have two of them, so that it warns first. The lower one comes first:

```cmake
arch_policy(GLOBAL MAX_FUNCTION_COMPLEXITY 10 WARN 15 FAIL)
```

To accept a warning, copy the line that it prints to `conf/architecture_accepted.txt`, and
say why it is right there. It is back once things get worse. Committing such a line prints
it, so that whoever commits sees which reasons go in.

A policy can always be stricter than what would hold without it. One that is looser needs
`BECAUSE`, also if it is `GLOBAL`. `FINAL` rules out exceptions:

```cmake
arch_policy(FUNCTION parse MAX_FUNCTION_LINES 90 FAIL BECAUSE "it is one flat switch")
```

### What stops a commit

Findings in a file with nothing staged are shown, but they don't stop the commit. This also
goes for `check quick`. They do stop the push, which looks at everything. There are two
exceptions:

- If a file doesn't compile, or an error stops the build, the rest can't be checked. So the
  commit is refused.
- Findings that aren't in one source file, such as those about `CMakeLists.txt`, always
  count. So do those that name a file with something staged.

## The rules

- **For** is the language that the rule is about: C, C++, or both, as C/C++.
- **Always** is what holds without any policy, written as in one. A number is the limit.
- **Preset** is what `arch_preset(recommended)` adds. The list of those rules is in
  `cmake/architecture/presets/recommended_preset.cmake`.
- **Needs** is the tool that the rule can't do without. A warning says so if it is missing.
  "ctags" is Universal Ctags, "clang-query" needs clang-tidy too, and "history" means that
  the rule compares with earlier commits.

A rule with nothing under "Always" and "Preset" is off until a policy turns it on.

### What holds outside subsystems

These rules are about the code itself, so they hold for all of the project's own code,
also tests and programs that aren't part of any subsystem:

`BOOLEAN_PARAMETER`, `COULD_BE_PRIVATE`, `ERROR_STYLE`, `FILE_NAMES`, `HIDDEN_STATE`,
`MAX_CLASS_FIELDS`, `MAX_CLASS_LINES`, `MAX_CLASS_METHODS`, `MAX_COPIED_LINES`,
`MAX_FUNCTION_COMPLEXITY`, `MAX_FUNCTION_LINES`, `MAX_FUNCTION_NESTING`,
`MAX_FUNCTION_PARAMETERS`, `MAX_INHERITANCE_DEPTH`, `MAX_ROUTING_COMPLEXITY`,
`NO_FILE_LOOPS`, `ONLY_USED_BY_ONE_CLASS`, `PARENT_INCLUDE`, `RAW_OWNERSHIP`,
`REPEATED_DEFINITION`, `SINGLE_IMPLEMENTATION`, `SOURCE_PATHS`, `SWAPPABLE_PARAMETERS`,
`UNDOCUMENTED_POINTER`, `WRITABLE_GLOBAL`

The other rules need a boundary, so they only say something about subsystems. A policy for
a `SUBSYSTEM` or a `GROUP` replaces the `GLOBAL` one there, and changes nothing outside.

A target's own files are its sources, and the headers next to them or in the include
directories that it names itself. What is in a submodule, the build directory or a
directory that is added as `SYSTEM` is someone else's. There, `{subsystem}` in a pattern
stands for the target's name. What a macro from outside the project writes, such as the
one that starts a test case, isn't counted as the project's. A
function that such a macro names goes by the line that it is written on, such as
`TEST(Sum,Adds)`.

### Policies for paths

The rules above can also be set for part of the code, with or without subsystems:

```cmake
arch_policy(PATHS test/* MAX_FUNCTION_LINES OFF BECAUSE "a test is one long scenario")
```

- The pattern names a file, or ends in `*`, which stands for anything, also a `/`. It is
  relative to the project, and matches the same paths as in `behaviour_policy()`.
- A finding goes by the file that it is reported in, so that is what a pattern has to match.
- Of several patterns that match a file, the longest wins. `PATHS` wins over `SUBSYSTEM`,
  and a `CLASS` or `FUNCTION` policy over `PATHS`.
- One that is looser than what holds there without it needs `BECAUSE`. That is compared
  with each subsystem that it can match files of, and with wider patterns. One that loosens
  what is `FINAL` stops configuring.

### Boundaries

| Rule                     | For   | Always | Preset | Needs   | What it finds                                                        |
|--------------------------|-------|--------|--------|---------|----------------------------------------------------------------------|
| `UNDECLARED_DEPENDENCY`  | C/C++ | FAIL   |        |         | Including a header of a subsystem that isn't in `DEPENDS`            |
| `PRIVATE_HEADER`         | C/C++ | FAIL   |        |         | Including a header that is private to another subsystem              |
| `PARENT_INCLUDE`         | C/C++ | FAIL   |        |         | Including anything by a path with `..`, or a whole path              |
| `UNOWNED_HEADER`         | C/C++ | WARN   |        |         | A header next to those of several subsystems that none of them lists |
| `NO_LOOPS`               | C/C++ | FAIL   |        |         | Subsystems that depend on each other in a loop                       |
| `NO_FILE_LOOPS`          | C/C++ |        | WARN   | objdump | Source files that use each other in a loop                           |
| `CALL_WITHOUT_HEADER`    | C/C++ | FAIL   |        | objdump | Declaring something of another subsystem by hand                     |
| `SELF_CONTAINED_HEADERS` | C/C++ | FAIL   |        |         | A header that doesn't compile on its own                             |
| `HEADERS_COMPILE_AS_CXX` | C     |        |        |         | A C header that doesn't compile as C++                               |
| `OWN_NAMESPACE`          | C++   |        | WARN   | ctags   | Anything that isn't in the namespace of its subsystem                |
| `LINKS_ALONE`            | C/C++ |        | WARN   |         | A subsystem that doesn't link with only what it depends on           |
| `EXPOSED_LIBRARY`        | C/C++ |        | INFO   |         | A library in `DEPENDS`, so that all users need it too                |
| `MAX_DEPENDENCIES`       | C/C++ |        |        |         | Depending on too many others                                         |

`NO_FILE_LOOPS` is about files within a part: a loop through several subsystems is what
`NO_LOOPS` reports.

- A source and the header of the same name count as one file, if their paths only differ
  after `/src/` or `/include/`.
- Which file uses which comes from the symbols in C, and from the `#include` lines in C++.
- With it, or any other policy, `check quick` and `check full` from `add_static_analysis()`
  leave out their own search for loops, and the highest metrics. Declare the policies
  before `add_static_analysis()`.

`OWN_NAMESPACE` expects `{library}::{subsystem}`, or `{subsystem}` without a library, unless a
policy has another pattern. That makes the subsystems of a library siblings. Code in
`a::b::c` can use all of `a::b` without naming it, so nobody sees that it depends on that.
Between siblings the compiler asks for the name.

- It is about private code too, and about `using namespace` in a header.
- A subsystem can have namespaces inside its own.
- `main()`, `extern "C"`, specialisations such as `std::hash`, macros, and what only its own
  source file can see are left alone.
- It doesn't stop anyone from using what is in there. `PRIVATE_HEADER` and
  `UNDECLARED_DEPENDENCY` do that.

### Who may use what

These are for the project to add, as they need its names. A name is a group from
`arch_group()`, a subsystem or a library.

| Rule            | For   | Needs   | What it finds                                            |
|-----------------|-------|---------|----------------------------------------------------------|
| `LAYERS`        | C/C++ |         | Using a group that comes earlier in the list             |
| `MAY_NOT_USE`   | C/C++ |         | Using one of these                                       |
| `MAY_NOT_REACH` | C/C++ | objdump | The same, also through other subsystems                  |
| `MAY_ONLY_USE`  | C/C++ |         | Using anything but these                                 |
| `ONLY_USED_BY`  | C/C++ |         | Being used by anything but these                         |
| `MAY_USE`       | C/C++ |         | Nothing: it is an exception to the others, with a reason |

Groups can also name files, outside headers and functions. `std_heap`, `std_io`,
`std_exceptions` (C++), `std_threads` and `std_time` are ready to use.

### State

| Rule              | For   | Always | Preset | Needs              | What it finds                                   |
|-------------------|-------|--------|--------|--------------------|-------------------------------------------------|
| `WRITABLE_GLOBAL` | C/C++ |        | FAIL   | objdump            | A variable that other files can change          |
| `HIDDEN_STATE`    | C/C++ |        | WARN   | objdump            | A static variable that can change               |
| `FOREIGN_WRITE`   | C/C++ |        | INFO   | ctags, clang-query | Changing the fields of another subsystem's type |
| `MAX_FIELD_USERS` | C/C++ |        |        | ctags, clang-query | A type whose fields too many subsystems use     |

### Ownership and lifetime

| Rule                   | For   | Always | Preset | Needs              | What it finds                                              |
|------------------------|-------|--------|--------|--------------------|------------------------------------------------------------|
| `RAW_OWNERSHIP`        | C++   |        | WARN   | ctags, clang-query | `new` and `delete`, unless a smart pointer takes the `new` |
| `UNDOCUMENTED_POINTER` | C/C++ |        | INFO   | ctags              | A field that refers to something else, without a comment   |

`RAW_OWNERSHIP` is about private code too. Placement `new` is fine, and so is
`std::unique_ptr<T>(new T)`. Turn it off for a class whose only job is to own something. For
C, `MAY_NOT_USE std_heap` keeps a subsystem away from the heap:

```cmake
arch_policy(CLASS Pool RAW_OWNERSHIP OFF BECAUSE "it is what the others use instead of new")
```

`UNDOCUMENTED_POINTER` is for pointers, references, `std::string_view`, `std::span` and
`std::reference_wrapper` in types in public and shared headers, private fields included.

- The comment has to be on the same line, or right above. Such fields right below each other
  can share one.
- It should say who owns what the field refers to, and how long that has to last. The rule
  can't tell whether it does.
- Static fields, pointers to functions, and pointers inside containers are left alone. So are
  types in a namespace called `detail`, `internal` or `impl`.

Neither rule finds leaks or uses after the end. That is for the sanitizers in `check full`.

### Size of functions and types

| Rule                      | For   | Always          | Preset   | Needs              | What it finds                               |
|---------------------------|-------|-----------------|----------|--------------------|---------------------------------------------|
| `MAX_FUNCTION_LINES`      | C/C++ | 50 WARN 60 FAIL |          | clang-tidy         | A long function                             |
| `MAX_FUNCTION_COMPLEXITY` | C/C++ | 15 FAIL         |          | clang-tidy         | A function that is hard to follow           |
| `MAX_ROUTING_COMPLEXITY`  | C/C++ |                 | 50% WARN | ctags, clang-query | The same, for one that has helpers          |
| `MAX_FUNCTION_NESTING`    | C/C++ | 4 FAIL          |          | clang-tidy         | Conditions and loops deep inside each other |
| `MAX_FUNCTION_PARAMETERS` | C/C++ | 5 FAIL          |          | clang-tidy         | Many parameters                             |
| `MAX_CLASS_LINES`         | C/C++ | 300 FAIL        |          | ctags              | A long class, struct or union               |
| `MAX_CLASS_METHODS`       | C++   | 20 FAIL         |          | ctags              | Many methods                                |
| `MAX_CLASS_FIELDS`        | C/C++ | 15 FAIL         |          | ctags              | Many fields                                 |
| `MAX_INHERITANCE_DEPTH`   | C++   | 3 FAIL          |          | ctags              | Many classes above one                      |

A function that leaves its steps to helpers should be easy to follow itself. So the more
helpers it has, the lower the limit of `MAX_ROUTING_COMPLEXITY`. Helpers are functions of
the same subsystem that only this one calls, apart from public and shared ones. The limit
follows that of `MAX_FUNCTION_COMPLEXITY`, down to half of it at 4 helpers:

| `MAX_FUNCTION_COMPLEXITY` | 1 helper | 2 helpers | 3 helpers | 4 or more |
|---------------------------|----------|-----------|-----------|-----------|
| 10                        | 9        | 8         | 6         | 5         |
| 15                        | 13       | 11        | 9         | 8         |
| 20                        | 18       | 15        | 13        | 10        |

`arch_policy(GLOBAL MAX_ROUTING_COMPLEXITY 60% WARN HELPERS 6)` makes that 60% at 6 helpers.
It is looser, so in a project with the preset it needs `BECAUSE`. A function that has its own
`MAX_FUNCTION_COMPLEXITY` with a reason is left alone.

No limit can tell good steps from a long function that was cut into `part_1` to `part_4`.
What is left of that one is short and simple, so nothing reports it. It takes a reader to
see that such names say nothing.

### Interfaces

| Rule                     | For   | Always | Preset          | Needs              | What it finds                                            |
|--------------------------|-------|--------|-----------------|--------------------|----------------------------------------------------------|
| `MAX_PUBLIC_FUNCTIONS`   | C/C++ |        | 15 WARN 25 FAIL | ctags              | A subsystem that offers many functions                   |
| `MAX_API_DENSITY`        | C/C++ |        |                 | ctags              | One that offers a lot for its size, so it hides little   |
| `API_GROWTH`             | C/C++ |        | INFO            | ctags, history     | More public functions than before                        |
| `UNUSED_API`             | C/C++ |        | INFO            | ctags              | A public function or type that no one else uses          |
| `COULD_BE_PRIVATE`       | C/C++ |        | WARN            | ctags, clang-query | A function that others can call, but only its file does  |
| `ONLY_USED_BY_ONE_CLASS` | C++   |        | INFO            | ctags, clang-query | A function that others can call, but only one class does |
| `BELONGS_ELSEWHERE`      | C/C++ |        | INFO            | ctags, clang-query | A public function that only one other subsystem calls    |
| `UNDOCUMENTED_API`       | C/C++ |        | WARN            | ctags              | A public function or type without a comment              |
| `IGNORABLE_RESULT`       | C/C++ |        | WARN            | ctags, clang-query | A public function whose failure is easy to ignore        |
| `ERROR_STYLE`            | C/C++ |        |                 | ctags, clang-query | Failure that is reported in another way than agreed      |
| `BOOLEAN_PARAMETER`      | C/C++ |        | INFO            | ctags              | A bool among other parameters                            |
| `SWAPPABLE_PARAMETERS`   | C/C++ |        | INFO            | ctags, clang-tidy  | Parameters that are easy to mix up in a call             |
| `PUBLIC_FIELDS`          | C/C++ |        |                 | ctags              | A public type with public fields                         |
| `SINGLE_IMPLEMENTATION`  | C++   |        | INFO            | ctags              | An interface that one class implements                   |

There is no rule against functions with a single caller. Most of them are the steps that
the limits for functions ask for. `BELONGS_ELSEWHERE` leaves out subsystems that only one
other uses, as it would list all that they offer.

`IGNORABLE_RESULT` is for functions that return `bool`, `std::expected`, `std::error_code`, or
a type whose name ends in `Error`, `Status` or `Result` (or `_error`, `_status` or `_result`).
Once such a function is `[[nodiscard]]`, the compiler reports every call that ignores it. A
project can name its own types, and turn it off for one function:

```cmake
arch_policy(GLOBAL IGNORABLE_RESULT bool "*_stage" std::optional WARN)
arch_policy(FUNCTION log_flush IGNORABLE_RESULT OFF BECAUSE "nobody can do anything about it")
```

`ERROR_STYLE` is for the project to add, as only that knows how it reports errors:

```cmake
arch_policy(GLOBAL ERROR_STYLE RETURNS bool "*_status" THROWS NOTHING WARN)
arch_policy(SUBSYSTEM parser ERROR_STYLE THROWS "{Subsystem}Error" WARN
    BECAUSE "bad input can turn up anywhere in it")
```

- **`RETURNS`** finds public functions that return an error of another type. Errors are the
  types that `IGNORABLE_RESULT` has without any, and those that some `ERROR_STYLE` names. A
  `bool` is never reported, as it can be an answer. Neither is a pointer or reference.
- **`THROWS`** (C++) finds each `throw` of another type, in private code too, unless the same
  function catches it. A class that derives from one of the types is fine. `throw;` counts as
  the type that was caught, and is fine after `catch (...)`.
- `NOTHING` allows no types. What is left out isn't checked, also if a wider policy has it.
- `IGNORABLE_RESULT` without types is also for the ones that `RETURNS` has.

It doesn't see an exception that comes out of a library or another subsystem without a
`catch`, `std::rethrow_exception()`, `errno`, or an error in a parameter or a plain number.

### Repetition and change

| Rule                  | For   | Always | Preset  | Needs   | What it finds                             |
|-----------------------|-------|--------|---------|---------|-------------------------------------------|
| `MAX_COPIED_LINES`    | C/C++ |        | 10 WARN |         | Copied code, also with other names        |
| `REPEATED_DEFINITION` | C/C++ |        | INFO    | ctags   | A type or constant that two files define  |
| `NEW_DEPENDENCY`      | C/C++ |        | WARN    | history | A subsystem that depends on something new |
| `NEW_SUBSYSTEM`       | C/C++ |        | WARN    | history | A new subsystem                           |

### Names and places

These take patterns, such as `{subsystem}_{lower_case}` or `libs/{library}/src/*`, so they
are for the project to add.

| Rule                    | For   | Always | Preset | Needs | What it finds                                          |
|-------------------------|-------|--------|--------|-------|--------------------------------------------------------|
| `PUBLIC_NAMES`          | C/C++ |        |        | ctags | Public functions, types and variables with other names |
| `PUBLIC_CONSTANT_NAMES` | C/C++ |        |        | ctags | The same for constants and macros                      |
| `FILE_NAMES`            | C/C++ |        |        |       | Files with other names                                 |
| `SOURCE_PATHS`          | C/C++ |        |        |       | Source files in other places                           |
| `PUBLIC_HEADER_PATHS`   | C/C++ |        |        |       | Public headers in other places                         |
| `PRIVATE_HEADER_PATHS`  | C/C++ |        |        |       | Shared and private headers in other places             |

## A page about the project

```sh
cmake --build build --target architecture-page
```

This writes `build/architecture/architecture.md`, with a diagram of what depends on what,
and what each subsystem is for, uses and offers. GitHub and GitLab draw the diagram.

## The history

Each commit that the hooks have checked gets the metrics of its subsystems, so that later
ones can be compared with it. `cmake/check history` prints them. Without subsystems, only
what is needed to tell new warnings from old is kept. They are in Git notes, which
has consequences:

- `git log` and most websites don't show them.
- They are pushed and fetched with the branches, so they are as public as the repository.
- A commit that was made without the hooks has none. `cmake/check history --fill` adds them.

## What it can't see

- Boundaries are only between subsystems. Other targets, such as programs and tests, may use
  anything. `check architecture` names the project's libraries that aren't subsystems.
- Code from elsewhere that is copied into the project, and compiled by one of its targets,
  looks like the project's own.
- The headers of a header-only library outside subsystems are only checked if the library
  lists them, with `target_sources()`. An include directory alone could be anyone's.
- A header outside of the directories of all subsystems counts as someone else's. If it
  comes in through an include directory, nothing checks who uses it.
- Which functions are used comes from the objects, so what the optimizer has removed, or a
  template or macro that leaves nothing behind, isn't seen.
- Nobody can tell what calls a virtual function, or one whose address is taken. The rules
  about who calls a function leave those out.
- Only Ninja and Makefiles can check what files include.
